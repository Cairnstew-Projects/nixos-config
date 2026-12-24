# AGENTS.md — Top-Level Direction

> This is the root policy for the NixOS / nix-darwin configuration flake.
> Subdirectories may contain their own `AGENT.md` (singular) files with local rules.
> When they conflict, the **most specific** `AGENT.md` wins.

---

## Parallel work with subagents

When a task splits into **2-3+ independent slices with disjoint file ownership**, or is read-only
fan-out (audit, research, doc review), fan out with opencode's built-in `subagent` tool instead of
working serially. `scout`, `planner` and `reviewer` are read-only and safe to run in parallel;
`qa` writes tests and `builder` writes code. Subagents share this working tree — there are no
worktrees and no merge step — so **only one writer may run at a time**, and a commit must land
before the next writer starts. Full rule set: "Parallel work with subagents" in
`modules/home/opencode/agents/build.md`; decomposition guidance:
`modules/home/opencode/skills/subagent-decomposition.md`. Not for a single-module edit or
sequential steps.

---

## Required Reading

Before doing anything in this repo, read these files in order:

1. `STRUCTURE.md` — annotated repo tree; tells you what every file does and what flake output it maps to
2. `HEATMAP.md` — exact files to read/edit for the 8 most common tasks, plus the full `my.*` Option Registry
3. `SECRETS.md` — agenix secrets: catalog, consumption, encryption, nixos-unified integration
4. `GOTCHAS.md` — known footguns and their fixes; check this before debugging any evaluation or build failure. Search it with `just gotcha <regex>` (bounded output: title + first lines + line range) rather than reading the whole ~620 KB file.
5. `modules/AGENT.md` — universal module structure, `my.*` namespace, and per-module conventions
6. `configurations/AGENT.md` — host configuration conventions and profile usage
7. `modules/flake-parts/README.md` — flake-parts layer documentation: identity options, `perSystem` vs `flake.*` outputs
8. `modules/flake-parts/ventoy/README.md` — Ventoy multi-boot USB system: ISO build, deploy, answer files, debugging

When you discover a new problem and its solution, append an entry to `GOTCHAS.md` immediately.
When your session teaches you something about these guidance files themselves
(stale path, misleading rule, missing convention), apply it before you finish —
see §11 Self-Improvement.

---

## Table of Contents

1. [Project Overview](#1-project-overview)
2. [Directory → Flake Output Map](#2-directory--flake-output-map-autowiring)
3. [Configuration Architecture](#3-configuration-architecture)
4. [Profiles System](#4-profiles-system)
5. [Module Conventions](#5-module-conventions)
6. [Configuration Conventions](#6-configuration-conventions)
7. [Secrets](#7-secrets)
8. [Common Tasks](#8-common-tasks)
9. [Style & Lint](#9-style--lint)
10. [Subdirectory Policies](#10-subdirectory-policies)
11. [Self-Improvement](#11-self-improvement)

---

## 1. Project Overview

This is a multi-system Nix configuration managed by one flake targeting:

* **NixOS** laptops, servers, WSL instances, and cloud VMs
* **nix-darwin** (macOS) — dormant but wired (`aarch64-darwin` is in the flake's
  systems list; no darwin host config exists yet)
* **Home Manager** standalone configurations

The two structural pillars are:

1. **`flake-parts`** — module system for the flake itself (`perSystem`, `flake.*` outputs).
2. **`nixos-unified`** — provides `flakeModules.autoWire` so files under
   `configurations/` and `modules/` are **automatically** exported as flake outputs
   without manual registration in `flake.nix`.

---

## 2. Directory → Flake Output Map (Autowiring)

| Path | Flake output |
|------|--------------|
| `configurations/nixos/(host-name).nix` or `…/(host-name)/default.nix` | `nixosConfigurations.(host-name)` |
| `configurations/darwin/(host-name).nix` or `…/(host-name)/default.nix` | `darwinConfigurations.(host-name)` *(dir not yet present — dormant)* |
| `configurations/home/(user-name).nix` | `homeConfigurations.(user-name)` *(dir not yet present)* |
| `modules/nixos/(name).nix` or `…/(name)/default.nix` | `nixosModules.(name)` |
| `modules/darwin/(name).nix` or `…/(name)/default.nix` | `darwinModules.(name)` *(dir not yet present — dormant)* |
| `modules/home/(name).nix` or `…/(name)/default.nix` | `homeModules.(name)` |
| `modules/flake-parts/(name).nix` | imported into `flake-parts` top-level |
| `modules/flake-parts/(name)/default.nix` | auto-imported from subdirectories (like autowiring) |
| `overlays/(name).nix` | `overlays.(name)` |
| `packages/(name)/` or `packages/(name).nix` | auto-wired via `perSystem` |
| `modules/nixos/secrets/` | agenix secrets (not a flake output) |

**Agent rule:** If you add a new file in one of the autowired directories it
*will* become a flake output automatically. Do not duplicate imports in
`flake.nix`.

---

## 3. Configuration Architecture

### 3.1 Quick Start

Create a new NixOS host:

```bash
mkdir configurations/nixos/myhost
cat > configurations/nixos/myhost/default.nix
```

```nix
{ flake, ... }:
{
  imports = [ flake.inputs.self.nixosModules.common ];
  
  networking.hostName = "myhost";
  nixpkgs.hostPlatform = "x86_64-linux";
  
  # Pick profiles
  my.profiles.workstation.enable = true;
  my.profiles.desktop.gnome.enable = true;
  my.homeProfiles.common.enable = true;
  my.homeProfiles.desktop.enable = true;
}
```

### 3.2 Architecture Overview

```
configurations/nixos/           # Host configurations
├── desktop/                    # Desktop PC (AMD, dual-boot Windows)
│   ├── configuration.nix
│   ├── default.nix             # Host configuration (imports common)
│   ├── disk-config.nix         # Disko partitioning
│   └── hardware-configuration.nix  # Generated hardware config
├── laptop/                     # Laptop (Hyprland)
│   ├── default.nix             # Host configuration (imports common)
│   ├── disk-config.nix         # Disko partitioning
│   └── hardware-configuration.nix  # Generated hardware config
├── minimal/                    # Minimal host
│   ├── configuration.nix
│   ├── default.nix
│   ├── disk-config.nix
│   └── hardware-configuration.nix
├── oracle/                     # Oracle Always Free VM (ARM64)
│   ├── configuration.nix
│   ├── default.nix
│   ├── disk-config.nix
│   └── hardware-configuration.nix
├── server/                     # Headless server
│   ├── configuration.nix
│   ├── default.nix
│   ├── disk-config.nix
│   └── hardware-configuration.nix
└── wsl/                        # WSL instance
    └── default.nix             # Host config (WSL-specific config inlined)

modules/nixos/                 # NixOS modules
├── common.nix                  # Common configuration (import this!)
├── profiles/                  # System & home profiles
│   ├── system/                # System-level profiles
│   │   ├── options.nix        # my.profiles.* declarations
│   │   ├── config.nix         # Enable-logic for the profiles
│   │   ├── workstation.nix
│   │   ├── server.nix
│   │   ├── development.nix
│   │   ├── minimal.nix
│   │   └── ...                # gaming, media, entertainment, ai
│   └── home/                  # Home-level profiles
│       ├── options.nix        # my.homeProfiles.* declarations
│       ├── config.nix         # Enable-logic for the profiles
│       └── ...
└── ...                        # Individual modules
```

### 3.3 Key Principles

1. **Import `nixosModules.common`** — This single import provides all base functionality
2. **Use Profiles** — Enable features via `my.profiles.*` and `my.homeProfiles.*`
3. **Minimal Boilerplate** — Host configs should be declarative and short
4. **No Direct Module Imports** — Don't import individual modules in host configs

---

## 4. Profiles System

Profiles provide convenient bundles of related configuration.

### 4.1 System Profiles (`my.profiles`)

| Profile | Purpose | Enables |
|---------|---------|---------|
| `workstation` | Desktop/laptop | Audio, bluetooth, desktop environment |
| `server` | Headless server | SSH, minimal services |
| `minimal` | Bare essentials | Core services only |
| `development` | Dev tools | Docker, git, direnv |
| `gaming` | Gaming setup | Steam, gaming tools |
| `media` | Media stack | Prowlarr, Sonarr, Radarr, Jellyfin |
| `entertainment` | Entertainment | Gaming, music, media services |
| `ai` | AI frontends | RisuAI, Open WebUI, Letta, Jan |

**Feature Profiles:**

| Profile | Purpose |
|---------|---------|
| `desktop.gnome` | GNOME desktop |
| `desktop.hyprland` | Hyprland Wayland compositor |
| `desktop.choice` | Desktop-environment selection (hyprland/gnome) |
| `gpu.mesa` | Intel/AMD graphics |
| `gpu.nvidia` | NVIDIA graphics |
| `gpu.nvidia-headless` | NVIDIA (headless/CUDA) |
| `battery` | Power management |
| `location` | Timezone/geolocation |
| `power.desktop` | Desktop power profile (never sleep, no lock) |
| `power.laptop` | Laptop power profile (battery-aware, lock on idle) |
| `testing` | Module smoke tests and health checks |
| `theming.stylix` | Stylix theming framework |

**Example:**

```nix
my.profiles = {
  workstation.enable = true;
  development.enable = true;
  desktop.gnome.enable = true;
  gpu.mesa.enable = true;
  battery.enable = true;
};
```

### 4.2 Home Profiles (`my.homeProfiles`)

| Profile | Purpose | Programs |
|---------|---------|----------|
| `common` | Basic shell tools | bash, zsh, direnv, gh, ghostty, just, yazi, superfile |
| `desktop` | GUI applications | discord, spotify, obs-studio, obsidian, thunderbird, … (Helium is enabled by `my.profiles.workstation`, not this profile; Firefox is opt-in per host) |
| `development` | Dev tools | vscode, cudatext, obsidian (zed is opt-in per host) |
| `server` | Server user | minimal GUI (vscode on, no browser) |
| `minimal` | Essential only | bash only |

**Example:**

```nix
my.homeProfiles = {
  common.enable = true;
  desktop.enable = true;
  development.enable = true;
};
```

### 4.3 Per-Host Customization

For host-specific home settings:

```nix
my.homeManager.extraConfig.my.programs = {
  steam.enable = true;  # Extra program for this host
  firefox.enable = false; # Disable default
};
```

---

## 5. Module Conventions

### 5.1 All Modules

* All custom options MUST live under the `my.*` namespace
* Module file names match the option path: `my.services.tailscale` → `modules/nixos/tailscale/`
* Directories are used for complex modules: `modules/nixos/tailscale/`

### 5.2 Module Structure

```
modules/nixos/example/
├── default.nix      # Entrypoint (imports only)
├── meta.nix         # Machine-readable metadata (pure attrset)
├── options.nix      # Option declarations
├── config.nix       # Main implementation
├── services.nix     # systemd units
├── tests.nix        # Tests & assertions
└── README.md        # Human documentation
```

**Rule:** `default.nix` is an **import manifest** — contains only `imports`, no logic.

### 5.3 Upstream Modules

Some modules wrap external repos. Their `meta.nix` declares an `upstream` block naming the repo.
**When you see `upstream` in a module's `meta.nix`, implementation changes belong in that repo, not
here.**

| `upstream.mode` | What it means | What to do |
|---|---|---|
| `wrapped` | Config wrapper around an upstream module/package/CLI | Implement in the upstream checkout, push, then re-pin `flakeInput` |
| `vendored` | Hash-guarded local copy; local edits fail CI | Change it upstream, then re-vendor |
| `input` | Consumed only as data/source | Change the upstream source, then update the pin |
| No `upstream` block | Pure local module | Edit normally |

See `modules/AGENT.md` §4.2 for the full rule.

---

## 6. Configuration Conventions

### 6.1 Configuration Structure

**Good:**
```nix
{ flake, ... }:
{
  imports = [ flake.inputs.self.nixosModules.common ];
  
  networking.hostName = "laptop";
  nixpkgs.hostPlatform = "x86_64-linux";
  
  my.profiles.workstation.enable = true;
  my.profiles.desktop.gnome.enable = true;
  my.homeProfiles.common.enable = true;
}
```

**Avoid:**
```nix
{ config, flake, pkgs, lib, ... }:
let
  me = flake.config.me;
  user = me.username;
  self = flake.inputs.self;
in
{
  imports = [
    ./configuration.nix
    self.nixosModules.default
  ];
  # ... verbose config with many let bindings
}
```

### 6.2 Required Settings

Every configuration MUST set:

1. `networking.hostName` — The hostname
2. `nixpkgs.hostPlatform` — System architecture (e.g., "x86_64-linux")
3. Import `nixosModules.common` — Base configuration

### 6.3 Override Specifics, Not Defaults

Set specific values only when needed:

```nix
# Good: Override specific setting
my.services.tailscale.tags = [ "tag:laptop" "tag:mobile" ];

# Avoid: Re-declaring defaults
my.services.tailscale = {
  enable = true;  # Already default in common.nix
  user = "seanc"; # Already default
};
```

### 6.4 Secrets Handling

Don't reference secrets directly. Use conditional guards:

```nix
# Good: Check if secret exists first
my.caches.personal.push.enable = config.age.secrets ? "nixos-config-cache-token";

# Bad: Will fail if secret missing
my.caches.personal.push.tokenFile = config.age.secrets."nixos-config-cache-token".path;
```

---

## 7. Secrets

Secrets are managed with **agenix-manager**. See `SECRETS.md` for the full reference.

* Encryption rules: `modules/nixos/secrets/secrets-manifest.json` — declares each
  secret's name, scope, owner, group, and mode
* Encrypted blobs: `modules/nixos/secrets/<name>.age` (flat, no subdirectories)
* Catalog: `modules/nixos/secrets/` — the manifest is the SSOT; key groups are
  defined in `modules/nixos/common.nix` under `agenixManager.keys.groups.*`
* Decryption: At activation time via SSH host keys → `/run/agenix/<name>`

**Key patterns:**
```nix
config.age.secrets."<name>".path   # → /run/agenix/<name>
config.age.secrets ? "<name>"      # existence guard (use this!)
```

**Agent rule:** Never commit plaintext secrets. Always guard secret access with
the `?` existence check. Note: CI package builds (`modules/flake-parts/packages.nix`)
do not currently disable agenix-manager — the committed `.age` files evaluate fine —
but the guard pattern is still required for any secret that may not exist on every host.

---

## 8. Common Tasks

| Task | Command |
|------|---------|
| Activate current host | `nix run` |
| Update all flake inputs | `nix flake update` |
| Update the primary inputs only | `nix run .#update` (nixpkgs, home-manager, nixos-unified, helium) |
| Update a specific input | `nix flake update <input>` |
| Format the tree | `nix fmt` |
| Build a host (CI) | `nix build .#<host>` — CI (`ci.yml`) evaluates all hosts via `tools/ci/check-eval.sh`; it does not build |
| Check flake | `nix flake check --no-build` |
| Deploy a host | `just deploy-run <host> <target>` (or `nix run .#deploy-<host> -- <target>`) |
| Run nixtest suites | `nix run .#nixtests-run` |
| Garbage collect | `sudo nix-env -p /nix/var/nix/profiles/system --delete-generations +2 && sudo nixos-rebuild boot` |

**⚠ Flake visibility rule:** Nix flakes only see **git-tracked** files. Before
running *any* `nix` command (`build`, `eval`, `flake check`, `nixos-rebuild`,
`nix run`, etc.), stage any **new/untracked** path:

```bash
git add path/to/new-file.nix    # not `git add -A` — see §9.1
```

Modified tracked files need no staging (Nix reads their working-tree content).
No commit is needed. Forgetting this causes confusing "does not provide
attribute" errors on new packages/modules, or silently stale eval results. See
§9.1 and GOTCHAS.md for details.

---

## 9. Style & Lint

* Use `nixpkgs-fmt` (enforced by `nix fmt`).
* Prefer `lib.mkDefault` in common modules so host configs can override easily.
* Use `lib.mkOption` + `lib.mkEnableOption` for all new `my.*` options.
* Keep `let … in` blocks close to where they are used; avoid giant top-level
  `let` bindings in host configs.

### 9.1 Flake visibility before any `nix` command

Stage **new/untracked** files before evaluating or building. Nix reads the
working-tree content of tracked files, so a *modified* tracked file needs no
staging; only a brand-new path does. Stage exactly that path — `git add -A` in
this shared checkout also sweeps whatever another session left dirty.

```bash
git add path/to/new-file.nix      # not `git add -A`
```

### 9.2 Architecture & modularity standard

This applies to **everything built here or in any other project, in any
language** — clarity, modularity and organisation first, because they are what
make a thing reusable and scalable.

- **One concept per unit.** A module/file/class has one reason to exist and a
  name that says what it owns. Split before it becomes a grab bag.
- **Inherit, don't copy.** Factor shared behaviour into one base
  module/class/function and let the variants specialise it. Before writing a
  parallel implementation, look for the existing seam to extend.
- **Declare the interface, hide the internals.** Consumers depend on a stable
  entry point (options, exports, public functions); helpers stay private.
- **Layout mirrors the domain.** New cases are new modules/variants, not new
  branches inside existing ones. Directory structure should predict where the
  next feature goes.
- **Docs and tests live with the code** they describe.
- **Don't over-abstract ahead of need.** Inherit where a second user exists or
  is imminent; keep the single case simple. Reuse is the default, not a licence
  for speculative frameworks.

Repo-specific shapes: `modules/AGENT.md` (module layout, `options.nix` /
`config.nix` / `meta.nix` / `tests.nix`), `configurations/AGENT.md` (hosts
inherit profiles; never paste what a profile should own), and
`modules/flake-parts/README.md` (flake-layer composition). For non-Nix projects
the same rules apply in that ecosystem's idiom — e.g. Python: small modules,
explicit interfaces, base classes/protocols for a family of types, dependency
injection instead of globals, and a package layout that mirrors the domain.

---

## 10. Subdirectory Policies

The following subdirectories carry their own `AGENT.md` (or equivalent)
policy docs. When they conflict, the **most specific** `AGENT.md` wins.

* **`modules/AGENT.md`** — universal module structure, `my.*` namespace,
  `meta.nix`, `tests.nix`, and per-type directives (NixOS, darwin, home,
  flake-parts).
* **`configurations/AGENT.md`** — host configuration conventions, profiles
  usage, and examples.
* **`modules/flake-parts/README.md`** — flake-parts layer documentation:
  identity options, `perSystem` vs `flake.*` outputs, and conventions for
  adding new flake-level modules.

---

## 11. Self-Improvement

The `nix-refine` and `nix-doc-audit` commands improve themselves after each run
(Phase 6 + RUN LOG). The guidance files follow the same discipline: **each session
leaves the guidance better than it found it.** This section is the protocol; the
sub `AGENT.md` files (`modules/AGENT.md`, `configurations/AGENT.md`,
`modules/home/opencode/AGENT.md`) each carry a pointer and their own RUN LOG.

### 11.1 When

At the end of your task, before reporting done, take a short pass over the
guidance file(s) you relied on this session.

### 11.2 What to fix

- **Misleading guidance** — an instruction you followed that wasted effort or led
  you astray this session. Fix the instruction, don't just work around it.
- **Stale facts** — paths, `my.*` option names, profile/host names, or commands
  that no longer match the repo.
- **Missing guidance** — a pattern, trap, or convention you had to discover the
  hard way and the next agent would also need.
- **Contradictions** — two rules that conflict; reconcile them in-place.

### 11.3 Grounding discipline (mirrors the commands' Phase 6)

- Every edit must be grounded in something that **actually happened this session**
  (cite `file:line`) or **exists in the repo now**. Never add aspirational or
  speculative guidance ("in future we might…").
- Keep edits tight and in-place — improve the section the rule lives in; don't
  append a parallel version of it.
- Behavioural problems/solutions belong in `GOTCHAS.md` (see Required Reading);
  this section is for guidance-file fixes only.
- Do not let the file balloon. Fix what is true now; leave the rest for a real
  event.

### 11.4 Self-improvement is a single in-band checkpoint

Self-improvement is now a **single, in-band, per-response checkpoint** run by the
checkpoint-carrying primary agents (`build`, `researcher`) — there is no separate
review/promotion pipeline, no queue, and no `learning_*` tools anymore (the goals
MCP no longer exposes them).

- **How it works:** after every response/task (when `SELF_IMPROVE=true`, the
  current default in `agents/build.md`) the agent runs a short, cheap, structured
  self-check: capture grounded run lessons, audit the guidance it relied on, then
  either apply an **append-only, evidence-backed** edit to an **allow-listed**
  target as its **own commit**, or explicitly state "no lessons this run". A
  runtime guard plugin (`self-improve-guard`) reminds the session if it skipped
  the checkpoint. The mechanics live in the **`self-improvement` skill**
  (`modules/home/opencode/skills/self-improvement.md`), loaded at checkpoint
  time; `agents/build.md` and `agents/researcher.md` carry only the toggle and a
  pointer, so they stay small in the always-loaded prompt.
- **Mechanical guards (non-LLM), not reviewers:** the commit-helper
  (`tools/self-improve-commit.sh`) every self-apply must go through instead of raw
  `git commit` enforces: (1) every cited path exists and any `:line` is within the
  file at write time, (2) the target is on the Decision-2 allow-list (`GOTCHAS.md`,
  `AGENTS.md`, `configurations/AGENT.md`, `modules/AGENT.md`, `modules/**/AGENT.md`,
  `modules/home/opencode/{skills,commands}/*.md`, `EFFICIENCY-PROPOSALS.md`) and
  off the hard deny-list (`modules/nixos/{secrets,proxy,disko}/`, any
  `modules/nixos/network*`, every `config.nix`/`options.nix`), (3) the diff is
  pure insertion, and (4) the Decision-3 rate caps
  (`my.programs.opencode.selfImprove.maxCommitsPerSession`/`maxCommitsPerDay`,
  default `null` = uncapped; the session counter is keyed by session id and
  resets between sessions). The allow-list is per **file**: the helper does not
  require the insertion to be inside a RUN LOG section — that part is discipline.
  On any failure it leaves the edit unstaged and reports why.
- **Audit trail:** each self-apply is its **own** commit with a `Self-Improve:`
  trailer — `git log --grep="Self-Improve:"` is the audit trail; `git revert` is
  the rollback net. The commit is auto-pushed within ~5 minutes like any other
  (`autoPush = true`, `5m` interval in `modules/nixos/common.nix`), so treat it as
  public rather than local.
- **Un-gated channels:** behavioural problems/solutions still go straight into
  `GOTCHAS.md` (§11.3), and the Minecraft pack/packwiz tooling keeps its own
  direct RUN LOG convention (below).
- **Two lenses, one checkpoint — no second pipeline.** The single in-band pass
  carries two lenses. The **correctness lens** is the mechanical/self-applying one
  described above (allow-listed commit-helper self-applies). The **efficiency
  lens** is proposal-only: run `just lens` (`tools/session-stats.py` reads the
  live `session_v2`/`session_message` tables and falls back to the legacy
  `session`/`part` pair; an unflushed row means "unavailable", not zero), then
  `just proposals` to list what is open (closed statuses: adopted, stale,
  duplicate, merged, superseded; missing status = open; keep the open count at or
  under the cap of 10). When a genuinely repeated pattern would be collapsed by a
  new tool/skill/command/config, write a **proposal** (name + quantitative
  evidence, marked proposal-only, never built this session) to the repo-root
  `EFFICIENCY-PROPOSALS.md`, after checking that file for an existing entry. It is
  still the same checkpoint: one pass, both
  lenses, no new agent or gate. `EFFICIENCY-PROPOSALS.md` is allow-listed for the
  commit-helper (same evidence/append-only checks; evidence = DB query output).
  The optional threshold options
  `selfImprove.efficiencyLensMinToolCalls`/`...MinCost` (nullable, default `null`)
  can gate the lens later from usage data; unset, it runs every pass.

**Rule — no external-repo-specific opencode config in nixos-config.** The main nixos-config
must NOT inherit or pipe opencode config (tools, agents, skills, commands, MCP servers,
permissions) from external repos. nixos-config is not used to develop minecraft modpacks or
server things, so that config has no business in global `~/.config/opencode`. Each external
repo owns its opencode config in its own `.opencode/` (and opencode.json if needed), and a
space/session uses the config of the directory it is spawned in. In-repo modules (e.g.
`modules/home/goals`, `modules/home/cv`, `modules/nixos/ai/comfyui` which writes a
directory-local `<dataDir>/.opencode/`) are the user's own; only external-repo config is
excluded. This is a hard rule for new wiring — do not reintroduce `${input}/opencode/...`
style tool/skill/command injection from flake inputs.

---

## Summary

**For Agents:**

1. Host configs should be **minimal** and **declarative**
2. Use **profiles** (`my.profiles.*`, `my.homeProfiles.*`) for common patterns
3. Import **`nixosModules.common`** for base functionality
4. Set `networking.hostName` and `nixpkgs.hostPlatform`
5. Follow the **AGENT.md** hierarchy for detailed conventions
6. Improve these guidance docs at the end of your session (§11 Self-Improvement)

---

## RUN LOG

### 2026-11-06 — §8 flake visibility: stage NEW files only; `git add -A` is unsafe here
- Lesson: §8 says to stage "new or modified files" before any `nix` command.
  Only **new/untracked** files need it — Nix copies the working-tree content of
  *tracked* files, so a modified host config evaluates without staging (verified
  this run: `nix eval .#nixosConfigurations.server…` still saw the edit after
  `git reset`). Following §8 verbatim with `git add -A` also sweeps whatever a
  concurrent session left modified/staged — GOTCHAS.md:1760 records exactly that
  incident, and this run's `git add <modified-file>` pulled another session's
  edits into the index until they were unstaged.
- Fix: stage only the new path (`git add path/to/new-file.nix`); never
  `git add -A` in this checkout. §8's wording needs the same narrowing, but
  self-improve commits are append-only, so this RUN LOG entry is the record.

### 2026-09-25 — §5.3: added upstream modules & ensemble spaces entry point
- Lesson: agent read `meta.nix` declaring `upstream.space = "spotify-playlist-manager"`
  but didn't know to use `team_spawn(space=...)` because the root AGENTS.md had zero
  mention of ensemble spaces. The knowledge lived in `modules/AGENT.md` §4.2 and the
  `opencode-ensemble` skill, but neither was read before the agent started implementing.
  The skill's description only mentioned "coordinating teams" — not upstream development
  — so it was never loaded.
- Fix: added §5.3 with a table mapping `upstream.mode` to actions, explicitly telling
  agents to load the `opencode-ensemble` skill when they see `upstream.space`. Also
  updated the skill description and "Use Ensemble When" section to include the trigger.

### 2026-09-16 — efficiency lens sqlite3 dependency: fix applied, first lens run completed
- Lesson: the efficiency lens (build.md line 112) shells out to `sqlite3` CLI to
  query `opencode.db`, but `sqlite3` was not on PATH on desktop (confirmed via
  `which sqlite3` → NOT FOUND). The lens silently no-ops without it — falling
  through to "no efficiency proposal this run" without surfacing the missing
  dependency. Server/laptop unreachable for PATH check (1Password agent not
  loaded). Fix: `pkgs.sqlite` added to `home.packages` in the opencode
  home-module (`config.nix:522`), committed as `56a667a`. GOTCHAS.md entry
  committed via commit-helper (`97a5fea`).
- Fix (this session): completed the efficiency lens evaluation using python3's
  stdlib `sqlite3` module as a workaround (python3 v3.51.2, always on PATH).
  Session stats: 204 tool calls, $0.00 cost (free model), 524K input tokens,
  45K output tokens. Most common repeated pattern: 9× ad-hoc Python DB query
  scripts (investigation-specific, not a workflow a new tool would collapse).
  Verdict: **no efficiency proposal this run** — the repeated patterns are
  deliberate parallelism, not redundancy. Full runtime verification (agent using
  `sqlite3` CLI) pending rebuild.
- Note: build.md line 113 says "reuse the bun:sqlite pattern in
  `plugins/self-improve-guard.ts`" — this is misleading because `bun` is not on
  PATH either. After the sqlite3 fix, the lens should use `sqlite3` CLI directly.
  build.md is not on the self-improve allow-list, so this wording fix is
  record-only (not committed via commit-helper).

### 2026-09-05 — goals MCP appears unwired on desktop; SUPERSEDED 2026-09-12 by full pipeline decommission
- Lesson: sessions ran where `learning_append` (goals MCP) was not available and
  stranded grounded lessons in chat. Root-caused at the time as "the goals MCP
  server is not registered anywhere — `config.nix` wires only `nix-graph`
  (line 346)". **Correction (2026-09-12, Tier 0 re-check):** the goals MCP IS
  wired on `server` via `modules/home/goals/config.nix` (it asserts
  `my.programs.opencode.mcp.goals`) once `my.programs.goals.enable = true`
  (`configurations/nixos/server/default.nix:53`); it is only absent on hosts
  (like `desktop`) where the goals module isn't enabled — the original
  root-cause claim ("not registered anywhere") conflated the goals-module wiring
  path with opencode's own `config.nix`.
- Fix: **superseded entirely by the 2026-09-12 decommission** of the gated
  triage+promote pipeline (single in-band SELF_IMPROVE checkpoint; audit via git
  log `Self-Improve:` trailer + GOTCHAS/RUN LOG). There are no `learning_*` tools
  and no promoter queue to reach anymore. The `packwiz.nix` `mkChecksumsApp` CWD
  bug fixed in the same session remains a durable fix (absolute `${modpacksDir}/<name>/checksums.json`).

### 2026-09-05 — scoped exception: minecraft pack/packwiz tooling self-improves directly
- Lesson: the RUN LOG convention in `modules/nixos/minecraft-server/opencode/`
  (edit the repo `.ts`/skill + `note=`) predates the §11.4 gating mandate, but
  was being treated as optional — sessions punted lessons to the review queue or
  logged junk ("init"), the marker-append code stacked duplicate `// ## RUN LOG`
  headers in the tool files, and `packwiz-checksums` had no self-improvement
  wiring at all (silently omitting untracked mods from checksums.json).
- Fix: made the checkpoint mandatory in the mc-modpack skill + command, deduped
  the `// ## RUN LOG` marker in every tool's `appendRunLog`, gave
  `packwiz-checksums` a `note=` param plus an automatic untracked-mods guard
  (blocks loudly, self-documents the lesson once), and added this scoped
  exception — everything under `modules/nixos/minecraft-server/opencode/`
  self-improves directly and must NOT be routed through
  `learning_append`/`learning_promote`.

### 2026-08-16 — §11.4: promote is no longer human-only
- Lesson: §11.4 said `learning_promote` "is for Sean or a human-reviewed session,
  never for the agent to call on itself mid-run", but the server guard is
  config-level and the repo has no human-only enforcement — and full-auto
  promotion was the requested direction.
- Fix: added the dedicated `learning-promoter` agent
  (`modules/home/opencode/agents/learning-promoter.md`) as the sole promote-
  capable agent, running headlessly/detached and only on a unanimous harness-
  re-derived triage `agree`, each apply as an isolated commit on its own branch.
  Updated §11.4, `modules/AGENT.md` §13, and all agent/command/skill docs that
  claimed a human was required.

### 2026-08-05 — added self-improvement protocol to the guidance files
- Lesson: `nix-refine` and `nix-doc-audit` improve their own command files after
  each run, but the AGENTS guidance files had no equivalent — so doc drift (stale
  paths, rules that misled sessions) could only be fixed by the manual
  `nix-doc-audit` pass.
- Fix: added §11 Self-Improvement and this RUN LOG. Added matching pointer
  sections + RUN LOGs to `modules/AGENT.md`, `configurations/AGENT.md`, and
  `modules/home/opencode/AGENT.md`.

### 2026-11-12 — efficiency lens: `part` has no `type` column, and the session row can be absent mid-run
- Lesson: §11.4 / `agents/build.md` describe the lens as counting "`part`-table
  tool calls" (`AGENTS.md:517`, then filtered by `type='tool'`). The live schema
  has no such column — `part` is `(id, message_id, session_id, time_created,
  time_updated, data)`, tool calls live inside the `data` JSON — so
  `... and type='tool'` is a hard `no such column: type` error. Separately, this
  run's own session (`$OPENCODE_SESSION_ID`) had **zero** rows in both `session`
  and `part` while it was still running (`opencode.db` was ~6 h stale at
  08:14), so `cost`/`tokens_*`/call counts were simply unavailable, not zero.
- Fix: query `part` with `json_extract(data,'$.type')='tool'` (or count
  `message` rows) and treat an absent session row as "efficiency lens
  unavailable this run" — report that plainly instead of inferring cost or
  inventing a proposal from partial data.

### 2026-11-14 — ensemble teams removed; parallel work is subagents
- Lesson: §5.3 and the "Parallel work" preamble told every agent to load
  `opencode-ensemble` and spawn `team_*` teammates. The plugin was removed (no
  isolated worktrees with subagents), so those instructions pointed at tools
  that no longer exist.
- Fix: §5.3 is now "Upstream Modules" (implement in the upstream checkout, re-pin
  the flake input) and the preamble is "Parallel work with subagents": read-only
  `scout`/`planner`/`reviewer` fan out, `builder`/`qa` are single-writer, full
  rules in `modules/home/opencode/agents/build.md` and
  `modules/home/opencode/skills/subagent-decomposition.md`.

### 2026-11-14 — §2 autowiring makes a flake *output*, not a host import: a new module must be added to `modules/nixos/common.nix`
- Lesson: §2's table (`AGENTS.md:84`, `modules/nixos/(name)/default.nix` →
  `nixosModules.(name)`) reads as "drop the directory in and hosts get it". It
  does not: the output is only a flake attribute, and hosts receive modules
  solely through the explicit `imports` list in `modules/nixos/common.nix`
  (e.g. `./riot-games` at `modules/nixos/common.nix:115`). Enabling a brand-new
  `my.programs.<name>` in `configurations/nixos/desktop/default.nix` failed
  eval with "The option `my.programs.riotGames' does not exist … Did you mean
  `my.programs.steam'", pointing at the host config rather than the missing
  import.
- Fix: after creating a module directory, add `./<name>` to the right section of
  `modules/nixos/common.nix`'s `imports` **before** evaluating the host, and
  treat §2 as the output map only (a flat `(name).nix` file is likewise only an
  output until imported).

### 2026-11-17 — §11.4 "the repo stays manual-push" is false; the lens/guard query a dead table pair
- Lesson: `git-reposync` sets `autoPush = lib.mkDefault true` on a `5m` interval
  (`modules/nixos/common.nix:451`, `:435`), so a self-improvement commit is
  published within ~5 minutes like any other commit — it is not held back. The
  sentence "The repo stays manual-push" (`AGENTS.md:511`, mirrored at
  `modules/home/opencode/AGENT.md:174` and `modules/home/opencode/agents/build.md:80`)
  is therefore wrong. Separately, the efficiency lens at `AGENTS.md:515-520`
  reads `session.cost`/`tokens_*` and the `part` table, but `session`/`part`
  stopped being written on 2026-11-02 — live data is `session_v2`/`session_message`
  — and the guard's `SELECT agent FROM session`
  (`modules/home/opencode/plugins/self-improve-guard.ts:145`) finds nothing, so
  the checkpoint's runtime reminder has been a silent no-op and the lens returns
  NULL/0.
- Fix: treat self-applies as auto-pushed — a bad commit is public in minutes, so
  `git revert` is the net, not "it's only local". The prompt/plugin/lens wording
  fixes are record-only here (`agents/*.md`, `plugins/*.ts` and this section are
  outside the append-only self-apply allow-list); the behavioural trap is
  recorded in `GOTCHAS.md`.

### 2026-11-18 — build prompt audited: guard/lens were reading dead tables; auto-push, citations and allow-lists corrected
- Lesson: the `build` agent prompt promised a runtime guard that could not fire
  (it read `session`/`part`, frozen on 2026-11-02), called the repo
  "manual-push" while `autoPush = true` on a `5m` interval, cited
  `common.nix:424,440` (actual `435`/`451`), and described the commit-helper's
  allow/deny lists imprecisely (whole files, no RUN LOG-section check; only
  opencode's `config.nix`/`options.nix` were denied).
- Fix: guard reads `session_v2`/`session_message`; helper allows
  `modules/AGENT.md`, denies every `config.nix`/`options.nix` by basename, and
  keys the per-session counter by session id; §9.1 (stage new files only),
  §9.2 (architecture & modularity standard) and §11.4 (allow-lists, live lens
  tables, auto-push) are now accurate. `agents/build.md` was updated in place.

### 2026-11-21 — §8: `nix run .#update` is NOT "all flake inputs"
- Lesson: §8's table row says "Update all flake inputs | `nix flake update` or
  `nix run .#update`". The two are not equivalent. `.#update` is nixos-unified's
  `update-main-flake-inputs`, which runs `nix flake update nixpkgs home-manager
  nixos-unified` — exactly the `primary-inputs` list at
  `modules/flake-parts/nixos-flake.nix:30`. It exited 0 and changed nothing when
  the input that needed bumping was `project-zomboid-servers`; plain
  `nix flake update` then moved it (and `nix-minecraft`).
- Fix: bump a non-primary input (PZ, minecraft, sillytavern, …) with
  `nix flake update <input>`; `nix run .#update` is only for the three
  primary inputs, and a silent no-op from it is expected, not a failure.

### 2026-11-21 — `nix flake update` exits 0 and changes nothing when GitHub rate-limits
- Lesson: the §8 update row was run twice this session. The first run printed
  only `unable to download 'https://api.github.com/repos/…/commits/HEAD':
  HTTP error 403 … using cached version` warnings, exited 0 and left
  `flake.lock` byte-identical — including `project-zomboid-servers`, the input
  that needed the bump. `github:` inputs resolve HEAD through api.github.com,
  so an unauthenticated rate limit silently freezes *every* input; "using cached
  version" is the only signal, and it is a warning, not an error.
- Fix: re-run the same command with a token so the lookups authenticate —
  `export NIX_CONFIG="access-tokens = github.com=$(gh auth token)"` (the token
  gh already holds) — then prove it with
  `jq -r '.nodes.root.inputs["<input>"].locked.rev' flake.lock` and not with the
  exit code. Remember the lock indirection (GOTCHAS.md:1962): a bare
  `.nodes.<input>` read can report a stale copy and make a successful update
  look like a no-op.

### 2026-12-09 — §11.4: `moved` is also a closed proposal status, and `just proposals` hides it
- Lesson: this section enumerates the closed statuses as "adopted, stale,
  duplicate, merged, superseded" and says "missing status = open". A proposal
  added the previous day (the `colibri-run` helper) did not appear in
  `just proposals`; grepping the file found `- **Status**: moved` on it
  (`EFFICIENCY-PROPOSALS.md:387`), injected during triage because local-LLM
  engine benchmarking is not nixos-config tooling. `moved` is used 12 times
  in that file and was the only status that hid entries while being absent
  from this list, so the omission reads as "the tool lost my entry".
- Fix: count `moved` as closed too. When an entry is missing from
  `just proposals`, grep the file for its heading and read the
  `- **Status**:` line before concluding the tool or the file is broken.

### 2026-12-09 — `just lens` cannot run on the laptop: `python3` is not on PATH
- Lesson: §11.4 says to run the efficiency lens with `just lens`
  (`AGENTS.md:567`). On the laptop that recipe (`justfile:30-31`) exits 127 with
  `@python3 tools/session-stats.py … / sh: line 1: python3: command not found`
  — the host has no `python3` in `/run/current-system/sw/bin`, so every
  python-backed recipe (`lens`, `resolve-log-conflict`) fails the same way.
  The earlier RUN LOG entry (2026-09-16) claiming "python3 v3.51.2, always on
  PATH" is stale.
- Fix (record-only, `tools/` and `justfile` are outside the self-apply
  allow-list): run the lens queries directly against
  `~/.local/share/opencode/opencode.db` with the `sqlite3` CLI, which *is*
  installed (`/etc/profiles/per-user/seanc/bin/sqlite3`). Use
  `select json_extract(value,'$.name'), count(*) from session_message,
  json_each(data,'$.content') where session_id='$OPENCODE_SESSION_ID' and
  json_extract(value,'$.type')='tool' group by 1;` — the tool name is `name`,
  and `tool`/`type`/`session_id` columns do not exist on `session_message` rows.
  `nix-shell -p python3 --run 'python3 tools/session-stats.py'` is the workaround
  when the full script is wanted.

### 2026-12-09 — host/profile changes drift the host lists in README/STRUCTURE/AGENTS
- Lesson: the top-level docs were stale in exactly the places no check covers.
  The README systems table had no `oracle` row and described the pre-Hyprland
  profile sets (`README.md:31`), the §3.2 tree here listed five hosts and a wsl
  `configuration.nix` (`AGENTS.md:144`), and `STRUCTURE.md`'s laptop block still
  said GNOME/`power.laptop`/`natShare` although
  `configurations/nixos/laptop/default.nix:32` sets
  `desktop.choice = "hyprland"`. `just check-all` validates Nix, not Markdown,
  so this drift accumulates silently.
- Fix: when a host is added or its `my.profiles` / `my.homeProfiles` change,
  update in the same commit: the host row in `README.md` §Systems, the
  `configurations/nixos/<host>/` block in `STRUCTURE.md`, and the §3.2 tree plus
  §4.2 home-profile table in `AGENTS.md`.

### 2026-12-14 — `just gotcha` also fails 127 on the laptop (python3 missing)
- Lesson: §Required Reading says to search `GOTCHAS.md` with
  `just gotcha <regex>` (`AGENTS.md:30`), but the recipe shells out to python3
  (`justfile:75`) and on the laptop (no python3 on PATH) exits 127; the earlier
  2026-12-09 RUN LOG entry named only `just lens`. Wrapping it in `2>/dev/null`
  hides the failure so the search silently looks like "no matches".
- Fix: on the laptop search with `grep -ni '<pattern>' GOTCHAS.md` (or run the
  script via `nix-shell -p python3 --run 'python3 tools/gotcha.py <pattern>'`);
  a 127 exit means the search never ran, not that GOTCHAS has no entry.

### 2026-12-20 — Nix indented strings: JS/shell `''` empty strings break the enclosing `''` string and make `nixpkgs-fmt` mangle the file
- Lesson: while adding inline JS to `modules/nixos/proxy/dashboard.nix`
  (`dashboard.nix:237`, a Nix `''` indented string), JS empty strings written as
  `''` (`return '';`, `cards.join('')`, `(meta ? … : '')`) are Nix escape
  sequences inside an indented string, not two JS quotes — the string was cut
  short, and `nixpkgs-fmt` then "reformatted" unrelated regions (dedenting
  existing JS/HTML and mangling untouched `let` bindings). The committed file was
  fmt-clean before the edit, so this was our escape mistake, not formatter
  damage.
- Fix: inside Nix `''` strings write JS/shell empty strings as `""` (and use
  `''${` for a literal shell `${`, `'''` for a literal `''`). After touching a
  Nix file that embeds HTML/JS/shell in an indented string, run
  `nixpkgs-fmt --check <file>` and inspect `git diff` — if unrelated regions were
  reformatted, restore from HEAD, fix the offending `''`/`${` sequences, and
  reapply your edit.

### 2026-12-23 — CI/CD workflows archived; `.github/workflows/` no longer exists
- Lesson: all 14 workflows and the workflow README were moved to
  `archive/github-workflows/` (commit `46c02b5b`), so every active-CI reference
  in the guidance is now stale: the §8 table row still says
  `ci.yml matrix: laptop/server/wsl` (`AGENTS.md:409`), and the local-act
  consumers point at the deleted path (`modules/flake-parts/act.nix:31`,
  `justfile:251`). Before rebuilding, do not trust those paths; the old
  architecture is documented in `archive/github-workflows/README.md` and the
  archive note in `archive/github-workflows/ARCHIVED.md`.
- Fix: when adding the fresh workflows, re-point `act.nix`/`justfile` and this
  §8 row at the new workflow files; until then `just act*` and `nix run .#act`
  fail on the missing `-W` path, and the branch-per-host auto-merge loop
  (`merge-per-host.yml`, archived) no longer runs.


### 2026-12-23 — CI/CD rebuilt on opencode-ci; workflow names changed, stale refs remain
- Lesson: the fresh CI/CD landed (commit `936cf946`, merged to `master` via PR
  #239): `.github/workflows/{ci.yml,opencode-ci.yml,opencode-scheduled.yml,opencode-failure-review.yml,release-digest.yml,upstream-receive.yml,upstream-setup.yml}`
  plus `.opencode-ci.json`. `CI` is green on `master` (static checks, flake +
  per-host eval, nixtests). This session's onboarding also created the
  `production`/`pr-review` environments, repo variables, upstream/failure
  labels, org App var/secret repo access, and an opencode-ci
  `repo-connect.toml` subscriber PR (#105, auto-merged).
- Fix: the earlier entry's re-point work is still open — `act.nix`/`justfile`
  still target `.github/workflows/local-verify.yml`
  (`modules/flake-parts/act.nix:31`, `justfile:251`),
  `git-staging-commit-push.md` still lists `smart-ci.yml`/`local-verify.yml`
  (`modules/home/opencode/skills/git-staging-commit-push.md:199`), and the §8
  `ci.yml matrix` wording (`AGENTS.md:409`) no longer matches `ci.yml` (it
  evaluates all six hosts in a loop, `.github/workflows/ci.yml:98`). Until
  the workflows are re-pointed, trust the new workflow files, not the old
  names. The rebuild's two behavioural traps (widevine IFD + `--no-build`, and
  opencode-ci Console OIDC `invalid_grant` for new repos) are in `GOTCHAS.md`.
