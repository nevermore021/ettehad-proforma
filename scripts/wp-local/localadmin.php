<?php
/**
 * Local-only helper for the isolated test site. Never touches the live site.
 *
 *   php localadmin.php mobile <0912xxxxxxx>   set azin_mobile on user id=1 (admin)
 *   php localadmin.php otp <0912xxxxxxx>      print the newest pending OTP code for that mobile
 *   php localadmin.php expire <0912xxxxxxx>   mark the newest OTP row of that mobile as expired
 *                                               (simulates TTL/attempts exhaustion without waiting)
 *   php localadmin.php reset                  remove every azin_* row created by tests (keeps schema)
 */
define( 'WP_INSTALLING', true );
require_once __DIR__ . '/wordpress/wp-load.php';
require_once ABSPATH . 'wp-admin/includes/plugin.php';

$cmd = $argv[1] ?? '';
switch ( $cmd ) {
	case 'mobile':
		$uid = (int) ( $argv[3] ?? 1 );
		update_user_meta( $uid, 'azin_mobile', (string) $argv[2] );
		echo wp_json_encode( array( 'user_id' => $uid, 'azin_mobile' => get_user_meta( $uid, 'azin_mobile', true ) ) ), "\n";
		break;
	case 'otp':
		global $wpdb;
		$row = $wpdb->get_row( $wpdb->prepare( "SELECT id, code, status, expires_at FROM {$wpdb->prefix}azin_otp_requests WHERE mobile = %s ORDER BY id DESC LIMIT 1", $argv[2] ) );
		echo wp_json_encode( $row ), "\n";
		break;
	case 'expire':
		global $wpdb;
		$table = $wpdb->prefix . 'azin_otp_requests';
		$row  = $wpdb->get_row( $wpdb->prepare( "SELECT id FROM {$table} WHERE mobile = %s ORDER BY id DESC LIMIT 1", $argv[2] ) );
		$n    = $row ? $wpdb->query( $wpdb->prepare( "UPDATE {$table} SET status = 'expired' WHERE id = %d", (int) $row->id ) ) : 0;
		echo wp_json_encode( array( 'expired_rows' => (int) $n, 'id' => $row ? (int) $row->id : null ) ), "\n";
		break;
	case 'reset':
		global $wpdb;
		$tables = $wpdb->get_col( "SHOW TABLES LIKE '{$wpdb->prefix}azin_%'" );
		$out    = array();
		foreach ( $tables as $t ) {
			$out[ $t ] = $wpdb->query( "DELETE FROM $t" );
		}
		// Rate-limit state lives in transients (options table); clear the azin ones
		// so a fresh test run is not blocked by the previous run's OTP requests.
		$out['transients_azin'] = $wpdb->query( "DELETE FROM {$wpdb->options} WHERE option_name LIKE '\_transient\_azin%' OR option_name LIKE '\_transient\_timeout\_azin%'" );
		echo wp_json_encode( $out ), "\n";
		break;
	default:
		fwrite( STDERR, "usage: mobile|otp|reset\n" );
		exit( 1 );
}
