<?php
/**
 * The booking form (Phase 4a).
 *
 *   [mas_booking_form]  the Contact Form 7 form of the page language (or of lang="fr|en")
 *
 * The two forms live in content/forms/booking.LANG.json; scripts/content.sh import creates them and marks each with the
 * post meta _mas_form_key = booking.LANG. The filters below apply to those two forms only, and check every field again
 * on the server, whatever the browser sends:
 *   - name, email and phone: no control or invisible format character and no line or paragraph separator (so
 *     nothing can reach a mail header or hide in the mail);
 *   - phone (optional): only digits, spaces, + ( ) . / - and 6 to 15 digits (the most an international number has;
 *     Contact Form 7's own phone rule, in the browser and on the server, has the same limit);
 *   - service: one of the four services of the form's language; contact language: fr or en;
 *   - the lengths and required fields are Contact Form 7's own rules (minlength, maxlength, the * marker).
 * Nothing from a request is stored: Contact Form 7 only sends the mail (Flamingo is not installed).
 *
 * Spam protection (Phase 4b), no CAPTCHA, no cookie; a refused request gets CF7's status "spam" and no mail:
 *   - honeypot: a hidden text field mas-website that real visitors never see or fill in;
 *   - minimum time: a signed time token _mas_ts ("TIME.NONCE.HMAC-SHA256" over "mas-form-time|FORM_ID|TIME|NONCE",
 *     NONCE = 16 random hex characters); a request sent less than 3 seconds or more than 7200 seconds (2 hours) after
 *     the form was shown is refused;
 *   - single use (R100): once a request's mail is sent, its token is marked as used in the transient mas_tk_ + 40
 *     hex characters of an HMAC of the token (no personal data), until the token would be too old anyway; the same
 *     token again is refused. A request refused by the field checks, or whose mail could not be sent, does not use
 *     up its token (Contact Form 7 runs the spam checks only after the fields are valid);
 *   - rate limit: at most MAS_FORM_RATE_LIMIT (default 5) accepted requests per hour per client address, taken only
 *     from REMOTE_ADDR. The address is kept only as an HMAC with the secret key, in the transient mas_rl_ + 40 hex
 *     characters, with the count and the start of a fixed one-hour window;
 *   - expired mas_rl_ and mas_tk_ entries are deleted by every booking request that passes the field checks (R106: the
 *     spam checks, and so the cleanup, run only then) and by the hourly WP-cron event mas_rl_cleanup;
 *   - links in the message are refused with a validation message: http://, https://, ftp://, www., HTML and BBCode
 *     links, and (R104) bare domain names of common top-level domains, hxxp:// and a dot written as [.] or (.).
 * Known limits (README, "Known limitations"): the read-then-write of the counter and of the used-token mark is not
 * locked (parallel requests can pass by a few); IPv6 addresses count one by one, not by /64; an expired row stays in
 * the database until the next cleanup.
 * The secret key is the constant MAS_FORM_HMAC_KEY (64 lowercase hex characters, from FORM_HMAC_KEY in .env.local).
 * Without a valid key every booking request is refused (fail closed).
 *
 * @package maison-aurelia-child
 */

defined( 'ABSPATH' ) || exit;

/**
 * The booking form's language (fr or en) if FORM is one of the two booking forms, else ''.
 *
 * @param WPCF7_ContactForm|null $form A contact form.
 * @return string
 */
function mas_booking_lang( $form ) {
	if ( ! $form || ! is_object( $form ) || ! method_exists( $form, 'id' ) ) {
		return '';
	}
	$key = (string) get_post_meta( (int) $form->id(), '_mas_form_key', true );
	return preg_match( '/^booking\.(fr|en)$/', $key, $m ) ? $m[1] : '';
}

/**
 * The ID of the booking form of LANG, or 0.
 *
 * @param string $lang fr or en.
 * @return int
 */
function mas_booking_form_id( $lang ) {
	$ids = get_posts(
		array(
			'post_type'      => 'wpcf7_contact_form',
			'post_status'    => 'publish',
			'posts_per_page' => 1,
			'fields'         => 'ids',
			'no_found_rows'  => true,
			'lang'           => '',
			'meta_key'       => '_mas_form_key', // phpcs:ignore WordPress.DB.SlowDBQuery
			'meta_value'     => 'booking.' . $lang, // phpcs:ignore WordPress.DB.SlowDBQuery
		)
	);
	return $ids ? (int) $ids[0] : 0;
}

/** Seconds: the shortest and the longest time between showing the form and sending it; the rate-limit window. */
const MAS_FORM_MIN_SECONDS = 3;
const MAS_FORM_MAX_SECONDS = 7200;
const MAS_RL_WINDOW        = 3600;

/**
 * The secret key of the booking forms, or '' when it is missing or not 64 lowercase hex characters (fail closed).
 *
 * @return string
 */
function mas_form_key() {
	if ( ! defined( 'MAS_FORM_HMAC_KEY' ) || ! is_string( MAS_FORM_HMAC_KEY ) ) {
		return '';
	}
	return preg_match( '/^[a-f0-9]{64}$/', MAS_FORM_HMAC_KEY ) ? MAS_FORM_HMAC_KEY : '';
}

/**
 * A signed, single-use time token for FORM_ID: "TIME.NONCE.SIGNATURE" ('' without a valid key or without randomness).
 * The random NONCE makes every page view's token different, even in the same second.
 *
 * @param int $form_id The form.
 * @return string
 */
function mas_form_token( $form_id ) {
	$key = mas_form_key();
	if ( '' === $key ) {
		return '';
	}
	try {
		$nonce = bin2hex( random_bytes( 8 ) );
	} catch ( Exception $e ) {
		return ''; // No randomness: no token, so the request is refused (fail closed).
	}
	$time = (string) time();
	return $time . '.' . $nonce . '.' . hash_hmac( 'sha256', 'mas-form-time|' . (int) $form_id . '|' . $time . '|' . $nonce, $key );
}

/**
 * Whether TOKEN is a valid time token of FORM_ID, sent between 3 seconds and 2 hours after it was made.
 *
 * @param mixed $token   The posted token.
 * @param int   $form_id The submitted form.
 * @return bool
 */
function mas_form_token_ok( $token, $form_id ) {
	$key = mas_form_key();
	if ( '' === $key || ! is_string( $token ) || ! preg_match( '/^([0-9]{10})\.([a-f0-9]{16})\.([a-f0-9]{64})$/', $token, $m ) ) {
		return false;
	}
	$age = time() - (int) $m[1];
	if ( $age < MAS_FORM_MIN_SECONDS || $age > MAS_FORM_MAX_SECONDS ) {
		return false;
	}
	return hash_equals( hash_hmac( 'sha256', 'mas-form-time|' . (int) $form_id . '|' . $m[1] . '|' . $m[2], $key ), $m[3] );
}

/**
 * The used-token mark of TOKEN (R100): the transient name mas_tk_ + 40 hex characters of an HMAC of the token with the
 * secret key ('' without a key). The token itself is not stored.
 *
 * @param string $token A valid token.
 * @return string
 */
function mas_tk_name( $token ) {
	$key = mas_form_key();
	return '' === $key ? '' : 'mas_tk_' . substr( hash_hmac( 'sha256', 'mas-used|' . $token, $key ), 0, 40 );
}

/**
 * [mas_booking_form]
 *
 * @param array|string $atts Shortcode attributes.
 * @return string HTML.
 */
function mas_shortcode_booking_form( $atts ) {
	$atts = shortcode_atts( array( 'lang' => '' ), $atts, 'mas_booking_form' );
	$lang = in_array( $atts['lang'], array( 'fr', 'en' ), true ) ? $atts['lang'] : mas_lang();
	$id   = function_exists( 'wpcf7_contact_form' ) ? mas_booking_form_id( $lang ) : 0;
	if ( ! $id ) {
		return '';
	}
	return '<div class="mas-booking-form">' . do_shortcode( sprintf( '[contact-form-7 id="%d" html_class="mas-booking-form__form"]', $id ) ) . '</div>';
}
add_shortcode( 'mas_booking_form', 'mas_shortcode_booking_form' );

/**
 * The language radio buttons are written "Français|fr" "English|en": the label is shown, and fr / en is both the
 * value in the HTML and the only value the server accepts (Contact Form 7 would otherwise use the label as value).
 * A CF7 radio group is always required (CF7 has no radio* tag).
 *
 * @param array $tag A scanned form tag.
 * @return array
 */
function mas_booking_language_values( $tag ) {
	if ( is_array( $tag ) && 'contact-language' === ( $tag['name'] ?? '' ) && in_array( $tag['type'] ?? '', array( 'radio', 'radio*' ), true )
		&& ( $tag['pipes'] ?? null ) instanceof WPCF7_Pipes && mas_booking_lang( wpcf7_get_current_contact_form() ) ) {
		$tag['values'] = array_map( 'trim', $tag['pipes']->collect_afters() );
	}
	return $tag;
}
add_filter( 'wpcf7_form_tag', 'mas_booking_language_values' );

/**
 * Contact Form 7 gives its radio buttons no aria-invalid attribute, and its script only switches an existing one to
 * "true" when the field is invalid. The language radio buttons get aria-invalid="false" (or "true" when the page is
 * shown again with an error, without the script), so assistive technology hears that the choice is missing.
 *
 * @param string $html The form's fields.
 * @return string
 */
function mas_booking_radio_invalid( $html ) {
	if ( ! mas_booking_lang( wpcf7_get_current_contact_form() ) ) {
		return $html;
	}
	$invalid = (bool) preg_match( '/class="[^"]*\bwpcf7-radio\b[^"]*\bwpcf7-not-valid\b/', $html );
	return preg_replace(
		'/<input(?![^>]*\saria-invalid=)([^>]*\stype="radio"[^>]*\sname="contact-language")/',
		'<input aria-invalid="' . ( $invalid ? 'true' : 'false' ) . '"$1',
		$html
	);
}
add_filter( 'wpcf7_form_elements', 'mas_booking_radio_invalid' );

/**
 * The honeypot and the signed time token, added to the booking forms only. The honeypot is hidden off-screen by the
 * stylesheet (.mas-hp), hidden from assistive technology and out of the Tab order.
 *
 * @param string $html The form's fields.
 * @return string
 */
function mas_booking_spam_fields( $html ) {
	$form = wpcf7_get_current_contact_form();
	$lang = mas_booking_lang( $form );
	if ( ! $lang ) {
		return $html;
	}
	$id = 'mas-website-' . $lang;
	return $html
		. '<div class="mas-hp" aria-hidden="true"><label for="' . esc_attr( $id ) . '">' . esc_html( mas_t( 'form_hp_label', $lang ) ) . '</label>'
		. '<input type="text" id="' . esc_attr( $id ) . '" name="mas-website" value="" tabindex="-1" autocomplete="off"></div>'
		. '<input type="hidden" name="_mas_ts" value="' . esc_attr( mas_form_token( $form->id() ) ) . '">';
}
add_filter( 'wpcf7_form_elements', 'mas_booking_spam_fields', 20 );

/**
 * The rate-limit entry of the client address: the transient name mas_rl_ + 40 hex characters of an HMAC of the
 * address with the secret key ('' without a key or an address). The address itself is never stored.
 *
 * @return string
 */
function mas_rl_name() {
	$key = mas_form_key();
	$ip  = isset( $_SERVER['REMOTE_ADDR'] ) ? (string) $_SERVER['REMOTE_ADDR'] : ''; // phpcs:ignore WordPress.Security.ValidatedSanitizedInput
	if ( '' === $key || '' === $ip ) {
		return '';
	}
	return 'mas_rl_' . substr( hash_hmac( 'sha256', 'mas-rate|' . $ip, $key ), 0, 40 );
}

/**
 * Deletes the expired rate-limit entries (mas_rl_) and used-token marks (mas_tk_); WordPress itself only deletes
 * expired transients once a day.
 */
function mas_rl_cleanup() {
	global $wpdb;
	foreach ( array( '_transient_timeout_mas_rl_', '_transient_timeout_mas_tk_' ) as $prefix ) {
		$names = $wpdb->get_col( // phpcs:ignore WordPress.DB.DirectDatabaseQuery
			$wpdb->prepare(
				"SELECT option_name FROM {$wpdb->options} WHERE option_name LIKE %s AND CAST( option_value AS UNSIGNED ) < %d",
				$wpdb->esc_like( $prefix ) . '%',
				time()
			)
		);
		foreach ( (array) $names as $name ) {
			delete_transient( substr( $name, strlen( '_transient_timeout_' ) ) );
		}
	}
}
add_action( 'mas_rl_cleanup', 'mas_rl_cleanup' );

/** The hourly cleanup event. */
function mas_rl_schedule() {
	if ( ! wp_next_scheduled( 'mas_rl_cleanup' ) ) {
		wp_schedule_event( time() + MAS_RL_WINDOW, 'hourly', 'mas_rl_cleanup' );
	}
}
add_action( 'init', 'mas_rl_schedule' );

/**
 * Spam checks of the booking forms (Contact Form 7 runs them only after the fields were valid, so the cleanup at the
 * start runs only for a request that passes the field checks): the key, the honeypot, the time token, whether the
 * token was used before, then the rate limit, which counts only requests that passed the other checks. The token of
 * an accepted request is marked as used only once its mail is sent (mas_booking_mark_token), so a failed mail does not
 * use it up.
 *
 * @param bool             $spam       Whether an earlier check found spam.
 * @param WPCF7_Submission $submission The submission.
 * @return bool
 */
function mas_booking_spam( $spam, $submission ) {
	if ( $spam || ! $submission ) {
		return $spam;
	}
	$form = $submission->get_contact_form();
	if ( ! mas_booking_lang( $form ) ) {
		return $spam;
	}
	mas_rl_cleanup();
	if ( '' === mas_form_key() ) {
		return true;
	}
	$honeypot = $submission->get_posted_data( 'mas-website' );
	if ( null === $honeypot || '' !== trim( is_array( $honeypot ) ? implode( '', $honeypot ) : (string) $honeypot ) ) {
		return true;
	}
	$token = isset( $_POST['_mas_ts'] ) ? sanitize_text_field( wp_unslash( (string) $_POST['_mas_ts'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification
	if ( ! mas_form_token_ok( $token, $form->id() ) ) {
		return true;
	}
	$used = mas_tk_name( $token );
	if ( '' === $used || false !== get_transient( $used ) ) {
		return true;
	}
	$name = mas_rl_name();
	if ( '' === $name ) {
		return true;
	}
	$limit = ( defined( 'MAS_FORM_RATE_LIMIT' ) && (int) MAS_FORM_RATE_LIMIT > 0 ) ? (int) MAS_FORM_RATE_LIMIT : 5;
	$now   = time();
	$entry = get_transient( $name );
	if ( ! is_array( $entry ) || ! isset( $entry['count'], $entry['start'] ) || $now >= (int) $entry['start'] + MAS_RL_WINDOW ) {
		$entry = array(
			'count' => 0,
			'start' => $now,
		);
	}
	if ( (int) $entry['count'] >= $limit ) {
		return true;
	}
	$entry['count'] = (int) $entry['count'] + 1;
	set_transient( $name, $entry, max( 1, (int) $entry['start'] + MAS_RL_WINDOW - $now ) );
	mas_booking_pending_token( $used, (int) substr( $token, 0, 10 ) + MAS_FORM_MAX_SECONDS );
	return false;
}
add_filter( 'wpcf7_spam', 'mas_booking_spam', 20, 2 );

/**
 * The used-token mark waiting for this request's mail: set with NAME and the end of the token's life, read without.
 *
 * @param string|null $name The mas_tk_ transient name (null to read).
 * @param int         $end  The time after which the token is refused anyway.
 * @return array|null array( name, end ), or null when nothing waits.
 */
function mas_booking_pending_token( $name = null, $end = 0 ) {
	static $pending = null;
	if ( null !== $name ) {
		$pending = array( $name, (int) $end );
	}
	return $pending;
}

/**
 * Marks the token of this request as used once its mail is sent (R100): kept until the token is too old anyway (it
 * is refused after TIME + 2 hours). A failed mail leaves the token unused, so the visitor can send the form again.
 */
function mas_booking_mark_token() {
	$pending = mas_booking_pending_token();
	if ( $pending && '' !== $pending[0] ) {
		set_transient( $pending[0], 1, max( 1, $pending[1] - time() ) );
		mas_booking_pending_token( '', 0 );
	}
}
add_action( 'wpcf7_mail_sent', 'mas_booking_mark_token' );

/**
 * Contact Form 7's message for a value that is not in a list is a plugin text in the site language; the booking
 * forms show it in their own language.
 *
 * @param string $message The message.
 * @param string $status  The message status ('' for a field message).
 * @return string
 */
function mas_booking_display_message( $message, $status = '' ) {
	$lang = mas_booking_lang( wpcf7_get_current_contact_form() );
	if ( ! $lang || '' !== $status ) {
		return $message;
	}
	$original = 'Undefined value was submitted through this field.';
	if ( $message === $original || $message === __( $original, 'contact-form-7' ) ) { // phpcs:ignore WordPress.WP.I18n
		return mas_t( 'form_invalid_choice', $lang );
	}
	return $message;
}
add_filter( 'wpcf7_display_message', 'mas_booking_display_message', 10, 2 );

/**
 * Whether MESSAGE holds a link: http://, https://, ftp://, www., an HTML or BBCode link, a disguised scheme (hxxp://)
 * or dot ([.], (.), [dot], (dot)), or a bare domain name (R104) ending in a common top-level domain, with or without a
 * path. An email address is not a link (a domain right after @, or right before @ as in anna.li@, or after a dot of a
 * longer name is skipped), and
 * neither are abbreviations or numbers such as "p.ex.", "M.Dupont" or "12.03" (their last part is no listed domain).
 * A heuristic: an unusual top-level domain still passes. A message the patterns cannot check (invalid UTF-8) counts as
 * a link (R109, fail closed).
 *
 * @param string $message The message.
 * @return bool
 */
function mas_message_has_link( $message ) {
	foreach ( array( 'http://', 'https://', 'ftp://', 'www.', '<a ', '[url' ) as $needle ) {
		if ( false !== stripos( $message, $needle ) ) {
			return true;
		}
	}
	$tlds    = 'com|net|org|info|biz|io|co|me|app|dev|xyz|online|site|website|top|shop|store|tech|link|click|live|ch|swiss|fr|de|it|es|be|nl|at|uk|eu|us|ca|ru|cn|li|lu|pt|pl|se|no|dk|fi|ie|cz|tv|cc|ly|gg|ws|to|ai';
	$label   = '[\p{L}\p{N}](?:[\p{L}\p{N}-]{0,61}[\p{L}\p{N}])?';
	$domain  = '/(?<![\p{L}\p{N}@._-])(?:' . $label . '\.)+(?:' . $tlds . ')(?![@\p{L}\p{N}_-])/iu';
	$patterns = array( '/\bh[xt]{2}ps?:\/\//i', '/[\[(]\s*(?:\.|dot)\s*[\])]/i', $domain );
	foreach ( $patterns as $pattern ) {
		// R109: a pattern that cannot run (preg_match returns false, for example on invalid UTF-8) counts as a link, so
		// a message that cannot be checked is refused (fail closed).
		$found = preg_match( $pattern, $message );
		if ( 1 === $found || false === $found ) {
			return true;
		}
	}
	return false;
}

/**
 * The server-side rules of the booking forms (on top of Contact Form 7's own).
 *
 * @param WPCF7_Validation $result The validation result.
 * @param WPCF7_FormTag[]  $tags   The form tags.
 * @return WPCF7_Validation
 */
function mas_booking_validate( $result, $tags ) {
	$submission = WPCF7_Submission::get_instance();
	$form       = $submission ? $submission->get_contact_form() : null;
	$lang       = mas_booking_lang( $form );
	if ( ! $lang ) {
		return $result;
	}
	$by_name = array();
	foreach ( $tags as $tag ) {
		if ( $tag->name ) {
			$by_name[ $tag->name ] = $tag;
		}
	}
	$value = function ( $name ) use ( $submission ) {
		$v = $submission->get_posted_data( $name );
		return is_array( $v ) ? implode( ' ', $v ) : (string) $v;
	};
	$fail = function ( $name, $message ) use ( $result, $by_name ) {
		if ( isset( $by_name[ $name ] ) ) {
			$result->invalidate( $by_name[ $name ], $message );
		}
	};

	// Control characters (C0 and C1, so also U+0085), invisible format characters (zero-width, bidi overrides) and the
	// Unicode line and paragraph separators; text that is not valid UTF-8 counts as invalid too.
	foreach ( array( 'your-name', 'your-email', 'your-phone' ) as $name ) {
		$found = preg_match( '/[\p{Cc}\p{Cf}\x{2028}\x{2029}]/u', $value( $name ) );
		if ( 1 === $found || false === $found ) {
			$fail( $name, mas_t( 'form_invalid_text', $lang ) );
		}
	}

	$phone = trim( $value( 'your-phone' ) );
	if ( '' !== $phone ) {
		$digits = preg_match_all( '/[0-9]/', $phone );
		if ( ! preg_match( '/^\+?[0-9 ().\/-]+$/', $phone ) || $digits < 6 || $digits > 15 ) {
			$fail( 'your-phone', $form->message( 'invalid_tel' ) );
		}
	}

	if ( isset( $by_name['service'] ) ) {
		$allowed = $by_name['service']->values;
		if ( $by_name['service']->has_option( 'first_as_label' ) ) {
			$allowed = array_slice( $allowed, 1 );
		}
		$service = $value( 'service' );
		if ( '' !== $service && ! in_array( $service, $allowed, true ) ) {
			$fail( 'service', mas_t( 'form_invalid_choice', $lang ) );
		}
	}

	// Links in the message are refused (Phase 4b; R104: bare domains and disguised links too).
	if ( mas_message_has_link( $value( 'your-message' ) ) ) {
		$fail( 'your-message', mas_t( 'form_no_links', $lang ) );
	}

	$language = $value( 'contact-language' );
	if ( '' !== $language && ! in_array( $language, array( 'fr', 'en' ), true ) ) {
		$fail( 'contact-language', mas_t( 'form_invalid_choice', $lang ) );
	}
	return $result;
}
add_filter( 'wpcf7_validate', 'mas_booking_validate', 20, 2 );

/**
 * An optional field left empty is written as an em dash in the mail, so no line ends with an empty label.
 *
 * @param string|null  $replaced  The value put in the mail.
 * @param mixed        $submitted The submitted value.
 * @param bool         $html      Whether the mail is HTML.
 * @param WPCF7_MailTag $mail_tag The mail tag.
 * @return string|null
 */
function mas_booking_mail_empty_value( $replaced, $submitted, $html, $mail_tag ) {
	if ( null === $replaced || '' !== trim( (string) $replaced ) || ! is_object( $mail_tag )
		|| ! in_array( $mail_tag->field_name(), array( 'your-phone', 'your-message' ), true ) ) {
		return $replaced;
	}
	$submission = WPCF7_Submission::get_instance();
	return $submission && mas_booking_lang( $submission->get_contact_form() ) ? '—' : $replaced;
}
add_filter( 'wpcf7_mail_tag_replaced', 'mas_booking_mail_empty_value', 10, 4 );
