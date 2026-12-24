<?php
/**
 * Orders (one per issued invoice revision), status history and public invoice
 * verification (QR token).
 *
 * `POST /invoices/{id}/order` creates a pending order for a current, issued
 * invoice (owner or admin); repeating it returns the same order with
 * `created:false`. Status changes are admin-only, append-only history rows and
 * allowed transitions only.
 *
 * Verification tokens are computed on read: HMAC-SHA256("<id>|<number>",
 * get_option('azin_verify_secret')). The secret is generated lazily with
 * random_bytes(32) and never returned by any endpoint. Tokens are never stored
 * in invoice meta_json; public verification exposes only minimal document data.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Orders + verify service.
 */
class Azin_Orders {

	const STATUS_PENDING    = 'pending';
	const STATUS_CONFIRMED  = 'confirmed';
	const STATUS_PROCESSING = 'processing';
	const STATUS_SHIPPED    = 'shipped';
	const STATUS_DELIVERED  = 'delivered';
	const STATUS_COMPLETED  = 'completed';
	const STATUS_CANCELLED  = 'cancelled';

	const VERIFY_OPTION      = 'azin_verify_secret';
	const VERIFY_IP_LIMIT    = 120;
	const VERIFY_IP_WINDOW   = 600;

	/**
	 * Allowed order statuses in display order.
	 *
	 * @return array<int,string>
	 */
	public static function statuses() {
		return array(
			self::STATUS_PENDING,
			self::STATUS_CONFIRMED,
			self::STATUS_PROCESSING,
			self::STATUS_SHIPPED,
			self::STATUS_DELIVERED,
			self::STATUS_COMPLETED,
			self::STATUS_CANCELLED,
		);
	}

	/**
	 * Allowed status transitions (from => list of allowed next statuses).
	 *
	 * @return array<string, array<int,string>>
	 */
	public static function transitions() {
		return array(
			self::STATUS_PENDING    => array( self::STATUS_CONFIRMED, self::STATUS_CANCELLED ),
			self::STATUS_CONFIRMED  => array( self::STATUS_PROCESSING, self::STATUS_CANCELLED ),
			self::STATUS_PROCESSING => array( self::STATUS_SHIPPED, self::STATUS_CANCELLED ),
			self::STATUS_SHIPPED    => array( self::STATUS_DELIVERED ),
			self::STATUS_DELIVERED  => array( self::STATUS_COMPLETED ),
			self::STATUS_COMPLETED  => array(),
			self::STATUS_CANCELLED  => array(),
		);
	}

	/**
	 * Persian labels for admin/UI use.
	 *
	 * @return array<string,string>
	 */
	public static function status_labels() {
		return array(
			self::STATUS_PENDING    => 'در انتظار تأیید',
			self::STATUS_CONFIRMED  => 'تأییدشده',
			self::STATUS_PROCESSING => 'در حال پردازش',
			self::STATUS_SHIPPED    => 'ارسال‌شده',
			self::STATUS_DELIVERED  => 'تحویل‌شده',
			self::STATUS_COMPLETED  => 'تکمیل‌شده',
			self::STATUS_CANCELLED  => 'لغوشده',
		);
	}

	/**
	 * Register order + verify routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		$ns = AZIN_PROFORMA_REST_NS;
		register_rest_route(
			$ns,
			'/invoices/(?P<id>\d+)/order',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_create_order' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			$ns,
			'/orders',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_list' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			$ns,
			'/orders/(?P<id>\d+)',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_get' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			$ns,
			'/admin/orders/(?P<id>\d+)/status',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_admin_status' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			$ns,
			'/verify/invoice/(?P<id>\d+)',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_verify_invoice' ),
				'permission_callback' => '__return_true',
			)
		);
	}

	/* ---------------------------------------------------------------------
	 * Verify secret / tokens
	 * ------------------------------------------------------------------ */

	/**
	 * Read (or lazily create) the HMAC secret used for verify tokens.
	 *
	 * The option is not autoloaded and is never exposed by any endpoint.
	 *
	 * @return string
	 */
	public static function verify_secret() {
		$secret = get_option( self::VERIFY_OPTION, '' );
		if ( is_string( $secret ) && strlen( $secret ) >= 32 ) {
			return $secret;
		}
		try {
			$generated = bin2hex( random_bytes( 32 ) );
		} catch ( Throwable $e ) {
			$generated = hash( 'sha256', wp_salt( 'auth' ) . '|' . (string) time() . '|' . wp_generate_password( 32, true, true ) );
		}
		if ( function_exists( 'add_option' ) ) {
			add_option( self::VERIFY_OPTION, $generated, '', 'no' );
		}
		$secret = get_option( self::VERIFY_OPTION, '' );
		if ( ! is_string( $secret ) || strlen( $secret ) < 32 ) {
			update_option( self::VERIFY_OPTION, $generated, false );
			$secret = $generated;
		}
		return (string) $secret;
	}

	/**
	 * Compute the verify token for an invoice row: HMAC-SHA256("<id>|<number>").
	 *
	 * @param object $row Invoice row.
	 * @return string 64-char hex.
	 */
	public static function token_for_invoice( $row ) {
		$message = (int) $row->id . '|' . (string) $row->number;
		return hash_hmac( 'sha256', $message, self::verify_secret() );
	}

	/**
	 * Public verification URL (base + token query) for an invoice row.
	 *
	 * @param object $row Invoice row.
	 * @return string
	 */
	public static function verify_url_for_invoice( $row ) {
		return add_query_arg(
			array( 'token' => self::token_for_invoice( $row ) ),
			rest_url( AZIN_PROFORMA_REST_NS . '/verify/invoice/' . (int) $row->id )
		);
	}

	/**
	 * Attach computed `verify_url` / `verify_token` to a read response's meta.
	 *
	 * Only current, issued invoices get verification fields. Never persisted.
	 *
	 * @param mixed  $meta Decoded meta (object/array/null).
	 * @param object $row  Invoice row.
	 * @return object
	 */
	public static function attach_verify_fields( $meta, $row ) {
		$obj = is_object( $meta ) ? clone $meta : (object) ( is_array( $meta ) ? $meta : array() );
		$issued = isset( $row->status ) && 'issued' === (string) $row->status;
		$current = ! isset( $row->is_current ) || 1 === (int) $row->is_current;
		if ( $issued && $current ) {
			$obj->verify_url   = self::verify_url_for_invoice( $row );
			$obj->verify_token = self::token_for_invoice( $row );
		}
		return $obj;
	}

	/* ---------------------------------------------------------------------
	 * Data helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Fetch an order row.
	 *
	 * @param int $id Order id.
	 * @return object|null
	 */
	protected static function find_order( $id ) {
		global $wpdb;
		$table = Azin_DB::orders_table();
		$row   = $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) );
		return is_object( $row ) ? $row : null;
	}

	/**
	 * Existing order for an invoice revision, if any.
	 *
	 * @param int $invoice_id Invoice id.
	 * @return object|null
	 */
	protected static function find_order_by_invoice( $invoice_id ) {
		global $wpdb;
		$table = Azin_DB::orders_table();
		$row   = $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE invoice_id = %d", (int) $invoice_id ) );
		return is_object( $row ) ? $row : null;
	}

	/**
	 * History rows for an order (oldest first).
	 *
	 * @param int $order_id Order id.
	 * @return array<int,array<string,mixed>>
	 */
	protected static function history_for( $order_id ) {
		global $wpdb;
		$table = Azin_DB::order_history_table();
		$rows  = $wpdb->get_results( $wpdb->prepare( "SELECT * FROM {$table} WHERE order_id = %d ORDER BY id ASC", (int) $order_id ) );
		$out   = array();
		if ( is_array( $rows ) ) {
			foreach ( $rows as $r ) {
				$out[] = array(
					'id'         => (int) $r->id,
					'from'       => (string) $r->from_status,
					'to'         => (string) $r->to_status,
					'actor_type' => (string) $r->actor_type,
					'actor_id'   => (int) $r->actor_id,
					'note'       => (string) ( isset( $r->note ) ? $r->note : '' ),
					'created_at' => Azin_Util::iso_from_mysql( (string) $r->created_at ),
				);
			}
		}
		return $out;
	}

	/**
	 * Format an order row for API responses.
	 *
	 * @param object $row          Order row.
	 * @param bool   $with_history Include status history.
	 * @return array<string,mixed>
	 */
	public static function format_order( $row, $with_history = false ) {
		$out = array(
			'id'               => (int) $row->id,
			'order_no'         => isset( $row->order_no ) && null !== $row->order_no ? (string) $row->order_no : '',
			'invoice_id'       => (int) $row->invoice_id,
			'invoice_number'   => isset( $row->invoice_number ) ? (string) $row->invoice_number : '',
			'invoice_revision' => isset( $row->invoice_revision ) ? (int) $row->invoice_revision : 1,
			'root_invoice_id'  => isset( $row->root_invoice_id ) ? (int) $row->root_invoice_id : 0,
			'user_id'          => (int) $row->user_id,
			'brand_id'         => isset( $row->brand_id ) ? (string) $row->brand_id : '',
			'brand_name'       => isset( $row->brand_name ) ? (string) $row->brand_name : '',
			'status'           => (string) $row->status,
			'total'            => (int) $row->total,
			'currency'         => (string) $row->currency,
			'note'             => isset( $row->order_note ) ? (string) $row->order_note : '',
			'created_by'       => isset( $row->created_by ) ? (int) $row->created_by : 0,
			'created_at'       => Azin_Util::iso_from_mysql( (string) $row->created_at ),
			'updated_at'       => Azin_Util::iso_from_mysql( (string) $row->updated_at ),
		);
		if ( $with_history ) {
			$out['history'] = self::history_for( (int) $row->id );
		}
		return $out;
	}

	/**
	 * Automatic order number `ORD-YYYYMMDD-NNNN`.
	 *
	 * @param int    $id         Order id.
	 * @param string $created_at Created at (UTC MySQL).
	 * @return string
	 */
	protected static function auto_order_no( $id, $created_at ) {
		$timestamp = strtotime( (string) $created_at . ' UTC' );
		if ( false === $timestamp ) {
			$timestamp = time();
		}
		return 'ORD-' . gmdate( 'Ymd', $timestamp ) . '-' . str_pad( (string) (int) $id, 4, '0', STR_PAD_LEFT );
	}

	/**
	 * Whether the current user may access an order: admins or the order's owner.
	 *
	 * @param object $order Order row.
	 * @return bool
	 */
	protected static function can_access( $order ) {
		return current_user_can( 'manage_options' ) || ( (int) $order->user_id === get_current_user_id() );
	}

	/* ---------------------------------------------------------------------
	 * REST handlers: orders
	 * ------------------------------------------------------------------ */

	/**
	 * POST /invoices/{id}/order.
	 *
	 * Owner or admin. Only a current, issued invoice can become an order.
	 * Existing order for the same invoice revision → 200 {created:false}.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_create_order( $request ) {
		global $wpdb;
		$invoice_id = absint( $request->get_param( 'id' ) );
		$invoice    = Azin_Invoices::find_row( $invoice_id );
		if ( ! $invoice || ! Azin_Invoices::can_access( $invoice ) ) {
			return Azin_Rest::error( 'azin_invoice_not_found', 'پیش‌فاکتور مورد نظر یافت نشد.', 404 );
		}
		// Idempotent: same invoice revision → same order.
		$existing = self::find_order_by_invoice( $invoice_id );
		if ( $existing ) {
			return new WP_REST_Response(
				array(
					'created' => false,
					'order'   => self::format_order( $existing, true ),
				),
				200
			);
		}
		if ( isset( $invoice->is_current ) && 1 !== (int) $invoice->is_current ) {
			return Azin_Rest::error( 'azin_invoice_superseded', 'فقط نسخهٔ جاری پیش‌فاکتور می‌تواند سفارش شود.', 409 );
		}
		if ( 'issued' !== (string) $invoice->status || empty( $invoice->issued_at ) ) {
			return Azin_Rest::error( 'azin_order_invoice_not_issued', 'ثبت سفارش فقط برای پیش‌فاکتور صادرشده (issued) امکان‌پذیر است.', 409 );
		}

		$params = Azin_Util::json_params( $request );
		$note   = '';
		if ( isset( $params['note'] ) && is_scalar( $params['note'] ) ) {
			$note = Azin_Util::str_cut( sanitize_textarea_field( trim( (string) $params['note'] ) ), 1000 );
		}

		$now     = Azin_Util::now_mysql();
		$user_id = (int) get_current_user_id();
		$actor   = current_user_can( 'manage_options' ) ? 'admin' : 'user';
		$orders  = Azin_DB::orders_table();
		$history = Azin_DB::order_history_table();

		$wpdb->query( 'START TRANSACTION' );
		$inserted = $wpdb->insert(
			$orders,
			array(
				'invoice_id'       => (int) $invoice->id,
				'invoice_number'   => (string) $invoice->number,
				'invoice_revision' => isset( $invoice->revision ) ? (int) $invoice->revision : 1,
				'root_invoice_id'  => isset( $invoice->root_invoice_id ) ? (int) $invoice->root_invoice_id : (int) $invoice->id,
				'user_id'          => (int) $invoice->user_id,
				'brand_id'         => isset( $invoice->brand_id ) ? (string) $invoice->brand_id : '',
				'brand_name'       => isset( $invoice->brand_name ) ? (string) $invoice->brand_name : '',
				'status'           => self::STATUS_PENDING,
				'total'            => (int) $invoice->total,
				'currency'         => (string) $invoice->currency,
				'order_note'       => $note,
				'created_by'       => $user_id,
				'created_at'       => $now,
				'updated_at'       => $now,
			),
			array( '%d', '%s', '%d', '%d', '%d', '%s', '%s', '%s', '%d', '%s', '%s', '%d', '%s', '%s' )
		);
		if ( ! $inserted ) {
			$wpdb->query( 'ROLLBACK' );
			// Concurrent duplicate: the UNIQUE(invoice_id) key let one request win.
			$race = self::find_order_by_invoice( $invoice_id );
			if ( $race ) {
				return new WP_REST_Response(
					array(
						'created' => false,
						'order'   => self::format_order( $race, true ),
					),
					200
				);
			}
			return Azin_Rest::error( 'azin_server_error', 'ثبت سفارش ناموفق بود؛ دوباره تلاش کنید.', 500 );
		}
		$order_id = (int) $wpdb->insert_id;

		$hist_ok = $wpdb->insert(
			$history,
			array(
				'order_id'    => $order_id,
				'from_status' => '',
				'to_status'   => self::STATUS_PENDING,
				'actor_type'  => $actor,
				'actor_id'    => $user_id,
				'note'        => $note,
				'created_at'  => $now,
			),
			array( '%d', '%s', '%s', '%s', '%d', '%s', '%s' )
		);
		$no_ok = $wpdb->update(
			$orders,
			array( 'order_no' => self::auto_order_no( $order_id, $now ) ),
			array( 'id' => $order_id ),
			array( '%s' ),
			array( '%d' )
		);
		if ( ! $hist_ok || false === $no_ok ) {
			$wpdb->query( 'ROLLBACK' );
			return Azin_Rest::error( 'azin_server_error', 'ثبت سفارش ناموفق بود؛ دوباره تلاش کنید.', 500 );
		}
		$wpdb->query( 'COMMIT' );

		$row = self::find_order( $order_id );
		if ( ! $row ) {
			return Azin_Rest::error( 'azin_server_error', 'ثبت سفارش ناموفق بود؛ دوباره تلاش کنید.', 500 );
		}
		$response = new WP_REST_Response(
			array(
				'created' => true,
				'order'   => self::format_order( $row, true ),
			),
			201
		);
		$response->header( 'Location', rest_url( AZIN_PROFORMA_REST_NS . '/orders/' . $order_id ) );
		return $response;
	}

	/**
	 * GET /orders (own; admins see all).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_list( $request ) {
		global $wpdb;
		$table = Azin_DB::orders_table();

		$page_raw = $request->get_param( 'page' );
		$page     = is_scalar( $page_raw ) ? (int) $page_raw : 1;
		if ( $page < 1 ) {
			$page = 1;
		}
		$per_raw  = $request->get_param( 'per_page' );
		$per_page = is_scalar( $per_raw ) ? (int) $per_raw : 20;
		if ( $per_page < 1 ) {
			$per_page = 20;
		}
		if ( $per_page > 100 ) {
			$per_page = 100;
		}
		$status = '';
		$raw_status = $request->get_param( 'status' );
		if ( null !== $raw_status && '' !== $raw_status ) {
			if ( ! is_scalar( $raw_status ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'وضعیت انتخابی نامعتبر است.', 400 );
			}
			$status = strtolower( sanitize_key( (string) $raw_status ) );
			if ( ! in_array( $status, self::statuses(), true ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'وضعیت انتخابی نامعتبر است.', 400 );
			}
		}

		$where = array();
		$args  = array();
		if ( ! current_user_can( 'manage_options' ) ) {
			$where[] = 'user_id = %d';
			$args[]  = get_current_user_id();
		}
		if ( '' !== $status ) {
			$where[] = 'status = %s';
			$args[]  = $status;
		}
		$where_sql = $where ? 'WHERE ' . implode( ' AND ', $where ) : '';
		$count_sql = "SELECT COUNT(*) FROM {$table} {$where_sql}";
		$total     = (int) ( $args ? $wpdb->get_var( $wpdb->prepare( $count_sql, ...$args ) ) : $wpdb->get_var( $count_sql ) );
		$offset    = ( $page - 1 ) * $per_page;
		$list_sql  = "SELECT * FROM {$table} {$where_sql} ORDER BY created_at DESC, id DESC LIMIT %d OFFSET %d";
		$rows      = $wpdb->get_results( $wpdb->prepare( $list_sql, ...array_merge( $args, array( $per_page, $offset ) ) ) );
		$items     = array();
		if ( is_array( $rows ) ) {
			foreach ( $rows as $row ) {
				$items[] = self::format_order( $row, false );
			}
		}
		return new WP_REST_Response(
			array(
				'items'    => $items,
				'total'    => $total,
				'page'     => $page,
				'per_page' => $per_page,
			),
			200
		);
	}

	/**
	 * GET /orders/{id} — owner or admin; includes append-only history.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_get( $request ) {
		$order = self::find_order( absint( $request->get_param( 'id' ) ) );
		if ( ! $order || ! self::can_access( $order ) ) {
			return Azin_Rest::error( 'azin_order_not_found', 'سفارش مورد نظر یافت نشد.', 404 );
		}
		return new WP_REST_Response( self::format_order( $order, true ), 200 );
	}

	/**
	 * POST /admin/orders/{id}/status {status,note}.
	 *
	 * Admin only; validates the transition matrix, updates atomically and
	 * appends a history row in the same transaction.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_admin_status( $request ) {
		global $wpdb;
		$id    = absint( $request->get_param( 'id' ) );
		$order = self::find_order( $id );
		if ( ! $order ) {
			return Azin_Rest::error( 'azin_order_not_found', 'سفارش مورد نظر یافت نشد.', 404 );
		}
		$params = Azin_Util::json_params( $request );
		$to_raw = isset( $params['status'] ) ? $params['status'] : '';
		if ( ! is_scalar( $to_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'وضعیت سفارش نامعتبر است.', 400 );
		}
		$to = strtolower( sanitize_key( (string) $to_raw ) );
		if ( ! in_array( $to, self::statuses(), true ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'وضعیت سفارش باید یکی از وضعیت‌های مجاز باشد.', 400 );
		}
		$note = '';
		if ( isset( $params['note'] ) && is_scalar( $params['note'] ) ) {
			$note = Azin_Util::str_cut( sanitize_textarea_field( trim( (string) $params['note'] ) ), 1000 );
		}
		$from    = (string) $order->status;
		$allowed = self::transitions();
		$next    = isset( $allowed[ $from ] ) ? $allowed[ $from ] : array();
		if ( ! in_array( $to, $next, true ) ) {
			return Azin_Rest::error(
				'azin_order_invalid_transition',
				'تغییر وضعیت از «' . $from . '» به «' . $to . '» مجاز نیست.',
				409,
				array( 'from' => $from, 'to' => $to, 'allowed' => $next )
			);
		}

		$orders  = Azin_DB::orders_table();
		$history = Azin_DB::order_history_table();
		$now     = Azin_Util::now_mysql();
		$user_id = (int) get_current_user_id();

		$wpdb->query( 'START TRANSACTION' );
		$updated = $wpdb->query(
			$wpdb->prepare(
				"UPDATE {$orders} SET status = %s, updated_at = %s WHERE id = %d AND status = %s",
				$to,
				$now,
				$id,
				$from
			)
		);
		if ( 1 !== (int) $updated ) {
			$wpdb->query( 'ROLLBACK' );
			return Azin_Rest::error( 'azin_order_status_conflict', 'وضعیت سفارش هم‌زمان تغییر کرد؛ دوباره بخوانید و تلاش کنید.', 409 );
		}
		$inserted = $wpdb->insert(
			$history,
			array(
				'order_id'    => $id,
				'from_status' => $from,
				'to_status'   => $to,
				'actor_type'  => 'admin',
				'actor_id'    => $user_id,
				'note'        => $note,
				'created_at'  => $now,
			),
			array( '%d', '%s', '%s', '%s', '%d', '%s', '%s' )
		);
		if ( ! $inserted ) {
			$wpdb->query( 'ROLLBACK' );
			return Azin_Rest::error( 'azin_server_error', 'ثبت تغییر وضعیت ناموفق بود؛ دوباره تلاش کنید.', 500 );
		}
		$wpdb->query( 'COMMIT' );

		$fresh = self::find_order( $id );
		if ( ! $fresh ) {
			return Azin_Rest::error( 'azin_order_not_found', 'سفارش مورد نظر یافت نشد.', 404 );
		}
		return new WP_REST_Response( self::format_order( $fresh, true ), 200 );
	}

	/* ---------------------------------------------------------------------
	 * Public verification (QR target)
	 * ------------------------------------------------------------------ */

	/**
	 * GET /verify/invoice/{id}?token= — public, IP rate-limited.
	 *
	 * Returns only: id, number, revision, is_current, issued_at, total,
	 * currency, status, brand_name, order_status. Never customer data or items.
	 * A missing/bad token, unknown invoice, draft or non-issued document all get
	 * the same 404 so existence cannot be probed.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_verify_invoice( $request ) {
		global $wpdb;
		$ip  = Azin_Util::request_ip();
		$key = 'azin_rl_verify_inv_' . md5( $ip );
		$retry = Azin_Util::rate_limit_retry( $key, self::VERIFY_IP_LIMIT );
		if ( $retry > 0 ) {
			return Azin_Rest::rate_limited_error( $retry );
		}
		Azin_Util::rate_limit_hit( $key, self::VERIFY_IP_WINDOW );

		$not_found = Azin_Rest::error( 'azin_verify_not_found', 'سند مورد نظر یافت نشد یا کد اعتبارسنجی نامعتبر است.', 404 );
		$id        = absint( $request->get_param( 'id' ) );
		$raw_token = $request->get_param( 'token' );
		$token     = is_scalar( $raw_token ) ? strtolower( trim( (string) $raw_token ) ) : '';
		if ( $id <= 0 || ! preg_match( '/^[a-f0-9]{64}$/', $token ) ) {
			return $not_found;
		}
		$row = Azin_Invoices::find_row( $id );
		if ( ! $row || 'issued' !== (string) $row->status || empty( $row->issued_at ) ) {
			return $not_found;
		}
		$expected = self::token_for_invoice( $row );
		if ( ! hash_equals( $expected, $token ) ) {
			return $not_found;
		}

		$orders       = Azin_DB::orders_table();
		$order_status = $wpdb->get_var( $wpdb->prepare( "SELECT status FROM {$orders} WHERE invoice_id = %d ORDER BY id DESC LIMIT 1", $id ) );

		return new WP_REST_Response(
			array(
				'ok'           => true,
				'id'           => (int) $row->id,
				'number'       => (string) $row->number,
				'revision'     => isset( $row->revision ) ? (int) $row->revision : 1,
				'is_current'   => ! isset( $row->is_current ) || 1 === (int) $row->is_current,
				'issued_at'    => Azin_Util::iso_from_mysql( (string) $row->issued_at ),
				'total'        => (int) $row->total,
				'currency'     => (string) $row->currency,
				'status'       => (string) $row->status,
				'brand_name'   => isset( $row->brand_name ) ? (string) $row->brand_name : '',
				'order_status' => is_string( $order_status ) && '' !== $order_status ? $order_status : null,
			),
			200
		);
	}
}
