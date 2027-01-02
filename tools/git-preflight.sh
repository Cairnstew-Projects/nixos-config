#!/usr/bin/env bash
# git-preflight.sh — the mechanical pre-push gate in one call.
#
# Consolidates the snippets that `commands/git-commit-push.md` spells out by
# hand (and whose RUN LOG records three separate bugs in them): gitignore
# health, staged `.age` classification, nixpkgs-fmt over the changed files,
# and an optional scoped host eval / CI wait.
#
# Read-only: it never stages, commits or pushes. Exit 1 if any check fails.
#
# Usage:
#   tools/git-preflight.sh [--base <ref>] [--eval] [--watch-ci] [--json]
#
#   --base <ref>   diff base (default: upstream, else origin/master, else HEAD)
#   --eval         evaluate the changed host's toplevel (one ~30 s eval)
#   --watch-ci     wait on GitHub Actions runs for HEAD (needs gh auth)
#   --json         machine-readable summary
set -euo pipefail

BASE=""
DO_EVAL=0
WATCH_CI=0
JSON=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --base) BASE="${2:?--base needs a ref}"; shift 2 ;;
    --eval) DO_EVAL=1; shift ;;
    --watch-ci) WATCH_CI=1; shift ;;
    --json) JSON=1; shift ;;
    -h|--help) sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "git-preflight: unknown arg: $1" >&2; exit 2 ;;
  esac
done

cd "$(git rev-parse --show-toplevel)"

if [[ -z "$BASE" ]]; then
  if git rev-parse --abbrev-ref --symbolic-full-name '@{upstream}' >/dev/null 2>&1; then
    BASE=$(git merge-base HEAD '@{upstream}' 2>/dev/null || echo HEAD)
  elif git rev-parse --verify -q origin/master >/dev/null 2>&1; then
    BASE=$(git merge-base HEAD origin/master 2>/dev/null || echo HEAD)
  else
    BASE=HEAD
  fi
  [[ -n "$BASE" ]] || BASE=HEAD
fi

# An unborn repository has no HEAD; only the index/worktree checks apply.
if ! git rev-parse --verify -q HEAD >/dev/null 2>&1; then
  BASE=""
fi

declare -a results=()
record() { results+=("$1|$2|$3"); } # status | check | detail

# ── changed files: base..HEAD + staged + worktree + untracked-not-ignored ────
mapfile -t changed < <(
  {
    if [[ -n "$BASE" ]]; then git diff --name-only "$BASE"...HEAD 2>/dev/null || true; fi
    git diff --name-only --cached
    git diff --name-only
    git ls-files --others --exclude-standard
  } | sort -u | sed '/^$/d'
)

# ── 1. gitignore health ──────────────────────────────────────────────────────
tracked_ignored=$(git ls-files -i -c --exclude-standard 2>/dev/null || true)
if [[ -n "$tracked_ignored" ]]; then
  record FAIL "gitignore/tracked-ignored" "$(echo "$tracked_ignored" | tr '\n' ' ')"
else
  record PASS "gitignore/tracked-ignored" "none"
fi

untracked=$(git ls-files --others --exclude-standard)
if [[ -n "$untracked" ]]; then
  record WARN "untracked" "$(echo "$untracked" | wc -l) file(s) not committed"
else
  record PASS "untracked" "none"
fi

# ── 2. staged .age files must actually be age-encrypted ──────────────────────
age_fail=""
while IFS= read -r file; do
  [[ -n "$file" ]] || continue
  header=$(git show ":$file" 2>/dev/null | head -c 21 || true)
  if [[ "$header" != "age-encryption.org/v1" ]]; then
    age_fail+="$file "
  fi
done < <(git diff --cached --name-only --diff-filter=ACM | grep -E '\.age$' || true)
if [[ -n "$age_fail" ]]; then
  record FAIL "secrets/.age-encrypted" "$age_fail"
else
  record PASS "secrets/.age-encrypted" "ok"
fi

# ── 3. formatting over changed .nix files (never pass non-.nix paths) ────────
mapfile -t nix_files < <(printf '%s\n' "${changed[@]:-}" | grep -E '\.nix$' | while IFS= read -r f; do [[ -f "$f" ]] && echo "$f"; done)
if [[ ${#nix_files[@]} -eq 0 ]]; then
  record PASS "format/nix" "no changed .nix files"
elif ! command -v nixpkgs-fmt >/dev/null 2>&1; then
  record WARN "format/nix" "nixpkgs-fmt not on PATH (nix develop)"
elif nixpkgs-fmt --check "${nix_files[@]}" >/dev/null 2>&1; then
  record PASS "format/nix" "${#nix_files[@]} file(s)"
else
  record FAIL "format/nix" "run: nixpkgs-fmt ${nix_files[*]}"
fi

# ── 4. optional scoped host eval ─────────────────────────────────────────────
if [[ "$DO_EVAL" == 1 ]]; then
  hosts=$(printf '%s\n' "${changed[@]:-}" | sed -n 's#^configurations/nixos/\([^/]*\)/.*#\1#p' | sort -u)
  if [[ -z "$hosts" ]]; then
    record WARN "eval/host" "no host config changed; pass a host explicitly in the command"
  else
    for host in $hosts; do
      if timeout 300 nix eval --raw ".#nixosConfigurations.$host.config.system.build.toplevel.drvPath" >/dev/null 2>&1; then
        record PASS "eval/$host" "toplevel evaluates"
      else
        record FAIL "eval/$host" "nix eval failed"
      fi
    done
  fi
fi

# ── 5. optional CI wait ──────────────────────────────────────────────────────
if [[ "$WATCH_CI" == 1 ]]; then
  if ! command -v gh >/dev/null 2>&1; then
    record WARN "ci" "gh not on PATH"
  elif ! command -v jq >/dev/null 2>&1; then
    record WARN "ci" "jq not on PATH"
  else
    sha=$(git rev-parse HEAD)
    if ! runs=$(gh run list --commit "$sha" --limit 10 --json databaseId,status,conclusion,workflowName); then
      record WARN "ci" "gh run list failed"
    elif [[ "$runs" == "[]" ]]; then
      record WARN "ci" "no runs for $sha (not pushed yet?)"
    else
      while IFS=$'\t' read -r id name; do
        [[ -n "$id" ]] || continue
        if gh run watch "$id" --exit-status >/dev/null 2>&1; then
          record PASS "ci/$name" "passed"
        else
          record FAIL "ci/$name" "failed ($id)"
        fi
      done < <(printf '%s' "$runs" | jq -r '.[] | "\(.databaseId)\t\(.workflowName)"')
    fi
  fi
fi

# ── output ──────────────────────────────────────────────────────────────────
json_escape() {
  local s="$1"
  s="${s//\\/\\\\}"
  s="${s//\"/\\\"}"
  s="${s//$'\t'/\\t}"
  s="${s//$'\r'/\\r}"
  s="${s//$'\n'/\\n}"
  printf '%s' "$s"
}

failed=0
for row in "${results[@]}"; do
  IFS='|' read -r status _ _ <<< "$row"
  [[ "$status" == FAIL ]] && failed=1
done

if [[ "$JSON" == 1 ]]; then
  printf '['
  sep=""
  for row in "${results[@]}"; do
    IFS='|' read -r status check detail <<< "$row"
    printf '%s{"status":"%s","check":"%s","detail":"%s"}' \
      "$sep" "$(json_escape "$status")" "$(json_escape "$check")" "$(json_escape "$detail")"
    sep=","
  done
  printf ']\n'
else
  if [[ -n "$BASE" ]]; then base_label=$(git rev-parse --short "$BASE"); else base_label="worktree"; fi
  printf '\n== git preflight (base %s) ==\n' "$base_label"
  printf '%-6s %-28s %s\n' STATUS CHECK DETAIL
  for row in "${results[@]}"; do
    IFS='|' read -r status check detail <<< "$row"
    printf '%-6s %-28s %s\n' "$status" "$check" "$detail"
  done
  [[ "$failed" == 1 ]] && printf '\npreflight: FAILED\n' || printf '\npreflight: ok\n'
fi
[[ "$failed" == 1 ]] && exit 1 || exit 0
