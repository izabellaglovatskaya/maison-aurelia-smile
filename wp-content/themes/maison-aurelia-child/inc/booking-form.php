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
 * Nothing is stored: Contact Form 7 only sends the mail (Flamingo is not installed).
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
