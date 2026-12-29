#!/usr/bin/env bash
# opencode-db-maintenance.sh — reclaim the opencode DB's dead legacy tables.
#
# `part` and `message` stopped being written on 2026-11-02 (the V2 storage
# migration); `session_message`/`session_v2` are live. On the desktop DB they
# still occupy ~1.05 GB (751 MB + 299 MB). This reports the split by default and
# only changes anything with --apply, which:
#   1. refuses if an opencode serve process is running (unless --force),
#   2. takes a sqlite `.backup` first (unless --no-backup, which needs --force),
#   3. drops `part` and `message`, checkpoints the WAL and VACUUMs.
#
# Usage:
#   tools/opencode-db-maintenance.sh [--db PATH] [--json]
#   tools/opencode-db-maintenance.sh --apply [--no-backup] [--force]
#
# Exit 1 if --apply is refused; the dry-run always exits 0.
set -euo pipefail

DB="${XDG_DATA_HOME:-$HOME/.local/share}/opencode/opencode.db"
APPLY=0
BACKUP=1
FORCE=0
JSON=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --db) DB="${2:?--db needs a path}"; shift 2 ;;
    --apply) APPLY=1; shift ;;
    --no-backup) BACKUP=0; shift ;;
    --force) FORCE=1; shift ;;
    --json) JSON=1; shift ;;
    -h|--help) sed -n '2,18p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "db-maintenance: unknown arg: $1" >&2; exit 2 ;;
  esac
done

command -v sqlite3 >/dev/null 2>&1 || { echo "db-maintenance: sqlite3 not on PATH" >&2; exit 2; }
[[ -f "$DB" ]] || { echo "db-maintenance: database not found: $DB" >&2; exit 1; }

size_of() { stat -c %s "$1" 2>/dev/null || echo 0; }
table_bytes() { sqlite3 "$DB" "select coalesce(sum(pgsize),0) from dbstat where name='$1';" 2>/dev/null || echo 0; }
table_exists() { [[ -n "$(sqlite3 "$DB" "select 1 from sqlite_master where type='table' and name='$1';" 2>/dev/null)" ]]; }
last_write() {
  local table="$1"
  table_exists "$table" || { echo "absent"; return; }
  sqlite3 "$DB" "select coalesce(datetime(max(time_created)/1000,'unixepoch'),'empty') from $table;" 2>/dev/null || echo "?"
}

BEFORE=$(size_of "$DB")
PART_BYTES=0; MESSAGE_BYTES=0
table_exists part && PART_BYTES=$(table_bytes part)
table_exists message && MESSAGE_BYTES=$(table_bytes message)
LEGACY_BYTES=$((PART_BYTES + MESSAGE_BYTES))

if [[ "$APPLY" == 0 ]]; then
  if [[ "$JSON" == 1 ]]; then
    jq -n \
      --arg db "$DB" --argjson size "$BEFORE" \
      --argjson part "$PART_BYTES" --argjson message "$MESSAGE_BYTES" \
      --arg part_last "$(last_write part)" --arg message_last "$(last_write message)" \
      --arg session_last "$(last_write session_message)" \
      '{db:$db, bytes:$size, legacy_bytes:($part+$message), part_bytes:$part, message_bytes:$message, part_last_write:$part_last, message_last_write:$message_last, session_message_last_write:$session_last}'
  else
    printf 'db:                    %s\n' "$DB"
    printf 'size:                  %s bytes (%.2f GB)\n' "$BEFORE" "$(awk -v b="$BEFORE" 'BEGIN {print b/1073741824}')"
    printf 'legacy part:           %s bytes (last write %s)\n' "$PART_BYTES" "$(last_write part)"
    printf 'legacy message:        %s bytes (last write %s)\n' "$MESSAGE_BYTES" "$(last_write message)"
    printf 'session_message:       last write %s\n' "$(last_write session_message)"
    printf 'reclaimable (approx):  %s bytes (%.2f GB)\n' "$LEGACY_BYTES" "$(awk -v b="$LEGACY_BYTES" 'BEGIN {print b/1073741824}')"
    printf '\ndry-run only. To drop the legacy tables and VACUUM:\n  %s --apply\n' "$0"
  fi
  exit 0
fi

# ── apply ────────────────────────────────────────────────────────────────────
if pgrep -af 'opencode.*serve' >/dev/null 2>&1 && [[ "$FORCE" == 0 ]]; then
  echo "db-maintenance: an opencode serve process is running; close it or pass --force" >&2
  exit 1
fi

if [[ "$BACKUP" == 1 ]]; then
  BAK="$DB.bak-$(date +%Y%m%d-%H%M%S)"
  BAK_ESC="${BAK//\\/\\\\}"
  BAK_ESC="${BAK_ESC//\"/\\\"}"
  echo "backing up to $BAK ..." >&2
  sqlite3 "$DB" ".backup \"$BAK_ESC\""
elif [[ "$FORCE" == 0 ]]; then
  echo "db-maintenance: --no-backup requires --force" >&2
  exit 1
fi

echo "dropping legacy part/message and vacuuming ..." >&2
sqlite3 "$DB" <<'SQL'
DROP TABLE IF EXISTS part;
DROP TABLE IF EXISTS message;
PRAGMA wal_checkpoint(TRUNCATE);
VACUUM;
PRAGMA integrity_check;
SQL

AFTER=$(size_of "$DB")
if [[ "$JSON" == 1 ]]; then
  jq -n --arg db "$DB" --argjson before "$BEFORE" --argjson after "$AFTER" \
    '{db:$db, bytes_before:$before, bytes_after:$after, reclaimed:($before-$after)}'
else
  printf '\nbefore: %s bytes\n' "$BEFORE"
  printf 'after:  %s bytes\n' "$AFTER"
  printf 'reclaimed: %s bytes (%.2f GB)\n' "$((BEFORE - AFTER))" \
    "$(awk -v b="$((BEFORE - AFTER))" 'BEGIN {print b/1073741824}')"
fi
