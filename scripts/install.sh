#!/usr/bin/env bash
# First-time WordPress install into the database from .env.local. Run bash scripts/start.sh first.
# Refuses, and changes nothing, if WordPress is already installed (even partly): to start over
# use bash scripts/rebuild.sh.
#
# What it does, all through mas_wp (a clean environment, see scripts/lib/common.sh):
#   - downloads the pinned WordPress (French) into public/ and creates wp-config.php at the repository root;
#   - installs WordPress, French as the site language;
#   - installs Hello Elementor (parent) and activates the tracked child theme;
#   - installs and activates Elementor, Contact Form 7, Polylang and Rank Math (pinned versions);
#   - sets up Polylang (fr default without prefix, en under /en/) and pretty permalinks;
#   - removes WordPress's default content;
#   - switches off tracking, Google Fonts and the set-up wizards;
#   - sets the Elementor kit (palette, fonts) and switches off four Elementor experiments (Phase 3a).
# The booking form's secret key FORM_HMAC_KEY becomes the constant MAS_FORM_HMAC_KEY (stdin, scripts/wp/set-form-key.php).
# Pinned versions: config/versions.sh. Passwords reach WP-CLI on standard input (--prompt) only, and
# WP-CLI's echo of the equivalent command (which contains the password) is thrown away.
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"
. "$MAS_ROOT/config/versions.sh"

for cmd in mariadb curl; do
  command -v "$cmd" >/dev/null 2>&1 || mas_die "$cmd is not installed (see README: Requirements)"
done
mas_load_env
# The booking form's secret key (Phase 4b) must be there before anything changes (the loader checked its format).
[ -n "${FORM_HMAC_KEY:-}" ] \
  || mas_die ".env.local has no FORM_HMAC_KEY (the booking form's secret key). Nothing was changed. Add it with: bash scripts/init-env.sh --add-missing"

CONFIG="$MAS_ROOT/wp-config.php"
CHILD="$MAS_ROOT/wp-content/themes/maison-aurelia-child"

already_installed() {
  mas_info "WordPress is already installed (or an earlier install stopped half way): $1."
  mas_info "Nothing was changed. To start from scratch: bash scripts/rebuild.sh"
  exit 1
}

# 1. Refuse if anything of an installation exists.
[ ! -e "$CONFIG" ] || already_installed "wp-config.php exists"
[ ! -e "$MAS_PUBLIC/wp-includes/version.php" ] || already_installed "WordPress files are in public/"
[ ! -e "$MAS_PUBLIC/wp-load.php" ] || already_installed "WordPress files are in public/"

# 2. The services must run: the site answers, and the database can be read.
code=$(curl -s -o /dev/null -w '%{http_code}' --noproxy '*' --connect-timeout 3 --max-time 10 "$SITE_URL/" || true)
[ "$code" = "200" ] || mas_die "the site does not answer at $SITE_URL/ (HTTP ${code:-none}). Start the services first: bash scripts/start.sh"
# Caddy must run the config with the /wp-content/ rules (it answers 403 there). An old config that is
# still running would make every /wp-content/ file a 404 after the install.
code=$(curl -s -o /dev/null -w '%{http_code}' --noproxy '*' --connect-timeout 3 --max-time 10 "$SITE_URL/wp-content/" || true)
[ "$code" = "403" ] || mas_die "Caddy runs an old config (/wp-content/ answered HTTP ${code:-none}, expected 403). Nothing was changed. Restart it: bash scripts/stop.sh && bash scripts/start.sh"
tables=$(printf '%s\n' "SELECT COUNT(*) FROM information_schema.tables WHERE table_schema='$MAS_DB_NAME';" | mas_admin_sql) \
  || mas_die "cannot read the database server (is MariaDB running?)"
[ "$tables" = "0" ] || already_installed "the database $MAS_DB_NAME already has $tables tables"

# 3. Only the tracked pieces and the Phase 1 placeholder may be present.
[ -f "$CHILD/style.css" ] && [ -f "$CHILD/functions.php" ] || mas_die "the child theme is missing in wp-content/themes/maison-aurelia-child"
mkdir -p "$MAS_PUBLIC"
for entry in "$MAS_PUBLIC"/* "$MAS_PUBLIC"/.[!.]*; do
  [ -e "$entry" ] || continue
  [ "$entry" = "$MAS_PUBLIC/index.php" ] && cmp -s "$entry" "$MAS_ROOT/config/placeholder/index.php" && continue
  mas_die "public/ holds something that is not WordPress's placeholder ($(basename "$entry")); not touching it"
done
mkdir -p "$MAS_ROOT/wp-content/plugins" "$MAS_ROOT/wp-content/uploads" "$MAS_ROOT/wp-content/languages"

# 4. WordPress core. The unchanged placeholder page is replaced by WordPress's own index.php.
mas_info "Downloading WordPress $MAS_WP_VERSION (fr_FR) ..."
rm -f "$MAS_PUBLIC/index.php"
mas_wp core download --version="$MAS_WP_VERSION" --locale=fr_FR --skip-content

# 5. wp-config.php at the repository root, born with mode 600 (umask 077) and set to 600 again.
# --prompt=dbpass reads the password from stdin. WP-CLI then prints the equivalent command, password
# included, to standard output: that output is discarded (stderr, with real errors, is kept).
mas_info "Creating wp-config.php ..."
(
  umask 077
  printf '%s\n' "$DB_PASSWORD" | mas_wp config create --dbname="$DB_NAME" --dbuser="$DB_USER" \
    --dbhost="$DB_HOST" --dbcharset=utf8mb4 --skip-salts --config-file="$CONFIG" --prompt=dbpass > /dev/null
  mas_wp config shuffle-salts > /dev/null
  # set_const NAME VALUE [raw]: add a constant (raw: VALUE is PHP code).
  set_const() {
    if [ "${3:-}" = raw ]; then
      mas_wp config set "$1" "$2" --type=constant --raw > /dev/null
    else
      mas_wp config set "$1" "$2" --type=constant > /dev/null
    fi
  }
  set_const WP_ENVIRONMENT_TYPE local
  set_const WP_HOME "$SITE_URL"
  set_const WP_SITEURL "$SITE_URL"
  set_const WP_CONTENT_DIR "__DIR__ . '/wp-content'" raw
  set_const WP_CONTENT_URL "$SITE_URL/wp-content"
  set_const DISALLOW_FILE_EDIT true raw
  set_const AUTOMATIC_UPDATER_DISABLED true raw
  set_const MAS_SMTP_HOST "$SMTP_HOST"
  set_const MAS_SMTP_PORT "$SMTP_PORT" raw
  # No outgoing HTTP request from WordPress anywhere (web, cron, WP-CLI hooks). Under WP-CLI only, the
  # three wordpress.org hosts that installs and language packs need are accessible; the web side has none.
  set_const WP_HTTP_BLOCK_EXTERNAL true raw
  # No cookie: Polylang's language cookie (pll_language) is not needed, the language is in the URL and the browser
  # language is not used. With it off, public pages set no cookie at all (README, "Cookies").
  set_const PLL_COOKIE false raw
  # The booking form's secret key (Phase 4b): read from standard input by a PHP helper, never a command-line argument.
  printf '%s\n' "$FORM_HMAC_KEY" \
    | mas_wp eval-file "$MAS_ROOT/scripts/wp/set-form-key.php" "$CONFIG" --skip-wordpress > /dev/null
  set_const WP_ACCESSIBLE_HOSTS "( defined( 'WP_CLI' ) && WP_CLI ) ? 'api.wordpress.org,downloads.wordpress.org,translate.wordpress.org' : ''" raw
)
chmod 600 "$CONFIG"

# 6. Install WordPress. Same stdin rule for the admin password.
mas_info "Installing WordPress ..."
printf '%s\n' "$WP_ADMIN_PASSWORD" | mas_wp core install --url="$SITE_URL" --title="$SITE_TITLE" \
  --admin_user="$WP_ADMIN_USER" --admin_email="$WP_ADMIN_EMAIL" --skip-email \
  --skip-plugins --skip-themes --prompt=admin_password > /dev/null
mas_wp language core install fr_FR --skip-plugins --skip-themes
# The downloaded package is already French, so WP-CLI would call fr_FR "already active" and write nothing:
# store the site language explicitly.
mas_wp option update WPLANG fr_FR --skip-plugins --skip-themes

# 7. Remove the default content of this fresh install (and nothing else exists yet).
mas_info "Removing the default content ..."
ids=$(mas_wp post list --post_type=any --post_status=any --format=ids --skip-plugins --skip-themes)
if [ -n "$ids" ]; then
  IFS=' ' read -r -a id_list <<< "$ids"
  mas_wp post delete "${id_list[@]}" --force --skip-plugins --skip-themes
fi
cids=$(mas_wp comment list --format=ids --skip-plugins --skip-themes)
if [ -n "$cids" ]; then
  IFS=' ' read -r -a cid_list <<< "$cids"
  mas_wp comment delete "${cid_list[@]}" --force --skip-plugins --skip-themes
fi
mas_wp option update wp_page_for_privacy_policy 0 --skip-plugins --skip-themes

# 8. Themes: pinned Hello Elementor, then the tracked child theme (already in wp-content/themes).
mas_info "Installing the themes ..."
mas_wp theme install hello-elementor --version="$MAS_HELLO_VERSION" --force
mas_wp theme activate maison-aurelia-child

# 9. Plugins: only these four, pinned, from wordpress.org (through the WP-CLI cache).
mas_info "Installing the plugins ..."
mas_wp plugin install elementor --version="$MAS_ELEMENTOR_VERSION" --force
mas_wp plugin install contact-form-7 --version="$MAS_CF7_VERSION" --force
mas_wp plugin install polylang --version="$MAS_POLYLANG_VERSION" --force
mas_wp plugin install seo-by-rank-math --version="$MAS_RANKMATH_VERSION" --force
mas_wp plugin activate elementor contact-form-7 polylang seo-by-rank-math
mas_wp language plugin install --all fr_FR
mas_wp language theme install --all fr_FR

# 10. Polylang, permalinks, and no tracking or wizards.
mas_info "Configuring Polylang, permalinks and the plugins ..."
mas_wp eval-file "$MAS_ROOT/scripts/wp/polylang-setup.php"
mas_wp eval-file "$MAS_ROOT/scripts/wp/plugin-settings.php"
mas_wp eval-file "$MAS_ROOT/scripts/wp/elementor-kit.php"
mas_wp rewrite structure '/%postname%/'
mas_wp rewrite flush
chmod 600 "$CONFIG"

mas_wp core is-installed || mas_die "WordPress does not report itself as installed"
mas_info "WordPress $MAS_WP_VERSION is installed."
mas_info "Site:  $SITE_URL/  (English: $SITE_URL/en/)"
mas_info "Admin: $SITE_URL/wp-admin/  (user $WP_ADMIN_USER, password in .env.local)"
