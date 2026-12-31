#!/usr/bin/env bash
# proposals.sh — list the efficiency proposals and their status.
#
# An entry is a `## <date> — <title>` heading in EFFICIENCY-PROPOSALS.md; its
# status is the `- **Status**: …` line in the body. Missing status = open.
# Closed prefixes: adopted, stale, duplicate, merged, superseded.
#
# Usage:
#   tools/proposals.sh [--all] [--count] [--cap N] [--file PATH]
#
# Default prints the open proposals and warns when the open count exceeds the
# cap (default 10, the triage rule from docs/2026-12-09-efficiency-audit.md).
set -euo pipefail

FILE="EFFICIENCY-PROPOSALS.md"
CAP=10
MODE="open"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --all) MODE="all"; shift ;;
    --count) MODE="count"; shift ;;
    --cap)
      CAP="${2:?--cap needs a value}"
      if [[ ! "$CAP" =~ ^[0-9]+$ ]]; then
        echo "proposals: --cap must be a non-negative integer" >&2
        exit 2
      fi
      shift 2
      ;;
    --file) FILE="${2:?--file needs a path}"; shift 2 ;;
    -h|--help)
      sed -n '2,14p' "$0" | sed 's/^# \{0,1\}//'
      exit 0 ;;
    *) echo "proposals: unknown arg: $1" >&2; exit 2 ;;
  esac
done

[[ -f "$FILE" ]] || { echo "proposals: missing $FILE" >&2; exit 1; }

# Emit: date \t title \t status  (one line per entry)
entries=$(
  awk '
    /^## [0-9][0-9][0-9][0-9]-[0-9][0-9]-[0-9][0-9]/ {
      flush()
      line = substr($0, 4)              # strip "## "
      n = split(line, p, " — ")
      if (n >= 2) {
        date = p[1]
        title = p[2]
        for (i = 3; i <= n; i++) title = title " — " p[i]
      } else { date = line; title = "" }
      status = "open"
      next
    }
    /^[[:space:]]*- \*\*Status\*\*:/ {
      s = $0
      sub(/^.*\*\*Status\*\*:[[:space:]]*/, "", s)
      status = s
    }
    function flush() { if (date != "") print date "\t" title "\t" status }
    END { flush() }
  ' "$FILE"
)

is_closed() {
  case "${1,,}" in
    adopted*|stale*|duplicate*|merged*|superseded*|moved*|deferred*) return 0 ;;
    *) return 1 ;;
  esac
}

open_count=0
declare -a open_lines=()
while IFS=$'\t' read -r date title status; do
  [[ -n "${date:-}" ]] || continue
  if is_closed "$status"; then
    if [[ "$MODE" == "all" ]]; then
      printf '  [closed] %s — %s (%s)\n' "$date" "$title" "$status"
    fi
  else
    open_count=$((open_count + 1))
    open_lines+=("$date — $title")
  fi
done <<< "$entries"

case "$MODE" in
  count) echo "$open_count" ;;
  all)
    printf 'open: %d\n' "$open_count"
    [[ "$open_count" -gt 0 ]] && printf '%s\n' "${open_lines[@]}"
    ;;
  open)
    if [[ "$open_count" -gt 0 ]]; then printf '%s\n' "${open_lines[@]}"; fi
    printf 'open: %d (cap %d)\n' "$open_count" "$CAP"
    if [[ "$open_count" -gt "$CAP" ]]; then
      printf 'WARNING: %d open proposals exceeds the cap of %d — adopt one or mark stale/duplicate before adding another.\n' \
        "$open_count" "$CAP" >&2
    fi
    ;;
esac
