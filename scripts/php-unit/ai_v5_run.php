<?php
/**
 * Standalone V5 extraction additions test (does not modify run.php).
 * Run: php scripts/php-unit/ai_v5_run.php
 */
require_once __DIR__ . '/bootstrap.php';

$pass = 0;
$fail = 0;
function v5_check( $name, $ok, $detail = '' ) {
	global $pass, $fail;
	if ( $ok ) {
		++$pass;
		echo "PASS  {$name}\n";
	} else {
		++$fail;
		echo "FAIL  {$name}" . ( '' !== $detail ? " — {$detail}" : '' ) . "\n";
	}
}

$r = Azin_AI::normalize_result(
	array(
		'seller_name' => 'فروشنده نمونه',
		'customer_name' => 'خریدار نمونه',
		'invoice_number' => 'ش-1',
		'currency' => 'IRT',
		'payment_terms' => 'نقدی — ۳۰ روزه',
		'items' => array(
			array(
				'raw_name' => 'زانویی ۹۰ درجه',
				'description' => 'زانویی ۹۰ درجه',
				'quantity' => 2,
				'unit' => 'عدد',
				'unit_price' => 1000000,
				'total' => 2000000,
				'confidence' => 0.9,
			),
		),
		'subtotal' => 2000000,
		'total' => 2000000,
		'payable' => 2000000,
		'confidence' => 0.92,
	)
);
v5_check( 'payment_terms normalized', 'نقدی — ۳۰ روزه' === $r['payment_terms'], var_export( $r['payment_terms'], true ) );
v5_check( 'existing seller/customer/currency fields retained', 'فروشنده نمونه' === $r['seller_name'] && 'خریدار نمونه' === $r['customer_name'] && 'IRT' === $r['currency'] );
v5_check( 'existing item money retained', 2000000 === $r['items'][0]['total'] && 1000000 === $r['items'][0]['unit_price'] );

$missing = Azin_AI::normalize_result( array( 'items' => array() ) );
v5_check( 'missing payment_terms → null', null === $missing['payment_terms'] );

$settings = array(
	'remote_ai_url' => 'https://opencode.ai/zen/go/v1',
	'remote_ai_key' => 'placeholder',
	'remote_ai_model' => 'deepseek-v4.1-flash',
	'remote_ai_session' => 'test',
	'remote_ai_thinking' => 'disabled',
);
$payload = Azin_AI::build_payload( $settings, 'test', 2000 );
$prompt = (string) $payload['messages'][0]['content'];
v5_check( 'system prompt requests payment_terms', false !== strpos( $prompt, '"payment_terms": string|null' ) );
v5_check( 'system prompt says never infer payment terms', false !== strpos( $prompt, 'Never infer payment terms' ) );

// --- V5 admin connectivity helpers ---------------------------------------
$GLOBALS['azin_test_options'] = array();
v5_check(
	'models endpoint derived from base URL',
	'https://opencode.ai/zen/go/v1/models' === Azin_AI::models_endpoint( 'https://opencode.ai/zen/go/v1' )
);
v5_check(
	'models endpoint derived from chat URL',
	'https://host.test/v1/models' === Azin_AI::models_endpoint( 'https://host.test/v1/chat/completions' )
);
v5_check(
	'models endpoint keeps explicit /models URL',
	'https://host.test/v1/models' === Azin_AI::models_endpoint( 'https://host.test/v1/models' )
);

$settings_disc = array(
	'remote_ai_url'             => 'https://opencode.ai/zen/go/v1',
	'remote_ai_key'             => 'unit-test-secret-not-real',
	'remote_ai_model'           => 'deepseek-v4.1-flash',
	'remote_ai_fallback_models' => 'glm-5.4,missing-model-x',
);
$body_disc = wp_json_encode(
	array(
		'data' => array(
			array( 'id' => 'glm-5.4', 'architecture' => array( 'input_modalities' => array( 'text', 'image' ) ) ),
			array( 'id' => 'deepseek-v4.1-flash', 'architecture' => array( 'input_modalities' => array( 'text', 'image' ) ) ),
			array( 'id' => 'glm-5.3', 'architecture' => array( 'input_modalities' => array( 'text' ) ) ),
		),
	)
);
$disc = Azin_AI::summarize_models_discovery( 200, 123, $body_disc, $settings_disc );
v5_check( 'discovery reports auth accepted and latency', 'accepted' === $disc['auth'] && 123 === $disc['latency_ms'] && 200 === $disc['http_status'] );
v5_check( 'discovery counts models and vision models', 3 === $disc['models_count'] && 2 === $disc['vision_models_count'], wp_json_encode( array( $disc['models_count'], $disc['vision_models_count'] ) ) );
v5_check( 'discovery marks configured primary available', true === $disc['configured']['deepseek-v4.1-flash']['available'] );
v5_check( 'discovery marks configured fallback available', true === $disc['configured']['glm-5.4']['available'] );
v5_check( 'discovery flags missing configured model', false === $disc['configured']['missing-model-x']['available'] && in_array( 'missing-model-x', $disc['configured_missing'], true ) );
v5_check( 'discovery never exposes key', ! isset( $disc['remote_ai_key'] ) && false === $disc['key_exposed'] && false === strpos( wp_json_encode( $disc ), 'unit-test-secret-not-real' ) );
$disc401 = Azin_AI::summarize_models_discovery( 401, 50, '', $settings_disc );
v5_check( 'discovery reports rejected auth on 401', 'rejected' === $disc401['auth'] && 'http_401' === $disc401['error'] );
$disc0 = Azin_AI::summarize_models_discovery( 0, 20000, '', $settings_disc );
v5_check( 'discovery reports unreachable on transport failure', 'unreachable' === $disc0['auth'] && 'network_or_timeout' === $disc0['error'] );

$health1 = Azin_AI::record_health(
	array(
		array( 'model' => 'deepseek-v4.1-flash', 'status' => 'http_error', 'latency_ms' => 400, 'error' => 'http_429' ),
		array( 'model' => 'glm-5.4', 'status' => 'ok', 'latency_ms' => 2100, 'error' => null ),
	)
);
v5_check( 'health counts one request with fallback success', 1 === $health1['totals']['requests'] && 1 === $health1['totals']['ok'] && 0 === $health1['totals']['failed'] );
v5_check( 'health records failure and success per model', 1 === $health1['models']['deepseek-v4.1-flash']['failed'] && 1 === $health1['models']['glm-5.4']['ok'] );
v5_check( 'health keeps last latency and error', 400 === $health1['models']['deepseek-v4.1-flash']['last_latency_ms'] && 'http_429' === $health1['models']['deepseek-v4.1-flash']['last_error'] );
$health2 = Azin_AI::record_health(
	array(
		array( 'model' => 'deepseek-v4.1-flash', 'status' => 'timeout', 'latency_ms' => 24000, 'error' => 'timeout' ),
		array( 'model' => 'glm-5.4', 'status' => 'timeout', 'latency_ms' => 24000, 'error' => 'timeout' ),
	)
);
v5_check( 'health counts failed request with no successful attempt', 2 === $health2['totals']['requests'] && 1 === $health2['totals']['ok'] && 1 === $health2['totals']['failed'] );
v5_check( 'health accumulates attempts per model', 2 === $health2['models']['deepseek-v4.1-flash']['attempts'] && 2 === $health2['models']['glm-5.4']['attempts'] && 1 === $health2['models']['glm-5.4']['failed'] );
$summary_health = Azin_AI::health_summary();
v5_check( 'health summary exposes totals and models', 2 === $summary_health['totals']['requests'] && isset( $summary_health['models']['glm-5.4'] ) );
v5_check( 'health summary contains no prompt/key', false === strpos( wp_json_encode( $summary_health ), 'unit-test-secret-not-real' ) );

echo "\n== Result ==\nPASS: {$pass}  FAIL: {$fail}\n";
exit( $fail > 0 ? 1 : 0 );
