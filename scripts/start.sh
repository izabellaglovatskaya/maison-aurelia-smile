#!/usr/bin/env bash
# Start the local environment: database and user (created if missing), PHP-FPM and Caddy.
# Everything listens on 127.0.0.1 only. Safe to run again: running services are left alone.
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

for cmd in mariadb php-fpm caddy envsubst lsof curl; do
  command -v "$cmd" >/dev/null 2>&1 || mas_die "$cmd is not installed (see README: Requirements)"
done

mas_load_env
DB_PORT=$(mas_db_port)

# The shared Homebrew services must already run, on loopback only.
for port in "$DB_PORT" "$MAS_SMTP_PORT" "$MAS_MAILPIT_UI_PORT"; do
  lsof -nP -iTCP:"$port" -sTCP:LISTEN >/dev/null 2>&1 \
    || mas_die "nothing listens on port $port. Start MariaDB and Mailpit: brew services start mariadb mailpit"
  exposed=$(mas_wildcard_listeners "$port")
  [ -z "$exposed" ] \
    || mas_die "port $port is reachable from the network ($exposed). See README: Shared services"
done

# The Mailpit UI must reject foreign Host headers, or a web page could read captured mail (DNS rebinding).
mas_mailpit_ui_guarded \
  || mas_die "Mailpit accepts a foreign Host header (or does not answer on port $MAS_MAILPIT_UI_PORT). Start it with --allowed-hosts 127.0.0.1,localhost. See README: Shared services"

mas_ensure_db

mkdir -p "$MAS_RUN" "$MAS_PUBLIC"
chmod 700 "$MAS_RUN"
# The placeholder page is only for the time before WordPress is installed. Once WordPress is there
# (wp-load.php), index.php is WordPress's own and is never replaced; scripts/install.sh removes the
# placeholder (only if it is unchanged) before it downloads WordPress.
if [ ! -e "$MAS_PUBLIC/index.php" ] && [ ! -e "$MAS_PUBLIC/wp-load.php" ]; then
  cp "$MAS_ROOT/config/placeholder/index.php" "$MAS_PUBLIC/index.php"
fi

# Render the server configs. Only these four variables are replaced.
export MAS_ROOT MAS_RUN MAS_SITE_PORT MAS_FPM_PORT
# render_config NAME TEMPLATE: write run/NAME and remember its name in CONFIG_CHANGED if the content changed.
render_config() {
  local out="$MAS_RUN/$1" new
  new=$(mktemp "$MAS_RUN/.render.XXXXXX")
  envsubst '${MAS_ROOT} ${MAS_RUN} ${MAS_SITE_PORT} ${MAS_FPM_PORT}' < "$MAS_ROOT/config/$2" > "$new"
  if [ -f "$out" ] && ! cmp -s "$out" "$new"; then
    CONFIG_CHANGED="$CONFIG_CHANGED $1"
  fi
  mv "$new" "$out"
}
CONFIG_CHANGED=""
render_config Caddyfile Caddyfile.tpl
render_config php-fpm.conf php-fpm.conf.tpl
# Which services were already running before this call (they keep the config they started with).
RUNNING_BEFORE=0
if mas_service_alive "$MAS_RUN/caddy.pid" "$(mas_caddy_cmd)" || mas_service_alive "$MAS_RUN/php-fpm.pid" "$(mas_fpm_cmd)"; then
  RUNNING_BEFORE=1
fi

# Services start with a minimal environment, so no value from .env.local reaches them.
CLEAN_ENV=(env -i "PATH=$PATH" "HOME=$HOME" "LANG=${LANG:-en_US.UTF-8}")

# port_busy PORT: true if something already listens on PORT.
port_busy() { lsof -nP -iTCP:"$1" -sTCP:LISTEN >/dev/null 2>&1; }

if mas_service_alive "$MAS_RUN/php-fpm.pid" "$(mas_fpm_cmd)"; then
  mas_info "PHP-FPM is already running."
else
  rm -f "$MAS_RUN/php-fpm.pid"
  ! port_busy "$MAS_FPM_PORT" || mas_die "port $MAS_FPM_PORT is used by another program"
  "${CLEAN_ENV[@]}" php-fpm --fpm-config "$MAS_RUN/php-fpm.conf" \
    || mas_die "PHP-FPM did not start; see run/php-fpm.log"
  mas_info "PHP-FPM started on 127.0.0.1:$MAS_FPM_PORT."
fi

if mas_service_alive "$MAS_RUN/caddy.pid" "$(mas_caddy_cmd)"; then
  mas_info "Caddy is already running."
else
  rm -f "$MAS_RUN/caddy.pid"
  ! port_busy "$MAS_SITE_PORT" || mas_die "port $MAS_SITE_PORT is used by another program"
  nohup "${CLEAN_ENV[@]}" caddy run --config "$MAS_RUN/Caddyfile" --adapter caddyfile \
    --pidfile "$MAS_RUN/caddy.pid" >> "$MAS_RUN/caddy.log" 2>&1 &
  disown
  mas_info "Caddy started on 127.0.0.1:$MAS_SITE_PORT."
fi

# A running Caddy or PHP-FPM keeps the config it started with: say so, with the commands to restart.
if [ -n "$CONFIG_CHANGED" ] && [ "$RUNNING_BEFORE" = 1 ]; then
  mas_info "NOTE: the server config changed (${CONFIG_CHANGED# }) but a running service keeps the old one."
  mas_info "      Restart them: bash scripts/stop.sh && bash scripts/start.sh"
fi

# Wait until the site answers.
for _ in $(seq 1 50); do
  code=$(curl -s -o /dev/null -w '%{http_code}' "http://127.0.0.1:$MAS_SITE_PORT/" || true)
  [ "$code" = "200" ] && break
  sleep 0.2
done
[ "$code" = "200" ] || mas_die "the site does not answer (HTTP $code); see run/caddy.log and run/php-fpm.log"

mas_info "Site:    http://127.0.0.1:$MAS_SITE_PORT/"
mas_info "Mailpit: http://127.0.0.1:$MAS_MAILPIT_UI_PORT/"
mas_info "Stop with: bash scripts/stop.sh"
