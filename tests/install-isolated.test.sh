#!/usr/bin/env bash
# Phase 2: run the real scripts/install.sh against a throwaway project copy.
# Everything is separate from the working site (CLAUDE.md rule 9):
#   - its own MariaDB server (own data directory, socket and port 33308),
#   - its own Caddy on 127.0.0.1:8091 and PHP-FPM on 127.0.0.1:9091,
#   - its own .env.local (random passwords from init-env.sh), all in a temporary directory.
# Everything is stopped and deleted on exit. The working database on port 3306, the working site
# (public/, run/, ports 8090/9090) and the real .env.local are never touched or read.
# Shared on purpose: the Mailpit on 127.0.0.1:1025/8025 (the test mail has a unique subject and is
# deleted afterwards) and the download cache .cache/ of the real repository (git-ignored).
# Usage: bash tests/install-isolated.test.sh   (from any directory; the first run downloads WordPress,
# the plugins and the Python font tools, later runs use the cache)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0
START_TIME=$(date +%s)

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
# check NAME CONDITION: CONDITION is a fixed string from this file, evaluated as a shell test.
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }
# contains FILE TEXT: in-process fixed-string search, so TEXT is never an argument of another command.
contains() { local c; c=$(cat "$1" 2>/dev/null); [[ $c == *"$2"* ]]; }

DB_PORT=33308
SITE_PORT=8091
FPM_PORT=9091
ORIGIN="http://127.0.0.1:$SITE_PORT"
MAILPIT="http://127.0.0.1:8025"

TMP=$(mktemp -d -t mas-install)
SOCK="$TMP/mariadb.sock"
P="$TMP/p"
DB_PID=""
SAMPLER=""
MAIL_MARK="mas-test-$(LC_ALL=C tr -dc 'a-z0-9' < /dev/urandom | head -c 16)"

mail_delete() {
  curl -s -o /dev/null --noproxy '*' --max-time 5 -X DELETE -H "Host: 127.0.0.1:8025" \
    "$MAILPIT/api/v1/search?query=subject%3A%22$MAIL_MARK%22" 2>/dev/null
}
cleanup() {
  [ -d "$P" ] && chmod u+w "$P" 2>/dev/null  # the R105 read-only-folder case, if the test stopped inside it
  [ -n "$SAMPLER" ] && kill "$SAMPLER" 2>/dev/null
  mail_delete
  [ -f "$P/scripts/stop.sh" ] && bash "$P/scripts/stop.sh" >/dev/null 2>&1
  if [ -n "$DB_PID" ]; then
    kill "$DB_PID" 2>/dev/null
    wait "$DB_PID" 2>/dev/null
  fi
  rm -rf "$TMP"
}
trap cleanup EXIT

for port in "$DB_PORT" "$SITE_PORT" "$FPM_PORT"; do
  if lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1; then
    echo "Port $port is busy; cannot run the isolated install test." >&2
    exit 1
  fi
done

# The working site, before: names and modification times of what the test must never touch.
snap_real() {
  { find "$ROOT/public" "$ROOT/wp-content" "$ROOT/wp-config.php" "$ROOT/.env.local" -exec stat -f '%N %m %z' {} + 2>/dev/null
    ls -A "$ROOT/public" 2>/dev/null; } | sort | shasum | cut -d' ' -f1
}
REAL_BEFORE=$(snap_real)

echo "Throwaway MariaDB server on 127.0.0.1:$DB_PORT"
mariadb-install-db --no-defaults --datadir="$TMP/data" --auth-root-authentication-method=socket --skip-test-db \
  > "$TMP/install-db.log" 2>&1
mariadbd --no-defaults --datadir="$TMP/data" --socket="$SOCK" --port="$DB_PORT" \
  --bind-address=127.0.0.1 --pid-file="$TMP/mariadb.pid" --log-error="$TMP/mariadb.err" &
DB_PID=$!
for _ in $(seq 1 50); do
  [ -S "$SOCK" ] && mariadb --socket="$SOCK" -e "SELECT 1" >/dev/null 2>&1 && break
  sleep 0.2
done
check "the throwaway server is up" 'mariadb --socket="$SOCK" -e "SELECT 1" >/dev/null 2>&1'
export MAS_DB_ADMIN_SOCKET="$SOCK"

echo "Project copy"
mkdir -p "$P/wp-content/themes" "$ROOT/.cache/wp-cli"
cp -R "$ROOT/scripts" "$ROOT/config" "$P/"
cp "$ROOT/.env.local.example" "$P/"
# Only the tracked parts of wp-content, never what is installed in the real repository.
[ -d "$ROOT/wp-content/themes/maison-aurelia-child" ] \
  && cp -R "$ROOT/wp-content/themes/maison-aurelia-child" "$P/wp-content/themes/"
[ -d "$ROOT/wp-content/mu-plugins" ] && cp -R "$ROOT/wp-content/mu-plugins" "$P/wp-content/"
# The download cache is shared with the real repository (WordPress, plugins), so reruns are fast.
ln -s "$ROOT/.cache" "$P/.cache"
(cd "$P" && bash scripts/init-env.sh) >/dev/null 2>&1
sed -i '' -e "s/^DB_HOST=.*/DB_HOST=127.0.0.1:$DB_PORT/" -e "s#^SITE_URL=.*#SITE_URL=$ORIGIN#" "$P/.env.local"
# The library pins the real ports; only this throwaway copy is changed to the test ports.
sed -i '' -e "s/^MAS_SITE_PORT=8090\$/MAS_SITE_PORT=$SITE_PORT/" -e "s/^MAS_FPM_PORT=9090\$/MAS_FPM_PORT=$FPM_PORT/" \
  "$P/scripts/lib/common.sh"
check "the copy's library uses the test ports" \
  'grep -qx "MAS_SITE_PORT=$SITE_PORT" "$P/scripts/lib/common.sh" && grep -qx "MAS_FPM_PORT=$FPM_PORT" "$P/scripts/lib/common.sh"'
check "the copy has the child theme and the mu-plugins (tracked in the repository)" \
  '[ -f "$P/wp-content/themes/maison-aurelia-child/style.css" ] && [ -d "$P/wp-content/mu-plugins" ]'
check "the copy's .env.local points to the throwaway database" '[ "$(sed -n "s/^DB_HOST=//p" "$P/.env.local")" = "127.0.0.1:$DB_PORT" ]'
check "the copy's .env.local points to the test site URL" '[ "$(sed -n "s/^SITE_URL=//p" "$P/.env.local")" = "$ORIGIN" ]'

# Secrets of the copy in a 600 file, for grep -F -f (never passed as arguments).
# Phase 4b: the form key is a secret too (64 lowercase hex characters, generated by init-env.sh).
( umask 077; { sed -n 's/^DB_PASSWORD=//p' "$P/.env.local"; sed -n 's/^WP_ADMIN_PASSWORD=//p' "$P/.env.local"; sed -n 's/^FORM_HMAC_KEY=//p' "$P/.env.local"; } > "$TMP/secrets" )
check "the secrets file has mode 600 and three lines (database, admin, form key)" '[ "$(stat -f %Lp "$TMP/secrets")" = 600 ] && [ "$(wc -l < "$TMP/secrets" | tr -d " ")" = 3 ]'
check "the copy's .env.local has a FORM_HMAC_KEY of 64 lowercase hex characters (init-env.sh made it; checked without printing)" \
  '[ "$(grep -cE "^FORM_HMAC_KEY=[a-f0-9]{64}$" "$P/.env.local")" = 1 ] && [ "$(grep -cE "^[a-f0-9]{64}$" "$TMP/secrets")" = 1 ]'
no_secret_in() { ! grep -qF -f "$TMP/secrets" "$1" 2>/dev/null; }

ADMIN_USER=$(sed -n 's/^WP_ADMIN_USER=//p' "$P/.env.local")
ADMIN_EMAIL=$(sed -n 's/^WP_ADMIN_EMAIL=//p' "$P/.env.local")
SITE_TITLE=$(sed -n 's/^SITE_TITLE=//p' "$P/.env.local" | sed -e 's/^"//' -e 's/"$//')
# shellcheck disable=SC1091
[ -f "$P/config/versions.sh" ] && . "$P/config/versions.sh"

# wpx ARGS...: WP-CLI of the copy, through the project wrapper (the same code the scripts use).
wpx() { (cd "$P" && . scripts/lib/common.sh && mas_load_env && mas_wp "$@"); }
# opt NAME: an option value (stderr dropped: PHP notices are not the subject here).
opt() { wpx option get "$1" 2>/dev/null; }
# ev PHP: evaluate PHP code in WordPress of the copy, print its output (stderr dropped).
ev() { wpx eval "$1" 2>/dev/null; }
pinned_ok() { local v; for v in MAS_WP_VERSION MAS_HELLO_VERSION MAS_ELEMENTOR_VERSION MAS_CF7_VERSION MAS_POLYLANG_VERSION MAS_RANKMATH_VERSION; do printf '%s' "${!v:-}" | grep -qE '^[0-9]+(\.[0-9]+)+$' || return 1; done; }
# PHP queries (PHP code in single quotes, PHP strings in double quotes).
pll_slugs()   { ev 'echo implode( ",", pll_languages_list( array( "fields" => "slug" ) ) );'; }
pll_locales() { ev 'echo implode( ",", pll_languages_list( array( "fields" => "locale" ) ) );'; }
pll_opt()     { ev 'echo (string) ( get_option( "polylang" )["'"$1"'"] ?? "" );'; }
el_tracking() { ev 'echo \Elementor\Tracker::is_allow_track() ? "on" : "off";'; }
el_gfonts()   { ev 'echo \Elementor\Fonts::is_google_fonts_enabled() ? "on" : "off";'; }
const_flags() { ev 'echo DISALLOW_FILE_EDIT ? 1 : 0, AUTOMATIC_UPDATER_DISABLED ? 1 : 0;'; }
smtp_const()  { ev 'echo MAS_SMTP_HOST, ":", MAS_SMTP_PORT;'; }
block_of()    { ev 'echo ( new WP_Http() )->block_request( "'"$1"'" ) ? "blocked" : "open";'; }
cli_block()   { ev 'echo defined( "WP_HTTP_BLOCK_EXTERNAL" ) && WP_HTTP_BLOCK_EXTERNAL ? "on" : "off";'; }
smtp_hook()   { ev 'echo false !== has_action( "phpmailer_init" ) ? "mail" : "nomail";'; }
hints() { ev 'echo implode( ",", apply_filters( "wp_resource_hints", array( '"$1"' ), "dns-prefetch" ) );'; }
src_filter()  { ev 'echo var_export( apply_filters( "'"$1"'", "'"$2"'", "handle" ), true );'; }
rm_connected() { ev 'echo \RankMath\Helper::is_site_connected() ? "yes" : "no";'; }
# admin_pw_ok: WordPress itself compares the password of .env.local with the stored hash; only yes/no is printed.
admin_pw_ok() {
  (cd "$P" && . scripts/lib/common.sh && mas_load_env \
    && printf '%s\n' "$WP_ADMIN_PASSWORD" | mas_wp eval '$u = get_user_by( "login", "'"$ADMIN_USER"'" ); echo wp_check_password( trim( fgets( STDIN ) ), $u->user_pass, $u->ID ) ? "yes" : "no";' 2>/dev/null)
}
http_code() { curl -s -o /dev/null -w '%{http_code}' --noproxy '*' --max-time 15 "$@"; }
http_get() { local out=$1; shift; curl -s -o "$out" -w '%{http_code}' --noproxy '*' --max-time 30 "$@"; }

echo "Install before the services run"
# Nothing listens on the test ports yet: install.sh must refuse and change nothing.
(cd "$P" && bash scripts/install.sh) > "$TMP/install-early.txt" 2>&1
RC_EARLY=$?
check "install.sh refuses while the site does not answer (and the script exists)" '[ "$RC_EARLY" != 0 ] && [ -f "$P/scripts/install.sh" ]'
check "the refusal tells to run start.sh" 'contains "$TMP/install-early.txt" "start.sh"'
check "install.sh changed nothing: no WordPress, no wp-config.php" \
  '[ ! -e "$P/wp-config.php" ] && [ ! -e "$P/public/wp-includes" ]'

echo "Start the services (placeholder page, before WordPress)"
# The templates must take the ports from variables, otherwise Caddy and PHP-FPM would try the real ports.
SERVICES=1
if ! grep -q 'MAS_SITE_PORT' "$P/config/Caddyfile.tpl" || ! grep -q 'MAS_FPM_PORT' "$P/config/php-fpm.conf.tpl"; then
  SERVICES=0
  echo "  ABORT services are not started: the templates still contain fixed ports (the real site uses them)"
fi
check "the Caddyfile template takes both ports from variables" 'grep -q "MAS_SITE_PORT" "$P/config/Caddyfile.tpl" && grep -q "MAS_FPM_PORT" "$P/config/Caddyfile.tpl"'
check "the PHP-FPM template takes its port from a variable" 'grep -q "MAS_FPM_PORT" "$P/config/php-fpm.conf.tpl"'
if [ "$SERVICES" = 1 ]; then
  (cd "$P" && bash scripts/start.sh) > "$TMP/start.txt" 2>&1
  RC_START=$?
else
  RC_START=1; : > "$TMP/start.txt"
fi
check "start.sh succeeds in the copy" '[ "$RC_START" = 0 ]'
check "Caddy listens on $SITE_PORT and PHP-FPM on $FPM_PORT" \
  'lsof -nP -iTCP:$SITE_PORT -sTCP:LISTEN >/dev/null 2>&1 && lsof -nP -iTCP:$FPM_PORT -sTCP:LISTEN >/dev/null 2>&1'
check "the placeholder page is served before WordPress" 'curl -s --noproxy "*" --max-time 10 "$ORIGIN/" | grep -q "local environment"'
check "the placeholder is public/index.php before the install" 'cmp -s "$P/config/placeholder/index.php" "$P/public/index.php"'

echo "Install refuses while Caddy runs a config without the /wp-content/ rules (old config)"
# The old template, as before Phase 2: no /wp-content/ route. A running Caddy keeps the config it started with.
cp "$P/config/Caddyfile.tpl" "$TMP/Caddyfile.tpl.new"
cat > "$P/config/Caddyfile.tpl" <<'TPL'
{
	admin off
	auto_https off
	persist_config off
}

http://127.0.0.1:${MAS_SITE_PORT}, http://localhost:${MAS_SITE_PORT} {
	bind 127.0.0.1
	root * "${MAS_ROOT}/public"
	encode zstd gzip
	php_fastcgi 127.0.0.1:${MAS_FPM_PORT}
	file_server
}
TPL
if [ "$SERVICES" = 1 ]; then
  (cd "$P" && bash scripts/stop.sh && bash scripts/start.sh) > "$TMP/restart-old.txt" 2>&1
fi
check "with the old config /wp-content/ does not answer 403" '[ "$(http_code "$ORIGIN/wp-content/")" != 403 ]'
db_tables() { printf '%s\n' "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='maison_aurelia';" | mariadb --socket="$SOCK" --batch --skip-column-names; }
PUB_BEFORE=$(ls -A "$P/public" 2>/dev/null | sort | shasum)
(cd "$P" && bash scripts/install.sh) > "$TMP/install-old.txt" 2>&1
RC_OLD=$?
check "install.sh refuses (non-zero status)" '[ "$RC_OLD" != 0 ] && [ -f "$P/scripts/install.sh" ]'
check "it tells to run stop.sh and start.sh" 'contains "$TMP/install-old.txt" "stop.sh" && contains "$TMP/install-old.txt" "start.sh"'
check "nothing changed: no wp-config.php, no tables, public/ as before" \
  '[ ! -e "$P/wp-config.php" ] && [ "$(db_tables)" = 0 ] && [ "$(ls -A "$P/public" 2>/dev/null | sort | shasum)" = "$PUB_BEFORE" ]'
cp "$TMP/Caddyfile.tpl.new" "$P/config/Caddyfile.tpl"
if [ "$SERVICES" = 1 ]; then
  (cd "$P" && bash scripts/stop.sh && bash scripts/start.sh) > "$TMP/restart-new.txt" 2>&1
fi
check "with the new config /wp-content/ answers 403" '[ "$(http_code "$ORIGIN/wp-content/")" = 403 ]'

echo "Install refuses without FORM_HMAC_KEY (Phase 4b)"
# An older .env.local has no key: install.sh must stop before any change and point to init-env.sh --add-missing.
cp -p "$P/.env.local" "$TMP/env.with-key"
grep -v '^FORM_HMAC_KEY=' "$TMP/env.with-key" > "$P/.env.local"; chmod 600 "$P/.env.local"
PUB_BEFORE=$(ls -A "$P/public" 2>/dev/null | sort | shasum)
(cd "$P" && bash scripts/install.sh) > "$TMP/install-nokey.txt" 2>&1
RC_NOKEY=$?
check "install.sh refuses an .env.local without FORM_HMAC_KEY (non-zero status)" '[ "$RC_NOKEY" != 0 ] && [ -f "$P/scripts/install.sh" ]'
check "the refusal names FORM_HMAC_KEY and points to init-env.sh --add-missing" \
  'contains "$TMP/install-nokey.txt" "FORM_HMAC_KEY" && contains "$TMP/install-nokey.txt" "init-env.sh --add-missing"'
check "nothing changed: no wp-config.php, no tables, public/ as before" \
  '[ ! -e "$P/wp-config.php" ] && [ "$(db_tables)" = 0 ] && [ "$(ls -A "$P/public" 2>/dev/null | sort | shasum)" = "$PUB_BEFORE" ]'
check "the refusal shows no secret" 'no_secret_in "$TMP/install-nokey.txt"'
# The same with a key of the wrong format (the loader refuses it): nothing changes either.
sed -e 's/^FORM_HMAC_KEY=.*/FORM_HMAC_KEY=NOT-A-HEX-KEY/' "$TMP/env.with-key" > "$P/.env.local"; chmod 600 "$P/.env.local"
(cd "$P" && bash scripts/install.sh) > "$TMP/install-badkey.txt" 2>&1
RC_BADKEY=$?
check "install.sh refuses a FORM_HMAC_KEY of the wrong format and changes nothing" \
  '[ "$RC_BADKEY" != 0 ] && [ ! -e "$P/wp-config.php" ] && [ "$(db_tables)" = 0 ] && contains "$TMP/install-badkey.txt" "FORM_HMAC_KEY"'
cp -p "$TMP/env.with-key" "$P/.env.local"
check "the copy's .env.local is back as it was" '[ "$(grep -cE "^FORM_HMAC_KEY=[a-f0-9]{64}$" "$P/.env.local")" = 1 ] && [ "$(stat -f %Lp "$P/.env.local")" = 600 ]'

echo "Install"
# A background sampler looks at the process list while the install runs: a password in the arguments of
# any process would show up there. It records only whether a leak was seen, never the text.
: > "$TMP/ps-leak.txt"
( while :; do ps -axww -o command= 2>/dev/null | grep -qF -f "$TMP/secrets" && echo leak >> "$TMP/ps-leak.txt"; sleep 0.05; done ) &
SAMPLER=$!
(cd "$P" && bash scripts/install.sh) > "$TMP/install.txt" 2>&1
RC_INSTALL=$?
kill "$SAMPLER" 2>/dev/null; wait "$SAMPLER" 2>/dev/null; SAMPLER=""
check "install.sh succeeds" '[ "$RC_INSTALL" = 0 ]'
if [ "$RC_INSTALL" != 0 ]; then echo "  (last lines of the install output)"; tail -n 15 "$TMP/install.txt" | sed 's/^/    | /'; fi
check "the install output shows no password" 'no_secret_in "$TMP/install.txt"'
check "no process had a password in its arguments while the install ran" '[ ! -s "$TMP/ps-leak.txt" ]'
check "the output of start.sh and the service logs show no password" \
  'no_secret_in "$TMP/start.txt" && ( for f in "$P"/run/*.log; do no_secret_in "$f" || exit 1; done )'

echo "wp-config.php"
check "wp-config.php is at the root of the copy" '[ -f "$P/wp-config.php" ]'
check "wp-config.php has mode 600" '[ "$(stat -f %Lp "$P/wp-config.php" 2>/dev/null)" = 600 ]'
check "there is no wp-config.php in public/" '[ ! -e "$P/public/wp-config.php" ]'
check "install.sh creates it under umask 077" 'grep -q "umask 077" "$ROOT/scripts/install.sh"'
check "install.sh passes the passwords with --prompt, never as options" \
  'grep -q -- "--prompt=dbpass" "$ROOT/scripts/install.sh" && grep -q -- "--prompt=admin_password" "$ROOT/scripts/install.sh" && ! grep -qE -- "--(dbpass|admin_password|user_pass|password)=" "$ROOT/scripts/install.sh"'
check "install.sh calls WP-CLI only through mas_wp" \
  '[ -f "$ROOT/scripts/install.sh" ] && ! grep -vE "^[[:space:]]*#" "$ROOT/scripts/install.sh" | grep -qE "(^|[|;&( ])(wp|/opt/homebrew/bin/wp) (core|config|plugin|theme|option|eval|db|language|rewrite|post|comment)"'
check "install.sh never uses eval" '[ -f "$ROOT/scripts/install.sh" ] && ! grep -vE "^[[:space:]]*#" "$ROOT/scripts/install.sh" | grep -qE "(^|[^a-z_-])eval( |$)"'
check "DB_HOST in wp-config.php is the throwaway server" '[ "$(wpx config get DB_HOST 2>/dev/null)" = "127.0.0.1:$DB_PORT" ]'
check "wp-config.php never mentions port 3306" '! grep -q "3306" "$P/wp-config.php" && ! grep -q "3306" "$P/.env.local" && ! grep -q "3306" "$TMP/install.txt"'
check "WP_HOME and WP_SITEURL are the site URL" '[ "$(wpx config get WP_HOME 2>/dev/null)" = "$ORIGIN" ] && [ "$(wpx config get WP_SITEURL 2>/dev/null)" = "$ORIGIN" ]'
check "WP_CONTENT_URL is the site URL plus /wp-content" '[ "$(wpx config get WP_CONTENT_URL 2>/dev/null)" = "$ORIGIN/wp-content" ]'
check "WP_CONTENT_DIR is the wp-content/ of the project" \
  '[ "$(cd "$(wpx config get WP_CONTENT_DIR 2>/dev/null)" && pwd -P)" = "$(cd "$P/wp-content" && pwd -P)" ]'
check "WP_ENVIRONMENT_TYPE is local" '[ "$(wpx config get WP_ENVIRONMENT_TYPE 2>/dev/null)" = local ]'
check "DISALLOW_FILE_EDIT and AUTOMATIC_UPDATER_DISABLED are true" \
  '[ "$(const_flags)" = 11 ]'
# Phase 3b-3 (D): the only cookie any public page set was Polylang's pll_language; the constant PLL_COOKIE false removes it.
# wp-config.php holds secrets: only grep -q, never print it.
check "install.sh adds the constant PLL_COOKIE as raw false (set_const PLL_COOKIE false raw)" \
  'grep -qE "^[[:space:]]*set_const PLL_COOKIE false raw[[:space:]]*(#.*)?$" "$ROOT/scripts/install.sh"'
check "the generated wp-config.php defines PLL_COOKIE as the boolean false (not the string)" \
  'grep -qE "^define\( *.PLL_COOKIE., *false *\);" "$P/wp-config.php"'
check "WordPress sees PLL_COOKIE as false" '[ "$(ev "echo defined( \"PLL_COOKIE\" ) && false === PLL_COOKIE ? \"off\" : \"on\";")" = off ]'
check "the mail host and port constants are the pinned Mailpit values" \
  '[ "$(smtp_const)" = "127.0.0.1:1025" ]'
check "WP_HTTP_BLOCK_EXTERNAL is on under WP-CLI too" '[ "$(cli_block)" = on ]'
check "under WP-CLI an arbitrary host (example.com) is blocked" '[ "$(block_of https://example.com/x)" = blocked ]'
check "under WP-CLI wp_remote_get to example.com returns an error without a request" '[ "$(ev "echo is_wp_error( wp_remote_get( \"https://example.com/x\" ) ) ? \"error\" : \"sent\";")" = error ]'
for h in api.wordpress.org downloads.wordpress.org translate.wordpress.org; do
  check "under WP-CLI $h is allowed" '[ "$(block_of "https://$h/x")" = open ]'
done
check "under WP-CLI other wordpress.org hosts and look-alikes are blocked" \
  '[ "$(block_of https://wordpress.org/x)" = blocked ] && [ "$(block_of https://evil-wordpress.org/x)" = blocked ] && [ "$(block_of https://api.wordpress.org.evil.example/x)" = blocked ] && [ "$(block_of https://downloads.elementor.com/x)" = blocked ]'
check "under WP-CLI exactly three hosts are accessible" '[ "$(ev "echo WP_ACCESSIBLE_HOSTS;")" = "api.wordpress.org,downloads.wordpress.org,translate.wordpress.org" ]'

echo "Form key (Phase 4b): MAS_FORM_HMAC_KEY in wp-config.php"
# The key is never an argument and never printed: it reaches WP-CLI on standard input (read by the PHP helper
# scripts/wp/set-form-key.php; WP-CLI's --prompt cannot fill the value of `wp config set`) and is
# compared inside PHP, which prints only yes/no. Static checks first.
no_key_on_cmdline() { ! grep -vE '^[[:space:]]*#' "$1" | grep 'config set' | grep -qE '[$][{]?FORM_HMAC_KEY'; }
check "install.sh writes the constant through stdin (the helper scripts/wp/set-form-key.php) and names MAS_FORM_HMAC_KEY" \
  'grep -q "scripts/wp/set-form-key.php" "$ROOT/scripts/install.sh" && grep -q "MAS_FORM_HMAC_KEY" "$ROOT/scripts/install.sh" && grep -q "fgets( STDIN )" "$ROOT/scripts/wp/set-form-key.php"'
check "install.sh refuses a missing key itself (FORM_HMAC_KEY is optional in the loader) and points to --add-missing" \
  'grep -vE "^[[:space:]]*#" "$ROOT/scripts/install.sh" | grep -q "FORM_HMAC_KEY" && grep -q -- "--add-missing" "$ROOT/scripts/install.sh"'
check "set-form-key.sh exists, uses the stdin helper and mas_wp, never eval" \
  '[ -f "$ROOT/scripts/set-form-key.sh" ] && grep -q "scripts/wp/set-form-key.php" "$ROOT/scripts/set-form-key.sh" && grep -q "mas_wp" "$ROOT/scripts/set-form-key.sh" && ! grep -vE "^[[:space:]]*#" "$ROOT/scripts/set-form-key.sh" | grep -qE "(^|[^a-z_-])eval( |$)"'
for f in install.sh set-form-key.sh; do
  check "$f never puts the key on a command line (no config set line uses the key variable)" \
    '[ -f "$ROOT/scripts/$f" ] && no_key_on_cmdline "$ROOT/scripts/$f"'
done
# key_ok: the wp-config constant against .env.local, compared inside PHP; only yes/no is printed.
key_ok() {
  (cd "$P" && . scripts/lib/common.sh && mas_load_env \
    && printf '%s\n' "$FORM_HMAC_KEY" | mas_wp eval 'echo defined( "MAS_FORM_HMAC_KEY" ) && is_string( MAS_FORM_HMAC_KEY ) && hash_equals( MAS_FORM_HMAC_KEY, trim( (string) fgets( STDIN ) ) ) ? "yes" : "no";' 2>/dev/null)
}
define_count() { grep -cE "^define\( *.MAS_FORM_HMAC_KEY.," "$P/wp-config.php"; }
check "the constant MAS_FORM_HMAC_KEY in the copy's wp-config.php equals FORM_HMAC_KEY of .env.local (checked in PHP, only yes/no shown)" '[ "$(key_ok)" = yes ]'
check "wp-config.php defines it exactly once, with mode 600" \
  '[ "$(define_count)" = 1 ] && [ "$(stat -f %Lp "$P/wp-config.php")" = 600 ]'
check "the key is in no tracked part of the copy (scripts, config, theme, mu-plugins, example file)" \
  '! grep -rlF -f "$TMP/secrets" "$P/scripts" "$P/config" "$P/wp-content/themes" "$P/wp-content/mu-plugins" "$P/.env.local.example" 2>/dev/null | grep -q .'
# set-form-key.sh on an installed site: sets, updates, idempotent. A sampler watches the process list.
run_setkey() {
  : > "$TMP/ps-leak.txt"
  ( while :; do ps -axww -o command= 2>/dev/null | grep -qF -f "$TMP/secrets" && echo leak >> "$TMP/ps-leak.txt"; sleep 0.05; done ) &
  SAMPLER=$!
  (cd "$P" && bash scripts/set-form-key.sh) > "$TMP/setkey.txt" 2>&1
  RC_SETKEY=$?
  kill "$SAMPLER" 2>/dev/null; wait "$SAMPLER" 2>/dev/null; SAMPLER=""
}
# R105: set-form-key.sh never rewrites wp-config.php in place. When the file changes, it first keeps a backup copy of the old
# file in backups/ (mode 600, folder 700; git-ignored, outside the web root public/), then writes the new file to a temporary
# file next to it and renames it over wp-config.php (atomic: a new inode). Nothing changes when no backup can be made.
backup_count() { find "$P/backups" -maxdepth 1 -type f -name 'wp-config.php.*' 2>/dev/null | grep -c .; }
newest_backup() { ls -t "$P/backups"/wp-config.php.* 2>/dev/null | head -n 1; }
# The copy root's entries other than backups/: any file left next to wp-config.php changes this list, whatever its name.
root_list() { ls -A "$P" | grep -vx backups; }
stray_tmp() { root_list | diff -q - "$TMP/root-list-pre.txt" >/dev/null 2>&1 && echo 0 || echo 1; }
cfg_inode() { stat -f %i "$P/wp-config.php"; }
# backup_checks LABEL: the checks after a run that changed wp-config.php (CFG_PRE, INODE_PRE, BK_PRE set before the run).
backup_checks() {
  check "R105 ($1): wp-config.php was replaced by a rename (new inode), not rewritten in place" '[ -n "$INODE_PRE" ] && [ "$(cfg_inode)" != "$INODE_PRE" ]'
  check "R105 ($1): exactly one new backup in backups/, mode 600, folder mode 700, byte-identical to wp-config.php before the run" \
    '[ "$(backup_count)" = $(( BK_PRE + 1 )) ] && [ "$(stat -f %Lp "$(newest_backup)")" = 600 ] && [ "$(stat -f %Lp "$P/backups")" = 700 ] && [ "$(shasum < "$(newest_backup)")" = "$CFG_PRE" ]'
  check "R105 ($1): the output names the backup file (its path only) and no temporary file is left next to wp-config.php" \
    'contains "$TMP/setkey.txt" "backups/wp-config.php." && [ "$(stray_tmp)" = 0 ]'
}
before_run() { CFG_PRE=$(shasum < "$P/wp-config.php"); INODE_PRE=$(cfg_inode); BK_PRE=$(backup_count); root_list > "$TMP/root-list-pre.txt"; }
check "R105: the backups/ folder is git-ignored and outside the web root (Caddy serves public/ only)" \
  'grep -qx "/backups/" "$ROOT/.gitignore" && grep -qE "^[[:space:]]*root \* \"[$][{]MAS_ROOT[}]/public\"" "$ROOT/config/Caddyfile.tpl"'
check "R105: the helper renames a temporary file over wp-config.php (static; the inode checks below are the real proof)" \
  'grep -q "rename(" "$ROOT/scripts/wp/set-form-key.php"'
wpx config delete MAS_FORM_HMAC_KEY --type=constant >/dev/null 2>&1
check "(setup) the constant was removed from the copy's wp-config.php" '[ "$(define_count)" = 0 ] && [ "$(key_ok)" != yes ]'
before_run
run_setkey
check "set-form-key.sh succeeds when the constant is missing" '[ "$RC_SETKEY" = 0 ]'
check "...and sets it to the key of .env.local, once" '[ "$(key_ok)" = yes ] && [ "$(define_count)" = 1 ]'
check "...wp-config.php keeps mode 600" '[ "$(stat -f %Lp "$P/wp-config.php")" = 600 ]'
check "...it prints no secret and no process had one in its arguments" 'no_secret_in "$TMP/setkey.txt" && [ ! -s "$TMP/ps-leak.txt" ]'
backup_checks "constant added"
wpx config set MAS_FORM_HMAC_KEY "$(printf 'ab%.0s' $(seq 1 32))" --type=constant >/dev/null 2>&1
check "(setup) the constant now holds another value" '[ "$(define_count)" = 1 ] && [ "$(key_ok)" = no ]'
before_run
run_setkey
check "set-form-key.sh updates a different value to the key of .env.local, still one define, mode 600" \
  '[ "$RC_SETKEY" = 0 ] && [ "$(key_ok)" = yes ] && [ "$(define_count)" = 1 ] && [ "$(stat -f %Lp "$P/wp-config.php")" = 600 ]'
check "...it prints no secret and no process had one in its arguments" 'no_secret_in "$TMP/setkey.txt" && [ ! -s "$TMP/ps-leak.txt" ]'
backup_checks "value changed"
CFG_BEFORE=$(shasum < "$P/wp-config.php")
before_run
run_setkey
check "a second run succeeds and leaves wp-config.php byte-identical (idempotent)" \
  '[ "$RC_SETKEY" = 0 ] && [ "$(shasum < "$P/wp-config.php")" = "$CFG_BEFORE" ] && [ "$(define_count)" = 1 ] && [ "$(key_ok)" = yes ]'
check "R105: ...the unchanged file is not touched (same inode), no backup is made and no temporary file is left" \
  '[ "$(cfg_inode)" = "$INODE_PRE" ] && [ "$(backup_count)" = "$BK_PRE" ] && [ "$(stray_tmp)" = 0 ]'
# R105 failures: no backup possible (backups is a file), the folder is read-only, wp-config.php is a symbolic link.
# Each time wp-config.php must stay exactly as it was and no temporary file may be left.
wpx config set MAS_FORM_HMAC_KEY "$(printf 'cd%.0s' $(seq 1 32))" --type=constant >/dev/null 2>&1
mv "$P/backups" "$TMP/backups.saved" && : > "$P/backups"
before_run
run_setkey
check "R105: when no backup can be made (backups is a file), set-form-key.sh fails, says so, and changes nothing" \
  '[ "$RC_SETKEY" != 0 ] && contains "$TMP/setkey.txt" "backup" && [ "$(shasum < "$P/wp-config.php")" = "$CFG_PRE" ] && [ "$(cfg_inode)" = "$INODE_PRE" ] && [ "$(stray_tmp)" = 0 ] && [ "$(key_ok)" = no ]'
check "R105: ...it prints no secret" 'no_secret_in "$TMP/setkey.txt" && [ ! -s "$TMP/ps-leak.txt" ]'
rm -f "$P/backups" && mv "$TMP/backups.saved" "$P/backups"
# R105 (security review): a backups/ that is a symbolic link (here to a folder outside the copy) is refused too, and
# nothing is written through it.
mv "$P/backups" "$TMP/backups.saved" && mkdir -p "$TMP/elsewhere" && ln -s "$TMP/elsewhere" "$P/backups"
before_run
run_setkey
check "R105: when backups is a symbolic link, set-form-key.sh fails, says so, writes nothing through it, and changes nothing" \
  '[ "$RC_SETKEY" != 0 ] && contains "$TMP/setkey.txt" "backup" && [ -z "$(ls -A "$TMP/elsewhere")" ] && [ "$(shasum < "$P/wp-config.php")" = "$CFG_PRE" ] && [ "$(cfg_inode)" = "$INODE_PRE" ] && [ "$(stray_tmp)" = 0 ]'
rm -f "$P/backups" && rm -rf "$TMP/elsewhere" && mv "$TMP/backups.saved" "$P/backups"
check "R105 (security review): the helper sets umask 077 itself, so the temporary file and the backup are never readable by others, whoever calls it" \
  'grep -qE "umask\( *0077 *\)" "$ROOT/scripts/wp/set-form-key.php"'
P_MODE=$(stat -f %Lp "$P")
chmod 555 "$P"
before_run
run_setkey
chmod "$P_MODE" "$P"
check "R105: when no temporary file can be made next to wp-config.php (read-only folder), it fails, says so, and changes nothing" \
  '[ "$RC_SETKEY" != 0 ] && contains "$TMP/setkey.txt" "temporary" && [ "$(shasum < "$P/wp-config.php")" = "$CFG_PRE" ] && [ "$(cfg_inode)" = "$INODE_PRE" ] && [ "$(stray_tmp)" = 0 ] && [ "$(backup_count)" = "$BK_PRE" ]'
check "R105: ...the folder has its mode back and the output shows no secret" '[ "$(stat -f %Lp "$P")" = "$P_MODE" ] && no_secret_in "$TMP/setkey.txt"'
mkdir -p "$TMP/linktest" && cp -p "$P/wp-config.php" "$TMP/linktest/real.php" && ln -s real.php "$TMP/linktest/wp-config.php"
LINK_SUM=$(shasum < "$TMP/linktest/real.php"); BK_PRE=$(backup_count)
(cd "$P" && . scripts/lib/common.sh && mas_load_env && printf '%s\n' "$FORM_HMAC_KEY" \
  | mas_wp eval-file "$P/scripts/wp/set-form-key.php" "$TMP/linktest/wp-config.php" --skip-wordpress) > "$TMP/setkey-link.txt" 2>&1
RC_LINK=$?
check "R105: the helper refuses a wp-config.php that is a symbolic link; the link and its target stay as they were" \
  '[ "$RC_LINK" != 0 ] && [ -L "$TMP/linktest/wp-config.php" ] && [ "$(shasum < "$TMP/linktest/real.php")" = "$LINK_SUM" ] && no_secret_in "$TMP/setkey-link.txt"'
check "R105: ...and leaves no temporary file next to the link and makes no backup" \
  '[ "$(ls -A "$TMP/linktest" | grep -c .)" = 2 ] && [ "$(backup_count)" = "$BK_PRE" ]'
rm -rf "$TMP/linktest"
before_run
run_setkey
check "R105: a normal run afterwards sets the key again (one define, mode 600, one more backup)" \
  '[ "$RC_SETKEY" = 0 ] && [ "$(key_ok)" = yes ] && [ "$(define_count)" = 1 ] && [ "$(stat -f %Lp "$P/wp-config.php")" = 600 ] && [ "$(backup_count)" = $(( BK_PRE + 1 )) ]'
check "R105: the README says set-form-key.sh keeps a backup of wp-config.php in backups/ (mode 600) and replaces the file atomically" \
  'grep -qE "backups/" "$ROOT/README.md" && grep -qiE "atomic" "$ROOT/README.md" && grep -q "set-form-key.sh" "$ROOT/README.md"'
CFG_BEFORE=$(shasum < "$P/wp-config.php")
# Refusal without FORM_HMAC_KEY: wp-config.php stays as it is.
cp -p "$P/.env.local" "$TMP/env.with-key"
grep -v '^FORM_HMAC_KEY=' "$TMP/env.with-key" > "$P/.env.local"; chmod 600 "$P/.env.local"
(cd "$P" && bash scripts/set-form-key.sh) > "$TMP/setkey-nokey.txt" 2>&1
RC_SETKEY_NOKEY=$?
cp -p "$TMP/env.with-key" "$P/.env.local"
check "set-form-key.sh refuses without FORM_HMAC_KEY, names it, points to --add-missing, changes nothing" \
  '[ "$RC_SETKEY_NOKEY" != 0 ] && contains "$TMP/setkey-nokey.txt" "FORM_HMAC_KEY" && contains "$TMP/setkey-nokey.txt" "--add-missing" && [ "$(shasum < "$P/wp-config.php")" = "$CFG_BEFORE" ]'
check "the key never appears in any captured output so far" \
  'no_secret_in "$TMP/install.txt" && no_secret_in "$TMP/install-nokey.txt" && no_secret_in "$TMP/install-badkey.txt" && no_secret_in "$TMP/setkey.txt" && no_secret_in "$TMP/setkey-nokey.txt"'

echo "WordPress core"
check "versions.sh exists and pins all six versions as exact numbers" '[ -f "$P/config/versions.sh" ] && pinned_ok'
check "WordPress is installed" 'wpx core is-installed >/dev/null 2>&1'
check "the core version is the pinned one" '[ -n "${MAS_WP_VERSION:-}" ] && [ "$(wpx core version 2>/dev/null)" = "$MAS_WP_VERSION" ]'
check "core files are in public/ and the placeholder is gone" \
  '[ -f "$P/public/wp-load.php" ] && ! cmp -s "$P/config/placeholder/index.php" "$P/public/index.php"'
check "home and siteurl are the site URL" '[ "$(opt home)" = "$ORIGIN" ] && [ "$(opt siteurl)" = "$ORIGIN" ]'
check "blogname is SITE_TITLE" '[ "$(opt blogname)" = "$SITE_TITLE" ]'
check "the admin user exists with the e-mail of the env file" \
  '[ "$(wpx user get "$ADMIN_USER" --field=user_email 2>/dev/null)" = "$ADMIN_EMAIL" ]'
check "the admin user is an administrator" '[ "$(wpx user get "$ADMIN_USER" --field=roles 2>/dev/null)" = administrator ]'
check "the admin password of .env.local is the one stored in WordPress (checked inside PHP, only yes/no shown)" '[ "$(admin_pw_ok)" = yes ]'
check "the site language is fr_FR" '[ "$(opt WPLANG)" = fr_FR ]'
check "the French language pack is installed" '[ -f "$P/wp-content/languages/fr_FR.mo" ]'
check "permalinks are /%postname%/" '[ "$(opt permalink_structure)" = "/%postname%/" ]'

echo "Themes and plugins"
check "the template (parent theme) is hello-elementor" '[ "$(opt template)" = hello-elementor ]'
check "the stylesheet (active theme) is maison-aurelia-child" '[ "$(opt stylesheet)" = maison-aurelia-child ]'
check "hello-elementor has the pinned version" '[ -n "${MAS_HELLO_VERSION:-}" ] && [ "$(wpx theme get hello-elementor --field=version 2>/dev/null)" = "$MAS_HELLO_VERSION" ]'
check "the child theme declares Template: hello-elementor" 'grep -qE "^[[:space:]]*Template:[[:space:]]*hello-elementor[[:space:]]*$" "$P/wp-content/themes/maison-aurelia-child/style.css"'
check "no other theme is installed" '[ "$(wpx theme list --field=name 2>/dev/null | sort | tr "\n" " ")" = "hello-elementor maison-aurelia-child " ]'
check "exactly four plugin directories are installed" '[ "$(ls -A "$P/wp-content/plugins" | sort | tr "\n" " ")" = "contact-form-7 elementor polylang seo-by-rank-math " ]'
check "exactly those four are active" '[ "$(wpx plugin list --status=active --field=name 2>/dev/null | sort | tr "\n" " ")" = "contact-form-7 elementor polylang seo-by-rank-math " ]'
plugin_version() { wpx plugin get "$1" --field=version 2>/dev/null; }
check "elementor has the pinned version" '[ -n "${MAS_ELEMENTOR_VERSION:-}" ] && [ "$(plugin_version elementor)" = "$MAS_ELEMENTOR_VERSION" ]'
check "contact-form-7 has the pinned version" '[ -n "${MAS_CF7_VERSION:-}" ] && [ "$(plugin_version contact-form-7)" = "$MAS_CF7_VERSION" ]'
check "polylang has the pinned version" '[ -n "${MAS_POLYLANG_VERSION:-}" ] && [ "$(plugin_version polylang)" = "$MAS_POLYLANG_VERSION" ]'
check "seo-by-rank-math has the pinned version" '[ -n "${MAS_RANKMATH_VERSION:-}" ] && [ "$(plugin_version seo-by-rank-math)" = "$MAS_RANKMATH_VERSION" ]'
check "the mu-plugins are loaded by WordPress" \
  '[ "$(smtp_hook)" = mail ]'

echo "mu-plugin: external script and style URLs are dropped"
check "an external stylesheet URL (Google Fonts) is dropped" '[ "$(src_filter style_loader_src "https://fonts.googleapis.com/css2?family=Roboto")" = false ]'
check "a protocol-relative external stylesheet URL is dropped" '[ "$(src_filter style_loader_src "//cdn.example.net/a.css")" = false ]'
check "an external script URL is dropped" '[ "$(src_filter script_loader_src "https://cdn.example.net/a.js")" = false ]'
check "a stylesheet URL of this site is kept" '[ "$(src_filter style_loader_src "$ORIGIN/wp-content/a.css?ver=1")" = "'"'"'$ORIGIN/wp-content/a.css?ver=1'"'"'" ]'
check "a relative script URL is kept" '[ "$(src_filter script_loader_src "/wp-includes/js/a.js")" = "'"'"'/wp-includes/js/a.js'"'"'" ]'

check "resource hints: bare host names, //host and full URLs of other hosts are dropped (s.w.org, Google Fonts)" \
  '[ -z "$(hints "\"fonts.googleapis.com\", \"//s.w.org\", \"https://s.w.org/images/\", \"http://cdn.example.net\"")" ]'
check "resource hints: this site's own host is kept" '[ "$(hints "\"//127.0.0.1\", \"s.w.org\"")" = "//127.0.0.1" ]'

echo "Polylang"
check "the languages are fr and en, in this order" '[ "$(pll_slugs)" = "fr,en" ]'
check "the locales are fr_FR and en_US or en_GB" '[[ "$(pll_locales)" =~ ^fr_FR,en_(US|GB)$ ]]'
check "French is the default language" '[ "$(ev "echo pll_default_language();")" = fr ]'
check "the default language has no /fr/ prefix (hide_default)" '[ "$(pll_opt hide_default)" = 1 ]'
check "the language is taken from the directory in the URL (force_lang 1)" '[ "$(pll_opt force_lang)" = 1 ]'
check "the browser language is not used to redirect visitors" '[ -z "$(pll_opt browser)" ] || [ "$(pll_opt browser)" = 0 ]'

echo "Default content is gone"
check "no post or page is left" '[ "$(wpx post list --post_type=post,page --post_status=any --format=count 2>/dev/null)" = 0 ]'
check "the Hello world post and the Sample page are gone" '[ -z "$(wpx post list --post_type=post,page --post_status=any --name=hello-world --format=ids 2>/dev/null)" ] && [ -z "$(wpx post list --post_type=post,page --post_status=any --name=sample-page --format=ids 2>/dev/null)" ]'
check "the automatic privacy policy draft is gone" '[ -z "$(wpx post list --post_type=post,page --post_status=any --name=privacy-policy --format=ids 2>/dev/null)" ]'
check "the privacy policy page option is cleared" '[ "$(opt wp_page_for_privacy_policy)" = 0 ]'
check "no comment is left" '[ "$(wpx comment list --format=count 2>/dev/null)" = 0 ]'

echo "No tracking, no external accounts"
check "Elementor usage tracking is off" '[ "$(opt elementor_allow_tracking)" = no ]'
check "Elementor does not allow tracking (the plugin itself says so)" \
  '[ "$(el_tracking)" = off ]'
check "Elementor Google Fonts are off" '[ "$(opt elementor_google_font)" = 0 ]'
check "Elementor says Google Fonts are disabled" \
  '[ "$(el_gfonts)" = off ]'
check "the Elementor onboarding is marked done and not pending" '[ -n "$(opt elementor_onboarded)" ] && [ -z "$(opt elementor_onboarding_pending)" ]'
check "the Rank Math setup wizard is skipped" '[ -n "$(opt rank_math_wizard_completed)" ] && [ -n "$(opt rank_math_registration_skip)" ]'
check "Rank Math has no pending activation redirect" '[ -z "$(wpx transient get _rank_math_activation_redirect 2>/dev/null)" ]'
check "Polylang has no pending set-up wizard redirect" '[ -z "$(wpx transient get pll_activation_redirect 2>/dev/null)" ]'
check "no Rank Math account is connected" \
  '! wpx option get rank_math_connect_data >/dev/null 2>&1 && [ "$(rm_connected)" = no ]'
check "Rank Math usage tracking is off" '[ -z "$(wpx option get rank_math_mixpanel_optin 2>/dev/null)" ]'
check "no Rank Math analytics or Google connection is stored" \
  '! wpx option get rank_math_google_analytic_profile >/dev/null 2>&1 && ! wpx option get rank_math_google_analytic_options >/dev/null 2>&1'
# The web side: a probe page in the throwaway copy loads WordPress like a visitor request would.
cat > "$P/public/mas-probe.php" <<'PHP'
<?php
require __DIR__ . '/wp-load.php';
$r = wp_remote_get( 'http://example.invalid/mas-probe' );
echo 'block=', ( defined( 'WP_HTTP_BLOCK_EXTERNAL' ) && WP_HTTP_BLOCK_EXTERNAL ) ? 'yes' : 'no', "\n";
echo 'request=', is_wp_error( $r ) ? $r->get_error_code() : 'sent', "\n";
echo 'wporg=', ( new WP_Http() )->block_request( 'https://api.wordpress.org/' ) ? 'blocked' : 'open', "\n";
echo 'hosts=', defined( 'WP_ACCESSIBLE_HOSTS' ) ? WP_ACCESSIBLE_HOSTS : '', "\n";
echo 'cli=', defined( 'WP_CLI' ) ? 'yes' : 'no', "\n";
PHP
http_get "$TMP/probe.txt" "$ORIGIN/mas-probe.php" >/dev/null
rm -f "$P/public/mas-probe.php"
check "on the web side WP_HTTP_BLOCK_EXTERNAL is true" 'grep -qx "block=yes" "$TMP/probe.txt" && grep -qx "cli=no" "$TMP/probe.txt"'
check "on the web side even api.wordpress.org is blocked and no host is accessible" 'grep -qx "wporg=blocked" "$TMP/probe.txt" && grep -qx "hosts=" "$TMP/probe.txt"'
check "on the web side an outgoing request is blocked, not sent" 'grep -qx "request=http_request_not_executed" "$TMP/probe.txt"'

echo "The site answers"
check "/ returns 200" '[ "$(http_get "$TMP/home.html" "$ORIGIN/")" = 200 ]'
check "/ is French: <html lang=\"fr-FR\">" 'grep -qE "<html[^>]* lang=\"fr-FR\"" "$TMP/home.html"'
check "/en/ returns 200" '[ "$(http_get "$TMP/en.html" "$ORIGIN/en/")" = 200 ]'
check "/en/ is English: <html lang=\"en-US\"> or en-GB" 'grep -qE "<html[^>]* lang=\"en-(US|GB)\"" "$TMP/en.html"'
check "/fr/ is not a page of its own (French has no prefix)" '[ "$(http_code "$ORIGIN/fr/")" != 200 ]'
check "/wp-login.php (PHP outside wp-content) still runs" '[ "$(http_code "$ORIGIN/wp-login.php")" = 200 ]'
check "localhost:$SITE_PORT answers too" '[ "$(http_code "http://localhost:$SITE_PORT/")" = 200 ]'

echo "No external requests"
for pair in "/:home" "/en/:en"; do
  path=${pair%%:*}; name=${pair##*:}
  python3 -I "$ROOT/tests/helpers/external_refs.py" "$ORIGIN$path" "$ORIGIN" > "$TMP/ext-$name.txt" 2>&1
  RC_EXT=$?
  check "$path: every load reference points to $ORIGIN only" '[ "$RC_EXT" = 0 ]'
  [ "$RC_EXT" != 0 ] && sed 's/^/    | /' "$TMP/ext-$name.txt" | head -n 12
  REFS=$(sed -n 's/^REFS=\([0-9]*\) .*/\1/p' "$TMP/ext-$name.txt")
  CSS=$(sed -n 's/^REFS=[0-9]* CSS=\([0-9]*\) .*/\1/p' "$TMP/ext-$name.txt")
  check "$path: the check was not empty (at least 5 references and 2 CSS files, got ${REFS:-0} and ${CSS:-0})" '[ "${REFS:-0}" -ge 5 ] && [ "${CSS:-0}" -ge 2 ]'
done
check "the pages do not mention s.w.org, Google Fonts or Gravatar" \
  '! grep -qiE "s\.w\.org|fonts\.googleapis|fonts\.gstatic|gravatar" "$TMP/home.html" "$TMP/en.html"'

echo "The external-request checker finds what it should (planted pages in the copy)"
cat > "$P/public/ext-bad.html" <<'HTML'
<!doctype html><html><head><title>x</title>
<script src="https://evil.example/a.js"></script>
<link rel="stylesheet" href="https://evil.example/b.css">
<link rel="dns-prefetch" href="//s.w.org">
<link rel="preconnect" href="https://fonts.gstatic.com">
<link rel="stylesheet" href="/ext-bad.css">
<link rel="canonical" href="https://evil.example/not-a-load">
<style>@import url("https://evil.example/c.css"); .a { background: url(https://evil.example/d.png); }</style>
<script>var u = "https://s.w.org/images/core/emoji/x.svg";</script>
</head><body>
<img src="/x.png" srcset="https://evil.example/1x.png 1x, /2x.png 2x">
<div style="background: url('//evil.example/e.png')">x</div>
<a href="https://evil.example/page">a link is not a load</a>
</body></html>
HTML
printf '@import "https://evil.example/g.css";\n@font-face { font-family: x; src: url(https://evil.example/f.woff2); }\n' > "$P/public/ext-bad.css"
cat > "$P/public/ext-ok.html" <<'HTML'
<!doctype html><html><head><title>x</title>
<link rel="stylesheet" href="/ext-ok.css"><script src="http://127.0.0.1:8091/a.js"></script>
<style>.a { background: url(/x.png); }</style></head>
<body><img src="/x.png" srcset="/1x.png 1x, http://127.0.0.1:8091/2x.png 2x"><a href="https://evil.example/">link</a></body></html>
HTML
printf '.b { background: url("../y.png"); }\n' > "$P/public/ext-ok.css"
python3 -I "$ROOT/tests/helpers/external_refs.py" "$ORIGIN/ext-bad.html" "$ORIGIN" > "$TMP/ext-bad.txt" 2>&1
RC_BAD=$?
python3 -I "$ROOT/tests/helpers/external_refs.py" "$ORIGIN/ext-ok.html" "$ORIGIN" > "$TMP/ext-ok.txt" 2>&1
RC_OK=$?
rm -f "$P/public/ext-bad.html" "$P/public/ext-bad.css" "$P/public/ext-ok.html" "$P/public/ext-ok.css"
check "a page with external references fails the checker" '[ "$RC_BAD" = 1 ]'
check "it reports exactly the 11 planted external references (not the <a> and canonical links)" 'grep -q "EXTERNAL=11 " "$TMP/ext-bad.txt"'
check "a page with only same-origin references passes (the <a> to another site is ignored)" '[ "$RC_OK" = 0 ] && grep -q "EXTERNAL=0 " "$TMP/ext-ok.txt"'

echo "Fonts"
FONTS="$P/wp-content/themes/maison-aurelia-child/assets/fonts"
CSS_FILE="$P/wp-content/themes/maison-aurelia-child/assets/css/fonts.css"
FONT_FILES="inter-latin-400-normal.woff2 inter-latin-600-normal.woff2 cormorant-garamond-latin-500-normal.woff2 cormorant-garamond-latin-600-normal.woff2 cormorant-garamond-latin-700-normal.woff2"
for f in $FONT_FILES; do
  check "$f exists and is a woff2 file" '[ "$(head -c 4 "$FONTS/$f" 2>/dev/null)" = wOF2 ] && [ "$(wc -c < "$FONTS/$f")" -gt 5000 ]'
done
check "the licence texts of both fonts are alongside" \
  'grep -q "SIL OPEN FONT LICENSE Version 1.1" "$FONTS/OFL-Inter.txt" && grep -q "SIL OPEN FONT LICENSE Version 1.1" "$FONTS/OFL-Cormorant-Garamond.txt"'
check "CREDITS.md names both fonts and the OFL" \
  'grep -q "Cormorant Garamond" "$ROOT/CREDITS.md" && grep -q "Inter" "$ROOT/CREDITS.md" && grep -q "@fontsource" "$ROOT/CREDITS.md" && ! grep -q "to be added in Phase 2" "$ROOT/CREDITS.md"'
check "CREDITS.md lists the Cormorant Garamond weights 500, 600 and 700" 'grep -qE "^\| Cormorant Garamond \| Headings \| 500, 600, 700 \|" "$ROOT/CREDITS.md"'
check "scripts/fetch-fonts.sh fetches Cormorant Garamond 500, 600 and 700" 'grep -qE "OFL-Cormorant-Garamond.txt 500 600 700$" "$ROOT/scripts/fetch-fonts.sh"'
check "fonts.css has five @font-face rules with font-display: swap" \
  '[ "$(grep -c "@font-face" "$CSS_FILE")" = 5 ] && [ "$(grep -c "font-display: *swap" "$CSS_FILE")" = 5 ]'
check "fonts.css declares both families and the five weights" \
  'grep -q "font-family: *\"Inter\"" "$CSS_FILE" && grep -q "font-family: *\"Cormorant Garamond\"" "$CSS_FILE" && grep -c "font-weight: *400" "$CSS_FILE" | grep -qx 1 && grep -c "font-weight: *500" "$CSS_FILE" | grep -qx 1 && [ "$(grep -c "font-weight: *600" "$CSS_FILE")" = 2 ] && grep -c "font-weight: *700" "$CSS_FILE" | grep -qx 1'
check "fonts.css uses local woff2 files only" \
  '! grep -qE "https?://|//fonts" "$CSS_FILE" && [ "$(grep -c "\.woff2" "$CSS_FILE")" = 5 ]'
check "the front page links fonts.css" 'grep -q "assets/css/fonts.css" "$TMP/home.html"'
CSS_URL="$ORIGIN/wp-content/themes/maison-aurelia-child/assets/css/fonts.css"
check "fonts.css is served with 200" '[ "$(http_get "$TMP/fonts.css" "$CSS_URL")" = 200 ]'
for f in $FONT_FILES; do
  url=$(python3 -I -c 'import re,sys; from urllib.parse import urljoin; t=open(sys.argv[1]).read(); u=[x for x in re.findall(r"url\(\s*[\"'"'"']?([^)\"'"'"']+)", t) if sys.argv[3] in x]; print(urljoin(sys.argv[2], u[0]) if u else "")' "$TMP/fonts.css" "$CSS_URL" "$f" 2>/dev/null)
  check "@font-face points to $f and Caddy serves it (200, same bytes)" \
    '[ -n "$url" ] && [ "$(http_get "$TMP/served.woff2" "$url")" = 200 ] && cmp -s "$TMP/served.woff2" "$FONTS/$f"'
done
VENV="$ROOT/.cache/venv"
ensure_fonttools() {
  "$VENV/bin/python" -I -c 'import fontTools, brotli' >/dev/null 2>&1 && return 0
  python3 -m venv "$VENV" >"$TMP/venv.txt" 2>&1 \
    && "$VENV/bin/python" -m pip install --quiet --disable-pip-version-check fonttools brotli >>"$TMP/venv.txt" 2>&1 \
    && "$VENV/bin/python" -I -c 'import fontTools, brotli' >/dev/null 2>&1
}
# If the tools cannot be set up, this check fails: the glyph test never passes silently.
check "fontTools and brotli are available in .cache/venv" 'ensure_fonttools'
glyphs() { "$VENV/bin/python" -I "$ROOT/tests/helpers/check_glyphs.py" "$@"; }
check "all five font files cover é è ê ë à â ç ù û ô î ï œ æ « » and the capitals (fontTools)" \
  'ensure_fonttools && glyphs "$FONTS"/inter-latin-400-normal.woff2 "$FONTS"/inter-latin-600-normal.woff2 "$FONTS"/cormorant-garamond-latin-500-normal.woff2 "$FONTS"/cormorant-garamond-latin-600-normal.woff2 "$FONTS"/cormorant-garamond-latin-700-normal.woff2 > "$TMP/glyphs.txt" 2>&1'
[ -s "$TMP/glyphs.txt" ] && grep -E "MISSING" "$TMP/glyphs.txt" | head -n 6 | sed 's/^/    | /'
check "the glyph check really looked at five files with 0 missing" '[ "$(grep -c "^CHECKED .* 0 missing$" "$TMP/glyphs.txt" 2>/dev/null)" = 5 ]'
# Each file is the weight its name says (OS/2 weight class) and the family its name says (name table).
check "each font file is the family and weight in its name (fontTools: name table and OS/2 weight class)" \
  'ensure_fonttools && ( for f in $FONT_FILES; do "$VENV/bin/python" -I -c "
import re, sys
from fontTools.ttLib import TTFont
p = sys.argv[1]
fam = \"Inter\" if \"/inter-\" in p else \"Cormorant Garamond\"
w = int(re.search(r\"-(\d{3})-normal\", p).group(1))
t = TTFont(p)
assert t[\"OS/2\"].usWeightClass == w, (p, t[\"OS/2\"].usWeightClass)
assert t[\"name\"].getDebugName(1).startswith(fam), (p, t[\"name\"].getDebugName(1))
" "$FONTS/$f" || exit 1; done )'
check "the glyph check can fail: a file without the characters is reported" \
  'ensure_fonttools && printf "x" > "$TMP/notafont.woff2" && ! glyphs "$TMP/notafont.woff2" >/dev/null 2>&1'

echo "Caddy: wp-content"
mkdir -p "$P/wp-content/uploads/2026" "$P/wp-content/uploads/dir"
printf '<?php echo "SRC-%s"; ?>\n' "$MAIL_MARK" > "$P/wp-content/uploads/x.php"
printf '<?php echo "SRC-%s"; ?>\n' "$MAIL_MARK" > "$P/wp-content/uploads/2026/y.PHP"
printf '<?php echo "SRC-%s"; ?>\n' "$MAIL_MARK" > "$P/wp-content/uploads/dir/index.php"
printf 'plain-%s\n' "$MAIL_MARK" > "$P/wp-content/uploads/x.txt"
printf 'log-%s\n' "$MAIL_MARK" > "$P/wp-content/debug.log"
for u in /wp-content/uploads/x.php /wp-content/uploads/2026/y.PHP /wp-content/uploads/x.php/extra \
  /wp-content/uploads/dir/ /wp-content/uploads/dir/index.php \
  /wp-content/plugins/elementor/elementor.php /wp-content/mu-plugins/mas-mail-smtp.php \
  /wp-content/themes/maison-aurelia-child/functions.php; do
  code=$(http_get "$TMP/php.out" "$ORIGIN$u")
  check "$u answers 403" '[ "$code" = 403 ]'
  check "$u shows neither its source nor its output" '! grep -q "<?php" "$TMP/php.out" && ! grep -q "SRC-" "$TMP/php.out"'
done
check "a static file under uploads (x.txt) is served with 200 and its content" \
  '[ "$(http_get "$TMP/x.txt" "$ORIGIN/wp-content/uploads/x.txt")" = 200 ] && grep -q "plain-$MAIL_MARK" "$TMP/x.txt"'
check "a stylesheet of the child theme is served from wp-content/ (not public/)" \
  '[ "$(http_code "$ORIGIN/wp-content/themes/maison-aurelia-child/style.css")" = 200 ] && [ ! -e "$P/public/wp-content/themes/maison-aurelia-child" ]'
check "wp-content/debug.log is not served" '[ "$(http_code "$ORIGIN/wp-content/debug.log")" != 200 ]'
check "/wp-config.php does not show the configuration" \
  'http_get "$TMP/cfg1.out" "$ORIGIN/wp-config.php" >/dev/null; ! grep -q "DB_NAME" "$TMP/cfg1.out" && no_secret_in "$TMP/cfg1.out"'
check "/wp-content/../wp-config.php does not show the configuration" \
  'http_get "$TMP/cfg2.out" --path-as-is "$ORIGIN/wp-content/../wp-config.php" >/dev/null; ! grep -q "DB_NAME" "$TMP/cfg2.out" && no_secret_in "$TMP/cfg2.out"'
rm -rf "$P/wp-content/uploads/x.php" "$P/wp-content/uploads/2026" "$P/wp-content/uploads/dir" "$P/wp-content/uploads/x.txt" "$P/wp-content/debug.log"

echo "Mail"
MAIL_OUT=$(wpx eval "var_dump( wp_mail( 'reception@example.com', '$MAIL_MARK', 'Fictional test message.' ) );" 2>&1)
check "wp_mail returns true" '[ "$(printf %s "$MAIL_OUT" | tail -n 1)" = "bool(true)" ]'
mail_count() {
  curl -s --noproxy '*' --max-time 5 -H "Host: 127.0.0.1:8025" "$MAILPIT/api/v1/search?query=subject%3A%22$MAIL_MARK%22" 2>/dev/null \
    | python3 -I -c 'import json,sys; print(json.load(sys.stdin)["messages_count"])' 2>/dev/null
}
GOT=0
for _ in $(seq 1 25); do GOT=$(mail_count); GOT=${GOT:-0}; [ "$GOT" -ge 1 ] 2>/dev/null && break; sleep 0.4; done
check "the test mail reached Mailpit (found by its unique subject)" '[ "$GOT" = 1 ]'
mail_delete
check "the test mail was deleted from Mailpit" '[ "$(mail_count)" = 0 ]'

echo "A second run changes nothing"
db_sum() { mariadb --socket="$SOCK" --batch --skip-column-names -e "CHECKSUM TABLE maison_aurelia.wp_options, maison_aurelia.wp_posts, maison_aurelia.wp_users, maison_aurelia.wp_usermeta" 2>/dev/null | sort | shasum | cut -d' ' -f1; }
tree_sum() { find "$P/public" "$P/wp-content" "$P/wp-config.php" -type f -exec stat -f '%N %m %z' {} + 2>/dev/null | sort | shasum | cut -d' ' -f1; }
BEFORE_DB=$(db_sum); BEFORE_TREE=$(tree_sum); BEFORE_CFG=$(shasum < "$P/wp-config.php")
(cd "$P" && bash scripts/install.sh) > "$TMP/install2.txt" 2>&1
RC2=$?
check "the second install.sh refuses (non-zero status)" '[ "$RC2" != 0 ]'
check "it says WordPress is already installed" 'contains "$TMP/install2.txt" "already installed"'
check "it shows no password" 'no_secret_in "$TMP/install2.txt"'
check "no table changed" '[ -n "$BEFORE_DB" ] && [ "$(db_sum)" = "$BEFORE_DB" ]'
check "no file changed (public/, wp-content/, wp-config.php)" '[ "$(tree_sum)" = "$BEFORE_TREE" ] && [ "$(shasum < "$P/wp-config.php")" = "$BEFORE_CFG" ]'
check "start.sh again keeps WordPress's index.php (no placeholder copied over it)" \
  '(cd "$P" && bash scripts/start.sh >/dev/null 2>&1); ! cmp -s "$P/config/placeholder/index.php" "$P/public/index.php" && [ "$(http_code "$ORIGIN/")" = 200 ]'

echo "start.sh warns when the server config changed under running servers"
(cd "$P" && bash scripts/start.sh) > "$TMP/start-same.txt" 2>&1
check "no warning when the rendered config is unchanged" '! contains "$TMP/start-same.txt" "config changed"'
printf '# changed\n' >> "$P/config/Caddyfile.tpl"
(cd "$P" && bash scripts/start.sh) > "$TMP/start-changed.txt" 2>&1
check "a changed Caddy config under a running Caddy is reported, with the restart commands" \
  'contains "$TMP/start-changed.txt" "config changed" && contains "$TMP/start-changed.txt" "stop.sh" && contains "$TMP/start-changed.txt" "start.sh"'
cp "$ROOT/config/Caddyfile.tpl" "$P/config/Caddyfile.tpl"
(cd "$P" && bash scripts/start.sh) >/dev/null 2>&1

echo "Isolation"
check "the working site and the real .env.local were not touched" '[ "$(snap_real)" = "$REAL_BEFORE" ]'
check "the test used the throwaway database port, not 3306 (copy's DB_HOST)" '[ "$(sed -n "s/^DB_HOST=//p" "$P/.env.local")" = "127.0.0.1:$DB_PORT" ]'

echo
echo "$PASS passed, $FAIL failed ($(( $(date +%s) - START_TIME )) seconds)"
[ "$FAIL" -eq 0 ]
