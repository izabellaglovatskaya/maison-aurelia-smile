#!/bin/sh
# Phase 0 checks: git identity, ignore rules and the gitleaks pre-commit hook.
# Usage: sh tests/scaffold.test.sh   (from any directory)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
# check NAME CONDITION: CONDITION is a fixed string from this file, evaluated as a shell test.
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }

echo "Repository settings"
check "user.email is a GitHub noreply address" \
  'git -C "$ROOT" config --local user.email | grep -q "@users.noreply.github.com$"'
check "core.hooksPath is .githooks" \
  '[ "$(git -C "$ROOT" config --local core.hooksPath)" = ".githooks" ]'
check "pre-commit hook is executable" \
  '[ -x "$ROOT/.githooks/pre-commit" ]'

echo "Ignore rules: must be ignored"
for f in .env.local .env .env.production .env.local.example.bak .envrc .npmrc certs/site.key \
  .claude/settings.local.json \
  wp-config.php public/wp-config.php public/index.php \
  wp-content/plugins/elementor/elementor.php wp-content/themes/hello-elementor/style.css \
  wp-content/uploads/a.jpg wp-content/languages/fr_FR.mo wp-content/object-cache.php wp-content/debug.log \
  backups/site.sql dump.sql site.sql.gz backup.zip site.tar.gz data.db \
  run/caddy.pid run/Caddyfile run/mailpit.db \
  playwright/.auth/admin.json storageState.json session.har .lighthouseci/lhr.json; do
  check "$f" 'git -C "$ROOT" check-ignore -q "$f"'
done

echo "Ignore rules: must stay tracked"
for f in .env.local.example .gitleaks.toml .githooks/pre-commit docs/PLAN.md tests/scaffold.test.sh \
  wp-content/themes/maison-aurelia-child/style.css wp-content/themes/maison-aurelia-child/functions.php \
  wp-content/mu-plugins/booking-guard.php config/Caddyfile.tpl scripts/start.sh docs/perf/README.md \
  .claude/agents/code-reviewer.md .claude/agents/LICENSE; do
  check "$f" '! git -C "$ROOT" check-ignore -q "$f"'
done

echo "Pre-commit hook (in a temporary repository)"
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
REPO="$TMP/repo"
mkdir -p "$REPO/.githooks"
git -C "$REPO" init -q -b main
git -C "$REPO" config user.email "test@example.com"
git -C "$REPO" config user.name "test"
git -C "$REPO" config commit.gpgsign false
git -C "$REPO" config core.hooksPath .githooks
cp "$ROOT/.githooks/pre-commit" "$REPO/.githooks/pre-commit"
cp "$ROOT/.gitleaks.toml" "$REPO/.gitleaks.toml"

# commit_blocked NAME FILE CONTENT [OUTFILE]: stage FILE and expect the commit to be rejected.
commit_blocked() {
  printf '%s\n' "$3" > "$REPO/$2"
  git -C "$REPO" add -f "$2"
  if (cd "$REPO" && git commit -q -m "test" >"${4:-$TMP/out.txt}" 2>&1); then
    fail "$1"
  else
    ok "$1"
  fi
  git -C "$REPO" reset -q
  rm -f "$REPO/$2"
}

# A clean file and the placeholder template must commit.
echo "hello" > "$REPO/clean.txt"
cp "$ROOT/.env.local.example" "$REPO/.env.local.example"
git -C "$REPO" add clean.txt .env.local.example .gitleaks.toml .githooks
check "clean files and .env.local.example pass the hook" \
  '(cd "$REPO" && git commit -q -m "clean" >"$TMP/clean.txt" 2>&1)'

# Fake secrets, assembled at run time so this test file holds no secret.
FAKE_TOKEN="ghp_$(printf 'A1b2C3d4E5f6G7h8I9j0K1l2M3n4O5p6Q7r8')"
FAKE_PW="summer$(printf '%s' 2026)x"

commit_blocked "fake GitHub token is blocked" "notes.txt" "token: $FAKE_TOKEN" "$TMP/token.txt"
check "gitleaks reported the token" 'grep -qi "leaks found" "$TMP/token.txt"'
check "the hook output redacts the token" '! grep -q "$FAKE_TOKEN" "$TMP/token.txt"'

commit_blocked "plain DB password in a script is blocked" "setup.sh" "DB_PASSWORD=$FAKE_PW"
commit_blocked "WordPress-style password define is blocked" "wp-config-sample.php" \
  "define( 'DB_PASSWORD', '$FAKE_PW' );"
commit_blocked "forced .env.local is blocked" ".env.local" "SITE_TITLE=demo" "$TMP/env.txt"
check "the hook names the env file" 'grep -q ".env.local" "$TMP/env.txt"'

check "no fake secret reached the history" \
  '! git -C "$REPO" log --all -p | grep -qE "$FAKE_TOKEN|$FAKE_PW"'

# Without gitleaks on PATH the hook must block, not silently pass.
echo "hello" > "$REPO/x.txt"
git -C "$REPO" add x.txt
if (cd "$REPO" && env PATH="/usr/bin:/bin" git commit -q -m "no gitleaks" >"$TMP/nogl.txt" 2>&1); then
  fail "commit is blocked when gitleaks is missing"
else
  ok "commit is blocked when gitleaks is missing"
fi
check "the hook explains that gitleaks is missing" 'grep -q "gitleaks is not installed" "$TMP/nogl.txt"'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
