#!/usr/bin/env bash
# disk-audit.sh — one read-only table for the hidden disk-space offenders.
#
# Replaces the ~20 ad-hoc probes a "what is big?" session hand-runs (proposal
# 2026-12-07): filesystem fill, Nix generations, the opencode DB's real vs dead
# bytes, journald, cache/Trash sizes, and per-repo git garbage. Deliberately
# fast: no unbounded `du /` and no `nix-store --gc --print-dead` (both timed out
# or ran >10 min in the measured session). Use --json for scripting.
#
# Usage: tools/disk-audit.sh [--json] [--repo <path> ...]
set -euo pipefail

TOOLS_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=tools/lib/json.sh
. "$TOOLS_DIR/lib/json.sh"

JSON=0
REPOS=()
while [[ $# -gt 0 ]]; do
  case "$1" in
    --json) JSON=1; shift ;;
    --repo) REPOS+=("${2:?--repo needs a path}"); shift 2 ;;
    -h|--help) sed -n '2,12p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "disk-audit: unknown arg: $1" >&2; exit 2 ;;
  esac
done
[[ ${#REPOS[@]} -gt 0 ]] || REPOS=("$PWD")

have() { command -v "$1" >/dev/null 2>&1; }
size_of() { du -sh "$1" 2>/dev/null | cut -f1 || echo "?"; }
df_pct() { df -P "$1" 2>/dev/null | awk 'NR==2 {gsub("%","",$5); print $5}'; }
df_avail() { df -P "$1" 2>/dev/null | awk 'NR==2 {print $4}'; }


tmp=$(mktemp)
trap 'rm -f "$tmp"' EXIT

# ── filesystems ──────────────────────────────────────────────────────────────
for mount in / /nix /home; do
  [[ -e "$mount" ]] || continue
  printf 'fs\t%s\t%s\t%s\n' "$mount" "$(df_pct "$mount" || echo '?')" "$(df_avail "$mount" || echo '?')" >> "$tmp"
done

# ── Nix generations ──────────────────────────────────────────────────────────
gen_count=$(find /nix/var/nix/profiles -maxdepth 1 -name 'system-*-link' 2>/dev/null | wc -l || true)
{
  printf 'nix\tgenerations\t%s\n' "${gen_count:-?}"
  printf 'nix\tcurrent_system\t%s\n' "$(readlink -f /run/current-system 2>/dev/null || echo '?')"
  printf 'nix\tstore_fs_pct\t%s\n' "$(df_pct /nix || echo '?')"
} >> "$tmp"

# ── opencode DB ──────────────────────────────────────────────────────────────
DB="${XDG_DATA_HOME:-$HOME/.local/share}/opencode/opencode.db"
if [[ -f "$DB" ]]; then
  printf 'db\tbytes\t%s\n' "$(stat -c %s "$DB" 2>/dev/null || echo '?')" >> "$tmp"
  if have sqlite3; then
    while IFS='|' read -r key value; do
      printf 'db\t%s\t%s\n' "$key" "$value" >> "$tmp"
    done < <(sqlite3 "$DB" "
      select 'page_count', page_count from pragma_page_count
      union all select 'freelist_count', freelist_count from pragma_freelist_count
      union all select 'page_size', page_size from pragma_page_size;" 2>/dev/null || true)
    while IFS='|' read -r name mb; do
      printf 'db_table\t%s\t%s\n' "$name" "$mb" >> "$tmp"
    done < <(sqlite3 "$DB" "select name, sum(pgsize)/1048576 from dbstat group by name order by 2 desc limit 6;" 2>/dev/null || true)
    for table in part message session_message; do
      [[ -n "$(sqlite3 "$DB" "select 1 from sqlite_master where type='table' and name='$table';" 2>/dev/null)" ]] || continue
      printf 'db_last\t%s\t%s\n' "$table" "$(sqlite3 "$DB" "select datetime(max(time_created)/1000,'unixepoch') from $table;" 2>/dev/null || echo '?')" >> "$tmp"
    done
  fi
fi

# ── journald ─────────────────────────────────────────────────────────────────
if have journalctl; then
  printf 'journal\tusage\t%s\n' "$(journalctl --disk-usage 2>/dev/null | sed 's/^Archived and active journals take up //' || echo '?')" >> "$tmp"
fi

# ── caches / Trash (targeted; bounded by timeout) ────────────────────────────
for dir in "$HOME/.cache" "$HOME/.local/share/opencode" "$HOME/.local/share/Trash"; do
  [[ -d "$dir" ]] || continue
  printf 'dir\t%s\t%s\n' "$dir" "$(timeout 30 du -sh "$dir" 2>/dev/null | cut -f1 || echo '?')" >> "$tmp"
done

# ── git garbage ──────────────────────────────────────────────────────────────
for repo in "${REPOS[@]}"; do
  [[ -d "$repo/.git" ]] || continue
  garbage=$(git -C "$repo" count-objects -vH 2>/dev/null | awk -F': ' '/^size-garbage:/ {print $2}')
  printf 'git\t%s\t%s\n' "$repo" "${garbage:-?}" >> "$tmp"
done

# ── output ───────────────────────────────────────────────────────────────────
if [[ "$JSON" == 1 ]]; then
  python3 - "$tmp" <<'PY'
import json, sys
data = {}
for line in open(sys.argv[1]):
    parts = line.rstrip("\n").split("\t")
    if len(parts) < 3:
        continue
    kind, key, value = parts[0], parts[1], "\t".join(parts[2:])
    data.setdefault(kind, []).append({"name": key, "value": value})
print(json.dumps(data, indent=2))
PY
else
  printf '\n== filesystems (mount pct avail-KiB) ==\n'
  grep -P '^fs\t' "$tmp" | cut -f2- | awk -F'\t' '{printf "  %-6s %3s%%  %s KiB free\n", $1, $2, $3}'
  printf '\n== nix ==\n'
  grep -P '^nix\t' "$tmp" | cut -f2- | awk -F'\t' '{printf "  %-16s %s\n", $1, $2}'
  printf '\n== opencode db ==\n'
  grep -P '^db(\t|_table\t|_last\t)' "$tmp" | cut -f1-3 | sed 's/^db_table/  table/; s/^db_last/  last-written/; s/^db/  db/' | awk -F'\t' '{printf "  %-28s %s\n", $2, $3}'
  printf '\n== journal / caches / git ==\n'
  grep -P '^(journal|dir|git)\t' "$tmp" | cut -f1-3 | awk -F'\t' '{printf "  %-8s %-45s %s\n", $1, $2, $3}'
  printf '\nnote: no du / or nix-store --gc --print-dead (both unbounded); check those by hand only when this table points there.\n'
fi
