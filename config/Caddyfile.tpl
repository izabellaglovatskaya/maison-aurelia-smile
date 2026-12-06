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

	# Security headers on every response. nosniff: browsers trust the Content-Type (the theme's SVG icons stay
	# images). SAMEORIGIN, not DENY: the Elementor editor shows the page in a same-origin frame. Referrer-Policy: other
	# sites get only the origin, never the path. "defer" sets them when the response is written, so they replace the
	# ones WordPress sends on some pages (login, admin): each header is sent once.
	header {
		X-Content-Type-Options nosniff
		X-Frame-Options SAMEORIGIN
		Referrer-Policy strict-origin-when-cross-origin
		# No page of the site uses the camera, the microphone, the location or payments; no embedded page may either.
		Permissions-Policy "camera=(), microphone=(), geolocation=(), payment=(), usb=(), browsing-topics=()"
		defer
	}

	# Content-Security-Policy, exactly one per response (Phase 7):
	#   - public pages: everything from this site only (no other host: the fonts are self-hosted, there are no
	#     external scripts); inline scripts and styles are allowed because WordPress and Elementor print some;
	#   - SVG files under /wp-content/ (R85): opened on their own they are sandboxed, run nothing and load nothing;
	#   - the admin, the login page and the Elementor preview: only the rules that never break the editor (no
	#     framing by other sites, no plugins, no <base> elsewhere).
	@svg path_regexp svg (?i)^/wp-content/.+\.svg$
	@backend {
		path /wp-admin/* /wp-login.php
	}
	@preview {
		query elementor-preview=*
		not path_regexp (?i)^/wp-content/.+\.svg$
	}
	@public {
		not path_regexp (?i)^/wp-content/.+\.svg$
		not path /wp-admin/* /wp-login.php
		not query elementor-preview=*
	}
	# "defer": set when the response is written, so it replaces the policy WordPress sends on the login page.
	header @svg {
		Content-Security-Policy "default-src 'none'; style-src 'unsafe-inline'; sandbox"
		defer
	}
	header @backend {
		Content-Security-Policy "frame-ancestors 'self'; object-src 'none'; base-uri 'self'"
		defer
	}
	header @preview {
		Content-Security-Policy "frame-ancestors 'self'; object-src 'none'; base-uri 'self'"
		defer
	}
	header @public {
		Content-Security-Policy "default-src 'self'; script-src 'self' 'unsafe-inline'; style-src 'self' 'unsafe-inline'; img-src 'self' data:; font-src 'self' data:; connect-src 'self'; frame-src 'self'; frame-ancestors 'self'; form-action 'self'; base-uri 'self'; object-src 'none'"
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
