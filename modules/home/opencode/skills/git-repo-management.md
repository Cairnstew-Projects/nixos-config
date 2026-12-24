---
name: git-repo-management
description: "Use when managing git repositories declared in this NixOS config — the automated git-repo-sync service, the per-host branch layout, and common git workflows."
---

# Git Repository Management

> Skill for managing git repositories in NixOS configurations

## Overview

This skill covers git repository management patterns used in this NixOS
configuration, including the automated git repository sync service and
common git workflows.

## Git Repository Sync Service

The `my.services.gitRepoSync` module provides automated git repository
synchronization via systemd user timers.

### Configuration

```nix
my.services.gitRepoSync = {
  enable = true;
  user = "seanc";
  repos = {
    dotfiles = {
      url = "https://github.com/seanc/dotfiles.git";
      path = "/home/seanc/.dotfiles";
      interval = "1h";
      conflictStrategy = "ff-only";
    };
  };
};
```

### Conflict Strategies

| Strategy | Use Case |
|----------|----------|
| `ff-only` | Safe default - only fast-forward, warn on divergence |
| `rebase` | Keep linear history, abort on conflict |
| `reset-hard` | Mirror mode - destructive, discards local changes |
| `stash-and-pull` | Stash changes, pull, pop stash - good for configs |

### Key Options

- `interval`: Sync frequency (systemd time span, e.g., `15m`, `1h`)
- `branches`: Specific branches to track (empty = all)
- `autoPull`: Whether to integrate changes or just fetch
- `fetchPrune`: Remove stale remote-tracking refs
- `agenix.enable`: Use agenix for GitHub token injection

### Branch-Per-Host Rollout

The `nixos-config` repo uses a **branch-per-host** model:

```
host commit → gitreposync autoPush → origin/<host>
    → host-branch-merge.yml (validate check-eval.sh <host> + PR) → master
    → gitreposync mergeUpstream (ff-only) → other host branches
```

- Each host stays on `origin/<hostname>` (`branch = config.networking.hostName`,
  `autoPush = true`, `mergeUpstream = "master"` in `modules/nixos/common.nix`).
- CI (`host-branch-merge.yml` + `tools/ci/host-merge.sh`, rebuilt 2026-12-23)
  validates the pushed host (`tools/ci/check-eval.sh <host>`), opens/updates the
  `<host> → master` PR and enables auto-merge (falling back to a direct REST
  merge if auto-merge is rejected); the PR's required `ci` check
  (`.github/workflows/ci.yml`) gates the merge. Full docs:
  `modules/nixos/gitreposync/README.md`.
- **When adding a host**, add its branch to `host-branch-merge.yml`
  (`on.push.branches` and `workflow_dispatch.inputs.host.options`) and to
  `tools/ci/host-merge.sh`'s host case, or it will push but never be merged
  into `master`.
- **Caveat:** `mergeUpstream` is hard-coded `--ff-only` — a host with unmerged
  local commits (or a dirty tree) skips the master merge until its own PR lands.

## Common Git Tasks in This Repo

For the complete local workflow (staging, committing, pushing, monitoring CI), see
**`skills/git-staging-commit-push.md`**. The sections below are quick references.

### Adding a New Host Configuration

1. Create directory: `mkdir configurations/nixos/myhost/`
2. Create `default.nix` with host configuration
3. Generate hardware config if needed: `nixos-generate-config --show-hardware-config > hardware-configuration.nix`
4. Commit and push

### Updating Flake Inputs

```bash
# Update all inputs
nix flake update

# Update specific inputs
nix flake lock --update-input nixpkgs --update-input home-manager
```

### Formatting

```bash
nix fmt  # Runs nixpkgs-fmt on all .nix files
```

### Testing

```bash
# Build and test current host
nix run

# Test specific host
nix run .#nixtests-run

# Build smoke tests for the current host
just test

# Run a VM test for a host (e.g. just vm-test laptop)
just vm-test <hostname>
```

### Secrets Management

Secrets are managed with agenix-manager (flat `.age` files in `modules/nixos/secrets/`):

1. Edit/add to `modules/nixos/secrets/secrets-manifest.json` to declare a secret
2. Run `nix develop .#secrets` then `agenix-manager new` (or plain `agenix -e modules/nixos/secrets/<name>.age -r /etc/agenix/secrets.nix`) to encrypt
3. Reference in configs: `config.age.secrets.<name>.path` (guard with `config.age.secrets ? "<name>"`)

Never commit plaintext secrets or reference secret paths directly without
checking if the secret exists first.

## Git Configuration in Home Manager

Git is configured in `modules/home/core/git.nix`:

- User info from `flake.config.me`
- Aliases: `co`, `ci`, `s`, `b`, `pu`, etc.
- Delta for better diffs
- Lazygit for TUI

## Best Practices

1. **Atomic commits**: Each commit should be a single logical change
2. **Conventional commits**: Use clear commit messages
3. **Rebase for clean history**: Use `git pull --rebase` on feature branches
4. **Test before push**: Run `nix flake check` before pushing
5. **Don't commit hardware configs unnecessarily**: Only when hardware changes

## Troubleshooting

### "Already up to date" but changes not showing

The sync service fetches but may not merge. Check:
- `conflictStrategy` - may be blocking
- Working directory status - uncommitted changes
- `autoPull` setting

### Permission denied on pull

If using HTTPS with private repos, ensure:
- `agenix.enable = true` for token injection
- Token file exists at configured path
- Token has appropriate scopes (repo access)

### Large binary files

Avoid committing large files to the repo. Use:
- External storage with fetchers
- Nix store references
- Git LFS if absolutely necessary
