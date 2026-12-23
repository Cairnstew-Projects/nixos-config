#!/usr/bin/env bash
# check-eval.sh — evaluate every NixOS host's toplevel derivation without building.
#
# With no arguments, discovers hosts under configurations/nixos/*/default.nix.
# Pass host names to evaluate a subset (e.g. in host-branch-merge or locally:
# `bash tools/ci/check-eval.sh desktop`).
#
# Note: this intentionally uses plain `nix eval` (not `nix flake check
# --no-build`): the helium widevine assertion reads an unfree store path at
# eval time, and plain eval realises it lazily. See GOTCHAS.md 2026-12-23.
set -euo pipefail

cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

hosts=()
if (( $# > 0 )); then
  hosts=("$@")
else
  for dir in configurations/nixos/*/; do
    [[ -f "${dir}default.nix" ]] || continue
    hosts+=("$(basename "$dir")")
  done
fi

if (( ${#hosts[@]} == 0 )); then
  echo "check-eval: no hosts found under configurations/nixos/" >&2
  exit 1
fi

nix flake metadata >/dev/null

failed=0
for host in "${hosts[@]}"; do
  echo "→ ${host}"
  if nix eval --raw ".#nixosConfigurations.${host}.config.system.build.toplevel.drvPath" >/dev/null; then
    echo "  ✓ ${host} evaluates"
  else
    echo "  ✗ ${host} failed to evaluate"
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
      echo "::error title=eval failed::nixosConfigurations.${host} failed to evaluate"
    fi
    failed=1
  fi
done

if (( failed )); then
  echo "check-eval: one or more hosts failed to evaluate"
  exit 1
fi
echo "check-eval: all ${#hosts[@]} host(s) evaluate"
