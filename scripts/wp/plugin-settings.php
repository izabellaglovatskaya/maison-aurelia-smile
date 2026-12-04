<?php
/**
 * Switch off tracking, external fonts and set-up wizards, run by scripts/install.sh with
 * `wp eval-file` after the plugins are active. Only plain options are written. Safe to run again.
 *
 * Elementor: no usage tracking, no Google Fonts, onboarding done (no redirect to the getting-started app).
 * Rank Math: set-up wizard skipped, no account connected, no usage tracking.
 * Polylang: set-up wizard skipped. (A pending wizard redirect would also make WP-CLI commands that load the
 * admin side, such as `plugin list`, exit silently without output.)
 */

// Elementor.
update_option( 'elementor_allow_tracking', 'no' );
update_option( 'elementor_tracker_notice', '1' );   // hides the opt-in notice
update_option( 'elementor_google_font', '0' );
update_option( 'elementor_onboarded', true );
delete_option( 'elementor_onboarding_pending' );

// Rank Math.
update_option( 'rank_math_wizard_completed', true );
update_option( 'rank_math_is_configured', true );
update_option( 'rank_math_registration_skip', 1 );
delete_transient( '_rank_math_activation_redirect' );
delete_option( 'rank_math_connect_data' );
delete_option( 'rank_math_mixpanel_optin' );

// Polylang.
delete_transient( 'pll_activation_redirect' );
if ( class_exists( 'PLL_Admin_Notices' ) ) {
	PLL_Admin_Notices::dismiss( 'wizard' );
}

WP_CLI::success( 'Plugin settings written: tracking off, Google Fonts off, wizards skipped, no account.' );
