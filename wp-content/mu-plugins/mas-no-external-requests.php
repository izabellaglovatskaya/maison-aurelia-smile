<?php
/**
 * Plugin Name: Maison Aurelia no external requests
 * Description: Removes what WordPress and Elementor add to public pages that points to other servers (emoji script and CDN, s.w.org hint, Google Fonts, Gravatar).
 *
 * @package maison-aurelia
 */

defined( 'ABSPATH' ) || exit;

/** Emoji: no detection script, no inline styles, no s.w.org image CDN. */
function mas_remove_emoji() {
	remove_action( 'wp_head', 'print_emoji_detection_script', 7 );
	remove_action( 'admin_print_scripts', 'print_emoji_detection_script' );
	remove_action( 'wp_print_styles', 'print_emoji_styles' );
	remove_action( 'admin_print_styles', 'print_emoji_styles' );
	remove_action( 'embed_head', 'print_emoji_detection_script' );
	remove_filter( 'the_content_feed', 'wp_staticize_emoji' );
	remove_filter( 'comment_text_rss', 'wp_staticize_emoji' );
	remove_filter( 'wp_mail', 'wp_staticize_emoji_for_email' );
}
add_action( 'init', 'mas_remove_emoji' );
add_filter( 'emoji_svg_url', '__return_false' );

/**
 * Drop the s.w.org DNS prefetch hint (and any other hint to a host outside this site).
 *
 * @param array  $urls          URLs of the resource hints.
 * @param string $relation_type The hint type (dns-prefetch, preconnect, ...).
 * @return array Only the hints that point to this site's own host.
 */
function mas_filter_resource_hints( $urls, $relation_type ) {
	if ( ! in_array( $relation_type, array( 'dns-prefetch', 'preconnect', 'prefetch', 'prerender' ), true ) ) {
		return $urls;
	}
	$own_host = wp_parse_url( home_url(), PHP_URL_HOST );
	return array_values(
		array_filter(
			$urls,
			function ( $url ) use ( $own_host ) {
				$href = is_array( $url ) ? ( $url['href'] ?? '' ) : $url;
				// WordPress also passes bare host names (fonts.googleapis.com): give every form a scheme.
				if ( 0 === strpos( $href, '//' ) ) {
					$href = 'https:' . $href;
				} elseif ( false === strpos( $href, '://' ) ) {
					$href = 'https://' . $href;
				}
				return wp_parse_url( $href, PHP_URL_HOST ) === $own_host;
			}
		)
	);
}
add_filter( 'wp_resource_hints', 'mas_filter_resource_hints', 10, 2 );

/** Elementor: never load Google Fonts (the fonts are self-hosted in the child theme). */
add_filter( 'elementor/frontend/print_google_fonts', '__return_false' );

/** No avatars from Gravatar. */
add_filter( 'pre_option_show_avatars', '__return_zero' );

/**
 * Drop every script and stylesheet that WordPress, a plugin or the theme enqueues from another host
 * (a returned false makes WordPress skip the tag). Own host and relative URLs are kept. This is a net
 * under the Elementor and resource-hint settings above, on public pages and in the admin.
 *
 * @param string|false $src The script or stylesheet URL.
 * @return string|false The same URL, or false if it points to another host.
 */
function mas_drop_external_src( $src ) {
	if ( ! is_string( $src ) || '' === $src ) {
		return $src;
	}
	$host = wp_parse_url( 0 === strpos( $src, '//' ) ? 'https:' . $src : $src, PHP_URL_HOST );
	if ( empty( $host ) || wp_parse_url( home_url(), PHP_URL_HOST ) === $host ) {
		return $src;
	}
	return false;
}
add_filter( 'style_loader_src', 'mas_drop_external_src' );
add_filter( 'script_loader_src', 'mas_drop_external_src' );

/**
 * Rank Math's structured data uses the Gravatar picture of the administrator as the image of the "Person",
 * a URL on gravatar.com that holds a hash of the administrator's e-mail address. Drop every "image" node
 * that points to Gravatar from the JSON-LD.
 *
 * @param mixed $data The structured data (array of nodes).
 * @return mixed The data without Gravatar images.
 */
function mas_strip_gravatar_images( $data ) {
	if ( ! is_array( $data ) ) {
		return $data;
	}
	foreach ( $data as $key => $value ) {
		if ( 'image' === $key && is_array( $value ) && false !== strpos( (string) wp_json_encode( $value ), 'gravatar.com' ) ) {
			unset( $data[ $key ] );
			continue;
		}
		$data[ $key ] = mas_strip_gravatar_images( $value );
	}
	return $data;
}
add_filter( 'rank_math/json_ld', 'mas_strip_gravatar_images', 99 );
