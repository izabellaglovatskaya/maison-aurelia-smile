# Caddy for Maison Aurelia Smile. Template: scripts/start.sh renders it into run/Caddyfile.
# Local only: listens on 127.0.0.1 (ports from MAS_SITE_PORT and MAS_FPM_PORT), plain HTTP, no admin API.
{
	admin off
	auto_https off
	persist_config off
}

http://127.0.0.1:${MAS_SITE_PORT}, http://localhost:${MAS_SITE_PORT} {
	bind 127.0.0.1
	root * "${MAS_ROOT}/public"
	encode zstd gzip

	# Browsers must trust the Content-Type and never sniff (e.g. the theme's SVG icons stay images). "defer" sets the
	# header when the response is written, so it replaces the one WordPress sends on some pages: never twice.
	header {
		X-Content-Type-Options nosniff
		defer
	}

	# wp-content/ lives next to public/ (WP_CONTENT_DIR). Nothing PHP is ever run or shown from there:
	# uploads, plugins, themes and mu-plugins answer 403 for .php, .phtml and .phar (any case, any
	# path info such as x.php/extra, and a directory that holds an index.php).
	@wpcontent_code {
		path /wp-content/*
		path_regexp wpcontent_code (?i)(\.(php[0-9]?|phtml|phar)(/|$)|/$)
	}
	handle @wpcontent_code {
		respond 403
	}
	# Static files from wp-content/ (the /wp-content prefix is stripped). Dot files and logs stay hidden.
	handle_path /wp-content/* {
		root * "${MAS_ROOT}/wp-content"
		file_server {
			hide .* *.log
		}
	}

	handle {
		php_fastcgi 127.0.0.1:${MAS_FPM_PORT}
		file_server
	}
}
