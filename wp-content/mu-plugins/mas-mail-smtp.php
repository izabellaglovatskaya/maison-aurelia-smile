<?php
/**
 * Plugin Name: Maison Aurelia mail to Mailpit
 * Description: Sends all WordPress mail through SMTP to the local Mailpit (host and port from wp-config.php). Local demo only.
 *
 * @package maison-aurelia
 */

defined( 'ABSPATH' ) || exit;

/**
 * Use SMTP to the host and port that scripts/install.sh wrote into wp-config.php.
 * Without those constants nothing changes (WordPress then uses PHP's mail()).
 * No login and no encryption: Mailpit on 127.0.0.1 accepts plain SMTP and keeps the mail local.
 *
 * @param PHPMailer\PHPMailer\PHPMailer $phpmailer The mailer WordPress is about to use.
 */
function mas_mail_use_mailpit( $phpmailer ) {
	if ( ! defined( 'MAS_SMTP_HOST' ) || ! defined( 'MAS_SMTP_PORT' ) ) {
		return;
	}
	$phpmailer->isSMTP();
	$phpmailer->Host        = MAS_SMTP_HOST;
	$phpmailer->Port        = (int) MAS_SMTP_PORT;
	$phpmailer->SMTPAuth    = false;
	$phpmailer->SMTPSecure  = '';
	$phpmailer->SMTPAutoTLS = false;
}
add_action( 'phpmailer_init', 'mas_mail_use_mailpit' );

/**
 * WordPress builds the default sender from the host name (wordpress@127.0.0.1), which PHPMailer
 * refuses. Use a fictional, valid address instead. Phase 4 sets the real sender of the booking form.
 *
 * @param string $email The sender address WordPress chose.
 * @return string A valid address.
 */
function mas_mail_valid_sender( $email ) {
	return false === filter_var( $email, FILTER_VALIDATE_EMAIL ) ? 'no-reply@example.com' : $email;
}
add_filter( 'wp_mail_from', 'mas_mail_valid_sender' );
