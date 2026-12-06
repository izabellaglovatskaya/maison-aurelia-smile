<?php
/**
 * Maison Aurelia Smile: child theme of Hello Elementor.
 *
 * header.php and footer.php replace Hello Elementor's. Texts and the language switcher: inc/i18n.php.
 * Blocks for the Elementor Shortcode widget: inc/shortcodes.php. The booking form: inc/booking-form.php.
 *
 * @package maison-aurelia-child
 */

defined( 'ABSPATH' ) || exit;

require_once __DIR__ . '/inc/i18n.php';
require_once __DIR__ . '/inc/shortcodes.php';
require_once __DIR__ . '/inc/booking-form.php';
require_once __DIR__ . '/inc/seo.php';
require_once __DIR__ . '/inc/performance.php';

/**
 * A gold divider between two sections: an empty, hidden span printed before every top-level container with the CSS
 * class mas-section (the one before the first section is hidden by the stylesheet). It is a separate element, not a
 * pseudo-element of the section, so it never covers the section's text.
 *
 * @param \Elementor\Element_Base $element The container about to be printed.
 */
function mas_section_divider( $element ) {
	$classes = preg_split( '/\s+/', (string) $element->get_settings( 'css_classes' ), -1, PREG_SPLIT_NO_EMPTY );
	if ( in_array( 'mas-section', $classes, true ) ) {
		echo '<span class="mas-divider" aria-hidden="true"></span>';
	}
}
add_action( 'elementor/frontend/container/before_render', 'mas_section_divider' );

/**
 * A photo far below the top of its page (image widget with the CSS class mas-lazy, e.g. photo 9 on the contact page)
 * is lazy-loaded: WordPress would load the first photo of a page at once, wherever it is.
 *
 * @param string                 $content The widget's HTML.
 * @param \Elementor\Widget_Base $widget  The widget.
 * @return string
 */
function mas_lazy_image_widget( $content, $widget ) {
	if ( 'image' !== $widget->get_name() ) {
		return $content;
	}
	$classes = preg_split( '/\s+/', (string) $widget->get_settings( '_css_classes' ), -1, PREG_SPLIT_NO_EMPTY );
	if ( ! in_array( 'mas-lazy', $classes, true ) ) {
		return $content;
	}
	$content = preg_replace( '/\s(?:loading|fetchpriority)="[^"]*"/', '', $content );
	return preg_replace( '/<img\b/', '<img loading="lazy"', $content, 1 );
}
add_filter( 'elementor/widget/render_content', 'mas_lazy_image_widget', 10, 2 );

/** One menu location. Polylang lets each language have its own menu in this location. */
function mas_child_setup() {
	register_nav_menus( array( 'primary' => 'Primary menu / Menu principal' ) );
}
add_action( 'after_setup_theme', 'mas_child_setup' );

/**
 * Load the self-hosted fonts, the parent stylesheet and the child stylesheet, in this order.
 * Nothing here points to another host: every URL comes from the theme directories.
 */
function mas_child_enqueue_styles() {
	$child_version  = wp_get_theme()->get( 'Version' );
	$parent_version = wp_get_theme( get_template() )->get( 'Version' );

	wp_enqueue_style(
		'maison-aurelia-fonts',
		get_stylesheet_directory_uri() . '/assets/css/fonts.css',
		array(),
		$child_version
	);
	wp_enqueue_style(
		'hello-elementor-parent-style',
		get_template_directory_uri() . '/style.css',
		array(),
		$parent_version
	);
	wp_enqueue_style(
		'maison-aurelia-child',
		get_stylesheet_uri(),
		array( 'hello-elementor-parent-style', 'maison-aurelia-fonts' ),
		$child_version
	);
}
add_action( 'wp_enqueue_scripts', 'mas_child_enqueue_styles', 20 );
