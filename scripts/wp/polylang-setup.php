<?php
/**
 * Polylang set-up, run by scripts/install.sh with `wp eval-file` (Polylang has no WP-CLI commands).
 *
 * Languages: French (default, no /fr/ prefix) and English (/en/). The language comes from the
 * directory in the URL; the visitor's browser language is not used to redirect.
 * Safe to run again: an existing language is kept.
 */

if ( ! function_exists( 'PLL' ) || ! isset( PLL()->model->languages ) ) {
	WP_CLI::error( 'Polylang is not active (or too old: this script needs Polylang 3.8 or newer).' );
}

$languages = PLL()->model->languages;
$wanted    = array(
	array(
		'name'       => 'Français',
		'slug'       => 'fr',
		'locale'     => 'fr_FR',
		'rtl'        => 0,
		'term_group' => 0,
		'flag'       => 'fr',
	),
	array(
		'name'       => 'English',
		'slug'       => 'en',
		'locale'     => 'en_GB',
		'rtl'        => 0,
		'term_group' => 1,
		'flag'       => 'gb',
	),
);

foreach ( $wanted as $language ) {
	if ( $languages->get( $language['slug'] ) ) {
		WP_CLI::log( 'Polylang: language ' . $language['slug'] . ' exists.' );
		continue;
	}
	$result = $languages->add( $language );
	if ( is_wp_error( $result ) ) {
		WP_CLI::error( 'Polylang: could not add ' . $language['slug'] . ': ' . $result->get_error_message() );
	}
	WP_CLI::log( 'Polylang: language ' . $language['slug'] . ' added.' );
}

$settings = array(
	'default_lang' => 'fr',
	'hide_default' => true,
	'force_lang'   => 1,
	'rewrite'      => 1,
	'browser'      => false,
	// The URL of a language's static front page is the language home (/en/), not the page name (/en/home/).
	'redirect_lang' => true,
	// Photos have a language: the English page uses the English translation of each photo, with its own alt text
	// (scripts/wp/content.php creates both from content/media/media.json).
	'media_support' => true,
);
foreach ( $settings as $key => $value ) {
	$result = PLL()->options->set( $key, $value );
	// Options::set() always returns a WP_Error object; it is empty when the value was accepted.
	if ( $result->has_errors() ) {
		WP_CLI::error( 'Polylang: could not set ' . $key . ': ' . $result->get_error_message() );
	}
}
PLL()->options->save();
WP_CLI::success( 'Polylang: fr (default, no prefix) and en (/en/).' );
