<?php
/**
 * Standalone, read-only security probe for the V3 report center, AI lab and
 * update-server audit.
 *
 * This is NOT part of the normal PHP unit suite. It reuses the pure-PHP
 * WordPress stubs from scripts/php-unit/bootstrap.php, exercises the real
 * production classes, and prints OBSERVED behaviour (it never asserts that a
 * known gap is acceptable). The companion audit report interprets each line.
 *
 * Run:
 *   php -d extension_dir=... -d extension=zip scripts/audits/v3_report_lab_security_probe.php
 *
 * It writes only a throwaway manifest under the OS temp directory and removes
 * it at the end. No database, network or live site is touched.
 *
 * @package Azin_Proforma
 */

// Isolate the update-manifest fixture from the unit-suite temp directory.
$azin_audit_content = rtrim( sys_get_temp_dir(), '/\\' ) . '/azin-audit-probe-' . getmypid() . '/wp-content';
define( 'WP_CONTENT_DIR', $azin_audit_content );

require __DIR__ . '/../php-unit/bootstrap.php';

$GLOBALS['azin_probe_count'] = 0;

/**
 * Print one observed value.
 *
 * @param string $id      Probe id.
 * @param string $label   Human label.
 * @param mixed  $value   Observed value.
 * @return void
 */
function azin_probe( $id, $label, $value ) {
	$GLOBALS['azin_probe_count']++;
	$encoded = is_string( $value ) ? $value : json_encode( $value, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES );
	echo $id . ' | ' . $label . ' | ' . $encoded . "\n";
}

/**
 * Summarize a validate_* result without dumping large payloads.
 *
 * @param mixed $result Result.
 * @return string
 */
function azin_probe_summary( $result ) {
	if ( is_wp_error( $result ) ) {
		$data = $result->get_error_data();
		$status = is_array( $data ) && isset( $data['status'] ) ? (int) $data['status'] : 0;
		return 'WP_Error(' . $result->get_error_code() . ', http=' . $status . ')';
	}
	if ( is_array( $result ) ) {
		$keys = array_keys( $result );
		sort( $keys );
		return 'array[' . implode( ',', $keys ) . ']';
	}
	return gettype( $result );
}

echo "== A. Report consent parsing (Azin_Reports::validate_report_input) ==\n";
$consent_cases = array(
	'missing'      => null,
	'bool false'   => false,
	'bool true'    => true,
	'string false' => 'false',
	'string 0'     => '0',
	'int 0'        => 0,
	'int 1'        => 1,
	'string 1'     => '1',
	'string maybe' => 'maybe',
	'array [yes]'  => array( 'yes' ),
	'int -1'       => -1,
	'int 2'        => 2,
);
foreach ( $consent_cases as $case => $raw ) {
	$params = array( 'error_type' => 'ocr_wrong', 'description' => 'probe' );
	if ( 'missing' !== $case ) {
		$params['consent_to_dataset'] = $raw;
	}
	$res = Azin_Reports::validate_report_input( $params );
	azin_probe( 'A', 'consent input=' . $case, azin_probe_summary( $res ) . ( is_array( $res ) ? ' consent=' . (int) $res['consent_to_dataset'] : '' ) );
}

echo "\n== B. Report owner-facing shape (Azin_Reports::report_to_array) ==\n";
$probe_row = (object) array(
	'id' => 42, 'user_id' => 7, 'mobile' => '09120000000', 'page' => '/scan', 'error_type' => 'ocr_wrong',
	'description' => 'wrong total', 'expected' => '1,000,000', 'module' => 'scan',
	'status' => 'resolved', 'priority' => 'high', 'assignee_id' => 3,
	'cause' => 'internal cause', 'corrective_action' => 'internal fix', 'fixed_in_version' => '3.0.1',
	'admin_note' => 'INTERNAL admin note', 'consent_to_dataset' => 1,
	'image_path' => 'private-reports/abc.png', 'image_mime' => 'image/png', 'image_size' => 10,
	'ocr_output_json' => '{"text":"wrong output"}', 'technical_json' => '{"engine":"tesseract"}',
	'device_json' => '{"model":"x"}', 'created_at' => '2026-12-26 10:00:00', 'updated_at' => '2026-12-26 11:00:00',
	'resolved_at' => '2026-12-26 11:00:00',
);
$probe_detail = Azin_Reports::report_to_array( $probe_row, true );
$probe_list   = Azin_Reports::report_to_array( $probe_row, false );
foreach ( array( 'admin_note', 'assignee_id', 'cause', 'corrective_action', 'fixed_in_version', 'image_url', 'has_ocr_output' ) as $field ) {
	azin_probe( 'B1', 'detail.' . $field, array_key_exists( $field, $probe_detail ) ? $probe_detail[ $field ] : '<absent>' );
}
foreach ( array( 'admin_note', 'assignee_id', 'cause', 'corrective_action', 'ocr_output', 'technical' ) as $field ) {
	azin_probe( 'B2', 'list.' . $field, array_key_exists( $field, $probe_list ) ? $probe_list[ $field ] : '<absent>' );
}
azin_probe( 'B3', 'rest_get passes the same detail array to owner and admin', 'see class-azin-reports.php rest_get():1288-1290' );

echo "\n== C. Lab ground-truth/split invariants (Azin_Lab) ==\n";
azin_probe( 'C1', 'split=train without any ground truth', azin_probe_summary( Azin_Lab::validate_ground_truth_input( array( 'split' => 'train' ) ) ) );
azin_probe( 'C2', 'ground_truth_status=approved without any ground truth', azin_probe_summary( Azin_Lab::validate_ground_truth_input( array( 'ground_truth_status' => 'approved' ) ) ) );
$c3 = Azin_Lab::validate_ground_truth_input( array( 'ground_truth' => '', 'ground_truth_status' => 'approved' ) );
azin_probe( 'C3', 'clear ground_truth + keep status approved', is_array( $c3 ) ? 'accepted; ground_truth_json=' . azin_probe_summary( is_array( $c3 ) ? $c3['ground_truth_json'] : null ) . '; status=' . ( $c3['ground_truth_status'] ?? '' ) : azin_probe_summary( $c3 ) );
azin_probe( 'C4', 'guard_split test vs sibling train (block)', azin_probe_summary( Azin_Lab::guard_split( 'test', array( 1 => 'train', 2 => 'test' ), 2 ) ) );
azin_probe( 'C5', 'guard_split train with sibling unassigned (allowed)', azin_probe_summary( Azin_Lab::guard_split( 'train', array( 1 => 'train', 2 => 'unassigned' ), 1 ) ) );
azin_probe( 'C6', 'guard_split unassigned with sibling train (allowed)', azin_probe_summary( Azin_Lab::guard_split( 'unassigned', array( 1 => 'train' ), 2 ) ) );
$c7 = Azin_Lab::validate_run_input( array( 'engine' => 'tesseract' ) );
azin_probe( 'C7', 'run with no metrics (does it invent numbers?)', is_array( $c7 ) ? 'metrics=' . json_encode( $c7['metrics'] ) . ' metrics_json=' . var_export( $c7['metrics_json'], true ) . ' latency=' . var_export( $c7['latency_ms'], true ) : azin_probe_summary( $c7 ) );
azin_probe( 'C8', 'run metric >1 rejected', azin_probe_summary( Azin_Lab::validate_run_input( array( 'engine' => 'x', 'cer' => 1.5 ) ) ) );

echo "\n== D. Update server manifest handling (Azin_Update::rest_update) ==\n";
$upd_path = Azin_Update::manifest_path();
if ( ! is_dir( dirname( $upd_path ) ) ) {
	mkdir( dirname( $upd_path ), 0777, true );
}
$sha = str_repeat( 'a', 64 );
$base = array(
	'version' => '3.0.0', 'version_code' => 4, 'minimum_supported_version' => '2.0.0',
	'release_notes' => 'notes', 'apk_download_url' => 'https://example.test/app.apk',
	'apk_size' => 12345, 'sha256' => $sha, 'release_date' => '2026-12-27T00:00:00Z',
	'supported_platform' => 'android', 'download_enabled' => true, 'changelog' => array( 'line' ),
	'mandatory' => false, 'min_supported_build' => 3,
	'release_url' => 'https://example.test/release',
);
$upd_req = static function ( $version_code, $platform = 'android' ) {
	return Azin_Update::rest_update( new WP_REST_Request( array( 'platform' => $platform, 'version_code' => $version_code ) ) )->get_data();
};
$write_manifest = static function ( $manifest ) use ( $upd_path ) {
	file_put_contents( $upd_path, json_encode( $manifest ) );
};
$upd_summary = static function ( $res ) {
	$l = $res['latest'];
	if ( ! is_array( $l ) ) {
		return $res;
	}
	$sum = 0;
	foreach ( $l['apk_parts'] as $p ) {
		$sum += (int) $p['size'];
	}
	return array(
		'available' => $res['update_available'], 'type' => $res['update_type'],
		'download_enabled' => $l['download_enabled'], 'size' => $l['size'],
		'apk_size' => $l['apk_size'], 'apk_url' => $l['apk_url'],
		'parts' => count( $l['apk_parts'] ), 'parts_size_sum' => $sum,
		'supported_platform' => $l['supported_platform'],
	);
};

$write_manifest( $base );
azin_probe( 'D1', 'valid direct URL, client build 3', $upd_summary( $upd_req( 3 ) ) );
azin_probe( 'D2', 'client build == manifest (4)', $upd_summary( $upd_req( 4 ) ) );
azin_probe( 'D3', 'client build newer than manifest (5)', $upd_summary( $upd_req( 5 ) ) );
azin_probe( 'D4', 'platform omitted', $upd_summary( $upd_req( 3, '' ) ) );
azin_probe( 'D5', 'platform ios', $upd_summary( $upd_req( 3, 'ios' ) ) );

$parts_mismatch = $base;
unset( $parts_mismatch['apk_download_url'] );
$parts_mismatch['apk_parts'] = array(
	array( 'url' => 'https://example.test/p1.bin', 'size' => 6000 ),
	array( 'url' => 'https://example.test/p2.bin', 'size' => 6000 ),
);
$write_manifest( $parts_mismatch );
azin_probe( 'D6', 'parts sum 12000 vs declared apk_size 12345', $upd_summary( $upd_req( 3 ) ) );

$zero_part = $base;
unset( $zero_part['apk_download_url'] );
$zero_part['apk_parts'] = array(
	array( 'url' => 'https://example.test/p1.bin', 'size' => 12345 ),
	array( 'url' => 'https://example.test/p2.bin', 'size' => 0 ),
);
$write_manifest( $zero_part );
azin_probe( 'D7', 'one zero-size part, top-level apk_size 12345', $upd_summary( $upd_req( 3 ) ) );

$not_android = $base;
$not_android['supported_platform'] = 'not-android';
$write_manifest( $not_android );
azin_probe( 'D8', "supported_platform='not-android' queried by android", $upd_summary( $upd_req( 3 ) ) );

$http_part = $parts_mismatch;
$http_part['apk_parts'][1]['url'] = 'http://example.test/p2.bin';
$write_manifest( $http_part );
azin_probe( 'D9', 'one non-HTTPS part', $upd_summary( $upd_req( 3 ) ) );

$no_sha = $base;
$no_sha['sha256'] = 'not-a-sha';
$write_manifest( $no_sha );
azin_probe( 'D10', 'invalid SHA-256', $upd_summary( $upd_req( 3 ) ) );

$forced = $base;
$forced['min_supported_build'] = 4;
$write_manifest( $forced );
azin_probe( 'D11', 'client build 3 below min_supported_build 4', $upd_summary( $upd_req( 3 ) ) );

@unlink( $upd_path );
@rmdir( dirname( $upd_path ) );
@rmdir( dirname( dirname( $upd_path ) ) );
@rmdir( dirname( dirname( dirname( $upd_path ) ) ) );
@rmdir( $azin_audit_content );
@rmdir( dirname( $azin_audit_content ) );

echo "\n== End ==\n";
echo 'probes=' . $GLOBALS['azin_probe_count'] . "\n";
