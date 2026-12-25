<?php
/**
 * Local-only helper for the isolated test site. Never touches the live site.
 *
 *   php localadmin.php mobile <0912xxxxxxx>   set azin_mobile on user id=1 (admin)
 *   php localadmin.php otp <0912xxxxxxx>      print the newest pending OTP code for that mobile
 *   php localadmin.php expire <0912xxxxxxx>   mark the newest OTP row of that mobile as expired
 *                                               (simulates TTL/attempts exhaustion without waiting)
 *   php localadmin.php reset                  remove every azin_* row created by tests (keeps schema)
 *   php localadmin.php invoice <id>           print the RAW stored columns of one invoice row
 *                                               (items_json / meta_json / totals / lock fields as stored,
 *                                               so a test can prove byte-for-byte immutability)
 *   php localadmin.php invoices                print the raw rows (same columns) of every invoice, id order
 */
define( 'WP_INSTALLING', true );
require_once __DIR__ . '/wordpress/wp-load.php';
require_once ABSPATH . 'wp-admin/includes/plugin.php';
// WP_INSTALLING short-circuits plugin loading in CLI; load the real plugin
// file directly so Azin_DB (table names) is available.
if ( ! defined( 'AZIN_PROFORMA_DIR' ) ) {
	require_once WP_PLUGIN_DIR . '/azin-proforma-api/azin-proforma-api.php';
}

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
	case 'invoice':
	case 'invoices':
		global $wpdb;
		$table = Azin_DB::invoices_table();
		$cols  = 'id, number, status, brand_id, price_list_version, items_json, subtotal, discount_value, discount_type, discount_amount, shipping, tax_percent, tax_amount, total, notes, valid_until, meta_json, revision, root_invoice_id, supersedes_id, is_current, issued_at, locked_at, created_at, updated_at';
		$sql   = 'invoice' === $cmd
			? $wpdb->prepare( "SELECT {$cols} FROM {$table} WHERE id = %d", (int) ( $argv[2] ?? 0 ) )
			: "SELECT {$cols} FROM {$table} ORDER BY id ASC";
		$rows  = 'invoice' === $cmd ? array( $wpdb->get_row( $sql ) ) : $wpdb->get_results( $sql );
		$out   = array();
		foreach ( $rows as $r ) {
			if ( ! $r ) {
				continue;
			}
			$out[] = array(
				'id'                 => (int) $r->id,
				'number'             => (string) $r->number,
				'status'             => (string) $r->status,
				'brand_id'           => (string) $r->brand_id,
				'price_list_version' => (string) $r->price_list_version,
				'items_json_sha256'  => hash( 'sha256', (string) $r->items_json ),
				'meta_json_sha256'   => hash( 'sha256', (string) $r->meta_json ),
				'subtotal'           => (int) $r->subtotal,
				'discount_value'     => (int) $r->discount_value,
				'discount_type'      => (string) $r->discount_type,
				'discount_amount'    => (int) $r->discount_amount,
				'shipping'           => (int) $r->shipping,
				'tax_percent'        => (string) $r->tax_percent,
				'tax_amount'         => (int) $r->tax_amount,
				'total'              => (int) $r->total,
				'notes'              => (string) $r->notes,
				'valid_until'        => (string) $r->valid_until,
				'revision'           => (int) $r->revision,
				'root_invoice_id'    => (int) $r->root_invoice_id,
				'supersedes_id'      => (int) $r->supersedes_id,
				'is_current'         => (int) $r->is_current,
				'issued_at'          => (string) $r->issued_at,
				'locked_at'          => (string) $r->locked_at,
				'created_at'         => (string) $r->created_at,
				'updated_at'         => (string) $r->updated_at,
			);
		}
		// Compact JSON on one line so the test harness can parse it as a whole.
		echo wp_json_encode( 'invoice' === $cmd ? ( $out[0] ?? null ) : $out, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES ), "\n";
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
		fwrite( STDERR, "usage: mobile|otp|expire|reset|invoice <id>|invoices\n" );
		exit( 1 );
}
