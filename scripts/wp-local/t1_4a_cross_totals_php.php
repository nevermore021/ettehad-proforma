<?php
/**
 * T1.4a — PHP side of the cross-engine totals parity test.
 *
 * Replays the committed fixture app/test/fixtures/t1_4a_cross_totals.json
 * (produced by an independent Python oracle) through the REAL plugin code:
 *
 *   layer 1: Azin_Invoices::round_percent_of_amount / round_bps_of_amount
 *            (the exact helpers used by prepare_invoice)
 *   layer 2: Azin_Invoices::prepare_invoice() in 'create' mode via a test
 *            subclass (status=draft so no DB snapshot is needed) — this is the
 *            same validation + arithmetic path the REST create handler uses.
 *
 * Cases whose input the server rejects by contract (quantity 0, negative
 * quantity/price, tax < 0, tax > 100) are counted as "server rejects by
 * contract" and must be rejected; they are not arithmetic mismatches.
 *
 * Run:  php scripts/wp-local/t1_4a_cross_totals_php.php
 * Exit code 0 only when there are zero unexpected outcomes.
 */

require_once __DIR__ . '/../php-unit/bootstrap.php';
require_once dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/class-azin-rest.php';

/**
 * Test subclass exposing the protected prepare_invoice().
 */
class Azin_T14a_Invoices extends Azin_Invoices {
	public static function t14a_prepare( $params ) {
		return self::prepare_invoice( $params, 'create', null );
	}
}

$fixture_path = dirname( __DIR__, 2 ) . '/app/test/fixtures/t1_4a_cross_totals.json';
$raw          = file_get_contents( $fixture_path );
if ( false === $raw ) {
	fwrite( STDERR, "cannot read fixture: {$fixture_path}\n" );
	exit( 2 );
}
$fixture = json_decode( $raw, true );
if ( ! is_array( $fixture ) || ! isset( $fixture['cases'] ) ) {
	fwrite( STDERR, "fixture is not valid JSON\n" );
	exit( 2 );
}

$pass = 0;
$fail = 0;
$rejected_by_contract = 0;
$failures             = array();

/**
 * Mirror the server's validation contract on raw fixture input, so we can
 * tell "server rejects" (expected) from "server computes" (must match).
 */
function azin_t14a_is_rejected_by_contract( array $in ) {
	foreach ( $in['items'] as $it ) {
		if ( $it['q'] <= 0 || $it['q'] > 1000000 ) {
			return true; // to_positive_number.
		}
		if ( $it['p'] < 0 || $it['p'] > 9000000000000000 ) {
			return true; // to_nonneg_int.
		}
		if ( (float) $it['q'] * (float) $it['p'] > 9000000000000000 ) {
			return true;
		}
	}
	if ( $in['tax'] < 0 || $in['tax'] > 100 ) {
		return true; // tax_percent must be 0..100 (server returns 400).
	}
	if ( $in['shipping'] < 0 ) {
		return true; // to_nonneg_int on shipping.
	}
	if ( 'amount' === $in['dtype'] && $in['discount'] < 0 ) {
		return true;
	}
	return false;
}

foreach ( $fixture['cases'] as $i => $case ) {
	$in     = $case['in'];
	$expect = $case['expect'];

	// ---- layer 1: helpers directly (always computable, even for rejected input,
	// because the helpers clamp to >= 0 themselves) ------------------------
	$subtotal_l1 = 0;
	foreach ( $in['items'] as $it ) {
		$subtotal_l1 += max( 0, (int) $it['q'] ) * max( 0, (int) $it['p'] );
	}
	$dv = max( 0, (int) $in['discount'] );
	if ( 'percent' === $in['dtype'] ) {
		$discount_l1 = Azin_Invoices::round_percent_of_amount( $subtotal_l1, min( 100, $dv ) );
	} else {
		$discount_l1 = min( $dv, $subtotal_l1 );
	}
	$taxable_l1 = $subtotal_l1 - $discount_l1 + max( 0, (int) $in['shipping'] );
	$tax_l1     = Azin_Invoices::round_bps_of_amount( $taxable_l1, (int) $expect['bps'] );
	$l1         = array(
		'subtotal'        => $subtotal_l1,
		'discount_amount' => $discount_l1,
		'taxable'         => $taxable_l1,
		'tax_amount'      => $tax_l1,
		'total'           => $taxable_l1 + $tax_l1,
	);
	$l1_diff = array();
	foreach ( $l1 as $k => $v ) {
		if ( $v !== $expect[ $k ] ) {
			$l1_diff[] = "$k expected {$expect[$k]} got $v";
		}
	}
	if ( empty( $l1_diff ) ) {
		++$pass;
	} else {
		++$fail;
		$failures[] = "#{$i} L1 helpers: " . implode( '; ', $l1_diff );
	}

	// ---- layer 2: the real prepare_invoice() path ----------------------------
	$items_param = array();
	foreach ( $in['items'] as $it ) {
		$items_param[] = array(
			'description' => 'item',
			'quantity'    => $it['q'],
			'unit_price'  => $it['p'],
		);
	}
	$params = array(
		'status'        => 'draft',
		'brand_id'      => 't14a',
		'customer'      => array(
			'name'    => 'T1.4a',
			'phone'   => '09120000000',
			'address' => 'test',
		),
		'items'         => $items_param,
		'discount'      => $in['discount'],
		'discount_type' => $in['dtype'],
		'shipping'      => $in['shipping'],
		'tax_percent'   => $in['tax'],
	);
	$data = Azin_T14a_Invoices::t14a_prepare( $params );
	$is_error = $data instanceof WP_Error;
	if ( azin_t14a_is_rejected_by_contract( $in ) ) {
		if ( $is_error ) {
			++$rejected_by_contract;
		} else {
			++$fail;
			$failures[] = "#{$i} L2: server accepted input it must reject by contract";
		}
		continue;
	}
	if ( $is_error ) {
		++$fail;
		$failures[] = "#{$i} L2: server returned error " . $data->get_error_code() . ' ' . $data->get_error_message();
		continue;
	}
	$l2 = array(
		'subtotal'        => $data['subtotal'],
		'discount_amount' => $data['discount_amount'],
		'taxable'         => $data['subtotal'] - $data['discount_amount'] + $data['shipping'],
		'shipping'        => $data['shipping'],
		'tax_amount'      => $data['tax_amount'],
		'total'           => $data['total'],
	);
	$l2_diff = array();
	foreach ( $l2 as $k => $v ) {
		if ( $v !== $expect[ $k ] ) {
			$l2_diff[] = "$k expected {$expect[$k]} got $v";
		}
	}
	if ( empty( $l2_diff ) ) {
		++$pass;
	} else {
		++$fail;
		$failures[] = "#{$i} L2 prepare_invoice: " . implode( '; ', $l2_diff );
	}
}

$total = count( $fixture['cases'] );
echo "T1.4a PHP cross-engine parity\n";
echo "  cases: {$total} (edge {$fixture['_meta']['edge_cases']} + random {$fixture['_meta']['random_cases']}, seed {$fixture['_meta']['seed']})\n";
echo "  layer1 = helpers, layer2 = real prepare_invoice() (draft mode)\n";
echo "  PASS: {$pass}\n";
echo "  FAIL: {$fail}\n";
echo "  L2 rejected-by-contract (expected 400): {$rejected_by_contract}\n";
foreach ( array_slice( $failures, 0, 40 ) as $f ) {
	echo "  - {$f}\n";
}
echo ( 0 === $fail ) ? "RESULT: OK (0 divergence)\n" : "RESULT: DIVERGENCE\n";
exit( 0 === $fail ? 0 : 1 );
