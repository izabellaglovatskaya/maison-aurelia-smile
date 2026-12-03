#!/usr/bin/env bash
# Phase 1 checks that need no running services: .env.local loading and guards,
# .env.local generation, and the rebuild confirmation.
# A fake `mariadb` on PATH records every call, so no real database is touched.
# Usage: bash tests/env.test.sh   (from any directory)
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

# new_project: a throwaway copy of the scripts and the env template in $TMP/p.
new_project() {
  rm -rf "$TMP/p"
  mkdir -p "$TMP/p"
  cp -R "$ROOT/scripts" "$ROOT/config" "$TMP/p/"
  cp "$ROOT/.env.local.example" "$TMP/p/"
}

# A fake mariadb client: records its arguments and stdin, and answers nothing.
mkdir -p "$TMP/bin"
cat > "$TMP/bin/mariadb" <<'EOF'
#!/bin/sh
echo "ARGS: $*" >> "$FAKE_DB_LOG"
cat >> "$FAKE_DB_LOG"
EOF
chmod +x "$TMP/bin/mariadb"
export FAKE_DB_LOG="$TMP/db.log"

# A valid env file. The passwords are random and assembled at run time.
PW_DB=$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)
PW_WP=$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 24)
write_env() {
  cat > "$TMP/p/.env.local" <<EOF
# test env
SITE_URL=http://127.0.0.1:8090
SITE_TITLE="Maison Aurelia Smile"
WP_ADMIN_USER=aurelia-admin
WP_ADMIN_PASSWORD=$PW_WP
WP_ADMIN_EMAIL=admin@example.com
DB_NAME=maison_aurelia
DB_USER=maison_aurelia
DB_PASSWORD=$PW_DB
DB_HOST=127.0.0.1:3306
SMTP_HOST=127.0.0.1
SMTP_PORT=1025
BOOKING_TO_EMAIL=reception@example.com
EOF
}
# set_env KEY VALUE: replace one line of the test env file.
set_env() {
  awk -v k="$1" -v v="$2" 'index($0, k "=") == 1 { print k "=" v; next } { print }' \
    "$TMP/p/.env.local" > "$TMP/env.new" && mv "$TMP/env.new" "$TMP/p/.env.local"
}
# load: source the library in a subshell and load the test env file.
load() {
  (cd "$TMP/p" && bash -c '. scripts/lib/common.sh && mas_load_env && echo "LOADED $SITE_TITLE"') \
    > "$TMP/load.txt" 2>&1
}

echo "Loading .env.local"
new_project
check "a missing .env.local is refused" '! load'
check "the error says how to create it" 'grep -q "init-env.sh" "$TMP/load.txt"'

write_env
check "a valid .env.local loads" 'load'
check "quoted values are unquoted" 'grep -q "LOADED Maison Aurelia Smile" "$TMP/load.txt"'

for key in DB_PASSWORD WP_ADMIN_PASSWORD WP_ADMIN_USER SITE_URL; do
  write_env; set_env "$key" "change-me"
  check "change-me in $key is refused" '! load'
done
check "the error names the placeholder key" 'grep -q "SITE_URL" "$TMP/load.txt"'

write_env; set_env DB_NAME other_site
check "a database other than maison_aurelia is refused" '! load'
write_env; set_env DB_USER lili
check "a database user other than maison_aurelia is refused" '! load'
write_env; set_env DB_HOST 0.0.0.0:3306
check "a DB_HOST other than 127.0.0.1 is refused" '! load'
write_env; set_env DB_PASSWORD "short"
check "a short database password is refused" '! load'
write_env; set_env DB_PASSWORD "abc'defghijklmnopqrstuvwxyz0123"
check "a database password with quotes is refused" '! load'

write_env
echo 'SITE_TITLE=$(touch "'"$TMP"'/pwned")' >> "$TMP/p/.env.local"
load
check "values are never executed" '[ ! -e "$TMP/pwned" ]'

write_env
check "the loader prints no password" \
  'load && ! grep -qE "$PW_DB|$PW_WP" "$TMP/load.txt"'

echo "Accepted keys and pinned local values"
MARK=$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 20)
for key in WP_CLI_PHP WP_DEBUG SMTP_USER SMTP_PASSWORD SITE_ADMIN DB_ROOT_PASSWORD BOOKING_BCC; do
  write_env; echo "$key=$MARK" >> "$TMP/p/.env.local"
  check "an extra key $key is refused" '! load'
  check "the error names $key" 'grep -q "$key" "$TMP/load.txt"'
  check "the error for $key does not show the value" '! grep -q "$MARK" "$TMP/load.txt"'
done
write_env; echo "SITE_URL=http://127.0.0.1:8090" >> "$TMP/p/.env.local"
check "a duplicate SITE_URL is refused" '! load'
check "the duplicate error names SITE_URL" 'grep -q "SITE_URL" "$TMP/load.txt"'
write_env; echo "DB_PASSWORD=$MARK$MARK" >> "$TMP/p/.env.local"
check "a duplicate DB_PASSWORD is refused" '! load'
check "the duplicate error names DB_PASSWORD" 'grep -q "DB_PASSWORD" "$TMP/load.txt"'
check "the duplicate error does not show a value" '! grep -q "$MARK" "$TMP/load.txt"'
for v in http://localhost:8090 https://example.com http://127.0.0.1:8090/ http://127.0.0.1:8091 http://127.0.0.1:8090x; do
  write_env; set_env SITE_URL "$v"
  check "SITE_URL=$v is refused" '! load'
done
for v in smtp.example.com localhost 0.0.0.0 127.0.0.1x; do
  write_env; set_env SMTP_HOST "$v"
  check "SMTP_HOST=$v is refused" '! load'
done
for v in 25 587 1025x 11025; do
  write_env; set_env SMTP_PORT "$v"
  check "SMTP_PORT=$v is refused" '! load'
done
write_env
check "the pinned local values load" 'load'

new_project
EXAMPLE_KEYS=$(grep -oE '^[A-Z][A-Z0-9_]*=' "$TMP/p/.env.local.example" | tr -d '=' | sort | tr '\n' ' ')
LIB_KEYS=$(cd "$TMP/p" && bash -c '. scripts/lib/common.sh && printf "%s\n" $MAS_ENV_KEYS' | sort | tr '\n' ' ')
check "MAS_ENV_KEYS is not empty" '[ -n "$LIB_KEYS" ]'
check ".env.local.example lists exactly the keys in MAS_ENV_KEYS" '[ "$EXAMPLE_KEYS" = "$LIB_KEYS" ]'
cp "$TMP/p/.env.local.example" "$TMP/p/.env.local"
set_env DB_PASSWORD "$PW_DB"; set_env WP_ADMIN_PASSWORD "$PW_WP"; set_env WP_ADMIN_USER aurelia-admin
check ".env.local.example with placeholders filled in passes the loader" 'load'

echo "Mailpit UI Host header guard (fake curl)"
# A fake curl: the answer depends on the Host header and on FAKE_CURL_MODE.
#   guarded: foreign Host 403, normal 200    open: always 200
#   down: connection refused (exit 7, code 000)    blocked: always 403
# Like real curl, it honours http_proxy unless called with --noproxy '*': the request then goes to a
# fake proxy that answers 200 to everything (so a proxied guard would wrongly pass or fail).
cat > "$TMP/bin/curl" <<'EOF'
#!/bin/sh
foreign=0 noproxy=0 prev=""
for a in "$@"; do
  case "$a" in "Host: dns-rebinding.invalid") foreign=1 ;; esac
  [ "$prev" = "--noproxy" ] && [ "$a" = "*" ] && noproxy=1
  prev=$a
done
if [ -n "${http_proxy:-}" ] && [ "$noproxy" = 0 ]; then echo 200; exit 0; fi
case "${FAKE_CURL_MODE:-}" in
  guarded) if [ "$foreign" = 1 ]; then echo 403; else echo 200; fi ;;
  open) echo 200 ;;
  blocked) echo 403 ;;
  *) echo 000; exit 7 ;;
esac
EOF
chmod +x "$TMP/bin/curl"
guard() {
  (cd "$TMP/p" && FAKE_CURL_MODE="$1" PATH="$TMP/bin:$PATH" \
    bash -c '. scripts/lib/common.sh && mas_mailpit_ui_guarded') > "$TMP/guard.txt" 2>&1
}
guard_proxied() {
  (cd "$TMP/p" && FAKE_CURL_MODE="$1" PATH="$TMP/bin:$PATH" http_proxy=http://127.0.0.1:9 \
    bash -c '. scripts/lib/common.sh && mas_mailpit_ui_guarded') > "$TMP/guard.txt" 2>&1
}
check "a Mailpit that rejects a foreign Host is accepted" 'guard guarded'
check "the guard prints nothing on success" '[ ! -s "$TMP/guard.txt" ]'
check "a Mailpit that accepts a foreign Host is refused" '! guard open'
check "a Mailpit that is down is refused" '! guard down'
check "a Mailpit that answers 403 to everything is refused" '! guard blocked'
check "with http_proxy set, a guarded Mailpit is still accepted (no proxy used)" 'guard_proxied guarded'
check "local-env.test.sh asks Mailpit without a proxy" \
  'grep -q "^ui_code() { curl .*--noproxy .\*." "$ROOT/tests/local-env.test.sh"'
check "start.sh calls the Host header guard" 'grep -q "mas_mailpit_ui_guarded" "$ROOT/scripts/start.sh"'
check "start.sh points to README Shared services" \
  'grep -q "Shared services" "$ROOT/scripts/start.sh"'

echo "Creating .env.local (scripts/init-env.sh)"
new_project
(cd "$TMP/p" && bash scripts/init-env.sh) > "$TMP/init.txt" 2>&1
check "init-env.sh succeeds" '[ -f "$TMP/p/.env.local" ]'
check ".env.local is readable by the owner only (600)" \
  '[ "$(stat -f %Lp "$TMP/p/.env.local")" = "600" ]'
check "no change-me placeholder is left" '! grep -q "change-me" "$TMP/p/.env.local"'
GEN_DB=$(sed -n 's/^DB_PASSWORD=//p' "$TMP/p/.env.local")
GEN_WP=$(sed -n 's/^WP_ADMIN_PASSWORD=//p' "$TMP/p/.env.local")
check "the database password is 32 random letters and digits" \
  'printf "%s" "$GEN_DB" | grep -qE "^[A-Za-z0-9]{32}$"'
check "the admin password is at least 24 letters and digits" \
  'printf "%s" "$GEN_WP" | grep -qE "^[A-Za-z0-9]{24,}$"'
check "the two passwords differ" '[ "$GEN_DB" != "$GEN_WP" ]'
check "init-env.sh prints no password" \
  '! grep -qE "$GEN_DB|$GEN_WP" "$TMP/init.txt"'
check "the generated file passes the loader" \
  '(cd "$TMP/p" && bash -c ". scripts/lib/common.sh && mas_load_env") >/dev/null 2>&1'
cp "$TMP/p/.env.local" "$TMP/env.before"
check "a second run refuses to overwrite" \
  '! (cd "$TMP/p" && bash scripts/init-env.sh) >/dev/null 2>&1'
check "the existing file is unchanged" 'cmp -s "$TMP/p/.env.local" "$TMP/env.before"'
new_project
(cd "$TMP/p" && bash scripts/init-env.sh) >/dev/null 2>&1
check "each run generates a new database password" \
  '[ "$(sed -n "s/^DB_PASSWORD=//p" "$TMP/p/.env.local")" != "$GEN_DB" ]'

echo "Rebuild confirmation (fake mariadb, no real database)"
# rebuild ANSWER: run rebuild.sh with ANSWER on stdin and the fake mariadb first on PATH.
rebuild() {
  rm -f "$FAKE_DB_LOG"; touch "$FAKE_DB_LOG"
  (cd "$TMP/p" && printf '%s\n' "$1" | PATH="$TMP/bin:$PATH" bash scripts/rebuild.sh --no-start) \
    > "$TMP/rebuild.txt" 2>&1
}
new_project; write_env
mkdir -p "$TMP/p/public" "$TMP/p/run"
touch "$TMP/p/public/index.php" "$TMP/p/run/caddy.log"

check "an empty answer aborts" '! rebuild ""'
check "the prompt names the database" "grep -q \"'maison_aurelia'\" \"\$TMP/rebuild.txt\""
check "nothing was sent to the database" '[ ! -s "$FAKE_DB_LOG" ]'
check "public/ is kept after an abort" '[ -f "$TMP/p/public/index.php" ]'
check "a wrong answer aborts" '! rebuild "yes"'
check "nothing was sent to the database" '[ ! -s "$FAKE_DB_LOG" ]'
check "a near-miss answer aborts" '! rebuild "maison_aurelia_old"'
check "no input at all (EOF) aborts" \
  '! (cd "$TMP/p" && PATH="$TMP/bin:$PATH" bash scripts/rebuild.sh --no-start < /dev/null) >/dev/null 2>&1'

set_env DB_NAME other_site
check "rebuild refuses another database before asking" '! rebuild "other_site"'
check "nothing was sent to the database" '[ ! -s "$FAKE_DB_LOG" ]'

write_env
check "the exact database name confirms" 'rebuild "maison_aurelia"'
check "DROP DATABASE targets maison_aurelia" 'grep -q "DROP DATABASE IF EXISTS \`maison_aurelia\`" "$FAKE_DB_LOG"'
check "DROP USER targets maison_aurelia" "grep -q \"DROP USER IF EXISTS 'maison_aurelia'@'127.0.0.1'\" \"\$FAKE_DB_LOG\""
check "no other database or user is dropped" \
  '[ "$(grep -ciE "DROP (DATABASE|USER)" "$FAKE_DB_LOG")" = "2" ]'
check "the database is created again" 'grep -q "CREATE DATABASE IF NOT EXISTS \`maison_aurelia\`" "$FAKE_DB_LOG"'
check "the password never appears in mariadb arguments" \
  '! grep "^ARGS:" "$FAKE_DB_LOG" | grep -q "$PW_DB"'
check "rebuild prints no password" '! grep -q "$PW_DB" "$TMP/rebuild.txt"'
check "public/ is removed" '[ ! -e "$TMP/p/public" ]'
check "run/ is removed" '[ ! -e "$TMP/p/run" ]'
check ".env.local is kept" '[ -f "$TMP/p/.env.local" ]'

echo "Stale PID files (stop.sh never stops another program)"
new_project; write_env
mkdir -p "$TMP/p/run"
# Stand-ins for another project's services: same program names, different config paths.
bash -c 'exec -a "php-fpm: master process (/elsewhere/config/php-fpm.conf)" sleep 30' &
FOREIGN_FPM=$!
bash -c 'exec -a "caddy run --config /elsewhere/run/Caddyfile --adapter caddyfile" sleep 30' &
FOREIGN_CADDY=$!
sleep 0.3
echo "$FOREIGN_FPM" > "$TMP/p/run/php-fpm.pid"
echo "$FOREIGN_CADDY" > "$TMP/p/run/caddy.pid"
(cd "$TMP/p" && bash scripts/stop.sh) > "$TMP/stop.txt" 2>&1
check "another project's PHP-FPM is not stopped" 'kill -0 "$FOREIGN_FPM" 2>/dev/null'
check "another program in caddy.pid is not stopped" 'kill -0 "$FOREIGN_CADDY" 2>/dev/null'
check "the stale PID files are removed" \
  '[ ! -e "$TMP/p/run/php-fpm.pid" ] && [ ! -e "$TMP/p/run/caddy.pid" ]'
echo "not-a-pid" > "$TMP/p/run/php-fpm.pid"
check "a PID file with garbage is ignored" '(cd "$TMP/p" && bash scripts/stop.sh) >/dev/null 2>&1'
kill "$FOREIGN_FPM" "$FOREIGN_CADDY" 2>/dev/null
wait "$FOREIGN_FPM" "$FOREIGN_CADDY" 2>/dev/null

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
