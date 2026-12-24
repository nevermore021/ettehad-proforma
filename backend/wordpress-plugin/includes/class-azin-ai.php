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
	const UPSTREAM_TIMEOUT  = 60;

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
		$schema = '{"customer_name": string|null, "customer_phone": string|null, "customer_address": string|null, "invoice_number": string|null, "date": string|null, "items": [{"description": string, "size": string|null, "spec": string|null, "quantity": number, "unit": string, "unit_price": number|null, "total": number|null}], "discount": number|null, "total": number|null, "notes": string|null, "confidence": number}';

		return implode(
			"\n",
			array(
				'You are an information extraction engine for Persian proforma invoices (پیش‌فاکتور) of industrial pipe fittings (اتصالات جوشی فولادی).',
				'Extract the invoice data from the provided image and/or OCR text.',
				'Return ONLY one valid JSON object (no markdown code fences, no explanation, no extra text) with exactly this structure:',
				$schema,
				'Rules:',
				'- Use null for any value that is not clearly present. Never invent prices, quantities, phone numbers or addresses.',
				'- All money values are in Iranian Tomans (تومان) as integer numbers; convert Persian/Arabic digits to Latin digits.',
				'- quantity must be a positive number (use 1 when unreadable); unit is usually "عدد".',
				'- Every item must have a non-empty description; omit rows that are not describable products.',
				'- discount is the discount amount if stated (number) or null; total is the final invoice total if stated or null.',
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
			if ( null === $quantity || $quantity <= 0 ) {
				$quantity = 1;
			}
			if ( is_float( $quantity ) && floor( $quantity ) === $quantity ) {
				$quantity = (int) $quantity;
			}
			$unit = self::nullable_text( isset( $raw_item['unit'] ) ? $raw_item['unit'] : null );
			if ( null === $unit ) {
				$unit = 'عدد';
			}
			$items[] = array(
				'description' => $description,
				'size'        => self::nullable_text( isset( $raw_item['size'] ) ? $raw_item['size'] : null ),
				'spec'        => self::nullable_text( isset( $raw_item['spec'] ) ? $raw_item['spec'] : null ),
				'quantity'    => $quantity,
				'unit'        => $unit,
				'unit_price'  => self::nullable_money( isset( $raw_item['unit_price'] ) ? $raw_item['unit_price'] : null ),
				'total'       => self::nullable_money( isset( $raw_item['total'] ) ? $raw_item['total'] : null ),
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

		return array(
			'customer_name'    => self::nullable_text( isset( $data['customer_name'] ) ? $data['customer_name'] : null ),
			'customer_phone'   => self::nullable_text( isset( $data['customer_phone'] ) ? $data['customer_phone'] : null ),
			'customer_address' => self::nullable_text( isset( $data['customer_address'] ) ? $data['customer_address'] : null, true ),
			'invoice_number'   => self::nullable_text( isset( $data['invoice_number'] ) ? $data['invoice_number'] : null ),
			'date'             => self::nullable_text( isset( $data['date'] ) ? $data['date'] : null ),
			'items'            => $items,
			'discount'         => $discount,
			'total'            => self::nullable_money( isset( $data['total'] ) ? $data['total'] : null ),
			'notes'            => self::nullable_text( isset( $data['notes'] ) ? $data['notes'] : null, true ),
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

		$payload = array(
			'model'       => (string) $settings['remote_ai_model'],
			'temperature' => 0.1,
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

		$body = wp_json_encode( $payload );
		if ( ! is_string( $body ) ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور. لطفاً دوباره تلاش کنید.', 500 );
		}

		$endpoint = Azin_Config::remote_ai_endpoint( (string) $settings['remote_ai_url'] );
		$response = wp_remote_post(
			$endpoint,
			array(
				'timeout'     => self::UPSTREAM_TIMEOUT,
				'headers'     => array(
					'Authorization' => 'Bearer ' . (string) $settings['remote_ai_key'],
					'Content-Type'  => 'application/json',
					'Accept'        => 'application/json',
				),
				'body'        => $body,
				'data_format' => 'body',
			)
		);

		if ( is_wp_error( $response ) ) {
			return Azin_Rest::error( 'azin_ai_upstream_error', 'ارتباط با سرویس هوش مصنوعی برقرار نشد. لطفاً دوباره تلاش کنید.', 502 );
		}
		$status_code = (int) wp_remote_retrieve_response_code( $response );
		if ( $status_code < 200 || $status_code >= 300 ) {
			return Azin_Rest::error( 'azin_ai_upstream_error', 'سرویس هوش مصنوعی پاسخ نامعتبری برگرداند. لطفاً دوباره تلاش کنید.', 502 );
		}

		$raw_body = (string) wp_remote_retrieve_body( $response );
		$decoded  = json_decode( $raw_body, true );
		if ( ! is_array( $decoded ) || ! isset( $decoded['choices'] ) || ! is_array( $decoded['choices'] ) || empty( $decoded['choices'][0] ) ) {
			return Azin_Rest::error( 'azin_ai_upstream_error', 'پاسخ سرویس هوش مصنوعی قابل پردازش نبود. لطفاً دوباره تلاش کنید.', 502 );
		}
		$choice = $decoded['choices'][0];
		$message = is_array( $choice ) && isset( $choice['message'] ) && is_array( $choice['message'] ) ? $choice['message'] : array();
		$content = self::content_to_text( isset( $message['content'] ) ? $message['content'] : '' );
		$result  = self::decode_model_json( $content );
		if ( null === $result ) {
			return Azin_Rest::error( 'azin_ai_upstream_error', 'پاسخ سرویس هوش مصنوعی قابل پردازش نبود (JSON نامعتبر). لطفاً دوباره تلاش کنید.', 502 );
		}

		return new WP_REST_Response(
			array(
				'engine' => 'remote',
				'model'  => (string) $settings['remote_ai_model'],
				'result' => self::normalize_result( $result ),
			),
			200
		);
	}
}
