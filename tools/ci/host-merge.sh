#!/usr/bin/env bash
# host-merge.sh — open/reuse a PR from a host branch to master and auto-merge it.
#
# Called by .github/workflows/host-branch-merge.yml after the host's config
# evaluates, or locally with --dry-run to inspect what it would do.
#
# Usage:
#   tools/ci/host-merge.sh <host> [--dry-run]
#
# Environment:
#   GITHUB_REPOSITORY  owner/repo (defaults to gh repo view)
#   GH_TOKEN           token for gh (Actions sets it from secrets.GH_TOKEN)
set -euo pipefail

host="${1:?usage: host-merge.sh <host> [--dry-run]}"
dry_run=false
if [[ "${2:-}" == "--dry-run" ]]; then
  dry_run=true
fi

case "$host" in
  desktop|laptop|server|wsl|minimal|oracle) ;;
  *) echo "host-merge: unknown host branch: $host" >&2; exit 2 ;;
esac

repo="${GITHUB_REPOSITORY:-$(gh repo view --json nameWithOwner --jq .nameWithOwner)}"
base="master"

status=$(gh api "repos/${repo}/compare/${base}...${host}" --jq .status)
if [[ "$status" == "identical" || "$status" == "behind" ]]; then
  echo "host-merge: ${host} has no new commits over ${base} (${status}) — nothing to do"
  exit 0
fi

pr=$(gh pr list --repo "$repo" --head "$host" --base "$base" --state open \
  --json number --jq '.[0].number // empty')
if [[ -n "$pr" ]]; then
  echo "host-merge: reusing open PR #${pr} (${host} → ${base})"
else
  if $dry_run; then
    echo "[dry-run] would open PR ${host} → ${base} and enable auto-merge"
    exit 0
  fi
  url=$(gh pr create --repo "$repo" --base "$base" --head "$host" \
    --title "auto-merge: ${host} → ${base}" \
    --body "Automated PR from \`${host}\` to \`${base}\` opened by host-branch-merge after deterministic validation (\`tools/ci/check-eval.sh ${host}\`).")
  echo "host-merge: opened ${url}"
  pr=$(gh pr view --repo "$repo" "$url" --json number --jq .number)
fi

if $dry_run; then
  echo "[dry-run] would enable auto-merge on PR #${pr}"
  exit 0
fi

if gh pr merge --repo "$repo" "$pr" --auto --merge; then
  echo "host-merge: auto-merge enabled for PR #${pr} (${host} → ${base})"
else
  echo "host-merge: auto-merge unavailable (pending checks); merging PR #${pr} directly" >&2
  gh api -X PUT "repos/${repo}/pulls/${pr}/merge" -f merge_method=merge --jq .sha >/dev/null
  echo "host-merge: merged PR #${pr} (${host} → ${base})"
fi
