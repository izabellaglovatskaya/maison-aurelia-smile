# Shared helpers for the project scripts. Source it from bash:  . "$ROOT/scripts/lib/common.sh"
# Works with the macOS system bash (3.2).

MAS_ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)
MAS_ENV_FILE="$MAS_ROOT/.env.local"
MAS_RUN="$MAS_ROOT/run"
MAS_PUBLIC="$MAS_ROOT/public"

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
  DB_NAME DB_USER DB_PASSWORD DB_HOST SMTP_HOST SMTP_PORT BOOKING_TO_EMAIL"

mas_die() { echo "Error: $*" >&2; exit 1; }
mas_info() { echo "$*"; }

# mas_load_env: read .env.local without executing it, export its values and check them.
# Lines are KEY=VALUE; one pair of surrounding single or double quotes is removed.
mas_load_env() {
  [ -f "$MAS_ENV_FILE" ] || mas_die ".env.local not found. Create it with: bash scripts/init-env.sh"

  local line key value placeholders="" seen=" "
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

  [ -z "$placeholders" ] || mas_die ".env.local still has the change-me placeholder in:$placeholders"

  local required
  for required in SITE_URL DB_NAME DB_USER DB_PASSWORD DB_HOST \
    WP_ADMIN_USER WP_ADMIN_PASSWORD WP_ADMIN_EMAIL SMTP_HOST SMTP_PORT; do
    eval "[ -n \"\${$required:-}\" ]" || mas_die ".env.local: $required is missing or empty"
  done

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
