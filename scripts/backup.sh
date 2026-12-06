#!/usr/bin/env bash
# Back up the site: the database maison_aurelia, wp-content/uploads and wp-config.php, into a new folder
# backups/site-YYYYmmdd-HHMMSS/ (folder mode 700, files mode 600; backups/ is git-ignored and outside the web root).
#   database.sql     mariadb-dump of the site database only (consistent snapshot, no CREATE DATABASE / USE line)
#   uploads.tar.gz   wp-content/uploads (photos and other media)
#   wp-config.php    a copy (it holds the database password and the form key; the dump holds the users' password
#                    hashes: keep the folder private)
#   counts.txt       the row count of each table, to check a restore
#   SHA256SUMS       checksums of the four files above; restore.sh refuses a backup that does not match
# Reads only: the site keeps running. The MariaDB administrator connects through the Unix socket, so no password is
# needed or shown. Restore with: bash scripts/restore.sh backups/site-YYYYmmdd-HHMMSS
#
# Usage: bash scripts/backup.sh
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

[ $# -eq 0 ] || mas_die "usage: bash scripts/backup.sh"
mas_load_env

umask 077
BACKUPS="$MAS_ROOT/backups"
if [ -L "$BACKUPS" ] || { [ -e "$BACKUPS" ] && [ ! -d "$BACKUPS" ]; }; then
  mas_die "$BACKUPS must be a real folder, not a link or a file"
fi
mkdir -p "$BACKUPS"
[ -O "$BACKUPS" ] || mas_die "$BACKUPS must belong to $(id -un)"
chmod 700 "$BACKUPS"

# A new folder; a second backup in the same second gets a suffix (-2 ... -9). mkdir fails if the name exists.
STAMP=$(date +%Y%m%d-%H%M%S)
OUT=""
for suffix in "" -2 -3 -4 -5 -6 -7 -8 -9; do
  if mkdir "$BACKUPS/site-$STAMP$suffix" 2>/dev/null; then OUT="$BACKUPS/site-$STAMP$suffix"; break; fi
done
[ -n "$OUT" ] || mas_die "could not create a new folder under $BACKUPS"
# A backup that fails half-way is removed, so a folder under backups/ is always complete.
done_ok=0
cleanup() { if [ "$done_ok" != 1 ]; then rm -rf "${OUT:?}"; fi; }
trap cleanup EXIT

admin_dump() {
  if [ -n "${MAS_DB_ADMIN_SOCKET:-}" ]; then
    mariadb-dump --protocol=socket --socket="$MAS_DB_ADMIN_SOCKET" "$@"
  else
    mariadb-dump --protocol=socket "$@"
  fi
}

admin_dump --single-transaction --routines --triggers --default-character-set=utf8mb4 "$MAS_DB_NAME" \
  > "$OUT/database.sql" || mas_die "the database dump failed (is MariaDB running?)"
tail -n 1 "$OUT/database.sql" | grep -q "Dump completed" || mas_die "the database dump is incomplete"

# Only folders and regular files are archived: a link or a special file in uploads would make the backup one that
# restore.sh refuses, so the backup stops here instead. COPYFILE_DISABLE: no macOS "._" metadata files in the archive.
export COPYFILE_DISABLE=1
if [ -d "$MAS_ROOT/wp-content/uploads" ]; then
  odd=$(find "$MAS_ROOT/wp-content/uploads" ! -type f ! -type d -print -quit)
  [ -z "$odd" ] || mas_die "wp-content/uploads holds links or special files (for example: $(printf '%s' "$odd" | head -n 1)); remove them first"
  tar -czf "$OUT/uploads.tar.gz" -C "$MAS_ROOT/wp-content" uploads || mas_die "could not archive wp-content/uploads"
else
  mkdir "$OUT/.empty" && mkdir "$OUT/.empty/uploads"
  tar -czf "$OUT/uploads.tar.gz" -C "$OUT/.empty" uploads || mas_die "could not write an empty uploads archive"
  rm -rf "${OUT:?}/.empty"
fi

[ -f "$MAS_ROOT/wp-config.php" ] || mas_die "wp-config.php not found (is WordPress installed?)"
cp "$MAS_ROOT/wp-config.php" "$OUT/wp-config.php"

mas_admin_sql <<SQL > "$OUT/tables.tmp" || mas_die "could not list the tables"
SELECT table_name FROM information_schema.tables WHERE table_schema = '$MAS_DB_NAME' AND table_type = 'BASE TABLE'
ORDER BY table_name;
SQL
: > "$OUT/counts.txt"
while IFS= read -r t; do
  [ -n "$t" ] || continue
  n=$(printf 'SELECT COUNT(*) FROM `%s`.`%s`;\n' "$MAS_DB_NAME" "$t" | mas_admin_sql) || mas_die "could not count $t"
  printf '%s %s\n' "$t" "$n" >> "$OUT/counts.txt"
done < "$OUT/tables.tmp"
rm -f "$OUT/tables.tmp"

(cd "$OUT" && shasum -a 256 database.sql uploads.tar.gz wp-config.php counts.txt > SHA256SUMS)
chmod 600 "$OUT"/*
done_ok=1

mas_info "Backup written to $OUT"
mas_info "  database: $(grep -c . "$OUT/counts.txt") tables, $(awk '{s += $2} END {print s + 0}' "$OUT/counts.txt") rows"
mas_info "  uploads: $(tar -tzf "$OUT/uploads.tar.gz" | grep -vc '/$') files"
mas_info "wp-config.php holds the database password, the dump the users' password hashes and the form's secrets: keep it private, delete old backups."
