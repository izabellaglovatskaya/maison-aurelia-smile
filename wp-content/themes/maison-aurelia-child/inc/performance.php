<?php
/**
 * Speed (Phase 6). Measured with Lighthouse on mobile (docs/perf/):
 *   - the public pages load no script they do not need: they use only Elementor containers, headings, text, images,
 *     buttons and shortcodes, which work without Elementor's frontend scripts (and so without jQuery). The Elementor
 *     editor and its preview keep every script;
 *   - Contact Form 7's script and style are loaded only on the pages that show a form;
 *   - images: only the first image of a page loads early (WordPress gives it fetchpriority="high"); every other image is
 *     lazy-loaded. Elementor's own image loading (which loads the first three images early, and writes loading="lazy"
 *     twice on an image that already has it) is replaced by WordPress's.
 *
 * @package maison-aurelia-child
 */

defined( 'ABSPATH' ) || exit;

/**
 * Whether the request is the Elementor editor or its preview frame, which need every script.
 *
 * @return bool
 */
function mas_perf_is_editor() {
	if ( is_admin() || is_customize_preview() || isset( $_GET['elementor-preview'] ) ) { // phpcs:ignore WordPress.Security.NonceVerification
		return true;
	}
	if ( class_exists( '\Elementor\Plugin' ) && isset( \Elementor\Plugin::$instance ) ) {
		$elementor = \Elementor\Plugin::$instance;
		if ( ( isset( $elementor->preview ) && $elementor->preview->is_preview_mode() )
			|| ( isset( $elementor->editor ) && $elementor->editor->is_edit_mode() ) ) {
			return true;
		}
	}
	return false;
}

/**
 * Whether the current page shows a booking form (a Contact Form 7 shortcode in its content or Elementor data).
 *
 * @return bool
 */
function mas_perf_page_has_form() {
	if ( ! is_singular() ) {
		return false;
	}
	$post = get_queried_object();
	if ( ! $post instanceof WP_Post ) {
		return false;
	}
	$data = (string) get_post_meta( $post->ID, '_elementor_data', true );
	return has_shortcode( $post->post_content, 'contact-form-7' ) || false !== strpos( $data, '[contact-form-7' )
		|| false !== strpos( $data, '[mas_booking_form' );
}

/** Scripts no public page needs, and Contact Form 7's files on pages without a form. */
function mas_perf_dequeue() {
	if ( mas_perf_is_editor() ) {
		return;
	}
	foreach ( array( 'elementor-frontend', 'elementor-frontend-modules', 'elementor-webpack-runtime', 'hello-theme-frontend', 'jquery-ui-core' ) as $handle ) {
		wp_dequeue_script( $handle );
	}
	if ( ! mas_perf_page_has_form() ) {
		wp_dequeue_script( 'contact-form-7' );
		wp_dequeue_script( 'swv' );
		wp_dequeue_style( 'contact-form-7' );
	}
}
// After Elementor (which enqueues its frontend scripts on wp_enqueue_scripts and again in the footer).
add_action( 'wp_enqueue_scripts', 'mas_perf_dequeue', 100 );
add_action( 'wp_print_footer_scripts', 'mas_perf_dequeue', 1 );

/**
 * jQuery is only a dependency of the scripts removed above; nothing else on the public pages asks for it. With them
 * gone, WordPress no longer prints jQuery or jQuery Migrate either.
 */

/** Elementor's image loading is switched off (no database change: the option is read through this filter). */
add_filter( 'pre_option_elementor_optimized_image_loading', static function () {
	return '0';
} );

/** WordPress loads only the first image of the page content early; the next ones are lazy. */
add_filter( 'wp_omit_loading_attr_threshold', static function () {
	return 1;
} );

/**
 * The three fonts of the first screen are preloaded (R130): the text is laid out with them from the start instead of
 * moving when they arrive (font-display: swap). The other two weights are used lower on the pages only.
 */
function mas_perf_preload_fonts() {
	$base = get_stylesheet_directory_uri() . '/assets/fonts/';
	foreach ( array( 'inter-latin-400-normal.woff2', 'inter-latin-600-normal.woff2', 'cormorant-garamond-latin-700-normal.woff2' ) as $file ) {
		printf( '<link rel="preload" href="%s" as="font" type="font/woff2" crossorigin>' . "\n", esc_url( $base . $file ) );
	}
}
add_action( 'wp_head', 'mas_perf_preload_fonts', 1 );
