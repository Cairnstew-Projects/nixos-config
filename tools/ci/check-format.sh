#!/usr/bin/env bash
# check-format.sh — verify every tracked-tree Nix file matches the flake formatter.
#
# Uses the flake's pinned `formatter` (nixpkgs-fmt), skips templates/ (known
# nixpkgs-fmt oscillation) and result links. Works locally and in CI; emits
# GitHub annotations when running under Actions.
set -euo pipefail

cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

system="${CI_NIX_SYSTEM:-x86_64-linux}"
formatter=$(nix build ".#formatter.${system}" --no-link --print-out-paths)

failed=0
checked=0
while IFS= read -r -d '' file; do
  checked=$((checked + 1))
  if ! "$formatter/bin/nixpkgs-fmt" --check "$file" >/dev/null 2>&1; then
    echo "  ✗ ${file#./}"
    if [[ "${GITHUB_ACTIONS:-}" == "true" ]]; then
      echo "::error file=${file#./}::Nix formatting check failed (run 'nix fmt')"
    fi
    failed=1
  fi
done < <(find . \
  -name '*.nix' \
  -not -path './.git/*' \
  -not -path './result*' \
  -not -path './templates/*' \
  -not -path '*/node_modules/*' \
  -print0)

if (( failed )); then
  echo "check-format: run 'nix fmt' locally to fix formatting issues"
  exit 1
fi
echo "check-format: all ${checked} Nix files are formatted"
