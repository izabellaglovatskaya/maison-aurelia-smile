#!/usr/bin/env bash
# Create .env.local from .env.local.example with new random passwords.
# The file is readable by its owner only. Passwords are never printed.
# Refuses to overwrite an existing .env.local.
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

TEMPLATE="$MAS_ROOT/.env.local.example"
[ -f "$TEMPLATE" ] || mas_die ".env.local.example not found"
[ ! -e "$MAS_ENV_FILE" ] || mas_die ".env.local already exists; not overwriting it. Delete it first to start over."

# random_alnum LENGTH: LENGTH random letters and digits from the system's random source.
# pipefail is off inside: tr is stopped by SIGPIPE once head has enough characters.
random_alnum() {
  local s
  s=$(set +o pipefail; LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c "$1")
  [ "${#s}" -eq "$1" ] || mas_die "could not generate a random password"
  printf '%s' "$s"
}

umask 077
DB_PW=$(random_alnum 32)
WP_PW=$(random_alnum 24)
TMP_FILE=$(mktemp "$MAS_ROOT/.env.local.XXXXXX")
trap 'rm -f "$TMP_FILE"' EXIT

# Passwords reach awk through the environment, not through command-line arguments.
MAS_GEN_DB_PW="$DB_PW" MAS_GEN_WP_PW="$WP_PW" awk '
  /^DB_PASSWORD=change-me$/       { print "DB_PASSWORD=" ENVIRON["MAS_GEN_DB_PW"]; next }
  /^WP_ADMIN_PASSWORD=change-me$/ { print "WP_ADMIN_PASSWORD=" ENVIRON["MAS_GEN_WP_PW"]; next }
  /^WP_ADMIN_USER=change-me$/     { print "WP_ADMIN_USER=aurelia-admin"; next }
  { print }
' "$TEMPLATE" > "$TMP_FILE"

if grep -q 'change-me' "$TMP_FILE"; then
  mas_die ".env.local.example has a change-me value this script does not know how to fill"
fi
chmod 600 "$TMP_FILE"
mv "$TMP_FILE" "$MAS_ENV_FILE"
trap - EXIT

mas_info "Created .env.local (mode 600) with new random passwords. They are not shown here."
mas_info "The WordPress admin password is in .env.local (WP_ADMIN_PASSWORD) when you need it."
