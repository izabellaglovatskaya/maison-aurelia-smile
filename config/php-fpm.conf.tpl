; PHP-FPM for Maison Aurelia Smile. Template: scripts/start.sh renders it into run/php-fpm.conf.
; Local only: listens on 127.0.0.1 (port from MAS_FPM_PORT) and accepts connections from 127.0.0.1 only.
[global]
pid = "${MAS_RUN}/php-fpm.pid"
error_log = "${MAS_RUN}/php-fpm.log"
daemonize = yes

[maison-aurelia]
listen = 127.0.0.1:${MAS_FPM_PORT}
listen.allowed_clients = 127.0.0.1
pm = dynamic
pm.max_children = 8
pm.start_servers = 2
pm.min_spare_servers = 1
pm.max_spare_servers = 4
catch_workers_output = yes
; Workers get a clean environment: nothing from the shell that started them (no secrets).
clear_env = yes
php_admin_value[error_log] = "${MAS_RUN}/php-error.log"
php_admin_flag[log_errors] = on
php_admin_flag[display_errors] = off
