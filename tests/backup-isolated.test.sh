#!/usr/bin/env bash
# Phase 7: scripts/backup.sh and scripts/restore.sh against a separate, throwaway MariaDB server (port 33307, its own
# data directory and socket in a temporary directory) and a temporary copy of the project. The working database and
# the working site's files are never touched; no start.sh or stop.sh is run (CLAUDE.md rules 9 and 9a).
# Usage: bash tests/backup-isolated.test.sh   (from any directory)
set -u

ROOT=$(cd "$(dirname "$0")/.." && pwd)
PASS=0
FAIL=0

ok()   { PASS=$((PASS + 1)); echo "  ok   $1"; }
fail() { FAIL=$((FAIL + 1)); echo "  FAIL $1"; }
# check NAME CONDITION: CONDITION is a fixed string from this file, evaluated as a shell test.
check() { if eval "$2"; then ok "$1"; else fail "$1"; fi; }

PORT=33307
TMP=$(mktemp -d -t mas-backup)
SOCK="$TMP/mariadb.sock"
DB_PID=""
cleanup() {
  if [ -n "$DB_PID" ]; then
    kill "$DB_PID" 2>/dev/null
    wait "$DB_PID" 2>/dev/null
  fi
  chmod -R u+w "$TMP" 2>/dev/null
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

admin() { mariadb --socket="$SOCK" --default-character-set=utf8mb4 --batch --skip-column-names "$@"; }

# Unrelated data on the same server must survive every restore.
admin -e "CREATE DATABASE other_site; CREATE TABLE other_site.keep (id INT); INSERT INTO other_site.keep VALUES (7);"

# Project copy pointed at the throwaway server: real folders only, no link to the project (rule 9a).
P="$TMP/p"
mkdir -p "$P/wp-content/uploads/2026/12"
cp -R "$ROOT/scripts" "$ROOT/config" "$P/"
cp "$ROOT/.env.local.example" "$P/"
(cd "$P" && bash scripts/init-env.sh) >/dev/null 2>&1
sed -i '' "s/^DB_HOST=.*/DB_HOST=127.0.0.1:$PORT/" "$P/.env.local"
export MAS_DB_ADMIN_SOCKET="$SOCK"
# A 600 file with the database password, to prove it never shows in any output (rule 13).
( umask 077; sed -n 's/^DB_PASSWORD=//p' "$P/.env.local" > "$TMP/secret.txt" )
no_secret() { ! grep -qF -f "$TMP/secret.txt" "$1"; }

(cd "$P" && bash -c '. scripts/lib/common.sh && mas_load_env && mas_ensure_db') > "$TMP/ensure.txt" 2>&1
check "(setup) the site database and its user exist in the throwaway server" \
  '[ "$(admin -e "SHOW DATABASES LIKE '"'"'maison_aurelia'"'"'")" = "maison_aurelia" ]'

# Site data: a table with accented text and typographic quotes, a second table, files in uploads, a wp-config.php.
admin maison_aurelia -e "CREATE TABLE wp_options (option_id INT PRIMARY KEY, option_name VARCHAR(64), option_value TEXT)
  CHARACTER SET utf8mb4;
  INSERT INTO wp_options VALUES (1, 'blogname', 'Maison Aurelia Smile – Genève’s démo « test »'), (2, 'k', 'v');
  CREATE TABLE wp_posts (ID INT PRIMARY KEY, post_title TEXT) CHARACTER SET utf8mb4;
  INSERT INTO wp_posts VALUES (10, 'Accueil'), (11, 'Soins');"
head -c 4096 /dev/urandom > "$P/wp-content/uploads/2026/12/photo.webp"
printf 'demo\n' > "$P/wp-content/uploads/2026/12/notes.txt"
( umask 077; printf "<?php\n// fictional wp-config for the test\ndefine( 'MAS_TEST_MARKER', 'first' );\n" > "$P/wp-config.php" )
db_state() { admin maison_aurelia -e "SELECT * FROM wp_options ORDER BY 1; SELECT * FROM wp_posts ORDER BY 1; SHOW TABLES;"; }
files_state() { (cd "$P/wp-content/uploads" && find . -type f | LC_ALL=C sort | while IFS= read -r f; do shasum -a 256 "$f"; done); }
db_state > "$TMP/db-before.txt"
files_state > "$TMP/files-before.txt"
cp -p "$P/wp-config.php" "$TMP/wp-config-before.php"

backup() { (cd "$P" && bash scripts/backup.sh "$@") > "$TMP/backup.txt" 2>&1; }
restore() { # restore ANSWER ARGS...: ANSWER is typed at the confirmation
  local answer=$1; shift
  (cd "$P" && printf '%s\n' "$answer" | bash scripts/restore.sh "$@") > "$TMP/restore.txt" 2>&1
}
count_backups() { find "$P/backups" -maxdepth 1 -type d -name 'site-*' 2>/dev/null | grep -c .; }

echo "Backup"
check "backup.sh succeeds" 'backup'
B=$(find "$P/backups" -maxdepth 1 -type d -name 'site-*' 2>/dev/null | head -n 1)
check "it creates one folder backups/site-YYYYmmdd-HHMMSS ($(basename "${B:-none}"))" \
  '[ "$(count_backups)" = 1 ] && basename "$B" | grep -Eq "^site-[0-9]{8}-[0-9]{6}(-[2-9])?$"'
check "it prints the folder's path" '[ -n "$B" ] && grep -qF "$B" "$TMP/backup.txt"'
check "the backups folder and the backup folder have mode 700" \
  '[ "$(stat -f %Lp "$P/backups")" = 700 ] && [ "$(stat -f %Lp "$B")" = 700 ]'
check "the backup holds database.sql, uploads.tar.gz, wp-config.php, counts.txt and SHA256SUMS" \
  '[ -s "$B/database.sql" ] && [ -s "$B/uploads.tar.gz" ] && [ -s "$B/wp-config.php" ] && [ -s "$B/counts.txt" ] && [ -s "$B/SHA256SUMS" ]'
check "every file in the backup has mode 600" \
  '[ "$(stat -f %Lp "$B"/* | sort -u)" = 600 ]'
check "the dump is complete (MariaDB's 'Dump completed' marker on its last line)" \
  'tail -n 1 "$B/database.sql" | grep -q "Dump completed"'
check "the dump holds the site's tables and the accented text unchanged" \
  'grep -q "CREATE TABLE \`wp_options\`" "$B/database.sql" && grep -qF "Genève’s démo « test »" "$B/database.sql"'
check "the dump does not hold other databases" '! grep -q "other_site" "$B/database.sql"'
check "the dump has no CREATE DATABASE or USE line (it loads into the site database by name)" \
  '! grep -Eq "^(CREATE DATABASE|USE )" "$B/database.sql"'
check "counts.txt lists the row count of each table (wp_options 2, wp_posts 2)" \
  'grep -qx "wp_options 2" "$B/counts.txt" && grep -qx "wp_posts 2" "$B/counts.txt"'
check "the uploads archive holds only uploads/ (2 files)" \
  '[ "$(tar -tzf "$B/uploads.tar.gz" | grep -v "/$" | grep -c .)" = 2 ] && ! tar -tzf "$B/uploads.tar.gz" | grep -qv "^uploads/"'
check "SHA256SUMS lists the 4 other files and they match" \
  '[ "$(grep -c . "$B/SHA256SUMS")" = 4 ] && (cd "$B" && shasum -a 256 -c SHA256SUMS >/dev/null 2>&1)'
check "wp-config.php in the backup is identical to the site's" 'cmp -s "$B/wp-config.php" "$P/wp-config.php"'
check "backup.sh printed no password" 'no_secret "$TMP/backup.txt"'
check "no password option in the scripts (the administrator connects through the socket)" \
  '! grep -q -- "--password" "$ROOT/scripts/backup.sh" "$ROOT/scripts/restore.sh"'

echo "Restore refuses"
# Change the site after the backup.
admin maison_aurelia -e "UPDATE wp_options SET option_value='changed' WHERE option_id=1; INSERT INTO wp_posts VALUES (12, 'new');
  CREATE TABLE wp_extra (id INT); "
rm -f "$P/wp-content/uploads/2026/12/notes.txt"
printf 'added later\n' > "$P/wp-content/uploads/2026/12/added.txt"
( umask 077; printf "<?php\ndefine( 'MAS_TEST_MARKER', 'second' );\n" > "$P/wp-config.php" )
db_state > "$TMP/db-changed.txt"
files_state > "$TMP/files-changed.txt"
cp -p "$P/wp-config.php" "$TMP/wp-config-changed.php"
unchanged() { # the site is still in its changed state, and no backup was added
  db_state | cmp -s - "$TMP/db-changed.txt" && files_state | cmp -s - "$TMP/files-changed.txt" \
    && cmp -s "$P/wp-config.php" "$TMP/wp-config-changed.php" && [ "$(count_backups)" = "$1" ]
}

check "restore.sh without a folder refuses" '! restore maison_aurelia'
check "restore.sh with a folder that does not exist refuses" '! restore maison_aurelia "$TMP/nothing-here"'
check "restore.sh with a wrong answer at the confirmation refuses" '! restore no "$B"'
check "the wrong answer changed nothing (database, uploads, wp-config.php, no extra backup)" 'unchanged 1'

T="$TMP/tampered" && cp -Rp "$B" "$T" && chmod 700 "$T" && printf -- '-- extra\n' >> "$T/database.sql"
check "a backup whose files do not match SHA256SUMS is refused" '! restore maison_aurelia "$T"'
check "the refusal names the checksum" 'grep -qi "checksum\|SHA256" "$TMP/restore.txt"'

E="$TMP/evil" && cp -Rp "$B" "$E" && chmod 700 "$E"
mkdir -p "$TMP/evilsrc/uploads" && printf 'x\n' > "$TMP/evilsrc/uploads/evil.txt"
(cd "$TMP/evilsrc" && tar -czf "$E/uploads.tar.gz" -s ',^uploads,../uploads,' uploads 2>/dev/null)
(cd "$E" && shasum -a 256 database.sql uploads.tar.gz wp-config.php counts.txt > SHA256SUMS)
check "(setup) the crafted archive has an entry outside uploads/" 'tar -tzf "$E/uploads.tar.gz" | grep -qv "^uploads/"'
check "an uploads archive with an entry outside uploads/ is refused" '! restore maison_aurelia "$E"'

L="$TMP/linked" && cp -Rp "$B" "$L" && chmod 700 "$L"
mkdir -p "$TMP/linksrc/uploads" && ln -s /etc/hosts "$TMP/linksrc/uploads/hosts"
(cd "$TMP/linksrc" && tar -czf "$L/uploads.tar.gz" uploads)
(cd "$L" && shasum -a 256 database.sql uploads.tar.gz wp-config.php counts.txt > SHA256SUMS)
check "an uploads archive with a symbolic link is refused" '! restore maison_aurelia "$L"'

I="$TMP/incomplete" && cp -Rp "$B" "$I" && chmod 700 "$I"
sed -i '' '$d' "$I/database.sql"
(cd "$I" && shasum -a 256 database.sql uploads.tar.gz wp-config.php counts.txt > SHA256SUMS)
check "a dump without the 'Dump completed' marker is refused" '! restore maison_aurelia "$I"'

# crafted NAME: a copy of the backup B in $TMP/NAME, for a test to change; resign NAME recomputes its SHA256SUMS, as
# someone who can write the folder could (the checksums are an integrity check, not a signature).
crafted() { rm -rf "${TMP:?}/$1"; cp -Rp "$B" "$TMP/$1"; chmod 700 "$TMP/$1"; }
resign() { (cd "$TMP/$1" && shasum -a 256 database.sql uploads.tar.gz wp-config.php counts.txt > SHA256SUMS); }
# inject NAME SQL: SQL goes into the dump just before its last line (the "Dump completed" marker stays last).
inject() {
  crafted "$1"
  { sed '$d' "$B/database.sql"; printf '%s\n' "$2"; tail -n 1 "$B/database.sql"; } > "$TMP/$1/database.sql"
  resign "$1"
}
echo "Restore refuses a crafted dump (security review H1)"
n=0
while IFS= read -r stmt; do
  n=$((n + 1))
  inject "dump$n" "$stmt"
  check "a dump with: $stmt — is refused" '! restore maison_aurelia "$TMP/dump$n"'
done <<EOF
\\! touch $TMP/pwned
system touch $TMP/pwned
source $TMP/other.sql
\\. $TMP/other.sql
GRANT ALL PRIVILEGES ON *.* TO 'x'@'127.0.0.1' IDENTIFIED BY 'fictional-pass';
CREATE USER 'x'@'127.0.0.1';
ALTER USER 'maison_aurelia'@'127.0.0.1' ACCOUNT LOCK;
use other_site;
  USE other_site;
/*!50000 USE other_site */;
CREATE SCHEMA evil;
DROP DATABASE other_site;
SET GLOBAL general_log = 1;
CREATE DEFINER=\`root\`@\`localhost\` TRIGGER t1 BEFORE INSERT ON wp_posts FOR EACH ROW SET NEW.post_title = 'x';
SELECT 1 INTO OUTFILE '$TMP/out.txt';
INSTALL SONAME 'ha_example';
EOF
check "no crafted dump ran a shell command (no file 'pwned')" '[ ! -e "$TMP/pwned" ] && [ ! -e "$TMP/out.txt" ]'
check "other databases are untouched after the crafted dumps" '[ "$(admin -e "SELECT id FROM other_site.keep")" = 7 ]'

echo "Restore refuses a crafted archive or checksum list (security review M1, M2)"
crafted hard
mkdir -p "$TMP/hardsrc/uploads" && printf 'x\n' > "$TMP/hardsrc/uploads/a.txt" && ln "$TMP/hardsrc/uploads/a.txt" "$TMP/hardsrc/uploads/b.txt"
(cd "$TMP/hardsrc" && tar -czf "$TMP/hard/uploads.tar.gz" uploads) && resign hard
check "(setup) the crafted archive holds a hard link" 'tar -tzvf "$TMP/hard/uploads.tar.gz" | grep -q "^h"'
check "an uploads archive with a hard link is refused" '! restore maison_aurelia "$TMP/hard"'
crafted dotdot
mkdir -p "$TMP/dotsrc/uploads/2026" && printf 'x\n' > "$TMP/dotsrc/uploads/2026/x.txt"
(cd "$TMP/dotsrc" && tar -czf "$TMP/dotdot/uploads.tar.gz" -s ',^uploads/2026/x.txt,uploads/../../escaped.txt,' uploads 2>/dev/null) && resign dotdot
check "(setup) the crafted archive has an entry uploads/../../escaped.txt" 'tar -tzf "$TMP/dotdot/uploads.tar.gz" | grep -qF "uploads/../../escaped.txt"'
check "an uploads archive with an uploads/../ entry is refused" '! restore maison_aurelia "$TMP/dotdot"'
crafted absolute
(cd "$TMP/dotsrc" && tar -czPf "$TMP/absolute/uploads.tar.gz" -s ",^uploads/2026/x.txt,$TMP/absolute-escaped.txt," uploads 2>/dev/null) && resign absolute
check "(setup) the crafted archive has an absolute path" 'tar -tzf "$TMP/absolute/uploads.tar.gz" | grep -q "^/"'
check "an uploads archive with an absolute path is refused" '! restore maison_aurelia "$TMP/absolute"'
crafted newline
mkdir -p "$TMP/nlsrc/uploads" && printf 'x\n' > "$TMP/nlsrc/uploads/a
b.txt"
(cd "$TMP/nlsrc" && tar -czf "$TMP/newline/uploads.tar.gz" uploads) && resign newline
check "(setup) the crafted archive holds a file whose name has a line break" '[ "$(find "$TMP/nlsrc/uploads" -type f | grep -c .)" = 2 ]'
check "an uploads archive with a line break in a file name is refused" '! restore maison_aurelia "$TMP/newline"'
check "no crafted archive wrote outside the staging folder" '[ ! -e "$TMP/escaped.txt" ] && [ ! -e "$P/escaped.txt" ] && [ ! -e "$TMP/absolute-escaped.txt" ]'
crafted names
(cd "$TMP/names" && cp "$T/database.sql" ../names-other.sql && shasum -a 256 uploads.tar.gz wp-config.php counts.txt > SHA256SUMS \
  && (cd .. && shasum -a 256 names-other.sql | sed 's|names-other.sql|../names-other.sql|') >> SHA256SUMS)
check "a checksum list that names a file outside the backup is refused" '! restore maison_aurelia "$TMP/names"'
crafted badphp && printf '<?php\nthis is not php (\n' > "$TMP/badphp/wp-config.php" && resign badphp
check "--with-config refuses a wp-config.php that is not valid PHP" '! restore maison_aurelia "$TMP/badphp" --with-config'
check "none of the refused restores changed anything" 'unchanged 1'
check "the refusals printed no password" 'no_secret "$TMP/restore.txt"'

echo "Restore"
check "restore.sh with the right answer succeeds" 'restore maison_aurelia "$B"'
check "it first made a backup of the state it replaced (2 backups now)" '[ "$(count_backups)" = 2 ]'
S=$(find "$P/backups" -maxdepth 1 -type d -name 'site-*' ! -path "$B" | head -n 1)
check "that safety backup holds the changed state (the row 'new' and added.txt)" \
  'grep -q "new" "$S/database.sql" && tar -tzf "$S/uploads.tar.gz" | grep -q "added.txt"'
check "the database is back exactly as it was at the backup (rows, accented text, tables)" \
  'db_state | cmp -s - "$TMP/db-before.txt"'
check "the table created after the backup is gone" '! admin maison_aurelia -e "SELECT 1 FROM wp_extra" >/dev/null 2>&1'
check "uploads is back exactly as it was (notes.txt back, added.txt gone, same bytes)" \
  'files_state | cmp -s - "$TMP/files-before.txt"'
check "no temporary uploads folder is left in wp-content" \
  '[ "$(find "$P/wp-content" -maxdepth 1 -name ".uploads-*" | grep -c .)" = 0 ]'
check "wp-config.php is kept as it is without --with-config" 'cmp -s "$P/wp-config.php" "$TMP/wp-config-changed.php"'
check "the site's database user still connects (grants kept)" \
  '( umask 077; printf "[client]\nuser=maison_aurelia\npassword=%s\nhost=127.0.0.1\nport=%s\n" "$(cat "$TMP/secret.txt")" "$PORT" > "$TMP/app.cnf" );
   mariadb --defaults-extra-file="$TMP/app.cnf" --protocol=tcp -e "SELECT COUNT(*) FROM maison_aurelia.wp_posts" >/dev/null 2>&1'
check "other databases on the server are untouched" '[ "$(admin -e "SELECT id FROM other_site.keep")" = 7 ]'
check "it prints that the row counts match the backup" 'grep -qi "row counts match" "$TMP/restore.txt"'
check "restore.sh printed no password" 'no_secret "$TMP/restore.txt"'

echo "Restore with --with-config"
check "restore.sh --with-config succeeds" 'restore maison_aurelia "$B" --with-config'
check "wp-config.php is back as it was at the backup" 'cmp -s "$P/wp-config.php" "$TMP/wp-config-before.php"'
check "wp-config.php has mode 600" '[ "$(stat -f %Lp "$P/wp-config.php")" = 600 ]'

echo "A load that fails (security review M3)"
# A dump that passes every check but fails half-way: the error names the safety backup, uploads and wp-config.php are
# not touched, and restoring the safety backup brings the state back.
before_fail=$(count_backups)
db_state > "$TMP/db-before-fail.txt"; files_state > "$TMP/files-before-fail.txt"; cp -p "$P/wp-config.php" "$TMP/wp-config-before-fail.php"
# The statement hides in a data line (lines that start with INSERT INTO are not scanned), so it reaches the load: the
# site's database user has no right on other databases, so the load fails there and other_site stays.
inject failing "INSERT INTO wp_posts VALUES (91, 'b'); DROP DATABASE other_site;"
check "a dump that fails to load makes restore.sh fail" '! restore maison_aurelia "$TMP/failing"'
SF=$(find "$P/backups" -maxdepth 1 -type d -name 'site-*' -newer "$TMP/db-before-fail.txt" | head -n 1)
check "a safety backup was made first, and the error names it" '[ "$(count_backups)" = $((before_fail + 1)) ] && [ -n "$SF" ] && grep -qF "$SF" "$TMP/restore.txt"'
check "uploads and wp-config.php were not touched by the failed restore" \
  'files_state | cmp -s - "$TMP/files-before-fail.txt" && cmp -s "$P/wp-config.php" "$TMP/wp-config-before-fail.php"'
check "no temporary uploads folder is left after the failure" \
  '[ "$(find "$P/wp-content" -maxdepth 1 -name ".uploads-*" | grep -c .)" = 0 ]'
check "the statement hidden in a data line did not run (the site's user has no right on other databases)" '[ "$(admin -e "SELECT id FROM other_site.keep")" = 7 ]'
check "restoring the safety backup brings the database back" 'restore maison_aurelia "$SF" && db_state | cmp -s - "$TMP/db-before-fail.txt"'

echo "Review fixes: client command hidden in a data line, triggers, row counts"
inject hiddencmd "INSERT INTO wp_posts VALUES (92, 'c'); \\! touch $TMP/pwned2"
check "a client command hidden after an INSERT on the same line makes the load fail (--sandbox)" \
  '! restore maison_aurelia "$TMP/hiddencmd" && grep -qi "sandbox\|loading the dump failed" "$TMP/restore.txt"'
check "...and did not run" '[ ! -e "$TMP/pwned2" ]'
SF2=$(sed -n 's/^Backup written to //p' "$TMP/restore.txt" | tail -n 1)
check "(setup) the safety backup of that attempt brings the state back" '[ -n "$SF2" ] && restore maison_aurelia "$SF2"'
inject trigger "DELIMITER ;;
CREATE DEFINER=\`maison_aurelia\`@\`127.0.0.1\` TRIGGER t_ok BEFORE INSERT ON wp_posts FOR EACH ROW SET NEW.post_title = NEW.post_title ;;
DELIMITER ;"
check "a dump with DELIMITER lines and a trigger of the site's own user is restored (as mariadb-dump writes triggers)" \
  'restore maison_aurelia "$TMP/trigger" && [ "$(admin -e "SELECT COUNT(*) FROM information_schema.triggers WHERE trigger_schema = '"'"'maison_aurelia'"'"'")" = 1 ]'
crafted counts && sed -i '' 's/^wp_posts 2$/wp_posts 5/' "$TMP/counts/counts.txt" && resign counts
check "row counts that differ from counts.txt give a warning that names the table, not a failure" \
  'restore maison_aurelia "$TMP/counts" && grep -q "^Restored from .*Warning" "$TMP/restore.txt" && grep -q "wp_posts" "$TMP/restore.txt"'

echo "Backup refuses links in uploads (they would make the backup unrestorable)"
ln -s /etc/hosts "$P/wp-content/uploads/hosts-link"
before_link=$(count_backups)
check "backup.sh refuses when uploads holds a symbolic link" '! backup'
check "...and leaves no folder behind" '[ "$(count_backups)" = "$before_link" ]'
rm -f "$P/wp-content/uploads/hosts-link"

echo "Rule 9a"
check "the scripts under test never call start.sh or stop.sh" \
  '! grep -Eq "(start|stop)\.sh" "$ROOT/scripts/backup.sh" "$ROOT/scripts/restore.sh"'

echo
echo "$PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
