#!/usr/bin/env bash
# Phase 1 checks that need no running services: .env.local loading and guards,
# .env.local generation, and the rebuild confirmation.
# A fake `mariadb` on PATH records every call, so no real database is touched.
# Usage: bash tests/env.test.sh   (from any directory)
# MAS_TEST_UTF8_LOCALES="a b": the UTF-8 locales to try, in order (default: fr_FR.UTF-8 en_US.UTF-8 C.UTF-8).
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
write_env; set_env DB_USER other_user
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

echo "Reserved shell variables are refused"
# PATH gets a working value, so only the allow-list (not a broken PATH) can make the load fail.
for key in PATH IFS BASH_ENV ENV CDPATH; do
  value="x$MARK"; [ "$key" = PATH ] && value="/usr/bin:/bin:/x$MARK"
  write_env; echo "$key=$value" >> "$TMP/p/.env.local"
  check "reserved variable $key is refused by the allow-list" \
    '! load && grep -q "unknown key $key" "$TMP/load.txt"'
  check "the error names $key" 'grep -q "$key" "$TMP/load.txt"'
  check "the error for $key does not show the value" '! grep -q "$MARK" "$TMP/load.txt"'
done

echo "Format of title, admin user and emails"
# set_env_raw KEY VALUE: like set_env, but the value reaches awk through the environment, so
# backslashes stay as they are. awk runs with LC_ALL=C: it only copies bytes.
set_env_raw() {
  SET_ENV_VALUE=$2 LC_ALL=C awk -v k="$1" \
    'index($0, k "=") == 1 { print k "=" ENVIRON["SET_ENV_VALUE"]; next } { print }' \
    "$TMP/p/.env.local" > "$TMP/env.new" && mv "$TMP/env.new" "$TMP/p/.env.local"
}
# drop_env KEY: remove one line of the test env file.
drop_env() {
  grep -v "^$1=" "$TMP/p/.env.local" > "$TMP/env.new"; mv "$TMP/env.new" "$TMP/p/.env.local"
}
# load_in LOCALE: like load, under LC_ALL=LOCALE (empty: leave the locale alone).
load_in() {
  (cd "$TMP/p" && if [ -n "$1" ]; then export LC_ALL="$1"; fi
    bash -c '. scripts/lib/common.sh && mas_load_env && echo "LOADED $SITE_TITLE"') \
    > "$TMP/load.txt" 2>&1
}
rep() { local s="" i=0; while [ "$i" -lt "$1" ]; do s="$s$2"; i=$((i + 1)); done; printf '%s' "$s"; }

# utf8_works LOCALE: true only if bash really runs in LOCALE as UTF-8 (é is one character, not two
# bytes). A missing locale falls back to C silently, so being listed by `locale -a` is not enough.
utf8_works() { [ -n "$1" ] && [ "$(LC_ALL=$1 bash -c 'v=é; echo ${#v}' 2>/dev/null)" = 1 ]; }
check "utf8_works says no for the C locale" '! utf8_works C'
check "utf8_works says no for a locale that does not exist" '! utf8_works xx_XX.UTF-8'
UTF8_LOCALE=""
for cand in ${MAS_TEST_UTF8_LOCALES:-fr_FR.UTF-8 en_US.UTF-8 C.UTF-8}; do
  if utf8_works "$cand"; then UTF8_LOCALE=$cand; break; fi
done
# Without a working UTF-8 locale this check fails and the UTF-8 runs are skipped out loud:
# they never run again under C and count as UTF-8 passes.
check "a working UTF-8 locale is found (tried: ${MAS_TEST_UTF8_LOCALES:-fr_FR.UTF-8 en_US.UTF-8 C.UTF-8})" \
  '[ -n "$UTF8_LOCALE" ]'
if [ -n "$UTF8_LOCALE" ]; then
  TEST_LOCALES="C $UTF8_LOCALE"
  echo "  UTF-8 runs use $UTF8_LOCALE"
else
  TEST_LOCALES=C
  echo "  SKIP every UTF-8 run below: no working UTF-8 locale"
fi
FORMAT_KEYS="SITE_TITLE WP_ADMIN_USER WP_ADMIN_EMAIL BOOKING_TO_EMAIL"

# expect_loads LABEL KEY VALUE: the value is accepted under LC_ALL=C and under the UTF-8 locale.
expect_loads() {
  write_env; set_env_raw "$2" "$3"
  for loc in $TEST_LOCALES; do
    EL_LOC=$loc; EL_VAL=$3
    check "$1 loads under $loc" 'load_in "$EL_LOC"'
    if [ "$2" = SITE_TITLE ]; then
      check "$1 keeps its exact text under $loc" '[ "$(cat "$TMP/load.txt")" = "LOADED $EL_VAL" ]'
    fi
  done
}
# refuse_check LABEL KEY PATTERN [LOCALE]: the env file is prepared; loading must fail, the error
# must say "KEY PATTERN" and must not contain the text in $HIDE (the value).
HIDE=$MARK
refuse_check() {
  RC_KEY=$2; RC_PAT=$3
  if load_in "${4:-}"; then RC_OK=0; else RC_OK=1; fi
  check "$1: load is refused" '[ "$RC_OK" = 1 ]'
  check "$1: the error says \"$2 $3\"" 'grep -qF -- "$RC_KEY $RC_PAT" "$TMP/load.txt"'
  check "$1: the error does not show the value" '! grep -qF -- "$HIDE" "$TMP/load.txt"'
}
# expect_refused LABEL KEY VALUE [LOCALE]: same, for one value; the value is what must stay hidden.
expect_refused() {
  write_env; set_env_raw "$2" "$3"; HIDE=$3
  refuse_check "$1" "$2" "has an invalid format" "${4:-}"
  HIDE=$MARK
}

# Accepted values
expect_loads "title Maison Aurelia Smile" SITE_TITLE "Maison Aurelia Smile"
expect_loads "title Clinique Dentaire Genève" SITE_TITLE "Clinique Dentaire Genève"
expect_loads "a title with é à ç œ è ê" SITE_TITLE "Cœur Élégant à Genève, soins ç è ê"
expect_loads "all lower-case French letters" SITE_TITLE "àâäçéèêëîïôöùûüÿœæ"
expect_loads "all upper-case French letters" SITE_TITLE "ÀÂÄÇÉÈÊËÎÏÔÖÙÛÜŸŒÆ"
expect_loads "title with . , - and digits" SITE_TITLE "Dr. Aurelia, Geneva 1204 - demo"
expect_loads "a title of 100 ASCII characters" SITE_TITLE "$(rep 100 a)"
expect_loads "a title of 100 é (200 bytes)" SITE_TITLE "$(rep 100 é)"
expect_loads "a title of 1 character" SITE_TITLE "A"
write_env; set_env_raw SITE_TITLE '"Clinique Dentaire Genève"'
if [ -n "$UTF8_LOCALE" ]; then
  check "a quoted French title loads under $UTF8_LOCALE" 'load_in "$UTF8_LOCALE" && grep -qF "LOADED Clinique Dentaire Genève" "$TMP/load.txt"'
fi
expect_loads "user aurelia-admin" WP_ADMIN_USER "aurelia-admin"
expect_loads "user a.b_c-1" WP_ADMIN_USER "a.b_c-1"
expect_loads "a user of 60 characters" WP_ADMIN_USER "$(rep 60 u)"
for key in WP_ADMIN_EMAIL BOOKING_TO_EMAIL; do
  expect_loads "$key admin@example.com" $key "admin@example.com"
  expect_loads "$key reception+demo@example.com" $key "reception+demo@example.com"
  expect_loads "$key first.last@mail.example.com" $key "first.last@mail.example.com"
  expect_loads "$key a@b.cd (6 characters)" $key "a@b.cd"
  expect_loads "$key of 100 characters" $key "$(rep 88 a)@example.com"
done

# Length limits
for loc in $TEST_LOCALES; do
  expect_refused "a title of 101 ASCII characters ($loc)" SITE_TITLE "$(rep 101 a)" "$loc"
  expect_refused "a title of 101 é ($loc)" SITE_TITLE "$(rep 101 é)" "$loc"
  expect_refused "a user of 61 characters ($loc)" WP_ADMIN_USER "$(rep 61 u)" "$loc"
  for key in WP_ADMIN_EMAIL BOOKING_TO_EMAIL; do
    expect_refused "$key of 101 characters ($loc)" $key "$(rep 89 a)@example.com" "$loc"
  done
done

# Characters that must never get in, for each of the four keys. The value always contains $MARK.
pre_for() { case "$1" in SITE_TITLE) printf Clinic ;; WP_ADMIN_USER) printf user ;; *) printf adm ;; esac; }
post_for() { case "$1" in SITE_TITLE | WP_ADMIN_USER) printf '%s' "$MARK" ;; *) printf '%s@example.com' "$MARK" ;; esac; }
BAD_NAMES=('a double quote' 'a single quote' 'a dollar sign' 'a backtick' 'a semicolon' 'a backslash' \
  'a pipe' '<' '>' 'a tab' 'a carriage return')
BAD_CHARS=('"' "'" '$' '`' ';' '\' '|' '<' '>' $'\t' $'\r')
for key in $FORMAT_KEYS; do
  for i in 0 1 2 3 4 5 6 7 8 9 10; do
    write_env; set_env_raw "$key" "$(pre_for $key)${BAD_CHARS[$i]}$(post_for $key)"
    refuse_check "$key with ${BAD_NAMES[$i]} inside" "$key" "has an invalid format"
  done
  write_env; set_env_raw "$key" "-$(pre_for $key)$(post_for $key)"
  refuse_check "$key starting with a dash" "$key" "has an invalid format"
  write_env; set_env_raw "$key" ""
  refuse_check "an empty $key" "$key" "is missing or empty"
  write_env; drop_env "$key"
  refuse_check "a missing $key" "$key" "is missing or empty"
done
write_env; set_env_raw SITE_TITLE "\"Clinic\"$MARK\""
refuse_check "a quote inside a quoted title" SITE_TITLE "has an invalid format"
write_env; set_env_raw SITE_TITLE '$(touch "'"$TMP"'/pwned2")'
check "a command in the title is refused" '! load'
check "the command in the title is never executed" '[ ! -e "$TMP/pwned2" ]'

# mas_valid_format called directly: a value with a line feed is never valid, whatever its lines are.
# fmt KIND VALUE: run the function in a subshell (values go through the environment, not eval).
fmt() {
  (cd "$TMP/p" && FMT_KIND=$1 FMT_VALUE=$2 bash -c \
    '. scripts/lib/common.sh && mas_valid_format "$FMT_KIND" "$FMT_VALUE"') > /dev/null 2>&1
}
NL=$'\n'
check "mas_valid_format accepts a valid title" 'fmt title "Maison Aurelia Smile"'
check "mas_valid_format accepts a valid user" 'fmt user "aurelia-admin"'
check "mas_valid_format accepts a valid email" 'fmt email "admin@example.com"'
check "mas_valid_format refuses an email with a Bcc line after it" \
  '! fmt email "a@example.com${NL}Bcc: x@example.net"'
check "mas_valid_format refuses an email with a bad line before it" \
  '! fmt email "Bcc: x@example.net${NL}a@example.com"'
check "mas_valid_format refuses a user with a valid line then a bad line" '! fmt user "ok${NL}bad;x"'
check "mas_valid_format refuses a user with a bad line then a valid line" '! fmt user "bad;x${NL}ok"'
check "mas_valid_format refuses a title with a valid line then a bad line" '! fmt title "Ok${NL}x<y"'
check "mas_valid_format refuses a title with a bad line then a valid line" '! fmt title "x<y${NL}Ok"'
check "mas_valid_format refuses two valid lines" '! fmt title "Ok${NL}Fine"'

# An unknown kind (a typo at a call site) must fail closed, never accept everything.
check "mas_valid_format refuses an unknown kind" '! fmt titel "Clinic"'
check "mas_valid_format refuses an unknown kind with shell characters" '! fmt titel "a;b"'
check "mas_valid_format refuses an empty kind" '! fmt "" "Clinic"'

# GREP_OPTIONS from the caller's environment must not change the checks (BSD grep honours it:
# GREP_OPTIONS=-v would turn every check upside down).
check "GREP_OPTIONS=-v does not let a bad user through" '(export GREP_OPTIONS=-v; ! fmt user "bad;x")'
check "GREP_OPTIONS=-v does not refuse a valid user" '(export GREP_OPTIONS=-v; fmt user "aurelia-admin")'
write_env; set_env_raw SITE_TITLE 'Clinic;x'
check "GREP_OPTIONS=-v: a bad title stops the load at the title check" \
  '(export GREP_OPTIONS=-v; ! load) && grep -q "SITE_TITLE has an invalid format" "$TMP/load.txt"'
write_env
check "GREP_OPTIONS=-v: a valid env file still loads" '(export GREP_OPTIONS=-v; load)'
# R21: a script that sets GREP_OPTIONS after sourcing the library is covered too.
# load_late: source the library first, then export GREP_OPTIONS=-v, then load.
load_late() {
  (cd "$TMP/p" && bash -c '. scripts/lib/common.sh && export GREP_OPTIONS=-v && mas_load_env && echo "LOADED $SITE_TITLE"') \
    > "$TMP/load.txt" 2>&1
}
write_env
check "GREP_OPTIONS=-v set after sourcing: a valid env file still loads" 'load_late'
write_env; set_env_raw SITE_TITLE 'Clinic;x'
check "GREP_OPTIONS=-v set after sourcing: a bad title stops the load at the title check" \
  '! load_late && grep -q "SITE_TITLE has an invalid format" "$TMP/load.txt"'

# R9: the library never uses eval (CLAUDE.md rule 14); comments do not count.
check "scripts/lib/common.sh has no eval outside comments" \
  '! sed "s/#.*//" "$ROOT/scripts/lib/common.sh" | grep -qwE "eval"'

# The file is the only source: values inherited from the caller's environment are ignored.
for key in BOOKING_TO_EMAIL WP_ADMIN_EMAIL SITE_TITLE; do
  write_env; drop_env "$key"
  check "an exported $key does not replace a missing line" \
    '! (export "$key=Clinic$MARK@example.com"; load)'
  (export "$key=Clinic$MARK@example.com"; load)
  check "the error says $key is missing or empty" 'grep -qF "$key is missing or empty" "$TMP/load.txt"'
  check "the error for the exported $key does not show the value" '! grep -qF "$MARK" "$TMP/load.txt"'
done
write_env
check "an exported SITE_TITLE does not override the file" \
  '(export SITE_TITLE=Other; load) && grep -qF "LOADED Maison Aurelia Smile" "$TMP/load.txt"'

# A value split over two lines
for key in $FORMAT_KEYS; do
  for cont in "continued$MARK" "x;y$MARK"; do
    write_env; set_env_raw "$key" "$(pre_for $key)"
    printf '%s\n' "$cont" >> "$TMP/p/.env.local"
    check "$key split over two lines ($cont) is refused" '! load'
    check "the split $key error does not show the value" '! grep -qF -- "$MARK" "$TMP/load.txt"'
  done
done

# Titles
for loc in $TEST_LOCALES; do
  T="Clinic$MARK"
  expect_refused "a title with a typographic apostrophe ($loc)" SITE_TITLE "$T"$'\xE2\x80\x99' "$loc"
  expect_refused "a title with a non-breaking space ($loc)" SITE_TITLE "$T"$'\xC2\xA0' "$loc"
  expect_refused "a title with a Cyrillic letter ($loc)" SITE_TITLE "$T"$'\xD0\x96' "$loc"
  expect_refused "a title with an emoji ($loc)" SITE_TITLE "$T"$'\xF0\x9F\x98\x80' "$loc"
  expect_refused "a title with an invalid UTF-8 byte ($loc)" SITE_TITLE "$T"$'\xC3' "$loc"
  expect_refused "a title with a trailing space ($loc)" SITE_TITLE "$T " "$loc"
  expect_refused "a title with a leading space ($loc)" SITE_TITLE " $T" "$loc"
  expect_refused "a title with a stray UTF-8 continuation byte ($loc)" SITE_TITLE "$T"$'\xA9' "$loc"
  # R12: a title must start with a letter or digit; a French letter is never valid in a user name.
  # A one-character value also appears in the error's list of allowed characters, so only the
  # refusal is checked here (the error never quotes values: see the cases above).
  for v in . -; do
    write_env; set_env_raw SITE_TITLE "$v"
    check "a title of only \"$v\" is refused ($loc)" \
      '! load_in "$loc" && grep -qF "SITE_TITLE has an invalid format" "$TMP/load.txt"'
  done
  expect_refused "a user with a French letter ($loc)" WP_ADMIN_USER "admin$MARK"é "$loc"
  expect_refused "a user of only a French letter ($loc)" WP_ADMIN_USER "é" "$loc"
done

# Emails
for key in WP_ADMIN_EMAIL BOOKING_TO_EMAIL; do
  for v in "admin@" "@example.com" "admin@example" "admin..x@example.com" "admin@exa mple.com" \
    "admin@example.c" "admin@-example.com" "admïn@example.com"; do
    expect_refused "$key=$v" $key "$v"
  done
done

new_project
EXAMPLE_KEYS=$(grep -oE '^[A-Z][A-Z0-9_]*=' "$TMP/p/.env.local.example" | tr -d '=' | sort | tr '\n' ' ')
LIB_KEYS=$(cd "$TMP/p" && bash -c '. scripts/lib/common.sh && printf "%s\n" $MAS_ENV_KEYS' | sort | tr '\n' ' ')
check "MAS_ENV_KEYS is not empty" '[ -n "$LIB_KEYS" ]'
check ".env.local.example lists exactly the keys in MAS_ENV_KEYS" '[ "$EXAMPLE_KEYS" = "$LIB_KEYS" ]'
cp "$TMP/p/.env.local.example" "$TMP/p/.env.local"
set_env DB_PASSWORD "$PW_DB"; set_env WP_ADMIN_PASSWORD "$PW_WP"; set_env WP_ADMIN_USER aurelia-admin
# Phase 4b: the form key is a placeholder too (64 lowercase hex characters).
set_env FORM_HMAC_KEY "$(LC_ALL=C tr -dc 'a-f0-9' < /dev/urandom | head -c 64)"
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

echo "FORM_HMAC_KEY in .env.local (Phase 4b)"
# The key is a secret: the tests keep it in 600 files and compare with grep -F -f, never as an argument.
# Keys are random at run time; a value to hide is always written to a 600 file first.
new_key() { LC_ALL=C tr -dc 'a-f0-9' < /dev/urandom | head -c 64; }
KEY_OK=$(new_key)
hide_file() { ( umask 077; printf '%s\n' "$1" > "$TMP/hide.txt" ); }
# load_key: load the env file and say only whether FORM_HMAC_KEY is set, and whether it equals $EXPECT_KEY.
load_key() {
  (cd "$TMP/p" && EXPECT_KEY="$1" bash -c '. scripts/lib/common.sh && mas_load_env && { [ -z "${FORM_HMAC_KEY+x}" ] && echo KEY=unset; } || { [ "$FORM_HMAC_KEY" = "$EXPECT_KEY" ] && echo KEY=same || echo KEY=other; }') \
    > "$TMP/loadkey.txt" 2>&1
}
check "FORM_HMAC_KEY is in the list of accepted keys" \
  'grep -A3 "^MAS_ENV_KEYS=" "$ROOT/scripts/lib/common.sh" | grep -q "FORM_HMAC_KEY"'
write_env
check "an .env.local without FORM_HMAC_KEY still loads (the key is optional in the loader)" 'load_key "" && grep -q "KEY=unset" "$TMP/loadkey.txt"'
write_env; echo "FORM_HMAC_KEY=$KEY_OK" >> "$TMP/p/.env.local"
check "a valid key (64 lowercase hex characters) loads and is exported unchanged" 'load_key "$KEY_OK" && grep -q "KEY=same" "$TMP/loadkey.txt"'
write_env; echo "FORM_HMAC_KEY=\"$KEY_OK\"" >> "$TMP/p/.env.local"
check "a valid key in quotes loads too (like the other values)" 'load_key "$KEY_OK" && grep -q "KEY=same" "$TMP/loadkey.txt"'
write_env
check "a key exported by the caller is ignored when the file has none" \
  '(cd "$TMP/p" && FORM_HMAC_KEY="$KEY_OK" EXPECT_KEY=x bash -c ". scripts/lib/common.sh && mas_load_env && [ -z \"\${FORM_HMAC_KEY+x}\" ] && echo KEY=unset") 2>&1 | grep -q "KEY=unset"'
write_env; echo "FORM_HMAC_KEY=$KEY_OK" >> "$TMP/p/.env.local"; echo "FORM_HMAC_KEY=$KEY_OK" >> "$TMP/p/.env.local"
check "a duplicate FORM_HMAC_KEY is refused and named" '! load && grep -q "FORM_HMAC_KEY" "$TMP/load.txt"'

# Invalid values: each is refused, the error names the key and the format, and never shows the value.
SHORT=$(printf '%s' "$KEY_OK" | cut -c1-63)
LONG="${KEY_OK}a"
UPPER=$(printf '%s' "$KEY_OK" | tr 'a-f' 'A-F')
NONHEX="g$(printf '%s' "$KEY_OK" | cut -c2-64)"
SPACED="$(printf '%s' "$KEY_OK" | cut -c1-32) $(printf '%s' "$KEY_OK" | cut -c34-64)"
for v in "$SHORT" "$LONG" "$NONHEX" "$SPACED" "change-me" "" "0x$(printf '%s' "$KEY_OK" | cut -c3-64)"; do
  label=$(printf '%s' "$v" | cut -c1-6)
  write_env; echo "FORM_HMAC_KEY=$v" >> "$TMP/p/.env.local"
  hide_file "$v"
  check "FORM_HMAC_KEY of ${#v} characters (starts \"$label\") is refused" '! load'
  check "...the error names FORM_HMAC_KEY and the format (64, hex)" \
    'grep -q "FORM_HMAC_KEY" "$TMP/load.txt" && grep -q "64" "$TMP/load.txt" && grep -qi "hex" "$TMP/load.txt"'
  [ -n "$v" ] && check "...the error does not show the value" '! grep -qF -f "$TMP/hide.txt" "$TMP/load.txt"'
done
write_env; echo "FORM_HMAC_KEY=$UPPER" >> "$TMP/p/.env.local"; hide_file "$UPPER"
check "uppercase hex is refused (lowercase only)" '! load && grep -q "FORM_HMAC_KEY" "$TMP/load.txt"'
check "...and the uppercase value is not shown" '! grep -qF -f "$TMP/hide.txt" "$TMP/load.txt"'
write_env; echo "FORM_HMAC_KEY=$KEY_OK" >> "$TMP/p/.env.local"; hide_file "$KEY_OK"
check "a valid key is not printed by the loader either" 'load && ! grep -qF -f "$TMP/hide.txt" "$TMP/load.txt"'
rm -f "$TMP/hide.txt"

echo "init-env.sh creates a form key"
new_project
(cd "$TMP/p" && bash scripts/init-env.sh) > "$TMP/init-key.txt" 2>&1
check ".env.local.example has FORM_HMAC_KEY=change-me" 'grep -qx "FORM_HMAC_KEY=change-me" "$ROOT/.env.local.example"'
check ".env.local.example has a comment line above the key (what it is, never in git)" \
  'grep -B3 "^FORM_HMAC_KEY=" "$ROOT/.env.local.example" | grep -q "^#"'
check "a new .env.local has exactly one FORM_HMAC_KEY of 64 lowercase hex characters" \
  '[ "$(grep -c "^FORM_HMAC_KEY=" "$TMP/p/.env.local")" = 1 ] && grep -qE "^FORM_HMAC_KEY=[a-f0-9]{64}$" "$TMP/p/.env.local"'
( umask 077; sed -n 's/^FORM_HMAC_KEY=//p' "$TMP/p/.env.local" > "$TMP/hide.txt" )
check "init-env.sh does not print the key" '! grep -qF -f "$TMP/hide.txt" "$TMP/init-key.txt"'
check "the generated file with the key passes the loader and the key loads" \
  'load_key "$(cat "$TMP/hide.txt")" && grep -q "KEY=same" "$TMP/loadkey.txt"'
new_project
(cd "$TMP/p" && bash scripts/init-env.sh) >/dev/null 2>&1
check "each run generates a new key" '! grep -qxF -f "$TMP/hide.txt" <(sed -n "s/^FORM_HMAC_KEY=//p" "$TMP/p/.env.local")'
check "an unknown option of init-env.sh is refused and creates no file" \
  'new_project; ! (cd "$TMP/p" && bash scripts/init-env.sh --bogus) >/dev/null 2>&1 && [ ! -e "$TMP/p/.env.local" ]'

echo "init-env.sh --add-missing (older .env.local without the key)"
add_missing() { (cd "$TMP/p" && bash scripts/init-env.sh --add-missing) > "$TMP/add.txt" 2>&1; }
new_project
check "--add-missing refuses when .env.local does not exist" '! add_missing && [ ! -e "$TMP/p/.env.local" ]'
check "...and says so" 'grep -q "\.env\.local" "$TMP/add.txt"'
new_project; write_env
chmod 600 "$TMP/p/.env.local"
cp -p "$TMP/p/.env.local" "$TMP/env.old"
check "(setup) the old file has no FORM_HMAC_KEY" '! grep -q "FORM_HMAC_KEY" "$TMP/p/.env.local"'
check "--add-missing succeeds on the old file" 'add_missing'
check "the output names FORM_HMAC_KEY as added" 'grep -q "FORM_HMAC_KEY" "$TMP/add.txt"'
check "the file now has exactly one FORM_HMAC_KEY of 64 lowercase hex characters" \
  '[ "$(grep -c "^FORM_HMAC_KEY=" "$TMP/p/.env.local")" = 1 ] && grep -qE "^FORM_HMAC_KEY=[a-f0-9]{64}$" "$TMP/p/.env.local"'
check "every other line is byte-identical and in the same order" \
  'grep -v "^FORM_HMAC_KEY=" "$TMP/p/.env.local" > "$TMP/env.rest" && cmp -s "$TMP/env.rest" "$TMP/env.old"'
check "the old lines are still the first lines of the file (the key is appended)" \
  'head -c "$(wc -c < "$TMP/env.old" | tr -d " ")" "$TMP/p/.env.local" | cmp -s - "$TMP/env.old"'
check "the file keeps mode 600" '[ "$(stat -f %Lp "$TMP/p/.env.local")" = 600 ]'
( umask 077; sed -n 's/^FORM_HMAC_KEY=//p' "$TMP/p/.env.local" > "$TMP/hide.txt" )
check "the output shows no key value and no password" \
  '! grep -qF -f "$TMP/hide.txt" "$TMP/add.txt" && ! grep -qE "$PW_DB|$PW_WP" "$TMP/add.txt"'
check "the result passes the loader and the key loads" 'load_key "$(cat "$TMP/hide.txt")" && grep -q "KEY=same" "$TMP/loadkey.txt"'
cp -p "$TMP/p/.env.local" "$TMP/env.once"
check "a second run succeeds" 'add_missing'
check "...adds nothing: the file is byte-identical, mode 600, the key is the same" \
  'cmp -s "$TMP/p/.env.local" "$TMP/env.once" && [ "$(stat -f %Lp "$TMP/p/.env.local")" = 600 ] && [ "$(grep -c "^FORM_HMAC_KEY=" "$TMP/p/.env.local")" = 1 ]'
check "...and does not name the key as added again" '! grep -q "FORM_HMAC_KEY" "$TMP/add.txt" || grep -qiE "nothing|already|no missing" "$TMP/add.txt"'
check "...no key value in its output" '! grep -qF -f "$TMP/hide.txt" "$TMP/add.txt"'
# An existing key line is never touched, even a placeholder (the loader then reports it).
new_project; write_env; echo "FORM_HMAC_KEY=$KEY_OK" >> "$TMP/p/.env.local"; chmod 600 "$TMP/p/.env.local"
cp -p "$TMP/p/.env.local" "$TMP/env.old"
check "--add-missing keeps an existing valid key: file unchanged" 'add_missing && cmp -s "$TMP/p/.env.local" "$TMP/env.old"'
new_project; write_env; echo "FORM_HMAC_KEY=change-me" >> "$TMP/p/.env.local"; chmod 600 "$TMP/p/.env.local"
cp -p "$TMP/p/.env.local" "$TMP/env.old"
add_missing
check "--add-missing never rewrites an existing key line (not even a placeholder): no second line" \
  '[ "$(grep -c "^FORM_HMAC_KEY=" "$TMP/p/.env.local")" = 1 ] && cmp -s "$TMP/p/.env.local" "$TMP/env.old"'
# An old file whose last line has no line feed: the key must still get a line of its own.
new_project; write_env; chmod 600 "$TMP/p/.env.local"
printf '%s' "$(cat "$TMP/p/.env.local")" > "$TMP/env.nonl" && cp "$TMP/env.nonl" "$TMP/p/.env.local" && chmod 600 "$TMP/p/.env.local"
check "(setup) the old file does not end with a line feed" '[ "$(tail -c1 "$TMP/p/.env.local" | wc -l | tr -d " ")" = 0 ]'
check "--add-missing works without a final line feed: BOOKING_TO_EMAIL stays intact and the key is on its own line" \
  'add_missing && grep -qx "BOOKING_TO_EMAIL=reception@example.com" "$TMP/p/.env.local" && grep -qE "^FORM_HMAC_KEY=[a-f0-9]{64}$" "$TMP/p/.env.local"'
check "...and the file loads" 'load'
# Mode: an existing 600 stays 600 even when the umask is permissive.
new_project; write_env; chmod 600 "$TMP/p/.env.local"
check "with umask 022 the file stays 600 and no temporary file is left behind" \
  '(umask 022; cd "$TMP/p" && bash scripts/init-env.sh --add-missing) >/dev/null 2>&1 && [ "$(stat -f %Lp "$TMP/p/.env.local")" = 600 ] && [ "$(ls -A "$TMP/p" | grep "^\.env\.local\." | grep -vcx "\.env\.local\.example")" = 0 ]'
# A file that the loader rejects for another reason is not repaired or hidden: --add-missing only adds.
new_project; write_env; echo "UNKNOWN_KEY=x" >> "$TMP/p/.env.local"; chmod 600 "$TMP/p/.env.local"
cp -p "$TMP/p/.env.local" "$TMP/env.old"
add_missing
check "--add-missing adds the key and does not touch the unknown line (the loader still reports it later)" \
  'grep -qE "^FORM_HMAC_KEY=[a-f0-9]{64}$" "$TMP/p/.env.local" && grep -v "^FORM_HMAC_KEY=" "$TMP/p/.env.local" | cmp -s - "$TMP/env.old"'
rm -f "$TMP/hide.txt"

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
