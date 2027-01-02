#!/usr/bin/env bash
#
# self-improve-commit.sh — mechanical guard for agent self-improvement commits.
#
# The single-lineage SELF_IMPROVE checkpoint (agents/build.md) lets the build
# agent apply a grounded, append-only, evidence-backed lesson to an allow-listed
# guidance file in-session. Those self-applies MUST go through this helper (not
# raw `git commit`): it enforces the four non-LLM guards and lands the change as
# its OWN commit carrying a "Self-Improve:" trailer (the audit trail), separate
# from any commits the task's main work made.
#
# Guards (all mechanical; on any failure the edit is left unstaged/uncommitted
# and the helper exits non-zero with the reason):
#   1. Evidence check  — the `path:line` citations in --evidence must exist now.
#   2. Path allow-list  — the target must be allow-listed and off the deny-list
#      (ported verbatim from the retired mcp_server fast-path at
#      modules/home/goals/mcp_server.py:813-848 in git history).
#   3. Append-only diff shape — the staged diff for the target is pure insertion.
#   4. Rate cap — per-session / per-day caps read from
#      ~/.config/opencode/self-improve.json (written by the opencode module from
#      my.programs.opencode.selfImprove.maxCommitsPerSession/maxCommitsPerDay);
#      null / missing / unset = uncapped. The per-session counter is keyed by the
#      session id (env OPENCODE_SESSION_ID or --session-id) and resets when the
#      session changes; the per-day counter is the count of today's
#      "Self-Improve:" commits.
#
# Usage (run from the repo root):
#   tools/self-improve-commit.sh --file <repo-path> \
#     --commit-trailer "Self-Improve: <short-id>" \
#     --evidence "<path>:<line> ..." [-m "message"] [--session-id <id>]
#
# The working edit must already be made in --file; this helper stages only that
# path, validates it, and commits only it (path-limited commit, so it never
# sweeps unrelated staged files).

set -euo pipefail

# ── Config (Decision-2 allow-list / Decision-3 deny-list ported verbatim) ──
SELF_IMPROVE_JSON="${SELF_IMPROVE_JSON:-$HOME/.config/opencode/self-improve.json}"

# Allow-list (Decision 2): prose guidance exactly.
ALLOW_GLOBS=(
  'GOTCHAS.md'
  'EFFICIENCY-PROPOSALS.md'
  'modules/home/opencode/skills/*.md'
  'modules/home/opencode/commands/*.md'
)
# Module AGENT.md RUN LOG sections (any depth, but not under a hard-denied dir).
# `modules/AGENT.md` (the one-level module policy file) is listed explicitly: the
# `modules/*` globs require at least one directory level below `modules/`.
AGENT_MD_GLOBS=(
  'modules/AGENT.md'
  'modules/*/AGENT.md'
  'modules/*/*/AGENT.md'
  'modules/*/*/*/AGENT.md'
  'configurations/AGENT.md'
  'AGENTS.md'
)
# Hard deny-list (Decision-3 fast-path, ported verbatim).
DENY_DIRS=('modules/nixos/secrets/' 'modules/nixos/proxy/' 'modules/nixos/disko/')
DENY_NET_PREFIX='modules/nixos/network'
DENY_FILES=('modules/home/opencode/config.nix' 'modules/home/opencode/options.nix')
# Implementation files are never guidance, at any depth.
DENY_BASENAMES=('config.nix' 'options.nix')

# ── Args ─────────────────────────────────────────────────────────────────────
TARGET=""
TRAILER=""
EVIDENCE=""
MESSAGE="self-improve: apply checkpoint lesson"
SESSION_ID="${OPENCODE_SESSION_ID:-}"
while [[ $# -gt 0 ]]; do
  case "$1" in
    --file) TARGET="${2:-}"; shift 2 ;;
    --commit-trailer) TRAILER="${2:-}"; shift 2 ;;
    --evidence) EVIDENCE="${2:-}"; shift 2 ;;
    -m|--message) MESSAGE="${2:-}"; shift 2 ;;
    --session-id) SESSION_ID="${2:-}"; shift 2 ;;
    *) echo "self-improve-commit: unknown arg: $1" >&2; exit 2 ;;
  esac
done

fail() { echo "self-improve-commit: REFUSED: $*" >&2; echo "self-improve-commit: edit left unstaged/uncommitted; nothing committed." >&2; exit 1; }

# ── Per-session counter (state: "<session-id>\n<count>") ────────────────────
# A legacy single-number file belongs to no session, so it is treated as a
# fresh count for the current one instead of capping every future session.
SESSION_STATE="${SELF_IMPROVE_SESSION_STATE:-$HOME/.local/share/opencode/self-improve-session.count}"

session_reset_if_needed() {
  local sid="$1" cur
  mkdir -p "$(dirname "$SESSION_STATE")"
  if [[ -f "$SESSION_STATE" ]]; then
    cur="$(sed -n '1p' "$SESSION_STATE")"
    if [[ "$cur" != "$sid" ]]; then
      printf '%s\n%s\n' "$sid" "0" > "$SESSION_STATE"
    fi
  else
    printf '%s\n%s\n' "$sid" "0" > "$SESSION_STATE"
  fi
}

session_count() {
  local sid="$1" n
  session_reset_if_needed "$sid"
  n="$(sed -n '2p' "$SESSION_STATE")"
  [[ "$n" =~ ^[0-9]+$ ]] || n=0
  printf '%s' "$n"
}

session_bump() {
  local sid="$1" n
  n="$(session_count "$sid")"
  printf '%s\n%s\n' "$sid" "$((n + 1))" > "$SESSION_STATE"
}

[[ -n "$TARGET" ]] || fail "--file is required"
[[ -n "$TRAILER" ]] || fail "--commit-trailer (a 'Self-Improve: <id>' string) is required"

# Repo root (run from anywhere under the checkout).
REPO_ROOT="$(git -C "$(dirname "$(realpath "${BASH_SOURCE[0]}")")" rev-parse --show-toplevel)"
cd "$REPO_ROOT"
REPO_REAL="$(realpath "$REPO_ROOT")"
TARGET_FULL="$REPO_ROOT/$TARGET"
[[ -f "$TARGET_FULL" ]] || [[ -e "$TARGET_FULL" ]] || fail "target does not exist on disk: $TARGET"
TARGET_REAL="$(realpath "$TARGET_FULL")" || fail "cannot resolve target: $TARGET"
[[ "$TARGET_REAL" == "$REPO_REAL/"* ]] || fail "target escapes the repository: $TARGET"
TARGET="${TARGET_REAL#"$REPO_REAL/"}"

is_denied() {
  local p="$1"
  local base="${p##*/}"
  for d in "${DENY_DIRS[@]}"; do [[ "$p" == "$d"* ]] && return 0; done
  [[ "$p" == "$DENY_NET_PREFIX"* ]] && return 0
  for f in "${DENY_FILES[@]}"; do [[ "$p" == "$f" ]] && return 0; done
  for f in "${DENY_BASENAMES[@]}"; do [[ "$base" == "$f" ]] && return 0; done
  return 1
}

in_allowlist() {
  local p="$1"
  local g
  for g in "${ALLOW_GLOBS[@]}"; do
    # RHS unquoted: in bash [[ ]], an unquoted right-hand side is a pattern, so
    # the glob entries ('commands/*.md' etc.) actually match. Quoting it ("$g")
    # forces a literal string compare and silently rejects every glob entry.
    # shellcheck disable=SC2053  # intentional glob match
    if [[ "$p" == $g ]]; then return 0; fi
  done
  for g in "${AGENT_MD_GLOBS[@]}"; do
    # shellcheck disable=SC2053  # intentional glob match
    if [[ "$p" == $g ]]; then return 0; fi
  done
  return 1
}

# ── Guard 2: path allow-list / deny-list ────────────────────────────────────
is_denied "$TARGET" && fail "target is hard-denied ($TARGET)"
in_allowlist "$TARGET" || fail "target is not on the Decision-2 allow-list ($TARGET)"

# ── Guard 1: evidence file:line exists ──────────────────────────────────────
if [[ -n "$EVIDENCE" ]]; then
  # Each evidence citation is a path optionally followed by :<line>. Verify every
  # cited file exists and, when a line is given, that it is within range.
  while IFS= read -r evidence_line; do
    if [[ -z "$evidence_line" ]]; then continue; fi
    read -r -a citations <<< "$evidence_line"
    for tok in "${citations[@]}"; do
      if [[ ! "$tok" =~ ^[A-Za-z0-9_./@-]+\.(nix|json|toml|py|md|sh|sql|ts|js|conf|cfg|css|age)(:[0-9]+)?$ ]]; then
        fail "invalid evidence citation: $tok"
      fi
      path="${tok%%:*}"
      line="${tok#*:}"
      if [[ "$line" == "$tok" ]]; then line=""; fi
      if [[ "$path" == /* || "$path" == *"/../"* || "$path" == ../* || "$path" == */.. ]]; then
        fail "evidence path escapes the repository: $path"
      fi
      if [[ ! -e "$REPO_ROOT/$path" ]]; then
        fail "evidence cites a file that does not exist: $path"
      fi
      resolved="$(realpath "$REPO_ROOT/$path")"
      if [[ "$resolved" != "$REPO_REAL/"* ]]; then
        fail "evidence path escapes the repository: $path"
      fi
      if [[ -n "$line" ]]; then
        total="$(wc -l < "$REPO_ROOT/$path")"
        if (( line < 1 || line > total )); then
          fail "evidence cites line $line outside $path ($total lines)"
        fi
      fi
    done
  done <<< "$EVIDENCE"
fi

# ── Guard 4: rate cap (read from the nix module config) ────────────────────
if [[ -f "$SELF_IMPROVE_JSON" ]]; then
  max_day="$(sed -n 's/.*"maxCommitsPerDay"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$SELF_IMPROVE_JSON" | head -1)"
  max_sess="$(sed -n 's/.*"maxCommitsPerSession"[[:space:]]*:[[:space:]]*\([0-9][0-9]*\).*/\1/p' "$SELF_IMPROVE_JSON" | head -1)"
  if [[ -n "$max_day" ]]; then
    today="$(git log --since="$(date +%Y-%m-%d)" --format=%H --grep='Self-Improve:' | wc -l)"
    if (( today >= max_day )); then
      fail "daily self-improve cap reached ($today >= $max_day)"
    fi
  fi
  if [[ -n "$max_sess" ]]; then
    if [[ -z "$SESSION_ID" ]]; then
      fail "--session-id (or OPENCODE_SESSION_ID) is required because a per-session cap (maxCommitsPerSession) is configured"
    fi
    n="$(session_count "$SESSION_ID")"
    if (( n >= max_sess )); then
      fail "session self-improve cap reached ($n >= $max_sess)"
    fi
  fi
fi

# ── Stage only the target ───────────────────────────────────────────────────
git add -- "$TARGET"

# ── Guard 3: append-only diff shape (pure insertion, allow-listed file) ────
summary=$(git diff --cached --summary -- "$TARGET")
if [[ -n "$summary" ]] && grep -qvE '^ create mode [0-7]+ ' <<< "$summary"; then
  git reset -q -- "$TARGET"
  fail "diff for $TARGET changes file metadata or renames it"
fi
numstat=$(git diff --cached --numstat -- "$TARGET")
if [[ -z "$numstat" ]] || ! awk '
  { if ($1 == "-" || $2 != "0" || $1 == "0") bad = 1 }
  END { exit bad ? 1 : 0 }
' <<< "$numstat"; then
  git reset -q -- "$TARGET"
  fail "diff for $TARGET is not pure insertion (contains deletions or no additions)"
fi

# ── Commit ONLY this path (never sweeps other staged files) ────────────────
# Subject is the `Self-Improve:` trailer verbatim so `git log --grep="Self-Improve:"`
# finds it as the audit trail; body is the message.
git commit -q -m "$TRAILER" -m "$MESSAGE" -- "$TARGET"

# Bump the per-session counter.
if [[ -n "$SESSION_ID" ]]; then
  session_bump "$SESSION_ID"
fi

echo "self-improve-commit: committed: $TRAILER"
echo "self-improve-commit: commit: $(git rev-parse --short HEAD)"