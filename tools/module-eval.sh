#!/usr/bin/env bash
# module-eval.sh — evaluate a module/option against a real host configuration.
#
# Uses `nixosConfigurations.<host>.extendModules` (not a hand-rolled
# `nixosSystem` harness): the host already supplies `specialArgs.flake`, the
# `my.*` options and every profile, so a dormant module can be enabled and
# checked without re-deriving the flake wiring. Importing a module the host
# already has can collide (the proposal's known trap) — prefer `--option` when
# it is already wired in `modules/nixos/common.nix`.
#
# Prints failed assertions, the systemd services/sockets matching --filter, and
# optionally one option path. Exit 1 if any assertion fails.
#
# Usage:
#   tools/module-eval.sh --host <host> [--hm] [--module <name|path>]
#                        [--option <my.path> --value '<nix expr>']
#                        [--filter <substr>] [--get <dotted.path>] [--json]
#
#   --module <name>  modules/nixos/<name>/{default,}.nix, or a filesystem path
#   --option <path>  option to set; --value is a Nix expression (default true)
#   --hm             target the user's home-manager config (my.programs.*,
#                    my.homeProfiles.*, home-manager modules)
#   --user <name>    home-manager user (default: flake.config.me.username)
#   --get <path>     also print this option's value (JSON-serialisable)
#   --filter <s>     only list service/socket names containing <s>
#   --json           emit the whole report as JSON
#
# e.g. tools/module-eval.sh --host desktop --option my.services.tailscale.enable --value true
#      tools/module-eval.sh --host desktop --hm --option my.programs.opencode.enable --value true
#      tools/module-eval.sh --host desktop --module hyprland --filter hypr
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/lib/json.sh
. "$TOOLS_DIR/lib/json.sh"

REPO=$(git rev-parse --show-toplevel 2>/dev/null || pwd)
HOST=""
MODULE=""
OPTION=""
VALUE="true"
FILTER=""
GET=""
HM=0
USER_ARG=""
JSON=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) HOST="${2:?--host needs a value}"; shift 2 ;;
    --module) MODULE="${2:?--module needs a value}"; shift 2 ;;
    --option) OPTION="${2:?--option needs a value}"; shift 2 ;;
    --value) VALUE="${2:?--value needs an expression}"; shift 2 ;;
    --filter) FILTER="${2:?--filter needs a value}"; shift 2 ;;
    --get) GET="${2:?--get needs a path}"; shift 2 ;;
    --hm) HM=1; shift ;;
    --user) USER_ARG="${2:?--user needs a name}"; shift 2 ;;
    --json) JSON=1; shift ;;
    -h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "module-eval: unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -n "$HOST" ]] || { echo "module-eval: --host is required" >&2; exit 2; }
if [[ -n "$MODULE" && -n "$OPTION" ]]; then
  echo "module-eval: --module and --option are mutually exclusive" >&2
  exit 2
fi

# Resolve a module name to a path; a value with a slash or an existing path is
# treated as a literal path.
EXTRA_MODULE=""
EXTRA_OPTION=""
if [[ -n "$MODULE" ]]; then
  if [[ -e "$MODULE" ]]; then
    MODULE_PATH=$(realpath "$MODULE")
  elif [[ -f "$REPO/modules/nixos/$MODULE/default.nix" ]]; then
    MODULE_PATH="$REPO/modules/nixos/$MODULE/default.nix"
  elif [[ -f "$REPO/modules/nixos/$MODULE.nix" ]]; then
    MODULE_PATH="$REPO/modules/nixos/$MODULE.nix"
  else
    echo "module-eval: module not found: $MODULE (tried modules/nixos/$MODULE/{default,}.nix)" >&2
    exit 2
  fi
  EXTRA_MODULE="$MODULE_PATH"
elif [[ -n "$OPTION" ]]; then
  EXTRA_OPTION="$OPTION"
else
  EXTRA_OPTION=""
fi

HM_BOOL=false
[[ "$HM" == 1 ]] && HM_BOOL=true
REPO_JSON=$(json_str "$REPO")
HOST_JSON=$(json_str "$HOST")
USER_JSON=$(json_str "$USER_ARG")
EXTRA_MODULE_JSON=$(json_str "$EXTRA_MODULE")
EXTRA_OPTION_JSON=$(json_str "$EXTRA_OPTION")
FILTER_JSON=$(json_str "$FILTER")
GET_JSON=$(json_str "$GET")
if [[ -n "$USER_ARG" ]]; then
  USER_EXPR="$USER_JSON"
else
  # `flake.config.me` is a nixos-unified specialArg, not a flake output; derive
  # the user from the host's home-manager attrset instead.
  USER_EXPR="builtins.head (builtins.attrNames base.config.home-manager.users)"
fi

if [[ -n "$GET" ]]; then
  GET_ENABLED=true
else
  GET_ENABLED=false
  GET=""
fi

# The flake path is embedded as a Nix string; `builtins.getFlake` needs an
# absolute path for local refs. Home-manager options are set through the host's
# `home-manager.users.<user>` submodule (it has no `extendModules` of its own),
# which keeps the real flake wiring and assertion set.
EXPR="
let
  f = builtins.getFlake $REPO_JSON;
  lib = f.inputs.nixpkgs.lib;
  user = $USER_EXPR;
  base = builtins.getAttr $HOST_JSON f.nixosConfigurations;
  optionPath = if $HM_BOOL then \"home-manager.users.\" + user + \".\" + $EXTRA_OPTION_JSON else $EXTRA_OPTION_JSON;
  extra = if $EXTRA_MODULE_JSON != \"\" then
      if $HM_BOOL then [ (lib.setAttrByPath [ \"home-manager\" \"users\" user \"imports\" ] [ $EXTRA_MODULE_JSON ]) ]
      else [ $EXTRA_MODULE_JSON ]
    else if $EXTRA_OPTION_JSON != \"\" then
      [ (lib.setAttrByPath (lib.splitString \".\" optionPath) ($VALUE)) ]
    else [ ];
  full = (base.extendModules { modules = extra; }).config;
  target = if $HM_BOOL then builtins.getAttr user full.home-manager.users else full;
  failed = builtins.filter (a: !a.assertion) target.assertions;
  services = builtins.filter (n: lib.hasInfix $FILTER_JSON n)
    (builtins.attrNames (if $HM_BOOL then target.systemd.user.services else target.systemd.services));
  sockets = builtins.filter (n: lib.hasInfix $FILTER_JSON n)
    (builtins.attrNames (if $HM_BOOL then target.systemd.user.sockets else target.systemd.sockets));
  get = if $GET_ENABLED then lib.getAttrFromPath (lib.splitString \".\" $GET_JSON) target else null;
in {
  host = $HOST_JSON;
  hm = $HM_BOOL;
  assertions = map (a: a.message) failed;
  services = services;
  sockets = sockets;
  get = get;
}
"

tmp_err=$(mktemp "${TMPDIR:-/tmp}/module-eval.XXXXXX")
trap 'rm -f "$tmp_err"' EXIT
REPORT=$(nix eval --impure --json --expr "$EXPR" 2>"$tmp_err") || {
  echo "module-eval: evaluation failed" >&2
  tail -20 "$tmp_err" >&2
  if grep -q "is already declared" "$tmp_err"; then
    echo "hint: '$MODULE' is already imported by host '$HOST' — use --option <path> --value <expr> instead of --module." >&2
  fi
  exit 1
}

if [[ "$JSON" == 1 ]]; then
  printf '%s\n' "$REPORT" | jq .
else
  printf '%s\n' "$REPORT" | python3 -c '
import json, sys
r = json.load(sys.stdin)
print("host:       " + str(r["host"]))
print("assertions: " + str(len(r["assertions"])) + " failed")
for msg in r["assertions"]:
    print("  - " + str(msg))
print("services:   " + str(len(r["services"])))
for name in r["services"]:
    print("  " + name)
print("sockets:    " + str(len(r["sockets"])))
for name in r["sockets"]:
    print("  " + name)
if r["get"] is not None:
    print("get:        " + json.dumps(r["get"], sort_keys=True))
'
fi

# Exit 1 on failed assertions so a caller can gate on it.
printf '%s\n' "$REPORT" | jq -e '.assertions | length == 0' >/dev/null
