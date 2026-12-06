#!/usr/bin/env bash
# Restore a backup made by scripts/backup.sh: the database maison_aurelia and wp-content/uploads, and wp-config.php
# only with --with-config.
#
# Before anything changes:
#   - the backup's four files are copied into a private temporary folder, and only those copies are checked and used
#     (a file changed in the backup folder later changes nothing);
#   - SHA256SUMS must list exactly database.sql, uploads.tar.gz, wp-config.php and counts.txt, and they must match;
#   - the dump must be complete ("Dump completed") and hold only what backup.sh writes: no statement outside the
#     site's tables (USE, CREATE / DROP DATABASE, GRANT, users, SET GLOBAL, files, plugins, a DEFINER other than the
#     site's user) and no client command (\! system, source);
#   - the uploads archive must hold only uploads/ with folders and regular files (no links, no "..", no absolute path,
#     no line break in a name);
#   - with --with-config, wp-config.php must be valid PHP (only a syntax check: wp-config.php is code, so use
#     --with-config only with your own backups);
# SHA256SUMS detects damage, not tampering: someone who can write the backup folder can also rewrite it. The real
# boundary is the site's database user and --sandbox below.
#   - you type the database name, and a new backup of the current state is made (its path is printed; a restore can
#     itself be undone with it).
# Then the database is emptied by the MariaDB administrator and the dump is loaded by the site's own database user,
# which has rights on maison_aurelia only, with the client's --sandbox (no file or shell command); the uploads folder is
# unpacked next to the current one and swapped in; the row counts are compared with counts.txt.
#
# The site can stay running; reload the pages afterwards. wp-config.php is kept by default: it must match .env.local
# (database password, form key). Use --with-config only to go back to the backup's own wp-config.php.
#
# Usage: bash scripts/restore.sh BACKUP_FOLDER [--with-config]
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

usage() { mas_die "usage: bash scripts/restore.sh BACKUP_FOLDER [--with-config]"; }
[ $# -ge 1 ] && [ $# -le 2 ] || usage
SRC=$1
WITH_CONFIG=0
if [ $# -eq 2 ]; then
  [ "$2" = "--with-config" ] || usage
  WITH_CONFIG=1
fi
[ -d "$SRC" ] || mas_die "backup folder not found: $SRC"
SRC=$(cd "$SRC" && pwd)
mas_load_env
umask 077
FILES="counts.txt database.sql uploads.tar.gz wp-config.php"
nothing="Nothing was changed."

WORK=$(mktemp -d -t mas-restore)
STAGE=""
cleanup() {
  rm -rf "${WORK:?}"
  if [ -n "$STAGE" ]; then rm -rf "${STAGE:?}"; fi
}
trap cleanup EXIT

# 1. Private copies of the backup's files, then every check on the copies.
for f in $FILES SHA256SUMS; do
  [ -f "$SRC/$f" ] && [ ! -L "$SRC/$f" ] || mas_die "$SRC/$f is missing or not a regular file: not a backup made by backup.sh. $nothing"
  cp "$SRC/$f" "$WORK/$f"
done
listed=$(awk '{ name = $2; sub(/^\*/, "", name); print name }' "$WORK/SHA256SUMS" | LC_ALL=C sort | tr '\n' ' ')
[ "$listed" = "$FILES " ] && [ "$(grep -c . "$WORK/SHA256SUMS")" = 4 ] \
  || mas_die "SHA256SUMS must list exactly: $FILES. $nothing"
(cd "$WORK" && shasum -a 256 -c SHA256SUMS >/dev/null 2>&1) \
  || mas_die "the backup's files do not match their SHA256 checksums (damaged or changed). $nothing"

DUMP="$WORK/database.sql"
tail -n 1 "$DUMP" | grep -q "Dump completed" \
  || mas_die "the database dump is incomplete (no 'Dump completed' marker). $nothing"
# Statements and client commands a dump from backup.sh never has. Data lines (INSERT INTO ... and the row lines that
# start with "(") are left out, so a page text such as "; use the form" is not taken for a statement; whatever a data
# line could hide still fails, because the site's database user has no right outside its own tables.
# A version comment's opening (/*!50000 , /*M!100616 ) is removed first, so it cannot hide a statement.
FORBIDDEN='^[[:space:]]*(\\[!.]|system([[:space:]]|$)|source([[:space:]]|$)|use([[:space:]`]|$)|connect([[:space:]]|$)|grant[[:space:]]|revoke[[:space:]]|(create|alter|drop|rename)[[:space:]]+(user|role|database|schema|server)([[:space:]]|$)|set[[:space:]]+(global|password|role|default[[:space:]]+role|@@global)|install[[:space:]]|uninstall[[:space:]]|load[[:space:]]+(data|xml)|shutdown|kill[[:space:]]|flush[[:space:]]|purge[[:space:]]|change[[:space:]]+master|reset[[:space:]])'
bad=$(grep -Ev '^(INSERT INTO |\()' "$DUMP" | sed -E 's#^[[:space:]]*/\*M?![0-9]*[[:space:]]*##' \
  | grep -Eic -e "$FORBIDDEN" -e 'into[[:space:]]+(out|dump)file' -e 'load_file[[:space:]]*\(' || true)
[ "$bad" = 0 ] || mas_die "the dump holds $bad statement(s) a backup from backup.sh never has (other databases, users, rights, files or client commands). $nothing"
definers=$(grep -Ev '^(INSERT INTO |\()' "$DUMP" | grep -Eio 'definer[[:space:]]*=[[:space:]]*[^ ]+' \
  | grep -Eicv "definer[[:space:]]*=[[:space:]]*\`?$MAS_DB_USER\`?@" || true)
[ "$definers" = 0 ] || mas_die "the dump has a DEFINER other than the site's database user. $nothing"

ARCH="$WORK/uploads.tar.gz"
names=$(tar -tzf "$ARCH") || mas_die "the uploads archive cannot be read. $nothing"
if printf '%s\n' "$names" | grep -Ev '^uploads(/|$)' | grep -q . \
  || printf '%s\n' "$names" | grep -Eq '(^|/)\.\.(/|$)'; then
  mas_die "the uploads archive has entries outside uploads/. $nothing"
fi
if tar -tzvf "$ARCH" | grep -v '^[-d]' | grep -q .; then
  mas_die "the uploads archive holds links or special files. $nothing"
fi
if [ "$WITH_CONFIG" = 1 ]; then
  "$MAS_PHP_BIN" -l "$WORK/wp-config.php" >/dev/null 2>&1 \
    || mas_die "the backup's wp-config.php is not valid PHP (php -l). $nothing"
fi

# 2. Unpack the uploads next to the current folder (same file system, so the swap is a rename), and check what was
#    unpacked: only uploads/, only folders and regular files, no line break in a name.
WPC="$MAS_ROOT/wp-content"
mkdir -p "$WPC"
STAGE=$(mktemp -d "$WPC/.uploads-restore.XXXXXX")
tar -xzf "$ARCH" -C "$STAGE" || mas_die "could not unpack the uploads archive. $nothing"
chmod -R u+rwX "$STAGE"
nl='
'
[ "$(ls -A "$STAGE")" = "uploads" ] && [ -d "$STAGE/uploads" ] && [ ! -L "$STAGE/uploads" ] \
  || mas_die "the uploads archive does not unpack to one uploads/ folder. $nothing"
[ -z "$(find "$STAGE/uploads" ! -type f ! -type d)" ] \
  || mas_die "the uploads archive holds links or special files. $nothing"
[ -z "$(find "$STAGE/uploads" -name "*$nl*")" ] \
  || mas_die "the uploads archive has a line break in a file name. $nothing"

# 3. Confirm.
cat <<EOF
This REPLACES, with the backup $SRC:
  - everything in the database '$MAS_DB_NAME' (other databases and the database user are not touched);
  - the folder wp-content/uploads;
EOF
if [ "$WITH_CONFIG" = 1 ]; then echo "  - wp-config.php;"; else echo "  wp-config.php is kept (no --with-config)."; fi
cat <<EOF
A backup of the current state is made first, in backups/.

Type the database name ($MAS_DB_NAME) to continue, or anything else to cancel:
EOF
answer=""
IFS= read -r answer || true
if [ "$answer" != "$MAS_DB_NAME" ]; then
  echo "Cancelled. $nothing"
  exit 1
fi

# 4. A backup of the current state; its folder is named in every later error.
bash "$MAS_ROOT/scripts/backup.sh" > "$WORK/safety.txt" 2>&1 || {
  cat "$WORK/safety.txt"
  mas_die "could not back up the current state. $nothing"
}
cat "$WORK/safety.txt"
SAFETY=$(sed -n 's/^Backup written to //p' "$WORK/safety.txt" | tail -n 1)
[ -n "$SAFETY" ] && [ -d "$SAFETY" ] || mas_die "the backup of the current state was not found. $nothing"
undo="The previous state is in $SAFETY (restore it with: bash scripts/restore.sh $SAFETY)."

# 5. The database: emptied by the administrator (dropped and created, so tables added since go too; the site user's
#    rights are granted on the database name and stay), then loaded by the site's user.
mas_admin_sql <<SQL || mas_die "could not empty the database. $undo"
DROP DATABASE IF EXISTS \`$MAS_DB_NAME\`;
CREATE DATABASE \`$MAS_DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
SQL
printf '[client]\nuser=%s\npassword=%s\nhost=%s\nport=%s\n' "$MAS_DB_USER" "$DB_PASSWORD" "$MAS_DB_USER_HOST" \
  "$(mas_db_port)" > "$WORK/site.cnf"
# --defaults-file: only this file, never ~/.my.cnf or /etc/my.cnf; --local-infile=0: no LOAD DATA LOCAL.
mariadb --defaults-file="$WORK/site.cnf" --protocol=tcp --sandbox --local-infile=0 --default-character-set=utf8mb4 \
  "$MAS_DB_NAME" < "$DUMP" > "$WORK/load.txt" 2>&1 || {
  sed 's/^/  /' "$WORK/load.txt" | head -n 5
  mas_die "loading the dump failed; uploads and wp-config.php were not changed. $undo"
}

# 6. Swap the uploads folder; on a failure the old folder is put back.
OLD=""
if [ -e "$WPC/uploads" ]; then
  OLD="$WPC/.uploads-old.$$"
  mv "$WPC/uploads" "$OLD" || mas_die "could not move the current uploads folder aside. $undo"
fi
if ! mv "$STAGE/uploads" "$WPC/uploads"; then
  if [ -n "$OLD" ]; then mv "$OLD" "$WPC/uploads"; fi
  mas_die "could not put the restored uploads folder in place; the old one was put back. $undo"
fi
if [ -n "$OLD" ]; then rm -rf "${OLD:?}"; fi

# 7. wp-config.php, only on request (the checked copy, written next to it, then renamed over it).
if [ "$WITH_CONFIG" = 1 ]; then
  cp "$WORK/wp-config.php" "$MAS_ROOT/.wp-config.php.restore.$$"
  chmod 600 "$MAS_ROOT/.wp-config.php.restore.$$"
  mv "$MAS_ROOT/.wp-config.php.restore.$$" "$MAS_ROOT/wp-config.php"
fi

# 8. Check the row counts.
mas_admin_sql <<SQL > "$WORK/tables.txt"
SELECT table_name FROM information_schema.tables WHERE table_schema = '$MAS_DB_NAME' AND table_type = 'BASE TABLE'
ORDER BY table_name;
SQL
: > "$WORK/counts-now.txt"
while IFS= read -r t; do
  [ -n "$t" ] || continue
  n=$(printf 'SELECT COUNT(*) FROM `%s`.`%s`;\n' "$MAS_DB_NAME" "$t" | mas_admin_sql) || n="?"
  printf '%s %s\n' "$t" "$n" >> "$WORK/counts-now.txt"
done < "$WORK/tables.txt"
# counts.txt is taken just after the dump, while the site runs: a visit in between (a transient, a cron row) can change a
# count by a few rows. A difference is reported table by table as a warning; the load itself succeeded.
if cmp -s "$WORK/counts-now.txt" "$WORK/counts.txt"; then
  mas_info "Restored from $SRC: the row counts match the backup ($(grep -c . "$WORK/counts.txt") tables)."
else
  mas_info "Restored from $SRC. Warning: these row counts differ from counts.txt (backup, then now):"
  { diff "$WORK/counts.txt" "$WORK/counts-now.txt" || true; } | sed -n 's/^[<>] /  /p'
  mas_info "A few rows in wp_options can differ when the site was visited during the backup; any other difference: check the site. $undo"
fi
