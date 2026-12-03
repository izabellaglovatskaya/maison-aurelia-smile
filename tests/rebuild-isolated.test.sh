#!/usr/bin/env bash
# Phase 1: run the real rebuild against a separate, throwaway MariaDB server.
# The server gets its own data directory, socket and port (33307) in a temporary
# directory, so the working database on port 3306 is never touched.
# Usage: bash tests/rebuild-isolated.test.sh   (from any directory)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
# check NAME CONDITION: CONDITION is a fixed string from this file, evaluated as a shell test.
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }

PORT=33307
TMP=$(mktemp -d -t mas-rebuild)
SOCK="$TMP/mariadb.sock"
DB_PID=""
cleanup() {
  if [ -n "$DB_PID" ]; then
    kill "$DB_PID" 2>/dev/null
    wait "$DB_PID" 2>/dev/null
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then
  echo "Port $PORT is busy; cannot start the throwaway server." >&2
  exit 1
fi

echo "Throwaway MariaDB server on 127.0.0.1:$PORT"
mariadb-install-db --no-defaults --datadir="$TMP/data" --auth-root-authentication-method=socket --skip-test-db \
  > "$TMP/install.log" 2>&1
mariadbd --no-defaults --datadir="$TMP/data" --socket="$SOCK" --port="$PORT" \
  --bind-address=127.0.0.1 --pid-file="$TMP/mariadb.pid" --log-error="$TMP/mariadb.err" &
DB_PID=$!
for _ in $(seq 1 50); do
  [ -S "$SOCK" ] && mariadb --socket="$SOCK" -e "SELECT 1" >/dev/null 2>&1 && break
  sleep 0.2
done
check "the throwaway server is up" 'mariadb --socket="$SOCK" -e "SELECT 1" >/dev/null 2>&1'

admin() { mariadb --socket="$SOCK" --batch --skip-column-names "$@"; }

# Unrelated data on the same server must survive every rebuild.
admin -e "CREATE DATABASE other_site; CREATE TABLE other_site.keep (id INT);
  CREATE USER 'other_user'@'127.0.0.1' IDENTIFIED BY 'change-me';"

# Project copy pointed at the throwaway server.
mkdir -p "$TMP/p"
cp -R "$ROOT/scripts" "$ROOT/config" "$TMP/p/"
cp "$ROOT/.env.local.example" "$TMP/p/"
(cd "$TMP/p" && bash scripts/init-env.sh) >/dev/null 2>&1
sed -i '' "s/^DB_HOST=.*/DB_HOST=127.0.0.1:$PORT/" "$TMP/p/.env.local"
export MAS_DB_ADMIN_SOCKET="$SOCK"

# app_query SQL: connect as the site's database user over TCP, password from a 600 file.
app_query() {
  local pw
  pw=$(sed -n 's/^DB_PASSWORD=//p' "$TMP/p/.env.local")
  ( umask 077; printf '[client]\nuser=maison_aurelia\npassword=%s\nhost=127.0.0.1\nport=%s\n' "$pw" "$PORT" \
      > "$TMP/app.cnf" )
  mariadb --defaults-extra-file="$TMP/app.cnf" --protocol=tcp --batch --skip-column-names -e "$1"
}
rebuild() {
  (cd "$TMP/p" && printf '%s\n' "$1" | bash scripts/rebuild.sh --no-start) > "$TMP/rebuild.txt" 2>&1
}

echo "First rebuild creates the database and the user"
check "rebuild succeeds" 'rebuild maison_aurelia'
check "maison_aurelia exists" '[ "$(admin -e "SHOW DATABASES LIKE '"'"'maison_aurelia'"'"'")" = "maison_aurelia" ]'
check "the site user connects over TCP with the .env.local password" \
  'app_query "USE maison_aurelia; SELECT 1" >/dev/null'
check "the site user sees only its own database" \
  '[ "$(app_query "SHOW DATABASES" | grep -v -x information_schema)" = "maison_aurelia" ]'
check "the site user cannot read other_site" '! app_query "SELECT * FROM other_site.keep" >/dev/null 2>&1'

echo "Second rebuild wipes the site database only"
app_query "CREATE TABLE maison_aurelia.marker (id INT); INSERT INTO maison_aurelia.marker VALUES (1);"
check "a marker table exists before the rebuild" \
  '[ "$(app_query "SELECT COUNT(*) FROM maison_aurelia.marker")" = "1" ]'
check "a wrong answer aborts" '! rebuild "no"'
check "the marker survives an aborted rebuild" \
  '[ "$(app_query "SELECT COUNT(*) FROM maison_aurelia.marker")" = "1" ]'
check "rebuild succeeds again" 'rebuild maison_aurelia'
check "the marker table is gone" '! app_query "SELECT 1 FROM maison_aurelia.marker" >/dev/null 2>&1'
check "the site user still connects" 'app_query "USE maison_aurelia; SELECT 1" >/dev/null'
check "other_site survives" '[ "$(admin -e "SHOW TABLES FROM other_site")" = "keep" ]'
check "other_user survives" \
  '[ "$(admin -e "SELECT COUNT(*) FROM mysql.user WHERE User='"'"'other_user'"'"'")" = "1" ]'
check "rebuild printed no password" \
  '! grep -q "$(sed -n "s/^DB_PASSWORD=//p" "$TMP/p/.env.local")" "$TMP/rebuild.txt"'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
