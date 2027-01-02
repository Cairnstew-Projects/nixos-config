#!/usr/bin/env bash
# install-nix.sh — install Nix for string-based CI callers (opencode-ci setup).
#
# Composite GitHub Actions in .github/actions/ use the pinned install/cache
# actions instead; opencode-ci's `setup:` input is a shell string, so it calls
# this script. Skips when Nix is already on PATH and exports the default Nix
# profile bin directory to $GITHUB_PATH for later steps.
set -euo pipefail

if command -v nix >/dev/null 2>&1; then
  echo "install-nix: nix already on PATH ($(command -v nix))"
  exit 0
fi

tmp=$(mktemp "${TMPDIR:-/tmp}/install-nix.XXXXXX")
trap 'rm -f "$tmp"' EXIT
curl --proto '=https' --tlsv1.2 --fail --silent --show-error -L \
  --retry 3 --retry-delay 2 --connect-timeout 15 --max-time 300 \
  https://install.determinate.systems/nix -o "$tmp"
sh "$tmp" install --no-confirm

if [[ -n "${GITHUB_PATH:-}" ]]; then
  echo "/nix/var/nix/profiles/default/bin" >> "$GITHUB_PATH"
fi
echo "install-nix: installed Nix"
