#!/usr/bin/env bash
# Phase 1: the running local environment. Starts it with scripts/start.sh, then checks
# that the site answers and that no port is reachable from outside localhost.
# Database checks are read-only.
# Usage: bash tests/local-env.test.sh   (from any directory; needs .env.local)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
# check NAME CONDITION: CONDITION is a fixed string from this file, evaluated as a shell test.
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

SITE=http://127.0.0.1:8090

# localhost_answer_ok STATUS LOCATION: how http://localhost:8090/ may answer. Either 200 with no Location, or (once
# WordPress is installed, it sends every other host to its site address) a 301 whose single Location is exactly
# "$SITE/". Any other status, path, host, scheme or a second Location is refused.
localhost_answer_ok() {
  case "$1" in
    200) [ -z "$2" ] ;;
    301) [ "$2" = "$SITE/" ] ;;
    *) return 1 ;;
  esac
}
# localhost_fetch: sets LOCALHOST_STATUS and LOCALHOST_LOCATION (every raw Location header value, one per line,
# without the CR) for one request to http://localhost:8090/; redirects are not followed.
localhost_fetch() {
  LOCALHOST_STATUS=$(curl -s -o /dev/null -D "$TMP/localhost.headers" -w "%{http_code}" http://localhost:8090/) || return 1
  LOCALHOST_LOCATION=$(tr -d '\r' < "$TMP/localhost.headers" | sed -nE 's/^[Ll][Oo][Cc][Aa][Tt][Ii][Oo][Nn]:[[:space:]]*//p')
}
PROJECT_PORTS="8090 9090"
SHARED_PORTS="3306 1025 8025"

echo "Start"
check "start.sh succeeds" '(cd "$ROOT" && bash scripts/start.sh) > "$TMP/start.txt" 2>&1'
# The real passwords go into a 600 file for grep -f, never into command-line arguments.
( umask 077; sed -nE "s/^(DB|WP_ADMIN)_PASSWORD=//p" "$ROOT/.env.local" > "$TMP/secrets" )
check "start.sh prints no password" '! grep -qF -f "$TMP/secrets" "$TMP/start.txt"'
check "a second start.sh is harmless" '(cd "$ROOT" && bash scripts/start.sh) > "$TMP/start2.txt" 2>&1'
check "the second start says it is already running" 'grep -q "already running" "$TMP/start2.txt"'

echo "The site answers"
check "GET / returns 200" '[ "$(curl -s -o "$TMP/home.html" -w "%{http_code}" "$SITE/")" = "200" ]'
check "PHP runs (the page is not PHP source)" \
  'grep -q "Maison Aurelia Smile" "$TMP/home.html" && ! grep -q "<?php" "$TMP/home.html"'
# Before Phase 2 the Phase 1 placeholder reports the PHP version; once WordPress is installed
# (scripts/install.sh), the home page is WordPress in French.
if [ -e "$ROOT/public/wp-load.php" ]; then
  check "WordPress serves the home page in French" 'grep -q "<html lang=\"fr-FR\"" "$TMP/home.html"'
else
  check "the placeholder reports the PHP version" 'grep -q "PHP 8" "$TMP/home.html"'
fi
echo "localhost_answer_ok accepts only 200, or a 301 to exactly $SITE/"
check "200 without Location is accepted" 'localhost_answer_ok 200 ""'
check "301 to exactly $SITE/ is accepted" 'localhost_answer_ok 301 "$SITE/"'
check "200 that also carries a Location is refused" '! localhost_answer_ok 200 "$SITE/"'
check "301 to another path is refused" '! localhost_answer_ok 301 "$SITE/wp-admin/"'
check "301 without the trailing slash is refused" '! localhost_answer_ok 301 "$SITE"'
check "301 to another host is refused" '! localhost_answer_ok 301 "http://other.example.com/"'
check "301 to https is refused" '! localhost_answer_ok 301 "https://127.0.0.1:8090/"'
check "301 to localhost itself is refused" '! localhost_answer_ok 301 "http://localhost:8090/"'
check "301 with a relative Location is refused" '! localhost_answer_ok 301 "/"'
check "301 without a Location is refused" '! localhost_answer_ok 301 ""'
check "302 to exactly $SITE/ is refused" '! localhost_answer_ok 302 "$SITE/"'
check "308 to exactly $SITE/ is refused" '! localhost_answer_ok 308 "$SITE/"'
check "two Location headers are refused" '! localhost_answer_ok 301 "$SITE/
$SITE/"'
check "500 is refused" '! localhost_answer_ok 500 ""'
check "http://localhost:8090 answers 200, or 301 to exactly $SITE/" \
  'localhost_fetch && localhost_answer_ok "$LOCALHOST_STATUS" "$LOCALHOST_LOCATION"'

echo "Listening addresses"
# listeners PORT: the local addresses listening on PORT, one per line.
listeners() { lsof -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null | awk 'NR > 1 { print $9 }' | sort -u; }
for port in $PROJECT_PORTS $SHARED_PORTS; do
  check "port $port is listening" '[ -n "$(listeners "$port")" ]'
  check "port $port listens on loopback only" \
    '! listeners "$port" | grep -vqE "^(127\.0\.0\.1|\[::1\]):$port$"'
done

echo "Not reachable from the network"
LAN_IPS=$(ifconfig | awk '/inet / && $2 !~ /^127\./ { print $2 }')
if [ -z "$LAN_IPS" ]; then
  ok "no network address on this machine (nothing to probe)"
fi
for ip in $LAN_IPS; do
  for port in $PROJECT_PORTS $SHARED_PORTS; do
    check "$ip:$port refuses connections" '! nc -z -G 1 "$ip" "$port" >/dev/null 2>&1'
  done
done

echo "Database (read-only)"
PW=$(sed -n 's/^DB_PASSWORD=//p' "$ROOT/.env.local")
( umask 077; printf '[client]\nuser=maison_aurelia\npassword=%s\nhost=127.0.0.1\nport=3306\n' "$PW" > "$TMP/app.cnf" )
app_query() { mariadb --defaults-extra-file="$TMP/app.cnf" --protocol=tcp --batch --skip-column-names -e "$1"; }
check "the site user connects to maison_aurelia over TCP" 'app_query "USE maison_aurelia; SELECT 1" >/dev/null'
check "the site user sees only its own database" \
  '[ "$(app_query "SHOW DATABASES" | grep -v -x information_schema)" = "maison_aurelia" ]'
check "the site user has no global privileges" \
  '[ "$(app_query "SHOW GRANTS" | grep -c "ON \*\.\* TO" )" = "1" ] && app_query "SHOW GRANTS" | grep "ON \*\.\* TO" | grep -q "GRANT USAGE"'
check "the database uses utf8mb4" \
  '[ "$(app_query "SELECT DEFAULT_CHARACTER_SET_NAME FROM information_schema.SCHEMATA WHERE SCHEMA_NAME='"'"'maison_aurelia'"'"'")" = "utf8mb4" ]'

echo "Mailpit"
check "Mailpit SMTP greets on 127.0.0.1:1025" \
  'printf "QUIT\r\n" | nc -G 2 127.0.0.1 1025 | grep -q "^220"'
ui_code() { curl -s -o /dev/null -w '%{http_code}' --noproxy '*' --max-time 3 -H "Host: $1" http://127.0.0.1:8025/; }
check "Mailpit UI rejects a foreign Host header (DNS rebinding)" '[ "$(ui_code dns-rebinding.invalid)" = "403" ]'
check "Mailpit UI accepts Host 127.0.0.1:8025" '[ "$(ui_code 127.0.0.1:8025)" = "200" ]'
check "Mailpit UI accepts Host localhost:8025" '[ "$(ui_code localhost:8025)" = "200" ]'

echo "Secrets"
check ".env.local is readable by the owner only (600)" '[ "$(stat -f %Lp "$ROOT/.env.local")" = "600" ]'
check "no generated file in run/ contains a password" \
  '! grep -rqsF -f "$TMP/secrets" "$ROOT/run"'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
