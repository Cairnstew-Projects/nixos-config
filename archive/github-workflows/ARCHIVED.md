# Archived CI/CD — 2026-12-23

These GitHub Actions workflows (previously `.github/workflows/`) were archived
to start a fresh CI/CD build-out. They are kept as reference only; none of them
are active.

Notes for the rebuild:

- `smart-ci.yml`, `ci.yml`, `pr-checks.yml`, `local-verify.yml`,
  `merge-per-host.yml`, `format-check.yml`, `module-lint.yml`,
  `package-check.yml`, `template-validate.yml`, `build-cache.yml`,
  `cleanup-cachix.yml`, `health-check.yml`, `update-flake.yml`,
  `release-nixos-iso.yml`.
- `README.md` in this directory documents the old architecture.
- Supporting tooling was **not** archived and remains usable:
  `packages/{ci-monitor,ci-resolve,github-actions-cleanup}`,
  `modules/home/opencode/tools/ci-monitor.ts` + `skills/ci-monitoring.md`,
  `modules/flake-parts/act.nix`, and the `just act*` recipes in `justfile`.
- Those consumers (`act.nix`, `justfile` act recipes, docs) still reference
  `.github/workflows/...` paths — update or re-point them when the new
  workflows land.
