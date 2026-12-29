#!/usr/bin/env bash
# app-script.sh — print the shell script behind a flake app in one call.
#
# A `mkApp`/`writeShellApplication` app is a `{ type = "app"; program = "…"; }`
# whose `program` is a store path carrying the owning `.drv` in its string
# context. Reading the script used to take five hand-run steps (eval `program`,
# try `nix build`, `nix-store -r`, reproduce the string-context error to scrape
# the drv path, realise, cat). This does it directly.
#
# Usage:
#   tools/app-script.sh [--flake <ref>] [--system <sys>] [--path] [--check] <app>
#
#   --flake <ref>  flake reference (default: .)
#   --system <sys> system attr (default: builtins.currentSystem)
#   --path         print the program path instead of the script
#   --check        run shellcheck (or `bash -n`) on the script and exit non-zero on failure
#
# e.g. tools/app-script.sh local-verify
#      tools/app-script.sh --flake ../houdini --check houdini-mcp
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/lib/json.sh
. "$TOOLS_DIR/lib/json.sh"

FLAKE="."
SYSTEM=""
MODE="script"
CHECK=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --flake) FLAKE="${2:?--flake needs a ref}"; shift 2 ;;
    --system) SYSTEM="${2:?--system needs a value}"; shift 2 ;;
    --path) MODE="path"; shift ;;
    --check) CHECK=1; shift ;;
    -h|--help) sed -n '2,20p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    -*) echo "app-script: unknown flag: $1" >&2; exit 2 ;;
    *) APP="$1"; shift ;;
  esac
done

if [[ -z "${APP:-}" ]]; then
  echo "app-script: an app name is required (try --help)" >&2
  exit 2
fi


# `builtins.getFlake` requires an absolute path for path refs (".", "../x").
case "$FLAKE" in
  .|..|./*|../*|/*) FLAKE=$(realpath "$FLAKE") ;;
esac

REF_JSON=$(json_str "$FLAKE")
APP_JSON=$(json_str "$APP")
if [[ -z "$SYSTEM" ]]; then
  SYSTEM=$(nix eval --raw --impure --expr builtins.currentSystem)
fi
SYSTEM_JSON=$(json_str "$SYSTEM")

# `s = "x86_64-linux"; apps = f.apps.${s}` — the shell `$` is emitted literally.
base_expr="let
  f = builtins.getFlake $REF_JSON;
  s = $SYSTEM_JSON;
  apps = f.apps.\${s} or (throw \"app-script: flake has no apps for system \${s}\");
  a = builtins.getAttr $APP_JSON apps;
in"

tmp_err=$(mktemp "${TMPDIR:-/tmp}/app-script.XXXXXX")
trap 'rm -f "$tmp_err"' EXIT

program_expr="$base_expr a.program"
if ! PROGRAM=$(nix eval --raw --impure --expr "$program_expr" 2>"$tmp_err"); then
  echo "app-script: cannot resolve app '$APP' in '$FLAKE'" >&2
  cat "$tmp_err" >&2 || true
  echo "available apps:" >&2
  nix eval --json --impure --expr "$base_expr builtins.attrNames apps" 2>/dev/null | jq -r '.[]' | sed 's/^/  /' >&2 || true
  exit 1
fi

# The program's string context names the owning derivation; realise it if the
# output path is not present yet.
ctx_expr="$base_expr builtins.attrNames (builtins.getContext a.program)"
if ! DRV=$(nix eval --json --impure --expr "$ctx_expr" 2>/dev/null | jq -r 'map(select(endswith(".drv")))[0] // empty'); then
  DRV=""
fi
if [[ -n "$DRV" && ! -e "$PROGRAM" ]]; then
  nix-store -r "$DRV" >/dev/null
fi

if [[ "$MODE" == "path" ]]; then
  echo "$PROGRAM"
  exit 0
fi

if [[ ! -f "$PROGRAM" ]]; then
  echo "app-script: program path does not exist: $PROGRAM" >&2
  exit 1
fi

cat "$PROGRAM"

if [[ "$CHECK" == 1 ]]; then
  echo "---" >&2
  if command -v shellcheck >/dev/null 2>&1; then
    if shellcheck -x "$PROGRAM"; then
      echo "app-script: shellcheck ok" >&2
    else
      echo "app-script: shellcheck failed" >&2
      exit 1
    fi
  elif bash -n "$PROGRAM"; then
    echo "app-script: bash -n ok (shellcheck not on PATH)" >&2
  else
    echo "app-script: bash -n failed" >&2
    exit 1
  fi
fi
