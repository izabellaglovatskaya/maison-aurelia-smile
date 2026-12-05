#!/usr/bin/env bash
# Create .env.local from .env.local.example with new random passwords and a new form key.
#   bash scripts/init-env.sh                 create .env.local; refuses to overwrite an existing one
#   bash scripts/init-env.sh --add-missing   add the generated keys an older .env.local lacks (today FORM_HMAC_KEY);
#                                            every other line stays byte-identical, an existing key line is never
#                                            touched
# The file is readable by its owner only. Passwords and keys are never printed.
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

mode=create
case "${1:-}" in
  "") ;;
  --add-missing) mode=add ;;
  *) mas_die "usage: bash scripts/init-env.sh [--add-missing]" ;;
esac
[ $# -le 1 ] || mas_die "usage: bash scripts/init-env.sh [--add-missing]"

TEMPLATE="$MAS_ROOT/.env.local.example"

# random_alnum LENGTH: LENGTH random letters and digits from the system's random source.
# pipefail is off inside: tr is stopped by SIGPIPE once head has enough characters.
random_alnum() {
  local s
  s=$(set +o pipefail; LC_ALL=C tr -dc 'A-Za-z0-9' < /dev/urandom | head -c "$1")
  [ "${#s}" -eq "$1" ] || mas_die "could not generate a random password"
  printf '%s' "$s"
}

# random_hex LENGTH: LENGTH random lowercase hex characters.
random_hex() {
  local s
  s=$(set +o pipefail; LC_ALL=C tr -dc 'a-f0-9' < /dev/urandom | head -c "$1")
  [ "${#s}" -eq "$1" ] || mas_die "could not generate a random key"
  printf '%s' "$s"
}

umask 077

if [ "$mode" = add ]; then
  [ -f "$MAS_ENV_FILE" ] || mas_die ".env.local not found; create it with: bash scripts/init-env.sh"
  if grep -q '^FORM_HMAC_KEY=' "$MAS_ENV_FILE"; then
    mas_info "Nothing to add: .env.local already has every generated key."
    exit 0
  fi
  KEY=$(random_hex 64)
  # Appended in place (the file keeps its mode and its other bytes); a missing final line feed is added first.
  # printf is a shell builtin: the key is never a command-line argument of another process.
  if [ -s "$MAS_ENV_FILE" ] && [ "$(tail -c1 "$MAS_ENV_FILE" | wc -l | tr -d ' ')" = 0 ]; then
    printf '\n' >> "$MAS_ENV_FILE"
  fi
  printf 'FORM_HMAC_KEY=%s\n' "$KEY" >> "$MAS_ENV_FILE"
  chmod 600 "$MAS_ENV_FILE"
  mas_info "Added to .env.local: FORM_HMAC_KEY (a new random key; it is not shown here)."
  exit 0
fi

[ -f "$TEMPLATE" ] || mas_die ".env.local.example not found"
[ ! -e "$MAS_ENV_FILE" ] || mas_die ".env.local already exists; not overwriting it. Delete it first to start over (or add a missing key with --add-missing)."
DB_PW=$(random_alnum 32)
WP_PW=$(random_alnum 24)
FORM_KEY=$(random_hex 64)
TMP_FILE=$(mktemp "$MAS_ROOT/.env.local.XXXXXX")
trap 'rm -f "$TMP_FILE"' EXIT

# Passwords reach awk through the environment, not through command-line arguments.
MAS_GEN_DB_PW="$DB_PW" MAS_GEN_WP_PW="$WP_PW" MAS_GEN_FORM_KEY="$FORM_KEY" awk '
  /^DB_PASSWORD=change-me$/       { print "DB_PASSWORD=" ENVIRON["MAS_GEN_DB_PW"]; next }
  /^WP_ADMIN_PASSWORD=change-me$/ { print "WP_ADMIN_PASSWORD=" ENVIRON["MAS_GEN_WP_PW"]; next }
  /^WP_ADMIN_USER=change-me$/     { print "WP_ADMIN_USER=aurelia-admin"; next }
  /^FORM_HMAC_KEY=change-me$/     { print "FORM_HMAC_KEY=" ENVIRON["MAS_GEN_FORM_KEY"]; next }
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
