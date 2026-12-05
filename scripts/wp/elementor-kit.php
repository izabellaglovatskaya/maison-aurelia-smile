<?php
/**
 * Elementor set-up for Phase 3a, run by scripts/install.sh with `wp eval-file` after the plugins are active.
 *
 *  - Experiments: the four that the 4.x defaults switch on and that this project does not want (atomic
 *    elements, the v4 opt-in, editor event collection, MCP revision snapshots) are switched off. The stable
 *    ones (containers, optimized markup, inline SVG icons) stay as they are.
 *  - Elementor's own default colour and font schemes are disabled.
 *  - The active kit gets the six palette colours as global colours and the two fonts as global fonts.
 * Safe to run again. Colours and fonts are the ones of docs/PLAN.md ("Design").
 */

use Elementor\Plugin;

if ( ! class_exists( '\Elementor\Plugin' ) ) {
	WP_CLI::error( 'Elementor is not active.' );
}

// Experiments: dependants first (the opt-in needs atomic elements), each one tolerated if it does not exist.
foreach ( array( 'e_opt_in_v4', 'e_atomic_elements', 'editor_events', 'e_mcp_revision_snapshots' ) as $name ) {
	if ( ! Plugin::$instance->experiments->get_features( $name ) ) {
		WP_CLI::log( "Elementor experiment $name does not exist in this version (nothing to switch off)." );
		continue;
	}
	try {
		Plugin::$instance->experiments->set_feature_state( $name, 'inactive' );
	} catch ( \Exception $e ) {
		WP_CLI::error( "Could not switch off the Elementor experiment $name: " . $e->getMessage() );
	}
}

update_option( 'elementor_disable_color_schemes', 'yes' );
update_option( 'elementor_disable_typography_schemes', 'yes' );

$serif = 'Cormorant Garamond';
$sans  = 'Inter';

$typography = function ( $family, $weight ) {
	return array(
		'typography_typography'  => 'custom',
		'typography_font_family' => $family,
		'typography_font_weight' => (string) $weight,
	);
};

$settings = array(
	'system_colors'      => array(
		array( '_id' => 'primary', 'title' => 'Violet', 'color' => '#6D4AA8' ),
		array( '_id' => 'secondary', 'title' => 'Deep violet', 'color' => '#4A3277' ),
		array( '_id' => 'text', 'title' => 'Dark text', 'color' => '#2B2A33' ),
		array( '_id' => 'accent', 'title' => 'Light lavender', 'color' => '#F5F1FA' ),
	),
	'custom_colors'      => array(
		array( '_id' => 'masw001', 'title' => 'White', 'color' => '#FFFFFF' ),
		array( '_id' => 'masl002', 'title' => 'Lavender', 'color' => '#EDE7F6' ),
	),
	'system_typography'  => array(
		array_merge( array( '_id' => 'primary', 'title' => 'Headings' ), $typography( $serif, 700 ) ),
		array_merge( array( '_id' => 'secondary', 'title' => 'Subheadings' ), $typography( $serif, 500 ) ),
		array_merge( array( '_id' => 'text', 'title' => 'Body' ), $typography( $sans, 400 ) ),
		array_merge( array( '_id' => 'accent', 'title' => 'Buttons and labels' ), $typography( $sans, 600 ) ),
	),
	'custom_typography'  => array(),
	// Theme style: body text in Inter, dark text colour; headings in Cormorant Garamond 700, deep violet.
	'body_color'                    => '#2B2A33',
	'body_typography_typography'    => 'custom',
	'body_typography_font_family'   => $sans,
	'body_typography_font_weight'   => '400',
	'body_typography_font_size'     => array( 'unit' => 'px', 'size' => 17, 'sizes' => array() ),
	'body_typography_line_height'   => array( 'unit' => 'em', 'size' => 1.6, 'sizes' => array() ),
);

$sizes = array( 1 => 48, 2 => 36, 3 => 28, 4 => 24, 5 => 20, 6 => 18 );
foreach ( $sizes as $level => $size ) {
	$settings[ "h{$level}_color" ]                  = '#4A3277';
	$settings[ "h{$level}_typography_typography" ]  = 'custom';
	$settings[ "h{$level}_typography_font_family" ] = $serif;
	$settings[ "h{$level}_typography_font_weight" ] = '700';
	$settings[ "h{$level}_typography_font_size" ]   = array( 'unit' => 'px', 'size' => $size, 'sizes' => array() );
	$settings[ "h{$level}_typography_line_height" ] = array( 'unit' => 'em', 'size' => 1.2, 'sizes' => array() );
}

$kit = Plugin::$instance->kits_manager->get_active_kit();
if ( ! $kit || ! $kit->get_id() ) {
	WP_CLI::error( 'Elementor has no active kit.' );
}
$kit->update_settings( $settings );
Plugin::$instance->files_manager->clear_cache();

WP_CLI::success( 'Elementor: experiments off, default schemes disabled, kit has the palette and the two fonts.' );
