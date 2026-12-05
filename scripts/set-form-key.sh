#!/usr/bin/env bash
# Write the booking form's secret key into wp-config.php of an already installed site (Phase 4b, used in Phase 4c):
# the constant MAS_FORM_HMAC_KEY gets the value of FORM_HMAC_KEY from .env.local. A new install gets it from
# scripts/install.sh. Safe to run again: the same key leaves wp-config.php unchanged.
# The key reaches WP-CLI on standard input (scripts/wp/set-form-key.php reads it), never as a command-line argument,
# and is never printed.
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

mas_load_env
[ -n "${FORM_HMAC_KEY:-}" ] \
  || mas_die ".env.local has no FORM_HMAC_KEY. Nothing was changed. Add it with: bash scripts/init-env.sh --add-missing"
CONFIG="$MAS_ROOT/wp-config.php"
[ -f "$CONFIG" ] || mas_die "wp-config.php not found: WordPress is not installed (run bash scripts/install.sh)"

(
  umask 077
  printf '%s\n' "$FORM_HMAC_KEY" \
    | mas_wp eval-file "$MAS_ROOT/scripts/wp/set-form-key.php" "$CONFIG" --skip-wordpress > /dev/null
)
chmod 600 "$CONFIG"
mas_info "The booking form's key is set in wp-config.php (MAS_FORM_HMAC_KEY; the value is not shown)."
