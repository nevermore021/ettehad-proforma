<?php
/**
 * Deterministic loopback MOCK OpenAI-compatible upstream for the V4 scan E2E.
 *
 * SCOPE — READ FIRST
 * ------------------
 * This file fakes ONLY the remote model responses so the Android-emulator E2E
 * is deterministic and costs no OpenCode Go allowance. The WordPress plugin
 * gateway (candidate order, failover, validation, verifier trigger policy,
 * comparison, rate limit), the Flutter services/UI and the WordPress database
 * are all REAL. Real OpenCode Go calls with the production prompt/schema are
 * covered separately by live probes and benchmarks — this mock is plumbing/UI
 * evidence, NOT model-accuracy evidence.
 *
 * It is a PHP built-in-server router script. Run it INSIDE the WordPress
 * container on loopback (the plugin allows http://127.0.0.1 only):
 *
 *   php -S 127.0.0.1:9999 /tmp/azin-e2e-mock/azin-e2e-mock-ai.php
 *
 * Environment:
 *   AZIN_E2E_MOCK_DIR  directory for state, log and request file
 *                      (default: sys_get_temp_dir()).
 *
 * Scripted scenarios (request order is asserted by scripts/e2e/android_scan_e2e.sh)
 * ------------------------------------------------------------------------------
 *  1. model=deepseek-v4.1-flash (primary), FIRST call -> HTTP 500.
 *       The real gateway records the failover attempt and moves to the next
 *       candidate (glm-5.4).
 *  2. model=glm-5.4 -> HTTP 200 with the DEGRADED invoice extraction:
 *       same synthetic invoice (scripts/e2e/v4-scan-e2e-invoice.html), but
 *       low top-level confidence (0.71), one low-confidence flagged row and
 *       warnings. The gateway then auto-verifies with gemini-4-argon.
 *  3. model=gemini-4-argon (verifier) -> the matching DEGRADED invoice JSON
 *       (identical critical fields) -> the real comparison reports `agreed`.
 *  4. model=deepseek-v4.1-flash (primary), SECOND call -> HTTP 200 with the
 *       CLEAN invoice extraction (no warnings, per-row confidence, reconciled
 *       totals, high confidence). The gateway skips the verifier
 *       (`not_needed`).
 *  5. model=glm-5.3-flash (explicit "try another model") -> CLEAN invoice JSON.
 *       Used model != configured primary -> the gateway auto-verifies with
 *       gemini-4-argon, which mirrors the last successful extraction scenario
 *       (clean) -> `agreed`.
 *  6. Any other allowlisted model -> CLEAN invoice JSON.
 *
 * The verifier request has no marker in its payload (the gateway sends the same
 * system prompt and user content, only `model` differs), so the verifier mirrors
 * the last successful non-verifier scenario. The mock is single-threaded via
 * `php -S`, so calls are strictly sequential and this is deterministic.
 *
 * No real customer data: the invoice is synthetic and says so on the image.
 */

$azin_mock_dir = getenv( 'AZIN_E2E_MOCK_DIR' );
if ( ! is_string( $azin_mock_dir ) || '' === trim( $azin_mock_dir ) ) {
	$azin_mock_dir = sys_get_temp_dir();
}
$azin_mock_dir = rtrim( $azin_mock_dir, "/\\" );
$azin_mock_state_file = $azin_mock_dir . '/azin-e2e-mock-state.json';
$azin_mock_log_file   = $azin_mock_dir . '/azin-e2e-mock-requests.log';

$GLOBALS['azin_mock'] = array(
	'dir'   => $azin_mock_dir,
	'state' => $azin_mock_state_file,
	'log'   => $azin_mock_log_file,
);

const AZIN_MOCK_PRIMARY     = 'deepseek-v4.1-flash';
const AZIN_MOCK_FALLBACK    = 'glm-5.4';
const AZIN_MOCK_VERIFIER    = 'gemini-4-argon';
const AZIN_MOCK_ALTERNATE   = 'glm-5.3-flash';
const AZIN_MOCK_JSON_FLAGS  = JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES;

/**
 * The synthetic invoice used by the E2E fixture (scripts/e2e/v4-scan-e2e-invoice.html).
 *
 * All critical fields are identical between the `clean` and `degraded`
 * variants; only confidence/warnings/flags differ, which is what the real
 * verification comparison is supposed to ignore or handle deterministically.
 *
 * @param string $variant clean|degraded
 * @return array<string, mixed>
 */
function azin_mock_invoice( $variant ) {
	$degraded = ( 'degraded' === $variant );

	$items = array(
		array(
			'raw_name'     => 'زانویی ۹۰ درجه ۴ اینچ مانیسمان رده ۸۰ (SCH40)',
			'description'  => 'زانویی ۹۰ درجه ۴ اینچ مانیسمان رده ۸۰ (SCH40)',
			'product_code' => null,
			'brand'        => 'آذین نیو پایپ ایران',
			'size'         => '4',
			'spec'         => 'SCH40',
			'quantity'     => 2,
			'unit'         => 'عدد',
			'unit_price'   => 1750000,
			'total'        => 3500000,
			'discount'     => null,
			'tax'          => null,
			'confidence'   => $degraded ? 0.93 : 0.97,
			'needs_review' => false,
			'bbox'         => array( 'x' => 0.08, 'y' => 0.335, 'w' => 0.84, 'h' => 0.038 ),
		),
		array(
			'raw_name'     => 'سه راهی ۴×۴ اینچ مانیسمان',
			'description'  => 'سه راهی ۴×۴ اینچ مانیسمان',
			'product_code' => null,
			'brand'        => 'آذین نیو پایپ ایران',
			'size'         => '4*4',
			'spec'         => null,
			'quantity'     => 1,
			'unit'         => 'عدد',
			'unit_price'   => 2650000,
			'total'        => 2650000,
			'discount'     => null,
			'tax'          => null,
			'confidence'   => $degraded ? 0.55 : 0.95,
			'needs_review' => $degraded,
			'bbox'         => null,
		),
		array(
			'raw_name'     => 'سردنده ۴ اینچ مانیسمان',
			'description'  => 'سردنده ۴ اینچ مانیسمان',
			'product_code' => null,
			'brand'        => 'آذین نیو پایپ ایران',
			'size'         => '4',
			'spec'         => 'مانیسمان رده ۴۰',
			'quantity'     => 4,
			'unit'         => 'عدد',
			'unit_price'   => 630000,
			'total'        => 2520000,
			'discount'     => null,
			'tax'          => null,
			'confidence'   => $degraded ? 0.9 : 0.96,
			'needs_review' => false,
			'bbox'         => array( 'x' => 0.08, 'y' => 0.395, 'w' => 0.84, 'h' => 0.038 ),
		),
		array(
			'raw_name'     => 'کپ ۴ اینچ سنگین',
			'description'  => 'کپ ۴ اینچ سنگین',
			'product_code' => null,
			'brand'        => 'آذین نیو پایپ ایران',
			'size'         => '4',
			'spec'         => 'سنگین',
			'quantity'     => 2,
			'unit'         => 'عدد',
			'unit_price'   => 410000,
			'total'        => 820000,
			'discount'     => null,
			'tax'          => null,
			'confidence'   => $degraded ? 0.92 : 0.96,
			'needs_review' => false,
			'bbox'         => null,
		),
	);

	$warnings = $degraded
		? array(
			'ردیف ۲ (سه راهی ۴×۴ اینچ مانیسمان) در تصویر کمی ناخوانا بود؛ تعداد و قیمت واحد آن را تأیید کنید.',
			'مقدار اطمینان کلی استخراج پایین است (۰٫۷۱)؛ بازبینی دستی توصیه می‌شود.',
		)
		: array();

	return array(
		'seller_name'      => 'بازرگانی آذرین نیو پایپ ایران',
		'seller_phone'     => '02188776655',
		'seller_address'   => 'تهران، خیابان ولیعصر، کوچه بهار، پلاک ۱۲',
		'customer_name'    => 'شرکت تأسیسات مکانیکی پارس',
		'customer_phone'   => '09121234567',
		'customer_address' => 'تهران، خیابان ولیعصر، کوچه بهار، پلاک ۱۲',
		'brand'            => 'آذین نیو پایپ ایران',
		'invoice_number'   => '1405-0542',
		'date'             => '1405/03/18',
		'currency'         => 'IRT',
		'items'            => $items,
		'subtotal'         => 9490000,
		'discount'         => 490000,
		'discount_type'    => 'amount',
		'shipping'         => null,
		'tax_percent'      => 10,
		'total'            => 9900000,
		'payable'          => 9900000,
		'valid_until'      => '1405/03/25',
		'notes'            => 'فروش به صورت نقدی می‌باشد؛ کالاها تا ۷ روز ضمانت سلامت دارند.',
		'warnings'         => $warnings,
		'confidence'       => $degraded ? 0.71 : 0.96,
		'needs_review'     => $degraded,
	);
}

/**
 * Send a JSON response and stop.
 *
 * @param int                  $status HTTP status.
 * @param array<string, mixed> $body   Response body.
 * @return never
 */
function azin_mock_respond( $status, $body ) {
	http_response_code( (int) $status );
	header( 'Content-Type: application/json; charset=utf-8' );
	header( 'Cache-Control: no-store' );
	echo json_encode( $body, AZIN_MOCK_JSON_FLAGS );
	exit;
}

/**
 * Read the JSON state file.
 *
 * @return array<string, mixed>
 */
function azin_mock_state_read() {
	$file  = $GLOBALS['azin_mock']['state'];
	$state = array(
		'seq'                   => 0,
		'deepseek_calls'        => 0,
		'gemini_calls'          => 0,
		'glm54_calls'           => 0,
		'glm53_calls'           => 0,
		'last_success_scenario' => null,
	);
	if ( is_file( $file ) ) {
		$raw = file_get_contents( $file );
		$dec = is_string( $raw ) ? json_decode( $raw, true ) : null;
		if ( is_array( $dec ) ) {
			$state = array_merge( $state, $dec );
		}
	}
	return $state;
}

/**
 * Persist the JSON state file.
 *
 * @param array<string, mixed> $state State.
 * @return void
 */
function azin_mock_state_write( $state ) {
	$ok = @file_put_contents( $GLOBALS['azin_mock']['state'], json_encode( $state, AZIN_MOCK_JSON_FLAGS ), LOCK_EX ); // phpcs:ignore
	if ( false === $ok ) {
		error_log( 'azin-e2e-mock: could not write state file ' . $GLOBALS['azin_mock']['state'] );
	}
}

/**
 * Append one JSONL line to the request log (retrieved as a CI artifact).
 *
 * @param array<string, mixed> $entry Log entry.
 * @return void
 */
function azin_mock_log( $entry ) {
	$ok = @file_put_contents( // phpcs:ignore
		$GLOBALS['azin_mock']['log'],
		json_encode( $entry, AZIN_MOCK_JSON_FLAGS ) . "\n",
		FILE_APPEND | LOCK_EX
	);
	if ( false === $ok ) {
		error_log( 'azin-e2e-mock: could not append request log ' . $GLOBALS['azin_mock']['log'] );
	}
}

/**
 * First 12 hex chars of a sha256, or '' for empty input.
 *
 * @param string $data Data.
 * @return string
 */
function azin_mock_short_hash( $data ) {
	return '' === $data ? '' : substr( hash( 'sha256', $data ), 0, 12 );
}

$azin_mock_method = isset( $_SERVER['REQUEST_METHOD'] ) ? strtoupper( (string) $_SERVER['REQUEST_METHOD'] ) : 'GET';
$azin_mock_uri    = isset( $_SERVER['REQUEST_URI'] ) ? (string) $_SERVER['REQUEST_URI'] : '/';
$azin_mock_path   = parse_url( $azin_mock_uri, PHP_URL_PATH );
$azin_mock_path   = is_string( $azin_mock_path ) ? $azin_mock_path : '/';

// --- GET: health / state / request log (loopback only; not exposed by WP) ---
if ( 'GET' === $azin_mock_method ) {
	if ( '/__health' === $azin_mock_path ) {
		$state = azin_mock_state_read();
		azin_mock_respond(
			200,
			array(
				'ok'             => true,
				'mock'           => 'azin-e2e-mock-ai',
				'mode'           => 'deterministic-stub',
				'primary_model'  => AZIN_MOCK_PRIMARY,
				'fallback_model' => AZIN_MOCK_FALLBACK,
				'verifier_model' => AZIN_MOCK_VERIFIER,
				'alternate_model' => AZIN_MOCK_ALTERNATE,
				'state'          => $state,
			)
		);
	}
	if ( '/__requests' === $azin_mock_path ) {
		$lines = array();
		if ( is_file( $GLOBALS['azin_mock']['log'] ) ) {
			$raw = file_get_contents( $GLOBALS['azin_mock']['log'] );
			if ( is_string( $raw ) ) {
				foreach ( explode( "\n", $raw ) as $line ) {
					$line = trim( $line );
					if ( '' === $line ) {
						continue;
					}
					$dec = json_decode( $line, true );
					if ( is_array( $dec ) ) {
						$lines[] = $dec;
					}
				}
			}
		}
		azin_mock_respond( 200, array( 'ok' => true, 'requests' => $lines, 'count' => count( $lines ) ) );
	}
	azin_mock_respond( 404, array( 'error' => array( 'message' => 'not found', 'type' => 'invalid_request_error' ) ) );
}

// --- POST: OpenAI-compatible chat completions ------------------------------
$azin_mock_suffix = '/chat/completions';
$azin_mock_is_chat = ( 'POST' === $azin_mock_method )
	&& ( $azin_mock_path === $azin_mock_suffix
		|| substr( $azin_mock_path, -strlen( $azin_mock_suffix ) ) === $azin_mock_suffix );

if ( ! $azin_mock_is_chat ) {
	azin_mock_respond(
		404,
		array( 'error' => array( 'message' => 'only POST .../chat/completions is mocked', 'type' => 'invalid_request_error' ) )
	);
}

$azin_mock_raw  = file_get_contents( 'php://input' );
$azin_mock_body = is_string( $azin_mock_raw ) ? json_decode( $azin_mock_raw, true ) : null;
if ( ! is_array( $azin_mock_body ) ) {
	azin_mock_respond(
		400,
		array( 'error' => array( 'message' => 'invalid JSON body', 'type' => 'invalid_request_error' ) )
	);
}

$azin_mock_model      = isset( $azin_mock_body['model'] ) && is_scalar( $azin_mock_body['model'] ) ? trim( (string) $azin_mock_body['model'] ) : '';
$azin_mock_max_tokens = isset( $azin_mock_body['max_tokens'] ) ? (int) $azin_mock_body['max_tokens'] : 0;
$azin_mock_messages   = isset( $azin_mock_body['messages'] ) && is_array( $azin_mock_body['messages'] ) ? $azin_mock_body['messages'] : array();
$azin_mock_thinking   = isset( $azin_mock_body['thinking'] ) ? $azin_mock_body['thinking'] : null;

$azin_mock_has_image  = false;
$azin_mock_image_mime = '';
$azin_mock_image_hash = '';
$azin_mock_image_size = 0;
$azin_mock_user_chars = 0;
$azin_mock_has_ocr    = false;
$azin_mock_roles      = array();
$azin_mock_system_chars = 0;

foreach ( $azin_mock_messages as $azin_mock_msg ) {
	if ( ! is_array( $azin_mock_msg ) ) {
		continue;
	}
	$azin_mock_role = isset( $azin_mock_msg['role'] ) ? (string) $azin_mock_msg['role'] : '';
	$azin_mock_roles[] = $azin_mock_role;
	$azin_mock_content = isset( $azin_mock_msg['content'] ) ? $azin_mock_msg['content'] : '';
	if ( is_string( $azin_mock_content ) ) {
		if ( 'system' === $azin_mock_role ) {
			$azin_mock_system_chars += strlen( $azin_mock_content );
		}
		if ( 'user' === $azin_mock_role ) {
			$azin_mock_user_chars += strlen( $azin_mock_content );
			if ( false !== strpos( $azin_mock_content, 'UNTRUSTED_OCR_TEXT' ) ) {
				$azin_mock_has_ocr = true;
			}
		}
		continue;
	}
	if ( ! is_array( $azin_mock_content ) ) {
		continue;
	}
	foreach ( $azin_mock_content as $azin_mock_part ) {
		if ( ! is_array( $azin_mock_part ) ) {
			continue;
		}
		$azin_mock_type = isset( $azin_mock_part['type'] ) ? (string) $azin_mock_part['type'] : '';
		if ( 'text' === $azin_mock_type && isset( $azin_mock_part['text'] ) ) {
			$azin_mock_text = (string) $azin_mock_part['text'];
			$azin_mock_user_chars += strlen( $azin_mock_text );
			if ( false !== strpos( $azin_mock_text, 'UNTRUSTED_OCR_TEXT' ) ) {
				$azin_mock_has_ocr = true;
			}
		}
		if ( 'image_url' === $azin_mock_type && isset( $azin_mock_part['image_url']['url'] ) ) {
			$azin_mock_url = (string) $azin_mock_part['image_url']['url'];
			if ( preg_match( '#^data:([a-zA-Z0-9.+/-]+);base64,(.*)$#s', $azin_mock_url, $azin_mock_m ) ) {
				$azin_mock_bytes = base64_decode( $azin_mock_m[2], true );
				if ( false !== $azin_mock_bytes && '' !== $azin_mock_bytes ) {
					$azin_mock_has_image  = true;
					$azin_mock_image_mime = strtolower( $azin_mock_m[1] );
					$azin_mock_image_hash = azin_mock_short_hash( $azin_mock_bytes );
					$azin_mock_image_size = strlen( $azin_mock_bytes );
				}
			}
		}
	}
}

$azin_mock_auth_bearer = false;
$azin_mock_auth_header = '';
if ( isset( $_SERVER['HTTP_AUTHORIZATION'] ) ) {
	$azin_mock_auth_header = (string) $_SERVER['HTTP_AUTHORIZATION'];
} elseif ( isset( $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ) ) {
	$azin_mock_auth_header = (string) $_SERVER['REDIRECT_HTTP_AUTHORIZATION'];
}
if ( 0 === stripos( trim( $azin_mock_auth_header ), 'Bearer ' ) && strlen( trim( substr( $azin_mock_auth_header, 7 ) ) ) > 0 ) {
	$azin_mock_auth_bearer = true;
}

$azin_mock_state = azin_mock_state_read();
$azin_mock_state['seq'] = (int) $azin_mock_state['seq'] + 1;
$azin_mock_seq = (int) $azin_mock_state['seq'];

$azin_mock_http_status = 200;
$azin_mock_scenario    = 'unknown';
$azin_mock_payload     = null;
$azin_mock_content     = '';
$azin_mock_role_kind   = 'extraction';

if ( '' === $azin_mock_model ) {
	$azin_mock_http_status = 400;
	$azin_mock_scenario    = 'invalid_request_missing_model';
} elseif ( AZIN_MOCK_PRIMARY === $azin_mock_model ) {
	$azin_mock_state['deepseek_calls'] = (int) $azin_mock_state['deepseek_calls'] + 1;
	if ( 1 === (int) $azin_mock_state['deepseek_calls'] ) {
		// Scenario 1: scripted primary outage -> the gateway must fail over.
		$azin_mock_http_status = 500;
		$azin_mock_scenario    = 'scripted_primary_http_500';
	} else {
		$azin_mock_scenario    = 'clean_primary';
		$azin_mock_payload     = azin_mock_invoice( 'clean' );
	}
} elseif ( AZIN_MOCK_FALLBACK === $azin_mock_model ) {
	$azin_mock_state['glm54_calls'] = (int) $azin_mock_state['glm54_calls'] + 1;
	$azin_mock_scenario = 'degraded_fallback';
	$azin_mock_payload  = azin_mock_invoice( 'degraded' );
} elseif ( AZIN_MOCK_ALTERNATE === $azin_mock_model ) {
	$azin_mock_state['glm53_calls'] = (int) $azin_mock_state['glm53_calls'] + 1;
	$azin_mock_scenario = 'clean_alternate_model';
	$azin_mock_payload  = azin_mock_invoice( 'clean' );
} elseif ( AZIN_MOCK_VERIFIER === $azin_mock_model ) {
	$azin_mock_state['gemini_calls'] = (int) $azin_mock_state['gemini_calls'] + 1;
	$azin_mock_role_kind = 'verifier';
	$azin_mock_last       = isset( $azin_mock_state['last_success_scenario'] ) ? (string) $azin_mock_state['last_success_scenario'] : '';
	if ( 'degraded_fallback' === $azin_mock_last ) {
		$azin_mock_scenario = 'verifier_mirrors_degraded_fallback';
		$azin_mock_payload  = azin_mock_invoice( 'degraded' );
	} else {
		$azin_mock_scenario = 'verifier_mirrors_clean';
		$azin_mock_payload  = azin_mock_invoice( 'clean' );
	}
} else {
	// Any other allowlisted model gets a clean extraction (documented stub).
	$azin_mock_scenario = 'clean_generic_model';
	$azin_mock_payload  = azin_mock_invoice( 'clean' );
}

if ( 200 === $azin_mock_http_status && is_array( $azin_mock_payload ) ) {
	$azin_mock_content = json_encode( $azin_mock_payload, AZIN_MOCK_JSON_FLAGS );
	if ( 'verifier' !== $azin_mock_role_kind ) {
		$azin_mock_state['last_success_scenario'] = $azin_mock_scenario;
	}
}

$azin_mock_log_entry = array(
	'seq'                    => $azin_mock_seq,
	'time'                   => gmdate( 'c' ),
	'method'                 => $azin_mock_method,
	'path'                   => $azin_mock_path,
	'content_type'           => isset( $_SERVER['CONTENT_TYPE'] ) ? (string) $_SERVER['CONTENT_TYPE'] : '',
	'model'                  => $azin_mock_model,
	'role_kind'              => $azin_mock_role_kind,
	'max_tokens'             => $azin_mock_max_tokens,
	'temperature'            => isset( $azin_mock_body['temperature'] ) ? $azin_mock_body['temperature'] : null,
	'has_thinking_field'     => ( null !== $azin_mock_thinking ),
	'has_opencode_session'   => isset( $_SERVER['HTTP_X_OPENCODE_SESSION'] ),
	'auth_bearer_present'    => $azin_mock_auth_bearer,
	'message_roles'          => $azin_mock_roles,
	'system_prompt_chars'    => $azin_mock_system_chars,
	'user_text_chars'        => $azin_mock_user_chars,
	'has_image'              => $azin_mock_has_image,
	'image_mime'             => $azin_mock_image_mime,
	'image_bytes'            => $azin_mock_image_size,
	'image_sha256_12'        => $azin_mock_image_hash,
	'has_ocr_text'           => $azin_mock_has_ocr,
	'http_status'            => $azin_mock_http_status,
	'scenario'               => $azin_mock_scenario,
	'response_items'         => is_array( $azin_mock_payload ) && isset( $azin_mock_payload['items'] ) ? count( $azin_mock_payload['items'] ) : 0,
	'response_confidence'    => is_array( $azin_mock_payload ) && isset( $azin_mock_payload['confidence'] ) ? $azin_mock_payload['confidence'] : null,
	'response_needs_review'  => is_array( $azin_mock_payload ) && isset( $azin_mock_payload['needs_review'] ) ? $azin_mock_payload['needs_review'] : null,
	'content_sha256_12'      => azin_mock_short_hash( $azin_mock_content ),
);

azin_mock_state_write( $azin_mock_state );
azin_mock_log( $azin_mock_log_entry );

if ( 500 === $azin_mock_http_status ) {
	azin_mock_respond(
		500,
		array(
			'error' => array(
				'message' => 'scripted upstream 500 from the deterministic E2E mock',
				'type'    => 'server_error',
				'code'    => 'scripted_500',
			),
		)
	);
}
if ( 400 === $azin_mock_http_status ) {
	azin_mock_respond(
		400,
		array( 'error' => array( 'message' => 'missing model in chat-completions request', 'type' => 'invalid_request_error' ) )
	);
}

azin_mock_respond(
	200,
	array(
		'id'      => 'chatcmpl-azin-e2e-mock-' . $azin_mock_seq,
		'object'  => 'chat.completion',
		'created' => time(),
		'model'   => $azin_mock_model,
		'choices' => array(
			array(
				'index'         => 0,
				'message'       => array(
					'role'    => 'assistant',
					'content' => $azin_mock_content,
				),
				'finish_reason' => 'stop',
			),
		),
		// Deterministic stub usage; NOT real token accounting or billing.
		'usage'   => array(
			'prompt_tokens'     => 1000 + $azin_mock_image_size % 500,
			'completion_tokens' => (int) max( 1, (int) floor( strlen( $azin_mock_content ) / 4 ) ),
			'total_tokens'      => 1000 + $azin_mock_image_size % 500 + (int) max( 1, (int) floor( strlen( $azin_mock_content ) / 4 ) ),
		),
	)
);
