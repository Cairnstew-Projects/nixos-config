#!/usr/bin/env bash
# check-nixtests.sh — run the repo nixtest suites (nix run .#nixtests-run).
#
# Extra arguments are forwarded to the nixtest runner, e.g.
#   bash tools/ci/check-nixtests.sh --update-snapshots
set -euo pipefail

cd "$(git rev-parse --show-toplevel 2>/dev/null || pwd)"

if (( $# > 0 )); then
  nix run .#nixtests-run -- "$@"
else
  nix run .#nixtests-run
fi
