#!/usr/bin/env bash
# Write the booking form's secret key into wp-config.php of an already installed site (Phase 4b, used in Phase 4c):
# the constant MAS_FORM_HMAC_KEY gets the value of FORM_HMAC_KEY from .env.local. A new install gets it from
# scripts/install.sh. Safe to run again: the same key leaves wp-config.php unchanged (no write, no backup).
# The key reaches WP-CLI on standard input (scripts/wp/set-form-key.php reads it), never as a command-line argument,
# and is never printed.
# R105: when the file changes, the old wp-config.php is first copied to backups/ (mode 600, folder mode 700;
# git-ignored, outside the web root public/), then the new file replaces it atomically (temporary file and rename).
# If no backup can be made, nothing changes.
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

mas_load_env
[ -n "${FORM_HMAC_KEY:-}" ] \
  || mas_die ".env.local has no FORM_HMAC_KEY. Nothing was changed. Add it with: bash scripts/init-env.sh --add-missing"
CONFIG="$MAS_ROOT/wp-config.php"
[ -f "$CONFIG" ] || mas_die "wp-config.php not found: WordPress is not installed (run bash scripts/install.sh)"

BACKUP=$(
  umask 077
  printf '%s\n' "$FORM_HMAC_KEY" \
    | mas_wp eval-file "$MAS_ROOT/scripts/wp/set-form-key.php" "$CONFIG" "$MAS_ROOT/backups" --skip-wordpress
)
chmod 600 "$CONFIG"
if [ -n "$BACKUP" ]; then
  mas_info "Backup of the old wp-config.php: ${BACKUP#"$MAS_ROOT"/} (mode 600; it holds the database password)."
  mas_info "The booking form's key is set in wp-config.php (MAS_FORM_HMAC_KEY; the value is not shown)."
else
  mas_info "wp-config.php already has the booking form's key (MAS_FORM_HMAC_KEY); nothing was written."
fi
