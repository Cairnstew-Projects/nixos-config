# Git Repository Sync

Keep local git repositories automatically synced with remotes using systemd
user timers.

## Features

- **Per-repo timers** — each repository gets its own service + timer.
- **Conflict strategies** — `ff-only`, `rebase`, `reset-hard`, `stash-and-pull`.
- **Agenix integration** — inject GitHub fine-grained tokens at runtime without
  storing them in the Nix store.
- **Branch-aware** — track specific branches or fetch all refs.
- **Bare clone support** — mirror repositories without a working tree.

## Options

| Option | Default | Description |
|--------|---------|-------------|
| `my.services.gitRepoSync.enable` | `false` | Enable the sync service |
| `my.services.gitRepoSync.user` | — | User that owns the timers |
| `my.services.gitRepoSync.repos.<name>.url` | — | Remote URL (https or ssh) |
| `my.services.gitRepoSync.repos.<name>.path` | — | Absolute local path |
| `my.services.gitRepoSync.repos.<name>.homeDir` | `"%h"` | `HOME` env var for the service (systemd user specifier) |
| `my.services.gitRepoSync.repos.<name>.remote` | `"origin"` | Name of the git remote to fetch from |
| `my.services.gitRepoSync.repos.<name>.branches` | `[]` | Branches to track (empty = fetch all refs, current branch) |
| `my.services.gitRepoSync.repos.<name>.cloneBranch` | `null` | Branch to check out on initial clone |
| `my.services.gitRepoSync.repos.<name>.branch` | `null` | Branch to check out after every sync (e.g. hostname-based rollout) |
| `my.services.gitRepoSync.repos.<name>.mergeUpstream` | `null` | Upstream branch to merge via `--ff-only` after syncing |
| `my.services.gitRepoSync.repos.<name>.autoPush` | `false` | Push local commits after syncing/merging |
| `my.services.gitRepoSync.repos.<name>.cloneBare` | `false` | Clone as a bare repository (mirrors) |
| `my.services.gitRepoSync.repos.<name>.autoPull` | `true` | Apply `conflictStrategy` after fetch (false = fetch only) |
| `my.services.gitRepoSync.repos.<name>.conflictStrategy` | `"ff-only"` | How to integrate remote changes |
| `my.services.gitRepoSync.repos.<name>.fetchPrune` | `true` | Pass `--prune` to git fetch |
| `my.services.gitRepoSync.repos.<name>.fetchDepth` | `null` | Shallow fetch depth (null = full history) |
| `my.services.gitRepoSync.repos.<name>.interval` | `"15m"` | Sync interval |
| `my.services.gitRepoSync.repos.<name>.onBootDelaySec` | `"30s"` | Delay after boot before first sync |
| `my.services.gitRepoSync.repos.<name>.timerPersistent` | `true` | Trigger missed runs on next boot |
| `my.services.gitRepoSync.repos.<name>.agenix.enable` | `false` | Enable token injection |
| `my.services.gitRepoSync.repos.<name>.agenix.secretPath` | `/run/agenix/github-token-<name>` | Path to decrypted token |
| `my.services.gitRepoSync.repos.<name>.agenix.tokenUser` | `"oauth2"` | Username injected alongside the token (e.g. `x-access-token`) |

## Usage Example

```nix
my.services.gitRepoSync = {
  enable = true;
  user = "alice";
  repos = {
    dotfiles = {
      url      = "https://github.com/alice/dotfiles.git";
      path     = "/home/alice/.dotfiles";
      interval = "1h";
      branches = [ "main" ];
    };
  };
};
```

## Conflict Strategies

| Strategy | Behaviour |
|----------|-----------|
| `ff-only` | Only merge if fast-forward is possible. Safest default. |
| `rebase` | Rebase local commits. Aborts cleanly on conflict. |
| `reset-hard` | Destructive — discards all local changes. Good for mirrors. |
| `stash-and-pull` | Stashes local work, fast-forwards, pops stash. |

## Per-Host Branch Workflow

This flake uses a **branch-per-host rollout** model for the `nixos-config` repo:

```
host commit ──autoPush──▶ origin/<hostname> ──host-branch-merge.yml──▶ master ──mergeUpstream──▶ other host branches
```

1. **Host → own branch**: configured in `modules/nixos/common.nix` with
   `branch = config.networking.hostName`, `autoPush = true`, and
   `mergeUpstream = "master"`. On each tick the service stays on the host
   branch, attempts a fast-forward merge of `master`, then pushes committed
   changes to `origin/<hostname>`. (It pushes commits — it does not commit.)

2. **CI checks + auto-merge to master**: `.github/workflows/host-branch-merge.yml`
   triggers on push to any per-host branch (`desktop`, `laptop`, `server`,
   `wsl`, `minimal`, `oracle`). It validates the affected host
   (`bash tools/ci/check-eval.sh "$HOST"`), then `tools/ci/host-merge.sh`
   creates/reuses a PR `<host> → master` and enables auto-merge (falling back to
   a direct REST merge if GitHub rejects auto-merge). The workflow's host eval is
   the merge gate; the PR's `ci` run (`.github/workflows/ci.yml`: static checks,
   flake + host eval, nixtests) runs alongside but is not currently a required
   check in the `master` ruleset.

3. **Master CI**: on push to `master`, `ci.yml` runs the static checks
   (actionlint + Nix formatting), evaluates every host, and runs the nixtests.

4. **Other hosts pull**: each other host's sync merges `master` into its own
   branch via `mergeUpstream` (always `--ff-only`).

### ff-only caveats

- `mergeUpstream` is **hard-coded `--ff-only`** (see `services.nix`) — it does
  not honour `conflictStrategy`. If the merge cannot fast-forward it is skipped
  and logged as `SKIP — upstream merge not fast-forward`.
- A host with its **own unmerged commits** cannot fast-forward to `master` and
  goes stale until its own PR lands. Once the PR merges, `master` contains that
  host's commits, so the next sync fast-forwards cleanly and picks up everyone
  else's changes too. This is intended rollout-gating behaviour, not a bug.
- A **dirty working tree** also blocks the ff-only merge — uncommitted edits to
  files that also changed upstream cause the merge to be skipped. Commit or
  stash them first.

### Maintenance when adding a new host

- Add the new hostname to `on.push.branches` and the
  `workflow_dispatch.inputs.host.options` list in
  `.github/workflows/host-branch-merge.yml`, and to the host `case` in
  `tools/ci/host-merge.sh`. Hosts not listed are pushed by `autoPush` but are
  never merged into `master`.
- The `branch` / `mergeUpstream` defaults in `common.nix` follow the hostname
  automatically — no per-host config needed.

## Testing

Run the smoke test manually:

```bash
systemctl --user start git-repo-sync-smoke-test
journalctl --user -u git-repo-sync-smoke-test -n 30 --no-pager
```

## Related Modules

- **Imported by** [`modules/nixos/common.nix`](../common.nix) — enabled on all hosts via `my.*` options.
