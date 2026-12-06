<?php
/**
 * Page content import and export, run by scripts/content.sh with `wp eval-file --user=ADMIN`.
 *
 *   eval-file content.php import CONTENT_DIR [force]
 *   eval-file content.php export CONTENT_DIR
 *
 * CONTENT_DIR holds pages/NAME.LANG.json (Elementor's own export format; type "wp-page") and menus.json.
 *
 * Import uses Elementor's built-in importer (the Template Library source "local", the code behind
 * "Import Templates"), which creates the page with its Elementor data. Then the page gets its slug and
 * language, the translations are linked in Polylang, the French home page becomes the front page, and the
 * menus of menus.json are built and assigned to the theme location per language.
 * An existing page (same content key NAME.LANG, or the same slug in the same language) is never touched
 * unless "force" is given. With force the new pages are imported first (as drafts); only when all of them worked are
 * the old pages deleted and the new ones given their slug, language, translations, front page and menus. A failed import
 * therefore leaves the old pages, the front page and the menus as they were. No fingerprints, no synchronisation.
 *
 * Export uses Elementor's built-in export of a document (the same data as "Export Template") and writes it
 * back to pages/NAME.LANG.json, so a manual change in the editor can be committed.
 *
 * Photos: CONTENT_DIR/media/media.json lists the photos (key => file, alt fr/en, author, source, licence). Import puts
 * each one into the media library once: a French attachment (meta _mas_media_key = key, _mas_media_sha1 = sha1 of the
 * file, French alt) and its English Polylang media translation (English alt). A later import reuses them; a file that
 * changed under an existing key stops the import before anything changes (give a new photo a new key). In the page
 * files an image widget names its photo with "mas_media": KEY and an empty "image" (no URL in the repository, so
 * Elementor's importer never downloads anything); after the import of a page its widgets get the attachment of the
 * page's language. Export does the reverse: the attachment becomes "mas_media" again and the image id and url are
 * emptied. Photo attachments created by an import that then fails are deleted again.
 *
 * Forms: CONTENT_DIR/forms/NAME.LANG.json holds a Contact Form 7 form (title, form, mail, messages and optionally
 * additional_settings). Every file is read and checked before anything changes. After the pages, each form is created
 * once (post meta _mas_form_key = NAME.LANG, the locale of its Polylang language) and later updated in place, so it
 * keeps its ID. Any other form (such as Contact Form 7's own "Contact form 1") is never touched.
 */

use Elementor\Plugin;

const MAS_CONTENT_KEY = '_mas_content_key';
const MAS_MEDIA_KEY   = '_mas_media_key';
const MAS_MEDIA_SHA1  = '_mas_media_sha1';
const MAS_FORM_KEY    = '_mas_form_key';

if ( ! class_exists( '\Elementor\Plugin' ) || ! function_exists( 'pll_languages_list' ) ) {
	WP_CLI::error( 'Elementor and Polylang must be active (run scripts/install.sh first).' );
}

list( $mode, $dir, $flag ) = array_pad( $args, 3, '' );
$force = ( 'force' === $flag );
$dir   = rtrim( (string) $dir, '/' );
if ( ! in_array( $mode, array( 'import', 'export' ), true ) || ! is_dir( $dir ) ) {
	WP_CLI::error( 'Usage: content.php import|export CONTENT_DIR [force]' );
}

/** The pages known by their key NAME.LANG: key => post ID (any status), found by the content key meta. */
function mas_content_pages_by_key() {
	$ids = get_posts(
		array(
			'post_type'        => 'page',
			'post_status'      => 'any',
			'numberposts'      => -1,
			'fields'           => 'ids',
			'meta_key'         => MAS_CONTENT_KEY, // phpcs:ignore WordPress.DB.SlowDBQuery
			'suppress_filters' => true,
		)
	);
	$out = array();
	foreach ( $ids as $id ) {
		$out[ get_post_meta( $id, MAS_CONTENT_KEY, true ) ] = (int) $id;
	}
	return $out;
}

/** The ID of a page with this slug in this language, or 0. */
function mas_content_page_by_slug( $slug, $lang ) {
	$ids = get_posts(
		array(
			'post_type'   => 'page',
			'post_status' => 'any',
			'name'        => $slug,
			'numberposts' => 1,
			'fields'      => 'ids',
			'lang'        => $lang,
		)
	);
	return $ids ? (int) $ids[0] : 0;
}

/** The photo attachments made by this script: key => array( LANG => attachment ID ). */
function mas_media_by_key() {
	$ids = get_posts(
		array(
			'post_type'        => 'attachment',
			'post_status'      => 'any',
			'numberposts'      => -1,
			'fields'           => 'ids',
			'meta_key'         => MAS_MEDIA_KEY, // phpcs:ignore WordPress.DB.SlowDBQuery
			'suppress_filters' => true,
		)
	);
	$out = array();
	foreach ( $ids as $id ) {
		$lang = pll_get_post_language( $id );
		if ( $lang ) {
			$out[ get_post_meta( $id, MAS_MEDIA_KEY, true ) ][ $lang ] = (int) $id;
		}
	}
	return $out;
}

/**
 * Walks Elementor elements and calls $fn( &$settings ) on the settings of every image widget.
 *
 * @param array    $elements Elementor elements (changed in place).
 * @param callable $fn       Receives the widget settings by reference.
 */
function mas_media_walk( array &$elements, callable $fn ) {
	foreach ( $elements as &$element ) {
		if ( ( $element['widgetType'] ?? '' ) === 'image' && isset( $element['settings'] ) && is_array( $element['settings'] ) ) {
			$fn( $element['settings'] );
		}
		if ( ! empty( $element['elements'] ) && is_array( $element['elements'] ) ) {
			mas_media_walk( $element['elements'], $fn );
		}
	}
}

if ( 'export' === $mode ) {
	$source = Plugin::$instance->templates_manager->get_source( 'local' );
	$method = new ReflectionMethod( $source, 'prepare_template_export' );
	$method->setAccessible( true );
	$pages = mas_content_pages_by_key();
	if ( ! $pages ) {
		WP_CLI::error( 'No page was imported by content.sh, so there is nothing to export.' );
	}
	wp_mkdir_p( "$dir/pages" );
	foreach ( $pages as $key => $id ) {
		$result = $method->invoke( $source, $id );
		if ( is_wp_error( $result ) ) {
			WP_CLI::error( "Export of $key failed: " . $result->get_error_message() );
		}
		$data = json_decode( $result['content'], true );
		// A photo of the media library goes back to its key: no attachment ID and no site URL in the repository.
		if ( isset( $data['content'] ) && is_array( $data['content'] ) ) {
			mas_media_walk(
				$data['content'],
				function ( &$settings ) use ( $key ) {
					$att = (int) ( $settings['image']['id'] ?? 0 );
					$media_key = $att ? get_post_meta( $att, MAS_MEDIA_KEY, true ) : '';
					if ( $media_key ) {
						$settings['mas_media'] = $media_key;
						$settings['image']     = array( 'id' => '', 'url' => '' );
					} elseif ( ! empty( $settings['image']['url'] ) ) {
						WP_CLI::warning( "$key: an image widget shows a picture that is not in content/media; it is exported as it is." );
					}
				}
			);
		}
		// Phase 5: the page's SEO title and description (Rank Math) go back to the file, as its last key.
		$seo_title = (string) get_post_meta( $id, 'rank_math_title', true );
		$seo_desc  = (string) get_post_meta( $id, 'rank_math_description', true );
		if ( '' !== $seo_title || '' !== $seo_desc ) {
			$data['seo'] = array(
				'title'       => $seo_title,
				'description' => $seo_desc,
			);
		}
		file_put_contents( "$dir/pages/$key.json", wp_json_encode( $data, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES ) . "\n" );
		WP_CLI::log( "Exported $key (page $id) to pages/$key.json" );
	}
	WP_CLI::success( 'Export done.' );
	return;
}

// Import.
$files = glob( "$dir/pages/*.*.json" );
if ( ! $files ) {
	WP_CLI::error( "No page file found in $dir/pages (expected NAME.LANG.json)." );
}
sort( $files );
$known_langs = pll_languages_list( array( 'fields' => 'slug' ) );
$items       = array();
foreach ( $files as $file ) {
	if ( ! preg_match( '/^([a-z0-9-]+)\.([a-z]{2})\.json$/', basename( $file ), $m ) ) {
		WP_CLI::error( 'Unexpected file name: ' . basename( $file ) . ' (expected NAME.LANG.json)' );
	}
	if ( ! in_array( $m[2], $known_langs, true ) ) {
		WP_CLI::error( 'Polylang has no language ' . $m[2] . ' (file ' . basename( $file ) . ').' );
	}
	$data = json_decode( (string) file_get_contents( $file ), true );
	if ( ! is_array( $data ) || empty( $data['content'] ) || ! is_array( $data['content'] ) || empty( $data['title'] ) ) {
		WP_CLI::error( basename( $file ) . ' is not an Elementor export (a list of elements as content, and a title, are required). Nothing was changed.' );
	}
	// Phase 5: an optional "seo" object with the page's title and description for Rank Math (plain text strings).
	$seo = $data['seo'] ?? null;
	if ( null !== $seo && ( ! is_array( $seo ) || ! is_string( $seo['title'] ?? null ) || ! is_string( $seo['description'] ?? null )
		|| wp_strip_all_tags( $seo['title'] ) !== $seo['title'] || wp_strip_all_tags( $seo['description'] ) !== $seo['description'] ) ) {
		WP_CLI::error( basename( $file ) . ': "seo" must hold a plain-text "title" and "description". Nothing was changed.' );
	}
	$items[] = array(
		'file' => $file,
		'name' => $m[1],
		'lang' => $m[2],
		'key'  => $m[1] . '.' . $m[2],
		'slug' => sanitize_title( $data['title'] ),
		'seo'  => $seo,
	);
}

// menus.json is read and checked now, before anything is changed.
$menus_file = "$dir/menus.json";
$config     = null;
if ( is_file( $menus_file ) ) {
	$config = json_decode( (string) file_get_contents( $menus_file ), true );
	if ( ! is_array( $config ) || empty( $config['location'] ) || empty( $config['menus'] ) ) {
		WP_CLI::error( 'menus.json needs "location" and "menus".' );
	}
	$page_names = array();
	foreach ( $items as $item ) {
		$page_names[ $item['lang'] ][ $item['name'] ] = true;
	}
	foreach ( $config['menus'] as $lang => $menu ) {
		foreach ( $menu['items'] as $entry ) {
			if ( isset( $entry['page'] ) && empty( $page_names[ $lang ][ $entry['page'] ] ) ) {
				WP_CLI::error( 'menus.json: no page ' . $entry['page'] . ' in language ' . $lang . '. Nothing was changed.' );
			}
		}
	}
}

// media/media.json is read and checked now too, before anything is changed.
$media       = array();
$media_file  = "$dir/media/media.json";
$media_known = array();
if ( is_file( $media_file ) ) {
	if ( empty( PLL()->options['media_support'] ) ) {
		WP_CLI::error( 'Polylang media_support is off, so photos cannot have a language. Run scripts/wp/polylang-setup.php first. Nothing was changed.' );
	}
	$media = json_decode( (string) file_get_contents( $media_file ), true );
	if ( ! is_array( $media ) || ! $media ) {
		WP_CLI::error( 'media/media.json must be a JSON object of photos. Nothing was changed.' );
	}
	$media_known = mas_media_by_key();
	foreach ( $media as $media_key => $entry ) {
		if ( ! is_array( $entry ) ) {
			WP_CLI::error( "media.json: photo $media_key must be an object (file, alt, author, source, license). Nothing was changed." );
		}
		$path = "$dir/media/" . ( $entry['file'] ?? '' );
		if ( ! preg_match( '/^[a-z0-9-]+$/', (string) $media_key ) || ( $entry['file'] ?? '' ) !== "$media_key.webp" || ! is_file( $path ) ) {
			WP_CLI::error( "media.json: photo $media_key needs the file media/$media_key.webp. Nothing was changed." );
		}
		foreach ( $known_langs as $lang ) {
			if ( ! is_string( $entry['alt'][ $lang ] ?? null ) || '' === trim( $entry['alt'][ $lang ] ) ) {
				WP_CLI::error( "media.json: photo $media_key has no $lang alt text. Nothing was changed." );
			}
		}
		$media[ $media_key ]['path'] = $path;
		$media[ $media_key ]['sha1'] = sha1_file( $path );
		$fr_att                      = $media_known[ $media_key ][ pll_default_language() ] ?? 0;
		if ( $fr_att && get_post_meta( $fr_att, MAS_MEDIA_SHA1, true ) !== $media[ $media_key ]['sha1'] ) {
			WP_CLI::error( "media.json: the file of photo $media_key differs from the one already in the media library (attachment $fr_att). Give a new photo a new key. Nothing was changed." );
		}
	}
}
foreach ( $items as $item ) {
	$page_data = json_decode( (string) file_get_contents( $item['file'] ), true );
	mas_media_walk(
		$page_data['content'],
		function ( &$settings ) use ( $item, $media ) {
			if ( isset( $settings['mas_media'] ) && ! isset( $media[ $settings['mas_media'] ] ) ) {
				WP_CLI::error( basename( $item['file'] ) . ': unknown photo ' . $settings['mas_media'] . ' (not in media/media.json). Nothing was changed.' );
			}
		}
	);
}

// forms/NAME.LANG.json (Contact Form 7 forms) are read and checked now too, before anything is changed.
$forms = array();
foreach ( (array) glob( "$dir/forms/*.json" ) as $form_file ) {
	$base = basename( $form_file );
	if ( ! preg_match( '/^([a-z0-9-]+)\.([a-z]{2})\.json$/', $base, $m ) || ! in_array( $m[2], $known_langs, true ) ) {
		WP_CLI::error( "forms/$base: expected NAME.LANG.json with a language of Polylang. Nothing was changed." );
	}
	if ( ! class_exists( 'WPCF7_ContactForm' ) ) {
		WP_CLI::error( "forms/$base: Contact Form 7 must be active. Nothing was changed." );
	}
	$form_data = json_decode( (string) file_get_contents( $form_file ), true );
	$problem   = '';
	if ( ! is_array( $form_data ) || array_is_list( $form_data ) ) {
		$problem = 'is not a JSON object';
	} elseif ( ! is_string( $form_data['title'] ?? null ) || '' === trim( $form_data['title'] ) || ! is_string( $form_data['form'] ?? null ) || '' === trim( $form_data['form'] ) ) {
		$problem = 'needs a title and a form (non-empty texts)';
	} elseif ( ! is_array( $form_data['mail'] ?? null ) || ! is_array( $form_data['messages'] ?? null ) ) {
		$problem = 'needs a mail object and a messages object';
	} elseif ( isset( $form_data['additional_settings'] ) && ! is_string( $form_data['additional_settings'] ) ) {
		$problem = 'additional_settings must be a text';
	} else {
		foreach ( array( 'subject', 'sender', 'recipient', 'body', 'additional_headers' ) as $mail_key ) {
			if ( ! is_string( $form_data['mail'][ $mail_key ] ?? null ) ) {
				$problem = "mail.$mail_key must be a text";
			}
		}
		$known_messages = function_exists( 'wpcf7_messages' ) ? array_keys( wpcf7_messages() ) : array();
		foreach ( $form_data['messages'] as $message_key => $message ) {
			if ( ! is_string( $message ) ) {
				$problem = "messages.$message_key must be a text";
			} elseif ( ! in_array( (string) $message_key, $known_messages, true ) ) {
				$problem = "messages.$message_key is not a Contact Form 7 message key";
			}
		}
	}
	if ( $problem ) {
		WP_CLI::error( "forms/$base $problem. Nothing was changed." );
	}
	$forms[] = array(
		'key'  => $m[1] . '.' . $m[2],
		'lang' => $m[2],
		'data' => $form_data,
	);
}

// Look for existing pages first: without --force nothing at all is changed.
$by_key   = mas_content_pages_by_key();
$existing = array();
foreach ( $items as $item ) {
	$id = $by_key[ $item['key'] ] ?? mas_content_page_by_slug( $item['slug'], $item['lang'] );
	if ( $id ) {
		$existing[ $item['key'] ] = $id;
	}
}
if ( $existing && ! $force ) {
	WP_CLI::error( 'Already there: ' . implode( ', ', array_keys( $existing ) ) . '. Nothing was imported or changed. Use --force to overwrite these pages from the files in content/.' );
}

// Step 1: import every new page as a draft with no language and no content key. The existing pages, the front
// page and the menus are not touched yet. Any failure removes the new pages again and stops here.
$source        = Plugin::$instance->templates_manager->get_source( 'local' );
$staged        = array();
$media_created = array();
$abort         = function ( $message ) use ( &$staged, &$media_created ) {
	foreach ( $staged as $staged_item ) {
		wp_delete_post( $staged_item['id'], true );
	}
	// Translations first, then the French attachment: the shared file goes with the last one.
	foreach ( array_reverse( $media_created ) as $att ) {
		wp_delete_attachment( $att, true );
	}
	WP_CLI::error( $message . ' The existing pages, the front page and the menus were not changed.' );
};

// Photos: the French attachment of each key (created once, then reused) and its translation in every other language.
if ( $media ) {
	require_once ABSPATH . 'wp-admin/includes/file.php';
	require_once ABSPATH . 'wp-admin/includes/media.php';
	require_once ABSPATH . 'wp-admin/includes/image.php';
	$default_lang = pll_default_language();
	foreach ( $media as $media_key => $entry ) {
		$by_lang = $media_known[ $media_key ] ?? array();
		if ( empty( $by_lang[ $default_lang ] ) ) {
			$tmp = wp_tempnam( $entry['file'] );
			if ( ! $tmp || ! copy( $entry['path'], $tmp ) ) {
				if ( $tmp ) {
					@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors
				}
				$abort( "Photo $media_key: could not copy media/" . $entry['file'] . ' to a temporary file.' );
			}
			// Only this script makes the translations (Polylang could otherwise copy a new upload into every language).
			add_filter( 'pll_enable_duplicate_media', '__return_false', 99 );
			$att = media_handle_sideload( array( 'name' => $entry['file'], 'tmp_name' => $tmp ), 0, $media_key );
			remove_filter( 'pll_enable_duplicate_media', '__return_false', 99 );
			if ( is_wp_error( $att ) ) {
				@unlink( $tmp ); // phpcs:ignore WordPress.PHP.NoSilencedErrors
				$abort( "Photo $media_key: the media library refused media/" . $entry['file'] . ': ' . $att->get_error_message() );
			}
			$media_created[] = (int) $att;
			pll_set_post_language( $att, $default_lang );
			update_post_meta( $att, MAS_MEDIA_KEY, $media_key );
			update_post_meta( $att, MAS_MEDIA_SHA1, $entry['sha1'] );
			$by_lang = array( $default_lang => (int) $att );
			WP_CLI::log( "Added photo $media_key to the media library (attachment $att)." );
		}
		foreach ( $known_langs as $lang ) {
			if ( empty( $by_lang[ $lang ] ) ) {
				$tr = (int) PLL()->model->post->create_media_translation( $by_lang[ $default_lang ], $lang );
				if ( ! $tr ) {
					$abort( "Photo $media_key: Polylang could not create its $lang translation." );
				}
				$media_created[] = $tr;
				update_post_meta( $tr, MAS_MEDIA_KEY, $media_key );
				update_post_meta( $tr, MAS_MEDIA_SHA1, $entry['sha1'] );
				$by_lang[ $lang ] = $tr;
			}
			update_post_meta( $by_lang[ $lang ], '_wp_attachment_image_alt', wp_slash( $entry['alt'][ $lang ] ) );
		}
		$media_known[ $media_key ] = $by_lang;
	}
}
foreach ( $items as $item ) {
	$name = basename( $item['file'] );
	try {
		$imported = $source->import_template( $name, $item['file'] );
	} catch ( \Throwable $e ) {
		$abort( "Import of $name failed: " . $e->getMessage() );
	}
	if ( is_wp_error( $imported ) ) {
		$abort( "Import of $name failed: " . $imported->get_error_message() );
	}
	$id = (int) ( $imported[0]['template_id'] ?? 0 );
	if ( ! $id ) {
		$abort( "Import of $name did not return a page." );
	}
	$staged[] = $item + array( 'id' => $id );
	if ( 'page' !== get_post_type( $id ) ) {
		$abort( "$name did not create a page (its \"type\" must be wp-page)." );
	}
	wp_update_post( array( 'ID' => $id, 'post_status' => 'draft' ) );
	// Each image widget gets the photo of the page's language.
	$elementor_data = json_decode( (string) get_post_meta( $id, '_elementor_data', true ), true );
	if ( is_array( $elementor_data ) && $media ) {
		$lang = $item['lang'];
		mas_media_walk(
			$elementor_data,
			function ( &$settings ) use ( $lang, $media_known ) {
				if ( isset( $settings['mas_media'] ) ) {
					$att                 = $media_known[ $settings['mas_media'] ][ $lang ];
					$settings['image']   = array(
						'id'     => $att,
						'url'    => wp_get_attachment_url( $att ),
						'source' => 'library',
					);
				}
			}
		);
		update_post_meta( $id, '_elementor_data', wp_slash( wp_json_encode( $elementor_data ) ) );
	}
	WP_CLI::log( "Imported $name as a draft (page $id)." );
}

// Step 2: all imports worked. Now the old pages go and the new ones take their place.
foreach ( $existing as $key => $id ) {
	wp_delete_post( $id, true );
	WP_CLI::log( "Deleted the previous page $key (page $id)." );
}
$ids = array();
foreach ( $staged as $item ) {
	$id = $item['id'];
	pll_set_post_language( $id, $item['lang'] );
	wp_update_post( array( 'ID' => $id, 'post_name' => $item['slug'], 'post_status' => 'publish' ) );
	update_post_meta( $id, MAS_CONTENT_KEY, $item['key'] );
	if ( is_array( $item['seo'] ) ) {
		update_post_meta( $id, 'rank_math_title', wp_slash( $item['seo']['title'] ) );
		update_post_meta( $id, 'rank_math_description', wp_slash( $item['seo']['description'] ) );
	} else {
		delete_post_meta( $id, 'rank_math_title' );
		delete_post_meta( $id, 'rank_math_description' );
	}
	$ids[ $item['name'] ][ $item['lang'] ] = $id;
	WP_CLI::log( 'Published ' . $item['key'] . ' as page ' . $id . ' (/' . get_post_field( 'post_name', $id ) . '/).' );
}

// Translations.
foreach ( $ids as $name => $by_lang ) {
	pll_save_post_translations( $by_lang );
}

// The French home page is the front page (Polylang shows its translation at /en/).
if ( isset( $ids['home']['fr'] ) ) {
	update_option( 'show_on_front', 'page' );
	update_option( 'page_on_front', $ids['home']['fr'] );
	update_option( 'page_for_posts', 0 );
	// Polylang caches the front page of each language (it makes /en/ the address of the English home page).
	PLL()->model->clean_languages_cache();
}

// Menus.
if ( $config ) {
	$location = $config['location'];
	$assigned = PLL()->options->get( 'nav_menus' );
	$theme    = get_option( 'stylesheet' );
	$default  = pll_default_language();
	// What Polylang's own menu screen also stores: the theme's menu locations (default language: the plain
	// location, other languages: LOCATION___LANG). The front end only fills locations that are in this list.
	$locations = (array) get_theme_mod( 'nav_menu_locations', array() );
	foreach ( $config['menus'] as $lang => $menu ) {
		$object  = wp_get_nav_menu_object( $menu['name'] );
		$menu_id = $object ? (int) $object->term_id : wp_create_nav_menu( $menu['name'] );
		if ( is_wp_error( $menu_id ) ) {
			WP_CLI::error( 'Could not create the menu ' . $menu['name'] . ': ' . $menu_id->get_error_message() );
		}
		foreach ( (array) wp_get_nav_menu_items( $menu_id ) as $old ) {
			wp_delete_post( $old->ID, true );
		}
		foreach ( $menu['items'] as $position => $entry ) {
			$args = array(
				'menu-item-title'    => $entry['label'],
				'menu-item-position' => $position + 1,
				'menu-item-status'   => 'publish',
			);
			if ( isset( $entry['page'] ) ) {
				$page_id = $ids[ $entry['page'] ][ $lang ] ?? ( mas_content_pages_by_key()[ $entry['page'] . '.' . $lang ] ?? 0 );
				if ( ! $page_id ) {
					WP_CLI::error( 'menus.json: no page ' . $entry['page'] . ' in language ' . $lang . '.' );
				}
				$args += array(
					'menu-item-type'      => 'post_type',
					'menu-item-object'    => 'page',
					'menu-item-object-id' => $page_id,
				);
			} else {
				$args += array(
					'menu-item-type' => 'custom',
					'menu-item-url'  => $entry['url'],
				);
			}
			wp_update_nav_menu_item( $menu_id, 0, $args );
		}
		$assigned[ $theme ][ $location ][ $lang ] = $menu_id;
		$locations[ $lang === $default ? $location : $location . '___' . $lang ] = $menu_id;
	}
	set_theme_mod( 'nav_menu_locations', $locations );
	$result = PLL()->options->set( 'nav_menus', $assigned );
	if ( $result->has_errors() ) {
		WP_CLI::error( 'Polylang did not accept the menu locations: ' . $result->get_error_message() );
	}
	PLL()->options->save();
}

// Forms: created once, then updated in place (same ID). Only the forms with a _mas_form_key are ever looked at.
foreach ( $forms as $entry ) {
	$found  = get_posts(
		array(
			'post_type'      => 'wpcf7_contact_form',
			'post_status'    => 'any',
			'posts_per_page' => -1,
			'fields'         => 'ids',
			'meta_key'       => MAS_FORM_KEY, // phpcs:ignore WordPress.DB.SlowDBQuery
			'meta_value'     => $entry['key'], // phpcs:ignore WordPress.DB.SlowDBQuery
			'lang'           => '',
		)
	);
	$locale = (string) ( PLL()->model->get_language( $entry['lang'] )->locale ?? '' );
	$data   = $entry['data'];
	$form   = $found ? WPCF7_ContactForm::get_instance( (int) $found[0] ) : WPCF7_ContactForm::get_template( array( 'title' => $data['title'], 'locale' => $locale ) );
	if ( ! $form ) {
		WP_CLI::error( 'Form ' . $entry['key'] . ': Contact Form 7 could not open form ' . (int) $found[0] . '.' );
	}
	$props                        = $form->get_properties();
	$props['form']                = $data['form'];
	$props['mail']                = array_merge(
		(array) $props['mail'],
		$data['mail'],
		array(
			'active'   => true,
			'use_html' => ! empty( $data['mail']['use_html'] ),
		)
	);
	$props['messages']            = array_merge( (array) $props['messages'], $data['messages'] );
	$props['additional_settings'] = (string) ( $data['additional_settings'] ?? '' );
	$form->set_title( $data['title'] );
	$form->set_locale( $locale );
	$form->set_properties( $props );
	$form_id = (int) $form->save();
	if ( ! $form_id ) {
		WP_CLI::error( 'Form ' . $entry['key'] . ': Contact Form 7 could not save it.' );
	}
	update_post_meta( $form_id, MAS_FORM_KEY, $entry['key'] );
	WP_CLI::log( ( $found ? 'Updated' : 'Created' ) . ' the form ' . $entry['key'] . " (form $form_id)." );
}

Plugin::$instance->files_manager->clear_cache();
flush_rewrite_rules( false );
WP_CLI::success( 'Content imported.' );
