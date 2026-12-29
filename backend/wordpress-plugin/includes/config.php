<?php
/**
 * Configuration defaults for the Azin Proforma API plugin.
 *
 * Model metadata mirrors `assets/models/models.json` (on-device model
 * manifest). Binary model files are hosted on the site; the optional local
 * AI model is downloaded from Hugging Face by the app. The model manifest can
 * be overridden from the admin settings (`models_json`).
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

if ( ! defined( 'AZIN_PROFORMA_VERSION' ) ) {
	define( 'AZIN_PROFORMA_VERSION', '2.1.0' );
}
if ( ! defined( 'AZIN_PROFORMA_API_VERSION' ) ) {
	define( 'AZIN_PROFORMA_API_VERSION', 2 );
}
if ( ! defined( 'AZIN_PROFORMA_DB_VERSION' ) ) {
	define( 'AZIN_PROFORMA_DB_VERSION', '2.3.0' );
}
if ( ! defined( 'AZIN_PROFORMA_REST_NS' ) ) {
	define( 'AZIN_PROFORMA_REST_NS', 'azin/v1' );
}
if ( ! defined( 'AZIN_PROFORMA_NAME' ) ) {
	define( 'AZIN_PROFORMA_NAME', 'پیش‌فاکتور آذین' );
}
if ( ! defined( 'AZIN_PROFORMA_MIN_ANDROID_API' ) ) {
	define( 'AZIN_PROFORMA_MIN_ANDROID_API', 24 );
}

/**
 * Read-only configuration helpers.
 */
class Azin_Config {

	// OpenCode Go defaults (v4). These are only applied to OpenCode hosts;
	// other OpenAI-compatible providers get empty fallback/verifier lists and
	// never receive hard-coded OpenCode model ids.
	const OPENCODE_FALLBACK_MODELS  = array( 'glm-5.4', 'gemini-4-argon' );
	const OPENCODE_VERIFIER_MODEL   = 'gemini-4-argon';
	const OPENCODE_AVAILABLE_MODELS = array(
		'deepseek-v4.1-flash',
		'gemini-4-argon',
		'glm-5.4',
		'glm-5.3-flash',
		'kimi-k3.2-flash',
		'qwen3.8-max',
		'minimax-m3',
	);
	const VERIFY_THRESHOLD_DEFAULT  = 0.85;
	const MAX_ATTEMPTS_DEFAULT      = 4;

	/**
	 * Default values for the `azin_settings` option.
	 *
	 * @return array<string, mixed>
	 */
	public static function default_settings() {
		return array(
			'remote_ai_url'   => '',
			'remote_ai_key'   => '',
			'remote_ai_model' => '',
			// OpenCode Go needs a stable x-opencode-session header. The value
			// is not a secret; it is sent only to opencode.ai hosts.
			'remote_ai_session'    => '',
			// 'disabled' asks OpenCode Go models to skip their thinking phase
			// so the JSON answer is not truncated by the token budget.
			'remote_ai_thinking'   => 'disabled',
			// Vision + reasoning models can spend thousands of tokens before
			// emitting JSON; 4096 was too small for DeepSeek V4.1 Flash.
			'remote_ai_max_tokens' => 12000,
			// v4 multi-model gateway. Empty stored value = resolve to the
			// provider defaults in get_settings() (OpenCode only) or to
			// "none" for custom providers.
			'remote_ai_fallback_models'  => '',
			'remote_ai_verifier_model'   => '',
			'remote_ai_available_models' => '',
			'remote_ai_verify_threshold' => self::VERIFY_THRESHOLD_DEFAULT,
			'remote_ai_max_attempts'     => self::MAX_ATTEMPTS_DEFAULT,
			'models_json'     => '',
			// OTP delivery channels (v1.2.0). Email defaults on (legacy
			// wp_mail behaviour); Telegram stays off until credentials exist.
			'otp_email_enabled'       => true,
			'otp_email_recipients'    => '',
			'otp_email_from'          => '',
			'otp_email_from_name'     => '',
			'otp_smtp_enabled'        => false,
			'otp_smtp_host'           => '',
			'otp_smtp_port'           => 587,
			'otp_smtp_secure'         => 'tls',
			'otp_smtp_username'       => '',
			'otp_smtp_password'       => '',
			'otp_telegram_enabled'    => false,
			'otp_telegram_bot_token'  => '',
			'otp_telegram_chat_ids'   => '',
			'otp_telegram_api_base'   => 'https://api.telegram.org',
			// Pluggable SMS channel (v2). Off by default; requires a provider
			// object attached through the `azin_sms_provider` filter. No vendor
			// HTTP implementation ships with the plugin.
			'otp_sms_enabled'  => false,
			'otp_sms_provider' => '',
			'otp_sms_sender'   => '',
			'otp_sms_api_key'  => '',
		);
	}

	/**
	 * Current settings merged over defaults.
	 *
	 * @return array<string, mixed>
	 */
	public static function get_settings() {
		$stored = get_option( 'azin_settings', array() );
		if ( ! is_array( $stored ) ) {
			$stored = array();
		}
		$settings = array_merge( self::default_settings(), $stored );
		// Never allow a non-scalar value through for the remote AI fields.
		foreach ( array( 'remote_ai_url', 'remote_ai_key', 'remote_ai_model', 'remote_ai_session', 'remote_ai_thinking', 'remote_ai_fallback_models', 'remote_ai_verifier_model', 'remote_ai_available_models' ) as $key ) {
			$settings[ $key ] = is_scalar( $settings[ $key ] ) ? (string) $settings[ $key ] : '';
		}
		// Provider-scoped defaults: only OpenCode Go gets the benchmarked
		// fallback/verifier/allowlist defaults. An explicitly stored value
		// (including an empty string) is always honoured, so the admin can
		// clear a list for OpenCode too.
		$provider_defaults = self::remote_ai_is_opencode( $settings )
			? array(
				'remote_ai_fallback_models'  => implode( ',', self::OPENCODE_FALLBACK_MODELS ),
				'remote_ai_verifier_model'   => self::OPENCODE_VERIFIER_MODEL,
				'remote_ai_available_models' => implode( ',', self::OPENCODE_AVAILABLE_MODELS ),
			)
			: array(
				'remote_ai_fallback_models'  => '',
				'remote_ai_verifier_model'   => '',
				'remote_ai_available_models' => '',
			);
		foreach ( $provider_defaults as $key => $default_value ) {
			if ( ! array_key_exists( $key, $stored ) ) {
				$settings[ $key ] = $default_value;
			}
		}
		$settings['remote_ai_fallback_models']  = implode( ',', self::sanitize_model_list( $settings['remote_ai_fallback_models'] ) );
		$settings['remote_ai_verifier_model']   = self::sanitize_model_id( $settings['remote_ai_verifier_model'] );
		$settings['remote_ai_available_models'] = implode( ',', self::sanitize_model_list( $settings['remote_ai_available_models'] ) );
		$settings['remote_ai_max_tokens'] = is_numeric( $settings['remote_ai_max_tokens'] )
			? max( 1024, min( 32000, (int) $settings['remote_ai_max_tokens'] ) )
			: 12000;
		$settings['remote_ai_verify_threshold'] = is_numeric( $settings['remote_ai_verify_threshold'] )
			? round( max( 0.0, min( 1.0, (float) $settings['remote_ai_verify_threshold'] ) ), 4 )
			: self::VERIFY_THRESHOLD_DEFAULT;
		$settings['remote_ai_max_attempts'] = is_numeric( $settings['remote_ai_max_attempts'] )
			? max( 1, min( 6, (int) $settings['remote_ai_max_attempts'] ) )
			: self::MAX_ATTEMPTS_DEFAULT;
		return $settings;
	}

	/**
	 * Seller / issuer display name for documents (PDFs, snapshots).
	 *
	 * Filterable so the owner can change the legal name without a code change.
	 * This is the company issuing proformas, not the price-list brand.
	 *
	 * @return string
	 */
	public static function seller_name() {
		$name = apply_filters( 'azin_seller_name', 'آذین نیو پایپ ایران' );
		$name = is_scalar( $name ) ? trim( (string) $name ) : '';
		return $name;
	}

	/**
	 * Whether a usable OpenAI-compatible remote AI configuration exists.
	 *
	 * @param array<string, mixed>|null $settings Optional settings array.
	 * @return bool
	 */
	public static function remote_ai_configured( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		$url   = isset( $settings['remote_ai_url'] ) ? trim( (string) $settings['remote_ai_url'] ) : '';
		$key   = isset( $settings['remote_ai_key'] ) ? trim( (string) $settings['remote_ai_key'] ) : '';
		$model = isset( $settings['remote_ai_model'] ) ? trim( (string) $settings['remote_ai_model'] ) : '';
		if ( '' === $url || '' === $key || '' === $model ) {
			return false;
		}
		$parts = wp_parse_url( $url );
		if ( empty( $parts['scheme'] ) || empty( $parts['host'] ) ) {
			return false;
		}
		$scheme = strtolower( (string) $parts['scheme'] );
		if ( 'https' === $scheme ) {
			return true;
		}
		// The API key and invoice images must not travel in clear text. Plain
		// HTTP is only accepted for a loopback development endpoint on the
		// same machine; every remote provider URL must be HTTPS.
		$host = strtolower( trim( (string) $parts['host'], '[]' ) );
		return 'http' === $scheme && in_array( $host, array( 'localhost', '127.0.0.1', '::1' ), true );
	}

	/**
	 * Build the chat-completions endpoint from an admin supplied base URL.
	 *
	 * Accepts both `https://host/v1` and a full `.../chat/completions` URL.
	 *
	 * @param string $url Configured remote AI URL.
	 * @return string
	 */
	public static function remote_ai_endpoint( $url ) {
		$url = trim( (string) $url );
		if ( '' === $url ) {
			return '';
		}
		if ( preg_match( '#/chat/completions/?$#i', $url ) ) {
			return rtrim( $url, '/' );
		}
		return rtrim( $url, '/' ) . '/chat/completions';
	}

	/**
	 * Whether the configured base URL is OpenCode's API gateway.
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return bool
	 */
	public static function remote_ai_is_opencode( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		$host = strtolower( (string) wp_parse_url( (string) ( $settings['remote_ai_url'] ?? '' ), PHP_URL_HOST ) );
		// Exact host or a real subdomain only. `strpos()`/`stripos()` would
		// also match attacker-controlled hosts such as `opencode.ai.evil.test`
		// or `notopencode.ai`.
		return 'opencode.ai' === $host || '.opencode.ai' === substr( $host, -12 );
	}

	/**
	 * Stable session id for the Go gateway (`x-opencode-session`).
	 *
	 * The gateway requires a session header even for single requests. An empty
	 * admin value falls back to a deterministic non-secret identifier so a
	 * missing setting cannot silently disable image extraction.
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return string
	 */
	public static function remote_ai_session( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		$session = isset( $settings['remote_ai_session'] ) && is_scalar( $settings['remote_ai_session'] )
			? trim( (string) $settings['remote_ai_session'] )
			: '';
		return '' === $session ? 'azin-proforma-v3' : $session;
	}

	/**
	 * Sanitize one model id (letters, digits, dot, underscore, colon, slash,
	 * dash; max 120 chars). Empty/invalid input returns ''.
	 *
	 * @param mixed $value Raw model id.
	 * @return string
	 */
	public static function sanitize_model_id( $value ) {
		if ( ! is_scalar( $value ) ) {
			return '';
		}
		$id = trim( (string) $value );
		$id = preg_replace( '/[^A-Za-z0-9._:\/-]/', '', $id );
		$id = is_string( $id ) ? trim( $id, "/ \t\n\r\0\x0B" ) : '';
		if ( '' === $id || Azin_Util::str_len( $id ) > 120 ) {
			return '';
		}
		return $id;
	}

	/**
	 * Parse and sanitize a CSV (or array) of model ids, preserving order and
	 * removing duplicates.
	 *
	 * @param mixed $value Raw CSV/array.
	 * @param int   $max   Maximum entries (default 20).
	 * @return array<int, string>
	 */
	public static function sanitize_model_list( $value, $max = 20 ) {
		if ( is_string( $value ) ) {
			$items = explode( ',', $value );
		} elseif ( is_array( $value ) ) {
			$items = $value;
		} else {
			$items = array();
		}
		$out = array();
		foreach ( $items as $item ) {
			$id = self::sanitize_model_id( $item );
			if ( '' !== $id && ! in_array( $id, $out, true ) ) {
				$out[] = $id;
			}
			if ( count( $out ) >= (int) $max ) {
				break;
			}
		}
		return $out;
	}

	/**
	 * Configured fallback models (OpenCode defaults resolved in get_settings).
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return array<int, string>
	 */
	public static function remote_ai_fallback_models( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		return self::sanitize_model_list( isset( $settings['remote_ai_fallback_models'] ) ? $settings['remote_ai_fallback_models'] : '' );
	}

	/**
	 * Configured verifier model id (empty = verification disabled).
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return string
	 */
	public static function remote_ai_verifier_model( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		return self::sanitize_model_id( isset( $settings['remote_ai_verifier_model'] ) ? $settings['remote_ai_verifier_model'] : '' );
	}

	/**
	 * Configured picker/allowlist models (without the implicit primary/fallback
	 * additions).
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return array<int, string>
	 */
	public static function remote_ai_available_models( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		return self::sanitize_model_list( isset( $settings['remote_ai_available_models'] ) ? $settings['remote_ai_available_models'] : '' );
	}

	/**
	 * Models a request may select: configured primary, fallbacks, verifier and
	 * the available-models allowlist, de-duplicated in that order.
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return array<int, string>
	 */
	public static function remote_ai_allowed_models( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		$list = array();
		$primary = isset( $settings['remote_ai_model'] ) && is_scalar( $settings['remote_ai_model'] ) ? trim( (string) $settings['remote_ai_model'] ) : '';
		if ( '' !== $primary ) {
			$list[] = $primary;
		}
		foreach ( self::remote_ai_fallback_models( $settings ) as $id ) {
			$list[] = $id;
		}
		$verifier = self::remote_ai_verifier_model( $settings );
		if ( '' !== $verifier ) {
			$list[] = $verifier;
		}
		foreach ( self::remote_ai_available_models( $settings ) as $id ) {
			$list[] = $id;
		}
		return array_values( array_unique( $list ) );
	}

	/**
	 * Verification auto-trigger threshold (0..1).
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return float
	 */
	public static function remote_ai_verify_threshold( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		$value = isset( $settings['remote_ai_verify_threshold'] ) && is_numeric( $settings['remote_ai_verify_threshold'] )
			? (float) $settings['remote_ai_verify_threshold']
			: self::VERIFY_THRESHOLD_DEFAULT;
		return round( max( 0.0, min( 1.0, $value ) ), 4 );
	}

	/**
	 * Maximum primary/fallback candidate attempts (1..6).
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return int
	 */
	public static function remote_ai_max_attempts( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		$value = isset( $settings['remote_ai_max_attempts'] ) && is_numeric( $settings['remote_ai_max_attempts'] )
			? (int) $settings['remote_ai_max_attempts']
			: self::MAX_ATTEMPTS_DEFAULT;
		return max( 1, min( 6, $value ) );
	}

	/**
	 * Human-readable label for a known model id (falls back to the id).
	 *
	 * @param string $id Model id.
	 * @return string
	 */
	public static function remote_ai_model_label( $id ) {
		$labels = array(
			'deepseek-v4.1-flash' => 'DeepSeek V4.1 Flash',
			'gemini-4-argon'      => 'Gemini 4 Argon',
			'glm-5.4'             => 'GLM-5.4',
			'glm-5.3-flash'       => 'GLM-5.3 Flash',
			'kimi-k3.2-flash'     => 'Kimi K3.2 Flash',
			'qwen3.8-max'         => 'Qwen3.8 Max',
			'minimax-m3'          => 'MiniMax M3',
		);
		$id = (string) $id;
		return isset( $labels[ $id ] ) ? $labels[ $id ] : $id;
	}

	/**
	 * Picker model metadata for the app: id, label, role, provider. Never
	 * contains keys/session or the upstream URL.
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return array<int, array<string, string>>
	 */
	public static function remote_ai_models_public( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		$primary  = isset( $settings['remote_ai_model'] ) && is_scalar( $settings['remote_ai_model'] ) ? trim( (string) $settings['remote_ai_model'] ) : '';
		$fallback = self::remote_ai_fallback_models( $settings );
		$verifier = self::remote_ai_verifier_model( $settings );
		$provider = self::remote_ai_is_opencode( $settings ) ? 'opencode_go' : 'openai_compatible';
		$models   = array();
		foreach ( self::remote_ai_allowed_models( $settings ) as $id ) {
			if ( '' === $id ) {
				continue;
			}
			if ( $id === $primary ) {
				$role = 'primary';
			} elseif ( in_array( $id, $fallback, true ) ) {
				$role = 'fallback';
			} elseif ( $id === $verifier ) {
				$role = 'verifier';
			} else {
				$role = 'optional';
			}
			$models[] = array(
				'id'       => $id,
				'label'    => self::remote_ai_model_label( $id ),
				'role'     => $role,
				'provider' => $provider,
			);
		}
		return $models;
	}

	/**
	 * Public `remote_ai` block for GET /app/config.
	 *
	 * When disabled only `enabled=false` is returned (no model list/URL/key
	 * exposure). When enabled it contains no secrets.
	 *
	 * @param array<string, mixed>|null $settings Optional settings.
	 * @return array<string, mixed>
	 */
	public static function remote_ai_public_info( $settings = null ) {
		if ( null === $settings ) {
			$settings = self::get_settings();
		}
		$enabled = self::remote_ai_configured( $settings );
		if ( ! $enabled ) {
			return array( 'enabled' => false );
		}
		return array(
			'enabled'         => true,
			'provider'        => self::remote_ai_is_opencode( $settings ) ? 'opencode_go' : 'openai_compatible',
			'model'           => isset( $settings['remote_ai_model'] ) && is_scalar( $settings['remote_ai_model'] ) ? trim( (string) $settings['remote_ai_model'] ) : '',
			'fallback_models' => self::remote_ai_fallback_models( $settings ),
			'verifier_model'  => self::remote_ai_verifier_model( $settings ),
			'verify_threshold' => self::remote_ai_verify_threshold( $settings ),
			'max_attempts'    => self::remote_ai_max_attempts( $settings ),
			'models'          => self::remote_ai_models_public( $settings ),
		);
	}

	/**
	 * Default on-device model metadata.
	 *
	 * Mirrors `assets/models/models.json`. Keep both in sync.
	 *
	 * @return array{ocr: array<int, array<string, mixed>>, local_ai: array<int, array<string, mixed>>}
	 */
	public static function default_models() {
		return array(
			'ocr'      => array(
				array(
					'id'             => 'fas',
					'label'          => 'مدل OCR فارسی',
					'language'       => 'fas',
					'file'           => 'fas.traineddata',
					'url'            => 'https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/models/fas.traineddata',
					'size'           => 3325955,
					'sha256'         => '99e420969b5ddd2cb135b416316a7ed417c59c4faf9e0d28941348f6448114df',
					'source_url'     => 'https://github.com/tesseract-ocr/tessdata_best/raw/main/fas.traineddata',
					'source_repo'    => 'https://github.com/tesseract-ocr/tessdata_best',
					'source_variant' => 'tessdata_best',
					'license'        => 'Apache-2.0',
					'license_url'    => 'https://github.com/tesseract-ocr/tessdata_best/blob/main/LICENSE',
					'required'       => true,
					'note'           => 'مدل با کیفیت tessdata_best برای متن فارسی. پس از دانلود در <app documents>/tessdata/fas.traineddata ذخیره شود.',
				),
				array(
					'id'             => 'eng',
					'label'          => 'مدل OCR انگلیسی',
					'language'       => 'eng',
					'file'           => 'eng.traineddata',
					'url'            => 'https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/models/eng.traineddata',
					'size'           => 15400601,
					'sha256'         => '8280aed0782fe27257a68ea10fe7ef324ca0f8d85bd2fd145d1c2b560bcb66ba',
					'source_url'     => 'https://github.com/tesseract-ocr/tessdata_best/raw/main/eng.traineddata',
					'source_repo'    => 'https://github.com/tesseract-ocr/tessdata_best',
					'source_variant' => 'tessdata_best',
					'license'        => 'Apache-2.0',
					'license_url'    => 'https://github.com/tesseract-ocr/tessdata_best/blob/main/LICENSE',
					'required'       => false,
					'note'           => 'برای متن لاتین، نام کالاهای انگلیسی و اعداد لاتین. همراه fas برای زبان ترکیبی fas+eng استفاده شود.',
				),
			),
			'local_ai' => array(
				array(
					'id'              => 'gemma-4-e2b',
					'label'           => 'Gemma 4 E2B (محلی)',
					'repo'            => 'litert-community/gemma-4-E2B-it-litert-lm',
					'hf_revision'     => 'c6a1202a829ddd234650c1adaebfa7215c935c8b',
					'file'            => 'gemma-4-E2B-it.litertlm',
					'url'             => 'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm',
					'size'            => 2481831936,
					'sha256'          => '3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415',
					'sha256_source'   => 'Hugging Face LFS oid (GET /api/models/litert-community/gemma-4-E2B-it-litert-lm?blobs=true), revision c6a1202a829ddd234650c1adaebfa7215c935c8b; not verified by downloading the 2.48 GB file',
					'license'         => 'Apache-2.0',
					'license_url'     => 'https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/blob/main/README.md',
					'min_android_api' => 30,
					'abi'             => 'arm64-v8a',
					'required'        => false,
					'optional'        => true,
					'note'            => 'پردازش محلی اختیاری با litertlm_dart ^0.21.0 (Gemma 4 E2B). نیازمند Android 11+ (API 30) و arm64-v8a، حدود ۲٫۵ گیگابایت دانلود و چند گیگابایت RAM/فضای آزاد. روی API پایین‌تر یا دانلود ناموفق، فقط OCR فعال می‌ماند. دانلود از Hugging Face در ایران ممکن است مسدود/کند باشد؛ از آینه یا import فایل محلی استفاده شود.',
				),
			),
		);
	}

	/**
	 * Effective model metadata, after optional `models_json` override.
	 *
	 * @return array{ocr: array<int, mixed>, local_ai: array<int, mixed>}
	 */
	public static function models() {
		$models   = self::default_models();
		$settings = self::get_settings();
		$override = $settings['models_json'];

		if ( is_string( $override ) && '' !== trim( $override ) ) {
			$decoded = json_decode( $override, true );
			if ( is_array( $decoded ) ) {
				$override = $decoded;
			}
		}
		if ( is_array( $override ) ) {
			if ( isset( $override['ocr'] ) && is_array( $override['ocr'] ) ) {
				$models['ocr'] = array_values( $override['ocr'] );
			}
			if ( isset( $override['local_ai'] ) && is_array( $override['local_ai'] ) ) {
				$models['local_ai'] = array_values( $override['local_ai'] );
			}
		}
		return $models;
	}

	/**
	 * Absolute path of the default catalog file.
	 *
	 * @return string
	 */
	public static function catalog_path() {
		return AZIN_PROFORMA_DIR . 'data/catalog.json';
	}

	/**
	 * Load and cache the default catalog JSON.
	 *
	 * @return array<string, mixed>|null
	 */
	public static function catalog_data() {
		static $cache = null;
		static $loaded = false;
		if ( $loaded ) {
			return $cache;
		}
		$loaded = true;
		$cache  = self::read_json_file( self::catalog_path() );
		return $cache;
	}

	/**
	 * Read a JSON object from a file.
	 *
	 * @param string $path Absolute file path.
	 * @return array<string, mixed>|null
	 */
	public static function read_json_file( $path ) {
		if ( ! is_readable( $path ) ) {
			return null;
		}
		$raw = @file_get_contents( $path ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		if ( ! is_string( $raw ) || '' === trim( $raw ) ) {
			return null;
		}
		$data = json_decode( $raw, true );
		return is_array( $data ) ? $data : null;
	}

	/**
	 * Count variants in a catalog structure.
	 *
	 * @param array<string, mixed>|null $catalog Catalog data.
	 * @return int
	 */
	public static function catalog_variant_count( $catalog ) {
		if ( ! is_array( $catalog ) || empty( $catalog['categories'] ) || ! is_array( $catalog['categories'] ) ) {
			return 0;
		}
		$count = 0;
		foreach ( $catalog['categories'] as $category ) {
			if ( is_array( $category ) && isset( $category['variants'] ) && is_array( $category['variants'] ) ) {
				$count += count( $category['variants'] );
			}
		}
		return $count;
	}

	/**
	 * Public summary of the default catalog used by `/app/config`.
	 *
	 * @return array<string, mixed>
	 */
	public static function catalog_summary() {
		// Prefer the computed iran-ettehad summary (same shape `/brands` exposes)
		// so `/app/config.catalog` and the brand list always agree, including the
		// verification status and counts from the actual catalog file.
		if ( class_exists( 'Azin_Catalog' ) ) {
			$summary = Azin_Catalog::brand_summary( 'iran-ettehad' );
			if ( is_array( $summary ) ) {
				$summary['url'] = rest_url( AZIN_PROFORMA_REST_NS . '/catalog' );
				return $summary;
			}
		}
		$catalog = self::catalog_data();
		$categories = ( is_array( $catalog ) && isset( $catalog['categories'] ) && is_array( $catalog['categories'] ) ) ? $catalog['categories'] : array();
		$status = ( is_array( $catalog ) && ! empty( $catalog['verification_status'] ) ) ? (string) $catalog['verification_status'] : 'verified';
		return array(
			'version'        => is_array( $catalog ) ? (string) ( isset( $catalog['version'] ) ? $catalog['version'] : '' ) : '',
			'list_no'        => is_array( $catalog ) ? (string) ( isset( $catalog['list_no'] ) ? $catalog['list_no'] : '' ) : '',
			'source_date'    => is_array( $catalog ) ? (string) ( isset( $catalog['source_date'] ) ? $catalog['source_date'] : '' ) : '',
			'currency'       => is_array( $catalog ) ? (string) ( isset( $catalog['currency'] ) ? $catalog['currency'] : 'IRT' ) : 'IRT',
			'variant_count'  => self::catalog_variant_count( $catalog ),
			'category_count' => count( $categories ),
			'status'         => $status,
			'title'          => is_array( $catalog ) ? (string) ( isset( $catalog['title'] ) ? $catalog['title'] : '' ) : '',
			'url'            => rest_url( AZIN_PROFORMA_REST_NS . '/catalog' ),
		);
	}
}
