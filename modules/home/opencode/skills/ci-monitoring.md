---
name: ci-monitoring
description: "Use when monitoring GitHub Actions CI runs, watching a workflow to completion, or finding out why a run failed — the ci-monitor tool wraps gh into one blocking, JSON-returning call instead of manual polling and sleep-loops."
---

# CI Monitoring

> Skill for monitoring GitHub Actions CI runs with structured JSON output

## Overview

The `ci-monitor` wraps `gh` CLI commands into a single blocking, JSON-returning operation. It exists because:

- The **GitHub MCP server** provides one-shot API calls (list/get workflow runs) but does not block or poll — every call returns immediately with current state.
- **Manual `gh` commands** (`gh run list`, `gh run watch`, `gh run view`) work but require the agent to parse CLI output, manage sleep-loops, and handle rate limits.
- **`ci-monitor`** does all three: it blocks until the run reaches a terminal state (delegating polling/backoff to `gh run watch`), returns clean structured JSON, and auto-detects the repo and run ID from the current git state.

### Availability

`ci-monitor` is available in **two forms**:

1. **Opencode tool** — for direct tool calls within opencode sessions
2. **CLI command** (`packages/ci-monitor/`) — for shell usage via `ci-monitor` binary, including from within other tools/commands like `git-commit-push`

When you need CI monitoring from a bash context (e.g., inside a command or script), use the CLI directly:

```bash
ci-monitor list
ci-monitor watch
ci-monitor view --run-id 12345
```

## Quick Reference

| Action | What it does | Example |
|--------|-------------|---------|
| `list` | List 10 most recent runs on the current branch | `ci-monitor list` |
| `watch` | Block until a run completes, then return results | `ci-monitor watch` |
| `view` | View details for a specific run (including failure logs) | `ci-monitor view --run-id 12345` |

## When to Use

### `list` — Confirm a run started

Use right after a push to confirm the CI run registered and is in progress:

```
ci-monitor list
```

### `watch` — Block until CI is terminal

Use before proceeding to a dependent task (e.g., before deploy, before starting another build):

```
ci-monitor watch
```

The tool matches runs by commit SHA (not "latest run on branch") to avoid picking up stale runs. It retries up to 8 times (80s max) if the run hasn't registered yet.

### `view` — Diagnose a specific run

Use to inspect a specific run, including old/past runs unrelated to the current push:

```
ci-monitor view --run-id 12345
```

## Timeout Guidance

The default timeout is **1800 seconds** (30 minutes). This covers full system builds (`nix build .#laptop`, `.#server`, `.#wsl`) which can take 15–30+ minutes.

| Scenario | Recommended timeout |
|----------|-------------------|
| Format-check only | `timeout=120` |
| Eval-check + format-check | `timeout=300` |
| Full system build | `timeout=1800` (default) |
| Unknown / first time | Use default (1800) |

On a `timeout` error, either check the `url` field manually or re-invoke with a longer timeout.

## Interpreting Results

All actions return structured JSON. The key fields:

| Field | Meaning |
|-------|---------|
| `conclusion` | `"success"`, `"failure"`, `"cancelled"`, `"timed_out"` |
| `failed_jobs` | List of job names that did not succeed |
| `log_excerpt` | Last 2000 chars of failed job logs (null on success) |
| `duration_seconds` | Wall-clock time from start to completion |

### Conclusion meanings

- **`success`** → Safe to proceed. `log_excerpt` is `null`.
- **`failure`** → Inspect `failed_jobs` and `log_excerpt` to diagnose.
- **`cancelled`** → Someone cancelled the run. Investigate before re-pushing.
- **`timed_out`** → The GitHub Actions job timed out. Check if the build is genuinely slow or stuck.

## Common CI Failures and Fixes

| Failure | Fix |
|---------|-----|
| `format-check` fails | Run `nix fmt`, recommit |
| `eval-check` fails | Nix syntax/import error — inspect `log_excerpt` for the specific file and error |
| `lint-check` fails | statix/deadnix warnings — inspect `log_excerpt` for the specific file and warning |
| `auto-pr` fails (merge conflict) | Merge master into your branch, push again |
| `auto-pr` fails (format check) | Run `nix fmt` on your branch, push again |

## Integration with Git Workflow

```
git-commit-push
  → ci-monitor list     # confirm run registered
  → ci-monitor watch    # block until terminal
  → on failure: ci-monitor view --run-id <id>  # diagnose
```

### After pushing

```bash
# Confirm the run started
ci-monitor list

# Block until it completes
ci-monitor watch
```

### Diagnosing a failure

```bash
# Get full details + logs for a specific run
ci-monitor view --run-id 12345
```

### Checking an old run

```bash
# View any past run by ID — no SHA matching needed
ci-monitor view --run-id 67890
```

## Race Condition Handling

The tool matches runs by commit SHA, not "latest run on branch," to avoid picking up a stale run from a previous push. If the run hasn't registered yet (GitHub Actions lag), the tool retries up to 8 times with 10-second intervals (80s max). If still not found, it returns an explicit `run_not_found` error with the SHA and branch rather than hanging.

## See Also

- `skills/git-staging-commit-push.md` — Full git workflow including CI monitoring steps
- `skills/git-repo-management.md` — Branch-per-host model

## RUN LOG

### 2026-11-12 — auto-detection fails when the tool is called from the agent's tool runtime; pass `repo` + `run_id`

- Lesson: this file's summary claims the tool "auto-detects the repo and run ID
  from the current git state" (`ci-monitoring.md:16`). In a real session those
  two detections both failed: `{"error":"repo_detection_failed","message":"Could
  not detect repo from git remote. Pass 'repo' explicitly …"}` with no `repo`
  argument, then `{"error":"git_error","message":"Could not determine HEAD SHA:
  fatal: not a git repository (or any of the parent directories): .git"}` once
  `repo` was supplied — the MCP server process has no git checkout as its cwd, so
  neither the remote nor `HEAD` is visible. That burns two calls before every
  watch.
- Fix: when watching from the agent (not a shell in the repo), pass **both**
  `repo` (e.g. `"Cairnstew-Projects/nixos-config"`) and `run_id` (from
  `gh run list --branch=<branch> --limit=5`), never rely on auto-detection. The
  plain-shell fallback that worked immediately:
  `gh run watch <run-id> --exit-status` inside the checkout. The `ci-monitor`
  CLI (`ci-monitor list|watch|view`) is unaffected — it really does run in cwd.

### 2026-12-10 — watching several runs for one push: zsh does not word-split `$IDS`

- Lesson: the follow-up after a push is "watch all five runs", so this session
  built `IDS=$(gh run list … | tr '\n' ' ')` and looped `for id in $IDS`. The
  agent shell is zsh, which does **not** split unquoted parameters, so the loop
  ran once with the whole list as one argument: `gh run watch` exited 1 and every
  run stayed unwatched (`ci-monitoring.md:152`).
- Fix: use `for id in ${=IDS}` (zsh), or pipe each ID into a
  `while read -r id; do gh run watch --exit-status "$id"; done` loop, and check
  the exit status per run. Re-running with `${=IDS}` watched all five to
  `success` for the same push.

### 2026-12-13 — a `failure` run with zero jobs has no logs; the cause lives only in the run-page HTML

- Lesson: for runs that never queued a job (held for approval, or finalized when
  the PR was merged), `ci-monitor view` and `gh run view <id> --log-failed` both
  return `jobs: []`, `failed_jobs: []` and `log_excerpt: "(could not fetch
  logs)"` / `log not found`. The jobs API gives `total_count: 0` and the check
  suite reports `latest_check_runs_count: 0`, so there is no annotation to read
  over the API either — the "Conclusion meanings" table has no row for this
  (`ci-monitoring.md:61`, `ci-monitoring.md:93`).
- Fix: fetch the run page with the CLI token and grep it —
  `TOKEN=$(gh auth token); curl -s -H "Authorization: Bearer $TOKEN"
  "https://github.com/<owner>/<repo>/actions/runs/<id>" | grep -oiE
  "[A-Za-z ]{0,60}approval[A-Za-z .,'-]{0,80}"` — which returned
  "This workflow run required approval but was not approved before it expired."
  Treat `jobs: []` plus a duration under ~10s as a startup/approval failure, not
  a code failure, and read `triggering_actor` on the run (`gh api
  repos/<o>/<r>/actions/runs/<id> --jq .triggering_actor.login`) before assuming
  the workflow is broken.

