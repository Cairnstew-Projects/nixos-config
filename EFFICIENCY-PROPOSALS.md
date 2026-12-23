# EFFICIENCY-PROPOSALS.md — Efficiency-lens proposals (record-only)

Proposals from the self-improvement checkpoint's **efficiency lens** land here.
This file is the counterpart to `GOTCHAS.md`/RUN LOGs, but is **proposal-only**:
an entry names a tool/skill/command/config idea that would collapse a genuinely
repeated pattern, cites the quantitative evidence (tool-call counts / token / cost
from the proposing session's own `opencode.db` row), and is **never built in the
session that wrote it**.

Rules:
- Append-only; one proposal per entry, newest last. Never build the proposed
  thing in-session (the efficiency lens only records).
- **Check this file first.** If an entry already covers the idea, cite it and say
  whether this session confirms or contradicts it — do not append a duplicate
  (there are already re-confirmations for `module-eval` and `session-stats`).
- Entries go through `tools/self-improve-commit.sh` (allow-listed here) — the
  same mechanical evidence/append-only checks apply; evidence is the DB query
  output rather than a `file:line`.
- Proposals are ideas for a human (or a future session) to act on, not
  commitments. Anything ultimately adopted is built as normal task work, not via
  this log.
- **Status convention:** each entry carries a `- **Status**: …` line. Missing =
  `open`. Closed prefixes are `adopted`, `stale`, `duplicate`, `merged`,
  `superseded`, `moved` (belongs in another repo) and `deferred` (real, but not
  in the current top-10). Keep the open count under the cap (10) — `just
  proposals` lists what is open and warns above it. An entry that is adopted or
  closed stays in the file for the audit trail; it just stops being open.

---

## 2026-09-22 — one-shot `git-commit` opencode command to collapse the 96-bash-call commit workflow

- **Status**: adopted — `modules/home/opencode/commands/git-commit-push.md` (2026-09-22 workflow, later RUN LOG fixes applied in place).

- **Idea**: a repo `git-commit` command (modules/home/opencode/commands/) that runs the whole commit workflow — status → `nix fmt` → stage (secrets-guard) → diff review → prefix commit → `nixpkgs-fmt --check`/`nix flake check --no-build` → push → `ci-monitor watch` — as one invocation with interactive confirmation gates, instead of the agent hand-executing every step.
- **Evidence** (this session, `ses_f35510bb6ffelx0M1mWsyMujXg`, via `opencode.db`): 96 `bash` tool calls vs 7 `read` + 5 `edit`; cost $0.108 / 241K input / 48K output tokens. The dominant repeat cluster: `git status`/`git diff` (8+), `nixpkgs-fmt`/`nix shell nixpkgs#…` wrappers (5+), `git rebase --continue` + conflict grep/edit rounds (3 conflicts → ~12 calls), `gh run list`/`ci-monitor` + `export GH_TOKEN=…` bootstrap (6+). A command encoding the workflow + conflict-resolution loop (grep markers → keep-HEAD resolution → `GIT_EDITOR=true rebase --continue`) and the `GH_TOKEN`-from-ragenix bootstrap would collapse these into few calls per commit and make the pre-push gates deterministic instead of rediscovered each session.
- **NOT built this session** (proposal-only). Note: the workflow's `nixpkgs-fmt`/`python3` PATH assumptions are stale on laptop — either the command must run tools via `nix shell nixpkgs#…` or the home-module should add them to `home.packages` (cf. GOTCHAS.md:1091).

---


## 2026-09-25 — single-suite nixtest scoping recipe to collapse repeated full-suite runs while iterating one test
- **Status**: adopted — `just nixtest-only <suite>` / `nixtest-list` (`tools/nixtest-filter.py`), 2026-12-09; runs the named suites only instead of the full 61-test sweep.

- **Idea**: a `just nixtest <suite-regex>` recipe (in `justfile`) — or at minimum a documented one-liner in `modules/flake-parts/nixtest.nix` — that runs `nix run .#nixtests-run -- -s '<everything-else-regex>'` so an agent iterating one suite (e.g. `fork-tests`) doesn't re-run the whole 6-suite/14-test runner. nixtest only ships `-s/--skip` (verified `nix run .#nixtests-run -- --help`; no positive filter), so the recipe must invert the regex; a suite filter would be: `-s 'core|model-fallback|select|slices'` to run only fork+vendor suites.
- **Evidence** (this session `ses_f2ac3912dffei7djBnMcG4QMJE` via `opencode.db`: cost $0.127 / 331K in / 71K out / 361 parts / 101 tool calls): the hardening task ran `nix run .#nixtests-run` **4×** iterating a single suite (fork-tests) while creating the new vendor-guard suite — each invocation rebuilt+ran all 14 tests when only 1-2 mattered. The `-s` flag works today (the app forwards args), so the ask is a one-line recipe + doc, not new tooling. Related: `nix flake check` never runs nixtests at all (GOTCHAS 2026-09-25 entry) — the same recipe should be the documented "suite gate" after vendored-artifact/fork changes.
- **NOT built this session** (proposal-only).

---

## 2026-09-29 — `hm-opt` recipe/command to collapse the repeated long flake-attr-path eval/build/verify loop
- **Status**: adopted (folded) — `just module-eval --host <h> --hm --option <path> --value <expr> [--get <path>]` (2026-12-09): same host-based harness, no separate recipe to drift.

- **Idea**: a `just hm-opt <host> <hm-option-path>` recipe (or an opencode command) that stages the tree, evaluates `.#nixosConfigurations.<host>.config.home-manager.users.<user>.<path>`, and — when the option's value is a `types.path` store artifact — **builds** it and immediately runs the generated-file sanity check (awk min-indent scan + `python3 -c 'import ast; ast.parse(...)'`). The point is to bundle the three things that currently take separate `bash` calls, and to hide that `nix eval --raw` on a `types.path` prints a store path **without materialising the file** (GOTCHAS 2026-09-29).
- **Evidence** (this session `ses_f13bedaeeffeTOlB9RhFXTFvsj` via `opencode.db`: cost $0.3495 / 1,199,737 in / 164,902 out / 98,608 reasoning / 295 tool calls = bash 165, read 41, edit 37, write 23): **35 of 165 bash calls (21%)** repeat the same ~110-char path `.#nixosConfigurations.desktop.config.home-manager.users.seanc.…` — 25× `nix eval --raw`, 5× `nix build`, 3× `nix eval --json`, 2× other. A further **16 bash calls** belong to the generated-script verify loop (`awk` indent scan / `ast.parse`), and because every `tag.nix` edit changes the derivation hash, each edit re-ran the whole build→check sequence. Folding path-resolution + build-if-path + syntax/indent check into one invocation would cut ~51 calls (31% of all bash) to a handful per edit, and would make the "did it actually materialise?" question impossible to get wrong.
- **NOT built this session** (proposal-only).

---

## 2026-09-29 — efficiency-lens query bootstrap (skill/command) so every SELF_IMPROVE session stops rediscovering the `opencode.db` schema

- **Status**: adopted — `tools/session-stats.py` + `just lens` (2026-12-09; the 2026-11-10/11 `session-stats.py` proposals are its re-confirmations).

- **Idea**: a small skill (or `just lens-stats [--session <id>]`) that runs the fixed query set the efficiency lens needs — locate the current session row (`session.cost` / `tokens_input` / `tokens_output` / `tokens_reasoning` / `tokens_cache_read` / `tokens_cache_write`), then the `part` tool-call histogram via `json_extract(data,'$.tool')`, then the top command prefixes via `json_extract(json_extract(data,'$.state.input'),'$.command')` — with the `session_id` resolved automatically from the most recently updated row.
- **Evidence** (this session `ses_f13bedaeeffeTOlB9RhFXTFvsj` via `opencode.db`): **11 bash calls** went to `opencode.db` alone, of which ~6 were schema rediscovery (`.tables`, `PRAGMA table_info(session)`, `PRAGMA table_info(part)`, then trial `json_extract` paths) before the real four queries could run. Because `SELF_IMPROVE=true` is the default in `modules/home/opencode/agents/build.md:59`, this cost is paid **every session**, not just this one — the schema does not change, only the session id does.
- **NOT built this session** (proposal-only).

---

## 2026-10-02 — `theme-probe`: a lib-direct colour/palette probe, so lib-level checks stop paying a full flake evaluation (and can't hit the Nix binding traps)
- **Status**: adopted (lib half) — `tools/theme-probe.nix` / `just theme-probe` (2026-12-09): palette + WCAG contrast for every scheme in ~0.15 s, no repo flake eval. The `--host` half was dropped: the audit shows `just eval <host>` covers it and `git add -A` was the unsafe part.

- **Idea**: a `just theme-probe` recipe (or small skill) with two modes. `--lib` imports `lib/theming.nix` directly against `nixpkgs.lib` and prints, in **one** call, the resolved palette for every scheme in the catalog plus its contrast table (fg / muted / accent / error vs background) and a `mkColors` override demo — no flake involved at all. `--host <host> [--attr <path>]` does the flake-based module-level read, wrapping the `git add -A` + `builtins.getFlake` + `.#nixosConfigurations.<host>.config` boilerplate that every probe this session repeated by hand. Building the attribute set internally (rather than interpolating a user-supplied expression) makes the two binding traps below unrepresentable.
- **Why the split matters**: `lib/color.nix` and `lib/theming.nix` take only `{ lib }` and touch nothing in the flake, yet **every** colour check this session still went through `builtins.getFlake`, so each of the ~25 probes re-evaluated the whole flake (measured 60-90 s apiece) to read a pure function.
- **Evidence** (this session `ses_f0646f616ffeDlMTlgaEvbYwBh` via `opencode.db`: cost $0 (free model), 862,155 in / 76,520 out / 48,758 reasoning / 61,615,123 cache-read, **273 tool calls** = bash 197, edit 37, write 31, todowrite 4, grep 3, skill 1, nix-lint 1): the single largest repeated command shape is `cd /home/seanc/nixos-config && nix eval --impure --json --expr '…'` at **25 calls**, plus **8** variants prefixed `git add -A &&` and **5** more prefixed `git add -A lib/ &&` — **38 of 197 bash calls (19%)** are the same ~110-char `getFlake`-plus-attr-path probe. Of those, **~8 were failed evaluations costing a full flake eval each**, caused by two pure-syntax traps now recorded in GOTCHAS: `f { … }.attr` binds `.attr` to the attrset literal instead of `f`'s result, and `lib.mapAttrs (_: one)` passes each attrset *value* where a *name* was wanted. A probe tool would eliminate both by construction, and would cut ~38 calls to roughly one per distinct question.
- **NOT built this session** (proposal-only).

---

## 2026-10-03 — `shellcheck` + `shfmt` in the dev shell (and a `just shell-lint`) so the repo's embedded bash stops costing parse-error bisection
- **Status**: stale — both tools are now in `modules/home/core/tools.nix` and `modules/flake-parts/devshell.nix` (2026-12-09); only the optional `just shell-lint` never landed.

- **Idea**: add `pkgs.shellcheck` and `pkgs.shfmt` to the dev shell (and, optionally, a `just shell-lint` recipe that runs `shellcheck -x` over every standalone `*.sh` plus the bodies extracted from `pkgs.writeShellScriptBin`/`writeShellApplication`). The repo embeds bash in 21 files via `writeShellScriptBin`, and the only syntax gate available today is `bash -n`, which reports the **first** parse error at a *later* line than the construct that caused it — so a single unbalanced quote costs a bisection loop instead of one call.
- **Evidence** (this session `ses_efefc144effe` via `opencode.db`: cost $0 (free model), 576,165 in / 87,343 out / 39,734 reasoning / 46,549,341 cache-read, **797 parts = 173 bash / 17 write / 14 edit / 2 read / 1 task / 1 question**): **~15 bash calls (9% of all bash)** were spent bisecting one `bash -n` syntax error in a 490-line script — `bash -n` pointed at line 406 (`log "… file(s) …"`) while the offending construct was ~180 lines earlier, so the session ran five scripted truncations (`head -n N` + `bash -n`), a per-function deletion sweep (9 removals), and two hand-written python quote-state machines before rewriting the file in four `bash -n`-verified chunks. `shellcheck` is not on PATH in this environment (verified: `command -v shellcheck shfmt` → not found) and appears nowhere in `flake.nix` or the dev shell. A one-line dev-shell addition would have turned ~15 calls into 1 (`shellcheck -S error` reports the offending construct, not the parser's stopping point) and would also catch the quoting/`set -e` classes of bug the current gate is blind to.
- **NOT built this session** (proposal-only). Related: `modules/home/thunderstore/lib/install.sh` is a standalone script precisely so it can be linted and tested outside Nix — the same treatment is worth giving the other embedded scripts.

---

## 2026-10-05 — `module-eval`: evaluate one NixOS module against the real flake inputs, instead of hand-rolling a `nixosSystem` harness each time
- **Status**: adopted — `tools/module-eval.sh` / `just module-eval` (2026-12-09): evaluates against a real host with `extendModules` (the host supplies `specialArgs.flake`, `my.*` and profiles), prints failed assertions + matching services/sockets, and supports NixOS options, `--hm` home-manager options, `--get`, `--filter`, `--json`. `--module` is for modules the host does not already import (collision hint points at `--option`).

- **Idea**: a `just module-eval <modules/nixos/<name>> [--enable <opt-path>] [--host <host>]` recipe (or a matching skill) that builds the harness itself: `nixpkgs.lib.nixosSystem` with `specialArgs.flake = { inputs; config = import ./config.nix; }` (the shape nixos-unified passes — **not** `inputs.nixos-unified.lib.specialArgsFor`, which is internal and not exported), importing the module from `self.nixosModules.<name>`, plus a minimal `options.my.*` stub when `nixosModules.common` is not imported. It should print, in one call: every failed `assertions` message, the generated `systemd.services`/`systemd.sockets` names, and for any unit whose payload is generated shell, the rendered script. Optionally `--run-script` to execute that script with `bash`, which is the only way to catch the `mapAttrs`-returns-an-attrset class of bug.
- **Why**: verifying a module change that is *dormant on every host* (this one is `enable = false` everywhere) needs a synthetic system that enables it. Each such session re-derives the same three facts from scratch, and each derivation is a full flake evaluation at 60–90 s.
- **Evidence** (this session `ses_ef6d532afffeA2q7Wwn1LIDmRr` via `opencode.db`: cost $0 (free model), 1,332,435 in / 46,380 out / 41,393 reasoning / 46,142,571 cache-read, **233 tool calls = bash 189 / edit 20 / write 10 / read 5 / nix-lint 3 / other 6**, 854 parts): **30 of the 189 bash calls (16%) were `nix eval … -f /tmp/…` harness iterations**, across 6 separate `nixosSystem` builds. Five were consumed by facts the helper would have supplied: `flake.inputs.self` does not exist (use the `self` binding); `flake.inputs.nixos-unified.lib.specialArgsFor` is not an exported flake output; NixOS rejects mixing bare config attributes with `options.*` in one module; and importing the module twice collides with upstream's own `package` `mkDefault`. Separately, this session re-confirms the existing **2026-10-02 `theme-probe`** proposal above: **28 `getFlake` probe calls** (22 of them bare attribute reads) — essentially the same 19%-of-bash shape that proposal already measured at 38/197, now recurring on a different module. The `theme-probe` recipe would absorb the 22; this helper would absorb the 30.
- **NOT built this session** (proposal-only).

---

## 2026-10-07 — `flake-input-iterate`: one recipe for "change a flake input and prove it locally"
- **Status**: deferred — needs a design call on the clean-copy half; overlaps `--override-input` one-liners.

- **Idea**: a `just flake-input-iterate <input> <path-or-attr>` recipe (or an opencode command) that does the three things this workflow always costs separately: (1) re-point the consumer at the input's **local checkout** with `--override-input <input> path:<dir>` (no push, no re-lock, no stale GitHub pin); (2) evaluate/build the attr of interest through the consumer — `.#nixosConfigurations.<host>.config.<attr>` — bundling the `--apply`/`--json`/`--raw` choice; (3) run the **clean-copy check** (`cp -a` to `/tmp`, commit with throwaway identity, `nix flake check`) because a dirty tree makes `flake check` fail with a bogus `path … is not valid` against an untouched output (GOTCHAS.md:1355). The point is to stop hand-rolling the copy/commit/check dance, and to stop paying a **push→re-pin→re-eval round trip per fix** when the bug is visible from the consumer alone.
- **Evidence** (this session, `ses_ef17bbf19ffe65h7ZNO6gSwhpz` via `opencode.db`: cost $0.824 / 1,630,982 in / 159,614 out / 285,485 reasoning / 628 tool calls = bash 425, edit 113, read 58): **87 of 425 bash calls (20%)** are nix invocations — `nix eval` 42, `flake check` 20, **`--override-input` 12**, `nix build` 10, `nix flake lock` 3. The session pushed the upstream input **twice**, and the second push existed only to fix a bug (Home Manager `osConfig` read as an option) that the local-override loop would have caught before the first pin — that cycle alone cost 3 `nix flake lock` calls plus two network round trips.
- **Re-confirms** the existing **2026-09-29 `hm-opt`** proposal above for the eval-path half: same shape, still recurring — 42 `nix eval` calls here, most of them `.#nixosConfigurations.desktop.config.…` with a `--apply`. `hm-opt` would absorb those; this one absorbs the `--override-input` / clean-copy half it does not cover.
- **NOT built this session** (proposal-only).

---

## 2026-10-08 — re-confirm `module-eval` (2026-10-05): the same hand-rolled `nixosSystem` harness, again for a dormant module

- **Status**: duplicate — see 2026-10-05 `module-eval` (the measurement is kept, the ask is the same).

- **Idea**: same as the 2026-10-05 `module-eval` proposal above — a `just module-eval <modules/nixos/<name>> [--enable <opt-path>] [--host <host>]` recipe producing the harness (`nixpkgs.lib.nixosSystem`; `specialArgs.flake = { inputs; config = import ./config.nix; }`; the module from `self.nixosModules.<name>`; a minimal `options.my.*` stub), printing failed assertions, generated unit names, and the rendered script for any generated-shell unit. This session adds two harness facts to bake in, each of which cost a full failed eval: **`nixpkgs.lib` has no `nixosSystem`** here — use `import (nixpkgs.outPath + "/nixos") { … }` — and that `import ./nixos` **rejects a `pkgs` argument**, so `allowUnfree` must go inside `configuration` (`nixpkgs.config.allowUnfree = true`).
- **Evidence** (this session `ses_ee54886bdffeLyWamCURhXeh0O` via `opencode.db`: cost $0.081 / 175,146 in / 12,586 out / 36,842 reasoning / 8,398,208 cache-read; **68 tool calls = bash 33 / read 14 / edit 9 / grep 4**): **8 `nix eval` calls, 6 of them `nixosSystem` harness builds (18% of bash)**, for one module that is `enable = false` on every host, plus 4 `nix build`/`nix-store -r` calls to read a generated `ExecStartPre` script. Two of the six harness evals failed on the boilerplate facts above before the third ran. Same shape as the 2026-10-05 measurement (30/189, 16%) and the 2026-10-02 `theme-probe` undercurrent — the pattern has now recurred three sessions running.
- **NOT built this session** (proposal-only).

---

## 2026-10-13 — `opencode-models` should surface `reasoning_options`/variants + the pin snippet, so setting a model stops costing a catalog+schema crawl
- **Status**: adopted — `opencode-models` now has a REASONING column (`effort:low|high|max`, `toggle`, `budget:N`), readable `--info`, and `--snippet <id>` prints the exact `providers.<p>.models."<id>".settings.reasoningEffort` pin plus the per-agent `extraOptions` override (2026-12-09). `skills/model-selection.md` corrected: the old `provider`/`options` snippet was wrong for V2.

- **Idea**: extend the `opencode-models` tool (or add a `just model-set "<human name>"`) to return, per model, its models.dev `reasoning_options` (effort values / `toggle` / `budget_tokens`), the resulting **variant names**, and the ready-to-paste pin snippet — `provider.opencode-go.models."<id>".options.reasoningEffort` (model-level) or `extraOptions.reasoningEffort` (per-agent). The catalog lookup half already exists; the missing half is the effort/variant metadata and the config shape, which today is fetched by hand from `https://models.dev/api.json`, `https://opencode.ai/config.json`, the models.dev model schema, and the docs pages.
- **Evidence** (this session `ses_ecb0a11caffeM1OnY7TgoI64zG` via `opencode.db`: cost $0.088 / 410,474 in / 13,493 out / 50,991 reasoning / 7,660,288 cache-read; **84 tool calls = bash 32 / edit 19 / read 17 / grep 8 / opencode-models 2 / skill 1 / nixos_nix 1 / nix-eval 1 / glob 1 / github_search_code 1**): **~16 of the 32 bash calls (~50%) were model-catalog discovery** — `curl` of the raw `/v1/models` endpoint (1), `curl`+python over `models.dev/api.json` (2), `curl` of the opencode config schema (1), the models.dev model schema (1), and two opencode docs pages (2), plus ~9 python snippets parsing those payloads — and **both `opencode-models` calls omitted `reasoning_options` entirely**, so the effort values had to be read from the raw api.json. One tool call returning effort metadata + the snippet would collapse the cluster.
- **NOT built this session** (proposal-only).

---

## 2026-10-14 — `wayland-state`: an MCP tool (or `just wayland-state`) that encapsulates the `env -u LD_LIBRARY_PATH hyprctl` trap and returns monitors + workspaces + clients in one call
- **Status**: adopted — `tools/wayland-state.sh` / `just wayland-state` (2026-12-09): one JSON object of monitors+workspaces+clients with the `env -u LD_LIBRARY_PATH` trap baked in; `--summary` trims to the fields that answer display questions. Verified against the live desktop session (3 monitors / 4 workspaces / 7 clients); exits 2 with a clear message outside Hyprland. The dispatch half was not built (read-only first).

- **Idea**: a single read-only tool that returns Hyprland's whole display state — `monitors` (name, x/y, w/h, transform, activeWorkspace), `workspaces` (id → monitor, window count) and `clients` (class, title, workspace, monitor, at, size, mapped, hidden, focusHistoryID) — as one structured object, with the `env -u LD_LIBRARY_PATH` workaround **baked in** so no caller has to know it. Optionally a `dispatch` half: given a class/title match, resolve the window `address` and apply `movetoworkspacesilent` / `focuswindow` / `focusmonitor` itself. Today every display question costs 2-5 separate bash calls that each (a) need the env prefix, and (b) get re-parsed through an inline `python3 -c "json.load(sys.stdin)"` snippet, because both `hyprctl` and the parse are needed to answer anything — and the two failure modes that waste whole turns (a GLIBCXX error that reads like "Hyprland is down", and a window that is `mapped: true` but on a workspace nothing displays) are only distinguishable when you see all three views together.
- **Evidence** (this session `ses_ec3e8f5c9ffeAcfx6bp5ydOdI7` via `opencode.db`, two unrelated tasks — a monitor-layout fix and a "Discord won't open" diagnosis: cost $0.00 / 384,936 in / 8,890 out / 23,534 reasoning / 6,586,752 cache-read; **68 tool calls = bash 49 / read 10 / edit 6 / grep 4**, and **26 of the 49 bash calls (53%) contained `hyprctl`**): `hyprctl monitors -j` alone ran 5×, `hyprctl clients -j` 4×, `hyprctl workspaces -j` 3×, and **8 calls carried an inline `json.load(sys.stdin)` parser**. Every one needed the `env -u LD_LIBRARY_PATH` prefix after the first GLIBCXX failure — 4 of the 26 were spent re-running an already-answered query because the previous call errored on the environment rather than on the state. The `monitors`/`workspaces`/`clients` triple is a cluster, not three commands: the Discord case was *only* diagnosable by crossing `clients -j` (`mapped: true`, `workspace: 4`) against `monitors -j` (all outputs on ws 1/2/3), and the monitor-swap case likewise needed `monitors -j` checked against `workspaces -j` after each `moveworkspacetomonitor`.
- **Re-confirms** the 2026-09-29 note about `hyprctl` needing the env prefix — that lesson got recorded in GOTCHAS.md this session (`GOTCHAS.md:1533` region, commit `243a54b`), which proves the trap recurs every session that touches Hyprland; burying the fix in documentation means every future session rediscovery costs the same calls.
- **NOT built this session** (proposal-only).

---

## 2026-10-15 — `oclog`: a bounded, time-filtered wrapper for the 114 MB `opencode.log`
- **Status**: stale — `opencode.log` rotated; measured 805 KB on 2026-12-09 (`docs/2026-12-09-efficiency-audit.md`), not the 114 MB trigger. Re-open if it grows again.

- **Idea**: a small read-only helper (a `just oclog [--since TS] [--grep RE] [--tail N]` recipe, or an opencode command) that greps `~/.local/share/opencode/log/opencode.log` with **bounded output** and a default time window, instead of raw `grep`/`tail` on the file. It should: (a) stream with `rg --max-count`/a hard line cap; (b) pre-filter to the last hour (or `--since`); (c) collapse `permission=` / `evaluated permission` / `resolved path` / `touching file` boilerplate by default (these are the bulk of the volume and carry zero diagnostic signal); and (d) optionally pretty-print the repeated `server unavailable key=<name> type=<kind> status=<status>` MCP status lines as a per-key timeline. A second half worth having: a "why is MCP `<name>` failing?" recipe that runs `opencode mcp list <name>` (already exists and correctly reports `Operation timed out after 30000ms` vs. an immediate failure) **plus** the trace-capture recipe used this session (point the config's `command` at a stdio tee, run `opencode mcp list`, read the tee log) — that pairing turns a 20-minute archaeology session into two calls.
- **Evidence** (this session `ses_ebf989731ffe7gEJtZnDYJGdVd` via `opencode.db`: cost $0.00 / 312,236 in / 10,508 out / 18,313 reasoning / 6,460,864 cache-read; **88 tool-type parts = bash 76 / read 6 / grep 4 / edit 2 / write 1**): the file is 114 MB, so **every** grep over it re-reads it in full. I ran 6 `grep`/`tail` calls against it, and two of them (`grep -i houdini …`, `grep -n "key=lambda|key=godot|key=godot-ui" …`) returned unbounded output — the second dumped ~200 multi-KB permission lines that were pure noise. That is where most of the 6.46 M cache-read went. The decisive evidence (`server unavailable … Operation timed out after 30000ms`) was only found on the **last** of those greps, and the *real* root cause (a dropped `"env"` key) never appeared in the log at all — `status=failed` carries no stderr detail, so log archaeology had a hard ceiling.
- **Re-confirms** the 2026-10-15 mcp-server-management RUN LOG entry (`modules/home/opencode/skills/mcp-server-management.md:409` region, commit `f45c0c0`): "`status=failed` also carries no stderr detail, so the log tells you nothing" — and the lesson generalises: the answer this session was in the *child process env* (`MCP_TRANSPORT` never arriving), which is invisible to the log. Bounding the greps and reaching for `opencode mcp list <name>` + the tee trace first would have cut the session roughly in half.
- **NOT built this session** (proposal-only).

---

## 2026-10-21 — a `build-watch` mode for long `nix build`s (or a raised `nom-build` timeout), so a >40-minute build stops costing a `sleep`+`tail` poll loop
- **Status**: deferred — depends on the external `nom-build` MCP timeout, not repo code.

- **Idea**: one blocking call that starts (or attaches to) a `nix build` of a flake attr in the background and returns only when it finishes, with the last N log lines and the exit status — i.e. `nom-build` with a `timeout` that can exceed the tool-call cap, or an explicit `background: true` / `watch: true` action. The `nom-build` MCP tool already wraps builds, but its default timeout is 300 s and a CUDA/llama.cpp or NVIDIA-driver build is 20-60 minutes, so the build gets backgrounded with `nohup … &` and then polled by hand.
- **Evidence** (this session `ses_ea459becdffeNSuc7cK7ZVfD7I` via `opencode.db`: cost $0.448 / 1,414,849 in / 42,276 out / 60,275 reasoning / 58,030,080 cache-read; **302 tool calls = bash 266 / edit 21 / nix-eval 6 / read 3 / memory 3 / webfetch 1 / nixos_nix 1 / nix-hosts 1**): **25 of the 266 bash calls were `sleep <N>` + a poll** (`tail`/`grep`/`journalctl`) around three background builds (SillyTavern, then llama.cpp CUDA twice — the first restarted deliberately with a single-arch pin, which alone was ~40 min of nvcc). Each poll is a whole round-trip that returns "still building" or three log lines; a single blocking call with a long timeout would collapse them to one per build. The two long-running *services* (model load, GPU up) produced a few more of the same shape.
- **NOT built this session** (proposal-only).

## 2026-10-22 — one `git-preflight` script replacing the six hand-run validation snippets in `/git-commit-push`
- **Status**: adopted — `tools/git-preflight.sh` / `just git-preflight` (2026-12-09): gitignore health, staged `.age` header classification, `nixpkgs-fmt --check` over changed `.nix` files, optional changed-host eval and CI wait; `commands/git-commit-push.md` Step 6 points at it.

- **Idea**: a single repo script (e.g. `tools/git-preflight.sh [--series <base>]`) that runs the whole pre-push gate in one call: classify staged `secrets/*.age` (encrypted blob vs plaintext) instead of grepping the path, gitignore health (`git ls-files -i -c --exclude-standard` + untracked-not-ignored), `nixpkgs-fmt --check` over `<merge-base>..HEAD`, a scoped `nix eval` of the changed host, and an all-runs-for-SHA CI waiter (`gh run list` → `gh run watch` each). Every step already exists as a snippet in the command; centralising them fixes them in one place.
- **Evidence** (this session `ses_e9caabaeeffeeG2e5IcQaIaa8Y` via `opencode.db`: cost $0.058 / 270,492 in / 5,247 out / 8,999 reasoning / 3,110,016 cache-read; **41 tool calls**): ~10 calls were re-running the command's own validation snippets, and three of those snippets are documented broken in consecutive RUN LOG entries — Step 1b needs `-c` (2026-10-18), Step 6a needs `<merge-base>..HEAD` (2026-09-29 and 2026-10-18), and Step 6b's base-side control is not like-for-like (2026-10-22). The same three fixes were rediscovered by hand this run; the `.age`-vs-plaintext contradiction in Step 3 also nearly prompted an incorrect `git reset`.
- **NOT built this session** (proposal-only).

---

## 2026-10-23 — one-shot SillyTavern API client, and a duration probe that does not re-enter `nix shell`
- **Status**: moved — SillyTavern is a flake input; the client belongs in that repo (the ffmpeg/audio half is just a server package).

- **Idea**: (1) `tools/st-api.sh <path> [json-body]` — jar + `GET /csrf-token` + `POST /api/users/login` (password read from `/run/agenix/sillytavern-password` by default) + token refetch + the actual call, with `--token-only` for the rare caller that needs the token itself. (2) `just audio-duration <file>` (and, if a package is preferred, `pkgs.ffmpeg` in `server`'s `environment.systemPackages`), so an audio probe stops paying a fresh `nix shell` evaluation.
- **Evidence** (this session `ses_ea459becdffeNSuc7cK7ZVfD7I` via `opencode.db`: cost $1.40 / 4,760,633 in / 154,320 out / 201,373 reasoning / 158,726,784 cache-read; **747 tool calls = bash 615 / edit 48 / github_issue_write 13 / ci-monitor 13**): the handshake was rebuilt **3×** this session, each time as 5-6 bash calls (page load → `csrf-token` → login → re-fetch → call), and it is documented step-by-step in `GOTCHAS.md:1694` precisely because getting it wrong looks like a bad password. Separately, `command -v ffmpeg` on `server` returns nothing, so **~10** `nix shell nixpkgs#ffmpeg -c ffprobe/ffmpeg` invocations were issued for 0.05 s probes; each pays a full `nix shell` evaluation (~5-10 s), which is the single largest block of pure overhead in a session that was otherwise about voices.
- **NOT built this session** (proposal-only).

## 2026-10-24 — a `verify-service` skill for "does this disabled service still work?" checks
- **Status**: deferred — real but L-effort; first cut of the cap keeps it out of the open top-10.

- **Idea**: one skill/script that takes a host + `my.*.enable` option and runs the whole check in a single call: evaluate the host with `lib.mkForce true` (`nix eval --impure --expr …extendModules…`), build the service package **with `--out-link`** (rooted), start it against a throwaway data dir with a free port, assert `/system_stats` (or an equivalent health endpoint), print the journal tail, then clean up. It should also pre-check free space and refuse if the expected closure won't fit.
- **Evidence** (this session `ses_e916fa1beffeRaXqj45Lq3OGpv` via `opencode.db`: cost $0.112 / 406,549 in / 14,043 out / 20,700 reasoning / 10,093,970 cache-read; **96 tool calls**): verifying ComfyUI took two full package builds because the first used `--no-link`; `/nix` fell to 4.5 GiB, Nix's own auto-GC began deleting `/nix/store` paths mid-run, and the finished 10.2 GiB closure (plus the injected envs) was gone by the time the smoke test ran — a **~25-minute rebuild**. Around those builds, **12** `sleep`+`tail`+`df`+`ps` poll cycles and **3** loops over every `python3-*-env.drv` (`nix-store -q --outputs`) were hand-run to find the env paths the service script referenced. The check itself is generic and likely recurs: many modules in this repo are disabled and need exactly this pre-enable confidence check.
- **NOT built this session** (proposal-only).

---

## 2026-10-24 — `comfyui-workflow` inspect/validate helper so UI workflow JSON is not re-parsed by hand every time
- **Status**: moved — belongs in `modules/nixos/ai/comfyui/opencode/tools/` (project-local).

- **Idea**: a small tool (the ComfyUI module already ships project-local tools under `modules/nixos/ai/comfyui/opencode/tools/`, so it belongs there — not in the global opencode config) with three fixed actions: `summary` (node histogram, groups, subgraphs, `mode`/bypass flags, model refs), `validate` (every `type` exists in `GET /object_info`, every loader value is in that node's enum, every link id resolves both ways), and `to-api` (UI `{nodes,links}` → `{id:{class_type,inputs}}`). It should also encode the correct userdata route: `GET /userdata?dir=workflows` lists the library, while `GET /userdata/<path>.json` 404s.
- **Evidence** (this session `ses_e8f990362ffeoGXb38NQh7dTsf` via `opencode.db`: cost $0 (free model), 75,816 in / 11,692 out / 20,680 reasoning / 5,264,128 cache-read, **64 bash tool calls**): **18 `python3` heredocs**, of which 17 were ad-hoc workflow-JSON parsing/validation (node histogram, subgraph walk, note extraction, link-integrity check, UI→API conversion), plus **5** `/object_info` probes and **4** `/userdata` requests (3 of them blind 404 route probes). All of these are fixed operations on the same version-0.4 UI schema that the module already documents; one helper would have replaced ~17 script calls with 3 (`summary`, `validate`, `to-api`) and stopped the schema/route knowledge being re-derived each session.
- **NOT built this session** (proposal-only).

---

## 2026-10-25 — add a `node <Type>` action to the proposed ComfyUI helper: node *semantics*, not just node *presence*

- **Status**: merged — extension of 2026-10-24 `comfyui-workflow`; build together or not at all.

- **Idea**: extend the `comfyui-workflow` helper proposed above (2026-10-24) with `node <Type>` (or `nodes <regex>`) that answers "what does this installed node actually do?" in one call: the `/object_info` schema *plus* the resolved pack store path and the `class`/`define_schema` source slice (INPUT_TYPES defaults, `RETURN_TYPES`, and the flag that matters most for whether a node is usable in a shared workflow — `is_dev_only`/dev-only). A second action `list --provides <glob>` (e.g. `*List*`, `*Text*`) replaces the keyword-scrape of the 2,688-entry `/object_info` dump.
- **Evidence** (this session `ses_e8ccb5551ffeouZTnmP4rVbra2` via `opencode.db`: cost $0.169 / 386,684 in / 32,892 out / 62,647 reasoning / 17,905,536 cache-read; **142 tool calls = bash 134 / edit 5 / read 2 / write 1**): ~12 `grep -rn "class <X>" -A 30 /nix/store/<pack>/…` calls reading node implementations (StringSelector's `#`-block split and `select % len`, `CR_XYList`'s comma split, `CR_XYIndex`'s `index -= 1`, `_IntOperations`' `is_dev_only`, `Number Operation`'s INT output slot), ~6 `find`/`grep -l` calls just to resolve which custom-node pack a node came from, and ~8 `/object_info` probes printing hand-picked field subsets. Two of the discovered *traps* (comma-split, 1-based index, dev-only) each cost a design iteration; the helper would have surfaced them from the `class` body in one call each.
- **NOT built this session** (proposal-only).

---

## 2026-10-25 — `hf-pin` helper: one call to turn a HuggingFace model URL into a ready-to-paste declarative `models` entry (size + sha256 in nix32)
- **Status**: moved — ComfyUI model pinning; belongs in the ComfyUI project tools.

- **Idea**: a `tools/hf-pin.sh <owner/repo> <path-in-repo>` (or a ComfyUI-module tool) that resolves an HF file in one invocation and prints the finished block: `url`, inferred `type` (diffusion_models / vae / text_encoders / loras from the path), `mode = "download"`, and `sha256` already converted to nix32, plus the byte size so the operator can sanity-check it against the download. It should also accept `--verify <local-file>` to hash an already-downloaded copy and assert it matches the remote LFS oid. All of it is derivable from `GET /api/models/<repo>/tree/main/<dir>` (the `lfs.oid` field is the sha256), but the call shape is non-obvious.
- **Evidence** (this session `ses_e8a9aba47ffe9hAKm0m3S0iZhA` via `opencode.db`: cost $0.096 / 179,170 in / 22,539 out / 32,811 reasoning / 11,985,024 cache-read; **111 tool calls = bash 104, webfetch 3, edit 2, websearch 1, question 1**): pinning three model files (one GGUF, two HF safetensors) took **26** curl-invoking bash calls and **5** separate `nix hash convert` runs; two of those failed on `--from hex` (the flag is `base16`), and the HF tree endpoint cost three dead ends before the shape was right (a single-file path 404s, a directory listing returns a list while a file path returns a dict — the same parse crashed twice). The recipe finally used — list the parent dir, pull `lfs.oid`, `nix hash convert --hash-algo sha256 --from base16 --to base32` — was re-derived here and will be re-derived next time, because it lives only in this proposal and in the GOTCHAS entry for this date.
- **NOT built this session** (proposal-only). Distinct from the `comfyui-workflow` helper proposals above: those cover reading/validating a graph, this covers *acquiring and pinning the weights*.

---

## 2026-10-27 — `app-script` helper: print the generated script behind a flake `mkApp` in one call
- **Status**: adopted — `tools/app-script.sh` / `just app-script` (2026-12-09): resolves `apps.<system>.<app>.program`, reads the owning `.drv` from its string context, realises it and prints the script; `--path` and `--check` (shellcheck or `bash -n`). Verified on `local-verify` (shellcheck ok).

- **Idea**: `tools/flake-app-script.sh <flake-ref> <app>` (or `just app-script …`) that prints the shell script of an app built with this repo's `mkApp`, optionally `--check` to run shellcheck on it. Implementation without parsing Nix error text: `nix eval --json --impure --expr 'builtins.getContext f.apps.<system>.<app>.program'` returns the owning `.drv` from the output path's string context, then `nix-store -r <drv>` and print/grep the `program` path. Useful for any `mkApp` wrapper, including the Houdini template and `planet`.
- **Evidence** (this session `ses_e817904edffeSvsurcYrXVQuSF` via `opencode.db`: cost $0.103 / 195,685 in / 22,236 out / 38,045 reasoning / 12,515,712 cache-read; **118 tool calls**): the same five-call sequence was hand-run twice — once for `templates/houdini`, once for `planet` — to read one `PYTHONPATH` line of a generated wrapper: eval `app.program`, try `nix build .#apps…` (fails: an app is a set, not a derivation), `nix-store -r` the un-realised output (fails: no substituter), reproduce the `nix build --expr` string-context error to scrape the `.drv` path out of the message, then realise and read. That is ~10 of 118 calls, and the step it depends on is parsing an error message Nix never promised to keep stable.
- **NOT built this session** (proposal-only).

---

## 2026-10-27 — `hda-edit` helper: expand, edit, collapse and verify a Houdini HDA in one command
- **Status**: moved — Houdini template/upstream repo.

- **Idea**: `tools/hda-edit.sh <hda> [--section PythonCook] [--test script.py]` that removes and rebuilds a temp expansion with `hotl -t`, opens the named section in `$EDITOR` (or prints its path), collapses back with `hotl -l` to a fresh `.hdanc`, atomically replaces the original, runs `hotl -V` to confirm the definition still parses, and optionally runs a `hython` smoke script against a scaffolded project. A `--source-dir <dir>` mode could keep the expanded VCS-friendly tree next to the collapsed file so the edit is reviewable in git.
- **Evidence** (this session `ses_e817904edffeSvsurcYrXVQuSF` via `opencode.db`: cost $0.275 / 347,176 in / 48,725 out / 105,947 reasoning / 43,302,656 cache-read; **245 tool calls**): the `python_from_file` HDA was edited through the same five-step loop **four times** (dynamic-menu generator, `hou.session` caches, `findFolder` replacement, 4-argument `main` dispatch) — `hotl -t` into a temp dir, edit `Sop_1python__from__file/PythonCook`, `hotl -l` to a new `.hdanc`, copy it into the template, copy it again into a test project, then a `hython` cook. Roughly 30 of the session's calls were that loop or its verification, and each iteration had to re-derive the section path and remember to refresh both copies.
- **NOT built this session** (proposal-only).

---

## 2026-10-27 — `just verify-live <host> <unit…> [--port N…]` recipe for the post-activate check loop (units / ports / GPU / tailnet serve / HTTP)
- **Status**: adopted — `tools/verify-live.sh` / `just verify-live` (2026-12-09): units, ports, HTTP, GPU memory and `tailscale serve status` in one pass/fail table, local or over a single `ssh` round-trip; `--json`. Local path verified (active unit, open/closed port, 401-fails-HTTP, GPU/tailscale INFO); remote path awaits a reachable host.

- **Idea**: one recipe that, after a `nixos-rebuild switch`, takes the unit names and TCP ports a change touched and prints a single pass/fail table: `systemctl is-active` for each unit, `ss -ltn` for each port, `nvidia-smi --query-gpu=memory.used` when the change involves GPU workloads, `tailscale serve status` (the persistent `--bg` handlers outlive units — see GOTCHAS.md 2026-10-27), and an optional `curl -sf` health URL per service. A `--service <name>` mode could derive the unit/port set from the module (`docker-ollama` → :11434, etc.) instead of listing them by hand.
- **Evidence** (this session `ses_e80faa494ffewCtkzxkWCi6Ndh` via `opencode.db`: cost $0.0834 / 160,107 in / 15,302 out / 23,504 reasoning / 12,019,072 cache-read; **108 tool calls**, bash 85 / edit 17 / read 5): **18 of 85 bash calls (21%)** were that verification loop, repeated for two separate activations (SillyTavern-stack shutdown, then Ollama enable) — `systemctl is-active`, `ss -ltn | grep -E ':8000|:9931|:8444|…'`, `nvidia-smi`, `tailscale serve status`, and `curl http://127.0.0.1:<port>/api/...`. Each round also re-derived the right ports from the config, and one check `ss` could not answer (a `--bg` tailscale handler with no backend) needed a separate tool entirely. A single command would make "did the switch actually do what the diff says?" one call, and would encode the "check tailscale serve status, not ss" rule by default.
- **NOT built this session** (proposal-only).

---

## 2026-10-27 — `local-llm-fit` helper: one call to answer "can this GPU run model X at context N, with tool calling?"
- **Status**: moved — model benchmarking; belongs with the local-LLM project.

- **Idea**: `tools/local-llm-fit.sh <model-tag> [--ctx N]` (or `just llm-fit …`) that loads the model into the local Ollama with a short `keep_alive`, then prints one row: total vs VRAM-resident size (a `size_vram < size` gap means CPU offload), the GPU/CPU KV-cache split from the runner log, load time, generation speed on a fixed prompt, and a canned tool-call probe reporting whether the model returned a native `tool_calls` array or merely tool JSON as text. `--unload` frees it afterwards. That single call replaces the "load at ctx → `/api/ps` + `nvidia-smi` → `/api/chat` with a fake tool → `docker logs | grep layers`" loop, and encodes the two verdict rules that actually decide opencode viability — VRAM residency, and native-vs-text tool calls.
- **Evidence** (this session `ses_e80dece9cffecSUlmL0QvfpR4c` via `opencode.db`: cost $0.0448 / 181,112 in / 5,636 out / 12,255 reasoning / 2,315,264 cache-read; **45 tool calls = bash 44, edit 1**): ~18 of the 44 bash calls were that probe loop, run four times (qwen2.5-coder:7b, qwen3:8b, qwen2.5-coder-14b, then a 7b re-test) — each pass repeating `curl /api/chat` with `num_ctx`, `curl /api/ps` plus a python one-liner for `size_vram`, `nvidia-smi --query-gpu=memory.used`, and `docker logs ollama | grep offloaded`. The decisive findings (`qwen3:8b` = 9.58 GiB and native `tool_calls`; `qwen2.5-coder:14b` = only 27/49 layers on GPU; `qwen2.5-coder:7b` = tool JSON as text) each cost their own round trip and were not obvious from weights-on-disk alone.
- **NOT built this session** (proposal-only). Overlaps `just verify-live` above only on the `nvidia-smi` line; this one is about *model fit and tool-call capability*, not post-activate service health.

---

## 2026-10-27 — `oc-bench` script: run one fixture repo against N models and print a single pass/fail + cost table
- **Status**: moved — same benchmarking class; not nixos-config tooling.

- **Idea**: `tools/oc-bench.sh --fixture <dir> --models <m1,m2,…> --prompt-file <p>` that, for each model, copies the fixture to a scratch dir (`git init` + commit for a clean diff), runs `opencode run --pure --format json -m <model>`, then prints one row per model: wall time, steps, tool calls and tool-error count, output tokens, cost, whether the fixture's verification command passed, and the `git diff --stat`. The `--format json` event stream carries all of it already (`step_finish.tokens`/`cost`, `tool_use.state.status`), but every field is a different nested path and has to be re-derived by hand each time.
- **Evidence** (this session `ses_e80dece9cffecSUlmL0QvfpR4c` via `opencode.db`: cost $0.0822 / 222,212 in / 16,713 out / 30,389 reasoning / 6,864,128 cache-read; **80 tool calls = bash 79, edit 1**): the same inline `python3 - <<PY` block was rewritten **five times** to pull step/tool/error/token/cost counts out of `qwen.json`, `qwen32k.json`, `qwen_slim.json`, `qwen_retry.json`, `flash.json`, plus four hand-rolled run wrappers (copy fixture → `git init` → time → run → `unittest` → `git diff`). Roughly a third of the turn's bash calls were that loop or its parsing, and the parsing is exactly the part that is identical every time.
- **NOT built this session** (proposal-only). Distinct from the `local-llm-fit` proposal above: that one answers "does this model fit in VRAM", this one answers "is this model competent enough to drive the agent loop".

---

## 2026-11-04 — `st-add-extension` helper: pin a SillyTavern extension (rev + SRI hash + verify + snippet) in one call
- **Status**: moved — SillyTavern repo.

- **Idea**: `tools/st-add-extension.sh <github-url> [--name <attr>] [--file configurations/nixos/<host>/default.nix]` that (1) resolves the branch HEAD with `git ls-remote`, (2) computes the `fetchgit` SRI hash with `builtins.fetchGit` + `nix hash path` (no failed build needed), (3) verifies it by building `pkgs.fetchgit { fetchSubmodules = true; hash = …; }`, and (4) prints a ready-to-paste `services.sillytavern-nixos.extensions` entry — optionally inserting it. That is exactly the mechanical loop the agent hand-ran twice in this session, and the hash step is the one `GOTCHAS.md:2032` says people get wrong.
- **Evidence** (this session `ses_e58bab60bffevCkVqrfLAvx5Y1` via `opencode.db`): cost $0.0332 / 105,908 in / 6,501 out / 5,024 reasoning / 3,449,600 cache-read; **53 tool calls** = bash 39, read 9, github_get_file_contents 2, edit 2, github_get_latest_release 1. The same ~7-call sequence — `git ls-remote` → fetch `manifest.json` → `builtins.fetchGit` + `nix hash path` → `nix build` verify → edit config → `nix eval` → `nix fmt --check` — ran **twice** (Chub-Search, then Choices), ~14-18 calls total. Both `github_get_latest_release` calls were wasted: neither repo publishes releases, so the HEAD SHA from `ls-remote` is the only pin.
- **NOT built this session** (proposal-only). Note the helper must not touch the desktop block: that host force-disables SillyTavern, so its hash-less extension entries never build (GOTCHAS.md:2034).

## 2026-10-30 — `just validate-template <name>`: collapse the four cold-start `nix` invocations that validating one template costs
- **Status**: deferred — real but situational; top-10 cap.

- **Idea**: a `justfile` recipe (or `tools/validate-template.sh`) that, for `templates/<name>/`, does the whole gate in one process tree: copy to a scratch dir and `nix flake lock` (see the GOTCHAS entry on untracked paths), `nix flake show`/`nix eval .#devShells.…` to prove it evaluates, `nix fmt --check`, and a `nix develop -c` smoke run that asserts the shellHook actually produced what it promises (here: `.venv/bin/python` present, the kernelspec in `jupyter kernelspec list`, and the declared deps importable). Today those are four separate `nix` invocations, each paying its own eval + substitution cold start, plus a manual `cp -r` detour because the template is untracked.
- **Evidence** (this session `ses_e71972416ffev0OTH320kUqdYJ` via `opencode.db`: cost $0.056 / 209,954 in / 14,218 out / 4,601,495 cache-read; **78 tool calls over 52 steps**): scaffolding one template ran `nix flake lock`, `nix eval`, `nix fmt --check` and `nix develop --command bash -c …` **as four separate invocations**, and then a fifth (`nix develop`) to re-test after a one-line `.python-version` change — because nothing bundles "lock → eval → format → smoke the hook". Two of those were re-runs of the same command after an edit, which is the pattern a recipe would absorb (`validate-template <name>` as the single post-edit gate).
- **NOT built this session** (proposal-only). Adjacent but distinct from the older `hm-opt` and `nixtest` proposals: those target option evals and test suites; this one targets template scaffolding, whose failure modes (untracked path, kernelspec not registered, wheel-linkage `LD_LIBRARY_PATH`) only ever surface in `nix develop`, never in `nix eval`.


---

## 2026-10-30 — `tools/merge-task.sh <member> <task-id> <expected-file…>`: collapse the per-task merge-verification cycle

- **Status**: superseded — the ensemble `team_merge` half was removed 2026-11-14; the `git show --stat` scope check belongs in the single-writer flow.

- **Idea** *(superseded 2026-11-14: the ensemble plugin and its `team_merge`/`team_shutdown`/`team_spawn` cycle are removed; the remaining useful half is the `git show --stat` + diff-scan scope check, which a single-writer flow can run directly)*: one script that, for a finished builder, (a) asserts `git show --stat <sha>` equals the task's declared file list, (b) scans the diff for forbidden additions (`tested =`, `mkForce`, `secrets/`, `/run/agenix`), (c) runs `team_merge` + stages + commits with a supplied task-scoped message, and (d) prints the resulting commit hash. That replaces the repeated hand-run sequence `git show --stat --oneline <sha>` → read the diff → `grep -E "^\+.*(mkForce|tested|/run/agenix|secrets/)"` → `team_shutdown` → `team_merge` → `git add`/`git commit`, and makes the one-task-one-commit scope check mechanical instead of eyeballed.
- **Evidence** (this session `ses_e7237a660ffekWLtRgOxwGjubo` via `opencode.db`: cost $1.199 / 7,236,064 in / 47,305 out / 48,413 reasoning / 18,641,664 cache-read; **151 tool calls**, bash 76 / team_results 14 / team_spawn 13 / read 12 / team_shutdown 10 / team_merge 7): the merge-verification cycle ran **8 times** (T1-T8), each repeating the same six-step sequence; roughly 40 of the 76 bash calls were that cycle. A secondary, smaller idea from the same data: `tools/eval-invariant.sh --host <h> --paths a,b,c` that snapshots the JSON before/after and diffs it — builders re-ran that 18-eval pattern per task and the lead re-ran it twice by hand.
- **NOT built this session** (proposal-only).

---

## 2026-11-10 — `tools/session-stats.py`: collapse the schema-discovery loop the efficiency lens re-runs every session

- **Status**: adopted — `tools/session-stats.py` + `just lens` (2026-12-09).

- **Idea**: one script that prints a single JSON object for the current (or `--session <id>`) session — `cost`, `tokens_{input,output,reasoning,cache_read,cache_write}`, message/step counts, and a per-tool call histogram — reading `session_v2` + `session_message` (the live tables) and falling back to the legacy `session`/`part` pair only when the new ones are empty. It would also serve `tools/self-improve-commit.sh --session-id` callers, which need the same session id today by hand.
- **Evidence** (this session `ses_e3b9f0e24ffe3UZ4GJi3pAhUpl` via `opencode.db`: cost $0.00 on the free model, 78,266 in / 6,670 out / 11,484 reasoning / 2,432,384 cache-read; **54 tool calls = shell 46, read 4, grep 2, glob 1, question 1**): deriving those numbers took **five** ad-hoc `python3` queries because the table names in the lens instructions are stale — `session` returns only rows up to 2026-11-02, `part` and `session_part` return **0** rows for the current session, and the live data is in `session_v2` (44 `session_message` rows, tool calls as `content[].type == "tool"` blocks). Every future pass repeats exactly that discovery.
- **NOT built this session** (proposal-only). Companion staleness note (record-only, `modules/home/opencode/agents/build.md` is not on the self-improve allow-list): the lens text points at `session.cost` and the `part` table; it should name `session_v2` / `session_message`.

---

## 2026-11-11 — re-confirm `session-stats.py` (2026-11-10): the lens still names `session`/`part`, which are empty for a live session

- **Status**: duplicate — see 2026-11-10 (the `session_part` empty-on-live caveat is folded into the helper).

- **Idea**: same as the 2026-11-10 `tools/session-stats.py` proposal above — one call returning `cost` / `tokens_*` / per-tool histogram for the current session, preferring `session_v2` (and `session_message`) and only falling back to `session`/`part`. This session adds one fact worth baking in: **`session_part` also returns 0 rows for a live session** (only `session_v2` had the row, and `part`/`session_part` fill at flush), so a helper must treat "empty part table" as "not flushed yet", not as "no tool calls".
- **Evidence** (this session `ses_e33595a27ffeb8AY5rJbsRYyWR` via `opencode.db`): cost $0.0 on the free model, 47,585 in / 4,934 out / 5,585 reasoning / 762,880 cache-read / 1,996 cache-write; **6 shell calls hit `opencode.db`**, of which **4 were schema/table rediscovery** — `SELECT … FROM session` returned nothing, `.tables` + `PRAGMA table_info` on both `session` and `part`, a retry against `session_v2`, then `part` and `session_part` both counting **0** rows before the real numbers came out of `session_v2`. Two consecutive sessions have now paid this; the queries themselves are fixed and cheap, only the table names move.
- **NOT built this session** (proposal-only).

## 2026-11-19 — `tools/gcp-can.sh`: one capability probe instead of a dozen `gcloud`/REST round-trips
- **Status**: moved — GCP/OpenTofu work lives in the python-tofu project.

- **Idea**: a read-only helper that answers "what can this credential actually do here?" in one call — `gcp-can.sh <principal> --project P [--billing-account B] [--org O] [--permissions a,b,c]` — printing (a) the principal's effective bindings at each scope, (b) `projects:testIamPermissions` results **filtered per permission to the scopes where that permission is valid** (so `cloudbilling.*` is probed on the billing account, not the project, instead of returning `400 INVALID_ARGUMENT`), (c) `iam roles describe` for a role's included permissions, and (d) a `--dry-run` mode for the one write that keeps coming up (budget create) that creates and immediately deletes, or uses a read-only preflight where the API has one.
- **Evidence** (this session `ses_e12f93087ffeEt7QPHCWGpX5X1` via `opencode.db`: 260 tool calls = **shell 195**, webfetch 6, edit 31, write 6, read 5, execute 14, question 2): roughly ten of those shell calls were the same question asked of a different API — `testIamPermissions` **three** times, two of which failed on invalid arguments (`cloudbilling.billingAccounts.update` and `resourcemanager.projects.create` are not valid on a project resource), `iam roles describe` twice (to establish that `roles/billing.user` has no `billing.budgets.*`), `gcloud services quota list` once (fails — it is `alpha`-only), `gcloud storage buckets create --enable-versioning` once (unrecognised flag; must be `buckets update`), and three budget-create probes (403, 403, 200 — the 200 created a stray `permission-probe-3` budget that had to be found and deleted afterwards). Every answer was decisive once obtained; the cost was entirely in guessing which API surface carries it.
- **NOT built this session** (proposal-only). Companion record-only note: the one "probe" with a side effect is budget create, so a helper must never POST without deleting — the stray probe budget is the failure mode to design out.

---

## 2026-11-24 — `pz-deploy-status <host>`: one JSON preflight instead of a dozen ssh round-trips per deploy
- **Status**: moved — project-zomboid-servers flake input.

- **Idea**: a read-only app in the pz repo (`nix run .#pz-deploy-status -- server`) that prints one JSON object per host for the `pz-deploy` workflow — `branch`, `trackedDirty`, `memAvailableGi`, `pzPin` (from `flake.lock`), `gameUnit`/`installUnit` states plus their start timestamps, connector item mtime + bundled-mod directory listing, and the last `Workshop content ready` line. `--all` would emit both hosts. The skill currently spells out each of these as its own `ssh` heredoc (Phase 0, Phase 3, Phase 4), so the agent re-derives them one call at a time and re-checks the same five facts before and after activation.
- **Evidence** (this session `ses_df47ad884ffeb7YtY5Mh16IZDe` via `opencode.db`: cost $0.00, 114,562 in / 13,189 out / 18,685 reasoning / 2,715,392 cache-read; **61 tool calls = shell 57, execute 2, skill 1, read 1, question 1, edit 1**): **19 of the 57 shell calls are `ssh`** into `server`, all of them deploy preflight/verification rather than work — preflight status+branch+pin, memory, clean-checkout, unit states (twice), install-journal tails (three times), connector tree listing, ini inspection, pack-doctor, and post-boot log greps. Several were re-runs of the same query because a first answer was ambiguous (e.g. the server's CST clock made a fresh install look 6h old, and `is-active` caught a unit mid-shutdown). A single typed JSON payload per host would collapse most of them and remove the clock/locale ambiguity by emitting UTC ISO timestamps.
- **NOT built this session** (proposal-only).

---

## 2026-11-28 — `nix run .#pz-trace`: one bounded call per PZ log/engine question instead of 86 log reads plus 7 jar digs
- **Status**: moved — project-zomboid-servers flake input.

- **Idea**: a read-only app in the pz repo (`nixos-projectzomboid-servers`) with
  two verbs over the *installed* build, both hard-capped in output:
  - `--error <substring> [--host server] [--max-hits N] [--since TS]`: newest
    `~/Zomboid/Logs/*DebugLog*.txt` (or the dedicated log dir over ssh) → the
    first hit with its **full** stack, the ≤30 log lines around it, and an
    occurrence histogram grouped by the innermost non-engine `Lua(MOD).fn`
    frame (`file:line`). That grouping is the whole diagnosis: it separates "one
    call site failing repeatedly" from "the same engine error surfacing through
    many call sites".
  - `--class <fqcn> [--method <name>]`: extract that class from
    `projectzomboid.jar` with `python3 zipfile` (no `unzip` on this box) and
    print `javap -p -c -l` for the class or one method. The `LineNumberTable` is
    what turns a logged `ReturnValues.java:61` into "line 61 is
    `a.callFrame = null`", which is the difference between guessing a cause and
    knowing it.
- **Evidence** (this session `ses_ddcbc4896ffeoEl1jSnijL0foC` via `opencode.db`:
  cost $0.00 on the free model, 629,007 in / 67,567 out / 214,248 reasoning /
  58,791,680 cache-read; **443 tool calls**): **86 of them were shell commands
  over `~/Zomboid/Logs`** — `sed -n` window dumps into 9 MB DebugLogs, repeated
  `grep -c`, `sort | uniq -c` histograms, and re-reading the same file for each
  new question — and **7 more dug into `projectzomboid.jar`** (python `zipfile`
  extraction, then `nix shell nixpkgs#jdk21 -- javap` with three different flag
  sets, because `-p -c` alone hides the line table). The two facts that actually
  decided the bug are exactly what the two verbs would return: `ReturnValues.put`
  line 61 nulls its argument, and its only caller passes
  `MethodArguments.getReturnValues()`.
- **Not a duplicate**: it confirms the *shape* of the 2026-10-15 `oclog` proposal
  (bounded, time-filtered wrapper for a huge log) but applies it to a different
  artifact — PZ DebugLogs need call-site grouping and stack extraction, not
  opencode-log boilerplate collapsing. The 2026-11-24 `pz-deploy-status`
  proposal covers deploy preflight, not log/engine forensics.
- **NOT built this session** (proposal-only).

## 2026-12-04 — a `nix develop`-free invocation path (and a `just check`) for Python devshell projects
- **Status**: moved — external ~/Projects/npl repo.

- **Idea**: when a project's devshell already materialises a stable interpreter
  (`./.direnv/python`, a `bin/<tool>` wrapper, or a `.venv`), agent sessions
  should call *that* for the hot loop (`pytest`, `python -m …`, lint) and reserve
  `nix develop --command` for the one call that must prove the shell itself
  works. Ship it as (a) a one-line "hot loop" note in the project README and
  (b) a single `just check` recipe (compileall + the suite + the project's own
  CLI smoke) so an edit batch is validated once instead of after every file.
  A generic `devshell-run` shim is optional: it would resolve the same
  `.direnv/python`/`bin/*` fallback, but the doc + recipe is the actual fix.
- **Evidence**: this session (`ses_dbe8ca039ffen8eqe31OoZAA6h`) built a library
  in an external flake project (`~/Projects/npl`, no direnv-driven shell active
  in the tool's shell): **85 of 251 `shell` calls (34%)** were wrapped in
  `nix develop --command …`, each paying a fresh devshell entry plus printing a
  ~7-line banner; on top of that, the suite was re-run **26×** and
  `jupyter nbconvert --execute` **22×**, and several batches were just
  `compileall`/import checks. `./.direnv/python` and `bin/npl` existed the whole
  time and were used only twice. Same session also proves a related trap: a
  `PATH=<fakebin>:$PATH nix develop --command …` prefix **loses to the
  devshell's own packages** (the fake `ssh` sat after `nix/store/…-openssh/bin`
  in the resulting `PATH`, so a fake-SSH test silently ran the real client);
  fake-binary tests must use absolute paths or run under `.direnv/python`
  directly, where the prefix survives.
- **NOT built this session** (proposal-only). Related but distinct from the
  2026-10-23 `nix shell` re-entry proposal: that one is about ad-hoc tool
  probes, this one is about a project devshell's per-command entry cost.

---

## 2026-12-07 — `tools/disk-audit.sh`: one command for the four hidden disk-space offenders instead of ~20 ad-hoc probes
- **Status**: adopted — `tools/disk-audit.sh` / `just disk-audit` (2026-12-09): fast, read-only table for filesystems, Nix generations, opencode DB real/freelist/legacy tables, journald, cache/Trash, git garbage; `--json` for scripting. Deliberately omits `du /` and `nix-store --gc --print-dead` (both unbounded).

- **Idea**: a read-only `just disk-audit` / `tools/disk-audit.sh` that prints one table — filesystem fill, the Nix generation count vs current-closure size, `git count-objects -vH` `size-garbage` for every repo under `~/`, `PRAGMA freelist_count` (real vs live bytes) for each `*.db` under `~/.local/share/opencode`, journald usage, and the buckle/`.cache`/Trash du summary — with a `--json` mode. Today each question is rediscovered with a different command, and the ones that matter are invisible to `du`.
- **Evidence** (this session `ses_dae47046effeDelScCCgKWDjGu` via `opencode.db`: cost $0.00, 61,494 in / 9,755 out / 13,041 reasoning / 1,636,864 cache-read; **69 `shell` + 1 `question` tool calls**): roughly 20 of the 69 shell calls were the same "what is big?" question asked four ways, and three of them failed on mechanics alone — bare `du -x -d1 /` and `du -sh /nix/store` both timed out at the 120 s default and had to be resized and re-run, `nix-store --gc --print-dead` was run twice (backgrounded with `nohup … &` it was killed when the tool call returned, freezing the dead list at 4,046 lines; the full foreground run took >10 min), and the old-generation figure was computed twice (`nix-store -qR` over all `system-*-link` vs `/run/current-system`) before it turned out to over-promise by 56 GiB (95.9 GiB of set-difference vs 39.1 GiB actually freed). A single command with baked-in long timeouts and the right measurement per mechanism removes the rediscovery and the two wrong answers.
- **NOT built this session** (proposal-only). Related but distinct from the 2026-09 `git-commit` proposal (that one is commit-workflow churn, this one is disk-space diagnosis); it also complements the ComfyUI evidence at the top of this file, where Nix auto-GC deleting store paths mid-build cost a 25-minute rebuild — knowing the store's real free space *before* the build is the same measurement.

---

## 2026-12-07 — `tools/colibri-run.sh`: start, stop and measure a colibrì engine as one owned process tree
- **Status**: moved — local-LLM engine benchmarking; not nixos-config tooling.

- **Idea**: `tools/colibri-run.sh --model <dir> [--ctx N] [--gpu none|vulkan|cuda] [--cap N] [--measure|--stop]` that (a) refuses to start when any `coli serve`/engine is already alive, or stops it first, (b) records the launcher PID and kills the **launcher and its engine children** on stop, then verifies `/sys/class/drm/card*/device/mem_info_vram_used` is back to baseline, (c) waits for `/health`, (d) on `--measure` runs one fixed 120-token decode plus one 4k-token first pass and prints tok/s together with the `[VK] tier … budget`, `cache=N/layer` and `host pool` lines that decide whether the numbers are meaningful. That replaces the hand-run `nohup coli serve … &` → `sleep 55` → `curl /health` → `curl /v1/chat/completions` → python `tok/s` loop, and bakes in the stop rule this session learned the hard way (see the GOTCHAS entry on orphaned engines).
- **Evidence** (this session `ses_dae6bf2e8ffeEa5ZwEqNJ8BpOD` via `opencode.db`: cost $0.00 / 190,349 in / 28,206 out / 36,503 reasoning / 15,304,320 cache-read; **141 tool calls = shell 115, read 11, edit 10, execute 2, write 1, webfetch 1, question 1**): **27** `coli serve` starts, **20** kill/stop attempts and **20** measurement one-liners (`usage` / `tok/s` parsing). Four measurement rounds were invalid — 0.5, 3.8 and 7.6 tok/s readings were all produced with orphaned engines holding 7 GB of VRAM and ~12 GB of RAM — and two kill attempts terminated the calling shell via `pkill -f`. A correct single-owner runner would have made each round one call and impossible to mis-read.
- **NOT built this session** (proposal-only). Distinct from the 2026-10-27 `local-llm-fit` proposal: that one is Ollama-specific and answers "does this model fit in VRAM / call tools natively"; this one is about *owning a colibrì process tree and producing a trustworthy measurement*, which is the failure mode that consumed most of this session.
---

## 2026-09-29 — put `poppler-utils`/`unzip`/`python3`/`ripgrep`/`fd` on the user profile so agent shells stop hunting store paths

- **Status**: adopted (partial) — `modules/home/core/tools.nix` adds `fd`/`unzip`/`shellcheck`/`shfmt`/`hyperfine`/`nix-tree`; `poppler-utils`/`python3`/`ripgrep` were already on the profile by 2026-12-09 (`pdftotext`, `python3` present; `rg` shipped by a package).

- **Idea**: add those five to an always-on `home.packages` block (not a gated one like `my.programs.goals`), so a bare agent shell can call `pdftotext`/`unzip`/`python3`/`rg`/`fd` directly instead of every session re-deriving a toolchain. The 2026-09-22 entry above only mentioned `home.packages` in passing; this proposes it on its own, with numbers.
- **Evidence** (this session, `ses_f134aca90ffeVPtphu4gj837qE`, counted from `opencode.db` `part` rows where `type='tool'`): 156 `bash` calls / 233 tool calls total (cost $0, 651K input / 51K output / 74K reasoning tokens). Toolchain-only cluster: **15** calls hand-assembling `PT=/nix/store/…-poppler-utils…/bin/pdftotext`, **20** `nix develop -c …` bootstraps whose only purpose was getting `just`+tools onto PATH, **10** `command -v` probes — ≈45 calls (29% of bash) that exist solely because `/etc/profiles/per-user/seanc/bin` (58 entries) has none of them while `sqlite3 perl just direnv jq` are present. Root cause of the stale "always on PATH" belief: `python3` only reaches `home.packages` through `modules/home/goals/config.nix:9` behind `mkIf cfg.enable`, so it vanishes when goals is off.
- **NOT built this session** (proposal-only — a `home.packages` edit is config, and the session's self-improve allow-list excludes it). Payoff once applied: `pdftotext -f N -l N` and `unzip` become one direct call, the store-path hunt disappears, `nix develop -c` drops to a rare fallback, and `tools/vault`'s `nix run .#vault` self-re-exec becomes a safety net instead of the load-bearing path (GOTCHAS.md:13).

---

## 2026-09-29 — `warn-dirty = false` in `nix.settings` to delete the per-call "Git tree is dirty" filters

- **Status**: adopted — `modules/nixos/nix.nix` sets `warn-dirty = lib.mkDefault false` (2026-12-09).

- **Idea**: one line in the existing `settings` block at `modules/nixos/nix.nix:39` — `warn-dirty = false;` (freeform `nix.settings` writes it straight into `/etc/nix/nix.conf`) — so flake commands stop emitting `warning: Git tree is dirty` and the agent stops appending `grep -v "warning: Git…"` to every `nix build`/`nix develop`/`nix flake check` just to keep the output parseable.
- **Evidence** (same session/DB): **19** of the 156 bash calls contain `grep -v "warning: Git…"`, **6** more filter `will be built`/`copying path` noise; `nix config show warn-dirty` → `true` on nix 2.34.8 (run this session) and `/etc/nix/nix.conf` carries no `warn-dirty` line. Trade-off: the dirty-tree warning is a real reproducibility signal for release builds — if that matters, scope it to the agent environment (`NIX_CONFIG='warn-dirty=false'`) instead of the system-wide option.
- **NOT built this session** (proposal-only).

---

## 2026-11-12 — `tools/resolve-log-conflict.sh` to collapse the repeated "keep HEAD, re-append the local block" resolution for append-at-end guidance logs

- **Status**: adopted — `tools/resolve-log-conflict.py` (`just resolve-log-conflict <file>`), 2026-12-09. It is a Python script rather than `.sh` because marker parsing is cleaner there; it keeps the same allow-list scope and the heading-count self-check, and has a `--self-test` covering basic/shared-separator/diff3/no-conflict cases.

- **Idea**: a repo script that, given a conflicted allow-listed append-at-end log (`GOTCHAS.md`, `EFFICIENCY-PROPOSALS.md`, a `modules/home/opencode/commands/*.md` RUN LOG), performs the mechanical resolution this session hand-did three times: keep the HEAD side verbatim, re-append the other side's block after it with a `---` separator, and duplicate any shared trailing closer line. It should also print the entry-count balance it used to self-check (e.g. `grep -c "^## "` vs `grep -c "NOT built this session"`) so a dropped section is caught. Scope it strictly to those paths — for a `.nix` file "keep HEAD" is the wrong move (see `modules/home/opencode/commands/git-pull-master.md` RUN LOG 2026-11-12).
- **Evidence** (this session `ses_e300a1a1fffe62ok4T0elHz8vV` via `opencode.db`): cost $0.0826, 360,731 in / 8,283 out / 13,029 reasoning / 5,242,624 cache-read; **59 tool calls = bash 49 / edit 11**. All three rebase conflicts were the same class (`GOTCHAS.md` ×2, `EFFICIENCY-PROPOSALS.md` ×1) and consumed **8 of the 11 edits** plus ≈8 bash inspections (marker greps, `git show` of each incoming commit, tail checks) — ≈16-18 calls, roughly 30% of the session, for a resolution whose shape never varied. These files only append, so once the incoming block is identified the merge is deterministic.
- **NOT built this session** (proposal-only).

---

## 2026-12-09 — `just browser-probe`: one helper for "launch Helium headless, read the profile/policies back over CDP, clean up"

- **Status**: open
- **Idea**: a `tools/browser-probe.sh` (plus a tiny committed `probe-extension/` with `permissions: ["bookmarks"]`) that wraps the sequence every Chromium-family verification in this repo hand-rolls: start `…/opt/helium/helium --ozone-platform=headless --user-data-dir=<tmp> --remote-debugging-port=<free> --load-extension=<probe-ext>`, wait for `/json/list`, run one `Runtime.evaluate` expression against a page target, print the value, kill the process, delete the profile. Subcommands worth having: `--bookmarks` (dump `chrome.bookmarks.getTree()`), `--policy` (start with a given `policies/managed` dir + `--vmodule=*policy*=3` and report which policy files loaded), `--prefs` (seed `Default/Preferences`/`Default/Bookmarks` from a JSON file and report the values read back), and `--lang` (prove prefs were adopted via `navigator.language`). It should always call the **unwrapped** binary — the pinned wrapper passes a literal `${NIXOS_OZONE_WL:+…}` argv entry that makes any headless run with a target fail with "Multiple targets are not supported in headless mode" (GOTCHAS.md:3137).
- **Evidence** (this session `ses_da4bb9fcefferqd5Ltx2cK3c4H` via `opencode.db`: cost $0 (free model), 104,556 in / 28,781 out / 38,764 reasoning / 9,753,216 cache-read; **129 tool calls = shell 103 / edit 13 / write 8 / execute 3 / skill 2**): **38 of the 103 shell calls (37%)** are this one shape — 5 failed headless-flag variants (`--headless=new`, `--dump-dom` with a URL), 2 self-kills from `pkill -f` (now in GOTCHAS), 3 throwaway CDP clients rewritten in `/tmp`, port collisions, and the same `/json/list` + `node cdp-eval.mjs` pair repeated for every question (bookmarks, language, policy table). Two of those calls exist only to rediscover that `chrome://policy` is a blank WebUI under `--headless`. The same recipe is written out longhand in the 2026-12-08 Helium GOTCHAS entry, so it is already recurring across sessions.
- **NOT built this session** (proposal-only — a repo tool is normal task work, not a self-improve commit).

---

## 2026-12-23 — `just input-src <input>`: resolve a flake input to its store source path instead of scanning `/nix/store/*-source`

- **Status**: open
- **Idea**: a small helper (`tools/input-src.sh`, `just input-src <input> [subpath]`) that prints the store path of a flake input's source tree (e.g. `nix eval --raw --impure --expr '(builtins.getFlake (toString ./.)).inputs.nixpkgs.outPath'`, with a `nixpkgs` shortcut via `nixosConfigurations.<host>.pkgs.path`) and optionally `cat`/`grep` a relative path inside it. It replaces hand-written `for d in /nix/store/*-source; do [ -f "$d/pkgs/..." ]` scans and `grep -rn … /nix/store/*-source` loops when reading upstream package recipes or builder sources, and avoids the dead end this run hit (`nix eval .#inputs.nixpkgs.outPath` has no flake `inputs` attribute).
- **Evidence** (this session `ses_d5c5a3546ffeGCkRyYvYtgAI8o` via `just lens`: cost $0.00, 57,178 in / 6,899 out / 7,878 reasoning tokens, **46 shell calls**): the top command buckets are `for d` ×5 and `grep -rn` ×8 — 5 `/nix/store/*-source` loops plus store-path greps (~10 of 46 shell calls, ~22%) used solely to locate the pinned nixpkgs `pkgs/by-name/lo/localsend/` and `pkgs/development/compilers/flutter/build-support/build-flutter-application.nix` while debugging a broken localsend launch. A single path-resolving helper would collapse each hunt to one call.
- **NOT built this session** (proposal-only).
