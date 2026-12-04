#!/usr/bin/env bash
# R20: the WP-CLI wrapper mas_wp (scripts/lib/common.sh) runs with a clean environment.
# A fake php records its arguments, environment, working directory and stdin, so no site, no
# database and no real WordPress are touched. One smoke test uses the real php and wp read-only
# (`wp cli info`, no site); it is skipped out loud if they are missing.
# Usage: bash tests/wp-cli.test.sh   (from any directory)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0
SKIP=0

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
# check NAME CONDITION: CONDITION is a fixed string from this file, evaluated as a shell test.
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }
# contains FILE TEXT: true if FILE contains TEXT. In-process, so TEXT (maybe a secret) is never
# an argument of an external command.
contains() { local c; c=$(cat "$1" 2>/dev/null); [[ $c == *"$2"* ]]; }

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

# new_project: a throwaway copy of the scripts and the config in $TMP/p.
new_project() {
  rm -rf "$TMP/p"
  mkdir -p "$TMP/p"
  cp -R "$ROOT/scripts" "$ROOT/config" "$TMP/p/"
  cp "$ROOT/.env.local.example" "$TMP/p/"
}

# A valid env file. The passwords are random and assembled at run time.
PW_DB=$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 32)
PW_WP=$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 24)
MARK="MARK$(LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c 16)"
write_env() {
  cat > "$TMP/p/.env.local" <<EOF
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

# The fake php: records argv, env, cwd and stdin; exits with the number in $TMP/fake.exit.
FAKE_PHP="$TMP/fakebin/php"
FAKE_WP="$TMP/fakebin/wp"
mkdir -p "$TMP/fakebin" "$TMP/log"
cat > "$FAKE_PHP" <<EOF
#!/bin/sh
for a in "\$@"; do printf 'ARG:%s\n' "\$a"; done > "$TMP/log/argv"
/usr/bin/env > "$TMP/log/env"
pwd -P > "$TMP/log/cwd"
cat > "$TMP/log/stdin"
touch "$TMP/log/ran"
[ -f "$TMP/fake.exit" ] && exit "\$(cat "$TMP/fake.exit")"
exit 0
EOF
chmod +x "$FAKE_PHP"
printf '#!/bin/sh\n' > "$FAKE_WP"; chmod +x "$FAKE_WP"
printf '#!/bin/sh\n' > "$TMP/fakebin/plain"; chmod 644 "$TMP/fakebin/plain"

# The caller: its own HOME and working directory, both with planted config files.
CALLER_HOME="$TMP/callerhome"
CALLER_CWD="$TMP/callercwd"
mkdir -p "$CALLER_HOME/.wp-cli" "$CALLER_CWD"
printf 'path: /planted-%s\n' "$MARK" > "$CALLER_HOME/.wp-cli/config.yml"
printf '[client]\npassword=planted-%s\n' "$MARK" > "$CALLER_HOME/.my.cnf"
printf 'path: /planted-cwd-%s\n' "$MARK" > "$CALLER_CWD/wp-cli.yml"

# run_wp ARGS...: load the test env, point the wrapper at the fakes (T_PHP, T_WP override them),
# run mas_wp. Output (stdout and stderr) goes to $TMP/out.txt, the status to RC.
# Standard input comes from the file WP_STDIN (default: empty). Logs are cleared first.
T_PHP=$FAKE_PHP; T_WP=$FAKE_WP; WP_STDIN=$TMP/empty; : > "$WP_STDIN"; RC=0
run_wp() {
  rm -f "$TMP/log/"*
  (cd "$CALLER_CWD" && HOME="$CALLER_HOME" T_PHP="$T_PHP" T_WP="$T_WP" /bin/bash -c \
    '. "$1/scripts/lib/common.sh" && mas_load_env && MAS_PHP_BIN=$T_PHP && MAS_WP_BIN=$T_WP && shift && mas_wp "$@"' \
    x "$TMP/p" "$@") < "$WP_STDIN" > "$TMP/out.txt" 2>&1
  RC=$?
}
reset_run() { T_PHP=$FAKE_PHP; T_WP=$FAKE_WP; WP_STDIN=$TMP/empty; rm -f "$TMP/fake.exit"; }
ran() { [ -f "$TMP/log/ran" ]; }

new_project; write_env

echo "Constants of the library"
# lib_value NAME [EXPORTED_NAME=VALUE ...]: print a library variable, with names exported before sourcing.
lib_value() {
  local name=$1; shift
  (cd "$CALLER_CWD" && env "$@" /bin/bash -c '. "$1/scripts/lib/common.sh"; printf "%s" "${!2}"' x "$TMP/p" "$name")
}
check "MAS_PHP_BIN is /opt/homebrew/bin/php" '[ "$(lib_value MAS_PHP_BIN)" = /opt/homebrew/bin/php ]'
check "MAS_WP_BIN is /opt/homebrew/bin/wp" '[ "$(lib_value MAS_WP_BIN)" = /opt/homebrew/bin/wp ]'
check "an exported MAS_PHP_BIN has no effect" \
  '[ "$(lib_value MAS_PHP_BIN MAS_PHP_BIN=/tmp/x$MARK)" = /opt/homebrew/bin/php ]'
check "an exported MAS_WP_BIN has no effect" \
  '[ "$(lib_value MAS_WP_BIN MAS_WP_BIN=/tmp/x$MARK)" = /opt/homebrew/bin/wp ]'
check "an exported WP_CLI_PHP does not change MAS_PHP_BIN" \
  '[ "$(lib_value MAS_PHP_BIN WP_CLI_PHP=/tmp/x$MARK)" = /opt/homebrew/bin/php ]'

echo "Environment of the command"
run_wp core version
check "the wrapper runs the fake php" 'ran'
export MYSQL_PWD="pw-$MARK" MYSQL_HOST="h-$MARK" MYSQL_HOME="/h-$MARK" MYSQL_TCP_PORT="1$MARK" \
  MYSQL_UNIX_PORT="/s-$MARK" MARIADB_X="m-$MARK" MARIADB_HOST="mh-$MARK" WP_CLI_PHP="/p-$MARK" \
  WP_CLI_REQUIRE="/r-$MARK" WP_CLI_PACKAGES_DIR="/k-$MARK" WP_CLI_CONFIG_PATH="/c-$MARK" \
  WP_CLI_CACHE_DIR="/cd-$MARK" PHPRC="/ini-$MARK" PHP_INI_SCAN_DIR="/scan-$MARK" \
  BASH_ENV="/be-$MARK" ENV="/e-$MARK" GREP_OPTIONS="-v" DYLD_INSERT_LIBRARIES="/d-$MARK" \
  LD_PRELOAD="/l-$MARK" LD_LIBRARY_PATH="/ll-$MARK" DYLD_LIBRARY_PATH="/dl-$MARK" \
  FOO_TOKEN="$MARK" GENERIC_MARKER_A="$MARK" http_proxy="http://x-$MARK" HTTPS_PROXY="http://y-$MARK" \
  TZ="Zone/$MARK" LANG="l-$MARK" LC_CTYPE="c-$MARK" LC_MESSAGES="m-$MARK" CDPATH="/cdp-$MARK" \
  IFS="x" SHELLOPTS="" 2>/dev/null
run_wp core version
unset MYSQL_PWD MYSQL_HOST MYSQL_HOME MYSQL_TCP_PORT MYSQL_UNIX_PORT MARIADB_X MARIADB_HOST WP_CLI_PHP \
  WP_CLI_REQUIRE WP_CLI_PACKAGES_DIR WP_CLI_CONFIG_PATH WP_CLI_CACHE_DIR PHPRC PHP_INI_SCAN_DIR BASH_ENV ENV \
  GREP_OPTIONS DYLD_INSERT_LIBRARIES LD_PRELOAD LD_LIBRARY_PATH DYLD_LIBRARY_PATH FOO_TOKEN GENERIC_MARKER_A \
  http_proxy HTTPS_PROXY TZ LANG LC_CTYPE LC_MESSAGES CDPATH
IFS=$' \t\n'
check "the command ran with the dirty environment" 'ran && [ "$RC" = 0 ]'
# The shell of the fake adds PWD, SHLVL, _ and OLDPWD by itself: they are not ours.
env_names() { sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' "$TMP/log/env" | grep -vxE 'PWD|SHLVL|_|OLDPWD' | sort | tr '\n' ' '; }
check "exactly the allow-listed names reach php" \
  '[ "$(env_names)" = "HOME LC_ALL PATH WP_CLI_CACHE_DIR WP_CLI_CONFIG_PATH WP_CLI_DISABLE_AUTO_CHECK_UPDATE " ]'
check "no marker value reaches php" '! contains "$TMP/log/env" "$MARK"'
check "no password of the env file reaches php" '! contains "$TMP/log/env" "$PW_DB" && ! contains "$TMP/log/env" "$PW_WP"'
run_wp core version
envval() { sed -n "s/^$1=//p" "$TMP/log/env"; }
check "PATH is the fixed constant" '[ "$(envval PATH)" = "/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" ]'
check "LC_ALL is C.UTF-8" '[ "$(envval LC_ALL)" = "C.UTF-8" ]'
check "WP_CLI_DISABLE_AUTO_CHECK_UPDATE is 1" '[ "$(envval WP_CLI_DISABLE_AUTO_CHECK_UPDATE)" = 1 ]'
check "WP_CLI_CONFIG_PATH is the tracked file config/wp-cli.yml" \
  '[ "$(envval WP_CLI_CONFIG_PATH)" = "$TMP/p/config/wp-cli.yml" ] && [ -f "$ROOT/config/wp-cli.yml" ]'
check "WP_CLI_CACHE_DIR is the fixed repo cache .cache/wp-cli (not the exported value)" \
  '[ "$(envval WP_CLI_CACHE_DIR)" = "$TMP/p/.cache/wp-cli" ]'
check "the cache directory exists" '[ -d "$TMP/p/.cache/wp-cli" ]'
check "the cache directory has mode 700" '[ "$(stat -f %Lp "$TMP/p/.cache/wp-cli")" = 700 ]'
check "the cache directory is under a git-ignored path" 'git -C "$ROOT" check-ignore -q .cache/wp-cli/core-fr_FR-7.1.5.tar.gz'
check "HOME is the dedicated dir run/wp-cli-home" '[ "$(envval HOME)" = "$TMP/p/run/wp-cli-home" ]'
check "that HOME exists" '[ -d "$TMP/p/run/wp-cli-home" ]'
check "that HOME has mode 700" '[ "$(stat -f %Lp "$TMP/p/run/wp-cli-home")" = 700 ]'
check "that HOME is not the caller HOME" '[ "$(envval HOME)" != "$CALLER_HOME" ]'
chmod 755 "$TMP/p/run/wp-cli-home"; run_wp core version
check "a HOME with a wrong mode is set back to 700" '[ "$(stat -f %Lp "$TMP/p/run/wp-cli-home")" = 700 ]'

echo "Arguments, working directory, stdin, status"
ARG_FR="Clinique Dentaire Genève à côté"
run_wp option get "$ARG_FR" --format=json
check "php gets the wp path as first argument" '[ "$(sed -n 1p "$TMP/log/argv")" = "ARG:$FAKE_WP" ]'
check "then --path= the public dir" '[ "$(sed -n 2p "$TMP/log/argv")" = "ARG:--path=$TMP/p/public" ]'
check "then the caller arguments unchanged (incl. spaces and French letters)" \
  '[ "$(tail -n +3 "$TMP/log/argv")" = "$(printf "ARG:option\nARG:get\nARG:%s\nARG:--format=json" "$ARG_FR")" ]'
CWD_EXPECT=$(cd "$TMP/p/config" && pwd -P)
check "the working directory is config/ of the project" '[ "$(cat "$TMP/log/cwd")" = "$CWD_EXPECT" ]'
check "the working directory is not the caller's" '[ "$(cat "$TMP/log/cwd")" != "$(cd "$CALLER_CWD" && pwd -P)" ]'
printf '%s\n' "stdin-$MARK" > "$TMP/in.txt"; WP_STDIN=$TMP/in.txt
run_wp config create --prompt=dbpass
check "stdin reaches php unchanged" '[ "$(cat "$TMP/log/stdin")" = "stdin-$MARK" ]'
check "the stdin text is not in the arguments" '! contains "$TMP/log/argv" "stdin-$MARK"'
reset_run
printf '%s\n' "$PW_DB" > "$TMP/in.txt"; WP_STDIN=$TMP/in.txt
run_wp config create --prompt=dbpass
check "--prompt=dbpass is allowed" 'ran && [ "$RC" = 0 ]'
check "the password reached php by stdin only" 'contains "$TMP/log/stdin" "$PW_DB" && ! contains "$TMP/log/argv" "$PW_DB"'
reset_run
echo 7 > "$TMP/fake.exit"; run_wp core version
check "the exit status 7 is passed back" '[ "$RC" = 7 ]'
echo 0 > "$TMP/fake.exit"; run_wp core version
check "the exit status 0 is passed back" '[ "$RC" = 0 ]'
reset_run

echo "Refused paths"
for which in PHP WP; do
  for bad in "relative/$which" "$which" "./$which" "$TMP/fakebin/plain" "$TMP/fakebin/missing" "$TMP/fakebin" ""; do
    reset_run
    if [ "$which" = PHP ]; then T_PHP=$bad; else T_WP=$bad; fi
    run_wp core version
    check "MAS_${which}_BIN='${bad#"$TMP"/}' is refused" '[ "$RC" != 0 ] && ! ran'
    check "the error for MAS_${which}_BIN='${bad#"$TMP"/}' names the variable" 'contains "$TMP/out.txt" "MAS_${which}_BIN"'
  done
done
reset_run

echo "No secrets in arguments"
for pair in "DB_PASSWORD:$PW_DB" "WP_ADMIN_PASSWORD:$PW_WP"; do
  name=${pair%%:*}; secret=${pair#*:}
  for form in "$secret" "--dbpass=$secret" "--foo=$secret" "x${secret}y" "two words $secret here"; do
    run_wp config create "$form"
    check "$name as an argument is refused (${#form} characters)" '[ "$RC" != 0 ]'
    check "$name as an argument: php is not run" '! ran'
    check "$name as an argument: the error does not contain the secret" '! contains "$TMP/out.txt" "$secret"'
    check "$name as an argument: the error says why" '[ -s "$TMP/out.txt" ]'
  done
  # also after other arguments, and in a later position
  run_wp user create a b@example.com --user_login="$secret"
  check "$name in a later argument is refused, php not run" '[ "$RC" != 0 ] && ! ran'
done
for opt in --dbpass --admin_password --user_pass --password; do
  run_wp config create "$opt=dummy$MARK"
  check "$opt=VALUE is refused, php not run" '[ "$RC" != 0 ] && ! ran'
  check "$opt=VALUE: the error does not show the value" '! contains "$TMP/out.txt" "dummy$MARK"'
  run_wp config create "$opt" "dummy$MARK"
  check "$opt VALUE (separate) is refused, php not run" '[ "$RC" != 0 ] && ! ran'
  check "$opt VALUE: the error does not show the value" '! contains "$TMP/out.txt" "dummy$MARK"'
  run_wp config create "$opt"
  check "$opt alone is refused, php not run" '[ "$RC" != 0 ] && ! ran'
done
run_wp user create a b@example.com --prompt=user_pass
check "--prompt=user_pass is allowed" 'ran && [ "$RC" = 0 ]'
run_wp option get password_hint --format=json
check "an argument that only mentions a password word is allowed" 'ran && [ "$RC" = 0 ]'
# An empty secret must not refuse everything.
run_wp_nosecret() {
  rm -f "$TMP/log/"*
  (cd "$CALLER_CWD" && /bin/bash -c \
    '. "$1/scripts/lib/common.sh" && MAS_PHP_BIN=$2 && MAS_WP_BIN=$3 && DB_PASSWORD="" && WP_ADMIN_PASSWORD="" && shift 3 && mas_wp "$@"' \
    x "$TMP/p" "$FAKE_PHP" "$FAKE_WP" "$@") < "$TMP/empty" > "$TMP/out.txt" 2>&1
  RC=$?
}
run_wp_nosecret core version
check "empty secrets do not refuse a normal command" 'ran && [ "$RC" = 0 ]'
run_wp_nosecret --dbpass=x
check "the option form is refused even without a loaded env" '[ "$RC" != 0 ] && ! ran'

echo "Config files of the caller are not reachable"
run_wp core version
check "the caller HOME is not in the environment of php" '! contains "$TMP/log/env" "$CALLER_HOME"'
check "the caller cwd is not the cwd of php" '! contains "$TMP/log/cwd" "callercwd"'
check "the caller cwd is not in the arguments" '! contains "$TMP/log/argv" "callercwd"'
check "the repo has config/wp-cli.yml" '[ -f "$ROOT/config/wp-cli.yml" ]'
check "the cwd of php holds the config file (the upward search stops there)" '[ -f "$(cat "$TMP/log/cwd")/wp-cli.yml" ]'

echo "Real php and wp (read-only, no site, no database)"
if [ -x /opt/homebrew/bin/php ] && [ -x /opt/homebrew/bin/wp ]; then
  REAL_OUT="$TMP/real.txt"
  (cd "$CALLER_CWD" && HOME="$CALLER_HOME" /bin/bash -c \
    '. "$1/scripts/lib/common.sh" && mas_load_env && mas_wp cli info' x "$TMP/p") > "$REAL_OUT" 2>&1
  REAL_RC=$?
  check "mas_wp cli info succeeds with the real php and wp" '[ "$REAL_RC" = 0 ]'
  check "it reports the global config of the repo copy" 'contains "$REAL_OUT" "$TMP/p/config/wp-cli.yml"'
  check "it does not report the planted ~/.wp-cli/config.yml" '! contains "$REAL_OUT" "$CALLER_HOME"'
  check "it does not report the planted wp-cli.yml of the caller's directory" '! contains "$REAL_OUT" "callercwd"'
  check "it did not leave the planted content in its output" '! contains "$REAL_OUT" "planted"'
else
  SKIP=$((SKIP + 1))
  echo "  SKIP the real php/wp smoke test: /opt/homebrew/bin/php or /opt/homebrew/bin/wp is missing"
fi

echo
echo "$PASS passed, $FAIL failed, $SKIP skipped"
[ "$FAIL" -eq 0 ]
