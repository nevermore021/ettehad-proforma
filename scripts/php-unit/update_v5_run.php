<?php
/**
 * Standalone V5 signed-manifest / mandatory-policy tests (does not modify run.php).
 * Run: php scripts/php-unit/update_v5_run.php
 */
require_once __DIR__ . '/bootstrap.php';

$pass = 0;
$fail = 0;
function v5_update_check( $name, $ok, $detail = '' ) {
	global $pass, $fail;
	if ( $ok ) {
		++$pass;
		echo "PASS  {$name}\n";
	} else {
		++$fail;
		echo "FAIL  {$name}" . ( '' !== $detail ? " — {$detail}" : '' ) . "\n";
	}
}

$path = Azin_Update::manifest_path();
$dir  = dirname( $path );
if ( ! is_dir( $dir ) ) {
	mkdir( $dir, 0777, true );
}
@unlink( $path );

$payload = '{"apk_url":"https://example.test/app.apk","mandatory":true,"min_supported_build":7,"sha256":"' . str_repeat( 'b', 64 ) . '","size":12345,"supported_platform":"android","update_type":"mandatory","version":"9.0.0","version_code":8}';
$base    = array(
	'version'                   => '9.0.0',
	'version_code'              => 8,
	'minimum_supported_version' => '8.0.0',
	'min_supported_build'       => 7,
	'mandatory'                 => true,
	'update_type'               => 'mandatory',
	'apk_url'                   => 'https://example.test/app.apk',
	'size'                      => 12345,
	'sha256'                    => str_repeat( 'b', 64 ),
	'supported_platform'        => 'android',
	'download_enabled'          => true,
	'changelog'                 => array( 'line one' ),
	'signature'                 => 'ZHVtbXktc2lnbmF0dXJl',
	'signature_algorithm'       => 'ed25519',
	'signed_payload'            => $payload,
);
file_put_contents( $path, json_encode( $base ) );

$req = function ( $version_code ) {
	return Azin_Update::rest_update( new WP_REST_Request( array( 'platform' => 'android', 'version_code' => $version_code ) ) )->get_data();
};
$old = $req( 6 );
$l   = $old['latest'];
v5_update_check( 'signed manifest is offered for an older build', true === $old['update_available'] && 8 === $l['version_code'] );
v5_update_check( 'mandatory policy is reflected in response', 'mandatory' === $old['update_type'] && true === $l['mandatory'] );
v5_update_check( 'signature envelope is passed through', 'ed25519' === $l['signature_algorithm'] && $payload === $l['signed_payload'] && 'ZHVtbXktc2lnbmF0dXJl' === $l['signature'] );
v5_update_check( 'signed payload bytes are not re-encoded', false !== strpos( $l['signed_payload'], '"min_supported_build":7' ) );
v5_update_check( 'latest build is not offered an update', false === $req( 8 )['update_available'] && 'none' === $req( 8 )['update_type'] );

$min_only             = $base;
$min_only['mandatory'] = false;
$min_only['update_type'] = 'optional';
file_put_contents( $path, json_encode( $min_only ) );
$old_min = $req( 6 );
v5_update_check( 'min_supported_build forces older builds even when mandatory=false', true === $old_min['update_available'] && 'mandatory' === $old_min['update_type'] );
v5_update_check( 'build at/above min_supported_build gets optional update', 'optional' === $req( 7 )['update_type'] && true === $req( 7 )['update_available'] );

$partial = $base;
unset( $partial['signed_payload'] );
file_put_contents( $path, json_encode( $partial ) );
$old_partial = $req( 6 );
v5_update_check( 'partial signature envelope is not exposed', ! isset( $old_partial['latest']['signature'] ) && ! isset( $old_partial['latest']['signed_payload'] ) );

$unsigned = $base;
unset( $unsigned['signature'], $unsigned['signature_algorithm'], $unsigned['signed_payload'] );
file_put_contents( $path, json_encode( $unsigned ) );
$old_unsigned = $req( 6 );
v5_update_check( 'legacy unsigned manifest still normalizes for old clients', true === $old_unsigned['update_available'] && ! isset( $old_unsigned['latest']['signed_payload'] ) );

$bad_alg = $base;
$bad_alg['signature_algorithm'] = 'rsa';
file_put_contents( $path, json_encode( $bad_alg ) );
v5_update_check( 'unsupported signature algorithm is not exposed', ! isset( $req( 6 )['latest']['signature'] ) );

@unlink( $path );
echo "\n== Result ==\nPASS: {$pass}  FAIL: {$fail}\n";
exit( $fail > 0 ? 1 : 0 );
