<?php
/**
 * SEO (Phase 5), on top of Rank Math and Polylang:
 *   - hreflang: Polylang writes fr and en; x-default is added and points to the French version (the default language);
 *   - structured data: Rank Math's knowledge-graph node (Person / Organization) becomes a Dentist with the clinic's
 *     fictional data, the same as the site shows (address, phone, email, opening hours), and a price range in CHF.
 * The page titles and descriptions are Rank Math's own fields, filled from content/pages/*.json by content.sh import.
 *
 * @package maison-aurelia-child
 */

defined( 'ABSPATH' ) || exit;

/** The clinic's fictional contact data (the theme strings and the contact page show the same). */
const MAS_CLINIC_PHONE = '+41 22 000 00 00';
const MAS_CLINIC_EMAIL = 'contact@example.com';

/**
 * Adds hreflang="x-default" for the French version, the site's default language.
 *
 * @param array $hreflangs hreflang code => URL, as Polylang prints them.
 * @return array
 */
function mas_seo_hreflang_x_default( $hreflangs ) {
	if ( is_array( $hreflangs ) && ! empty( $hreflangs['fr'] ) && ! isset( $hreflangs['x-default'] ) ) {
		$hreflangs['x-default'] = $hreflangs['fr'];
	}
	return $hreflangs;
}
add_filter( 'pll_rel_hreflang_attributes', 'mas_seo_hreflang_x_default' );

/**
 * The Dentist node of the structured data, in the page language.
 *
 * @param string $id   The node's @id (kept, so the other nodes still refer to it).
 * @param string $lang fr or en.
 * @return array
 */
function mas_seo_dentist( $id, $lang ) {
	$url = function_exists( 'pll_home_url' ) ? pll_home_url( $lang ) : home_url( '/' );
	return array(
		'@type'                     => 'Dentist',
		'@id'                       => $id,
		'name'                      => get_bloginfo( 'name' ),
		'url'                       => $url,
		'description'               => mas_t( 'tagline', $lang ),
		'telephone'                 => MAS_CLINIC_PHONE,
		'email'                     => MAS_CLINIC_EMAIL,
		'address'                   => array(
			'@type'           => 'PostalAddress',
			'streetAddress'   => mas_t( 'address_line_1', $lang ),
			'postalCode'      => '1200',
			'addressLocality' => 'Genève',
			'addressCountry'  => 'CH',
		),
		'openingHoursSpecification' => array(
			array(
				'@type'     => 'OpeningHoursSpecification',
				'dayOfWeek' => array( 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday' ),
				'opens'     => '08:00',
				'closes'    => '18:00',
			),
		),
		'priceRange'                => 'fr' === $lang ? 'CHF 80–400 (tarifs fictifs)' : 'CHF 80–400 (fictional prices)',
	);
}

/**
 * Replaces Rank Math's knowledge-graph node (the Person / Organization whose @id ends in #person or #organization) by
 * the Dentist node, with the same @id. Pages are not articles: the Article node and its author (a Person node with the
 * administrator's user name and /author/ address) are removed, and no node keeps an author.
 *
 * @param array $data The JSON-LD entities Rank Math is about to print.
 * @return array
 */
function mas_seo_json_ld( $data ) {
	if ( ! is_array( $data ) ) {
		return $data;
	}
	foreach ( $data as $key => $node ) {
		if ( ! is_array( $node ) || empty( $node['@type'] ) ) {
			continue;
		}
		$types = (array) $node['@type'];
		$id    = (string) ( $node['@id'] ?? '' );
		if ( ( in_array( 'Person', $types, true ) || in_array( 'Organization', $types, true ) ) && preg_match( '/#(?:person|organization)$/', $id ) ) {
			$data[ $key ] = mas_seo_dentist( $id, mas_lang() );
		} elseif ( in_array( 'Person', $types, true ) || in_array( 'Article', $types, true ) || in_array( 'BlogPosting', $types, true ) || in_array( 'NewsArticle', $types, true ) ) {
			unset( $data[ $key ] );
		} else {
			unset( $data[ $key ]['author'] );
		}
	}
	return $data;
}
// After Rank Math's own changes to the graph (its filters run at 99).
add_filter( 'rank_math/json_ld', 'mas_seo_json_ld', 100 );

/*
 * The administrator's user name is not published (security review, Phase 5): no author archive, no list of users in
 * the REST API for visitors, no author in oEmbed answers and no "Written by" sharing tag.
 */

/** An author archive (also /?author=N) leads to the home page instead of showing the user name in its address. */
function mas_seo_no_author_archive() {
	if ( is_author() || isset( $_GET['author'] ) ) { // phpcs:ignore WordPress.Security.NonceVerification
		wp_safe_redirect( home_url( '/' ), 301 );
		exit;
	}
}
add_action( 'template_redirect', 'mas_seo_no_author_archive', 1 );

/**
 * The REST routes that list users are only there for someone who may list users (the administrator in the editor).
 *
 * @param array $endpoints The REST routes.
 * @return array
 */
function mas_seo_rest_no_users( $endpoints ) {
	if ( ! current_user_can( 'list_users' ) ) {
		foreach ( array_keys( $endpoints ) as $route ) {
			if ( 0 === strpos( $route, '/wp/v2/users' ) ) {
				unset( $endpoints[ $route ] );
			}
		}
	}
	return $endpoints;
}
add_filter( 'rest_endpoints', 'mas_seo_rest_no_users' );

/**
 * oEmbed answers carry no author.
 *
 * @param array $data The oEmbed data.
 * @return array
 */
function mas_seo_oembed_no_author( $data ) {
	unset( $data['author_name'], $data['author_url'] );
	return $data;
}
add_filter( 'oembed_response_data', 'mas_seo_oembed_no_author' );

/**
 * Rank Math's sharing data (twitter:labelN / twitter:dataN) without the author's name.
 *
 * @param array $data Label => value.
 * @return array
 */
function mas_seo_no_written_by( $data ) {
	if ( is_array( $data ) ) {
		unset( $data[ __( 'Written by', 'seo-by-rank-math' ) ], $data['Written by'] ); // phpcs:ignore WordPress.WP.I18n
	}
	return $data;
}
add_filter( 'rank_math/opengraph/slack_enhanced_data', 'mas_seo_no_written_by' );
