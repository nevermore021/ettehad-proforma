<?php
/**
 * Build the exact chat-completions payload the production `/ai/extract`
 * endpoint would send for a given synthetic case.
 *
 * Reads one JSON object from STDIN:
 *   {"image_path": "...", "mime": "image/png", "ocr_text": "...", "hint": "",
 *    "model": "deepseek-v4.1-flash", "max_tokens": 12000,
 *    "base_url": "https://opencode.ai/zen/go/v1"}
 *
 * Keeps the system prompt, temperature, max_tokens and thinking flag in sync
 * with class-azin-ai.php. The placeholder API key is never sent anywhere; the
 * probe script replaces it with the runtime credential and only to the
 * configured provider host.
 *
 * Uses Azin_AI::build_user_text() when present (post-hardening); otherwise it
 * reproduces the legacy rest_extract() user-text assembly so the pre-fix
 * baseline is measured with the real pre-fix prompt.
 */
require_once dirname( __DIR__ ) . '/php-unit/bootstrap.php';

$input = json_decode( (string) stream_get_contents( STDIN ), true );
if ( ! is_array( $input ) ) {
	fwrite( STDERR, "invalid JSON input\n" );
	exit( 2 );
}

$image_path = isset( $input['image_path'] ) ? (string) $input['image_path'] : '';
$mime       = isset( $input['mime'] ) ? (string) $input['mime'] : 'image/png';
$ocr_text   = isset( $input['ocr_text'] ) ? (string) $input['ocr_text'] : '';
$hint       = isset( $input['hint'] ) ? (string) $input['hint'] : '';
$model      = isset( $input['model'] ) && '' !== (string) $input['model'] ? (string) $input['model'] : 'deepseek-v4.1-flash';
$max_tokens = isset( $input['max_tokens'] ) ? (int) $input['max_tokens'] : 12000;
$base_url   = isset( $input['base_url'] ) && '' !== (string) $input['base_url']
	? (string) $input['base_url']
	: 'https://opencode.ai/zen/go/v1';

$has_image = '' !== $image_path && is_readable( $image_path );
$image_b64 = $has_image ? base64_encode( (string) file_get_contents( $image_path ) ) : '';

if ( method_exists( 'Azin_AI', 'build_user_text' ) ) {
	$user_text = Azin_AI::build_user_text( $has_image, $ocr_text, $hint );
} else {
	// Legacy pre-fix layout copied verbatim from rest_extract().
	$user_parts = array();
	if ( $has_image ) {
		$user_parts[] = 'تصویر پیش‌فاکتور پیوست شده است. اطلاعات را از آن استخراج کن.';
	}
	if ( '' !== trim( $ocr_text ) ) {
		$user_parts[] = "متن OCR:\n" . $ocr_text;
	}
	if ( '' !== trim( $hint ) ) {
		$user_parts[] = 'راهنمای اضافی: ' . $hint;
	}
	$user_text = implode( "\n\n", $user_parts );
}

if ( $has_image ) {
	$user_content = array(
		array(
			'type' => 'text',
			'text' => $user_text,
		),
		array(
			'type'      => 'image_url',
			'image_url' => array( 'url' => 'data:' . $mime . ';base64,' . $image_b64 ),
		),
	);
} else {
	$user_content = $user_text;
}

$settings = array(
	'remote_ai_url'        => $base_url,
	'remote_ai_key'        => 'builder-placeholder',
	'remote_ai_model'      => $model,
	'remote_ai_session'    => '',
	'remote_ai_thinking'   => 'disabled',
	'remote_ai_max_tokens' => $max_tokens,
);

$payload = Azin_AI::build_payload( $settings, $user_content, $max_tokens );

echo json_encode(
	array(
		'payload'       => $payload,
		'system_prompt' => $payload['messages'][0]['content'],
		'user_text'     => $user_text,
		'has_image'     => $has_image,
	),
	JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES
);
