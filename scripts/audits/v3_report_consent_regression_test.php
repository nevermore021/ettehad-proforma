<?php
/**
 * Standalone regression test for the dataset-consent privacy gate
 * (Azin_Reports::validate_report_input consent_to_dataset).
 *
 * Added by the V3 report/lab security audit. It is intentionally NOT wired
 * into scripts/php-unit/run.php (owned by another agent); the file owner can
 * move these assertions into the main suite.
 *
 * Run:
 *   php -d extension_dir=... -d extension=zip scripts/audits/v3_report_consent_regression_test.php
 *
 * @package Azin_Proforma
 */

require __DIR__ . '/../php-unit/bootstrap.php';

$pass = 0;
$fail = 0;

/**
 * Assert helper.
 *
 * @param string $label     Test label.
 * @param bool   $condition Condition.
 * @return void
 */
function azin_consent_check( $label, $condition ) {
	global $pass, $fail;
	if ( $condition ) {
		$pass++;
		echo 'PASS  ' . $label . "\n";
	} else {
		$fail++;
		echo 'FAIL  ' . $label . "\n";
	}
}

/**
 * Validate a consent value with a minimal otherwise-valid report payload.
 *
 * @param mixed $value Raw consent value.
 * @param bool  $send  Whether to include the key at all.
 * @return mixed
 */
function azin_consent_run( $value, $send = true ) {
	$params = array(
		'error_type'  => 'ocr_wrong',
		'description' => 'consent regression probe',
	);
	if ( $send ) {
		$params['consent_to_dataset'] = $value;
	}
	return Azin_Reports::validate_report_input( $params );
}

// Missing key defaults OFF.
$missing = azin_consent_run( null, false );
azin_consent_check( 'missing consent defaults to 0', is_array( $missing ) && 0 === $missing['consent_to_dataset'] );

// Explicit boolean / whitelisted scalar forms.
$truthy = array( true, 1, '1', 'true', 'TRUE', 'yes', 'on' );
foreach ( $truthy as $value ) {
	$res = azin_consent_run( $value );
	azin_consent_check( 'truthy ' . var_export( $value, true ) . ' records consent 1', is_array( $res ) && 1 === $res['consent_to_dataset'] );
}
$falsy = array( false, 0, '0', 'false', 'FALSE', 'no', 'off', '', null );
foreach ( $falsy as $value ) {
	$res = azin_consent_run( $value );
	azin_consent_check( 'falsy ' . var_export( $value, true ) . ' records consent 0', is_array( $res ) && 0 === $res['consent_to_dataset'] );
}

// Malformed / ambiguous values must be rejected, never coerced to opt-in.
$invalid = array( 'maybe', 'yes please', '2', 2, -1, 1.5, array( 'yes' ), array( 'consent' => true ) );
foreach ( $invalid as $value ) {
	$res = azin_consent_run( $value );
	$is_error = is_wp_error( $res )
		&& 'azin_invalid_input' === $res->get_error_code()
		&& 400 === ( (array) $res->get_error_data() )['status']
		&& 'consent_to_dataset' === ( (array) $res->get_error_data() )['field'];
	azin_consent_check( 'invalid ' . var_export( $value, true ) . ' rejected with 400 field=consent_to_dataset', $is_error );
}

echo "\nPASS: {$pass}  FAIL: {$fail}\n";
exit( $fail > 0 ? 1 : 0 );
