<?php
/**
 * Write the booking form's secret key into wp-config.php as the constant MAS_FORM_HMAC_KEY (Phase 4b).
 *
 *   printf '%s\n' "$FORM_HMAC_KEY" | mas_wp eval-file scripts/wp/set-form-key.php CONFIG_FILE --skip-wordpress
 *
 * The key is read from standard input, never from the command line (WP-CLI's --prompt does not work for the value
 * of `wp config set`), and it is never printed. It must be 64 lowercase hex characters. WP-CLI's own
 * WPConfigTransformer adds the constant or replaces its value; the same value leaves the file byte-identical.
 * Used by scripts/install.sh and scripts/set-form-key.sh; runs without loading WordPress.
 */

$config = isset( $args[0] ) ? (string) $args[0] : '';
if ( '' === $config || ! is_file( $config ) || ! is_writable( $config ) ) {
	fwrite( STDERR, "Error: set-form-key.php needs the path of a writable wp-config.php.\n" );
	exit( 1 );
}
$key = trim( (string) fgets( STDIN ) );
if ( ! preg_match( '/^[a-f0-9]{64}$/', $key ) ) {
	fwrite( STDERR, "Error: the key on standard input is not 64 lowercase hex characters (the value is not shown).\n" );
	exit( 1 );
}
$transformer = new WPConfigTransformer( $config );
$transformer->update( 'constant', 'MAS_FORM_HMAC_KEY', $key, array( 'add' => true, 'normalize' => false ) );
