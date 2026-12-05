<?php
/**
 * Shortcodes for the Elementor Shortcode widget: repeating blocks that live in the theme.
 *   [mas_demo_reviews]  a static grid of demo reviews (every one visibly marked as demo)
 *   [mas_emergency]     the dental emergency block with the fictional phone number
 *   [mas_icon name=""]  a gold service icon (decoration only, hidden from assistive technology)
 * The first two follow the language of the page (or the attribute lang="fr|en").
 *
 * @package maison-aurelia-child
 */

defined( 'ABSPATH' ) || exit;

/** The demo reviews. Invented people and texts; no result is promised. */
function mas_demo_reviews_data() {
	return array(
		'fr' => array(
			array( 'Camille D.', 'Accueil chaleureux et explications claires à chaque étape.' ),
			array( 'Marc L.', 'Une salle d’attente calme et un rendez-vous à l’heure.' ),
			array( 'Sofia R.', 'L’équipe a pris le temps de répondre à toutes mes questions.' ),
		),
		'en' => array(
			array( 'Camille D.', 'Warm welcome and clear explanations at every step.' ),
			array( 'Marc L.', 'A calm waiting room and an appointment on time.' ),
			array( 'Sofia R.', 'The team took the time to answer all my questions.' ),
		),
	);
}

/**
 * [mas_demo_reviews]
 *
 * @param array|string $atts Shortcode attributes.
 * @return string HTML.
 */
function mas_shortcode_demo_reviews( $atts ) {
	$atts = shortcode_atts( array( 'lang' => '' ), $atts, 'mas_demo_reviews' );
	$lang = in_array( $atts['lang'], array( 'fr', 'en' ), true ) ? $atts['lang'] : mas_lang();
	$data = mas_demo_reviews_data();
	$html = '<div class="mas-reviews"><ul class="mas-reviews__list">';
	foreach ( $data[ $lang ] as $review ) {
		$html .= '<li class="mas-review">'
			. '<span class="mas-review__quote" aria-hidden="true"></span>'
			. '<p class="mas-review__demo">' . esc_html( mas_t( 'review_demo', $lang ) ) . '</p>'
			. '<blockquote class="mas-review__text"><p>' . esc_html( $review[1] ) . '</p></blockquote>'
			. '<p class="mas-review__author">' . esc_html( $review[0] ) . '</p>'
			. '</li>';
	}
	$html .= '</ul><p class="mas-reviews__note">' . esc_html( mas_t( 'reviews_note', $lang ) ) . '</p></div>';
	return $html;
}
add_shortcode( 'mas_demo_reviews', 'mas_shortcode_demo_reviews' );

/**
 * [mas_emergency]
 *
 * @param array|string $atts Shortcode attributes.
 * @return string HTML.
 */
function mas_shortcode_emergency( $atts ) {
	$atts = shortcode_atts( array( 'lang' => '' ), $atts, 'mas_emergency' );
	$lang = in_array( $atts['lang'], array( 'fr', 'en' ), true ) ? $atts['lang'] : mas_lang();
	return '<div class="mas-emergency"><div class="mas-emergency__inner">'
		. '<h2 class="mas-emergency__title">' . esc_html( mas_t( 'emergency_h', $lang ) ) . '</h2>'
		. '<p>' . esc_html( mas_t( 'emergency_text', $lang ) ) . '</p>'
		. '<p><a class="mas-button" href="tel:+41220000000">' . esc_html( mas_t( 'emergency_call', $lang ) ) . '</a></p>'
		. '<p class="mas-emergency__note">' . esc_html( mas_t( 'emergency_note', $lang ) ) . '</p>'
		. '</div></div>';
}
add_shortcode( 'mas_emergency', 'mas_shortcode_emergency' );

/** The service icons: each name has its own mask file, assets/icons/NAME.svg. */
function mas_icon_names() {
	return array( 'tooth', 'brush', 'implant', 'sparkle' );
}

/**
 * [mas_icon name="tooth|brush|implant|sparkle"]
 * An empty, hidden span painted with --gold-metal through the icon's mask. Any other name gives nothing.
 *
 * @param array|string $atts Shortcode attributes.
 * @return string HTML.
 */
function mas_shortcode_icon( $atts ) {
	$atts = shortcode_atts( array( 'name' => '' ), $atts, 'mas_icon' );
	$name = is_string( $atts['name'] ) ? $atts['name'] : '';
	if ( ! in_array( $name, mas_icon_names(), true ) ) {
		return '';
	}
	return '<span class="mas-icon mas-icon--' . esc_attr( $name ) . '" aria-hidden="true"></span>';
}
add_shortcode( 'mas_icon', 'mas_shortcode_icon' );

/**
 * [mas_map]
 * The drawn schematic map of the contact page (assets/map-demo.svg, a fictional neighbourhood): a figure with an image
 * and a caption. Nothing is loaded from another server (no map service, no iframe).
 *
 * @return string HTML.
 */
function mas_shortcode_map() {
	$src = get_stylesheet_directory_uri() . '/assets/map-demo.svg';
	return '<figure class="mas-map"><img src="' . esc_url( $src ) . '" alt="' . esc_attr( mas_t( 'map_alt' ) ) . '" width="800" height="480" loading="lazy" decoding="async">'
		. '<figcaption>' . esc_html( mas_t( 'map_caption' ) ) . '</figcaption></figure>';
}
add_shortcode( 'mas_map', 'mas_shortcode_map' );
