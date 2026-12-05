# Shared helpers for the project scripts. Source it from bash:  . "$ROOT/scripts/lib/common.sh"
# Works with the macOS system bash (3.2).

# BSD grep reads extra options from GREP_OPTIONS (-v would turn every check upside down):
# a value inherited from the caller must never change the checks below.
unset GREP_OPTIONS

MAS_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
MAS_ENV_FILE="$MAS_ROOT/.env.local"
MAS_RUN="$MAS_ROOT/run"
MAS_PUBLIC="$MAS_ROOT/public"

# PHP and WP-CLI (the phar), by absolute path. Assigned here and never read from the environment:
# an exported MAS_PHP_BIN, MAS_WP_BIN or WP_CLI_PHP changes nothing.
MAS_PHP_BIN="/opt/homebrew/bin/php"
MAS_WP_BIN="/opt/homebrew/bin/wp"
# The working directory of every WP-CLI call: it holds wp-cli.yml, so WP-CLI's upward search for
# wp-cli.yml / wp-cli.local.yml stops here and never reaches the caller's directory or a parent.
MAS_WP_CWD="$MAS_ROOT/config"
# WP-CLI download cache (WordPress, plugins, themes, language packs): a fixed, git-ignored directory
# of the repository. The WP_CLI_CACHE_DIR of the caller is never used.
MAS_WP_CACHE="$MAS_ROOT/.cache/wp-cli"

# The only database and user these scripts may create or delete.
MAS_DB_NAME="maison_aurelia"
MAS_DB_USER="maison_aurelia"
MAS_DB_USER_HOST="127.0.0.1"

MAS_SITE_PORT=8090
MAS_FPM_PORT=9090
MAS_SMTP_PORT=1025
MAS_MAILPIT_UI_PORT=8025

# The only keys .env.local may contain (each exactly once). Keep .env.local.example in sync.
MAS_ENV_KEYS="SITE_URL SITE_TITLE WP_ADMIN_USER WP_ADMIN_PASSWORD WP_ADMIN_EMAIL
  DB_NAME DB_USER DB_PASSWORD DB_HOST SMTP_HOST SMTP_PORT BOOKING_TO_EMAIL FORM_HMAC_KEY"

mas_die() { echo "Error: $*" >&2; exit 1; }
mas_info() { echo "$*"; }

# mas_valid_format KIND VALUE: true if VALUE has the format of KIND (title, user or email).
# Works on bytes (LC_ALL=C), so the result does not depend on the locale: each allowed French
# letter (two UTF-8 bytes) is replaced by one ASCII letter, so lengths count characters; the rest
# must be plain ASCII. Anything else (other bytes, quotes, shell characters) is refused.
MAS_FRENCH_LETTERS='à|â|ä|ç|é|è|ê|ë|î|ï|ô|ö|ù|û|ü|ÿ|œ|æ|À|Â|Ä|Ç|É|È|Ê|Ë|Î|Ï|Ô|Ö|Ù|Û|Ü|Ÿ|Œ|Æ'
mas_valid_format() {
  local flat=$2 re max=100 min=1 bytes
  case "$2" in *$'\n'*) return 1 ;; esac  # grep works per line: a second line would slip through
  case "$1" in
    title)
      flat=$(printf '%s' "$2" | LC_ALL=C sed -E "s/$MAS_FRENCH_LETTERS/a/g")
      re='^[A-Za-z0-9]([A-Za-z0-9 .,-]*[A-Za-z0-9.,-])?$' ;;
    user) re='^[A-Za-z0-9][A-Za-z0-9._-]*$'; max=60 ;;
    email)
      re='^[A-Za-z0-9][A-Za-z0-9._+-]*@[A-Za-z0-9][A-Za-z0-9.-]*\.[A-Za-z]{2,}$'; min=6
      case "$flat" in *..*) return 1 ;; esac ;;
    *) return 1 ;;  # unknown kind: fail closed
  esac
  bytes=$(printf '%s' "$flat" | LC_ALL=C wc -c)
  [ "$bytes" -ge "$min" ] && [ "$bytes" -le "$max" ] || return 1
  printf '%s' "$flat" | LC_ALL=C grep -qE "$re"
}

# mas_load_env: read .env.local without executing it, export its values and check them.
# Lines are KEY=VALUE; one pair of surrounding single or double quotes is removed.
mas_load_env() {
  [ -f "$MAS_ENV_FILE" ] || mas_die ".env.local not found. Create it with: bash scripts/init-env.sh"

  local line key value placeholders="" seen=" "
  # The file is the only source: nothing inherited from the caller's environment may count.
  unset $MAS_ENV_KEYS
  # Again here, in case the caller set GREP_OPTIONS after sourcing this file (see the top).
  unset GREP_OPTIONS
  while IFS= read -r line || [ -n "$line" ]; do
    case "$line" in '' | '#'*) continue ;; esac
    case "$line" in
      *=*) ;;
      *) mas_die ".env.local: line without '=' (expected KEY=VALUE)" ;;
    esac
    key=${line%%=*}
    value=${line#*=}
    printf '%s' "$key" | grep -qE '^[A-Z][A-Z0-9_]*$' || mas_die ".env.local: invalid key name"
    # Only the listed keys: a line such as PATH=... must not change the script's environment.
    case " $(echo $MAS_ENV_KEYS) " in
      *" $key "*) ;;
      *) mas_die ".env.local: unknown key $key" ;;
    esac
    # A later line must never silently override an earlier one.
    case "$seen" in
      *" $key "*) mas_die ".env.local: key $key is given twice" ;;
    esac
    seen="$seen$key "
    case "$value" in
      \"*\") value=${value#\"}; value=${value%\"} ;;
      \'*\') value=${value#\'}; value=${value%\'} ;;
    esac
    [ "$value" = "change-me" ] && placeholders="$placeholders $key"
    export "$key=$value"
  done < "$MAS_ENV_FILE"

  # FORM_HMAC_KEY (Phase 4b, the booking form's secret key) is optional here: older files work for the scripts that do
  # not need it (install.sh and set-form-key.sh require it). When present it must be 64 lowercase hex characters; the
  # value is never shown.
  case "$seen" in
    *" FORM_HMAC_KEY "*)
      printf '%s' "${FORM_HMAC_KEY:-}" | LC_ALL=C grep -qE '^[a-f0-9]{64}$' \
        || mas_die ".env.local: FORM_HMAC_KEY has an invalid format (allowed: exactly 64 lowercase hex characters 0-9 a-f; delete the line and run: bash scripts/init-env.sh --add-missing)" ;;
  esac

  [ -z "$placeholders" ] || mas_die ".env.local still has the change-me placeholder in:$placeholders"

  local required
  for required in SITE_URL SITE_TITLE BOOKING_TO_EMAIL DB_NAME DB_USER DB_PASSWORD DB_HOST \
    WP_ADMIN_USER WP_ADMIN_PASSWORD WP_ADMIN_EMAIL SMTP_HOST SMTP_PORT; do
    [ -n "${!required:-}" ] || mas_die ".env.local: $required is missing or empty"
  done

  # Title, admin user and e-mail addresses end up in WordPress and in mail headers: strict formats.
  mas_valid_format title "$SITE_TITLE" || mas_die ".env.local: SITE_TITLE has an invalid format (allowed: 1-100 characters; letters A-Z a-z, French letters such as é à ç œ, digits, space . , - ; first character a letter or digit; no trailing space)"
  mas_valid_format user "$WP_ADMIN_USER" || mas_die ".env.local: WP_ADMIN_USER has an invalid format (allowed: 1-60 ASCII letters, digits . _ - ; first character a letter or digit)"
  mas_valid_format email "$WP_ADMIN_EMAIL" || mas_die ".env.local: WP_ADMIN_EMAIL has an invalid format (allowed: 6-100 ASCII characters, form local@domain.tld; letters, digits . _ + - ; no double dots)"
  mas_valid_format email "$BOOKING_TO_EMAIL" || mas_die ".env.local: BOOKING_TO_EMAIL has an invalid format (allowed: 6-100 ASCII characters, form local@domain.tld; letters, digits . _ + - ; no double dots)"

  # Local-only values are fixed.
  [ "$SITE_URL" = "http://127.0.0.1:$MAS_SITE_PORT" ] \
    || mas_die "SITE_URL must be exactly http://127.0.0.1:$MAS_SITE_PORT"
  [ "$SMTP_HOST" = "127.0.0.1" ] || mas_die "SMTP_HOST must be exactly 127.0.0.1"
  [ "$SMTP_PORT" = "$MAS_SMTP_PORT" ] || mas_die "SMTP_PORT must be exactly $MAS_SMTP_PORT"
  [ "$DB_NAME" = "$MAS_DB_NAME" ] || mas_die "DB_NAME must be $MAS_DB_NAME; these scripts manage no other database"
  [ "$DB_USER" = "$MAS_DB_USER" ] || mas_die "DB_USER must be $MAS_DB_USER; these scripts manage no other user"
  printf '%s' "$DB_HOST" | grep -qE '^127\.0\.0\.1:[0-9]{1,5}$' \
    || mas_die "DB_HOST must be 127.0.0.1:PORT (local TCP only)"
  # Letters and digits only: the password is placed inside SQL and config files.
  printf '%s' "$DB_PASSWORD" | grep -qE '^[A-Za-z0-9]{24,}$' \
    || mas_die "DB_PASSWORD must be at least 24 letters and digits (run scripts/init-env.sh for a new file)"
}

# mas_db_port: the TCP port from DB_HOST.
mas_db_port() { echo "${DB_HOST##*:}"; }

# mas_admin_sql: run SQL from stdin as the MariaDB administrator (the macOS user, through the
# Unix socket). MAS_DB_ADMIN_SOCKET selects another socket (used by the isolated test server).
# Passwords go through stdin, never through command-line arguments.
mas_admin_sql() {
  if [ -n "${MAS_DB_ADMIN_SOCKET:-}" ]; then
    mariadb --protocol=socket --socket="$MAS_DB_ADMIN_SOCKET" --batch --skip-column-names
  else
    mariadb --protocol=socket --batch --skip-column-names
  fi
}

# mas_ensure_db: create the database and its user if missing, and set the user's password
# from .env.local. Never deletes anything.
mas_ensure_db() {
  mas_admin_sql <<SQL || mas_die "could not create the database (is MariaDB running? brew services start mariadb)"
CREATE DATABASE IF NOT EXISTS \`$MAS_DB_NAME\` CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci;
CREATE USER IF NOT EXISTS '$MAS_DB_USER'@'$MAS_DB_USER_HOST' IDENTIFIED BY '$DB_PASSWORD';
ALTER USER '$MAS_DB_USER'@'$MAS_DB_USER_HOST' IDENTIFIED BY '$DB_PASSWORD';
GRANT ALL PRIVILEGES ON \`$MAS_DB_NAME\`.* TO '$MAS_DB_USER'@'$MAS_DB_USER_HOST';
SQL
}

# Exact command-line text of this project's services, so a PID reused by another program
# (for example another project's PHP-FPM) is never taken for ours.
mas_caddy_cmd() { echo "caddy run --config $MAS_RUN/Caddyfile --adapter"; }
mas_fpm_cmd() { echo "php-fpm: master process ($MAS_RUN/php-fpm.conf)"; }

# mas_service_alive PIDFILE EXPECTED: true if PIDFILE holds the PID of a running process whose
# command line contains the fixed string EXPECTED.
mas_service_alive() {
  [ -f "$1" ] || return 1
  local pid
  pid=$(cat "$1" 2>/dev/null)
  printf '%s' "$pid" | grep -qE '^[0-9]+$' || return 1
  kill -0 "$pid" 2>/dev/null || return 1
  ps -p "$pid" -o command= 2>/dev/null | grep -qF -- "$2"
}

# mas_wildcard_listeners PORT: print listeners on PORT that are not loopback addresses.
mas_wildcard_listeners() {
  lsof -nP -iTCP:"$1" -sTCP:LISTEN 2>/dev/null \
    | awk 'NR > 1 { print $9 }' | sort -u | grep -vE "^(127\.0\.0\.1|\[::1\]):$1$" || true
}

# mas_mailpit_ui_guarded: true only if the Mailpit web UI answers 403 to a foreign Host header
# (DNS rebinding protection, mailpit --allowed-hosts) and 200 to a normal request. Prints nothing.
# --noproxy '*': ask Mailpit itself even if http_proxy / ALL_PROXY is set.
mas_mailpit_ui_guarded() {
  local url="http://127.0.0.1:$MAS_MAILPIT_UI_PORT/" foreign normal
  foreign=$(curl -s -o /dev/null -w '%{http_code}' --noproxy '*' --connect-timeout 2 --max-time 3 \
    -H "Host: dns-rebinding.invalid" "$url" 2>/dev/null) || true
  normal=$(curl -s -o /dev/null -w '%{http_code}' --noproxy '*' --connect-timeout 2 --max-time 3 "$url" 2>/dev/null) || true
  [ "$foreign" = "403" ] && [ "$normal" = "200" ]
}

# mas_wp ARGS...: run WP-CLI with a clean environment. Standard input is passed through, the exit
# status is returned. Passwords go through stdin with --prompt (printf is a builtin, so they are
# not visible in ps):  printf '%s\n' "$DB_PASSWORD" | mas_wp config create ... --prompt=dbpass
# Refuses (without printing the argument) a password option or the value of a known secret.
# Only the variables listed below reach PHP, WP-CLI and the MySQL client; HOME is an empty
# directory of ours, WP_CLI_CONFIG_PATH is the tracked config/wp-cli.yml, and the working
# directory is MAS_WP_CWD, so no config file of the caller is read. WP_CLI_CACHE_DIR is the fixed
# .cache/wp-cli of the repository (downloads are reused between runs).
mas_wp() {
  local bin arg secret home="$MAS_RUN/wp-cli-home"
  for bin in MAS_PHP_BIN MAS_WP_BIN; do
    case "${!bin}" in
      /*) ;;
      *) mas_die "$bin must be an absolute path" ;;
    esac
    [ -f "${!bin}" ] && [ -x "${!bin}" ] || mas_die "$bin is not an executable file"
  done
  for arg in "$@"; do
    case "$arg" in
      --dbpass | --dbpass=* | --admin_password | --admin_password=* | --user_pass | --user_pass=* \
        | --password | --password=*)
        mas_die "mas_wp: a password option is not allowed; pass the password on stdin with --prompt" ;;
    esac
    for secret in DB_PASSWORD WP_ADMIN_PASSWORD FORM_HMAC_KEY; do
      # In-process comparison: the secret is never an argument of another command.
      [ -n "${!secret:-}" ] || continue
      case "$arg" in *"${!secret}"*) mas_die "mas_wp: an argument contains a secret; use stdin with --prompt" ;; esac
    done
  done
  mkdir -p "$home" "$MAS_WP_CACHE" && chmod 700 "$home" "$MAS_WP_CACHE" || mas_die "mas_wp: cannot prepare $home and $MAS_WP_CACHE"
  (
    cd "$MAS_WP_CWD" || exit 1
    exec /usr/bin/env -i \
      PATH="/opt/homebrew/bin:/usr/bin:/bin:/usr/sbin:/sbin" \
      HOME="$home" \
      LC_ALL="C.UTF-8" \
      WP_CLI_CACHE_DIR="$MAS_WP_CACHE" \
      WP_CLI_CONFIG_PATH="$MAS_WP_CWD/wp-cli.yml" \
      WP_CLI_DISABLE_AUTO_CHECK_UPDATE=1 \
      "$MAS_PHP_BIN" "$MAS_WP_BIN" --path="$MAS_PUBLIC" "$@"
  )
}
