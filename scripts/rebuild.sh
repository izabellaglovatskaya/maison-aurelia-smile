#!/usr/bin/env bash
# Rebuild the local site from scratch: delete the maison_aurelia database and its user,
# delete the generated files (public/, run/, wp-config.php), then start again.
# Works only with the database maison_aurelia and asks to type its name first.
# .env.local is kept.
#
# Usage: bash scripts/rebuild.sh [--no-start]
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

START=1
for arg in "$@"; do
  case "$arg" in
    --no-start) START=0 ;;
    *) mas_die "unknown option: $arg (usage: bash scripts/rebuild.sh [--no-start])" ;;
  esac
done

# Refuses any database or user other than maison_aurelia before asking anything.
mas_load_env

cat <<EOF
This DELETES, with no way back:
  - the database '$MAS_DB_NAME' and everything in it;
  - the database user '$MAS_DB_USER'@'$MAS_DB_USER_HOST';
  - the generated files: public/, run/, wp-config.php.
Other databases and users are not touched. .env.local is kept.

Type the database name ($MAS_DB_NAME) to continue, or anything else to cancel:
EOF
answer=""
IFS= read -r answer || true
if [ "$answer" != "$MAS_DB_NAME" ]; then
  echo "Cancelled. Nothing was changed."
  exit 1
fi

bash "$MAS_ROOT/scripts/stop.sh"

mas_admin_sql <<SQL || mas_die "could not delete the database"
DROP DATABASE IF EXISTS \`$MAS_DB_NAME\`;
DROP USER IF EXISTS '$MAS_DB_USER'@'$MAS_DB_USER_HOST';
SQL
mas_info "Database '$MAS_DB_NAME' and its user deleted."

rm -rf "${MAS_PUBLIC:?}" "${MAS_RUN:?}" "${MAS_ROOT:?}/wp-config.php"
mas_info "Generated files deleted."

mas_ensure_db
mas_info "Database '$MAS_DB_NAME' and its user created again."

if [ "$START" = 1 ]; then
  exec bash "$MAS_ROOT/scripts/start.sh"
fi
