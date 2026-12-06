<?php
/**
 * Write the booking form's secret key into wp-config.php as the constant MAS_FORM_HMAC_KEY (Phase 4b, R105).
 *
 *   printf '%s\n' "$FORM_HMAC_KEY" | mas_wp eval-file scripts/wp/set-form-key.php CONFIG_FILE [BACKUP_DIR] --skip-wordpress
 *
 * The key is read from standard input, never from the command line (WP-CLI's --prompt does not work for the value
 * of `wp config set`), and it is never printed. It must be 64 lowercase hex characters. WP-CLI's own
 * WPConfigTransformer adds the constant or replaces its value.
 *
 * R105: wp-config.php is never rewritten in place. The change is made in a temporary file next to it (mode 600, same
 * folder, so the rename stays on one file system), which is then renamed over wp-config.php: an atomic step, so a crash
 * or a full disk leaves the old file or the new one, never a cut one. With BACKUP_DIR, the old file is first copied
 * there as wp-config.php.YYYYmmdd-HHMMSS.bak (mode 600, folder mode 700); if that copy cannot be made, nothing changes.
 * When the constant already has this value the file is not touched and no backup is made. A symbolic link is refused.
 * The only output is the path of the backup (none when nothing changed).
 * Used by scripts/install.sh (no backup: a fresh file) and scripts/set-form-key.sh (backup in backups/); runs without
 * loading WordPress.
 */

// New files (the temporary file, the backup and its folder) are born unreadable by others, whoever calls this helper.
umask( 0077 );
$mas_tmp = '';
register_shutdown_function(
	function () use ( &$mas_tmp ) {
		if ( '' !== $mas_tmp && file_exists( $mas_tmp ) ) {
			unlink( $mas_tmp );
		}
	}
);
$mas_fail = function ( $message ) {
	fwrite( STDERR, 'Error: ' . $message . "\n" );
	exit( 1 ); // The shutdown function removes the temporary file.
};
// Creates PATH (it must not exist), mode 600, with DATA; true when every byte was written and flushed to disk.
$mas_write_new = function ( $path, $data ) {
	$h = @fopen( $path, 'x' ); // phpcs:ignore WordPress.PHP.NoSilencedErrors
	if ( ! $h ) {
		return false;
	}
	$ok = chmod( $path, 0600 ) && strlen( $data ) === fwrite( $h, $data ) && fflush( $h ) && fsync( $h );
	return fclose( $h ) && $ok;
};

$config     = isset( $args[0] ) ? (string) $args[0] : '';
$backup_dir = isset( $args[1] ) ? rtrim( (string) $args[1], '/' ) : '';
if ( '' === $config || is_link( $config ) || ! is_file( $config ) || ! is_writable( $config ) ) {
	$mas_fail( 'set-form-key.php needs the path of a writable wp-config.php that is not a symbolic link. Nothing was changed.' );
}
$key = trim( (string) fgets( STDIN ) );
if ( ! preg_match( '/^[a-f0-9]{64}$/', $key ) ) {
	$mas_fail( 'the key on standard input is not 64 lowercase hex characters (the value is not shown). Nothing was changed.' );
}
$old = file_get_contents( $config );
if ( false === $old || '' === trim( $old ) ) {
	$mas_fail( 'wp-config.php cannot be read or is empty. Nothing was changed.' );
}

// 1. The change, made in a temporary file next to wp-config.php.
for ( $i = 0; $i < 5 && '' === $mas_tmp; $i++ ) {
	$try = dirname( $config ) . '/.wp-config.php.' . bin2hex( random_bytes( 6 ) ) . '.tmp';
	if ( $mas_write_new( $try, $old ) ) {
		$mas_tmp = $try;
	} elseif ( file_exists( $try ) && ! is_link( $try ) ) {
		unlink( $try ); // Created but not written completely (for example a full disk).
	}
}
if ( '' === $mas_tmp ) {
	$mas_fail( 'cannot create a temporary file next to wp-config.php (is its folder writable, is the disk full?). Nothing was changed.' );
}
try {
	$transformer = new WPConfigTransformer( $mas_tmp );
	$transformer->update( 'constant', 'MAS_FORM_HMAC_KEY', $key, array( 'add' => true, 'normalize' => false ) );
} catch ( Exception $e ) {
	$mas_fail( 'the constant could not be written (' . $e->getMessage() . '). Nothing was changed.' );
}
$new = file_get_contents( $mas_tmp );
if ( $new === $old ) {
	exit( 0 ); // Already set: wp-config.php is not touched, no backup.
}
if ( false === $new || false === strpos( $new, 'MAS_FORM_HMAC_KEY' ) || strlen( $new ) < strlen( $old ) ) {
	$mas_fail( 'the new wp-config.php does not look right. Nothing was changed.' );
}
// Flush the temporary file to disk before it replaces wp-config.php (WPConfigTransformer wrote it).
$h = fopen( $mas_tmp, 'r' );
if ( ! $h || ! fsync( $h ) || ! fclose( $h ) ) {
	$mas_fail( 'the temporary file could not be flushed to disk. Nothing was changed.' );
}

// 2. The backup of the old file (set-form-key.sh only). Without it nothing changes.
$backup = '';
if ( '' !== $backup_dir ) {
	if ( ! is_link( $backup_dir ) && ! file_exists( $backup_dir ) ) {
		@mkdir( $backup_dir, 0700 ); // phpcs:ignore WordPress.PHP.NoSilencedErrors
	}
	clearstatcache();
	// After mkdir: still a real folder (not a link), owned by this user, mode 700 (chmod only on a real folder).
	$mas_dir_ok = ! is_link( $backup_dir ) && is_dir( $backup_dir )
		&& ( ! function_exists( 'posix_geteuid' ) || fileowner( $backup_dir ) === posix_geteuid() )
		&& chmod( $backup_dir, 0700 ) && ! is_link( $backup_dir );
	clearstatcache();
	if ( ! $mas_dir_ok || 0700 !== ( fileperms( $backup_dir ) & 0777 ) ) {
		$mas_fail( 'cannot use the backup folder ' . $backup_dir . ' (it must be a folder of this user, not a file or a link). Nothing was changed.' );
	}
	$stamp = gmdate( 'Ymd-His' );
	for ( $i = 0; $i < 100 && '' === $backup; $i++ ) {
		$try = $backup_dir . '/wp-config.php.' . $stamp . ( $i ? '-' . $i : '' ) . '.bak';
		if ( ! file_exists( $try ) && ! is_link( $try ) ) {
			if ( ! $mas_write_new( $try, $old ) ) {
				if ( file_exists( $try ) && ! is_link( $try ) ) {
					unlink( $try );
				}
				$mas_fail( 'cannot write the backup copy of wp-config.php in ' . $backup_dir . '. Nothing was changed.' );
			}
			$backup = $try;
		}
	}
	if ( '' === $backup ) {
		$mas_fail( 'no free backup file name in ' . $backup_dir . '. Nothing was changed.' );
	}
}

// 3. The atomic replacement.
if ( ! rename( $mas_tmp, $config ) ) {
	$mas_fail( 'wp-config.php could not be replaced. It is unchanged.' );
}
$mas_tmp = '';
if ( '' !== $backup ) {
	echo $backup . "\n"; // phpcs:ignore WordPress.Security.EscapeOutput
}
