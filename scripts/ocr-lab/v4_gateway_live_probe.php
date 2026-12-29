<?php
/**
 * Bounded live probe of the REAL v4 server AI gateway against OpenCode Go.
 *
 * This runs Azin_AI::gateway_extract() with the production prompt/schema,
 * the real failover/verifier logic and a real cURL transport. Credentials are
 * loaded at runtime from an external JSON file (never copied here, never
 * printed). The sanitized response (model, attempts, raw_output, normalized
 * result, usage, verification) is written under
 * docs/ocr/evidence/v4-live-gateway/ for independent scoring.
 *
 * Usage:
 *   php scripts/ocr-lab/v4_gateway_live_probe.php \
 *     --image docs/ocr/evidence/v3-benchmark/images/synthetic-invoice.png \
 *     --label synthetic-invoice-deepseek-auto
 *
 * Options:
 *   --image PATH              input image (required)
 *   --label NAME              evidence file prefix (default: probe)
 *   --requested-model ID      send `model` in the request (optional; default primary)
 *   --verify auto|true|false  verification flag (default auto)
 *   --page N, --total-pages N
 *   --ocr-file PATH           optional OCR text (default: image-only like the app)
 *   --out PATH                explicit output JSON (default under evidence dir)
 *   --budget SECONDS          wall-clock budget (default 120; max 180)
 *   --dry-run                 call gateway validation only, no upstream request
 *
 * The external config path can be set with AZIN_OPENCODE_CONFIG. Expected
 * keys (as used by the earlier benchmark): pspf_ai_base, pspf_ai_key,
 * pspf_ai_session. Never commit that file.
 */

if ( PHP_SAPI !== 'cli' ) {
	fwrite( STDERR, "CLI only\n" );
	exit( 2 );
}

require_once dirname( __DIR__ ) . '/php-unit/bootstrap.php';

/**
 * Read a CLI option.
 *
 * @param string      $name    Option name.
 * @param string|null $default Default.
 * @return string|null
 */
function azin_probe_arg( $name, $default = null ) {
	$argv = isset( $_SERVER['argv'] ) && is_array( $_SERVER['argv'] ) ? $_SERVER['argv'] : array();
	$flag = '--' . $name;
	for ( $i = 0; $i < count( $argv ); $i++ ) {
		if ( $argv[ $i ] === $flag ) {
			if ( isset( $argv[ $i + 1 ] ) && 0 !== strpos( (string) $argv[ $i + 1 ], '--' ) ) {
				return (string) $argv[ $i + 1 ];
			}
			return '1';
		}
		if ( 0 === strpos( (string) $argv[ $i ], $flag . '=' ) ) {
			return substr( (string) $argv[ $i ], strlen( $flag ) + 1 );
		}
	}
	return $default;
}

$image = (string) azin_probe_arg( 'image', '' );
if ( '' === $image || ! is_readable( $image ) ) {
	fwrite( STDERR, "--image PATH is required and must be readable\n" );
	exit( 2 );
}
$label    = preg_replace( '/[^A-Za-z0-9._-]+/', '-', (string) azin_probe_arg( 'label', 'probe' ) );
$label    = trim( (string) $label, '-' );
if ( '' === $label ) {
	$label = 'probe';
}
$requested_model = trim( (string) azin_probe_arg( 'requested-model', '' ) );
$verify_arg      = strtolower( trim( (string) azin_probe_arg( 'verify', 'auto' ) ) );
$page            = (int) azin_probe_arg( 'page', '1' );
$total_pages     = (int) azin_probe_arg( 'total-pages', '1' );
$ocr_file        = trim( (string) azin_probe_arg( 'ocr-file', '' ) );
$budget          = (float) azin_probe_arg( 'budget', '120' );
$budget          = max( 10.0, min( 180.0, $budget ) );
$dry_run         = null !== azin_probe_arg( 'dry-run', null );

if ( ! in_array( $verify_arg, array( 'auto', 'true', 'false' ), true ) ) {
	fwrite( STDERR, "--verify must be auto, true or false\n" );
	exit( 2 );
}

$config_path = getenv( 'AZIN_OPENCODE_CONFIG' );
if ( ! is_string( $config_path ) || '' === $config_path ) {
	$config_path = 'D:/myproject/_helpers/opencode-config.json';
}
$cfg = array();
if ( ! $dry_run ) {
	if ( ! is_readable( $config_path ) ) {
		fwrite( STDERR, "External OpenCode config not found; set AZIN_OPENCODE_CONFIG\n" );
		exit( 2 );
	}
	$raw_cfg = file_get_contents( $config_path );
	$cfg     = json_decode( (string) $raw_cfg, true );
	if ( ! is_array( $cfg ) ) {
		fwrite( STDERR, "External OpenCode config is not valid JSON\n" );
		exit( 2 );
	}
	foreach ( array( 'pspf_ai_base', 'pspf_ai_key', 'pspf_ai_session' ) as $key_name ) {
		if ( empty( $cfg[ $key_name ] ) || ! is_string( $cfg[ $key_name ] ) ) {
			fwrite( STDERR, "External config is missing {$key_name}\n" );
			exit( 2 );
		}
	}
}

$bytes = file_get_contents( $image );
if ( false === $bytes || '' === $bytes ) {
	fwrite( STDERR, "Could not read image\n" );
	exit( 2 );
}

$ocr_text = '';
if ( '' !== $ocr_file ) {
	if ( ! is_readable( $ocr_file ) ) {
		fwrite( STDERR, "--ocr-file is not readable\n" );
		exit( 2 );
	}
	$ocr_text = trim( (string) file_get_contents( $ocr_file ) );
}

$base   = $dry_run ? 'https://opencode.ai/zen/go/v1' : (string) $cfg['pspf_ai_base'];
$host   = (string) parse_url( $base, PHP_URL_HOST );
$scheme = strtolower( (string) parse_url( $base, PHP_URL_SCHEME ) );

// Build settings exactly as the v4 plugin resolves them for OpenCode Go.
$settings = Azin_Config::get_settings();
$settings['remote_ai_url']              = $base;
$settings['remote_ai_key']              = $dry_run ? 'dry-run-placeholder' : (string) $cfg['pspf_ai_key'];
$settings['remote_ai_session']          = $dry_run ? 'azin-v4-live-probe' : (string) $cfg['pspf_ai_session'];
$settings['remote_ai_model']            = 'deepseek-v4.1-flash';
$settings['remote_ai_thinking']         = 'disabled';
$settings['remote_ai_max_tokens']       = 12000;
$settings['remote_ai_fallback_models']  = implode( ',', Azin_Config::OPENCODE_FALLBACK_MODELS );
$settings['remote_ai_verifier_model']   = Azin_Config::OPENCODE_VERIFIER_MODEL;
$settings['remote_ai_available_models'] = implode( ',', Azin_Config::OPENCODE_AVAILABLE_MODELS );
$settings['remote_ai_verify_threshold'] = Azin_Config::VERIFY_THRESHOLD_DEFAULT;
$settings['remote_ai_max_attempts']     = Azin_Config::MAX_ATTEMPTS_DEFAULT;

// Real cURL transport for the gateway's injectable transport hook. It returns
// only safe status/body/error codes; credentials live in the request headers
// and are never written to the evidence file.
Azin_AI::$http_transport = static function ( $endpoint, $payload, $headers, $timeout ) {
	$body = wp_json_encode( $payload );
	if ( ! is_string( $body ) ) {
		return array( 'ok' => false, 'status' => 0, 'body' => '', 'error' => 'json_encode_failed' );
	}
	$target_host = strtolower( (string) parse_url( (string) $endpoint, PHP_URL_HOST ) );
	$target_scheme = strtolower( (string) parse_url( (string) $endpoint, PHP_URL_SCHEME ) );
	if ( 'https' !== $target_scheme && 'opencode.ai' !== $target_host ) {
		return array( 'ok' => false, 'status' => 0, 'body' => '', 'error' => 'refused_insecure_endpoint' );
	}
	$ch = curl_init( (string) $endpoint );
	$header_lines = array();
	foreach ( $headers as $name => $value ) {
		$header_lines[] = $name . ': ' . $value;
	}
	// Local standalone PHP on Windows may ship without a CA bundle even though
	// production WordPress/cURL trusts the host CA store. Allow an explicit
	// CA bundle path (never a disabled TLS check).
	$ca_bundle = getenv( 'AZIN_CURL_CAINFO' );
	$ca_bundle = is_string( $ca_bundle ) ? trim( $ca_bundle ) : '';
	$curl_options = array(
		CURLOPT_POST           => true,
		CURLOPT_POSTFIELDS     => $body,
		CURLOPT_RETURNTRANSFER => true,
		CURLOPT_TIMEOUT        => max( 1, (int) $timeout ),
		CURLOPT_CONNECTTIMEOUT => 15,
		CURLOPT_SSL_VERIFYPEER => true,
		CURLOPT_SSL_VERIFYHOST => 2,
		CURLOPT_NOSIGNAL       => 1,
		CURLOPT_HTTPHEADER     => $header_lines,
		CURLOPT_USERAGENT      => 'azin-proforma/v4-live-probe',
	);
	if ( '' !== $ca_bundle && is_readable( $ca_bundle ) ) {
		// Set separately: array_merge() would renumber numeric cURL option keys.
		$curl_options[ CURLOPT_CAINFO ] = $ca_bundle;
	}
	curl_setopt_array( $ch, $curl_options );
	$out  = curl_exec( $ch );
	$code = (int) curl_getinfo( $ch, CURLINFO_HTTP_CODE );
	$errno = (int) curl_errno( $ch );
	curl_close( $ch );
	if ( false === $out ) {
		return array(
			'ok'    => false,
			'status' => 0,
			'body'  => '',
			'error' => 28 === $errno ? 'timeout' : 'curl_error_' . $errno,
		);
	}
	return array( 'ok' => true, 'status' => $code, 'body' => (string) $out, 'error' => '' );
};

$params = array(
	'image_base64' => base64_encode( (string) $bytes ),
	'page'         => $page,
	'total_pages'  => $total_pages,
);
if ( '' !== $requested_model ) {
	$params['model'] = $requested_model;
}
if ( '' !== $ocr_text ) {
	$params['ocr_text'] = $ocr_text;
}
if ( 'true' === $verify_arg ) {
	$params['verify'] = true;
} elseif ( 'false' === $verify_arg ) {
	$params['verify'] = false;
}

$started_at = microtime( true );
if ( $dry_run ) {
	$validated = Azin_AI::validate_extract_params( $params );
	$response  = array(
		'ok'          => ! empty( $validated['ok'] ),
		'http_status' => ! empty( $validated['ok'] ) ? 200 : 400,
		'validated'   => array(
			'image_mime' => $validated['params']['image_mime'] ?? null,
			'page'       => $validated['params']['page'] ?? null,
			'total_pages'=> $validated['params']['total_pages'] ?? null,
			'verify'     => $validated['params']['verify'] ?? null,
			'image_b64_bytes' => isset( $validated['params']['image_b64'] ) ? strlen( (string) $validated['params']['image_b64'] ) : 0,
		),
	);
} else {
	$response = Azin_AI::gateway_extract(
		$params,
		$settings,
		array(
			'enforce_rate_limit' => false,
			'budget_seconds'     => $budget,
		)
	);
}
$elapsed_ms = (int) round( ( microtime( true ) - $started_at ) * 1000 );

$evidence = array(
	'schema'       => 'v4-production-gateway-live-probe/1',
	'generated_at' => gmdate( 'c' ),
	'dry_run'      => $dry_run,
	'probe'        => array(
		'label'            => $label,
		'image'            => basename( $image ),
		'image_sha256'     => hash( 'sha256', (string) $bytes ),
		'image_bytes'      => strlen( (string) $bytes ),
		'ocr_text_supplied'=> '' !== $ocr_text,
		'ocr_text_chars'   => strlen( $ocr_text ),
		'page'             => $page,
		'total_pages'      => $total_pages,
		'requested_model'  => '' !== $requested_model ? $requested_model : null,
		'verify_setting'   => $verify_arg,
		'budget_seconds'   => $budget,
	),
	'gateway_config' => array(
		'base_host'       => $host,
		'base_scheme'     => $scheme,
		'primary_model'   => $settings['remote_ai_model'],
		'fallback_models' => Azin_Config::OPENCODE_FALLBACK_MODELS,
		'verifier_model'  => Azin_Config::OPENCODE_VERIFIER_MODEL,
		'max_attempts'    => Azin_Config::MAX_ATTEMPTS_DEFAULT,
		'verify_threshold'=> Azin_Config::VERIFY_THRESHOLD_DEFAULT,
		'note'            => 'External credentials loaded at runtime; not present in this file.',
	),
	'elapsed_ms'   => $elapsed_ms,
	'response'     => $response,
);

$out = trim( (string) azin_probe_arg( 'out', '' ) );
if ( '' === $out ) {
	$dir = dirname( __DIR__, 2 ) . '/docs/ocr/evidence/v4-live-gateway';
	if ( ! is_dir( $dir ) ) {
		mkdir( $dir, 0775, true );
	}
	$out = $dir . '/' . $label . '-' . gmdate( 'Ymd-His' ) . '.json';
}
$encoded = json_encode( $evidence, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRETTY_PRINT );
if ( false === $encoded || false === file_put_contents( $out, $encoded . "\n" ) ) {
	fwrite( STDERR, "Could not write evidence file\n" );
	exit( 1 );
}

$payload  = isset( $response['payload'] ) && is_array( $response['payload'] ) ? $response['payload'] : array();
$result   = isset( $payload['result'] ) && is_array( $payload['result'] ) ? $payload['result'] : array();
$gateway  = isset( $payload['gateway'] ) && is_array( $payload['gateway'] ) ? $payload['gateway'] : array();
$attempts = isset( $gateway['attempts'] ) && is_array( $gateway['attempts'] ) ? $gateway['attempts'] : array();
$summary  = array(
	'ok'           => ! empty( $response['ok'] ),
	'http_status'  => $response['http_status'] ?? null,
	'error_code'   => $response['code'] ?? null,
	'model'        => $payload['model'] ?? null,
	'used_model'   => $gateway['used_model'] ?? null,
	'fallback'     => $gateway['fallback_used'] ?? null,
	'attempts'     => array_map(
		static function ( $attempt ) {
			return array(
				'model'       => $attempt['model'] ?? null,
				'status'      => $attempt['status'] ?? null,
				'http_status' => $attempt['http_status'] ?? null,
				'length_retry'=> $attempt['length_retry'] ?? null,
			);
		},
		$attempts
	),
	'verification' => array(
		'status'     => $gateway['verification']['status'] ?? null,
		'model'      => $gateway['verification']['model'] ?? null,
		'mismatches' => count( $gateway['verification']['mismatches'] ?? array() ),
	),
	'items'        => isset( $result['items'] ) && is_array( $result['items'] ) ? count( $result['items'] ) : 0,
	'total'        => $result['total'] ?? null,
	'payable'      => $result['payable'] ?? null,
	'currency'     => $result['currency'] ?? null,
	'needs_review' => $result['needs_review'] ?? null,
	'warnings'     => $result['warnings'] ?? array(),
	'latency_ms'   => $payload['latency_ms'] ?? null,
	'raw_output_chars' => isset( $payload['raw_output'] ) ? strlen( (string) $payload['raw_output'] ) : 0,
	'evidence'     => $out,
);
echo json_encode( $summary, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES | JSON_PRETTY_PRINT ) . "\n";
exit( ! empty( $response['ok'] ) ? 0 : 1 );
