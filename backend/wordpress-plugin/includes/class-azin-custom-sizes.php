<?php
/**
 * Custom sizes (off-catalog customer sizes) — backend half of SIZE-5.
 *
 * A custom size preserves the customer's verbatim input and optional
 * mathematical equivalents, but is NEVER an official catalog product:
 * `is_official_catalog_product` stays false and `catalog_variant_id` stays null.
 * Only an admin review (`status = approved`, `reviewed_by` non-empty) can
 * consider promoting it into a reference table; the engine never auto-promotes.
 *
 * @package Azin_Proforma
 */
defined( 'ABSPATH' ) || exit;

class Azin_Custom_Sizes {

	const STATUSES = array( 'pending_review', 'approved', 'rejected' );
	const RATE_LIMIT  = 20;
	const RATE_WINDOW = 3600;

	public static function table() {
		return Azin_DB::custom_sizes_table();
	}

	public static function init_admin() {
		add_action( 'admin_post_azin_custom_size_update', array( __CLASS__, 'handle_admin_update' ) );
	}

	public static function register_routes() {
		$ns = AZIN_PROFORMA_REST_NS;

		register_rest_route(
			$ns,
			'/custom-sizes',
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
			'/custom-sizes/(?P<id>\\d+)',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_get' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/custom-sizes/(?P<id>\\d+)',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_admin_update' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/custom-sizes/(?P<id>\\d+)',
			array(
				'methods'             => 'PATCH',
				'callback'            => array( __CLASS__, 'rest_admin_update' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
	}

	public static function status_labels() {
		return array(
			'pending_review' => 'در انتظار بررسی',
			'approved'       => 'تأیید شده',
			'rejected'       => 'رد شده',
		);
	}

	protected static function err( $code, $message, $status = 400, $extra = array() ) {
		return new WP_Error( (string) $code, (string) $message, array_merge( array( 'status' => (int) $status ), is_array( $extra ) ? $extra : array() ) );
	}

	public static function validate_custom_size_input( $params ) {
		if ( ! is_array( $params ) ) {
			return self::err( 'azin_invalid_input', 'ورودی نامعتبر است.', 400 );
		}
		foreach ( array(
			'original_input' => 'متن اصلی سایز',
			'note'           => 'توضیح سایز سفارشی',
			'spec'           => 'مشخصات',
			'source_reference' => 'مرجع منبع',
			'unit'           => 'واحد',
			'normalized_key' => 'کلید نرمال‌شده',
			'parsed_kind'    => 'نوع تجزیه',
		) as $key => $label ) {
			if ( array_key_exists( $key, $params ) && null !== $params[ $key ] && ! is_scalar( $params[ $key ] ) ) {
				return self::err( 'azin_invalid_input', $label . ' نامعتبر است.', 400, array( 'field' => $key ) );
			}
		}
		$original = isset( $params['original_input'] ) ? trim( (string) $params['original_input'] ) : '';
		if ( '' === $original ) {
			return self::err( 'azin_invalid_input', 'متن اصلی سایز الزامی است.', 400, array( 'field' => 'original_input' ) );
		}
		if ( strlen( $original ) > 2000 ) {
			return self::err( 'azin_invalid_input', 'متن اصلی سایز بیش از حد مجاز است.', 400, array( 'field' => 'original_input' ) );
		}
		$note = isset( $params['note'] ) ? trim( (string) $params['note'] ) : '';
		if ( '' === $note ) {
			return self::err( 'azin_invalid_input', 'توضیح سایز سفارشی الزامی است.', 400, array( 'field' => 'note' ) );
		}
		if ( strlen( $note ) > 2000 ) {
			return self::err( 'azin_invalid_input', 'توضیح بیش از حد مجاز است.', 400, array( 'field' => 'note' ) );
		}
		$spec = isset( $params['spec'] ) ? trim( (string) $params['spec'] ) : '';
		if ( strlen( $spec ) > 500 ) {
			return self::err( 'azin_invalid_input', 'مشخصات بیش از حد مجاز است.', 400, array( 'field' => 'spec' ) );
		}
		$source = isset( $params['source_reference'] ) ? trim( (string) $params['source_reference'] ) : '';
		if ( strlen( $source ) > 500 ) {
			return self::err( 'azin_invalid_input', 'مرجع منبع بیش از حد مجاز است.', 400, array( 'field' => 'source_reference' ) );
		}
		$unit = isset( $params['unit'] ) ? trim( (string) $params['unit'] ) : '';
		if ( strlen( $unit ) > 32 ) {
			return self::err( 'azin_invalid_input', 'واحد بیش از حد مجاز است.', 400, array( 'field' => 'unit' ) );
		}
		$candidates = array();
		$candidates_json = null;
		if ( isset( $params['candidates'] ) && null !== $params['candidates'] ) {
			if ( ! is_array( $params['candidates'] ) ) {
				return self::err( 'azin_invalid_input', 'لیست کاندیدها نامعتبر است.', 400, array( 'field' => 'candidates' ) );
			}
			if ( count( $params['candidates'] ) > 50 ) {
				return self::err( 'azin_invalid_input', 'تعداد کاندیدها بیش از حد مجاز است (حداکثر ۵۰).', 400, array( 'field' => 'candidates' ) );
			}
			$candidates = array_values( $params['candidates'] );
			$candidates_json = wp_json_encode( $candidates );
			if ( ! is_string( $candidates_json ) || strlen( $candidates_json ) > 65536 ) {
				return self::err( 'azin_invalid_input', 'حجم لیست کاندیدها بیش از حد مجاز است.', 400, array( 'field' => 'candidates' ) );
			}
		}
		$selected = null;
		if ( array_key_exists( 'selected_candidate_index', $params ) && null !== $params['selected_candidate_index'] ) {
			if ( is_bool( $params['selected_candidate_index'] ) || ! is_scalar( $params['selected_candidate_index'] ) ) {
				return self::err( 'azin_invalid_input', 'اندیس کاندید انتخاب‌شده نامعتبر است.', 400, array( 'field' => 'selected_candidate_index' ) );
			}
			$selected = Azin_Util::to_nonneg_int( $params['selected_candidate_index'] );
			if ( null === $selected ) {
				return self::err( 'azin_invalid_input', 'اندیس کاندید انتخاب‌شده نامعتبر است.', 400, array( 'field' => 'selected_candidate_index' ) );
			}
			if ( $selected < 0 || ( ! empty( $candidates ) && $selected >= count( $candidates ) ) ) {
				return self::err( 'azin_invalid_input', 'اندیس کاندید انتخاب‌شده خارج از محدوده است.', 400, array( 'field' => 'selected_candidate_index' ) );
			}
		}
		$ambiguous = false;
		if ( array_key_exists( 'ambiguous', $params ) && null !== $params['ambiguous'] ) {
			$raw_ambiguous = $params['ambiguous'];
			if ( is_bool( $raw_ambiguous ) ) {
				$ambiguous = $raw_ambiguous;
			} elseif ( is_int( $raw_ambiguous ) && in_array( $raw_ambiguous, array( 0, 1 ), true ) ) {
				$ambiguous = ( 1 === $raw_ambiguous );
			} elseif ( is_string( $raw_ambiguous ) ) {
				$parsed_ambiguous = filter_var( $raw_ambiguous, FILTER_VALIDATE_BOOLEAN, FILTER_NULL_ON_FAILURE );
				if ( null === $parsed_ambiguous ) {
					return self::err( 'azin_invalid_input', 'مقدار ابهام‌دار باید boolean باشد.', 400, array( 'field' => 'ambiguous' ) );
				}
				$ambiguous = (bool) $parsed_ambiguous;
			} else {
				return self::err( 'azin_invalid_input', 'مقدار ابهام‌دار باید boolean باشد.', 400, array( 'field' => 'ambiguous' ) );
			}
		}
		if ( $ambiguous && null === $selected ) {
			return self::err( 'azin_invalid_input', 'ورودی ابهام‌دار است؛ یک کاندید را انتخاب کنید (بدون حدس خودکار).', 400, array( 'field' => 'selected_candidate_index' ) );
		}
		$value = self::nullable_positive( $params, 'value' );
		if ( is_wp_error( $value ) ) return $value;
		$mm = self::nullable_positive( $params, 'mm_equivalent' );
		if ( is_wp_error( $mm ) ) return $mm;
		$inch = self::nullable_positive( $params, 'inch_equivalent' );
		if ( is_wp_error( $inch ) ) return $inch;

		return array(
			'user_id'                 => 0,
			'original_input'          => Azin_Util::str_cut( $original, 2000 ),
			'normalized_key'          => Azin_Util::str_cut( isset( $params['normalized_key'] ) && is_scalar( $params['normalized_key'] ) ? sanitize_text_field( (string) $params['normalized_key'] ) : '', 191 ),
			'parsed_kind'             => Azin_Util::str_cut( isset( $params['parsed_kind'] ) && is_scalar( $params['parsed_kind'] ) ? sanitize_key( (string) $params['parsed_kind'] ) : '', 40 ),
			'candidates_json'         => $candidates_json,
			'selected_candidate_index'=> $selected,
			'ambiguous'               => $ambiguous ? 1 : 0,
			'unit'                    => Azin_Util::str_cut( $unit, 32 ),
			'value'                   => $value,
			'mm_equivalent'           => $mm,
			'inch_equivalent'         => $inch,
			'note'                    => Azin_Util::str_cut( $note, 2000 ),
			'spec'                    => Azin_Util::str_cut( $spec, 500 ),
			'source_reference'        => Azin_Util::str_cut( $source, 500 ),
			'status'                  => 'pending_review',
			'created_at'              => Azin_Util::now_mysql(),
			'updated_at'              => Azin_Util::now_mysql(),
		);
	}

	protected static function nullable_positive( $params, $key ) {
		if ( ! array_key_exists( $key, $params ) || null === $params[ $key ] || '' === $params[ $key ] ) {
			return null;
		}
		if ( ! is_numeric( $params[ $key ] ) ) {
			return self::err( 'azin_invalid_input', 'مقدار عددی نامعتبر است.', 400, array( 'field' => $key ) );
		}
		$v = (float) $params[ $key ];
		if ( ! is_finite( $v ) || $v <= 0 ) {
			return self::err( 'azin_invalid_input', 'مقدار باید عدد مثبت باشد.', 400, array( 'field' => $key ) );
		}
		return $v;
	}

	public static function create_custom_size( $params, $user_id ) {
		$clean = self::validate_custom_size_input( $params );
		if ( is_wp_error( $clean ) ) {
			return $clean;
		}
		global $wpdb;
		// validate_custom_size_input() returns user_id => 0 as a placeholder;
		// overwrite it with the authenticated owner (array_merge would keep 0).
		$clean['user_id'] = (int) $user_id;
		$formats = array( '%d', '%s', '%s', '%s', '%s', '%d', '%d', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s', '%s' );
		// Ensure format count matches data keys.
		$ok = $wpdb->insert( self::table(), $clean, $formats );
		if ( ! $ok ) {
			return self::err( 'azin_server_error', 'ثبت سایز سفارشی ناموفق بود.', 500 );
		}
		return self::get_custom_size( (int) $wpdb->insert_id );
	}

	public static function get_custom_size( $id ) {
		global $wpdb;
		$table = self::table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) ); // phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
	}

	/**
	 * Build the shared WHERE clause + prepare args for custom-size queries.
	 *
	 * @param array<string, mixed> $filters Filters (`user_id`, `status`).
	 * @return array{0:string,1:array<int,mixed>}
	 */
	protected static function build_where( $filters ) {
		$where  = array( '1=1' );
		$params = array();
		if ( ! empty( $filters['user_id'] ) ) {
			$where[]  = 'user_id = %d';
			$params[] = (int) $filters['user_id'];
		}
		if ( ! empty( $filters['status'] ) && in_array( $filters['status'], self::STATUSES, true ) ) {
			$where[]  = 'status = %s';
			$params[] = (string) $filters['status'];
		}
		return array( implode( ' AND ', $where ), $params );
	}

	public static function list_custom_sizes( $filters = array(), $limit = 50, $offset = 0 ) {
		global $wpdb;
		$table = self::table();
		list( $where_sql, $params ) = self::build_where( $filters );
		$sql = "SELECT * FROM {$table} WHERE {$where_sql} ORDER BY id DESC LIMIT %d OFFSET %d"; // phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		$params[] = max( 1, min( 200, (int) $limit ) );
		$params[] = max( 0, (int) $offset );
		$rows = $wpdb->get_results( $wpdb->prepare( $sql, $params ) ); // phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Count custom sizes matching filters (independent of list pagination).
	 *
	 * @param array<string, mixed> $filters Filters (`user_id`, `status`).
	 * @return int
	 */
	public static function count_custom_sizes( $filters = array() ) {
		global $wpdb;
		$table = self::table();
		list( $where_sql, $params ) = self::build_where( $filters );
		$sql = "SELECT COUNT(*) FROM {$table} WHERE {$where_sql}"; // phpcs:ignore WordPress.DB.PreparedSQL.InterpolatedNotPrepared
		if ( ! empty( $params ) ) {
			return (int) $wpdb->get_var( $wpdb->prepare( $sql, $params ) ); // phpcs:ignore WordPress.DB.PreparedSQL.NotPrepared
		}
		return (int) $wpdb->get_var( $sql ); // phpcs:ignore WordPress.DB.PreparedSQL.NotPrepared
	}

	public static function can_view( $row, $viewer_id, $is_admin ) {
		if ( $is_admin ) return true;
		return isset( $row->user_id ) && (int) $row->user_id === (int) $viewer_id && (int) $viewer_id > 0;
	}

	public static function validate_admin_update( $params ) {
		if ( ! is_array( $params ) ) {
			return self::err( 'azin_invalid_input', 'ورودی نامعتبر است.', 400 );
		}
		$out = array();
		if ( array_key_exists( 'status', $params ) ) {
			$status = sanitize_key( (string) $params['status'] );
			if ( ! in_array( $status, self::STATUSES, true ) ) {
				return self::err( 'azin_invalid_input', 'وضعیت نامعتبر است.', 400, array( 'field' => 'status' ) );
			}
			$out['status'] = $status;
		}
		if ( array_key_exists( 'review_note', $params ) ) {
			$note = trim( (string) $params['review_note'] );
			if ( strlen( $note ) > 2000 ) {
				return self::err( 'azin_invalid_input', 'یادداشت بررسی بیش از حد مجاز است.', 400, array( 'field' => 'review_note' ) );
			}
			$out['review_note'] = Azin_Util::str_cut( $note, 2000 );
		}
		if ( array_key_exists( 'admin_note', $params ) ) {
			$note = trim( (string) $params['admin_note'] );
			if ( strlen( $note ) > 5000 ) {
				return self::err( 'azin_invalid_input', 'یادداشت مدیر بیش از حد مجاز است.', 400, array( 'field' => 'admin_note' ) );
			}
			$out['admin_note'] = Azin_Util::str_cut( $note, 5000 );
		}
		if ( empty( $out ) ) {
			return self::err( 'azin_invalid_input', 'هیچ فیلدی برای به‌روزرسانی ارسال نشده است.', 400 );
		}
		return $out;
	}

	public static function admin_update_custom_size( $id, $params, $actor ) {
		global $wpdb;
		$row = self::get_custom_size( $id );
		if ( ! $row ) {
			return self::err( 'azin_custom_size_not_found', 'سایز سفارشی یافت نشد.', 404 );
		}
		$update = self::validate_admin_update( $params );
		if ( is_wp_error( $update ) ) {
			return $update;
		}
		$now = Azin_Util::now_mysql();
		if ( isset( $update['status'] ) ) {
			if ( in_array( $update['status'], array( 'approved', 'rejected' ), true ) ) {
				$update['reviewed_by'] = (int) $actor;
				$update['reviewed_at'] = $now;
			} else {
				$update['reviewed_by'] = 0;
				$update['reviewed_at'] = null;
			}
		}
		$update['updated_at'] = $now;
		$formats = array();
		foreach ( array_keys( $update ) as $key ) {
			if ( in_array( $key, array( 'reviewed_by' ), true ) ) {
				$formats[] = '%d';
			} else {
				$formats[] = '%s';
			}
		}
		$result = $wpdb->update( self::table(), $update, array( 'id' => (int) $id ), $formats, array( '%d' ) );
		if ( false === $result ) {
			return self::err( 'azin_server_error', 'به‌روزرسانی سایز سفارشی ناموفق بود.', 500 );
		}
		$fresh = self::get_custom_size( $id );
		return $fresh ? $fresh : self::err( 'azin_server_error', 'خواندن سایز پس از به‌روزرسانی ناموفق بود.', 500 );
	}

	public static function custom_size_to_array( $row, $detail = true ) {
		$candidates = array();
		if ( isset( $row->candidates_json ) && '' !== (string) $row->candidates_json ) {
			$decoded = json_decode( (string) $row->candidates_json, true );
			if ( is_array( $decoded ) ) $candidates = array_values( $decoded );
		}
		$data = array(
			'id'                      => isset( $row->id ) ? (int) $row->id : 0,
			'user_id'                 => isset( $row->user_id ) ? (int) $row->user_id : 0,
			'original_input'          => isset( $row->original_input ) ? (string) $row->original_input : '',
			'normalized_key'          => isset( $row->normalized_key ) ? (string) $row->normalized_key : '',
			'parsed_kind'             => isset( $row->parsed_kind ) ? (string) $row->parsed_kind : '',
			'candidates'              => $candidates,
			'selected_candidate_index'=> isset( $row->selected_candidate_index ) && null !== $row->selected_candidate_index ? (int) $row->selected_candidate_index : null,
			'ambiguous'               => ! empty( $row->ambiguous ),
			'unit'                    => isset( $row->unit ) ? (string) $row->unit : '',
			'value'                   => isset( $row->value ) && null !== $row->value ? (float) $row->value : null,
			'mm_equivalent'           => isset( $row->mm_equivalent ) && null !== $row->mm_equivalent ? (float) $row->mm_equivalent : null,
			'inch_equivalent'         => isset( $row->inch_equivalent ) && null !== $row->inch_equivalent ? (float) $row->inch_equivalent : null,
			'note'                    => isset( $row->note ) ? (string) $row->note : '',
			'spec'                    => isset( $row->spec ) ? (string) $row->spec : '',
			'source_reference'        => isset( $row->source_reference ) ? (string) $row->source_reference : '',
			'status'                  => isset( $row->status ) ? (string) $row->status : 'pending_review',
			'reviewed_by'             => isset( $row->reviewed_by ) ? (int) $row->reviewed_by : 0,
			'review_note'             => isset( $row->review_note ) ? (string) $row->review_note : '',
			'admin_note'              => isset( $row->admin_note ) ? (string) $row->admin_note : '',
			'is_official_catalog_product' => false,
			'catalog_variant_id'      => null,
			'created_at'              => isset( $row->created_at ) ? Azin_Util::iso_from_mysql( $row->created_at ) : '',
			'updated_at'              => isset( $row->updated_at ) ? Azin_Util::iso_from_mysql( $row->updated_at ) : '',
			'reviewed_at'             => ! empty( $row->reviewed_at ) ? Azin_Util::iso_from_mysql( $row->reviewed_at ) : null,
		);
		if ( $detail ) {
			$data['requires_admin_review'] = ( 'pending_review' === $data['status'] );
		}
		return $data;
	}

	public static function rest_create( $request ) {
		$user_id = (int) get_current_user_id();
		if ( $user_id <= 0 ) {
			return Azin_Rest::error( 'azin_unauthorized', 'برای ثبت سایز سفارشی باید وارد حساب کاربری خود شوید.', 401 );
		}
		$rl_key = 'azin_rl_custom_sizes_' . $user_id;
		$retry  = Azin_Util::rate_limit_retry( $rl_key, self::RATE_LIMIT );
		if ( $retry > 0 ) {
			return Azin_Rest::rate_limited_error( $retry );
		}
		$params = self::request_params( $request );
		$result = self::create_custom_size( $params, $user_id );
		if ( is_wp_error( $result ) ) {
			return $result;
		}
		Azin_Util::rate_limit_hit( $rl_key, self::RATE_WINDOW );
		$row = is_object( $result ) ? $result : self::get_custom_size( (int) $result );
		$data = self::custom_size_to_array( $row, true );
		if ( ! current_user_can( 'manage_options' ) ) {
			unset( $data['admin_note'], $data['reviewed_by'] );
		}
		return new WP_REST_Response( $data, 201 );
	}

	public static function rest_list( $request ) {
		$user_id  = (int) get_current_user_id();
		$is_admin = current_user_can( 'manage_options' );
		if ( $user_id <= 0 ) {
			return Azin_Rest::error( 'azin_unauthorized', 'ابتدا وارد شوید.', 401 );
		}
		$query = $request->get_query_params();
		if ( is_array( $query ) ) {
			$query = function_exists( 'wp_unslash' ) ? wp_unslash( $query ) : $query;
		}
		$filters = array();
		if ( ! $is_admin ) {
			$filters['user_id'] = $user_id;
		} elseif ( isset( $query['user_id'] ) && is_scalar( $query['user_id'] ) ) {
			$filters['user_id'] = absint( $query['user_id'] );
		}
		if ( isset( $query['status'] ) && is_scalar( $query['status'] ) ) {
			$filters['status'] = sanitize_key( (string) $query['status'] );
		}
		$limit  = isset( $query['per_page'] ) ? absint( $query['per_page'] ) : 50;
		$offset = isset( $query['offset'] ) ? absint( $query['offset'] ) : 0;
		$rows   = self::list_custom_sizes( $filters, $limit, $offset );
		$total  = self::count_custom_sizes( $filters );
		$items  = array();
		foreach ( $rows as $row ) {
			$item = self::custom_size_to_array( $row, true );
			if ( ! $is_admin ) {
				unset( $item['admin_note'], $item['reviewed_by'] );
			}
			$items[] = $item;
		}
		return new WP_REST_Response(
			array(
				'items' => $items,
				'total' => $total,
			),
			200
		);
	}

	public static function rest_get( $request ) {
		$id     = absint( $request->get_param( 'id' ) );
		$row    = self::get_custom_size( $id );
		$user_id = (int) get_current_user_id();
		$is_admin = current_user_can( 'manage_options' );
		if ( ! $row || ! self::can_view( $row, $user_id, $is_admin ) ) {
			return Azin_Rest::error( 'azin_custom_size_not_found', 'سایز سفارشی یافت نشد.', 404 );
		}
		$data = self::custom_size_to_array( $row, true );
		if ( ! $is_admin ) {
			unset( $data['admin_note'], $data['reviewed_by'] );
		}
		return new WP_REST_Response( $data, 200 );
	}

	public static function rest_admin_update( $request ) {
		$id     = absint( $request->get_param( 'id' ) );
		$params = self::request_params( $request );
		$result = self::admin_update_custom_size( $id, $params, (int) get_current_user_id() );
		if ( is_wp_error( $result ) ) {
			return $result;
		}
		return new WP_REST_Response( self::custom_size_to_array( $result, true ), 200 );
	}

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

	public static function handle_admin_update() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		$id = isset( $_POST['custom_size_id'] ) ? absint( wp_unslash( $_POST['custom_size_id'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		check_admin_referer( 'azin_custom_size_update_' . $id );
		$params = array();
		foreach ( array( 'status', 'review_note', 'admin_note' ) as $key ) {
			if ( isset( $_POST[ $key ] ) ) { // phpcs:ignore WordPress.Security.NonceVerification.Missing
				$params[ $key ] = wp_unslash( $_POST[ $key ] ); // phpcs:ignore WordPress.Security.NonceVerification.Missing, WordPress.Security.ValidatedSanitizedInput.InputNotSanitized
			}
		}
		$result = self::admin_update_custom_size( $id, $params, (int) get_current_user_id() );
		if ( is_wp_error( $result ) ) {
			Azin_Reports::redirect_with_flash( admin_url( 'options-general.php?page=' . Azin_Admin::PAGE_SLUG . '#azin-custom-sizes' ), 'error', $result->get_error_message() );
			return;
		}
		Azin_Reports::redirect_with_flash( admin_url( 'options-general.php?page=' . Azin_Admin::PAGE_SLUG . '#azin-custom-sizes' ), 'success', 'سایز سفارشی به‌روزرسانی شد.' );
	}

	public static function render_admin_section() {
		$status_filter = isset( $_GET['azin_custom_status'] ) ? sanitize_key( wp_unslash( $_GET['azin_custom_status'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		$rows = self::list_custom_sizes( '' !== $status_filter ? array( 'status' => $status_filter ) : array(), 100, 0 );
		?>
		<hr />
		<h2 id="azin-custom-sizes">سایزهای سفارشی (خارج از کاتالوگ)</h2>
		<p>سایزهای ثبت‌شده توسط کاربران که در هیچ لیست رسمی یافت نشدند. هیچ‌کدام محصول رسمی نیستند و بدون بررسی مدیر تأیید نمی‌شوند.</p>
		<form method="get" action="<?php echo esc_url( admin_url( 'options-general.php' ) . '#azin-custom-sizes' ); ?>" style="display:flex;gap:8px;align-items:flex-end;margin:12px 0">
			<input type="hidden" name="page" value="<?php echo esc_attr( Azin_Admin::PAGE_SLUG ); ?>" />
			<label>وضعیت
				<select name="azin_custom_status">
					<option value="">همه</option>
					<?php foreach ( self::status_labels() as $code => $label ) : ?>
						<option value="<?php echo esc_attr( $code ); ?>" <?php selected( $status_filter, $code ); ?>><?php echo esc_html( $label ); ?></option>
					<?php endforeach; ?>
				</select>
			</label>
			<button type="submit" class="button">فیلتر</button>
		</form>
		<?php if ( empty( $rows ) ) : ?>
			<p>سایز سفارشی‌ای با این فیلتر یافت نشد.</p>
		<?php else : ?>
			<div style="overflow-x:auto;max-width:100%">
				<table class="widefat striped" id="azin-custom-sizes-table" style="min-width:900px">
					<thead>
						<tr>
							<th scope="col">شناسه</th>
							<th scope="col">کاربر</th>
							<th scope="col">سایز اصلی</th>
							<th scope="col">وضعیت</th>
							<th scope="col">توضیح</th>
							<th scope="col">زمان ثبت</th>
							<th scope="col">بررسی</th>
						</tr>
					</thead>
					<tbody>
						<?php foreach ( $rows as $row ) : ?>
							<?php $arr = self::custom_size_to_array( $row, true ); ?>
							<tr>
								<td><?php echo esc_html( (string) $arr['id'] ); ?></td>
								<td><?php echo esc_html( (string) $arr['user_id'] ); ?></td>
								<td><code dir="ltr"><?php echo esc_html( $arr['original_input'] ); ?></code></td>
								<td><?php echo esc_html( isset( self::status_labels()[ $arr['status'] ] ) ? self::status_labels()[ $arr['status'] ] : $arr['status'] ); ?></td>
								<td style="max-width:260px"><?php echo esc_html( Azin_Util::str_cut( $arr['note'], 140 ) ); ?></td>
								<td dir="ltr"><?php echo esc_html( $arr['created_at'] ); ?></td>
								<td>
									<form method="post" action="<?php echo esc_url( admin_url( 'admin-post.php' ) ); ?>" style="display:flex;flex-direction:column;gap:4px;min-width:220px">
										<input type="hidden" name="action" value="azin_custom_size_update" />
										<input type="hidden" name="custom_size_id" value="<?php echo esc_attr( (string) $arr['id'] ); ?>" />
										<?php wp_nonce_field( 'azin_custom_size_update_' . (int) $arr['id'] ); ?>
										<select name="status">
											<?php foreach ( self::status_labels() as $code => $label ) : ?>
												<option value="<?php echo esc_attr( $code ); ?>" <?php selected( $arr['status'], $code ); ?>><?php echo esc_html( $label ); ?></option>
											<?php endforeach; ?>
										</select>
										<textarea name="review_note" rows="2" placeholder="یادداشت بررسی" style="width:100%"><?php echo esc_textarea( (string) $arr['review_note'] ); ?></textarea>
										<textarea name="admin_note" rows="2" placeholder="یادداشت مدیر (داخلی)" style="width:100%"><?php echo esc_textarea( (string) $arr['admin_note'] ); ?></textarea>
										<button type="submit" class="button button-secondary">ذخیره</button>
									</form>
								</td>
							</tr>
						<?php endforeach; ?>
					</tbody>
				</table>
			</div>
		<?php endif; ?>
		<?php
	}
}
