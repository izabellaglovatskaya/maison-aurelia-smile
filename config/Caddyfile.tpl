# Caddy for Maison Aurelia Smile. Template: scripts/start.sh renders it into run/Caddyfile.
# Local only: listens on 127.0.0.1:8090, plain HTTP, no admin API.
{
	admin off
	auto_https off
	persist_config off
}

http://127.0.0.1:8090, http://localhost:8090 {
	bind 127.0.0.1
	root * "${MAS_ROOT}/public"
	encode zstd gzip
	php_fastcgi 127.0.0.1:9090
	file_server
}
