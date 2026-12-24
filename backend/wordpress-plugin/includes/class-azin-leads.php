<?php
/**
 * Lead capture — «دریافت لیست قیمت و مشاوره».
 *
 * `POST /contact-requests` stores a request for the sales team. No outbound
 * SMS/WhatsApp/Bale message is sent in v1.1; leads are relayed through the
 * WordPress admin panel.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Contact/lead service.
 */
class Azin_Leads {

	const CHANNELS = array( 'sms', 'whatsapp', 'bale' );
	const STATUSES = array( 'pending', 'contacted', 'sent', 'failed', 'cancelled' );
	const MOBILE_LIMIT = 3;
	const MOBILE_WINDOW = 600;
	const IP_LIMIT = 10;
	const IP_WINDOW = 3600;
	const NOTE_MAX = 2000;

	/**
	 * Register lead routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/contact-requests',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_create' ),
				'permission_callback' => '__return_true',
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/admin/contact-requests/(?P<id>\d+)',
			array(
				'methods'             => 'DELETE',
				'callback'            => array( __CLASS__, 'rest_admin_delete' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
	}

	/**
	 * Table name.
	 *
	 * @return string
	 */
	public static function table() {
		return Azin_DB::table( 'contact_requests' );
	}

	/**
	 * Translate a channel/status key for admin UI.
	 *
	 * @param string $channel Channel key.
	 * @return string
	 */
	public static function channel_label( $channel ) {
		$labels = array(
			'sms'      => 'پیامک',
			'whatsapp' => 'واتساپ',
			'bale'     => 'بله',
		);
		return isset( $labels[ $channel ] ) ? $labels[ $channel ] : (string) $channel;
	}

	/**
	 * Translate a status key for admin UI.
	 *
	 * @param string $status Status key.
	 * @return string
	 */
	public static function status_label( $status ) {
		$labels = array(
			'pending'   => 'در انتظار',
			'contacted' => 'تماس گرفته شد',
			'sent'      => 'ارسال شد',
			'failed'    => 'ناموفق',
			'cancelled' => 'لغو شده',
		);
		return isset( $labels[ $status ] ) ? $labels[ $status ] : (string) $status;
	}

	/**
	 * POST /contact-requests (public; optional app token).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_create( $request ) {
		global $wpdb;
		$params = Azin_Util::json_params( $request );

		// Optional app user: valid token => user_id; guest/invalid => null.
		$auth    = Azin_Auth::authenticate( $request );
		$user_id = $auth ? (int) $auth['user_id'] : null;

		$mobile = Azin_Util::normalize_mobile( array_key_exists( 'mobile', $params ) ? $params['mobile'] : '' );
		if ( '' === $mobile ) {
			return Azin_Rest::error( 'azin_invalid_input', 'شماره موبایل نامعتبر است. لطفاً شماره را به شکل ۰۹۱۲۱۲۳۴۵۶۷ وارد کنید.', 400 );
		}

		$channel_raw = array_key_exists( 'channel', $params ) ? $params['channel'] : '';
		if ( ! is_scalar( $channel_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'روش ارتباط انتخاب‌شده نامعتبر است.', 400 );
		}
		$channel = strtolower( sanitize_key( (string) $channel_raw ) );
		if ( ! in_array( $channel, self::CHANNELS, true ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'روش ارتباط باید یکی از sms، whatsapp یا bale باشد.', 400 );
		}

		if ( ! array_key_exists( 'consent', $params ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'وضعیت رضایت به تماس الزامی است.', 400 );
		}
		$consent_raw = $params['consent'];
		if ( is_bool( $consent_raw ) ) {
			$consent = $consent_raw ? 1 : 0;
		} elseif ( is_int( $consent_raw ) && ( 0 === $consent_raw || 1 === $consent_raw ) ) {
			$consent = $consent_raw;
		} else {
			return Azin_Rest::error( 'azin_invalid_input', 'وضعیت رضایت به تماس باید boolean باشد.', 400 );
		}

		$name = '';
		if ( array_key_exists( 'name', $params ) && null !== $params['name'] && '' !== $params['name'] ) {
			if ( ! is_scalar( $params['name'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'نام وارد شده نامعتبر است.', 400 );
			}
			$name = Azin_Util::str_cut( sanitize_text_field( (string) $params['name'] ), 190 );
		}

		$brand = '';
		if ( array_key_exists( 'brand', $params ) && null !== $params['brand'] ) {
			if ( ! is_scalar( $params['brand'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'برند انتخاب‌شده نامعتبر است.', 400 );
			}
			$brand = Azin_Catalog::sanitize_slug( (string) $params['brand'] );
		}

		$brand_name = '';
		if ( array_key_exists( 'brand_name', $params ) && null !== $params['brand_name'] ) {
			if ( ! is_scalar( $params['brand_name'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'نام برند نامعتبر است.', 400 );
			}
			$brand_name = Azin_Util::str_cut( sanitize_text_field( (string) $params['brand_name'] ), 190 );
		}
		if ( '' === $brand_name && '' !== $brand ) {
			$known_name = Azin_Catalog::brand_name_by_slug( $brand );
			if ( '' !== $known_name ) {
				$brand_name = $known_name;
			}
		}

		$note = null;
		if ( array_key_exists( 'note', $params ) && null !== $params['note'] && '' !== $params['note'] ) {
			if ( ! is_scalar( $params['note'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'توضیحات درخواست نامعتبر است.', 400 );
			}
			$note_text = Azin_Util::str_cut( sanitize_textarea_field( trim( (string) $params['note'] ) ), self::NOTE_MAX );
			$note      = '' === $note_text ? null : $note_text;
		}

		// Rate limits: per mobile and per IP (fixed windows stored as transients).
		$ip         = Azin_Util::request_ip();
		$mobile_key = 'azin_rl_lead_m_' . md5( $mobile );
		$ip_key     = 'azin_rl_lead_ip_' . md5( $ip );
		$retry      = max(
			Azin_Util::rate_limit_retry( $mobile_key, self::MOBILE_LIMIT ),
			Azin_Util::rate_limit_retry( $ip_key, self::IP_LIMIT )
		);
		if ( $retry > 0 ) {
			return Azin_Rest::rate_limited_error( $retry );
		}
		Azin_Util::rate_limit_hit( $mobile_key, self::MOBILE_WINDOW );
		Azin_Util::rate_limit_hit( $ip_key, self::IP_WINDOW );

		$now      = Azin_Util::now_mysql();
		$inserted = $wpdb->insert(
			self::table(),
			array(
				'user_id'    => $user_id,
				'mobile'     => $mobile,
				'name'       => $name,
				'brand'      => $brand,
				'brand_name' => $brand_name,
				'channel'    => $channel,
				'note'       => $note,
				'consent'    => $consent,
				'status'     => 'pending',
				'ip_hash'    => Azin_Util::ip_hash( $ip ),
				'created_at' => $now,
				'updated_at' => $now,
			),
			array( '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%d', '%s', '%s', '%s', '%s' )
		);
		if ( ! $inserted ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور. لطفاً دوباره تلاش کنید.', 500 );
		}

		return new WP_REST_Response(
			array(
				'id'      => (int) $wpdb->insert_id,
				'status'  => 'pending',
				'message' => 'درخواست شما ثبت شد؛ کارشناسان ما پس از بررسی با شما ارتباط می‌گیرند.',
			),
			201
		);
	}

	/**
	 * DELETE /admin/contact-requests/{id} (admin-only helper; used for ops
	 * cleanup and not required by the mobile app).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_admin_delete( $request ) {
		$id  = absint( $request->get_param( 'id' ) );
		$row = self::get_lead( $id );
		if ( ! $row ) {
			return Azin_Rest::error( 'azin_lead_not_found', 'درخواست مورد نظر یافت نشد.', 404 );
		}
		$ok = self::delete_lead( $id );
		if ( ! $ok ) {
			return Azin_Rest::error( 'azin_server_error', 'حذف درخواست ناموفق بود.', 500 );
		}
		return new WP_REST_Response( array( 'success' => true ), 200 );
	}

	/* ---------------------------------------------------------------------
	 * Admin helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Fetch one lead row.
	 *
	 * @param int $id Lead ID.
	 * @return object|null
	 */
	public static function get_lead( $id ) {
		global $wpdb;
		$table = self::table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) );
	}

	/**
	 * Delete one lead row.
	 *
	 * @param int $id Lead ID.
	 * @return bool
	 */
	public static function delete_lead( $id ) {
		global $wpdb;
		return false !== $wpdb->delete( self::table(), array( 'id' => (int) $id ), array( '%d' ) );
	}

	/**
	 * Build WHERE clause/args for admin filters.
	 *
	 * @param array<string, string> $filters Filter values.
	 * @return array{0:string, 1:array<int, mixed>}
	 */
	protected static function build_where( $filters ) {
		global $wpdb;
		$where = array();
		$args  = array();

		$q = isset( $filters['q'] ) ? trim( (string) $filters['q'] ) : '';
		if ( '' !== $q ) {
			$like    = '%' . $wpdb->esc_like( $q ) . '%';
			$where[] = '(mobile LIKE %s OR name LIKE %s OR brand LIKE %s OR brand_name LIKE %s OR note LIKE %s)';
			array_push( $args, $like, $like, $like, $like, $like );
		}
		$brand = isset( $filters['brand'] ) ? Azin_Catalog::sanitize_slug( $filters['brand'] ) : '';
		if ( '' !== $brand ) {
			$where[] = 'brand = %s';
			$args[]  = $brand;
		}
		$channel = isset( $filters['channel'] ) ? sanitize_key( (string) $filters['channel'] ) : '';
		if ( in_array( $channel, self::CHANNELS, true ) ) {
			$where[] = 'channel = %s';
			$args[]  = $channel;
		}
		$status = isset( $filters['status'] ) ? sanitize_key( (string) $filters['status'] ) : '';
		if ( in_array( $status, self::STATUSES, true ) ) {
			$where[] = 'status = %s';
			$args[]  = $status;
		}
		return array( $where ? 'WHERE ' . implode( ' AND ', $where ) : '', $args );
	}

	/**
	 * Admin paginated rows.
	 *
	 * @param array<string, string> $filters Filters.
	 * @param int                   $limit   Page size.
	 * @param int                   $offset  Offset.
	 * @return array<int, object>
	 */
	public static function get_admin_rows( $filters, $limit = 20, $offset = 0 ) {
		global $wpdb;
		$table               = self::table();
		list( $where, $args ) = self::build_where( $filters );
		$sql                 = "SELECT * FROM {$table} {$where} ORDER BY created_at DESC, id DESC LIMIT %d OFFSET %d";
		$args[]              = max( 1, min( 500, (int) $limit ) );
		$args[]              = max( 0, (int) $offset );
		$rows                = $wpdb->get_results( $wpdb->prepare( $sql, ...$args ) );
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Count admin rows matching filters.
	 *
	 * @param array<string, string> $filters Filters.
	 * @return int
	 */
	public static function count_admin_rows( $filters ) {
		global $wpdb;
		$table               = self::table();
		list( $where, $args ) = self::build_where( $filters );
		$sql                 = "SELECT COUNT(*) FROM {$table} {$where}";
		return (int) ( $args ? $wpdb->get_var( $wpdb->prepare( $sql, ...$args ) ) : $wpdb->get_var( $sql ) );
	}

	/**
	 * All rows matching filters (CSV export).
	 *
	 * @param array<string, string> $filters Filters.
	 * @param int                   $limit   Safety cap.
	 * @return array<int, object>
	 */
	public static function get_export_rows( $filters, $limit = 10000 ) {
		global $wpdb;
		$table               = self::table();
		list( $where, $args ) = self::build_where( $filters );
		$sql                 = "SELECT * FROM {$table} {$where} ORDER BY created_at DESC, id DESC LIMIT %d";
		$args[]              = max( 1, (int) $limit );
		$rows                = $wpdb->get_results( $wpdb->prepare( $sql, ...$args ) );
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Update a lead's status/note from the admin panel.
	 *
	 * @param int    $id     Lead ID.
	 * @param string $status New status.
	 * @param string $note   New note.
	 * @return bool
	 */
	public static function update_lead( $id, $status, $note ) {
		global $wpdb;
		$id     = (int) $id;
		$status = sanitize_key( (string) $status );
		if ( $id <= 0 || ! in_array( $status, self::STATUSES, true ) ) {
			return false;
		}
		$row = self::get_lead( $id );
		if ( ! $row ) {
			return false;
		}
		$note_text = Azin_Util::str_cut( sanitize_textarea_field( trim( (string) $note ) ), self::NOTE_MAX );
		$updated   = $wpdb->update(
			self::table(),
			array(
				'status'     => $status,
				'note'       => '' === $note_text ? null : $note_text,
				'updated_at' => Azin_Util::now_mysql(),
			),
			array( 'id' => $id ),
			array( '%s', '%s', '%s' ),
			array( '%d' )
		);
		return false !== $updated;
	}

	/**
	 * Total number of leads.
	 *
	 * @return int
	 */
	public static function count_leads() {
		global $wpdb;
		$table = self::table();
		return (int) $wpdb->get_var( "SELECT COUNT(*) FROM {$table}" );
	}
}
