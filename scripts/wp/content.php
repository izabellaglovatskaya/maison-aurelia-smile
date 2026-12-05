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
 */

use Elementor\Plugin;

const MAS_CONTENT_KEY = '_mas_content_key';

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
	if ( ! is_array( $data ) || empty( $data['content'] ) || empty( $data['title'] ) ) {
		WP_CLI::error( basename( $file ) . ' is not an Elementor export (content and title are required).' );
	}
	$items[] = array(
		'file' => $file,
		'name' => $m[1],
		'lang' => $m[2],
		'key'  => $m[1] . '.' . $m[2],
		'slug' => sanitize_title( $data['title'] ),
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
$source = Plugin::$instance->templates_manager->get_source( 'local' );
$staged = array();
$abort  = function ( $message ) use ( &$staged ) {
	foreach ( $staged as $staged_item ) {
		wp_delete_post( $staged_item['id'], true );
	}
	WP_CLI::error( $message . ' The existing pages, the front page and the menus were not changed.' );
};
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

Plugin::$instance->files_manager->clear_cache();
flush_rewrite_rules( false );
WP_CLI::success( 'Content imported.' );
