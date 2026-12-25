<?php
/**
 * T1.3c backend parity: feed the same 31 oracle scenarios to the REAL plugin
 * rounding helpers (Azin_Invoices::round_percent_of_amount / round_bps_of_amount
 * and the exact tax_percent -> tax_bps normalisation used by the invoice
 * handler) on the isolated local WP, and compare with the Python oracle.
 */
define( 'WP_INSTALLING', true );
require_once __DIR__ . '/wordpress/wp-load.php';
// WP_INSTALLING short-circuits plugin loading in CLI; load the real plugin file
// directly so the real Azin_* classes under test are available.
if ( ! defined( 'AZIN_PROFORMA_DIR' ) ) {
	require_once WP_PLUGIN_DIR . '/azin-proforma-api/azin-proforma-api.php';
}

$oracle = json_decode( file_get_contents( $argv[1] ), true );
if ( ! is_array( $oracle ) ) { fwrite( STDERR, "oracle not loaded\n" ); exit( 2 ); }

$pass = 0; $fail = 0; $rows = array();
foreach ( $oracle['scenarios'] as $s ) {
	$subtotal = 0;
	foreach ( $s['items'] as $it ) {
		$q = max( 0, (int) $it['qty'] ); $p = max( 0, (int) $it['price'] );
		$subtotal += $q * $p;   // server sums item totals = qty*price (int, 64-bit)
	}
	$dv = max( 0, (int) $s['discountValue'] );
	if ( 'percent' === $s['discountType'] ) {
		$discount = Azin_Invoices::round_percent_of_amount( $subtotal, min( 100, $dv ) );
	} else {
		$discount = min( $dv, $subtotal );
	}
	$ship     = max( 0, (int) $s['shipping'] );
	$taxable  = $subtotal - $discount + $ship;
	// exact handler normalisation:
	$tax_number  = Azin_Util::to_number( $s['taxPercent'] );
	$tax_percent = round( (float) $tax_number, 2 );
	$tax_bps     = (int) round( $tax_percent * 100 );
	$tax_bps     = max( 0, min( 10000, $tax_bps ) );
	$tax         = Azin_Invoices::round_bps_of_amount( $taxable, $tax_bps );
	$total       = $taxable + $tax;

	$e     = $s['expected'];
	$got   = array( 'subtotal' => $subtotal, 'discountAmount' => $discount, 'taxable' => $taxable, 'shipping' => $ship, 'taxAmount' => $tax, 'total' => $total );
	$diffs = array();
	foreach ( $e as $k => $v ) { if ( $v !== $got[ $k ] ) { $diffs[] = "$k: expected $v got " . $got[ $k ]; } }
	if ( $diffs ) { $fail++; echo "FAIL {$s['name']} -> " . implode( '; ', $diffs ) . " (tax_bps=$tax_bps)\n"; }
	else { $pass++; }
	$rows[] = array( 'name' => $s['name'], 'tax_bps_php' => $tax_bps, 'ok' => ! $diffs );
}
echo "\n$pass/" . ( $pass + $fail ) . " scenarios match the oracle on PHP\n";
if ( isset( $argv[2] ) ) { file_put_contents( $argv[2], wp_json_encode( $rows, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE ) . "\n" ); }
exit( $fail ? 1 : 0 );
