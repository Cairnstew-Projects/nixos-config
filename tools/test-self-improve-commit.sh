#!/usr/bin/env bash
# test-self-improve-commit.sh — regression tests for tools/self-improve-commit.sh.
#
# The commit-helper is load-bearing (every self-apply goes through it) and has
# no tests. This builds a throwaway repo, copies the helper in, and exercises
# the four guards: allow-list commit, deny-list refusal, append-only refusal,
# and out-of-range evidence refusal. No network, no nix.
#
# Usage: tools/test-self-improve-commit.sh
set -euo pipefail

SRC_ROOT=$(git -C "$(dirname "$(realpath "${BASH_SOURCE[0]}")")" rev-parse --show-toplevel)
SRC="$SRC_ROOT/tools/self-improve-commit.sh"
[[ -f "$SRC" ]] || { echo "missing $SRC" >&2; exit 1; }

TMP=$(mktemp -d "${TMPDIR:-/tmp}/opencode/si-test.XXXXXX")
trap 'rm -rf "$TMP"' EXIT

pass=0
fail=0
ok() { pass=$((pass + 1)); printf 'ok   - %s\n' "$1"; }
bad() { fail=$((fail + 1)); printf 'FAIL - %s\n' "$1"; }

cd "$TMP"
git init -q
git config user.email test@example.invalid
git config user.name test
mkdir -p tools
cp "$SRC" tools/self-improve-commit.sh
chmod +x tools/self-improve-commit.sh
printf '# Log\n\nline one\n-- marker\n' > GOTCHAS.md
git add GOTCHAS.md tools/self-improve-commit.sh
git commit -qm init

run_helper() {
  SELF_IMPROVE_JSON="$TMP/absent.json" \
  SELF_IMPROVE_SESSION_STATE="$TMP/session.count" \
  tools/self-improve-commit.sh "$@"
}

commits() { git rev-list --count HEAD; }

# ── 1. allow-listed pure insertion commits with the trailer ─────────────────
printf 'line two\n' >> GOTCHAS.md
if run_helper --file GOTCHAS.md --commit-trailer 'Self-Improve: test-ok' \
  --evidence 'GOTCHAS.md:1' >/dev/null 2>&1 \
  && git log -1 --format=%B | grep -q 'Self-Improve: test-ok'; then
  ok "allow-listed append commits with the Self-Improve trailer"
else
  bad "allow-listed append should commit"
fi

# ── 2. deny-list (config.nix basename) refuses and commits nothing ──────────
printf 'x = 1;\n' > config.nix
before=$(commits)
git add config.nix
if run_helper --file config.nix --commit-trailer 'Self-Improve: deny' \
  --evidence 'config.nix:1' >/dev/null 2>&1; then
  bad "deny-listed file should be refused"
elif [[ "$(commits)" == "$before" ]]; then
  ok "deny-listed file is refused, no commit"
else
  bad "deny-listed file refused but a commit was created"
fi

# ── 3. non-insertion (rewriting an existing line) is refused ────────────────
printf '# Log\n\nline one CHANGED\n' > GOTCHAS.md
before=$(commits)
if run_helper --file GOTCHAS.md --commit-trailer 'Self-Improve: rewrite' \
  --evidence 'GOTCHAS.md:1' >/dev/null 2>&1; then
  bad "non-insertion should be refused"
elif [[ "$(commits)" == "$before" ]]; then
  ok "non-insertion is refused, no commit"
else
  bad "non-insertion refused but a commit was created"
fi
git checkout -q -- GOTCHAS.md

# ── 4. out-of-range evidence is refused ─────────────────────────────────────
printf 'line three\n' >> GOTCHAS.md
before=$(commits)
if run_helper --file GOTCHAS.md --commit-trailer 'Self-Improve: evidence' \
  --evidence 'GOTCHAS.md:99999' >/dev/null 2>&1; then
  bad "out-of-range evidence should be refused"
elif [[ "$(commits)" == "$before" ]]; then
  ok "out-of-range evidence is refused, no commit"
else
  bad "evidence refusal created a commit"
fi

# ── 5. deleting a `--`-prefixed line is still a deletion ────────────────────
git checkout -q -- GOTCHAS.md
sed -i '/^-- marker$/d' GOTCHAS.md
before=$(commits)
if run_helper --file GOTCHAS.md --commit-trailer 'Self-Improve: dash-delete' \
  --evidence 'GOTCHAS.md:1' >/dev/null 2>&1; then
  bad "deleting a -- line should be refused"
elif [[ "$(commits)" == "$before" ]]; then
  ok "deleting a -- line is refused, no commit"
else
  bad "dash deletion refused but a commit was created"
fi

# ── 6. malformed/escaping evidence is refused ───────────────────────────────
git checkout -q -- GOTCHAS.md
printf 'line four\n' >> GOTCHAS.md
before=$(commits)
if run_helper --file GOTCHAS.md --commit-trailer 'Self-Improve: bad-evidence' \
  --evidence '../outside.md:1' >/dev/null 2>&1; then
  bad "escaping evidence path should be refused"
elif [[ "$(commits)" == "$before" ]]; then
  ok "escaping evidence path is refused, no commit"
else
  bad "bad evidence refusal created a commit"
fi

# ── 7. path traversal cannot smuggle a denied target past the allow-list ───
rm -f config.nix
mkdir -p modules/nixos/secrets modules/home/opencode/skills
printf 'secret-note\n' > modules/nixos/secrets/notes.md
git add modules/nixos/secrets/notes.md
git commit -qm add-fixture
printf 'extra line\n' >> modules/nixos/secrets/notes.md
before=$(commits)
if run_helper --file modules/home/opencode/skills/../../../nixos/secrets/notes.md \
  --commit-trailer 'Self-Improve: traversal' \
  --evidence 'modules/nixos/secrets/notes.md:1' >/dev/null 2>&1; then
  bad "path traversal into a denied directory should be refused"
elif [[ "$(commits)" == "$before" ]]; then
  ok "path traversal into a denied directory is refused, no commit"
else
  bad "path traversal refused but a commit was created"
fi

printf '\n%d passed, %d failed\n' "$pass" "$fail"
[[ "$fail" == 0 ]]
