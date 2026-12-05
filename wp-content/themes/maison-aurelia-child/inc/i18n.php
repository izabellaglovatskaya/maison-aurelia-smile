<?php
/**
 * Texts of the child theme, in French (default) and English, and the language helpers.
 * All texts are fictional demo texts written by AI: a native speaker must check the French before publication.
 *
 * @package maison-aurelia-child
 */

defined( 'ABSPATH' ) || exit;

/** The slug of the language of the current request: fr or en (fr when Polylang is not active). */
function mas_lang() {
	$slug = function_exists( 'pll_current_language' ) ? pll_current_language( 'slug' ) : '';
	if ( ! $slug ) {
		$slug = substr( get_locale(), 0, 2 );
	}
	return 'en' === $slug ? 'en' : 'fr';
}

/**
 * A theme text in the current language (or in $lang).
 *
 * @param string      $key  Text key.
 * @param string|null $lang fr or en; default: the current language.
 * @return string Plain text (escape it on output).
 */
function mas_t( $key, $lang = null ) {
	static $texts = null;
	if ( null === $texts ) {
		$texts = array(
			'fr' => array(
				'skip'                => 'Aller au contenu',
				'demo_label'          => 'Démo',
				'demo_text'           => 'Site de démonstration : la clinique, l’adresse, les médecins, les tarifs et les avis sont fictifs.',
				'nav_main'            => 'Navigation principale',
				'nav_lang'            => 'Langues',
				'lang_fr'             => 'Français',
				'lang_en'             => 'English',
				'tagline'             => 'Clinique dentaire fictive à Genève',
				'address_label'       => 'Adresse (fictive)',
				'address_line_1'      => 'Rue de l’Exemple 1',
				'address_line_2'      => '1200 Genève',
				'phone_label'         => 'Téléphone',
				'email_label'         => 'E-mail',
				'copyright'           => 'Site de démonstration, toutes les données sont fictives.',
				'review_demo'         => 'Avis démo',
				'reviews_note'        => 'Ces avis sont des exemples inventés pour la démonstration.',
				'emergency_h'         => 'Urgence dentaire ?',
				'emergency_text'      => 'Appelez le cabinet. Pendant les heures d’ouverture, nous vous proposons un rendez-vous dès que possible.',
				'emergency_call'      => 'Appeler le +41 22 000 00 00',
				'emergency_note'      => 'Numéro fictif, pour la démonstration.',
				'map_alt'             => 'Plan schématique d’un quartier au bord du lac, avec la clinique et un arrêt de transports publics ; plan fictif',
				'map_caption'         => 'Plan schématique (fictif)',
				'privacy_link'        => 'Politique de confidentialité',
				'form_invalid_choice' => 'Veuillez choisir une option de la liste.',
				'form_invalid_text'   => 'Ce champ contient des caractères non autorisés.',
				'form_no_links'       => 'Merci de ne pas mettre de lien dans le message.',
				'form_hp_label'       => 'Ne pas remplir ce champ',
			),
			'en' => array(
				'skip'                => 'Skip to content',
				'demo_label'          => 'Demo',
				'demo_text'           => 'Demo site: the clinic, address, doctors, prices and reviews are fictional.',
				'nav_main'            => 'Main navigation',
				'nav_lang'            => 'Languages',
				'lang_fr'             => 'Français',
				'lang_en'             => 'English',
				'tagline'             => 'Fictional dental clinic in Geneva',
				'address_label'       => 'Address (fictional)',
				'address_line_1'      => 'Rue de l’Exemple 1',
				'address_line_2'      => '1200 Genève',
				'phone_label'         => 'Phone',
				'email_label'         => 'Email',
				'copyright'           => 'Demo site, all data is fictional.',
				'review_demo'         => 'Demo review',
				'reviews_note'        => 'These reviews are made-up examples for the demonstration.',
				'emergency_h'         => 'Dental emergency?',
				'emergency_text'      => 'Call the practice. During opening hours we offer an appointment as soon as possible.',
				'emergency_call'      => 'Call +41 22 000 00 00',
				'emergency_note'      => 'Fictional number, for the demonstration.',
				'map_alt'             => 'Schematic map of a lakeside neighbourhood with the clinic and a public transport stop; the map is fictional',
				'map_caption'         => 'Schematic map (fictional)',
				'privacy_link'        => 'Privacy policy',
				'form_invalid_choice' => 'Please choose an option from the list.',
				'form_invalid_text'   => 'This field contains characters that are not allowed.',
				'form_no_links'       => 'Please do not put links in the message.',
				'form_hp_label'       => 'Leave this field empty',
			),
		);
	}
	$lang = $lang && isset( $texts[ $lang ] ) ? $lang : mas_lang();
	return $texts[ $lang ][ $key ] ?? '';
}

/**
 * The URL of the privacy policy page in the current language: the French page has the slug confidentialite
 * (content/pages/privacy.fr.json), the other languages use its Polylang translation. Empty when there is none.
 *
 * @return string
 */
function mas_privacy_url() {
	$page = get_page_by_path( 'confidentialite' );
	if ( ! $page || 'publish' !== $page->post_status ) {
		return '';
	}
	$id = function_exists( 'pll_get_post' ) ? pll_get_post( $page->ID, mas_lang() ) : $page->ID;
	return $id ? (string) get_permalink( $id ) : '';
}

/**
 * The languages for the switcher: slug => array( url, current ), the URL being the translation of the
 * current page (Polylang), or the language home page when the page has no translation.
 *
 * @return array
 */
function mas_language_links() {
	$out = array();
	if ( function_exists( 'pll_the_languages' ) ) {
		$langs = pll_the_languages( array( 'raw' => 1, 'hide_if_no_translation' => 0 ) );
		foreach ( (array) $langs as $slug => $l ) {
			$out[ $slug ] = array(
				'url'     => $l['url'],
				'current' => ! empty( $l['current_lang'] ),
			);
		}
	}
	return $out;
}
