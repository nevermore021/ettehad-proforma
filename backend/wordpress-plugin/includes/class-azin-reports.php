<?php
/**
 * User Report Center (REP-1) — authed report submission, private screenshots,
 * owner/admin triage and explicit-consent transfer into the AI lab (LAB-2).
 *
 * Security model:
 * - A report and its screenshot/OCR/technical payload are visible only to its
 *   owner or to a `manage_options` administrator. Other users get 404.
 * - Screenshots are stored OUTSIDE the web root (a sibling `azin-private`
 *   folder next to the WordPress directory, or the path set by the
 *   `azin_private_reports_dir` filter / AZIN_PRIVATE_STORAGE_DIR constant) so
 *   no web server (Apache, Nginx, IIS) can serve them by URL. Only when the
 *   parent directory is not writable does the plugin fall back to
 *   uploads/azin-proforma/private/reports with deny rules. Files are only
 *   streamed through owner/admin authenticated endpoints.
 * - Admin write actions (triage + consent transfer) are `manage_options` +
 *   nonce protected REST routes / admin-post handlers.
 * - A report can enter the lab only when the user set `consent_to_dataset=1`
 *   at submission AND an admin marked it `resolved`.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * User reports service + admin UI + REST routes.
 */
class Azin_Reports {

	const STATUSES     = array( 'new', 'reviewing', 'resolved', 'rejected', 'duplicate' );
	const ERROR_TYPES  = array( 'ocr_wrong', 'ui_bug', 'wrong_price', 'wrong_product', 'app_crash', 'other' );
	const PRIORITIES   = array( 'low', 'normal', 'high', 'urgent' );
	const IMAGE_MIMES  = array(
		'image/jpeg' => 'jpg',
		'image/png'  => 'png',
		'image/webp' => 'webp',
	);

	const MAX_TEXT        = 5000;     // description / expected / cause / corrective / note (chars).
	const MAX_META_JSON   = 65536;    // technical_json / device_json (bytes).
	const MAX_OCR_BYTES   = 200000;   // ocr_output_json (bytes as stored).
	const MAX_IMAGE_BYTES = 10485760; // 10 MB.
	const MAX_IMAGE_PIXELS = 40000000;
	const RATE_LIMIT      = 10;
	const RATE_WINDOW     = 3600;

	const LIST_COLUMNS = 'id, user_id, mobile, page, error_type, description, expected, module, status, assignee_id, priority, cause, corrective_action, fixed_in_version, admin_note, consent_to_dataset, image_path, image_mime, image_size, created_at, updated_at, resolved_at';

	/**
	 * Register REST routes. Hooked from azin-proforma-api.php on rest_api_init.
	 *
	 * @return void
	 */
	public static function register_routes() {
		$ns = AZIN_PROFORMA_REST_NS;

		register_rest_route(
			$ns,
			'/reports',
			array(
				array(
					'methods'             => 'GET',
					'callback'            => array( __CLASS__, 'rest_list' ),
					'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
				),
				array(
					'methods'             => 'POST',
					'callback'            => array( __CLASS__, 'rest_create' ),
					'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
				),
			)
		);
		register_rest_route(
			$ns,
			'/reports/image/(?P<id>\d+)',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_image' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			$ns,
			'/reports/(?P<id>\d+)',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_get' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/reports/(?P<id>\d+)',
			array(
				array(
					'methods'             => 'POST',
					'callback'            => array( __CLASS__, 'rest_admin_update' ),
					'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
				),
				array(
					'methods'             => 'PATCH',
					'callback'            => array( __CLASS__, 'rest_admin_update' ),
					'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
				),
			)
		);
		register_rest_route(
			$ns,
			'/admin/reports/(?P<id>\d+)/events',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_events' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/reports/(?P<id>\d+)/consent-dataset',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_consent_dataset' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
	}

	/**
	 * Register admin-post handlers (called from Azin_Admin::init()).
	 *
	 * @return void
	 */
	public static function init_admin() {
		add_action( 'admin_post_azin_report_update', array( __CLASS__, 'handle_admin_update' ) );
		add_action( 'admin_post_azin_report_consent_dataset', array( __CLASS__, 'handle_admin_consent_dataset' ) );
		add_action( 'admin_post_azin_report_image', array( __CLASS__, 'handle_admin_image' ) );
	}

	/**
	 * Reports table name.
	 *
	 * @return string
	 */
	public static function table() {
		return Azin_DB::table( 'user_reports' );
	}

	/* =====================================================================
	 * Pure helpers (unit-tested without WordPress)
	 * ================================================================== */

	/**
	 * Error helper.
	 *
	 * @param string               $code    Code.
	 * @param string               $message Message.
	 * @param int                  $status  HTTP status.
	 * @param array<string, mixed> $extra   Extra data.
	 * @return WP_Error
	 */
	protected static function err( $code, $message, $status = 400, $extra = array() ) {
		return new WP_Error( (string) $code, (string) $message, array_merge( array( 'status' => (int) $status ), is_array( $extra ) ? $extra : array() ) );
	}

	/**
	 * Read request params, unslashing multipart/urlencoded bodies (JSON bodies
	 * are already unslashed by WP_REST_Request).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return array<string, mixed>
	 */
	public static function request_params( $request ) {
		$json = $request->get_json_params();
		if ( is_array( $json ) ) {
			return $json;
		}
		$body = $request->get_body_params();
		if ( is_array( $body ) ) {
			return function_exists( 'wp_unslash' ) ? wp_unslash( $body ) : $body;
		}
		return array();
	}

	/**
	 * True when the viewer may read a report.
	 *
	 * @param object $row       Report row.
	 * @param int    $viewer_id Current user id.
	 * @param bool   $is_admin  Whether the viewer has manage_options.
	 * @return bool
	 */
	public static function can_view_report( $row, $viewer_id, $is_admin ) {
		if ( $is_admin ) {
			return true;
		}
		return (int) $viewer_id > 0 && isset( $row->user_id ) && (int) $row->user_id === (int) $viewer_id;
	}

	/**
	 * Whether a report may be transferred to the lab. Requires explicit user
	 * consent + resolved status (LAB-3: never train on unconsented data).
	 *
	 * @param object $row Report row.
	 * @return true|WP_Error
	 */
	public static function transfer_gate( $row ) {
		if ( ! $row || ! isset( $row->id ) ) {
			return self::err( 'azin_report_not_found', 'گزارش مورد نظر یافت نشد.', 404 );
		}
		if ( empty( $row->consent_to_dataset ) ) {
			return self::err( 'azin_report_not_consented', 'کاربر برای استفاده از این گزارش در دیتاست، رضایت ثبت‌شده نداده است.', 409 );
		}
		if ( 'resolved' !== (string) $row->status ) {
			return self::err( 'azin_report_not_resolved', 'فقط گزارش‌های «حل‌شده» (resolved) قابل انتقال به آزمایشگاه هستند.', 409 );
		}
		return true;
	}

	/**
	 * Validate + normalize a JSON field that should hold an object/array.
	 *
	 * @param mixed  $value Raw value (array from JSON body, or JSON string).
	 * @param string $name  Field name for error data.
	 * @param int    $max   Max serialized bytes.
	 * @return string|null|WP_Error Canonical JSON string, null when empty.
	 */
	public static function normalize_json_object( $value, $name = 'json', $max = self::MAX_META_JSON ) {
		if ( null === $value || '' === $value ) {
			return null;
		}
		if ( is_string( $value ) ) {
			$raw = trim( $value );
			if ( '' === $raw ) {
				return null;
			}
			if ( strlen( $raw ) > $max ) {
				return self::err( 'azin_invalid_input', 'حجم دادهٔ «' . $name . '» بیش از حد مجاز است.', 400, array( 'field' => $name ) );
			}
			$decoded = json_decode( $raw, false );
			if ( JSON_ERROR_NONE !== json_last_error() || ( ! is_array( $decoded ) && ! is_object( $decoded ) ) ) {
				return self::err( 'azin_invalid_input', 'فیلد «' . $name . '» باید JSON معتبر (شیء یا آرایه) باشد.', 400, array( 'field' => $name ) );
			}
			$encoded = wp_json_encode( $decoded );
			if ( false === $encoded || strlen( (string) $encoded ) > $max ) {
				return self::err( 'azin_invalid_input', 'حجم دادهٔ «' . $name . '» بیش از حد مجاز است.', 400, array( 'field' => $name ) );
			}
			return (string) $encoded;
		}
		if ( is_array( $value ) ) {
			$encoded = wp_json_encode( $value );
			if ( false === $encoded || strlen( (string) $encoded ) > $max ) {
				return self::err( 'azin_invalid_input', 'حجم دادهٔ «' . $name . '» بیش از حد مجاز است.', 400, array( 'field' => $name ) );
			}
			return (string) $encoded;
		}
		return self::err( 'azin_invalid_input', 'فیلد «' . $name . '» باید JSON معتبر باشد.', 400, array( 'field' => $name ) );
	}

	/**
	 * Normalize OCR output: accepts an object/array (text + field JSON), a JSON
	 * string, or raw OCR text. Raw text is stored as {"text": "..."}; JSON
	 * objects are preserved. Never stores HTML unescaped by the admin UI.
	 *
	 * @param mixed $value Raw value.
	 * @return string|null|WP_Error Canonical JSON; null when empty.
	 */
	public static function normalize_ocr_output( $value ) {
		if ( null === $value || '' === $value ) {
			return null;
		}
		if ( is_array( $value ) || is_object( $value ) ) {
			$encoded = wp_json_encode( $value );
			if ( false === $encoded || strlen( (string) $encoded ) > self::MAX_OCR_BYTES ) {
				return self::err( 'azin_invalid_input', 'حجم خروجی OCR بیش از حد مجاز است.', 400, array( 'field' => 'ocr_output_json' ) );
			}
			return (string) $encoded;
		}
		if ( ! is_scalar( $value ) ) {
			return self::err( 'azin_invalid_input', 'خروجی OCR نامعتبر است.', 400, array( 'field' => 'ocr_output_json' ) );
		}
		$raw = (string) $value;
		$raw = trim( $raw );
		if ( '' === $raw ) {
			return null;
		}
		if ( strlen( $raw ) > self::MAX_OCR_BYTES ) {
			return self::err( 'azin_invalid_input', 'حجم خروجی OCR بیش از حد مجاز است.', 400, array( 'field' => 'ocr_output_json' ) );
		}
		$decoded = json_decode( $raw, false );
		if ( JSON_ERROR_NONE === json_last_error() && ( is_array( $decoded ) || is_object( $decoded ) ) ) {
			$encoded = wp_json_encode( $decoded );
			if ( false === $encoded ) {
				return self::err( 'azin_invalid_input', 'خروجی OCR نامعتبر است.', 400, array( 'field' => 'ocr_output_json' ) );
			}
			return (string) $encoded;
		}
		$encoded = wp_json_encode( array( 'text' => $raw ) );
		if ( false === $encoded ) {
			return self::err( 'azin_invalid_input', 'خروجی OCR نامعتبر است (UTF-8 نامعتبر).', 400, array( 'field' => 'ocr_output_json' ) );
		}
		return (string) $encoded;
	}

	/**
	 * Validate + normalize the user-submitted report payload (never trusts
	 * user_id/mobile/status/assignee/consent-override from the body beyond the
	 * explicit consent flag).
	 *
	 * @param array<string, mixed> $params Raw params.
	 * @return array<string, mixed>|WP_Error
	 */
	public static function validate_report_input( $params ) {
		if ( ! is_array( $params ) ) {
			$params = array();
		}
		$out = array();

		$type_raw = array_key_exists( 'error_type', $params ) ? $params['error_type'] : 'other';
		if ( ! is_scalar( $type_raw ) ) {
			return self::err( 'azin_invalid_input', 'نوع خطا نامعتبر است.', 400, array( 'field' => 'error_type' ) );
		}
		$type = strtolower( trim( (string) $type_raw ) );
		if ( ! in_array( $type, self::ERROR_TYPES, true ) ) {
			return self::err( 'azin_invalid_input', 'نوع خطا باید یکی از موارد مجاز باشد.', 400, array( 'field' => 'error_type' ) );
		}
		$out['error_type'] = $type;

		$page_raw = '';
		if ( array_key_exists( 'page', $params ) ) {
			$page_raw = $params['page'];
		} elseif ( array_key_exists( 'route', $params ) ) {
			$page_raw = $params['route'];
		}
		if ( null !== $page_raw && ! is_scalar( $page_raw ) ) {
			return self::err( 'azin_invalid_input', 'نشانی صفحه نامعتبر است.', 400, array( 'field' => 'page' ) );
		}
		$page = sanitize_text_field( trim( (string) $page_raw ) );
		$out['page'] = Azin_Util::str_cut( $page, 190 );

		$desc_raw = array_key_exists( 'description', $params ) ? $params['description'] : '';
		if ( ! is_scalar( $desc_raw ) ) {
			return self::err( 'azin_invalid_input', 'توضیحات خطا نامعتبر است.', 400, array( 'field' => 'description' ) );
		}
		$desc = trim( sanitize_textarea_field( (string) $desc_raw ) );
		if ( '' === $desc ) {
			return self::err( 'azin_invalid_input', 'توضیحات خطا الزامی است.', 400, array( 'field' => 'description' ) );
		}
		if ( Azin_Util::str_len( $desc ) > self::MAX_TEXT ) {
			return self::err( 'azin_invalid_input', 'توضیحات خطا بیش از ' . self::MAX_TEXT . ' کاراکتر است.', 400, array( 'field' => 'description' ) );
		}
		$out['description'] = $desc;

		$expected_raw = array_key_exists( 'expected', $params ) ? $params['expected'] : '';
		if ( null !== $expected_raw && ! is_scalar( $expected_raw ) ) {
			return self::err( 'azin_invalid_input', 'متن «انتظار» نامعتبر است.', 400, array( 'field' => 'expected' ) );
		}
		$expected = trim( sanitize_textarea_field( (string) $expected_raw ) );
		$out['expected'] = Azin_Util::str_cut( $expected, self::MAX_TEXT );

		$module_raw = array_key_exists( 'module', $params ) ? $params['module'] : '';
		if ( null !== $module_raw && ! is_scalar( $module_raw ) ) {
			return self::err( 'azin_invalid_input', 'نام ماژول نامعتبر است.', 400, array( 'field' => 'module' ) );
		}
		$out['module'] = Azin_Util::str_cut( sanitize_text_field( trim( (string) $module_raw ) ), 60 );

		$tech_raw = array_key_exists( 'technical_json', $params ) ? $params['technical_json'] : ( array_key_exists( 'technical', $params ) ? $params['technical'] : null );
		$tech     = self::normalize_json_object( $tech_raw, 'technical_json', self::MAX_META_JSON );
		if ( is_wp_error( $tech ) ) {
			return $tech;
		}
		$out['technical_json'] = $tech;

		$device_raw = array_key_exists( 'device_json', $params ) ? $params['device_json'] : ( array_key_exists( 'device', $params ) ? $params['device'] : null );
		$device     = self::normalize_json_object( $device_raw, 'device_json', self::MAX_META_JSON );
		if ( is_wp_error( $device ) ) {
			return $device;
		}
		$out['device_json'] = $device;

		$ocr_raw = array_key_exists( 'ocr_output_json', $params ) ? $params['ocr_output_json'] : ( array_key_exists( 'ocr_output', $params ) ? $params['ocr_output'] : null );
		$ocr     = self::normalize_ocr_output( $ocr_raw );
		if ( is_wp_error( $ocr ) ) {
			return $ocr;
		}
		$out['ocr_output_json'] = $ocr;

		// Dataset consent is a privacy gate: accept only an explicit boolean
		// (or the 0/1 / yes/no / on/off forms the app and older clients send).
		// A malformed truthy value ("maybe", ["yes"], -1, 2, ...) must never be
		// recorded as opt-in. Explicit null keeps the legacy "not consented".
		$consent = false;
		if ( array_key_exists( 'consent_to_dataset', $params ) ) {
			$raw_consent = $params['consent_to_dataset'];
			if ( null === $raw_consent ) {
				$consent = false;
			} elseif ( is_bool( $raw_consent ) ) {
				$consent = $raw_consent;
			} elseif ( is_int( $raw_consent ) && in_array( $raw_consent, array( 0, 1 ), true ) ) {
				$consent = ( 1 === $raw_consent );
			} elseif ( is_string( $raw_consent ) ) {
				$parsed_consent = filter_var( $raw_consent, FILTER_VALIDATE_BOOLEAN, FILTER_NULL_ON_FAILURE );
				if ( null === $parsed_consent ) {
					return self::err( 'azin_invalid_input', 'رضایت دیتاست باید مقدار boolean باشد (true/false).', 400, array( 'field' => 'consent_to_dataset' ) );
				}
				$consent = (bool) $parsed_consent;
			} else {
				return self::err( 'azin_invalid_input', 'رضایت دیتاست باید مقدار boolean باشد (true/false).', 400, array( 'field' => 'consent_to_dataset' ) );
			}
		}
		$out['consent_to_dataset'] = $consent ? 1 : 0;

		return $out;
	}

	/**
	 * Validate a triage payload (subset of fields). No DB access.
	 *
	 * @param array<string, mixed> $params Raw params.
	 * @return array<string, mixed>|WP_Error Normalized columns.
	 */
	public static function validate_admin_update( $params ) {
		if ( ! is_array( $params ) ) {
			return self::err( 'azin_invalid_input', 'داده‌های ارسالی نامعتبر است.', 400 );
		}
		$update = array();

		if ( array_key_exists( 'status', $params ) ) {
			if ( ! is_scalar( $params['status'] ) || ! in_array( (string) $params['status'], self::STATUSES, true ) ) {
				return self::err( 'azin_invalid_input', 'وضعیت گزارش نامعتبر است.', 400, array( 'field' => 'status' ) );
			}
			$update['status'] = (string) $params['status'];
		}
		if ( array_key_exists( 'priority', $params ) ) {
			if ( ! is_scalar( $params['priority'] ) || ! in_array( (string) $params['priority'], self::PRIORITIES, true ) ) {
				return self::err( 'azin_invalid_input', 'اولویت گزارش نامعتبر است.', 400, array( 'field' => 'priority' ) );
			}
			$update['priority'] = (string) $params['priority'];
		}
		if ( array_key_exists( 'assignee_id', $params ) ) {
			$assignee = Azin_Util::to_nonneg_int( $params['assignee_id'] );
			if ( null === $assignee ) {
				return self::err( 'azin_invalid_input', 'شناسهٔ ارجاع (assignee) نامعتبر است.', 400, array( 'field' => 'assignee_id' ) );
			}
			$update['assignee_id'] = (int) $assignee;
		}
		foreach ( array( 'cause' => 'علت خطا', 'corrective_action' => 'اقدام اصلاحی', 'admin_note' => 'یادداشت مدیر' ) as $key => $label ) {
			if ( ! array_key_exists( $key, $params ) ) {
				continue;
			}
			if ( null !== $params[ $key ] && ! is_scalar( $params[ $key ] ) ) {
				return self::err( 'azin_invalid_input', $label . ' نامعتبر است.', 400, array( 'field' => $key ) );
			}
			$value = trim( sanitize_textarea_field( (string) $params[ $key ] ) );
			if ( Azin_Util::str_len( $value ) > self::MAX_TEXT ) {
				return self::err( 'azin_invalid_input', $label . ' بیش از ' . self::MAX_TEXT . ' کاراکتر است.', 400, array( 'field' => $key ) );
			}
			$update[ $key ] = '' === $value ? null : $value;
		}
		if ( array_key_exists( 'fixed_in_version', $params ) ) {
			if ( null !== $params['fixed_in_version'] && ! is_scalar( $params['fixed_in_version'] ) ) {
				return self::err( 'azin_invalid_input', 'نسخهٔ رفع نامعتبر است.', 400, array( 'field' => 'fixed_in_version' ) );
			}
			$update['fixed_in_version'] = Azin_Util::str_cut( sanitize_text_field( trim( (string) $params['fixed_in_version'] ) ), 64 );
		}
		if ( empty( $update ) ) {
			return self::err( 'azin_invalid_input', 'هیچ فیلد قابل‌به‌روزرسانی ارسال نشده است.', 400 );
		}
		return $update;
	}

	/**
	 * Detect an allowed image type from magic bytes (pure; no filesystem).
	 *
	 * @param string $bytes Raw bytes.
	 * @return array{mime:string, ext:string, width:int, height:int}|WP_Error
	 */
	public static function validate_image_bytes( $bytes ) {
		$bytes = (string) $bytes;
		if ( '' === $bytes ) {
			return self::err( 'azin_report_invalid_image', 'فایل تصویر خالی یا نامعتبر است.', 400 );
		}
		if ( strlen( $bytes ) > self::MAX_IMAGE_BYTES ) {
			return self::err( 'azin_report_image_too_large', 'حجم تصویر بیش از ۱۰ مگابایت است.', 413 );
		}
		$mime = '';
		if ( 0 === strpos( $bytes, "\xFF\xD8\xFF" ) ) {
			$mime = 'image/jpeg';
		} elseif ( 0 === strpos( $bytes, "\x89PNG\r\n\x1a\n" ) ) {
			$mime = 'image/png';
		} elseif ( strlen( $bytes ) >= 12 && 'RIFF' === substr( $bytes, 0, 4 ) && 'WEBP' === substr( $bytes, 8, 4 ) ) {
			$mime = 'image/webp';
		}
		if ( '' === $mime || ! isset( self::IMAGE_MIMES[ $mime ] ) ) {
			return self::err( 'azin_report_invalid_image', 'تنها تصویر JPEG، PNG یا WebP مجاز است.', 400 );
		}
		$width  = 0;
		$height = 0;
		if ( function_exists( 'getimagesizefromstring' ) ) {
			$info = @getimagesizefromstring( $bytes ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			if ( ! is_array( $info ) || empty( $info['mime'] ) || (string) $info['mime'] !== $mime || empty( $info[0] ) || empty( $info[1] ) ) {
				return self::err( 'azin_report_invalid_image', 'ساختار فایل تصویر معتبر نیست یا با پسوند/نوع اعلام‌شده هم‌خوانی ندارد.', 400 );
			}
			$width  = (int) $info[0];
			$height = (int) $info[1];
			if ( $width <= 0 || $height <= 0 || ( $width * $height ) > self::MAX_IMAGE_PIXELS ) {
				return self::err( 'azin_report_invalid_image', 'ابعاد تصویر بیش از حد مجاز است.', 400 );
			}
		}
		return array(
			'mime'   => $mime,
			'ext'    => self::IMAGE_MIMES[ $mime ],
			'width'  => $width,
			'height' => $height,
		);
	}

	/**
	 * Decode a stored JSON column for API output.
	 *
	 * @param mixed $value Stored JSON string/array/null.
	 * @return mixed
	 */
	public static function decode_json( $value ) {
		if ( is_array( $value ) || is_object( $value ) ) {
			return $value;
		}
		if ( ! is_string( $value ) || '' === trim( $value ) ) {
			return null;
		}
		$decoded = json_decode( $value, true );
		return JSON_ERROR_NONE === json_last_error() ? $decoded : null;
	}


	/**
	 * Report events (status history) table name.
	 *
	 * @return string
	 */
	public static function events_table() {
		return Azin_DB::report_events_table();
	}

	/**
	 * Human labels for audit actions.
	 *
	 * @return array<string, string>
	 */
	public static function action_labels() {
		return array(
			'created'            => 'ثبت گزارش',
			'updated'            => 'ویرایش اطلاعات',
			'status_changed'     => 'تغییر وضعیت',
			'transferred_to_lab' => 'انتقال به آزمایشگاه',
		);
	}

	/**
	 * Label for an audit action.
	 *
	 * @param string $action Action key.
	 * @return string
	 */
	public static function action_label( $action ) {
		$labels = self::action_labels();
		$action = (string) $action;
		return isset( $labels[ $action ] ) ? $labels[ $action ] : $action;
	}

	/**
	 * Fields tracked for audit diffs.
	 *
	 * @param object               $row    Old report row.
	 * @param array<string, mixed> $update Validated update payload.
	 * @return string[] Changed field names.
	 */
	public static function changed_fields( $row, $update ) {
		$changed = array();
		$tracked = array( 'status', 'priority', 'assignee_id', 'cause', 'corrective_action', 'admin_note', 'fixed_in_version' );
		foreach ( $tracked as $key ) {
			if ( ! array_key_exists( $key, $update ) ) {
				continue;
			}
			$old = isset( $row->$key ) ? $row->$key : null;
			$new = $update[ $key ];
			if ( 'assignee_id' === $key ) {
				if ( (int) $old !== (int) $new ) {
					$changed[] = $key;
				}
				continue;
			}
			if ( (string) ( null === $old ? '' : $old ) !== (string) ( null === $new ? '' : $new ) ) {
				$changed[] = $key;
			}
		}
		return $changed;
	}

	/**
	 * Shape one event row for API output.
	 *
	 * @param object $row           Event row.
	 * @param bool   $include_note  Include internal admin note + actor id/meta.
	 * @return array<string, mixed>
	 */
	public static function event_to_array( $row, $include_note = true ) {
		return array(
			'id'          => isset( $row->id ) ? (int) $row->id : 0,
			'report_id'   => isset( $row->report_id ) ? (int) $row->report_id : 0,
			'actor_id'    => $include_note && isset( $row->actor_id ) ? (int) $row->actor_id : 0,
			'actor_type'  => isset( $row->actor_type ) ? (string) $row->actor_type : 'system',
			'action'      => isset( $row->action ) ? (string) $row->action : 'updated',
			'from_status' => isset( $row->from_status ) ? (string) $row->from_status : '',
			'to_status'   => isset( $row->to_status ) ? (string) $row->to_status : '',
			'note'        => $include_note && isset( $row->note ) ? (string) $row->note : '',
			'meta'        => $include_note ? self::decode_json( isset( $row->meta_json ) ? $row->meta_json : null ) : array(),
			'created_at'  => isset( $row->created_at ) ? Azin_Util::iso_from_mysql( $row->created_at ) : '',
		);
	}

	/**
	 * Append one audit event for a report.
	 *
	 * @param int                  $report_id   Report id.
	 * @param string               $action      Action key.
	 * @param string               $from_status Previous status.
	 * @param string               $to_status   New status.
	 * @param int                  $actor       Acting user id (0 = system).
	 * @param string|null          $note        Note.
	 * @param array<string, mixed> $meta        Extra metadata.
	 * @param string               $actor_type  Explicit actor type (user/admin/system).
	 * @return bool
	 */
	public static function log_event( $report_id, $action, $from_status, $to_status, $actor = 0, $note = null, $meta = null, $actor_type = '' ) {
		global $wpdb;
		$report_id = (int) $report_id;
		if ( $report_id <= 0 ) {
			return false;
		}
		if ( '' === $actor_type ) {
			$actor_type = (int) $actor > 0 ? 'admin' : 'system';
		}
		$meta_json = null;
		if ( is_array( $meta ) && ! empty( $meta ) ) {
			$meta_json = wp_json_encode( $meta );
		} elseif ( is_string( $meta ) && '' !== $meta ) {
			$meta_json = $meta;
		}
		$data = array(
			'report_id'   => $report_id,
			'actor_id'    => max( 0, (int) $actor ),
			'actor_type'  => in_array( $actor_type, array( 'user', 'admin', 'system' ), true ) ? $actor_type : 'system',
			'action'      => Azin_Util::str_cut( sanitize_key( (string) $action ), 30 ),
			'from_status' => Azin_Util::str_cut( sanitize_key( (string) $from_status ), 20 ),
			'to_status'   => Azin_Util::str_cut( sanitize_key( (string) $to_status ), 20 ),
			'note'        => null === $note ? null : Azin_Util::str_cut( sanitize_textarea_field( (string) $note ), self::MAX_TEXT ),
			'meta_json'   => $meta_json,
			'created_at'  => Azin_Util::now_mysql(),
		);
		$formats = array( '%d', '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%s' );
		return (bool) $wpdb->insert( self::events_table(), $data, $formats );
	}

	/**
	 * Fetch all events of a report in chronological order.
	 *
	 * @param int $report_id Report id.
	 * @return object[]
	 */
	public static function get_events( $report_id ) {
		global $wpdb;
		$table = self::events_table();
		$rows  = $wpdb->get_results( $wpdb->prepare( "SELECT * FROM {$table} WHERE report_id = %d ORDER BY id ASC", (int) $report_id ) ); // phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Events formatted for API output; non-admins do not receive internal notes.
	 *
	 * @param int  $report_id  Report id.
	 * @param bool $is_admin   Whether the viewer is an admin.
	 * @return array<int, array<string, mixed>>
	 */
	public static function events_for_api( $report_id, $is_admin = false ) {
		$out = array();
		foreach ( self::get_events( $report_id ) as $ev ) {
			$out[] = self::event_to_array( $ev, (bool) $is_admin );
		}
		return $out;
	}

	/**
	 * Shape a report row for API output. List mode omits private detail fields
	 * (technical/device/OCR). `image_url` is only returned in detail mode.
	 *
	 * @param object $row    Report row.
	 * @param bool   $detail Include full/private fields.
	 * @return array<string, mixed>
	 */
	public static function report_to_array( $row, $detail = true ) {
		$id = isset( $row->id ) ? (int) $row->id : 0;
		$data = array(
			'id'                 => $id,
			'user_id'            => isset( $row->user_id ) && null !== $row->user_id ? (int) $row->user_id : 0,
			'mobile'             => isset( $row->mobile ) ? (string) $row->mobile : '',
			'page'               => isset( $row->page ) ? (string) $row->page : '',
			'error_type'         => isset( $row->error_type ) ? (string) $row->error_type : 'other',
			'description'        => isset( $row->description ) ? (string) $row->description : '',
			'expected'           => isset( $row->expected ) ? (string) $row->expected : '',
			'module'             => isset( $row->module ) ? (string) $row->module : '',
			'status'             => isset( $row->status ) ? (string) $row->status : 'new',
			'priority'           => isset( $row->priority ) ? (string) $row->priority : 'normal',
			'assignee_id'        => isset( $row->assignee_id ) ? (int) $row->assignee_id : 0,
			'cause'              => isset( $row->cause ) ? (string) $row->cause : '',
			'corrective_action'  => isset( $row->corrective_action ) ? (string) $row->corrective_action : '',
			'fixed_in_version'   => isset( $row->fixed_in_version ) ? (string) $row->fixed_in_version : '',
			'admin_note'         => isset( $row->admin_note ) ? (string) $row->admin_note : '',
			'consent_to_dataset' => ! empty( $row->consent_to_dataset ),
			'has_image'          => ! empty( $row->image_path ),
			'has_ocr_output'     => ! empty( $row->ocr_output_json ),
			'image_mime'         => isset( $row->image_mime ) ? (string) $row->image_mime : '',
			'image_size'         => isset( $row->image_size ) ? (int) $row->image_size : 0,
			'created_at'         => isset( $row->created_at ) ? Azin_Util::iso_from_mysql( $row->created_at ) : '',
			'updated_at'         => isset( $row->updated_at ) ? Azin_Util::iso_from_mysql( $row->updated_at ) : '',
			'resolved_at'        => ! empty( $row->resolved_at ) ? Azin_Util::iso_from_mysql( $row->resolved_at ) : null,
		);
		if ( $detail ) {
			$data['technical']  = self::decode_json( isset( $row->technical_json ) ? $row->technical_json : null );
			$data['device']     = self::decode_json( isset( $row->device_json ) ? $row->device_json : null );
			$data['ocr_output'] = self::decode_json( isset( $row->ocr_output_json ) ? $row->ocr_output_json : null );
			$data['image_url']  = ! empty( $row->image_path ) ? rest_url( AZIN_PROFORMA_REST_NS . '/reports/image/' . $id ) : null;
		}
		return $data;
	}

	/* =====================================================================
	 * Data access
	 * ================================================================== */

	/**
	 * Fetch one report.
	 *
	 * @param int $id Report id.
	 * @return object|null
	 */
	public static function get_report( $id ) {
		global $wpdb;
		$table = self::table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) ); // phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
	}

	/**
	 * Normalize list filters from a raw source (REST query or admin GET).
	 * Raw keys: status, error_type, date_from, date_to, q, user_id, assignee_id.
	 *
	 * @param array<string, mixed> $raw  Raw filter values.
	 * @param bool                 $soft Ignore invalid values instead of erroring.
	 * @return array<string, mixed>|WP_Error
	 */
	public static function sanitize_filters( $raw, $soft = false ) {
		$out = array(
			'status'      => '',
			'error_type'  => '',
			'date_from'   => '',
			'date_to'     => '',
			'q'           => '',
			'user_id'     => 0,
			'assignee_id' => 0,
		);
		if ( ! is_array( $raw ) ) {
			return $out;
		}
		$get = static function ( $key ) use ( $raw ) {
			return array_key_exists( $key, $raw ) && is_scalar( $raw[ $key ] ) ? trim( (string) $raw[ $key ] ) : '';
		};
		$status = strtolower( $get( 'status' ) );
		if ( '' !== $status ) {
			if ( in_array( $status, self::STATUSES, true ) ) {
				$out['status'] = $status;
			} elseif ( ! $soft ) {
				return self::err( 'azin_invalid_input', 'فیلتر وضعیت نامعتبر است.', 400, array( 'field' => 'status' ) );
			}
		}
		$type = strtolower( $get( 'error_type' ) );
		if ( '' !== $type ) {
			if ( in_array( $type, self::ERROR_TYPES, true ) ) {
				$out['error_type'] = $type;
			} elseif ( ! $soft ) {
				return self::err( 'azin_invalid_input', 'فیلتر نوع خطا نامعتبر است.', 400, array( 'field' => 'error_type' ) );
			}
		}
		foreach ( array( 'date_from', 'date_to' ) as $key ) {
			$value = $get( $key );
			if ( '' !== $value ) {
				if ( Azin_Util::is_iso_date( $value ) ) {
					$out[ $key ] = $value;
				} elseif ( ! $soft ) {
					return self::err( 'azin_invalid_input', 'قالب تاریخ باید YYYY-MM-DD باشد.', 400, array( 'field' => $key ) );
				}
			}
		}
		if ( '' !== $out['date_from'] && '' !== $out['date_to'] && $out['date_from'] > $out['date_to'] ) {
			if ( ! $soft ) {
				return self::err( 'azin_invalid_input', 'بازهٔ تاریخ نامعتبر است (از تاریخ باید قبل از تا تاریخ باشد).', 400, array( 'field' => 'date_from' ) );
			}
			$out['date_from'] = '';
			$out['date_to']   = '';
		}
		$out['q'] = Azin_Util::str_cut( sanitize_text_field( $get( 'q' ) ), 100 );
		$out['user_id'] = absint( $get( 'user_id' ) );
		$out['assignee_id'] = absint( $get( 'assignee_id' ) );
		return $out;
	}

	/**
	 * Build WHERE SQL + prepare args from sanitized filters.
	 *
	 * @param array<string, mixed> $filters  Filters.
	 * @param array<int, mixed>    $args     Prepare args (by reference).
	 * @return string
	 */
	protected static function build_where( $filters, &$args ) {
		global $wpdb;
		$where = array();
		$args  = array();
		if ( ! empty( $filters['status'] ) ) {
			$where[] = 'status = %s';
			$args[]  = (string) $filters['status'];
		}
		if ( ! empty( $filters['error_type'] ) ) {
			$where[] = 'error_type = %s';
			$args[]  = (string) $filters['error_type'];
		}
		if ( ! empty( $filters['user_id'] ) ) {
			$where[] = 'user_id = %d';
			$args[]  = (int) $filters['user_id'];
		}
		if ( ! empty( $filters['assignee_id'] ) ) {
			$where[] = 'assignee_id = %d';
			$args[]  = (int) $filters['assignee_id'];
		}
		if ( ! empty( $filters['date_from'] ) ) {
			$where[] = 'created_at >= %s';
			$args[]  = $filters['date_from'] . ' 00:00:00';
		}
		if ( ! empty( $filters['date_to'] ) ) {
			$where[] = 'created_at <= %s';
			$args[]  = $filters['date_to'] . ' 23:59:59';
		}
		if ( ! empty( $filters['q'] ) ) {
			$like = '%' . $wpdb->esc_like( (string) $filters['q'] ) . '%';
			$cols = array( 'description', 'page', 'module', 'admin_note', 'cause', 'mobile', 'fixed_in_version', 'corrective_action' );
			$or   = array();
			foreach ( $cols as $col ) {
				$or[]   = "{$col} LIKE %s";
				$args[] = $like;
			}
			$where[] = '(' . implode( ' OR ', $or ) . ')';
		}
		return empty( $where ) ? '' : ' WHERE ' . implode( ' AND ', $where );
	}

	/**
	 * Count reports matching filters.
	 *
	 * @param array<string, mixed> $filters Filters.
	 * @return int
	 */
	public static function count_rows( $filters ) {
		global $wpdb;
		$table = self::table();
		$args  = array();
		$where = self::build_where( $filters, $args );
		$sql   = "SELECT COUNT(*) FROM {$table}{$where}";
		if ( ! empty( $args ) ) {
			$sql = $wpdb->prepare( $sql, $args ); // phpcs:ignore WordPress.DB.PreparedSQL.NotPrepared
		}
		return (int) $wpdb->get_var( $sql ); // phpcs:ignore WordPress.DB.PreparedSQL.NotPrepared
	}

	/**
	 * Fetch reports matching filters (newest first).
	 *
	 * @param array<string, mixed> $filters Filters.
	 * @param int                  $limit   Max rows.
	 * @param int                  $offset  Offset.
	 * @return array<int, object>
	 */
	public static function get_rows( $filters, $limit = 20, $offset = 0 ) {
		global $wpdb;
		$table = self::table();
		$args  = array();
		$where = self::build_where( $filters, $args );
		$args[] = max( 1, (int) $limit );
		$args[] = max( 0, (int) $offset );
		$sql    = 'SELECT ' . self::LIST_COLUMNS . " FROM {$table}{$where} ORDER BY created_at DESC, id DESC LIMIT %d OFFSET %d";
		$rows   = $wpdb->get_results( $wpdb->prepare( $sql, $args ) ); // phpcs:ignore WordPress.DB.PreparedSQL.NotPrepared
		return is_array( $rows ) ? $rows : array();
	}

	/* =====================================================================
	 * Private file handling
	 * ================================================================== */

	/**
	 * Create a writable private directory if needed.
	 *
	 * @param string $dir Absolute directory.
	 * @return bool
	 */
	protected static function prepare_private_dir( $dir ) {
		$dir = untrailingslashit( (string) $dir );
		if ( '' === $dir ) {
			return false;
		}
		if ( ! is_dir( $dir ) && ! wp_mkdir_p( $dir ) ) {
			return false;
		}
		return is_dir( $dir ) && is_writable( $dir );
	}

	/**
	 * Absolute private reports directory.
	 *
	 * Primary location is OUTSIDE the web root, so direct HTTP access is
	 * impossible on any web server regardless of .htaccess / Nginx rules:
	 *   - AZIN_PRIVATE_STORAGE_DIR constant (if defined in wp-config.php),
	 *   - `azin_private_reports_dir` filter,
	 *   - `dirname(ABSPATH)/azin-private/reports` (sibling of the WP folder).
	 * Only if none is writable (some locked-down hosts) it falls back to the
	 * uploads private directory, which has deny rules plus the documented
	 * Nginx location block.
	 *
	 * @return string
	 */
	public static function private_reports_dir() {
		if ( defined( 'AZIN_PRIVATE_STORAGE_DIR' ) && '' !== trim( (string) AZIN_PRIVATE_STORAGE_DIR ) ) {
			$dir = untrailingslashit( trim( (string) AZIN_PRIVATE_STORAGE_DIR ) ) . '/reports';
			if ( self::prepare_private_dir( $dir ) ) {
				return $dir;
			}
		}
		$override = apply_filters( 'azin_private_reports_dir', '' );
		if ( is_string( $override ) && '' !== trim( $override ) ) {
			$dir = untrailingslashit( trim( $override ) );
			if ( self::prepare_private_dir( $dir ) ) {
				return $dir;
			}
		}
		$outside = untrailingslashit( dirname( untrailingslashit( ABSPATH ) ) . '/azin-private/reports' );
		if ( self::prepare_private_dir( $outside ) ) {
			return $outside;
		}
		$uploads = wp_upload_dir();
		if ( ! empty( $uploads['error'] ) || empty( $uploads['basedir'] ) ) {
			return '';
		}
		$fallback = trailingslashit( $uploads['basedir'] ) . 'azin-proforma/private/reports';
		if ( self::prepare_private_dir( $fallback ) ) {
			Azin_DB::write_private_deny_rules( dirname( $fallback ) );
			Azin_DB::write_private_deny_rules( $fallback );
		}
		return $fallback;
	}

	/**
	 * Resolve a stored relative image path to an absolute file inside a known
	 * private root. Rejects traversal and anything outside the allowed roots.
	 *
	 * New rows store `private-reports/<random>.<ext>` (outside web root). Old
	 * rows store `azin-proforma/private/reports/<name>` (uploads fallback) and
	 * remain readable after the upgrade.
	 *
	 * @param string $rel Stored relative path.
	 * @return string Absolute path or ''.
	 */
	public static function image_abs_path( $rel ) {
		$rel = str_replace( '\\', '/', (string) $rel );
		if ( '' === $rel || false !== strpos( $rel, "\0" ) || false !== strpos( $rel, '..' ) ) {
			return '';
		}
		$candidates = array();
		if ( 0 === strpos( $rel, 'private-reports/' ) ) {
			$name = basename( substr( $rel, strlen( 'private-reports/' ) ) );
			$dir  = self::private_reports_dir();
			if ( '' !== $name && '' !== $dir ) {
				$candidates[] = array( trailingslashit( $dir ) . $name, $dir );
			}
		} elseif ( 0 === strpos( $rel, 'azin-proforma/private/reports/' ) ) {
			$name = basename( $rel );
			if ( '' !== $name ) {
				$uploads = wp_upload_dir();
				if ( empty( $uploads['error'] ) && ! empty( $uploads['basedir'] ) ) {
					$legacy_dir = trailingslashit( $uploads['basedir'] ) . 'azin-proforma/private/reports';
					$candidates[] = array( trailingslashit( $legacy_dir ) . $name, $legacy_dir );
				}
				$dir = self::private_reports_dir();
				if ( '' !== $dir ) {
					$candidates[] = array( trailingslashit( $dir ) . $name, $dir );
				}
			}
		}
		foreach ( $candidates as $pair ) {
			list( $abs, $root_dir ) = $pair;
			if ( ! is_file( $abs ) ) {
				continue;
			}
			$root = realpath( $root_dir );
			$real = realpath( $abs );
			if ( false !== $root && false !== $real && 0 === strpos( $real, $root . DIRECTORY_SEPARATOR ) ) {
				return $real;
			}
		}
		return '';
	}

	/**
	 * Validate an uploaded image file from `$_FILES` / REST file params.
	 * (Magic bytes + dimensions + finfo + `is_uploaded_file` + size.)
	 *
	 * @param array<string, mixed> $file Single PHP file array.
	 * @return array{tmp:string,mime:string,ext:string,size:int,sha256:string}|WP_Error
	 */
	public static function validate_uploaded_image( $file ) {
		if ( ! is_array( $file ) || empty( $file['tmp_name'] ) ) {
			return self::err( 'azin_report_invalid_image', 'فایل تصویر ارسال نشده است.', 400 );
		}
		$error = isset( $file['error'] ) ? (int) $file['error'] : UPLOAD_ERR_OK;
		if ( UPLOAD_ERR_OK !== $error ) {
			if ( UPLOAD_ERR_INI_SIZE === $error || UPLOAD_ERR_FORM_SIZE === $error ) {
				return self::err( 'azin_report_image_too_large', 'حجم تصویر بیش از حد مجاز است.', 413 );
			}
			return self::err( 'azin_report_invalid_image', 'بارگذاری تصویر ناموفق بود.', 400 );
		}
		$tmp = (string) $file['tmp_name'];
		if ( ! is_uploaded_file( $tmp ) || ! is_readable( $tmp ) ) {
			return self::err( 'azin_report_invalid_image', 'فایل تصویر نامعتبر است.', 400 );
		}
		$size = (int) filesize( $tmp );
		if ( $size <= 0 || $size > self::MAX_IMAGE_BYTES ) {
			return self::err( 'azin_report_image_too_large', 'حجم تصویر باید حداکثر ۱۰ مگابایت باشد.', 413 );
		}
		$bytes = file_get_contents( $tmp ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_get_contents_file_get_contents
		if ( false === $bytes ) {
			return self::err( 'azin_report_invalid_image', 'خواندن تصویر ناموفق بود.', 400 );
		}
		$checked = self::validate_image_bytes( $bytes );
		if ( is_wp_error( $checked ) ) {
			return $checked;
		}
		if ( function_exists( 'finfo_open' ) ) {
			$finfo = finfo_open( FILEINFO_MIME_TYPE );
			if ( false !== $finfo ) {
				$detected = finfo_file( $finfo, $tmp );
				finfo_close( $finfo );
				if ( is_string( $detected ) && '' !== $detected && $detected !== $checked['mime'] ) {
					return self::err( 'azin_report_invalid_image', 'نوع واقعی فایل با محتوای تصویر هم‌خوانی ندارد.', 400 );
				}
			}
		}
		return array(
			'tmp'    => $tmp,
			'mime'   => $checked['mime'],
			'ext'    => $checked['ext'],
			'size'   => $size,
			'sha256' => hash( 'sha256', $bytes ),
		);
	}

	/**
	 * Stream a private file to the current (already-authorized) request.
	 * Terminates the request. Used by both the reports and the lab.
	 *
	 * @param string $abs      Absolute file path.
	 * @param string $mime     MIME type.
	 * @param string $filename Download filename (ASCII).
	 * @return void
	 */
	public static function stream_file( $abs, $mime, $filename ) {
		if ( '' === $abs || ! is_file( $abs ) || ! is_readable( $abs ) ) {
			wp_die( esc_html( 'فایل مورد نظر یافت نشد.' ), '', array( 'response' => 404 ) );
		}
		$mime     = preg_replace( '/[^A-Za-z0-9.+\/-]/', '', (string) $mime );
		$filename = preg_replace( '/[^A-Za-z0-9._-]/', '', (string) $filename );
		if ( '' === $mime ) {
			$mime = 'application/octet-stream';
		}
		if ( '' === $filename ) {
			$filename = 'file.bin';
		}
		while ( ob_get_level() > 0 ) {
			@ob_end_clean(); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
		}
		if ( function_exists( 'nocache_headers' ) ) {
			nocache_headers();
		}
		header( 'Content-Type: ' . $mime );
		header( 'Content-Length: ' . (string) filesize( $abs ) );
		header( 'Content-Disposition: inline; filename="' . $filename . '"' );
		header( 'X-Content-Type-Options: nosniff' );
		header( 'X-Robots-Tag: noindex, nofollow' );
		header( 'Referrer-Policy: no-referrer' );
		readfile( $abs ); // phpcs:ignore WordPress.WP.AlternativeFunctions.file_system_operations_readfile
		exit;
	}

	/* =====================================================================
	 * REST handlers
	 * ================================================================== */

	/**
	 * Find the optional uploaded image from a REST request.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return array<string, mixed>|null
	 */
	protected static function request_image( $request ) {
		$files = $request->get_file_params();
		if ( ! is_array( $files ) ) {
			return null;
		}
		foreach ( array( 'image', 'file', 'screenshot' ) as $key ) {
			if ( isset( $files[ $key ] ) && is_array( $files[ $key ] ) && isset( $files[ $key ]['name'] ) && '' !== (string) $files[ $key ]['name'] ) {
				return $files[ $key ];
			}
		}
		return null;
	}

	/**
	 * POST /reports (auth, 10/hour/user, JSON or multipart with optional `image`).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_create( $request ) {
		global $wpdb;
		$user_id = (int) get_current_user_id();
		if ( $user_id <= 0 ) {
			return Azin_Rest::error( 'azin_unauthorized', 'برای ثبت گزارش باید وارد حساب کاربری خود شوید.', 401 );
		}
		$rl_key = 'azin_rl_reports_' . $user_id;
		$retry  = Azin_Util::rate_limit_retry( $rl_key, self::RATE_LIMIT );
		if ( $retry > 0 ) {
			return Azin_Rest::rate_limited_error( $retry );
		}

		$params = self::request_params( $request );
		$clean  = self::validate_report_input( $params );
		if ( is_wp_error( $clean ) ) {
			return $clean;
		}

		$image = null;
		$file  = self::request_image( $request );
		if ( null !== $file ) {
			$image = self::validate_uploaded_image( $file );
			if ( is_wp_error( $image ) ) {
				return $image;
			}
		}

		// Accepted request: count it against the per-user quota.
		Azin_Util::rate_limit_hit( $rl_key, self::RATE_WINDOW );

		$table     = self::table();
		$now       = Azin_Util::now_mysql();
		$rel_path  = '';
		$abs_path  = '';
		$mime      = '';
		$size      = 0;
		$sha       = '';

		if ( is_array( $image ) ) {
			Azin_DB::ensure_upload_dirs();
			$dir = self::private_reports_dir();
			if ( '' === $dir || ! wp_mkdir_p( $dir ) || ! is_writable( $dir ) ) {
				return Azin_Rest::error( 'azin_server_error', 'پوشهٔ خصوصی گزارش‌ها قابل نوشتن نیست.', 500 );
			}
			$name = bin2hex( random_bytes( 16 ) ) . '.' . $image['ext'];
			$abs  = trailingslashit( $dir ) . $name;
			if ( ! move_uploaded_file( $image['tmp'], $abs ) ) { // phpcs:ignore WordPress.Security.ValidatedSanitizedInput.InputNotSanitized
				return Azin_Rest::error( 'azin_server_error', 'ذخیرهٔ تصویر گزارش ناموفق بود.', 500 );
			}
			$rel_path = 'private-reports/' . $name;
			$abs_path = $abs;
			$mime     = $image['mime'];
			$size     = (int) $image['size'];
			$sha      = (string) $image['sha256'];
		}

		$mobile = '';
		$raw_mobile = get_user_meta( $user_id, 'azin_mobile', true );
		if ( is_scalar( $raw_mobile ) ) {
			$normalized = Azin_Util::normalize_mobile( (string) $raw_mobile );
			$mobile     = '' !== $normalized ? $normalized : Azin_Util::str_cut( sanitize_text_field( (string) $raw_mobile ), 20 );
		}

		$data = array(
			'user_id'            => $user_id,
			'mobile'             => $mobile,
			'page'               => $clean['page'],
			'error_type'         => $clean['error_type'],
			'description'        => $clean['description'],
			'expected'           => $clean['expected'],
			'technical_json'     => $clean['technical_json'],
			'device_json'        => $clean['device_json'],
			'image_path'         => $rel_path,
			'image_mime'         => $mime,
			'image_size'         => $size,
			'image_sha256'       => $sha,
			'ocr_output_json'    => $clean['ocr_output_json'],
			'module'             => $clean['module'],
			'status'             => 'new',
			'assignee_id'        => 0,
			'priority'           => 'normal',
			'cause'              => null,
			'corrective_action'  => null,
			'fixed_in_version'   => '',
			'admin_note'         => null,
			'consent_to_dataset' => (int) $clean['consent_to_dataset'],
			'created_at'         => $now,
			'updated_at'         => $now,
			'resolved_at'        => null,
		);
		$formats = array( '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%d', '%s', '%s', '%s', '%s', '%d', '%s', '%d', '%s', '%s', '%s', '%s', '%s', '%d', '%s', '%s', '%s' );
		$ok = $wpdb->insert( $table, $data, $formats );
		if ( ! $ok ) {
			if ( '' !== $abs_path && is_file( $abs_path ) ) {
				@unlink( $abs_path ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged
			}
			return Azin_Rest::error( 'azin_server_error', 'ثبت گزارش ناموفق بود. لطفاً دوباره تلاش کنید.', 500 );
		}
		$id  = (int) $wpdb->insert_id;
		$row = self::get_report( $id );
		if ( ! $row ) {
			return Azin_Rest::error( 'azin_server_error', 'ثبت گزارش ناموفق بود.', 500 );
		}
		self::log_event( $id, 'created', '', 'new', $user_id, null, null, 'user' );
		$response = new WP_REST_Response( self::report_to_array( $row, true ), 201 );
		$response->header( 'Location', rest_url( AZIN_PROFORMA_REST_NS . '/reports/' . $id ) );
		return $response;
	}

	/**
	 * GET /reports — own reports for customers, all reports for admins.
	 * Filters: page, per_page, status, error_type, date_from, date_to, q;
	 * admins may also filter user_id / assignee_id.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_list( $request ) {
		$user_id  = (int) get_current_user_id();
		$is_admin = current_user_can( 'manage_options' );
		$query    = $request->get_query_params();
		if ( is_array( $query ) ) {
			$query = function_exists( 'wp_unslash' ) ? wp_unslash( $query ) : $query;
		}
		$filters = self::sanitize_filters( is_array( $query ) ? $query : array(), false );
		if ( is_wp_error( $filters ) ) {
			return $filters;
		}
		if ( ! $is_admin ) {
			$filters['user_id']     = $user_id;
			$filters['assignee_id'] = 0;
		}
		$page     = isset( $query['page'] ) && is_scalar( $query['page'] ) ? max( 1, absint( $query['page'] ) ) : 1;
		$per_page = isset( $query['per_page'] ) && is_scalar( $query['per_page'] ) ? absint( $query['per_page'] ) : 20;
		$per_page = max( 1, min( 100, $per_page ) );

		$total = self::count_rows( $filters );
		$pages = max( 1, (int) ceil( $total / $per_page ) );
		if ( $page > $pages ) {
			$page = $pages;
		}
		$rows  = self::get_rows( $filters, $per_page, ( $page - 1 ) * $per_page );
		$items = array();
		foreach ( $rows as $row ) {
			$item = self::report_to_array( $row, false );
			if ( ! $is_admin ) {
				// Internal triage fields are for admins only.
				unset( $item['assignee_id'], $item['admin_note'] );
			}
			$items[] = $item;
		}
		return new WP_REST_Response(
			array(
				'items'    => $items,
				'total'    => $total,
				'page'     => $page,
				'per_page' => $per_page,
				'pages'    => $pages,
			),
			200
		);
	}

	/**
	 * GET /reports/{id} (owner or admin; others get 404).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_get( $request ) {
		$id  = absint( $request->get_param( 'id' ) );
		$row = self::get_report( $id );
		$is_admin = current_user_can( 'manage_options' );
		if ( ! $row || ! self::can_view_report( $row, (int) get_current_user_id(), $is_admin ) ) {
			return Azin_Rest::error( 'azin_report_not_found', 'گزارش مورد نظر یافت نشد.', 404 );
		}
		$data            = self::report_to_array( $row, true );
		$data['history'] = self::events_for_api( $id, $is_admin );
		if ( ! $is_admin ) {
			unset( $data['assignee_id'], $data['admin_note'] );
		}
		return new WP_REST_Response( $data, 200 );
	}

	/**
	 * GET /reports/image/{id} — streams the private screenshot to owner/admin.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error|void Streams + exits on success.
	 */
	public static function rest_image( $request ) {
		$id  = absint( $request->get_param( 'id' ) );
		$row = self::get_report( $id );
		if ( ! $row || ! self::can_view_report( $row, (int) get_current_user_id(), current_user_can( 'manage_options' ) ) ) {
			return Azin_Rest::error( 'azin_report_not_found', 'گزارش مورد نظر یافت نشد.', 404 );
		}
		$abs = self::image_abs_path( isset( $row->image_path ) ? $row->image_path : '' );
		if ( '' === $abs ) {
			return Azin_Rest::error( 'azin_report_image_not_found', 'تصویری برای این گزارش ثبت نشده یا فایل در دسترس نیست.', 404 );
		}
		$mime = isset( $row->image_mime ) && '' !== (string) $row->image_mime ? (string) $row->image_mime : 'application/octet-stream';
		self::stream_file( $abs, $mime, 'report-' . (int) $row->id . '.' . pathinfo( $abs, PATHINFO_EXTENSION ) );
		return new WP_REST_Response( null, 200 ); // Unreachable; stream_file exits.
	}

	/**
	 * Admin triage: POST|PATCH /admin/reports/{id}.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_admin_update( $request ) {
		$id     = absint( $request->get_param( 'id' ) );
		$params = self::request_params( $request );
		$result = self::admin_update_report( $id, $params, (int) get_current_user_id() );
		if ( is_wp_error( $result ) ) {
			return $result;
		}
		$data            = self::report_to_array( $result, true );
		$data['history'] = self::events_for_api( $id, true );
		return new WP_REST_Response( $data, 200 );
	}

	/**
	 * GET /admin/reports/{id}/events — full audit/status history (admin only).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_events( $request ) {
		$id  = absint( $request->get_param( 'id' ) );
		$row = self::get_report( $id );
		if ( ! $row ) {
			return Azin_Rest::error( 'azin_report_not_found', 'گزارش مورد نظر یافت نشد.', 404 );
		}
		return new WP_REST_Response(
			array(
				'report_id' => $id,
				'items'     => self::events_for_api( $id, true ),
			),
			200
		);
	}

	/**
	 * POST /admin/reports/{id}/consent-dataset — transfer a consented, resolved
	 * report into the lab (copies the image + preserves the wrong OCR output).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_consent_dataset( $request ) {
		$id     = absint( $request->get_param( 'id' ) );
		$result = self::transfer_to_lab( $id, (int) get_current_user_id() );
		if ( is_wp_error( $result ) ) {
			return $result;
		}
		return new WP_REST_Response(
			array(
				'ok'       => true,
				'report_id' => $id,
				'sample'   => $result,
			),
			201
		);
	}

	/* =====================================================================
	 * Service methods (also used by admin-post handlers)
	 * ================================================================== */

	/**
	 * Apply admin triage updates and resolved_at/updated_at bookkeeping.
	 *
	 * @param int                  $id     Report id.
	 * @param array<string, mixed> $params Raw params.
	 * @param int                  $actor  Acting admin id.
	 * @return object|WP_Error Fresh row.
	 */
	public static function admin_update_report( $id, $params, $actor = 0 ) {
		global $wpdb;
		$row = self::get_report( $id );
		if ( ! $row ) {
			return self::err( 'azin_report_not_found', 'گزارش مورد نظر یافت نشد.', 404 );
		}
		$update = self::validate_admin_update( $params );
		if ( is_wp_error( $update ) ) {
			return $update;
		}
		if ( isset( $update['assignee_id'] ) && $update['assignee_id'] > 0 ) {
			if ( ! get_userdata( (int) $update['assignee_id'] ) ) {
				return self::err( 'azin_invalid_input', 'کاربر انتخاب‌شده برای ارجاع وجود ندارد.', 400, array( 'field' => 'assignee_id' ) );
			}
		}
		$now = Azin_Util::now_mysql();
		if ( array_key_exists( 'status', $update ) ) {
			if ( 'resolved' === $update['status'] ) {
				$update['resolved_at'] = ! empty( $row->resolved_at ) ? (string) $row->resolved_at : $now;
			} else {
				$update['resolved_at'] = null;
			}
		}
		$changed = self::changed_fields( $row, $update );
		$update['updated_at'] = $now;
		$formats = array();
		foreach ( array_keys( $update ) as $key ) {
			if ( in_array( $key, array( 'assignee_id' ), true ) ) {
				$formats[] = '%d';
			} else {
				$formats[] = '%s';
			}
		}
		$result = $wpdb->update( self::table(), $update, array( 'id' => (int) $id ), $formats, array( '%d' ) );
		if ( false === $result ) {
			return self::err( 'azin_server_error', 'به‌روزرسانی گزارش ناموفق بود.', 500 );
		}
		$fresh = self::get_report( $id );
		if ( ! $fresh ) {
			return self::err( 'azin_server_error', 'خواندن گزارش پس از به‌روزرسانی ناموفق بود.', 500 );
		}
		if ( ! empty( $changed ) ) {
			$from  = isset( $row->status ) ? (string) $row->status : '';
			$to    = isset( $fresh->status ) ? (string) $fresh->status : $from;
			$note  = isset( $update['admin_note'] ) && '' !== trim( (string) $update['admin_note'] ) ? (string) $update['admin_note'] : null;
			self::log_event(
				$id,
				$from !== $to ? 'status_changed' : 'updated',
				$from,
				$to,
				(int) $actor,
				$note,
				array( 'changed' => $changed ),
				(int) $actor > 0 ? 'admin' : 'system'
			);
		}
		return $fresh;
	}

	/**
	 * Transfer a report into the lab (shared by REST + admin-post).
	 *
	 * @param int $id    Report id.
	 * @param int $actor Acting admin id.
	 * @return array<string, mixed>|WP_Error Lab sample payload.
	 */
	public static function transfer_to_lab( $id, $actor = 0 ) {
		$row = self::get_report( $id );
		if ( ! $row ) {
			return self::err( 'azin_report_not_found', 'گزارش مورد نظر یافت نشد.', 404 );
		}
		$gate = self::transfer_gate( $row );
		if ( is_wp_error( $gate ) ) {
			return $gate;
		}
		if ( ! class_exists( 'Azin_Lab' ) ) {
			return self::err( 'azin_server_error', 'کلاس آزمایشگاه بارگذاری نشده است.', 500 );
		}
		$existing  = method_exists( 'Azin_Lab', 'sample_by_report' ) ? Azin_Lab::sample_by_report( (int) $row->id ) : null;
		$result    = Azin_Lab::create_from_report( $row, $actor );
		if ( ! is_wp_error( $result ) && ! $existing ) {
			self::log_event(
				(int) $row->id,
				'transferred_to_lab',
				isset( $row->status ) ? (string) $row->status : '',
				isset( $row->status ) ? (string) $row->status : '',
				(int) $actor,
				null,
				array( 'sample_id' => isset( $result['id'] ) ? (int) $result['id'] : 0 ),
				(int) $actor > 0 ? 'admin' : 'system'
			);
		}
		return $result;
	}

	/* =====================================================================
	 * Admin-post handlers
	 * ================================================================== */

	/**
	 * Flash payload key for the current admin.
	 *
	 * @return string
	 */
	protected static function flash_key() {
		return 'azin_reports_flash_' . (int) get_current_user_id();
	}

	/**
	 * Store a flash message and redirect to a URL.
	 *
	 * @param string $url     Redirect target.
	 * @param string $type    success|error|info.
	 * @param string $message Message.
	 * @return void
	 */
	protected static function redirect_with_flash( $url, $type, $message ) {
		set_transient(
			self::flash_key(),
			array(
				'type'    => in_array( $type, array( 'success', 'error', 'info' ), true ) ? $type : 'info',
				'message' => (string) $message,
			),
			15 * MINUTE_IN_SECONDS
		);
		wp_safe_redirect( $url );
		exit;
	}

	/**
	 * URL of the report detail view.
	 *
	 * @param int $id Report id.
	 * @return string
	 */
	public static function detail_url( $id ) {
		return add_query_arg(
			array(
				'page'        => Azin_Admin::PAGE_SLUG,
				'azin_report' => (int) $id,
			),
			admin_url( 'options-general.php' )
		) . '#azin-report-detail';
	}

	/**
	 * admin-post: update triage fields.
	 *
	 * @return void
	 */
	public static function handle_admin_update() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		$id = isset( $_POST['report_id'] ) ? absint( wp_unslash( $_POST['report_id'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		check_admin_referer( 'azin_report_update_' . $id );
		$params = array();
		foreach ( array( 'status', 'priority', 'assignee_id', 'cause', 'corrective_action', 'fixed_in_version', 'admin_note' ) as $key ) {
			if ( isset( $_POST[ $key ] ) ) { // phpcs:ignore WordPress.Security.NonceVerification.Missing
				$params[ $key ] = wp_unslash( $_POST[ $key ] ); // phpcs:ignore WordPress.Security.NonceVerification.Missing, WordPress.Security.ValidatedSanitizedInput.InputNotSanitized
			}
		}
		$result = self::admin_update_report( $id, $params, (int) get_current_user_id() );
		if ( is_wp_error( $result ) ) {
			self::redirect_with_flash( self::detail_url( $id ), 'error', $result->get_error_message() );
		}
		self::redirect_with_flash( self::detail_url( $id ), 'success', 'تغییرات گزارش ذخیره شد.' );
	}

	/**
	 * admin-post: consent → lab transfer.
	 *
	 * @return void
	 */
	public static function handle_admin_consent_dataset() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		$id = isset( $_POST['report_id'] ) ? absint( wp_unslash( $_POST['report_id'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		check_admin_referer( 'azin_report_consent_dataset_' . $id );
		$result = self::transfer_to_lab( $id, (int) get_current_user_id() );
		if ( is_wp_error( $result ) ) {
			self::redirect_with_flash( self::detail_url( $id ), 'error', $result->get_error_message() );
		}
		$sample_id = isset( $result['id'] ) ? (int) $result['id'] : 0;
		$url       = add_query_arg(
			array(
				'page'            => Azin_Admin::PAGE_SLUG,
				'azin_lab_sample' => $sample_id,
			),
			admin_url( 'options-general.php' )
		) . '#azin-lab';
		self::redirect_with_flash( $url, 'success', 'گزارش با موفقیت به آزمایشگاه منتقل شد؛ نمونه #' . $sample_id . ' ساخته شد. تصویر اصلی و خروجی OCR اشتباه حفظ شده‌اند.' );
	}

	/**
	 * admin-post: stream a report image to an admin (nonce-protected).
	 *
	 * @return void
	 */
	public static function handle_admin_image() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای مشاهدهٔ این تصویر را ندارید.' ), '', array( 'response' => 403 ) );
		}
		$id = isset( $_GET['report_id'] ) ? absint( wp_unslash( $_GET['report_id'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		check_admin_referer( 'azin_report_image_' . $id );
		$row = self::get_report( $id );
		if ( ! $row ) {
			wp_die( esc_html( 'گزارش مورد نظر یافت نشد.' ), '', array( 'response' => 404 ) );
		}
		$abs = self::image_abs_path( isset( $row->image_path ) ? $row->image_path : '' );
		if ( '' === $abs ) {
			wp_die( esc_html( 'تصویری برای این گزارش در دسترس نیست.' ), '', array( 'response' => 404 ) );
		}
		$mime = isset( $row->image_mime ) && '' !== (string) $row->image_mime ? (string) $row->image_mime : 'application/octet-stream';
		self::stream_file( $abs, $mime, 'report-' . (int) $row->id . '.' . pathinfo( $abs, PATHINFO_EXTENSION ) );
	}

	/* =====================================================================
	 * Admin UI
	 * ================================================================== */

	/**
	 * Human labels for statuses.
	 *
	 * @return array<string, string>
	 */
	public static function status_labels() {
		return array(
			'new'       => 'جدید',
			'reviewing' => 'در حال بررسی',
			'resolved'  => 'حل‌شده',
			'rejected'  => 'ردشده',
			'duplicate' => 'تکراری',
		);
	}

	/**
	 * Human labels for error types.
	 *
	 * @return array<string, string>
	 */
	public static function error_type_labels() {
		return array(
			'ocr_wrong'     => 'خطای OCR / استخراج',
			'ui_bug'        => 'باگ رابط کاربری',
			'wrong_price'   => 'قیمت نادرست',
			'wrong_product' => 'محصول نادرست',
			'app_crash'     => 'کرش اپلیکیشن',
			'other'         => 'سایر',
		);
	}

	/**
	 * Human labels for priorities.
	 *
	 * @return array<string, string>
	 */
	public static function priority_labels() {
		return array(
			'low'    => 'کم',
			'normal' => 'عادی',
			'high'   => 'بالا',
			'urgent' => 'فوری',
		);
	}

	/**
	 * Admin users available as assignees.
	 *
	 * @return array<int, string>
	 */
	protected static function admin_assignees() {
		$list = array();
		if ( function_exists( 'get_users' ) ) {
			$users = get_users(
				array(
					'capability' => 'manage_options',
					'number'     => 200,
					'orderby'    => 'display_name',
					'order'      => 'ASC',
				)
			);
			foreach ( is_array( $users ) ? $users : array() as $user ) {
				$list[ (int) $user->ID ] = $user->display_name . ' (' . $user->user_login . ')';
			}
		}
		return $list;
	}

	/**
	 * Build the list-view URL (preserving active filters).
	 *
	 * @param array<string, mixed> $filters Canonical filters.
	 * @param int                  $page    Page number.
	 * @return string
	 */
	protected static function list_url( $filters = array(), $page = 1 ) {
		$args = array( 'page' => Azin_Admin::PAGE_SLUG );
		$map  = array(
			'status'      => 'azin_report_status',
			'error_type'  => 'azin_report_type',
			'date_from'   => 'azin_report_from',
			'date_to'     => 'azin_report_to',
			'q'           => 'azin_report_q',
			'user_id'     => 'azin_report_user',
		);
		foreach ( $map as $key => $param ) {
			if ( ! empty( $filters[ $key ] ) ) {
				$args[ $param ] = $filters[ $key ];
			}
		}
		if ( (int) $page > 1 ) {
			$args['azin_report_page'] = (int) $page;
		}
		return add_query_arg( $args, admin_url( 'options-general.php' ) ) . '#azin-reports';
	}

	/**
	 * Canonical filters from admin GET params (invalid values ignored).
	 *
	 * @return array<string, mixed>
	 */
	protected static function admin_filters_from_get() {
		$raw = array();
		$map = array(
			'status'     => 'azin_report_status',
			'error_type' => 'azin_report_type',
			'date_from'  => 'azin_report_from',
			'date_to'    => 'azin_report_to',
			'q'          => 'azin_report_q',
			'user_id'    => 'azin_report_user',
		);
		foreach ( $map as $key => $param ) {
			if ( isset( $_GET[ $param ] ) && is_scalar( $_GET[ $param ] ) ) { // phpcs:ignore WordPress.Security.NonceVerification.Recommended
				$raw[ $key ] = sanitize_text_field( wp_unslash( (string) $_GET[ $param ] ) ); // phpcs:ignore WordPress.Security.NonceVerification.Recommended
			}
		}
		$filters = self::sanitize_filters( $raw, true );
		return is_wp_error( $filters ) ? self::sanitize_filters( array(), true ) : $filters;
	}

	/**
	 * Render the «مرکز گزارش کاربران» section (list or detail).
	 *
	 * @return void
	 */
	public static function render_admin_section() {
		$flash = get_transient( self::flash_key() );
		delete_transient( self::flash_key() );
		$flash = is_array( $flash ) ? $flash : null;

		echo '<hr />';
		echo '<h2 id="azin-reports">مرکز گزارش کاربران (REP-1)</h2>';
		echo '<p>گزارش‌های ثبت‌شده از اپلیکیشن (<code dir="ltr">POST /reports</code>). تصاویر در پوشهٔ خصوصی ذخیره می‌شوند و فقط از طریق مسیرهای احراز هویت‌شده (مالک گزارش یا مدیر) قابل مشاهده‌اند. توضیحات و جزئیات فنی هر گزارش فقط برای مالک آن و مدیران نمایش داده می‌شود. انتقال به آزمایشگاه فقط با رضایت ثبت‌شدهٔ کاربر (<code dir="ltr">consent_to_dataset=1</code>) و پس از «حل‌شده» شدن گزارش ممکن است.</p>';

		if ( $flash ) {
			$type = isset( $flash['type'] ) && in_array( $flash['type'], array( 'success', 'error', 'info' ), true ) ? $flash['type'] : 'info';
			echo '<div class="notice notice-' . esc_attr( $type ) . ' is-dismissible" style="padding:8px 12px"><p style="margin:0">' . esc_html( isset( $flash['message'] ) ? (string) $flash['message'] : '' ) . '</p></div>';
		}

		$detail_id = isset( $_GET['azin_report'] ) && is_scalar( $_GET['azin_report'] ) ? absint( wp_unslash( $_GET['azin_report'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		if ( $detail_id > 0 ) {
			self::render_detail( $detail_id );
			return;
		}

		$filters = self::admin_filters_from_get();
		$page    = isset( $_GET['azin_report_page'] ) && is_scalar( $_GET['azin_report_page'] ) ? max( 1, absint( wp_unslash( $_GET['azin_report_page'] ) ) ) : 1; // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		$per     = 20;
		$total   = self::count_rows( $filters );
		$pages   = max( 1, (int) ceil( $total / $per ) );
		if ( $page > $pages ) {
			$page = $pages;
		}
		$rows = self::get_rows( $filters, $per, ( $page - 1 ) * $per );

		$status_labels = self::status_labels();
		$type_labels   = self::error_type_labels();
		$prio_labels   = self::priority_labels();

		$form_action = admin_url( 'options-general.php' ) . '#azin-reports';
		?>
		<form method="get" action="<?php echo esc_url( $form_action ); ?>" style="display:flex;flex-wrap:wrap;gap:8px;align-items:flex-end;margin:12px 0;max-width:1250px">
			<input type="hidden" name="page" value="<?php echo esc_attr( Azin_Admin::PAGE_SLUG ); ?>" />
			<label>جست‌وجو
				<input type="search" name="azin_report_q" value="<?php echo esc_attr( $filters['q'] ); ?>" placeholder="توضیحات، صفحه، موبایل، علت، یادداشت" class="regular-text" />
			</label>
			<label>وضعیت
				<select name="azin_report_status">
					<option value="">همه</option>
					<?php foreach ( $status_labels as $key => $label ) : ?>
						<option value="<?php echo esc_attr( $key ); ?>" <?php selected( $filters['status'], $key ); ?>><?php echo esc_html( $label ); ?></option>
					<?php endforeach; ?>
				</select>
			</label>
			<label>نوع خطا
				<select name="azin_report_type">
					<option value="">همه</option>
					<?php foreach ( $type_labels as $key => $label ) : ?>
						<option value="<?php echo esc_attr( $key ); ?>" <?php selected( $filters['error_type'], $key ); ?>><?php echo esc_html( $label ); ?></option>
					<?php endforeach; ?>
				</select>
			</label>
			<label>از تاریخ <input type="date" name="azin_report_from" value="<?php echo esc_attr( $filters['date_from'] ); ?>" dir="ltr" /></label>
			<label>تا تاریخ <input type="date" name="azin_report_to" value="<?php echo esc_attr( $filters['date_to'] ); ?>" dir="ltr" /></label>
			<?php if ( ! empty( $filters['user_id'] ) ) : ?>
				<input type="hidden" name="azin_report_user" value="<?php echo esc_attr( (string) (int) $filters['user_id'] ); ?>" />
				<span>کاربر #<?php echo esc_html( (string) (int) $filters['user_id'] ); ?> — <a href="<?php echo esc_url( self::list_url( array_diff_key( $filters, array( 'user_id' => 1 ) ) ) ); ?>">حذف فیلتر کاربر</a></span>
			<?php endif; ?>
			<button type="submit" class="button">اعمال فیلتر</button>
			<a class="button-link" href="<?php echo esc_url( self::list_url() ); ?>">بازنشانی</a>
		</form>

		<p>مجموع: <strong><?php echo esc_html( number_format_i18n( $total ) ); ?></strong> گزارش — صفحه <?php echo esc_html( (string) $page ); ?> از <?php echo esc_html( (string) $pages ); ?></p>

		<table class="widefat striped" style="max-width:1250px" id="azin-reports-table">
			<thead>
				<tr>
					<th>#</th>
					<th>زمان ثبت (UTC)</th>
					<th>کاربر</th>
					<th>صفحه</th>
					<th>نوع خطا</th>
					<th>وضعیت</th>
					<th>اولویت</th>
					<th>ارجاع</th>
					<th>تصویر</th>
					<th>رضایت دیتاست</th>
					<th>عملیات</th>
				</tr>
			</thead>
			<tbody>
			<?php if ( empty( $rows ) ) : ?>
				<tr><td colspan="11">گزارشی با این فیلترها یافت نشد.</td></tr>
			<?php else : ?>
				<?php foreach ( $rows as $row ) : ?>
					<?php
					$rid       = (int) $row->id;
					$detail    = self::detail_url( $rid );
					$uname     = '#' . (int) $row->user_id;
					if ( ! empty( $row->mobile ) ) {
						$uname .= ' / ' . (string) $row->mobile;
					}
					$assignee  = (int) $row->assignee_id > 0 ? '#' . (int) $row->assignee_id : '—';
					$status_lb = isset( $status_labels[ $row->status ] ) ? $status_labels[ $row->status ] : (string) $row->status;
					$type_lb   = isset( $type_labels[ $row->error_type ] ) ? $type_labels[ $row->error_type ] : (string) $row->error_type;
					$prio_lb   = isset( $prio_labels[ $row->priority ] ) ? $prio_labels[ $row->priority ] : (string) $row->priority;
					?>
					<tr>
						<td><a href="<?php echo esc_url( $detail ); ?>">#<?php echo esc_html( (string) $rid ); ?></a></td>
						<td dir="ltr"><?php echo esc_html( (string) $row->created_at ); ?></td>
						<td>
							<?php if ( (int) $row->user_id > 0 ) : ?>
								<a href="<?php echo esc_url( self::list_url( array( 'user_id' => (int) $row->user_id ) ) ); ?>" title="همهٔ گزارش‌های این کاربر"><?php echo esc_html( $uname ); ?></a>
							<?php else : ?>
								<?php echo esc_html( $uname ); ?>
							<?php endif; ?>
						</td>
						<td><code dir="ltr"><?php echo esc_html( (string) $row->page ); ?></code></td>
						<td><?php echo esc_html( $type_lb ); ?></td>
						<td><strong><?php echo esc_html( $status_lb ); ?></strong></td>
						<td><?php echo esc_html( $prio_lb ); ?></td>
						<td><?php echo esc_html( $assignee ); ?></td>
						<td><?php echo ! empty( $row->image_path ) ? 'بله' : 'خیر'; ?><?php echo ! empty( $row->ocr_output_json ) ? ' / OCR: بله' : ''; ?></td>
						<td><?php echo ! empty( $row->consent_to_dataset ) ? 'بله' : 'خیر'; ?></td>
						<td><a class="button button-small" href="<?php echo esc_url( $detail ); ?>">مشاهده و رسیدگی</a></td>
					</tr>
				<?php endforeach; ?>
			<?php endif; ?>
			</tbody>
		</table>

		<?php if ( $pages > 1 ) : ?>
			<div class="tablenav" style="max-width:1250px"><div class="tablenav-pages">
				<?php if ( $page > 1 ) : ?>
					<a class="button" href="<?php echo esc_url( self::list_url( $filters, $page - 1 ) ); ?>">« قبلی</a>
				<?php endif; ?>
				<span style="margin:0 8px">صفحه <?php echo esc_html( (string) $page ); ?> از <?php echo esc_html( (string) $pages ); ?></span>
				<?php if ( $page < $pages ) : ?>
					<a class="button" href="<?php echo esc_url( self::list_url( $filters, $page + 1 ) ); ?>">بعدی »</a>
				<?php endif; ?>
			</div></div>
		<?php endif; ?>
		<?php
	}

	/**
	 * Render the detail + triage view.
	 *
	 * @param int $id Report id.
	 * @return void
	 */
	protected static function render_detail( $id ) {
		$row = self::get_report( $id );
		echo '<p><a href="' . esc_url( self::list_url() ) . '">« بازگشت به فهرست گزارش‌ها</a></p>';
		if ( ! $row ) {
			echo '<div class="notice notice-error"><p>گزارش مورد نظر یافت نشد.</p></div>';
			return;
		}
		$data          = self::report_to_array( $row, true );
		$status_labels = self::status_labels();
		$type_labels   = self::error_type_labels();
		$prio_labels   = self::priority_labels();
		$assignees     = self::admin_assignees();
		$assignee_now  = (int) $row->assignee_id;
		if ( $assignee_now > 0 && ! isset( $assignees[ $assignee_now ] ) ) {
			$user = get_userdata( $assignee_now );
			if ( $user ) {
				$assignees[ $assignee_now ] = $user->display_name . ' (' . $user->user_login . ')';
			}
		}
		$admin_post = admin_url( 'admin-post.php' );
		$imported   = class_exists( 'Azin_Lab' ) ? Azin_Lab::sample_by_report( (int) $row->id ) : null;
		$gate       = self::transfer_gate( $row );
		$pretty     = static function ( $value ) {
			if ( null === $value ) {
				return '';
			}
			$encoded = wp_json_encode( $value, JSON_PRETTY_PRINT | JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES );
			return false === $encoded ? (string) wp_json_encode( $value ) : $encoded;
		};
		?>
		<div id="azin-report-detail" style="max-width:1250px">
			<h3 style="margin-top:6px">گزارش #<?php echo esc_html( (string) (int) $row->id ); ?> — <?php echo esc_html( isset( $status_labels[ $row->status ] ) ? $status_labels[ $row->status ] : (string) $row->status ); ?></h3>

			<table class="widefat striped" style="max-width:1100px;margin-bottom:12px">
				<tbody>
					<tr><th style="width:180px">کاربر</th><td>#<?php echo esc_html( (string) (int) $row->user_id ); ?><?php echo '' !== (string) $row->mobile ? ' — <span dir="ltr">' . esc_html( (string) $row->mobile ) . '</span>' : ''; ?> — <a href="<?php echo esc_url( self::list_url( array( 'user_id' => (int) $row->user_id ) ) ); ?>">تاریخچهٔ گزارش‌های این کاربر</a></td></tr>
					<tr><th>صفحه / مسیر</th><td><code dir="ltr"><?php echo esc_html( (string) $row->page ); ?></code></td></tr>
					<tr><th>ماژول</th><td><code dir="ltr"><?php echo esc_html( (string) $row->module ); ?></code></td></tr>
					<tr><th>نوع خطا</th><td><?php echo esc_html( isset( $type_labels[ $row->error_type ] ) ? $type_labels[ $row->error_type ] : (string) $row->error_type ); ?> <code dir="ltr"><?php echo esc_html( (string) $row->error_type ); ?></code></td></tr>
					<tr><th>اولویت</th><td><?php echo esc_html( isset( $prio_labels[ $row->priority ] ) ? $prio_labels[ $row->priority ] : (string) $row->priority ); ?></td></tr>
					<tr><th>ثبت / به‌روزرسانی / حل</th><td dir="ltr"><?php echo esc_html( (string) $row->created_at ); ?> / <?php echo esc_html( (string) $row->updated_at ); ?> / <?php echo esc_html( ! empty( $row->resolved_at ) ? (string) $row->resolved_at : '—' ); ?> <span style="color:#646970">(UTC)</span></td></tr>
					<tr><th>رضایت دیتاست</th><td><?php echo ! empty( $row->consent_to_dataset ) ? '<strong>بله</strong> — کاربر اجازهٔ استفاده در دیتاست را ثبت کرده است.' : 'خیر — انتقال به آزمایشگاه مجاز نیست.'; ?></td></tr>
					<tr><th>ارجاع</th><td><?php echo $assignee_now > 0 ? esc_html( isset( $assignees[ $assignee_now ] ) ? $assignees[ $assignee_now ] : '#' . $assignee_now ) : '—'; ?></td></tr>
					<tr><th>نسخهٔ رفع</th><td><code dir="ltr"><?php echo esc_html( '' !== (string) $row->fixed_in_version ? (string) $row->fixed_in_version : '—' ); ?></code></td></tr>
				</tbody>
			</table>

			<h4>توضیحات کاربر</h4>
			<div style="background:#fff;border:1px solid #dcdcde;padding:10px;white-space:pre-wrap;word-break:break-word"><?php echo esc_html( (string) $row->description ); ?></div>
			<?php if ( '' !== (string) $row->expected ) : ?>
				<h4>انتظار کاربر (نتیجهٔ صحیح)</h4>
				<div style="background:#fff;border:1px solid #dcdcde;padding:10px;white-space:pre-wrap;word-break:break-word"><?php echo esc_html( (string) $row->expected ); ?></div>
			<?php endif; ?>

			<h4>تصویر پیوست و خروجی اشتباه سیستم (OCR)</h4>
			<div style="display:flex;flex-wrap:wrap;gap:14px;align-items:flex-start">
				<div style="flex:1 1 420px;min-width:300px;background:#fff;border:1px solid #dcdcde;padding:10px">
					<strong>تصویر اصلی کاربر</strong>
					<?php if ( ! empty( $row->image_path ) ) : ?>
						<?php
						$img_url = add_query_arg(
							array(
								'action'    => 'azin_report_image',
								'report_id' => (int) $row->id,
								'_wpnonce'  => wp_create_nonce( 'azin_report_image_' . (int) $row->id ),
							),
							$admin_post
						);
						?>
						<div style="margin-top:8px"><a href="<?php echo esc_url( $img_url ); ?>" target="_blank" rel="noopener noreferrer"><img src="<?php echo esc_url( $img_url ); ?>" alt="تصویر گزارش #<?php echo esc_attr( (string) (int) $row->id ); ?>" style="max-width:100%;height:auto;border:1px solid #dcdcde;display:block" /></a></div>
						<p class="description">برای مشاهدهٔ اندازهٔ کامل، روی تصویر کلیک کنید. آدرس تصویر احراز هویت‌شده و nonce-دار است و مستقیماً از پوشهٔ خصوصی سرو می‌شود.</p>
					<?php else : ?>
						<p>کاربر تصویری پیوست نکرده است.</p>
					<?php endif; ?>
				</div>
				<div style="flex:1 1 420px;min-width:300px;background:#fff;border:1px solid #dcdcde;padding:10px">
					<strong>خروجی اشتباه سیستم (OCR / AI)</strong>
					<?php if ( null !== $data['ocr_output'] ) : ?>
						<pre dir="ltr" style="white-space:pre-wrap;word-break:break-word;background:#f6f7f7;padding:8px;max-height:460px;overflow:auto;margin:8px 0 0"><?php echo esc_html( $pretty( $data['ocr_output'] ) ); ?></pre>
					<?php else : ?>
						<p>خروجی OCR ثبت نشده است.</p>
					<?php endif; ?>
				</div>
			</div>

			<h4>اطلاعات فنی و دستگاه (فقط مالک گزارش و مدیران)</h4>
			<div style="display:flex;flex-wrap:wrap;gap:14px;align-items:flex-start">
				<div style="flex:1 1 380px;min-width:280px;background:#fff;border:1px solid #dcdcde;padding:10px">
					<strong>Technical JSON</strong>
					<?php if ( null !== $data['technical'] ) : ?>
						<pre dir="ltr" style="white-space:pre-wrap;word-break:break-word;background:#f6f7f7;padding:8px;max-height:320px;overflow:auto"><?php echo esc_html( $pretty( $data['technical'] ) ); ?></pre>
					<?php else : ?><p>—</p><?php endif; ?>
				</div>
				<div style="flex:1 1 380px;min-width:280px;background:#fff;border:1px solid #dcdcde;padding:10px">
					<strong>Device JSON</strong>
					<?php if ( null !== $data['device'] ) : ?>
						<pre dir="ltr" style="white-space:pre-wrap;word-break:break-word;background:#f6f7f7;padding:8px;max-height:320px;overflow:auto"><?php echo esc_html( $pretty( $data['device'] ) ); ?></pre>
					<?php else : ?><p>—</p><?php endif; ?>
				</div>
			</div>

			<h4>رسیدگی و دسته‌بندی</h4>
			<form method="post" action="<?php echo esc_url( $admin_post ); ?>" style="background:#fff;border:1px solid #dcdcde;padding:12px;margin-bottom:14px">
				<input type="hidden" name="action" value="azin_report_update" />
				<input type="hidden" name="report_id" value="<?php echo esc_attr( (string) (int) $row->id ); ?>" />
				<?php wp_nonce_field( 'azin_report_update_' . (int) $row->id ); ?>
				<table class="form-table" role="presentation">
					<tr>
						<th scope="row"><label for="azin-report-status">وضعیت</label></th>
						<td>
							<select id="azin-report-status" name="status">
								<?php foreach ( $status_labels as $key => $label ) : ?>
									<option value="<?php echo esc_attr( $key ); ?>" <?php selected( (string) $row->status, $key ); ?>><?php echo esc_html( $label ); ?></option>
								<?php endforeach; ?>
							</select>
							<p class="description">با انتخاب «حل‌شده» زمان حل ثبت می‌شود؛ در غیر این صورت پاک می‌شود.</p>
						</td>
					</tr>
					<tr>
						<th scope="row"><label for="azin-report-priority">اولویت</label></th>
						<td>
							<select id="azin-report-priority" name="priority">
								<?php foreach ( $prio_labels as $key => $label ) : ?>
									<option value="<?php echo esc_attr( $key ); ?>" <?php selected( (string) $row->priority, $key ); ?>><?php echo esc_html( $label ); ?></option>
								<?php endforeach; ?>
							</select>
						</td>
					</tr>
					<tr>
						<th scope="row"><label for="azin-report-assignee">ارجاع به</label></th>
						<td>
							<select id="azin-report-assignee" name="assignee_id">
								<option value="0">— بدون ارجاع —</option>
								<?php foreach ( $assignees as $uid => $name ) : ?>
									<option value="<?php echo esc_attr( (string) (int) $uid ); ?>" <?php selected( $assignee_now, (int) $uid ); ?>><?php echo esc_html( $name ); ?></option>
								<?php endforeach; ?>
							</select>
						</td>
					</tr>
					<tr>
						<th scope="row"><label for="azin-report-cause">علت خطا</label></th>
						<td><textarea id="azin-report-cause" name="cause" rows="3" class="large-text" maxlength="<?php echo esc_attr( (string) self::MAX_TEXT ); ?>"><?php echo esc_textarea( (string) $row->cause ); ?></textarea></td>
					</tr>
					<tr>
						<th scope="row"><label for="azin-report-corrective">اقدام اصلاحی</label></th>
						<td><textarea id="azin-report-corrective" name="corrective_action" rows="3" class="large-text" maxlength="<?php echo esc_attr( (string) self::MAX_TEXT ); ?>"><?php echo esc_textarea( (string) $row->corrective_action ); ?></textarea></td>
					</tr>
					<tr>
						<th scope="row"><label for="azin-report-fixed">نسخهٔ رفع</label></th>
						<td><input type="text" id="azin-report-fixed" name="fixed_in_version" value="<?php echo esc_attr( (string) $row->fixed_in_version ); ?>" class="regular-text" maxlength="64" dir="ltr" placeholder="مثلاً 2.1.0" /></td>
					</tr>
					<tr>
						<th scope="row"><label for="azin-report-note">یادداشت مدیر (داخلی)</label></th>
						<td><textarea id="azin-report-note" name="admin_note" rows="3" class="large-text" maxlength="<?php echo esc_attr( (string) self::MAX_TEXT ); ?>"><?php echo esc_textarea( (string) $row->admin_note ); ?></textarea></td>
					</tr>
				</table>
				<p><button type="submit" class="button button-primary">ذخیرهٔ تغییرات</button></p>
			</form>

			<h4 id="azin-report-history">تاریخچهٔ تغییر وضعیت گزارش</h4>
			<?php $events = self::get_events( (int) $row->id ); ?>
			<div style="background:#fff;border:1px solid #dcdcde;padding:12px;margin-bottom:16px">
				<?php if ( empty( $events ) ) : ?>
					<p>هنوز رویدادی برای این گزارش ثبت نشده است.</p>
				<?php else : ?>
					<table class="widefat striped" id="azin-report-history-table">
						<thead><tr><th>زمان</th><th>اقدام</th><th>از وضعیت</th><th>به وضعیت</th><th>انجام‌دهنده</th><th>یادداشت</th></tr></thead>
						<tbody>
						<?php
						$status_labels = self::status_labels();
						foreach ( $events as $ev ) :
							$ev_arr = self::event_to_array( $ev, true );
							$from_l = isset( $status_labels[ $ev_arr['from_status'] ] ) ? $status_labels[ $ev_arr['from_status'] ] : $ev_arr['from_status'];
							$to_l   = isset( $status_labels[ $ev_arr['to_status'] ] ) ? $status_labels[ $ev_arr['to_status'] ] : $ev_arr['to_status'];
							$who    = 'admin' === $ev_arr['actor_type'] ? 'مدیر #' : ( 'user' === $ev_arr['actor_type'] ? 'کاربر #' : 'سیستم #' );
							?>
							<tr>
								<td dir="ltr"><?php echo esc_html( $ev_arr['created_at'] ); ?></td>
								<td><?php echo esc_html( self::action_label( $ev_arr['action'] ) ); ?></td>
								<td><?php echo esc_html( '' !== $from_l ? $from_l : '—' ); ?></td>
								<td><?php echo esc_html( '' !== $to_l ? $to_l : '—' ); ?></td>
								<td><?php echo esc_html( $who . $ev_arr['actor_id'] ); ?></td>
								<td><?php echo esc_html( (string) $ev_arr['note'] ); ?></td>
							</tr>
						<?php endforeach; ?>
						</tbody>
					</table>
				<?php endif; ?>
			</div>

			<h4>انتقال به آزمایشگاه ارزیابی AI</h4>
			<div style="background:#fff;border:1px solid #dcdcde;padding:12px">
				<?php if ( $imported ) : ?>
					<p>این گزارش قبلاً به آزمایشگاه منتقل شده است: <a href="<?php echo esc_url( add_query_arg( array( 'page' => Azin_Admin::PAGE_SLUG, 'azin_lab_sample' => (int) $imported->id ), admin_url( 'options-general.php' ) ) . '#azin-lab' ); ?>">نمونهٔ آزمایشگاه #<?php echo esc_html( (string) (int) $imported->id ); ?></a></p>
				<?php elseif ( is_wp_error( $gate ) ) : ?>
					<p>انتقال فعلاً ممکن نیست: <strong><?php echo esc_html( $gate->get_error_message() ); ?></strong></p>
					<p class="description">شرط‌ها: رضایت صریح کاربر برای استفاده در دیتاست + وضعیت «حل‌شده». رضایت فقط توسط خود کاربر هنگام ثبت گزارش اعلام می‌شود و مدیر نمی‌تواند آن را به‌جای کاربر فعال کند.</p>
				<?php else : ?>
					<p>این گزارش واجد شرایط انتقال است (رضایت کاربر ثبت شده و وضعیت حل‌شده است). با انتقال، تصویر اصلی و خروجی اشتباه OCR در یک نمونهٔ آزمایشگاهی حفظ می‌شوند؛ split نمونه «unassigned» خواهد بود و تا پیش از تأیید بازبین/تعیین Ground Truth قابل استفاده به‌عنوان Train نیست.</p>
					<form method="post" action="<?php echo esc_url( $admin_post ); ?>">
						<input type="hidden" name="action" value="azin_report_consent_dataset" />
						<input type="hidden" name="report_id" value="<?php echo esc_attr( (string) (int) $row->id ); ?>" />
						<?php wp_nonce_field( 'azin_report_consent_dataset_' . (int) $row->id ); ?>
						<button type="submit" class="button button-secondary">انتقال به آزمایشگاه (ساخت نمونه)</button>
					</form>
				<?php endif; ?>
			</div>
		</div>
		<?php
	}
}
