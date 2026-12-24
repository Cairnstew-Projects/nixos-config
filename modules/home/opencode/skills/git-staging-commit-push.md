---
name: git-staging-commit-push
description: "Use when staging, committing or pushing changes in nixos-config — writing properly formatted commit messages for the branch-per-host model, pushing to host branches, and monitoring the resulting CI run."
---

# Git Staging, Commit & Push Workflow

> Skill for staging, committing, and pushing changes with proper formatting and CI monitoring in nixos-config

## Overview

This skill covers the local git workflow for nixos-config: staging changes, writing properly formatted commit messages, pushing to host branches, and monitoring CI results. It works within the branch-per-host model documented in `skills/git-repo-management.md`.

## Quick Reference

```bash
# 1. Check status
git status

# 2. Format all .nix files
nix fmt

# 3. Stage changes
git add -A

# 4. Commit with prefix tag
git commit -m "[nix] description of change"

# 5. Push to current host branch
git push

# 6. Monitor CI
gh run list --branch=$(git branch --show-current) --limit=5
```

## Step-by-Step Workflow

### Step 1: Check Working Tree Status

```bash
git status
git diff --stat
```

Ensure you understand what changed and why. If the tree is dirty from an in-progress operation (e.g., a refactor or deploy), finish that first.

### Step 2: Format Nix Files

Always format before committing to avoid CI format-check failures:

```bash
nix fmt
```

This runs `nixpkgs-fmt` on all `.nix` files. The formatter is pinned in the flake as `formatter.x86_64-linux`.

**Note:** A few files in `templates/*.nix` may have pre-existing format issues that aren't your responsibility. If `nix fmt -- --check` shows failures only in templates, that's expected.

### Step 3: Review Changes

```bash
git diff
git diff --cached
```

Check that:
- Only intended files changed
- No secrets or sensitive data are exposed
- Changes are logically complete
- Comments explain *why* changes are made (per repo convention)

### Step 4: Stage Changes

```bash
# Stage everything
git add -A

# Or stage specific files
git add path/to/file.nix
```

**Never stage secrets files** (`modules/nixos/secrets/*.age`, plaintext tokens, etc.).

### Step 5: Commit with Proper Format

#### Commit Message Format

```
[prefix] Short description (≤72 chars)

Optional body (wrap at 80 chars):
- Explain WHY, not just WHAT
- Reference related issues or findings
```

#### Prefix Tags

Use the appropriate prefix based on what changed:

| Prefix | Use For |
|--------|---------|
| `[nix]` | General NixOS/Nix changes |
| `[home]` | Home Manager configuration |
| `[opencode]` | OpenCode skills, commands, config |
| `[ci]` | GitHub Actions workflows |
| `[flake]` | flake.nix, flake inputs, flake-parts |
| `[deploy]` | Deployment configs, justfile recipes |
| `[iso]` | ISO/bootable image changes |
| `[ventoy]` | Ventoy multi-boot system |
| `[secrets]` | agenix secret management |
| `[docs]` | Documentation only |
| `[test]` | Tests and test infrastructure |
| `[refactor]` | Code restructuring (no behavior change) |
| `[fix]` | Bug fix |
| `[feat]` | New feature |
| `[chore]` | Maintenance, dependency updates |

#### Examples

```bash
# Simple change
git commit -m "[nix] Enable bluetooth on laptop"

# With body explaining why
git commit -m "[nix] Add memory limit to opencode-web service

Prevents OOM kills when running parallel builds.
Sets MemorySwapMax=4G and opts out of systemd-oomd."

# Multi-file refactor
git commit -m "[refactor] Consolidate host-specific audio config into workstation profile

Moves duplicated pipewire settings from laptop/desktop/default.nix
into profiles/system/workstation.nix to reduce duplication."

# CI change
git commit -m "[ci] Add path filter for format-check workflow"
```

### Step 6: Push to Host Branch

Push to the current branch (which should be your host branch):

```bash
git push
```

This triggers the **branch-per-host CI pipeline**:

```
push to origin/<host> → host-branch-merge.yml validates (check-eval.sh <host>) → PR to master → auto-merge (direct REST fallback)
```

**Important:** Never push directly to `master`. Always push to your host branch and let CI create the PR.

#### How Auto-Merge Works

The `Host Branch Merge` workflow (`.github/workflows/host-branch-merge.yml`,
driving `tools/ci/host-merge.sh`) runs on pushes to host branches (`desktop`,
`laptop`, `server`, `wsl`, `minimal`, `oracle`):
1. Validates the pushed host (`bash tools/ci/check-eval.sh "$HOST"`)
2. Opens a PR `<host> → master`, or reuses an existing open one
3. Enables auto-merge (`gh pr merge --auto --merge`); if GitHub rejects
   auto-merge it falls back to `PUT /pulls/<pr>/merge`

The workflow's own host eval is the merge gate: `gh pr merge --auto --merge`
merges once `check-eval.sh <host>` has passed, or falls back to the REST merge
endpoint if auto-merge is rejected. The PR's `ci` run (`.github/workflows/ci.yml`)
reports separately and is not currently a required check in the `master` ruleset;
if the PR conflicts with `master`, the merge fails and the PR stays open.

#### When Your Branch Falls Behind Master

If another host merged first, your auto-merge PR may have conflicts. Fix this by merging master into your branch:

```bash
git fetch origin
git merge origin/master
# resolve conflicts if any
git push origin <your-branch>
```

The workflow will reuse the open PR (or open a fresh one) and merge it once the host eval passes.

### Step 7: Monitor CI

After pushing, monitor CI status:

**Using the ci-monitor CLI (recommended — returns structured JSON):**
- `ci-monitor list` → see recent runs
- `ci-monitor watch` → block until terminal (default: 1800s timeout)
- `ci-monitor view --run-id <id>` → full details for a specific run

**Or manually:**
```bash
gh run list --branch=$(git branch --show-current) --limit=5
gh run watch
gh run view <run-id>
```

#### What CI Does

The old workflow set (`smart-ci.yml`, `format-check.yml`, `pr-checks.yml`,
`local-verify.yml`, `merge-per-host.yml`) was archived to
`archive/github-workflows/` on 2026-12-23 and rebuilt on opencode-ci:

| Workflow | Trigger | What It Checks |
|----------|---------|----------------|
| `CI` (`ci.yml`) | push to `master`, PRs, `workflow_dispatch` | `static checks` (actionlint + `tools/ci/check-format.sh`), `flake + host eval` (`tools/ci/check-eval.sh` over all hosts), `nixtests` (`tools/ci/check-nixtests.sh`), aggregate `ci` check |
| `Host Branch Merge` (`host-branch-merge.yml`) | Push to host branches | `check-eval.sh <host>`, opens/updates `<host> → master` PR, enables auto-merge |
| `opencode ci` (`opencode-ci.yml`) | issues, PRs, push `master`, `workflow_dispatch` | opencode-ci gate on push, PR review/fix, issue triage/fix |
| `opencode failure review` (`opencode-failure-review.yml`) | failed watched workflow, daily cron | failure sweep issues + bounded repair |
| `opencode scheduled` (`opencode-scheduled.yml`) | daily cron | scheduled implement/harden/docs/slop work |

#### Common CI Failures and Fixes

| Failure | Fix |
|---------|-----|
| `static checks` fails (format) | Run `just fmt` / `just ci-format` and recommit |
| `static checks` fails (actionlint) | Run `nix shell nixpkgs#actionlint --command actionlint` and fix the workflow |
| `flake + host eval` fails | `just ci-eval <host>`; check nix syntax, missing imports, or undefined options |
| `nixtests` fails | `just ci-nixtests` and fix the failing suite |
| `ci` aggregate fails | one of `static`, `flake + host eval`, or `nixtests` failed or was skipped — read its log |
| `Host Branch Merge` fails | `just ci-host-merge <host> --dry-run` to inspect; check the failed step log |
| auto-merge PR has conflicts | Merge master into your branch, push again |
| `opencode ci` fails at the usage gate | check the OIDC credential in `.github/workflows/opencode-ci.yml` (repo must have its own Console key) |

## Handling Multiple Logical Changes

If you have several unrelated changes, commit them separately:

```bash
# Stage and commit change 1
git add path/to/file1.nix
git commit -m "[home] Update ghostty theme settings"

# Stage and commit change 2
git add path/to/file2.nix path/to/file3.nix
git commit -m "[nix] Fix tailscale firewall rules"
```

This creates atomic commits that are easy to review, revert, or bisect.

## Pre-Commit Checks

Before committing, run these optional checks:

```bash
# Quick flake check (eval only, no builds)
nix flake check --no-build

# Lint changed .nix files
nix-lint path/to/changed-file.nix

# Build current host (takes longer)
nix build .#nixosConfigurations.$(hostname).config.system.build.toplevel
```

## Undoing Changes

### Unstage a file

```bash
git restore --staged path/to/file.nix
```

### Discard uncommitted changes

```bash
git restore path/to/file.nix
```

### Amend the last commit (before push)

```bash
git commit --amend -m "[nix] Updated description"
```

### Revert a pushed commit

```bash
git revert <commit-hash>
git push
```

## Syncing with Other Host Branches

If your host branch is behind master (e.g., another host merged first):

```bash
git fetch origin
git rebase origin/master
git push
```

The `gitRepoSync` service handles this automatically via `mergeUpstream = "ff-only"`, but you may need to do it manually if there are conflicts.

## Troubleshooting

### "Permission denied" on push

Ensure SSH keys are configured or use HTTPS with a valid token.

### CI doesn't trigger

- Check the branch name is in the workflow's `on.push.branches` list
- Verify the workflow file isn't disabled or has syntax errors

### Format check fails but `nix fmt` passes

- You may have unstaged formatting changes. Run `git diff` to check.
- Some templates have pre-existing format issues (known, not your problem).
- The format check also runs on the auto-merge PR to master — if your branch is behind master, the PR may pick up format issues from other branches.

### Eval check fails after clean local build

- CI may be evaluating a different host or using different inputs
- Check the CI logs for the specific host that failed
- Run `nix eval .#nixosConfigurations.<host>.config.system.build.toplevel` locally

### Auto-merge PR has merge conflicts

Your branch fell behind master. Merge master into your branch:

```bash
git fetch origin
git merge origin/master
# resolve any conflicts
git push origin <your-branch>
```

The workflow will create a new PR and attempt to merge it.

### Auto-merge PR is rejected ("unstable status" / checks pending)

The `master` ruleset currently has no required status checks (only
deletion/non-fast-forward). `tools/ci/host-merge.sh` first tries
`gh pr merge --auto --merge`; if GitHub rejects it (e.g. "unstable status" while
the PR's checks are pending), the script falls back to the REST merge endpoint
after its own `check-eval.sh <host>` validation has passed. If that merge fails
(e.g. conflict with `master` or a newly added required check is red), the PR
stays open; fix the cause and rerun, or merge by hand:

```bash
gh pr merge <pr-number> --merge --repo Cairnstew-Projects/nixos-config
```

## See Also

- `skills/ci-monitoring.md` — Blocking CI monitoring with structured JSON output
- `skills/git-repo-management.md` — Branch-per-host model, gitRepoSync service, conflict strategies
- `skills/deploy-workflow.md` — Deployment and activation workflow
- `AGENTS.md` §9 Style & Lint — Formatting rules and conventions
- `STRUCTURE.md` § `.github/` — current workflow and composite-action inventory

---

## RUN LOG

### 2026-10-20 — Pre-Commit Checks: `nix flake check --no-build` cannot validate this flake
- Lesson: the Pre-Commit Checks section lists `nix flake check --no-build` as the
  quick local check, so this session ran it twice (a few minutes plus a capped
  OOM) before finding the repo's own notes. It cannot complete here: the flake
  needs eval-time-only source paths realised, and `--no-build` refuses them.
  The observed failures were `path '...-skills' is not valid` while evaluating a
  host toplevel, and then `path '...-source' is not valid` while checking
  `checks.x86_64-linux.build-desktop` — the same class as the `-secrets` entry
  at `GOTCHAS.md:556`.
- Fix: use the sequence CI actually runs instead of `--no-build` —
  `nix eval .#nixosConfigurations.<host>.config.system.build.toplevel.drvPath`
  per host, then `nix eval .#packages.x86_64-linux` / `.#checks.x86_64-linux` /
  `.#nixosModules` / `.#overlays` with `--apply 'x: builtins.length
  (builtins.attrNames x)'`. See `.github/workflows/smart-ci.yml:137`.

### 2026-10-22 — self-improve RUN LOG appends make every master→host sync conflict

- Lesson: syncing `server` with `master` conflicted in exactly one file — this
  command's RUN LOG — because both branches had appended a 2026-10-22 entry
  (`modules/home/opencode/commands/git-commit-push.md:279` on server,
  `modules/home/opencode/commands/git-commit-push.md:284` on master). The same
  conflict had already failed the auto-merge of the preceding self-improve push
  (`39772128081` → `CONFLICT (content): Merge conflict in
  modules/home/opencode/commands/git-commit-push.md`), so its three commits sat
  unmerged on `origin/server` until this manual sync. Self-improve commits are
  append-only but land on whichever host branch was active, so shared RUN LOG
  files (`modules/home/opencode/{commands,skills}/*.md`) accumulate same-file
  edits across host branches by design.
- Fix: when a host branch falls behind master, expect a RUN LOG conflict in
  those files (the rest of the tree auto-merges). Resolve by keeping **both**
  entries — append-only, never drop the other branch's lesson — then `git add`
  the file and `git commit --no-edit`; the merge commit carries both and the
  auto-merge succeeds (verified: PR #211 merged, all five runs green).

### 2026-11-08 — Step 2's `nix fmt` is not a check: nixfmt rewrites in place (hit in the sibling PZ repo)

- **`nix fmt` silently reformatted two files the task had not touched**
  (`git-staging-commit-push.md:52`). In `nixos-projectzomboid-servers` it
  reflowed `modpacks/viewpoint.nix` (1779 lines — every single-line
  `{ id = …; title = …; }` expanded) and `examples/single-server/flake.nix`,
  both byte-identical to `HEAD` before the run. Caught it in `git status` after
  the format step, reverted with `git checkout --`, and shipped only the 12
  intended files (`ee08a60`). A blind `git add -A` would have committed the
  reformat.
- **Why: `nixfmt` writes in place and prints nothing.** A probe file with a
  formatter-visible change came back rewritten, empty stdout, exit 0. So
  "is it formatted?" cannot be answered by "did the formatter print anything":
  run it on a copy and `diff`, or hash before/after. The `nixpkgs-fmt` claim
  (`git-staging-commit-push.md:55`) and the format-check row
  (`git-staging-commit-push.md:200`) do not hold for a flake pinning
  `pkgs.nixfmt-rfc-style`: `nixpkgs-fmt` is not installed there, and CI's own
  job (`"$FMT" -- "$f"` then test for stdout) can never fail — running the
  formatter is what *creates* a diff, not what detects one. Resolve the flake's
  formatter first (`nix build .#formatter.<system> --no-link --print-out-paths`)
  and diff its output.
- **Step 7's "never push directly to `master`" is nixos-config-specific**
  (`git-staging-commit-push.md:154`). The PZ repo has one `master`, CI on
  `push: branches: [main, master]`, and no auto-PR job, so pushing `master` was
  correct (5 commits; flake-check, formatting and links all green). Read the
  target repo's `.github/workflows/` before treating branch-per-host as
  portable.

### 2026-11-08 — Step 6b: `nix flake check` can fail with a store path that was never copied (`path '…-modpacks' is not valid`)

- **Symptom** (`git-staging-commit-push.md:237`): `nix flake check --no-build`
  dies with `error: path '<hash>-modpacks' is not valid`, while the trace points
  at `builtins.toJSON self.modpacks` and `… while realising the context of path
  '/nix/store/<hash>-modpacks/survival-hard.nix'`. It is deterministic for that
  tree content (same hash every run) and `nix flake check --option lazy-trees
  false` does not help, so it reads like a real eval error in the change.
- **Cause:** the repo does `import ./modpacks` and `modpacks/default.nix` uses
  `import "${dir}/${name}.nix"` with `dir = ./.`. Importing the directory copies
  it to `<hash>-modpacks`, and the interpolated string carries that store path;
  the copy was missing (new dirty-tree hash + concurrent nix activity elsewhere
  on the machine), so the context cannot be realised.
- **Fix:** recreate the exact path from the worktree, then re-run:
  `nix store add-path ./modpacks --name modpacks` printed the *same*
  `<hash>-modpacks` (identical NAR hash), and `nix flake check --no-build` then
  passed with no source change. Do this before suspecting the diff — and check
  `nix path-info <path>` first: "don't know how to build these paths" confirms it
  is a store problem, not a Nix problem.

### 2026-11-12 — Step 4 / Quick Reference `git add -A` contradicts the repo rule

- Lesson: this skill says `git add -A` (Step 4 at
  `git-staging-commit-push.md:76`, Quick Reference at `:24`), while the root
  policy says the opposite for this checkout — stage only the paths you touched,
  never `git add -A`, because a concurrent session's edits sit in the same tree
  (`AGENTS.md:565-566`, with the incident recorded in `GOTCHAS.md`). Following
  the skill blindly is what sweeps them in; this run followed `AGENTS.md` and
  staged the single changed file both times.
- Fix: prefer `git add <path>` (or `git commit -- <path>`) for every commit in
  nixos-config; `git add -A` is only defensible in a single-session tree, which
  this branch-per-host, auto-pushed checkout is not.

### 2026-11-13 — an unscoped `git commit` takes everything staged, not the module you meant

- Lesson: after a theming phase, two commits had absorbed files that belonged to
  the next one. The cause was the workflow this file recommends — stage a change,
  stage the next change, then commit (`git-staging-commit-push.md:221`,
  `git-staging-commit-push.md:225`): the first `git commit` had no pathspec, so
  it took every staged path, including the two files staged for the *later*
  commit. With `autoPush` here the mis-attribution is published within minutes,
  and in a shared checkout an unscoped commit can also publish work another
  session staged (same class as `GOTCHAS.md:1760`).
- Fix: in this repo always pass an explicit pathspec —
  `git commit -m … -- <module dir> …` — or unstage what belongs later
  (`git restore --staged <path>`) before committing. Check `git show --stat`
  before moving on: a stat listing files from another module is the symptom.
  Both incidents here were recovered with `git reset --soft <base>` while the
  commits were still unpushed.

### 2026-11-18 — `nix flake check --no-build` does run here; warnings are the only failure
- Lesson: the 2026-10-20 entry above says the check "cannot complete here" and
  sends you straight to the per-host eval sequence. This session ran
  `nix flake check --no-build` (memory-capped) against a tree with the terranix
  input removed, and it finished in about a minute, checking `apps`, `checks`,
  `packages`, `overlays` and `templates`. Everything it reported was a
  pre-existing warning (several `apps.*` lack `meta.description`, plus nixpkgs
  deprecations), so it passed once warnings were tolerated.
- Fix: run it as a fast whole-flake eval gate, but expect a non-zero exit purely
  from those old warnings — compare the warning set against `HEAD` before
  blaming the change, and keep the per-host `drvPath` evals as the authoritative
  check.

### 2026-11-26 — `git commit -m "…"` executes backticks in zsh; use `-F <file>` for messages quoting identifiers

- Lesson: the Examples block above (`:125`) shows the multi-line
  `git commit -m "…"` form. Reused verbatim for a body that named extensions and
  option paths in backticks, zsh ran each backtick as command substitution — the
  commit landed with `command not found: bbenoist.nix` and the identifiers
  blanked out of the body, so it needed an immediate amend (auto-push publishes
  commits within ~5 minutes).
- Fix: for any message containing backticks, `$`, `$(` or `!`, write it to a file
  (`/tmp/opencode/<topic>-commit-msg.txt`) and use `git commit -F <file>`; or
  feed a single-quoted heredoc via `git commit -F -`. Amend before auto-push if it
  slips through, but do not rely on that window.

### 2026-12-09 — Step 2's `nix fmt` formats *nothing* here: nixpkgs-fmt reads stdin when given no paths
- Lesson: Step 2 (`git-staging-commit-push.md:50-53`) says `nix fmt` "runs
  `nixpkgs-fmt` on all `.nix` files", so this session ran it twice and committed
  — then CI's `format-check` failed on the one new file
  (`1 / 870 would have been reformatted`). The flake formatter is
  `pkgs.nixpkgs-fmt` (`modules/flake-parts/formatter.nix:12`), and nixpkgs-fmt
  with **no arguments is a stdin filter**: `printf '{ x = [ { a = 1; } ]; }\n' |
  nixpkgs-fmt` reformats it, while `nix fmt` on the same tree leaves it
  untouched and exits 0 with no output. A scratch `fmttest-probe.nix` staged in
  the repo survived `nix fmt` byte-identical, which is the reproduction.
- Fix: run the formatter the way CI does —
  `F=$(nix build .#formatter.x86_64-linux --no-link --print-out-paths)` then
  `find . -name '*.nix' -not -path './.git/*' -not -path '*/node_modules/*' -not -path './secrets/*' -not -path './templates/*' -print0 | xargs -0 $F/bin/nixpkgs-fmt --check`
  for the gate, dropping `--check` (or naming the files) to apply. `nix fmt`
  only works if you pass paths: `nix fmt -- path/to/file.nix`.

### 2026-12-22 — preflight `--eval` skips nixtests; capped `nix flake check --no-build` is safe on desktop

- Lesson: `just git-preflight --eval` reported `preflight: ok` (format +
  desktop/laptop toplevel eval + gitignore) on a 7-commit series, but during
  Step 8 Smart CI's `run-nixtest` failed 60/61 on
  `every-theme-nix-is-declared-in-meta` (`tests/theme-coverage_test.nix:97`):
  the new `modules/nixos/helium/theme.nix` lacked its `theme = { … }` record in
  `modules/nixos/helium/meta.nix:14`. `tools/git-preflight.sh:112` only
  evaluates the changed host's toplevel — it never runs the nixtest suites that
  `nix flake check --no-build` includes
  (`git-staging-commit-push.md:237`, `git-commit-push.md:175`).
- Lesson: the command's 2026-12-09 RUN LOG says not to run Step 6b because
  uncapped `nix flake check --no-build` took the 15 Gi laptop session down. On
  the desktop (`free -h` 31 Gi total / 20 Gi available) it finished in ~2 min
  and passed when capped:
  `systemd-run --user --scope -p MemoryMax=16G -- nix flake check --no-build`.
  `--wait` cannot be combined with `--scope` (`systemd-run: --wait may not be
  combined with --scope`, exit 1), so do not pass it.
- Fix/practice: run `free -h` first; on desktop-class RAM run the capped flake
  check pre-push because it is the local gate that runs nixtests, and keep the
  skip-on-15-Gi-laptop rule. Reproduce a failing suite with
  `nix run .#nixtests-run` (60/61 before the meta.nix fix, 61/61 after).

### 2026-12-23 — workflow table is stale: CI/CD was archived and rebuilt on opencode-ci

- Lesson: this skill's workflow table still lists `smart-ci.yml` and
  `local-verify.yml` (`modules/home/opencode/skills/git-staging-commit-push.md:199`,
  `modules/home/opencode/skills/git-staging-commit-push.md:354`), but both were
  archived under `archive/github-workflows/` and replaced on `master` by the
  new opencode-ci workflow set: `ci.yml` (static checks, flake metadata,
  per-host eval, nixtests, aggregate `ci` check), `opencode-ci.yml` (event +
  dispatch caller), `opencode-scheduled.yml`, `opencode-failure-review.yml`,
  `upstream-receive.yml`, `release-digest.yml`, `upstream-setup.yml`, plus
  `.opencode-ci.json`.
- Fix (record-only; replacing the table is not append-only): read
  `.github/workflows/ci.yml:1` for the active CI definition; after a push to
  `master` the `opencode ci` gate job only runs the budget check (no model
  spend), while PRs also get `opencode / pr-review / review-fix`. The failure
  sweep is `opencode failure review` (after 24h window / on failed push runs),
  not `Smart CI`.
