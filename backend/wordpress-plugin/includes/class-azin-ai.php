<?php
/**
 * Optional remote AI fallback proxy (`POST /ai/extract`).
 *
 * Calls an administrator-configured OpenAI-compatible chat-completions
 * endpoint. The API key never leaves the server and is never returned.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * AI extraction service.
 */
class Azin_AI {

	const MAX_IMAGE_BYTES   = 8388608; // 8 MB decoded.
	const MAX_IMAGE_B64     = 12582912; // ~12 MB raw base64 guard.
	const MAX_OCR_CHARS     = 100000;
	const MAX_HINT_CHARS    = 500;
	const RATE_LIMIT        = 20;
	const RATE_WINDOW       = 3600;
	const UPSTREAM_TIMEOUT  = 90;
	const MIN_MAX_TOKENS    = 1024;
	const MAX_MAX_TOKENS    = 32000;

	/**
	 * Register AI routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/ai/extract',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_extract' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
	}

	/**
	 * System prompt requesting strict JSON matching the extraction schema.
	 *
	 * @return string
	 */
	protected static function system_prompt() {
		$schema = '{"customer_name": string|null, "customer_phone": string|null, "customer_address": string|null, "brand": string|null, "invoice_number": string|null, "date": string|null, "currency": "IRT"|"IRR"|null, "items": [{"description": string, "product_code": string|null, "brand": string|null, "size": string|null, "spec": string|null, "quantity": number, "unit": string, "unit_price": number|null, "total": number|null, "needs_review": boolean}], "subtotal": number|null, "discount": number|null, "discount_type": "amount"|"percent"|null, "shipping": number|null, "tax_percent": number|null, "total": number|null, "payable": number|null, "valid_until": string|null, "notes": string|null, "warnings": [string], "confidence": number}';

		return implode(
			"\n",
			array(
				'You are an information extraction engine for Persian proforma invoices (پیش‌فاکتور) and price lists (لیست قیمت) of industrial pipe fittings (اتصالات جوشی فولادی) for Azin New Pipe Iran.',
				'Extract the document data from the provided image and/or OCR text. The image is the primary evidence when both are present; OCR text may contain digit/character errors.',
				'Return ONLY one valid JSON object (no markdown code fences, no explanation, no extra text) with exactly this structure:',
				$schema,
				'Rules:',
				'- Use null for any value that is not clearly present. Never invent prices, quantities, product codes, phone numbers or addresses.',
				'- All money values are in Iranian Tomans (تومان) as integer numbers; convert Persian/Arabic digits to Latin digits.',
				'- If the document is explicitly in Rials (ریال), keep the printed numeric amount and set currency="IRR"; otherwise currency="IRT". Do not convert silently.',
				'- product_code is the exact کد کالا / کد فنی / SKU printed in the row; never guess or construct a code from the description.',
				'- brand is the product brand printed in the row or header (e.g. ایران اتصال، آذین لوله، نیوپایپ); null when not visible.',
				'- quantity must be a positive number (use 1 only when the document does not show a quantity, and then set needs_review=true); unit is usually "عدد".',
				'- Every item must have a non-empty description; omit rows that are not describable products.',
				'- Mark an item needs_review=true when any digit, size, code or price is unclear, or when quantity*unit_price does not match the printed row total.',
				'- discount is the discount amount if stated (number) or null; discount_type must be "percent" for a percentage and "amount" for a fixed amount. total is the final payable total (مبلغ قابل پرداخت) if stated or null; payable is the same value when explicitly printed.',
				'- subtotal is the sum of rows before discount/tax if stated; tax_percent is the VAT percentage (e.g. 10), not the tax amount.',
				'- List any uncertainty or unreadable row in warnings as short Persian sentences.',
				'- confidence is a number between 0 and 1 expressing overall extraction confidence.',
				'- If the image/text is unreadable or contains no invoice data, return the schema with nulls, an empty items array and a low confidence.',
				'- Output must be strictly valid JSON that json_decode can parse.',
			)
		);
	}

	/**
	 * Normalize a scalar string or return null for empty/unsupported values.
	 *
	 * @param mixed  $value   Raw value.
	 * @param bool   $multi   Use textarea sanitization.
	 * @return string|null
	 */
	protected static function nullable_text( $value, $multi = false ) {
		if ( is_int( $value ) || is_float( $value ) ) {
			$value = (string) $value;
		}
		if ( ! is_string( $value ) ) {
			return null;
		}
		$value = trim( $value );
		if ( '' === $value ) {
			return null;
		}
		$value = $multi ? sanitize_textarea_field( $value ) : sanitize_text_field( $value );
		$value = trim( $value );
		return '' === $value ? null : Azin_Util::str_cut( $value, 4000 );
	}

	/**
	 * Normalize a nullable integer money value.
	 *
	 * @param mixed $value Raw value.
	 * @return int|null
	 */
	protected static function nullable_money( $value ) {
		$number = Azin_Util::to_number( $value );
		if ( null === $number ) {
			return null;
		}
		if ( $number < 0 ) {
			return null;
		}
		if ( $number > 9000000000000000 ) {
			return null;
		}
		return (int) round( (float) $number );
	}

	/**
	 * Text that is predominantly numeric (date, invoice number, phone, size,
	 * product code) with Persian/Arabic digits converted to Latin digits.
	 *
	 * @param mixed $value Raw value.
	 * @return string|null
	 */
	protected static function numeric_text( $value ) {
		$text = self::nullable_text( $value );
		return null === $text ? null : trim( Azin_Util::to_digits( $text ) );
	}

	/**
	 * Normalize the model's extracted JSON to the contract schema.
	 *
	 * @param array<string, mixed> $data Decoded model JSON.
	 * @return array<string, mixed>
	 */
	public static function normalize_result( $data ) {
		if ( ! is_array( $data ) ) {
			$data = array();
		}

		$items = array();
		$raw_items = isset( $data['items'] ) && is_array( $data['items'] ) ? $data['items'] : array();
		foreach ( $raw_items as $raw_item ) {
			if ( ! is_array( $raw_item ) ) {
				continue;
			}
			$description = self::nullable_text( isset( $raw_item['description'] ) ? $raw_item['description'] : null );
			if ( null === $description ) {
				continue;
			}
			$quantity = Azin_Util::to_number( isset( $raw_item['quantity'] ) ? $raw_item['quantity'] : null );
			$quantity_missing = ( null === $quantity || $quantity <= 0 );
			if ( $quantity_missing ) {
				$quantity = 1;
			}
			if ( is_float( $quantity ) && floor( $quantity ) === $quantity ) {
				$quantity = (int) $quantity;
			}
			$unit = self::nullable_text( isset( $raw_item['unit'] ) ? $raw_item['unit'] : null );
			$unit_missing = ( null === $unit );
			if ( null === $unit ) {
				$unit = 'عدد';
			}
			$unit_price = self::nullable_money( isset( $raw_item['unit_price'] ) ? $raw_item['unit_price'] : null );
			$needs_review = isset( $raw_item['needs_review'] )
				? Azin_Util::to_bool( $raw_item['needs_review'] )
				: false;
			// Missing or unreadable values must never be presented as final.
			if ( null === $unit_price || $quantity_missing || $unit_missing ) {
				$needs_review = true;
			}
			$items[] = array(
				'description'  => $description,
				'product_code' => self::numeric_text( isset( $raw_item['product_code'] ) ? $raw_item['product_code'] : null ),
				'brand'        => self::nullable_text( isset( $raw_item['brand'] ) ? $raw_item['brand'] : null ),
				'size'         => self::numeric_text( isset( $raw_item['size'] ) ? $raw_item['size'] : null ),
				'spec'         => self::nullable_text( isset( $raw_item['spec'] ) ? $raw_item['spec'] : null ),
				'quantity'     => $quantity,
				'unit'         => $unit,
				'unit_price'   => $unit_price,
				'total'        => self::nullable_money( isset( $raw_item['total'] ) ? $raw_item['total'] : null ),
				'needs_review' => (bool) $needs_review,
			);
		}

		$discount = null;
		if ( isset( $data['discount'] ) && null !== $data['discount'] ) {
			$discount_number = Azin_Util::to_number( $data['discount'] );
			if ( null !== $discount_number && $discount_number >= 0 ) {
				$discount = $discount_number > 9000000000000000 ? null : (int) round( (float) $discount_number );
			}
		}

		$confidence = 0.0;
		if ( isset( $data['confidence'] ) ) {
			$confidence_number = Azin_Util::to_number( $data['confidence'] );
			if ( null !== $confidence_number ) {
				if ( $confidence_number > 1 && $confidence_number <= 100 ) {
					$confidence_number = $confidence_number / 100;
				}
				$confidence = round( max( 0.0, min( 1.0, (float) $confidence_number ) ), 4 );
			}
		}

		$warnings = array();
		if ( isset( $data['warnings'] ) && is_array( $data['warnings'] ) ) {
			foreach ( $data['warnings'] as $warning ) {
				$clean = self::nullable_text( $warning, true );
				if ( null !== $clean ) {
					$warnings[] = Azin_Util::str_cut( $clean, 500 );
				}
			}
		}

		$discount_type = null;
		if ( isset( $data['discount_type'] ) && is_scalar( $data['discount_type'] ) ) {
			$candidate = strtolower( sanitize_key( (string) $data['discount_type'] ) );
			if ( in_array( $candidate, array( 'amount', 'percent' ), true ) ) {
				$discount_type = $candidate;
			}
		}

		$currency = null;
		if ( isset( $data['currency'] ) && is_scalar( $data['currency'] ) ) {
			$candidate = strtoupper( trim( (string) $data['currency'] ) );
			if ( in_array( $candidate, array( 'IRT', 'IRR' ), true ) ) {
				$currency = $candidate;
			}
		}

		$tax_percent = null;
		if ( isset( $data['tax_percent'] ) && null !== $data['tax_percent'] ) {
			$tax_number = Azin_Util::to_number( $data['tax_percent'] );
			if ( null !== $tax_number && $tax_number >= 0 && $tax_number <= 100 ) {
				$tax_percent = round( (float) $tax_number, 2 );
			}
		}

		return array(
			'customer_name'    => self::nullable_text( isset( $data['customer_name'] ) ? $data['customer_name'] : null ),
			'customer_phone'   => self::numeric_text( isset( $data['customer_phone'] ) ? $data['customer_phone'] : null ),
			'customer_address' => self::nullable_text( isset( $data['customer_address'] ) ? $data['customer_address'] : null, true ),
			'brand'            => self::nullable_text( isset( $data['brand'] ) ? $data['brand'] : null ),
			'invoice_number'   => self::numeric_text( isset( $data['invoice_number'] ) ? $data['invoice_number'] : null ),
			'date'             => self::numeric_text( isset( $data['date'] ) ? $data['date'] : null ),
			'currency'         => $currency,
			'items'            => $items,
			'subtotal'         => self::nullable_money( isset( $data['subtotal'] ) ? $data['subtotal'] : null ),
			'discount'         => $discount,
			'discount_type'    => $discount_type,
			'shipping'         => self::nullable_money( isset( $data['shipping'] ) ? $data['shipping'] : null ),
			'tax_percent'      => $tax_percent,
			'total'            => self::nullable_money( isset( $data['total'] ) ? $data['total'] : null ),
			'payable'          => self::nullable_money( isset( $data['payable'] ) ? $data['payable'] : null ),
			'valid_until'      => self::nullable_text( isset( $data['valid_until'] ) ? $data['valid_until'] : null ),
			'notes'            => self::nullable_text( isset( $data['notes'] ) ? $data['notes'] : null, true ),
			'warnings'         => $warnings,
			'confidence'       => $confidence,
		);
	}

	/**
	 * Decode a model response that should contain a JSON object, tolerating
	 * markdown code fences and a little surrounding prose.
	 *
	 * @param string $text Raw assistant content.
	 * @return array<string, mixed>|null
	 */
	public static function decode_model_json( $text ) {
		$text = (string) $text;
		$text = preg_replace( '/^\xEF\xBB\xBF/', '', $text );
		$text = trim( $text );
		if ( '' === $text ) {
			return null;
		}

		// Strip a fenced block wrapper (```json ... ``` or ``` ... ```).
		if ( preg_match( '/^```[a-zA-Z0-9_-]*\s*(.*?)\s*```$/s', $text, $matches ) ) {
			$text = trim( $matches[1] );
		} else {
			$text = preg_replace( '/^```[a-zA-Z0-9_-]*\s*/', '', $text );
			$text = preg_replace( '/\s*```$/', '', $text );
			$text = trim( (string) $text );
		}

		$decoded = json_decode( $text, true );
		if ( is_array( $decoded ) ) {
			return $decoded;
		}

		// Last resort: take the outermost JSON object.
		$start = strpos( $text, '{' );
		$end   = strrpos( $text, '}' );
		if ( false !== $start && false !== $end && $end > $start ) {
			$decoded = json_decode( substr( $text, $start, $end - $start + 1 ), true );
			if ( is_array( $decoded ) ) {
				return $decoded;
			}
		}
		return null;
	}

	/**
	 * Extract a text string from an OpenAI-compatible `message.content`
	 * which may be a string or an array of content parts.
	 *
	 * @param mixed $content Content value.
	 * @return string
	 */
	protected static function content_to_text( $content ) {
		if ( is_string( $content ) ) {
			return $content;
		}
		if ( is_array( $content ) ) {
			$parts = array();
			foreach ( $content as $part ) {
				if ( is_string( $part ) ) {
					$parts[] = $part;
				} elseif ( is_array( $part ) && isset( $part['text'] ) && is_string( $part['text'] ) ) {
					$parts[] = $part['text'];
				}
			}
			return implode( "\n", $parts );
		}
		return '';
	}

	/**
	 * Headers for the upstream OpenAI-compatible provider.
	 *
	 * OpenCode Go requires `x-opencode-session`; other providers only get the
	 * standard bearer/JSON headers. The API key is never returned or logged.
	 *
	 * @param array<string, mixed> $settings Plugin settings.
	 * @return array<string, string>
	 */
	public static function upstream_headers( $settings ) {
		$headers = array(
			'Authorization' => 'Bearer ' . (string) $settings['remote_ai_key'],
			'Content-Type'  => 'application/json',
			'Accept'        => 'application/json',
			'User-Agent'    => 'azin-proforma/3.0',
		);
		if ( Azin_Config::remote_ai_is_opencode( $settings ) ) {
			$headers['x-opencode-session'] = Azin_Config::remote_ai_session( $settings );
		}
		return $headers;
	}

	/**
	 * Build the chat-completions request body. Kept public for tests.
	 *
	 * @param array<string, mixed> $settings Plugin settings.
	 * @param mixed                $user_content String or content-part array.
	 * @param int                  $max_tokens Token budget.
	 * @return array<string, mixed>
	 */
	public static function build_payload( $settings, $user_content, $max_tokens ) {
		$model = (string) $settings['remote_ai_model'];
		$payload = array(
			'model'       => $model,
			'temperature' => 0.1,
			'max_tokens'  => (int) $max_tokens,
			'messages'    => array(
				array(
					'role'    => 'system',
					'content' => self::system_prompt(),
				),
				array(
					'role'    => 'user',
					'content' => $user_content,
				),
			),
		);
		// Reasoning models on OpenCode Go otherwise spend the JSON token budget
		// on thinking; the admin can switch this off for a provider/model that
		// rejects the field.
		if (
			Azin_Config::remote_ai_is_opencode( $settings ) &&
			'disabled' === (string) ( $settings['remote_ai_thinking'] ?? '' )
		) {
			$payload['thinking'] = array( 'type' => 'disabled' );
		}
		return $payload;
	}

	/**
	 * POST JSON to the upstream provider, with a cURL fallback for shared
	 * hosts where wp_remote_post cannot complete a large request.
	 *
	 * @param string               $endpoint Endpoint URL.
	 * @param array<string, mixed> $payload  Request body.
	 * @param array<string, string> $headers Request headers.
	 * @param int                  $timeout  Timeout in seconds.
	 * @return array{ok:bool,status:int,body:string,error:string}
	 */
	protected static function post_upstream( $endpoint, $payload, $headers, $timeout ) {
		$body = wp_json_encode( $payload );
		if ( ! is_string( $body ) ) {
			return array( 'ok' => false, 'status' => 0, 'body' => '', 'error' => 'json_encode_failed' );
		}
		$response = wp_remote_post(
			$endpoint,
			array(
				'timeout'     => $timeout,
				'headers'     => $headers,
				'body'        => $body,
				'data_format' => 'body',
			)
		);
		if ( ! is_wp_error( $response ) ) {
			return array(
				'ok'     => true,
				'status' => (int) wp_remote_retrieve_response_code( $response ),
				'body'   => (string) wp_remote_retrieve_body( $response ),
				'error'  => '',
			);
		}
		$wp_error = $response->get_error_message();
		if ( function_exists( 'curl_init' ) ) {
			$ch = curl_init( $endpoint );
			$header_lines = array();
			foreach ( $headers as $name => $value ) {
				$header_lines[] = $name . ': ' . $value;
			}
			curl_setopt_array(
				$ch,
				array(
					CURLOPT_POST           => true,
					CURLOPT_POSTFIELDS     => $body,
					CURLOPT_RETURNTRANSFER => true,
					CURLOPT_TIMEOUT        => max( $timeout, 25 ),
					CURLOPT_CONNECTTIMEOUT => 15,
					CURLOPT_SSL_VERIFYPEER => true,
					CURLOPT_NOSIGNAL       => 1,
					CURLOPT_HTTPHEADER     => $header_lines,
				)
			);
			$out  = curl_exec( $ch );
			$code = (int) curl_getinfo( $ch, CURLINFO_HTTP_CODE );
			$err  = curl_error( $ch );
			curl_close( $ch );
			if ( false !== $out ) {
				return array( 'ok' => true, 'status' => $code, 'body' => (string) $out, 'error' => '' );
			}
			return array( 'ok' => false, 'status' => 0, 'body' => '', 'error' => 'cURL: ' . $err . ' / wp: ' . $wp_error );
		}
		return array( 'ok' => false, 'status' => 0, 'body' => '', 'error' => $wp_error );
	}

	/**
	 * Turn an upstream failure into a safe, Persian error response.
	 *
	 * @param int $status Upstream HTTP status.
	 * @return WP_REST_Response
	 */
	protected static function upstream_error( $status ) {
		if ( in_array( $status, array( 401, 403 ), true ) ) {
			return Azin_Rest::error(
				'azin_ai_auth_failed',
				'کلید سرویس هوش مصنوعی معتبر نیست یا دسترسی لازم را ندارد. مدیر سایت باید تنظیمات هوش مصنوعی را بررسی کند.',
				502
			);
		}
		if ( 429 === $status ) {
			return Azin_Rest::error(
				'azin_ai_rate_limited',
				'سرویس هوش مصنوعی موقتاً شلوغ است؛ کمی بعد دوباره تلاش کنید.',
				502
			);
		}
		if ( 0 === $status ) {
			return Azin_Rest::error(
				'azin_ai_upstream_error',
				'ارتباط با سرویس هوش مصنوعی برقرار نشد یا زمان پاسخ تمام شد. لطفاً دوباره تلاش کنید.',
				502
			);
		}
		return Azin_Rest::error(
			'azin_ai_upstream_error',
			'سرویس هوش مصنوعی پاسخ نامعتبری برگرداند (کد ' . (int) $status . '). لطفاً دوباره تلاش کنید.',
			502
		);
	}

	/**
	 * Cross-check extracted numbers against the OCR text when available.
	 *
	 * OCR can be noisy, so mismatch flags a row for human review rather than
	 * deleting an image-backed value. The app never auto-accepts AI output.
	 *
	 * @param array<string, mixed> $normalized Normalized result.
	 * @param string               $ocr_text   OCR text.
	 * @return array<string, mixed>
	 */
	public static function apply_grounding( $normalized, $ocr_text ) {
		$ocr_text = trim( (string) $ocr_text );
		if ( '' === $ocr_text ) {
			// Image-only analysis has no textual evidence to cross-check. Keep
			// every row as a reviewable draft instead of presenting model
			// output as verified data.
			$warnings = isset( $normalized['warnings'] ) && is_array( $normalized['warnings'] ) ? $normalized['warnings'] : array();
			foreach ( $normalized['items'] as $index => $item ) {
				$normalized['items'][ $index ]['needs_review'] = true;
			}
			$warnings[] = 'تصویر بدون متن OCR ارسال شد؛ همه مقادیر استخراجی نیازمند تأیید دستی هستند.';
			$normalized['warnings'] = array_values( array_unique( $warnings ) );
			return $normalized;
		}
		$digits   = preg_replace( '/\D+/', '', Azin_Util::to_digits( $ocr_text ) );
		$has = static function ( $value ) use ( $digits ) {
			$needle = preg_replace( '/\D+/', '', Azin_Util::to_digits( (string) $value ) );
			if ( '' === (string) $needle ) {
				return true;
			}
			if ( '' === (string) $digits ) {
				return false;
			}
			return false !== strpos( (string) $digits, (string) $needle );
		};
		$warnings = isset( $normalized['warnings'] ) && is_array( $normalized['warnings'] ) ? $normalized['warnings'] : array();
		foreach ( $normalized['items'] as $index => $item ) {
			if ( null !== $item['unit_price'] && ! $has( $item['unit_price'] ) ) {
				$normalized['items'][ $index ]['needs_review'] = true;
				$warnings[] = 'قیمت واحد ردیف ' . ( $index + 1 ) . ' در متن OCR یافت نشد؛ از تصویر تأیید کنید.';
			}
			if ( null !== $item['product_code'] && ! $has( $item['product_code'] ) ) {
				$normalized['items'][ $index ]['needs_review'] = true;
				$warnings[] = 'کد کالای ردیف ' . ( $index + 1 ) . ' در متن OCR یافت نشد؛ از تصویر تأیید کنید.';
			}
		}
		if ( isset( $normalized['currency'] ) && 'IRR' === $normalized['currency'] ) {
			$warnings[] = 'سند به ریال است؛ اپ مبالغ را تومان فرض می‌کند. پیش از صدور، واحد پول را بازبینی کنید.';
			foreach ( $normalized['items'] as $index => $item ) {
				$normalized['items'][ $index ]['needs_review'] = true;
			}
		}
		$normalized['warnings'] = array_values( array_unique( $warnings ) );
		return $normalized;
	}

	/**
	 * POST /ai/extract.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_extract( $request ) {
		$settings = Azin_Config::get_settings();
		if ( ! Azin_Config::remote_ai_configured( $settings ) ) {
			return Azin_Rest::error(
				'azin_ai_not_configured',
				'سرویس هوش مصنوعی آنلاین روی سایت فعال نیست.',
				503
			);
		}
		if ( function_exists( 'set_time_limit' ) ) {
			@set_time_limit( 150 ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		}

		$params = Azin_Util::json_params( $request );

		$image_b64 = '';
		if ( array_key_exists( 'image_base64', $params ) && null !== $params['image_base64'] ) {
			if ( ! is_string( $params['image_base64'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'تصویر ارسالی نامعتبر است.', 400 );
			}
			$image_b64 = trim( $params['image_base64'] );
		}

		$inline_mime = '';
		if ( '' !== $image_b64 ) {
			if ( preg_match( '#^data:([a-zA-Z0-9.+/-]+);base64,(.*)$#s', $image_b64, $matches ) ) {
				$inline_mime = strtolower( trim( $matches[1] ) );
				$image_b64   = $matches[2];
			}
			$image_b64 = preg_replace( '/\s+/', '', $image_b64 );
			$image_b64 = is_string( $image_b64 ) ? $image_b64 : '';
			if ( '' === $image_b64 || strlen( $image_b64 ) > self::MAX_IMAGE_B64 ) {
				return Azin_Rest::error( 'azin_invalid_input', 'حجم تصویر نباید بیشتر از ۸ مگابایت باشد.', 400 );
			}
			$decoded_image = base64_decode( $image_b64, true );
			if ( false === $decoded_image || '' === $decoded_image ) {
				return Azin_Rest::error( 'azin_invalid_input', 'تصویر ارسالی نامعتبر است (base64 نامعتبر).', 400 );
			}
			if ( strlen( $decoded_image ) > self::MAX_IMAGE_BYTES ) {
				return Azin_Rest::error( 'azin_invalid_input', 'حجم تصویر نباید بیشتر از ۸ مگابایت باشد.', 400 );
			}
			$image_b64 = base64_encode( $decoded_image );
		}

		$mime = isset( $params['mime'] ) && is_string( $params['mime'] ) ? strtolower( trim( $params['mime'] ) ) : '';
		if ( '' !== $inline_mime && 0 === strpos( $inline_mime, 'image/' ) ) {
			$mime = $inline_mime;
		}
		if ( '' === $mime ) {
			$mime = 'image/jpeg';
		}
		if ( 'image/jpg' === $mime ) {
			$mime = 'image/jpeg';
		}
		$allowed_mimes = array( 'image/jpeg', 'image/png', 'image/webp', 'image/gif' );
		if ( '' !== $image_b64 && ! in_array( $mime, $allowed_mimes, true ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نوع تصویر پشتیبانی نمی‌شود. از JPEG، PNG، WebP یا GIF استفاده کنید.', 400 );
		}

		$ocr_text = '';
		if ( array_key_exists( 'ocr_text', $params ) && null !== $params['ocr_text'] ) {
			if ( ! is_scalar( $params['ocr_text'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'متن OCR ارسالی نامعتبر است.', 400 );
			}
			$ocr_text = Azin_Util::to_digits( (string) $params['ocr_text'] );
			$ocr_text = trim( sanitize_textarea_field( $ocr_text ) );
			if ( Azin_Util::str_len( $ocr_text ) > self::MAX_OCR_CHARS ) {
				return Azin_Rest::error( 'azin_invalid_input', 'متن OCR بیش از حد طولانی است.', 400 );
			}
		}

		$hint = '';
		if ( array_key_exists( 'hint', $params ) && null !== $params['hint'] ) {
			if ( ! is_scalar( $params['hint'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'راهنمای ارسالی نامعتبر است.', 400 );
			}
			$hint = Azin_Util::str_cut( sanitize_text_field( (string) $params['hint'] ), self::MAX_HINT_CHARS );
		}

		if ( '' === $image_b64 && '' === $ocr_text ) {
			return Azin_Rest::error( 'azin_invalid_input', 'تصویر یا متن OCR ارسال نشده است.', 400 );
		}

		// Per-user AI rate limit: 20 requests per hour.
		$user_id = get_current_user_id();
		$rl_key  = 'azin_rl_ai_' . $user_id;
		$retry   = Azin_Util::rate_limit_retry( $rl_key, self::RATE_LIMIT );
		if ( $retry > 0 ) {
			return Azin_Rest::rate_limited_error( $retry );
		}
		Azin_Util::rate_limit_hit( $rl_key, self::RATE_WINDOW );

		$user_parts = array();
		if ( '' !== $image_b64 ) {
			$user_parts[] = 'تصویر پیش‌فاکتور پیوست شده است. اطلاعات را از آن استخراج کن.';
		}
		if ( '' !== $ocr_text ) {
			$user_parts[] = "متن OCR:\n" . $ocr_text;
		}
		if ( '' !== $hint ) {
			$user_parts[] = 'راهنمای اضافی: ' . $hint;
		}
		$user_text = implode( "\n\n", $user_parts );

		if ( '' !== $image_b64 ) {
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

		$started_at = microtime( true );
		$max_tokens = isset( $settings['remote_ai_max_tokens'] ) ? (int) $settings['remote_ai_max_tokens'] : 12000;
		$max_tokens = max( self::MIN_MAX_TOKENS, min( self::MAX_MAX_TOKENS, $max_tokens ) );
		$endpoint   = Azin_Config::remote_ai_endpoint( (string) $settings['remote_ai_url'] );
		$headers    = self::upstream_headers( $settings );
		$result     = null;
		$decoded    = array();
		$finish     = '';

		for ( $attempt = 0; $attempt < 2; $attempt++ ) {
			$payload = self::build_payload( $settings, $user_content, $max_tokens );
			$upstream = self::post_upstream( $endpoint, $payload, $headers, self::UPSTREAM_TIMEOUT );
			if ( empty( $upstream['ok'] ) ) {
				return self::upstream_error( 0 );
			}
			$status_code = (int) $upstream['status'];
			if ( $status_code < 200 || $status_code >= 300 ) {
				return self::upstream_error( $status_code );
			}

			$decoded = json_decode( (string) $upstream['body'], true );
			if ( ! is_array( $decoded ) || ! isset( $decoded['choices'] ) || ! is_array( $decoded['choices'] ) || empty( $decoded['choices'][0] ) ) {
				return Azin_Rest::error( 'azin_ai_upstream_error', 'پاسخ سرویس هوش مصنوعی قابل پردازش نبود. لطفاً دوباره تلاش کنید.', 502 );
			}
			$choice  = $decoded['choices'][0];
			$message = is_array( $choice ) && isset( $choice['message'] ) && is_array( $choice['message'] ) ? $choice['message'] : array();
			$finish  = is_array( $choice ) && isset( $choice['finish_reason'] ) ? (string) $choice['finish_reason'] : '';
			$content = self::content_to_text( isset( $message['content'] ) ? $message['content'] : '' );
			$result  = self::decode_model_json( $content );
			if ( null !== $result ) {
				break;
			}
			// Reasoning models can consume the whole token budget before the
			// JSON answer; retry once with a larger budget when truncated.
			if ( 'length' === $finish && $attempt === 0 ) {
				$max_tokens = min( self::MAX_MAX_TOKENS, max( $max_tokens + 6000, $max_tokens * 2 ) );
				continue;
			}
			return Azin_Rest::error( 'azin_ai_upstream_error', 'پاسخ سرویس هوش مصنوعی قابل پردازش نبود (JSON نامعتبر). لطفاً دوباره تلاش کنید.', 502 );
		}
		if ( null === $result ) {
			return Azin_Rest::error( 'azin_ai_upstream_error', 'پاسخ سرویس هوش مصنوعی قابل پردازش نبود (JSON نامعتبر). لطفاً دوباره تلاش کنید.', 502 );
		}
		$normalized = self::apply_grounding( self::normalize_result( $result ), $ocr_text );
		$usage      = isset( $decoded['usage'] ) && is_array( $decoded['usage'] ) ? $decoded['usage'] : array();
		$latency_ms = (int) round( ( microtime( true ) - $started_at ) * 1000 );

		return new WP_REST_Response(
			array(
				'engine'     => 'remote',
				'provider'   => Azin_Config::remote_ai_is_opencode( $settings ) ? 'opencode_go' : 'openai_compatible',
				'model'      => (string) $settings['remote_ai_model'],
				'latency_ms' => $latency_ms,
				'usage'      => array(
					'prompt_tokens'     => isset( $usage['prompt_tokens'] ) ? (int) $usage['prompt_tokens'] : 0,
					'completion_tokens' => isset( $usage['completion_tokens'] ) ? (int) $usage['completion_tokens'] : 0,
					'total_tokens'      => isset( $usage['total_tokens'] ) ? (int) $usage['total_tokens'] : 0,
				),
				'result'     => $normalized,
			),
			200
		);
	}
}
