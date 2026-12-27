# modules/home/opencode/AGENT.md

> **Scope:** OpenCode AI coding agent configuration
> **Module:** `my.programs.opencode`

---

## Module Purpose

Configures [OpenCode](https://opencode.ai), an AI coding agent for the terminal,
with support for 15+ LLM providers and custom skills, tools, and agents.

---

## Directory Structure

```
modules/home/opencode/
├── default.nix      # Import manifest
├── meta.nix         # Machine-readable metadata
├── options.nix      # Option declarations (my.programs.opencode.*)
├── config.nix       # Main implementation
├── caelestia.nix    # Caelestia dynamic theme template + CLI theme selection
├── caelestia-theme.json  # Caelestia template for the OpenCode V2 theme
├── notifications.nix # Chat-completion desktop notification option + libnotify
├── desktop.nix      # OpenCode desktop entry + hicolor icon
├── opencode.svg     # OpenCode application icon
├── providers.nix    # LLM provider configuration logic
├── providers.md     # Provider documentation
├── tests.nix        # Module tests
├── README.md        # Human documentation
├── AGENT.md         # This file
├── agents/          # Custom agent prompt definitions (researcher.md)
├── commands/        # Custom slash-command definitions (nix-refine.md, ...)
├── skills/          # Custom skill definitions
├── plugins/         # Local opencode plugins
└── tools/           # Local MCP tool definitions
```

---

## Key Options

| Option | Purpose |
|--------|---------|
| `enable` | Enable opencode |
| `notifications.enable` | Send desktop notification when a primary chat completes (default `true`) |
| `model` | Default model (provider/model-id) |
| `*.keyFile` | API key files for cloud providers |
| `ollamaModels` | Local Ollama models to register |
| `skills` | Custom skills for opencode |
| `tools` | Custom tools for opencode |
| `agents` | Custom agent configurations |
| `mcp` | MCP server configurations |

---

## Skills System

Skills provide context-aware instructions to opencode for specific tasks.
They are stored in `$XDG_CONFIG_HOME/opencode/skills/<name>/SKILL.md`.

### Available Skills

| Skill | Description |
|-------|-------------|
| `git-repo-management` | Git repository management patterns, gitreposync service |
| `deploy-workflow` | Deploying NixOS via nixos-anywhere, Ventoy USB, and related tools |
| `docker-management` | Docker/Podman containers, Ollama, and OCI tooling |
| `module-development` | Creating modules following repo conventions |
| `module-extraction` | Auditing for extraction candidates, extracting modules to standalone repos, update workflow |
| `model-selection` | Looking up LLM models by pricing/capabilities (OpenCode Go & beyond) |
| `nixos-configuration` | Working with this NixOS configuration repository |
| `subagent-decomposition` | Splitting work across parallel subagents: read-only fan-out, one-writer rule, memory budget |
| `self-improvement` | The SELF_IMPROVE checkpoint: lesson capture, allow/deny lists, commit-helper, `just lens`, proposal triage |
| `secrets-management` | Managing agenix-encrypted secrets |
| `testing-patterns` | Writing and running tests |
| `windows-integration` | Windows dual-boot, DSC, unattended installs via Ventoy |
| `helium-browser` | Inspecting/driving the live Helium browser over CDP (chrome-devtools MCP) |

### Adding New Skills

Add skills via the `my.programs.opencode.skills` option:

```nix
my.programs.opencode.skills.my-skill = ''
  # SKILL.md content here
  # Describe patterns, conventions, and tasks
'';
```

Skills should follow the [OpenCode skills documentation](https://opencode.ai/docs/skills/).

---

## Provider Categories

### SDK-based (env-var keys)
- OpenAI, Anthropic, Google, Groq, Mistral, xAI, DeepInfra

### OpenAI-compatible (file substitution)
- Together, OpenRouter, Fireworks, Cerebras, Clarifai

### First-class (auth.json only)
- OpenCode Go, OpenCode Zen

### Local
- Ollama

---

## Integration Points

- **agenix**: API keys read from age-encrypted secrets
- **home-manager**: User environment and config files
- **MCP**: Model Context Protocol servers for extended capabilities
- **Subagents**: parallel fan-out through opencode's built-in `subagent` tool
  (`my.programs.opencode.agents`)

---

## Subagents (parallel work)

The opencode-ensemble plugin — teams, worktrees, task boards and Agent Spaces —
is retired. Parallelism is opencode's built-in `subagent` tool, and the agents
come from `my.programs.opencode.agents`:

| Agent | Mode | Permissions | Use for |
|---|---|---|---|
| `scout` | subagent | read-only | locating files, call sites, subsystem mapping |
| `planner` | subagent | read-only | recon → ordered task list with file ownership |
| `builder` | subagent | edit + bash | one file-scoped slice at a time |
| `qa` | subagent | edit + bash | writing/running tests, reproducing failures |
| `reviewer` | subagent | read-only | diff review: correctness, missed tests, risk |

**Subagents share the working tree.** There is no worktree isolation and no
merge step, so only one writer (`builder`, `qa`, or the lead) may run at a time,
and each slice is committed before the next writer starts. Read-only agents
(`scout`, `planner`, `reviewer`) fan out freely. Concurrent Nix builds are still
the OOM hazard: waves of 2, one eval at a time, `free -h` first.

Full guidance: `skills/subagent-decomposition.md`.

---

## Conventions

1. **Never commit API keys**: Always use `keyFile` options with agenix
2. **Prefer local models**: Ollama for privacy-sensitive work
3. **Use skills for repo patterns**: Document conventions in skills
4. **Agent permissions**: Restrict `plan`/`explore` agents, allow `build`
5. **Self-improving agents**: Agent prompts that want to learn from runs use the
   `SELF_IMPROVE` toggle + RUN LOG pattern (see `agents/researcher.md`, mirroring
   `commands/nix-refine.md`); scope `edit` permission to the agent's own file.
6. **Clarity first**: follow the architecture standard in `AGENTS.md` §9.2 —
   one concept per unit, inherit rather than copy, stable public seams, layout
   mirrors the domain.

---

## Self-Improvement — single in-band checkpoint

Self-improvement is now a **single in-band, per-response checkpoint** run by the
checkpoint-carrying primary agents (`build`, `researcher`) — there is no separate
review/promotion pipeline, no `learning_*` MCP tools, no queue, and no `opencode
serve` / watcher infra anymore (decommissioned 2026-09-12).

- The checkpoint (`SELF_IMPROVE=true` in `agents/{build,researcher}.md`) runs after
  every response/task: it captures grounded run lessons and, for a lesson targeting
  an allow-listed guidance file (GOTCHAS.md / opencode skill+command RUN LOGs /
  module `AGENT.md` RUN LOGs), applies the append-only edit as its **own** commit.
  `researcher` is read-only and therefore record-only.
- Every self-apply goes through the **mechanical commit-helper**
  (`tools/self-improve-commit.sh`) instead of raw `git commit`. The helper enforces
  (a) every cited path exists and any `:line` is within the file, (b) path
  allow-list (`GOTCHAS.md`, `AGENTS.md`, `configurations/AGENT.md`,
  `modules/AGENT.md`, `modules/**/AGENT.md`,
  `modules/home/opencode/{skills,commands}/*.md`, `EFFICIENCY-PROPOSALS.md`) and
  hard deny-list (`modules/nixos/{secrets,proxy,disko}/`, `modules/nixos/network*`,
  every `config.nix`/`options.nix`), (c) append-only diff shape, and (d) the
  Decision-3 rate caps
  (`my.programs.opencode.selfImprove.maxCommitsPerSession`/`maxCommitsPerDay`,
  default `null` = uncapped; the session counter resets between sessions); on any
  failure it leaves the edit unstaged.
- The `self-improve-guard` plugin (loaded unconditionally when opencode is enabled,
  NOT gated behind `my.programs.goals.enable`) reminds a `build`/`researcher`
  session if it skipped the checkpoint.
- Audit trail: each self-apply is its own commit with a `Self-Improve:` trailer;
  `git log --grep="Self-Improve:"` + GOTCHAS.md are the audit trail; `git revert`
  is the rollback net. The commit is auto-pushed within ~5 minutes like any other
  (`autoPush = true`, `5m` interval), so treat it as public.

**Decoupled from `goals`:** the checkpoint + guard run wherever opencode runs
(`desktop`, laptop, `server`) regardless of `my.programs.goals.enable`; the goals
module is now scoped to the personal/CV DB only.

## Self-Improvement

Follow the self-improvement protocol in `../../../AGENTS.md` §11: at the end of
every session, fix anything in this file that misled you, went stale, or is
missing — grounded in what actually happened this session or exists in the repo
now, never aspirational. Record each applied change in the RUN LOG below.

## RUN LOG

### 2026-08-18 — replaced tmux with opencode serve for promoter watcher (v2)
- Lesson: the tmux-based watcher was fragile: send-keys timing was race-prone,
  zombie detection relied on heuristics (shell prompt detection), completion
  detection regex-matched log output, and the 10s PROMPT_DELAY was a guess.
  The `opencode serve` command provides a persistent headless server that the
  watcher can talk to via `opencode run --attach` — eliminating all tmux
  fragility while preserving the ensemble workflow.
- Fix: rewrote `learning-promoter-launcher.py` to use `opencode serve` +
  `opencode run --attach --auto --format json` instead of tmux send-keys.
  Added `opencode-serve` systemd user service (persistent headless server).
  Replaced tmux-specific options (`promptDelay`, `promptRetries`, `logDir`)
  with serve-based options (`servePort`, `serverPassword`, `promotionTimeout`,
  `stalenessThreshold`, `commandTimeout`). Added stale-learning reconciliation
  (force-rejects never-triaged learnings beyond threshold). Added promotion
  timeout tracking via state file. Updated `learning-promote.md` and
  `learning-promoter.md` docs. Removed tmux from home.packages.

### 2026-08-17 — two-agent promote model + auto-merge + tmux-TUI launch (revised above)
- Lesson: the "single promote-capable agent, detached/headless, no auto-merge"
  model above went stale after the owner asked for a fully no-human loop: build
  was granted `goals_learning_promote`, the promoter started auto-merging, and
  `opencode run` proved unable to host the promoter (disposes the lead instance
  at turn end, aborting async reviewers).
- Fix: `build` + `learning-promoter` are both promote-capable; the `tests.nix`
  Decision-1 assertions were revised to allow both and deny every triage role;
  accepted learnings auto-merge into `server`; the promoter now runs from a
  persistent tmux TUI (see `agents/learning-promoter.md` and
  `commands/learning-promote.md` for the launch steps). Rewrote the promotion
  section above to match.

### 2026-08-18 — learning-promoter watcher improvements
- Lesson: the watcher had several gaps: 5min timer interval meant slow crash
  recovery, tmux send-keys was fire-and-forget with no completion detection,
  zombie sessions weren't cleaned up, and crashed sessions left partial verdicts
  that blocked the queue.
- Fix: reduced timer to 1min default; added tmux pipe-pane structured output
  logging with completion signal detection; added post-crash verdict
  reconciliation (force-rejects partial learnings); improved zombie detection
  to also check for 'crush' in pane output; added LOG_DIR option for log
  location; updated learning-promote.md docs.

### 2026-08-16 — added automated full-auto learning promotion (learning-promoter)
- Lesson: promotion of proposed agent learnings was documented as human-only,
  but the `learning_promote` server guard is config-level, not server-enforced —
  no identity check. There was also no tool that read `review_verdicts` back, so
  neither triage-review nor a promoter could see verdicts.
- Fix: added the `learning-promoter` agent (`agents/learning-promoter.md` + the
  `learning-promote` command) as the single promote-capable agent, kept the
  three-role re-derivation triage gate, applied each accepted learning to an
  isolated revertible branch, and extended `learning_query` to return each
  learning's `review_verdicts`. Added `tests.nix` assertions enforcing that
  exactly one agent may allow `goals_learning_promote`. Documented the pipeline
  in this file and updated the human-only claims in `AGENTS.md`, `modules/AGENT.md`,
  `researcher.md`, `build.md`, `nix-refine.md`, `nix-doc-audit.md`,
  `triage-review.md`, and `mcp_server.py`.

### 2026-08-07 — moved researcher agent into the module as a self-improving prompt
- Lesson: the `researcher` subagent lived only in the project-level
  `.opencode/opencode.json` (inline read-only prompt), inconsistent with every
  other agent being defined in `my.programs.opencode.agents`. It had no way to
  learn from runs, unlike the self-improving command files.
- Fix: added `agents/researcher.md` (research guidelines + `SELF_IMPROVE`
  toggle + RUN LOG, mirroring `nix-refine`), wired it as
  `my.programs.opencode.agents.researcher` with `edit` scoped to its own file,
  and removed the now-duplicate `.opencode/opencode.json`.

### 2026-08-05 — added self-improvement protocol
- Lesson: this file had no mechanism for sessions to record guidance fixes, so
  opencode/agent-convention drift could accumulate unnoticed.
- Fix: added this section pointing to the root `AGENTS.md` §11 protocol and a RUN
  LOG for dated entries.

---

### 2026-10-22 — registering a space for an already-wrapped upstream is three edits, and the branch matters

- Lesson: registering the SillyTavern fork as an Agent Space looked like a
  one-line addition under `my.programs.opencode.ensemble.spaces`
  (`modules/nixos/homeManager/config.nix`), but the repo has two more places
  that assert the same fact and both were stale:
  `modules/nixos/sillytavern/meta.nix` said "No ensemble space is registered
  for this upstream", and its README repeated the sentence.
  `modules/home/opencode/tests.nix` enforces `upstream.space ∈ ensemble.spaces`,
  so the config entry alone would have left a module whose `meta.nix` still
  claimed the opposite. The `space` key also has to be added to the `upstream`
  block itself — without it the test has nothing to check.
- Operational trap: `autoUpdateFlakeInput` runs
  `nix flake lock --update-input <input>` in the LEAD's directory, and the
  plugin only does it for a space whose tree is clean and fully pushed. A
  `github:owner/repo` input resolves that repo's DEFAULT branch, and this fork
  defaults to `release` — so upstream work must be merged into `release` (or
  the pin moves to the old commit and the update silently does nothing).
- Fix: registered the space with `flakeInput = "sillytavern"` +
  `autoUpdateFlakeInput = true`, added `space = "sillytavern"` to meta.nix and
  rewrote the README note. Verified the rendered
  `~/.config/opencode/ensemble.json` lists the space; the plugin reads that
  file once at process start, so only sessions started after the switch see it.

### 2026-11-02 — opencode 2.2.1: V1 config still loads, but plugins, custom tools and `opencode web` do not

- Lesson: nixpkgs moved to opencode 2.2.1. V2 keeps reading V1 `agent`/`provider`/`permission`/`mcp`
  shapes (so the rendered `opencode.json` still loads), but three V1 surfaces this module
  relies on are silently dead:
  (1) local plugin entrypoints — `plugins/self-improve-guard.ts:116` and
  `plugins/copylast.ts:3` still named-export a V1 `Plugin = async …`; the server log says
  "Plugin must export a default definition with an id and an effect or setup function".
  `opencode plugin list` still lists them, so only the log reveals the failure. The vendored
  ensemble plugin works because it default-exports `{...define({id:"ensemble",setup}), server}`.
  (2) custom tools — `tools.opencode-models` (`config.nix:351`) and the other seven
  `~/.config/opencode/tools/*.ts` files no longer appear in the model tool catalog (verified by
  asking a `run` session to enumerate its tools). V2 registers tools via a plugin's
  `ctx.tool.transform`, not by scanning HM's `tools/` directory.
  (3) `opencode web` — the subcommand is gone in V2 (exit 1 + root help), so the
  `opencode-web` unit (`modules/nixos/opencode-web/config.nix:81`) restart-loops under
  `Restart=on-failure`. Use `opencode serve --hostname … --port …` instead;
  `OPENCODE_SERVER_PASSWORD` still works as the password (or use `OPENCODE_PASSWORD`).
- Also verified: V2 ignores `tui.json` (repo still sets `tui.theme` at
  `modules/nixos/homeManager/config.nix:338`; home-manager now has `programs.opencode.cli`),
  accepts but does not run `lsp` (so `enableLsp`/`nixd` no longer buys diagnostics), and keeps
  agent `temperature`/`top_p` but does not send them (use model variants with `#id` instead).
- Fix/next: port both local plugins to the default-export V2 shape (ensemble fork is the
  template), move the eight tools into a plugin using `ctx.tool.transform`, switch the web
  service to `opencode serve`, write `cli.json` declaratively, and replace `enableLsp` with a
  formatter/check command or drop it.

### 2026-11-02 — applied the OpenCode 2 migration

- Applied: local plugins now default-export `{ id, setup(ctx) }`
  (`plugins/copylast.ts:55`, `plugins/self-improve-guard.ts:115`); the generated
  `nixos-tools` plugin registers the eight tools through `ctx.tool.transform`
  (`config.nix:154`). Critical trap: the plugin is copied into the Nix store, so
  a relative `../tools/x.ts` import resolves next to the *store copy* and fails;
  resolve `$XDG_CONFIG_HOME/opencode/tools/x.ts` at runtime instead
  (`config.nix:172`).
- Also: `opencode-web` runs `opencode serve`
  (`modules/nixos/opencode-web/config.nix:82`), the CLI reads
  `cli.theme.name = "stylix"` (`modules/nixos/homeManager/config.nix:338`),
  policies moved to the native top-level key (`config.nix:289`),
  `update = "disable"` is the default for the Nix-managed binary, and
  `enableLsp` is now inert.
- Verified: the HM generation builds, an isolated V2 server loaded all four
  plugins and registered all eight tools (including `nix-eval`), and
  `opencode serve` starts the web/API server. The live shared service still
  needs `opencode service restart` to load the new plugins/tools — it was
  started before activation and its watcher tried the GC'd old store paths.
  `my.programs.opencode.serviceStaleGuard` now handles that automatically for
  future switches (fingerprint marker consumed on the next session start);
  the one-off restart for the already-running service is still manual.

### 2026-11-14 — config canonicalized to native V2 shapes; build-time schema validation

- Why: opencode 2.3.0 (2026-11-13) landed with the same deprecated-key set the
  pinned 2.2.5 already carried (`$out/share/config.json`, 19 deprecated
  top-level keys). The module still emitted `agent`, `provider`, `permission`,
  `plugin`, `mcp.<name>` and the `autoupdate`/`small_model`/`snapshot`
  singletons — V1 aliases that are "supported but quiet" and will age out.
- Emitted shapes now: `agents` (`system`/`disabled`/`permissions`),
  `providers` (`package = "aisdk:…"`, `settings`), `plugins`, `mcp.servers`
  (`disabled` + `{catalog,execution}` timeout), `snapshots`, and one ordered
  `permissions` array built by `mkPermissionRules` (`config.nix:285`) with the
  V1 action renames bash→shell, task→subagent, write/patch→edit.
- Dead config removed: agent `temperature`/`top_p` are never sent by V2 (agent
  `request.body` is kept but unused — docs migrate-v1 §agents), so the five
  default agents no longer set them and `mkAgentConfig` drops the keys; the
  options remain documented as inert. `autoupdate` now maps onto `update`
  (`true`→`"notify"`, never `"auto"` — the install is Nix-owned), which also
  fixes the old bug where `settings.update = "disable"` silently overrode it.
  `smallModel` → `agents.title.model`; `snapshot` → `snapshots`.
- Validation gap closed: `opencodeGated` is a `writeShellScriptBin` and dropped
  `passthru`, so HM's `programs.opencode.validateFiles` could never be enabled.
  The wrapper now re-exports `passthru.jsonschema` (`config.nix:176`) and the
  module turns on `validateFiles.{config,cli}` — `check-jsonschema` runs at
  build time against the schema shipped by the configured package.
- `session.verbosity` pinned to `medium` in the `cli` layer (`config.nix:747`):
  2.3.0 defaults it to `low`, collapsing each tool/thought run into one row.
- Verified: rendered settings for desktop/laptop/minimal/oracle/server/wsl all
  validate against the 2.2.5 schema with `check-jsonschema`; the generated
  `home-manager.json` derivation builds (validation included); nixtests 63/63.
  `tests.nix` assertions/smoke script now read `providers.*.settings`,
  `mcp.servers`, `agents.title.model` and `snapshots`, and a shape guard fails
  the eval if a V1 `agent`/`permission` key reappears.
- Not done here: the 2.3.0 binary itself waits for the nixpkgs bump (HEAD had
  2.2.6 on 2026-11-14; a local override needs a new src hash **and** a new
  fixed-output `node_modules` hash). On that bump run `nix run .#nixtests-run`,
  a live `subagent` spawn (each roster agent loads + `scout` returns a report),
  and the `part`-table smoke test — the ensemble plugin that used to need
  FORK.md verification is gone (see the 2026-11-14 RUN LOG entry).

## See Also

- `modules/nixos/gitreposync/` - Git repository sync service
- `modules/home/core/git.nix` - Git configuration
- [OpenCode Docs](https://opencode.ai/docs/)

### 2026-11-14 — removed opencode-ensemble; subagents replace teams
- Lesson: the vendored ensemble fork, the teams dashboard and Agent Spaces were
  the repo's only parallel-writer mechanism, but they also brought a fork to
  re-verify on every opencode bump (FORK.md §3), a dashboard with no auth, and
  a model-sync lever (`--sync-ensemble`) whose project file had to be mutated
  imperatively. Subagents cover the part that mattered (read-only fan-out,
  review, tests) without any of it.
- Fix: deleted `fork.nix`, `vendor/`, `patches/`, `FORK.md`, the two skills,
  the two ensemble nixtests and `tools/revendor-opencode-ensemble.sh`; removed
  `my.programs.opencode.ensemble`, the `ensemble.json` render and
  stale-guard fingerprint entry, `modelFallback.syncEnsembleProjectFile` +
  `repoDir`, and the proxy/opencode-web `dashboard.ensemble` options.
  `my.programs.opencode.agents` now defines `scout`/`planner`/`builder`/`qa`/
  `reviewer`, with the one-writer rule documented in
  `skills/subagent-decomposition.md`. Six module `meta.nix` files dropped
  `upstream.space`.
- Remaining risk: subagents share the working tree, so parallel writes are
  impossible by design; the guard is the roster's permissions (only `builder`/
  `qa` may edit) plus the one-at-a-time rule. The opencode bump checklist no
  longer needs FORK.md §3, but still needs the `part`-table smoke test.

### 2026-11-18 — guard/lens moved to the live session tables; helper + prompt corrected
- Lesson: a prompt audit found the checkpoint's runtime guard silent since the
  storage migration — `plugins/self-improve-guard.ts` read `agent` from `session`
  and the transcript from `part`, both frozen on 2026-11-02 (live:
  `session_v2`/`session_message`). The prompt also claimed manual-push (false:
  `autoPush = true`, `5m`), cited stale `common.nix` lines, and described a
  "per-session" cap that was one never-reset counter file.
- Fix: guard now reads `session_v2` + `session_message` (safe fallbacks, missing
  tables = no rows); helper allows `modules/AGENT.md`, denies any
  `config.nix`/`options.nix` by basename, and keys the session counter by id
  (resetting between sessions, `OPENCODE_SESSION_ID` accepted); `agents/build.md`
  gained the engineering standard (§9.2 pointer) and corrected guards/lens text.
  GOTCHAS.md carries the behavioural trap + fixes.

### 2026-12-07 — the "2.3.0 waits for the nixpkgs bump" note is stale
- Lesson: the V2 migration section says the 2.3.0 binary "waits for the
  nixpkgs bump (HEAD had 2.2.6 on 2026-11-14)" (`AGENT.md:379`), which reads as
  "the pinned package is still 2.2.6" and invites a manual src/node_modules
  hash override. It is done: `/etc/profiles/per-user/seanc/bin/opencode`
  resolves to `/nix/store/yjh711a620yrd5783z03nkmn7p06l58d-opencode-wrapped-2.3.0`
  and `opencode --version` prints 2.3.0 (system-728, built 2026-12-05).
- Fix (append-only note; the section itself is historical): start the opencode
  bump checklist from "2.3.0 is live, upstream latest is 2.4.5" and do not
  re-pin a local override for 2.3.0.

### 2026-12-09 — the directory tree and skill table in this file lag the module; read the tree, not this map
- Lesson: a tooling audit comparing this file with the actual module found the
  Directory Structure (`AGENT.md:15-35`) omits `fallback.nix`, `usage.nix`,
  `theme.nix`, `options.md`, `key-toggle.sh`, `model-select.sh`/`.jq` and
  `snapshot-roll.sh`, and still annotates `agents/` as `(researcher.md)` although
  `build.md` lives there too. The Available Skills table (`AGENT.md:57-72`) lists
  12 of the 17 files in `skills/` (missing `ci-monitoring`,
  `git-staging-commit-push`, `mcp-server-management`, `music-playlists`,
  `network-security`). The checkpoint paragraph (`AGENT.md:165`) calls
  `researcher` "read-only and therefore record-only" while
  `config.nix:534` grants it `edit` on its own prompt, and
  `AGENT.md:186-188` says the checkpoint runs on "`desktop`, laptop, `server`"
  although `my.programs.opencode.enable` is `mkDefault true` for every host
  (`modules/nixos/homeManager/config.nix:142`). This file also carries two
  `## Self-Improvement` headings (`AGENT.md:154`, `AGENT.md:190`), so a reader
  cannot tell which one is current.
- Fix (append-only note; the tables are prose and this entry cannot rewrite
  them): treat `modules/home/opencode/config.nix` plus
  `ls modules/home/opencode/` as the source of truth for what the module ships,
  and update the tree/table in the same commit that adds a file or skill — the
  map is documentation, not a manifest.

### 2026-12-11 — a repo skill needs a config.nix line; `skills/*.md` is not discovered
- Lesson: adding `skills/helium-browser.md` was not enough — the repo's
  `skills/` directory is plain files, and opencode only receives what
  `config.nix` maps into `my.programs.opencode.skills`. The module's
  "Adding New Skills" section shows the option but a repo author can reasonably
  assume the directory is scanned; it is not. This run added the file and then
  had to add `skills.helium-browser = builtins.readFile
  ./skills/helium-browser.md;` at `modules/home/opencode/config.nix:568`.
- Fix: when adding a repo skill, (1) write `skills/<name>.md` with the YAML
  frontmatter, (2) add the `skills.<name>` line to the defaults in
  `config.nix`, and (3) update the Available Skills table here and the Default
  Skills table in `README.md` (documentation only, still worth keeping in
  sync). Verify with `nix eval` on `my.programs.opencode.skills.<name>` or by
  checking the rendered `~/.config/opencode/skills/<name>/SKILL.md`.

### 2026-12-14 — `builtins.readFile` installs a skill as ONE file, so companions do not ship
- Lesson: every skill is wired as `builtins.readFile ./skills/<name>.md`
  (`modules/home/opencode/config.nix:551`) and renders to a single
  `~/.config/opencode/skills/<name>/SKILL.md` (the 2026-12-11 entry at
  `modules/home/opencode/AGENT.md:462`). A skill that needs a file *beside* it —
  a measurement script it must actually execute — therefore cannot be shipped
  this way: the script never reaches the skill directory, and the skill degrades
  into reasoning over numbers it does not have. The option itself accepts a path
  as well as inline text (`modules/home/opencode/options.nix:784`,
  `types.attrsOf (either lines (either path str))`), so a multi-file skill has an
  expressible shape that a rendered single file does not.
- Fix: keep `builtins.readFile` for prose-only skills; for a skill with
  companions, ship a directory (`skills/<name>/SKILL.md` + `scripts/…`) and wire
  the path. Independently of the wiring, have such a skill **fail loudly** when
  its script is absent rather than silently skipping the step — an unmeasured
  pass presented as measurement is worse than an honest refusal.

### 2026-12-27 — model-id routing must also feed the nixtest chain fixture
- Lesson: adding the transparent `futureAgiRoute` model rewrite changed the
  rendered fallback chains, but `realChains` in `modules/flake-parts/nixtest.nix`
  read the raw `modelFallback.chains` option value, so the decision-log test
  still expected the unrouted `opencode-go/deepseek-v4.1-flash` rung while
  `fallback.nix` rendered `future-agi/deepseek/deepseek-v4.1-flash-1214`. A
  model-routing change has two outputs (the default/agent config and the chain
  JSON) and the live-chain test fixture must be derived through the same
  render-time transform.
- Fix: keep one shared routing helper (`modules/home/opencode/routing.nix`)
  imported by `config.nix`, `fallback.nix` and `nixtest.nix`; apply `.chain` in
  `nixtest.nix` before passing `realChains` to tests, and assert the routed
  skipped model id in `tests/opencode-model-fallback_test.nix`.
