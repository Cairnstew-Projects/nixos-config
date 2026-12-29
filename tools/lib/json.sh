# shellcheck shell=bash
# Shared shell helpers for tools/*.sh (sourced, not executed).

json_str() { python3 -c 'import json,sys; print(json.dumps(sys.argv[1]))' "$1"; }
