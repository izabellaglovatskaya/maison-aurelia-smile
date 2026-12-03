#!/usr/bin/env bash
# Stop this project's Caddy and PHP-FPM. MariaDB and Mailpit are shared and keep running.
set -euo pipefail
. "$(dirname "$0")/lib/common.sh"

# stop_service NAME PIDFILE EXPECTED: stop the process in PIDFILE only if its command line
# contains EXPECTED, so a stale PID file never stops an unrelated process.
stop_service() {
  local name=$1 pidfile=$2 expected=$3 pid
  if ! mas_service_alive "$pidfile" "$expected"; then
    rm -f "$pidfile"
    mas_info "$name is not running."
    return 0
  fi
  pid=$(cat "$pidfile")
  kill "$pid"
  for _ in $(seq 1 50); do
    kill -0 "$pid" 2>/dev/null || break
    sleep 0.1
  done
  if kill -0 "$pid" 2>/dev/null; then
    mas_die "$name (PID $pid) did not stop"
  fi
  rm -f "$pidfile"
  mas_info "$name stopped."
}

stop_service "Caddy" "$MAS_RUN/caddy.pid" "$(mas_caddy_cmd)"
stop_service "PHP-FPM" "$MAS_RUN/php-fpm.pid" "$(mas_fpm_cmd)"
