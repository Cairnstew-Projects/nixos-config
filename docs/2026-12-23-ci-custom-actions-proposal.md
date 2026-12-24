# CI Custom Actions Proposal — deterministic + opencode

**Date:** 2026-12-23
**Status:** Phase 1 implemented — D1–D4 (`setup-nix`, `check-format`,
`check-eval`, `check-nixtests`) and D12 (`host-branch-merge`) landed via
PR #247 and `CI` is green on `master`. The repo now has its own OpenCode
Console OIDC credential (`nixos-config CI/CD`, client id `sk_c1a03323-…`),
verified by a green push gate. Phases 2–4 remain proposals; no opencode
action has been implemented yet.

## Current baseline

The rebuilt CI/CD on `master` is:

| Workflow | Role | Model spend |
|---|---|---|
| `.github/workflows/ci.yml` | Repo CI: `actionlint`, `nixpkgs-fmt --check`, `nix flake metadata`, per-host `nix eval` (all 6 hosts), `nixtests`, aggregate `ci` status check | no |
| `.github/workflows/opencode-ci.yml` | opencode-ci defaults caller (issues, PRs, push gate, `workflow_dispatch`) | yes (budget-gated via opencode-ci OIDC gate) |
| `.github/workflows/opencode-scheduled.yml` | Explicit daily cron (20:31 UTC) for implement/harden/docs/slop | yes |
| `.github/workflows/opencode-failure-review.yml` | Failure sweep + bounded repair (05:53 UTC) | yes |
| `.github/workflows/upstream-receive.yml`, `release-digest.yml`, `upstream-setup.yml` | repo-connect receivers + onboarding | no |

Supporting facts:

- The old workflows are archived under `archive/github-workflows/`.
- `CI` is green on `master`; the host-branch → `master` loop was restored
  deterministically as `.github/workflows/host-branch-merge.yml` +
  `tools/ci/host-merge.sh` (D12, PR #247).
- Existing local building blocks that new actions should reuse: `justfile`
  recipes (`check-all`, `fmt-check`, `eval <host>`, `nixtests`, `shell-lint`,
  `git-preflight`, `module-eval`, `gotcha`), `tools/*.sh`, `scripts/*.sh`,
  `tests/*_test.nix`, `modules/nixos/secrets/secrets-manifest.json`.
- The `opencode ci` OIDC block is resolved: the repo has its own OpenCode
  Console credential (`sk_c1a03323-…`, commit 91f0b7f5, wired into
  `opencode-ci.yml`, `opencode-scheduled.yml`, `opencode-failure-review.yml`)
  and the push gate is green (see the `GOTCHAS.md` 2026-12-23 entry).

## Conventions for new custom actions

### Deterministic actions

- **One concept per action.** Logic lives in the repo (`tools/ci/<name>.sh` or
  a flake app) so it is runnable locally and in CI; the GitHub composite action
  in `.github/actions/<name>/action.yml` is a thin, SHA-pinned wrapper that
  installs/uses Nix and exposes the check through `uses: ./.github/actions/<name>`.
  The same script is what opencode-ci's `setup:`/`checks:` strings call, so a
  generated PR is validated by exactly the same check.
- Read-only token by default; no decryption or secret printing. Actions that
  build/push caches are the only ones that need `contents: write`/
  `CACHIX_AUTH_TOKEN`.
- Failures emit `::error file=…,line=…` annotations and a summary table; where
  useful they emit a JSON output for a downstream matrix (e.g. `ci-plan`).
- Every action is also a `just` entry (`just ci-<name>`).

### Opencode actions

- Implemented as local prompt templates in `prompts/<name>.md`, authored with
  `opencode-ci prompt new <name>` and checked with
  `opencode-ci prompt lint --strict prompts/<name>.md`.
- A thin workflow/action wrapper always runs `opencode-ci` with
  `command: gate` first and branches on `should_run`; OIDC credentials only
  (`oidc: true`, `production` for schedules/push, `pr-review` for PR jobs).
  New manual/paid workflows default to `workflow_dispatch` with
  `confirm-spend: false`; `plan`/read-only is the default mode, `apply` only on
  an explicit schedule or trusted PR path.
- Deterministic checks stay authoritative: a prompt run gets deterministic
  findings as context/artifacts and its result is re-checked by the composite
  actions before any PR is opened. Workspace/config write scope is limited via
  `add-paths`; protected paths (`.github/`, `.opencode-ci.json`, `prompts/`,
  `opencode.json`) stay restored, and secrets/blobs are never context.
- Artifacts (14-day retention) are uploaded by the action; budgets are tracked
  by the existing service-account credential.

### Proposed layout

```text
.github/actions/<name>/action.yml   # thin composite wrappers
tools/ci/<name>.sh                  # deterministic logic (or nix flake app)
prompts/<name>.md                   # opencode prompt templates (strict-linted)
.github/workflows/                  # current 7 files + purpose-named additions
tests/                              # nixtest suites / shell tests for ci tools
```

Keep composite actions in this repo first; promote one to an org-level action
only when a second Cairnstew-Projects repo needs the same thing.

## Deterministic actions catalog

| # | Action | Pri | Trigger | What it does / why | Reuses / notes |
|---|---|---|---|---|---|
| D1 | `setup-nix` | P0 | Every Nix job | One pinned Nix install + store cache (flake.lock key) wrapper; also ships `tools/ci/install-nix.sh` for opencode-ci's string-based `setup:` (which cannot use `uses:`). Replaces the three duplicated install/cache blocks in `ci.yml` and the curl installer in both opencode-ci callers. | `cachix/install-nix-action`, `nix-community/cache-nix-action` (already SHA-pinned in `ci.yml`). |
| D2 | `check-format` | P0 | PR/push, opencode-ci `checks` | Pinned flake `formatter` + `nixpkgs-fmt --check` over `*.nix` excluding `templates/`, `result*`; annotation per failing file. Currently inline in `ci.yml` and duplicated in `opencode-ci.yml` checks. | `just fmt-check`, archived `format-check.yml`. |
| D3 | `check-eval` | P0 | PR/push, opencode-ci `checks` | `nix flake metadata` + per-host `nix eval --raw ".#nixosConfigurations.<host>.config.system.build.toplevel.drvPath"` (all 6 hosts, optional `--hosts`); per-host status/timing output. Explicitly does **not** run `nix flake check --no-build` (widevine IFD trap in `GOTCHAS.md`). | Inline loop at `ci.yml:98`; `just eval`. |
| D4 | `check-nixtests` | P0 | PR/push, opencode-ci `checks` | `nix run .#nixtests-run` with optional suite selection (`tools/nixtest-filter.py`) and parsed pass/fail summary. | `just nixtest`, `just nixtest-only`, `tests/`. |
| D5 | `ci-plan` | P1 | PR/push, workflow matrix source | Deterministic changed-path → affected targets JSON: `hosts[]`, `packages[]`, `devshells`, `templates`, `secrets`, `needs_tests`, `docs_only`. Restores path-aware selection from archived `smart-ci.yml` without a third-party path filter; feeds matrix jobs and opencode context. | Archived `smart-ci.yml` filter map; `git diff --name-only`. |
| D6 | `check-modules` | P1 | PR touching `modules/**` | Salvages archived `module-lint.yml`: every `default.nix` is import-only (no `config`/`options` assignments), multi-file modules have `meta.nix`, options/config symmetry warnings, README presence info; scoped to changed module dirs first. | Archived `module-lint.yml`; `modules/AGENT.md`. |
| D7 | `check-secrets` | P1 | PR touching `modules/nixos/secrets/**` or manifest | No decryption: manifest ↔ `.age` file bijection, manifest schema (`name`/`scope`/`owner`/`group`/`mode`), scope maps to a defined key group, no plaintext-looking/new unencrypted secret files, unguarded `config.age.secrets."<name>"` references flagged when scope/hosts exclude a config. | `SECRETS.md`, `modules/nixos/secrets/secrets-manifest.json`; `agenix-manager` rules. |
| D8 | `check-scripts` | P1 | PR touching `scripts/**` or `tools/**` | `shellcheck -x` on `scripts/*.sh tools/*.sh` (and `bash -n` fallback); matches local `just shell-lint`. | `just shell-lint`, `tools/`/`scripts/`. |
| D9 | `check-workflows` | P1 | PR touching `.github/**` | `actionlint` + `zizmor` + external-action 40-char SHA pin check + `on.schedule` allowlist + opencode-ci caller shape guards (companion to the control repo's `scripts/check-workflows.sh`). | `ci.yml` actionlint step; org runbook allowlist; `templates/` conventions. |
| D10 | `check-guidance-refs` | P2 | PR touching guidance/docs | Verifies every `path:line` reference in changed `AGENTS.md`, `GOTCHAS.md`, `modules/**/AGENT.md`, `docs/`, skills/commands exists and is in range; warn-only first. Prevents the class of stale citations recorded in recent RUN LOGs. | Same evidence rule as `tools/self-improve-commit.sh`; `just gotcha` uses line numbers too. |
| D11 | `build-cache` | P1 | Nightly schedule, push `master`, manual | Builds host toplevels, packages and devshells on a bounded matrix and pushes to Cachix (`CACHIX_AUTH_TOKEN` already a repo secret) or the Actions store cache; restores the warm-cache value of archived `build-cache.yml`/`package-check.yml`. | Archived `build-cache.yml`, `package-check.yml`, `ci.yml`; repo secret `CACHIX_AUTH_TOKEN`. |
| D12 | `host-branch-merge` | P0 | Push to `desktop`, `laptop`, `server`, `wsl`, `minimal`, `oracle` | Restores the archived `merge-per-host.yml` loop deterministically: validate the pushed host branch (`check-eval` for that host), open/update PR `<host> → master`, enable auto-merge (direct REST fallback if rejected), and never self-merge before the host eval passes. Without it, `master` stops following host branches (the current manual PR #239 gap). | Archived `merge-per-host.yml`; `modules/nixos/gitreposync/README.md`. |
| D13 | `flake-update` | P2 | Weekly schedule, manual | Runs full `nix flake update` with `NIX_CONFIG="access-tokens = github.com=${{ github.token }}"` (rate-limit lesson in `GOTCHAS.md`), verifies `flake.lock` changed, opens/updates a PR with lock diff summary. Pairs with opencode `flake-update-review`. | `flake.nix`/`lock`; `just update` only covers primary inputs. |
| D14 | `template-validate` / `release-iso` | P2 | PR on `templates/**` / manual release | Deferred; archived workflows are available as source (`runtime`/`script` checks, ISO + Ventoy bundle build). Revisit once the P0/P1 set is stable. | `archive/github-workflows/{template-validate,release-nixos-iso}.yml`, `templates/`, `scripts/join-iso.sh`. |

## Opencode actions catalog

All entries below require the Console OIDC trust fix first. Built-in
opencode-ci actions already cover generic issue triage/fix, PR review-fix,
harden/verify, docs, slop, failures/ci-review, gate, upstream propose/receive
and schedule planning; these are **repo-specific additions**, not duplicates.

| # | Action | Pri | Trigger | Model job (prompt template) | Deterministic partner / guardrails |
|---|---|---|---|---|---|
| O1 | `guidance-audit` | P0 | Weekly schedule + `workflow_dispatch` | `prompts/guidance-audit.md` (agent `plan`): compare `AGENTS.md`, `STRUCTURE.md`, `HEATMAP.md`, `SECRETS.md`, module `AGENT.md`s and skills against the tree; output append-only RUN LOG entries / docs PR proposals (follows §11 self-improvement), never code. | D10 `check-guidance-refs` + `just gotcha`/grep outputs as context; `add-paths` limited to docs/guidance; `mode: apply` only on schedule. |
| O2 | `flake-update-review` | P1 | After D13 PR / manual dispatch | `prompts/flake-update-review.md` (`plan`): summarize `flake.lock` revs, read eval/check results, flag likely breakage from known traps, post a PR comment with next steps. | D13 `flake-update`, D3 `check-eval` results; read-only, no push. |
| O3 | `build-failure-triage` | P1 | `workflow_run` failure of `CI`/`build-cache` | `prompts/nix-build-triage.md`: classify failed job logs + failed host/package, search GOTCHAS, propose minimal fix or issue; bounded. Complements generic `opencode failure review` with Nix-specific log/context collection. | Deterministic log/diagnostic collection; opencode-ci `gate` + autofix guard; protected paths restored. |
| O4 | `module-audit` | P1 | Manual/weekly | `prompts/module-audit.md`: use D6 findings + changed module tree; check `modules/AGENT.md` layout, `my.*` option naming, `mkDefault`, tests/meta/docs completeness; open bounded PR updating `modules/`, `tests/`, docs. | D6 `check-modules`, D4 `check-nixtests`, D3 `check-eval` before/after in generated PR; `add-paths modules tests docs`. |
| O5 | `docs-sync-nixos` | P1 | Schedule / push `master` | Local `prompts/docs-sync-nixos.md` overriding built-in `docs` cadence: enforce repo doc invariants (README systems table, STRUCTURE host blocks, AGENTS §3.2 host/profile tables, HEATMAP command rows). | D10 references; `docs-cadence`/`docs-day`; `add-paths` docs only, protected paths automatic. |
| O6 | `nixos-pr-review` | P1 | `pull_request` | Local `prompts/nixos-pr-review.md` wired via `review-template` for the existing PR job: review against `AGENTS.md`/`modules/AGENT.md` (profiles, mkDefault, secrets `?` guard, upstream meta, module layout), hidden eval risks; read-only findings first. | D3/D2/D4 checks already run on the PR; context limited to diff + D5 plan + AGENTS/STRUCTURE. |
| O7 | `secrets-drift-audit` | P2 | Monthly/manual | `prompts/secrets-drift-audit.md` (`plan`): read D7 manifest/scope/usage findings; report undocumented/unused secrets, host/scope drift, and docs updates only — never edits `.age` files or secret contents. | D7 `check-secrets`; read-only, no write paths. |
| O8 | `nixos-implement` | P2 | Scheduled `opencode-scheduled.yml` | Local `prompts/nixos-implement.md` (optional `implement-template`) requiring AGENTS/GOTCHAS reading, profile inheritance (no pasted host config), and full local verification before proposing changes; replaces default `implement` only when tuned. | D1–D4, `just check-all` equivalents; gate/autofix as today. |
| O9 | `release-notes` | P2 | `release` published / manual | `prompts/release-notes.md`: draft release notes from git log + docs + ISO/package artifacts; human approval to publish. | D14 `release-iso`; read-only draft/comment. |

## Suggested sequencing

1. **Phase 0 (prerequisite):** fix OpenCode Console OIDC trust for
   `Cairnstew-Projects/nixos-config` so opencode-ci gates and model jobs can
   authenticate (otherwise only deterministic actions can run).
2. **Phase 1 (deterministic, parity + unblock):** D1 `setup-nix` (refactor
   `ci.yml`, `opencode-ci.yml`, `opencode-scheduled.yml` to one install/cache
   path), D2–D4 `check-format`/`check-eval`/`check-nixtests` (replace inline
   duplicates, give opencode-ci `checks:` the same commands), D12
   `host-branch-merge` (restores host→`master` rollout).
3. **Phase 2 (deterministic breadth):** D5 `ci-plan`, D6–D9
   `check-modules`/`check-secrets`/`check-scripts`/`check-workflows`, D11
   `build-cache`; wire `ci-plan` matrix into `ci.yml` and cache push on
   `master`.
4. **Phase 3 (opencode, first value):** O1 `guidance-audit`, O2
   `flake-update-review` (+D13), O3 `build-failure-triage`, O4 `module-audit`,
   O5 `docs-sync-nixos`; each prompt strict-linted and each wrapper gated.
5. **Phase 4 (cleanup/optional):** D10 `check-guidance-refs`, D14
   templates/ISO release, O6–O9 prompts.

## Open decisions

- **Deterministic home:** scripts under `tools/ci/` invoked by composite
  actions (recommended; no Nix required to read them) vs flake apps
  (`nix run .#ci-…`, stronger typing/identifier reuse but requires Nix locally).
- **Action location:** local `.github/actions/` first (recommended) vs a new
  org-level action repo/repo-connect-style shared actions once a second repo
  needs them.
- **OpenCode triggers:** fold new prompts into existing defaults/scheduled
  callers where they map to built-ins (review/docs/implement); add
  purpose-named manual/scheduled workflows only for genuinely new paid jobs
  (recommended), each with an explicit `on.schedule` allowlist entry.
- **Budget/cadence:** confirm spend caps and unused cron slots for new
  opencode actions before adding `schedule:`; existing slots used: 18:11,
  19:23, 20:31, 20:37, 21:49, 22:17, 23:03 UTC scheduled; failure review
  05:41–05:53 UTC.
- **First batch to build:** recommended Phase 1 (D1, D2, D3, D4, D12).
