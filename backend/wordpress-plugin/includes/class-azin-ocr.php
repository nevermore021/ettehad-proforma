<?php
/**
 * OCR/AI telemetry jobs (`POST /ocr/jobs`).
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * OCR telemetry service.
 */
class Azin_OCR {

	const SOURCE_TYPES = array( 'camera', 'gallery', 'pdf' );
	const STATUSES     = array( 'success', 'fallback', 'failed' );
	const EXCERPT_MAX  = 600;
	const ERROR_MAX    = 2000;
	const RATE_LIMIT   = 60;
	const RATE_WINDOW  = 3600;
	const MAX_UINT32   = 4294967295;

	/**
	 * Register routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/ocr/jobs',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_create' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/admin/ocr-jobs/(?P<id>\d+)',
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
		return Azin_DB::table( 'ocr_jobs' );
	}

	/**
	 * POST /ocr/jobs.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_create( $request ) {
		global $wpdb;
		$params = Azin_Util::json_params( $request );

		$source_raw = array_key_exists( 'source_type', $params ) ? $params['source_type'] : '';
		if ( ! is_scalar( $source_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نوع منبع OCR نامعتبر است.', 400 );
		}
		$source_type = strtolower( sanitize_key( (string) $source_raw ) );
		if ( ! in_array( $source_type, self::SOURCE_TYPES, true ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نوع منبع باید یکی از camera، gallery یا pdf باشد.', 400 );
		}

		$engine_raw = array_key_exists( 'engine', $params ) ? $params['engine'] : '';
		if ( ! is_scalar( $engine_raw ) || '' === trim( (string) $engine_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نام موتور OCR الزامی است.', 400 );
		}
		$engine = Azin_Util::str_cut( sanitize_text_field( trim( (string) $engine_raw ) ), 60 );
		if ( '' === $engine ) {
			return Azin_Rest::error( 'azin_invalid_input', 'نام موتور OCR الزامی است.', 400 );
		}

		$status_raw = array_key_exists( 'status', $params ) ? $params['status'] : '';
		if ( ! is_scalar( $status_raw ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'وضعیت اجرای OCR نامعتبر است.', 400 );
		}
		$status = strtolower( sanitize_key( (string) $status_raw ) );
		if ( ! in_array( $status, self::STATUSES, true ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'وضعیت باید یکی از success، fallback یا failed باشد.', 400 );
		}

		$confidence = 0.0;
		if ( array_key_exists( 'confidence', $params ) && null !== $params['confidence'] && '' !== $params['confidence'] ) {
			$confidence_number = Azin_Util::to_number( $params['confidence'] );
			if ( null === $confidence_number || $confidence_number < 0 || $confidence_number > 1 ) {
				return Azin_Rest::error( 'azin_invalid_input', 'میزان اطمینان باید عددی بین ۰ تا ۱ باشد.', 400 );
			}
			$confidence = round( (float) $confidence_number, 2 );
		}

		$duration_ms = 0;
		if ( array_key_exists( 'duration_ms', $params ) && null !== $params['duration_ms'] && '' !== $params['duration_ms'] ) {
			$duration_ms = Azin_Util::to_nonneg_int( $params['duration_ms'] );
			if ( null === $duration_ms || $duration_ms > self::MAX_UINT32 ) {
				return Azin_Rest::error( 'azin_invalid_input', 'مدت زمان اجرا نامعتبر است.', 400 );
			}
		}

		$items_count = 0;
		if ( array_key_exists( 'items_count', $params ) && null !== $params['items_count'] && '' !== $params['items_count'] ) {
			$items_count = Azin_Util::to_nonneg_int( $params['items_count'] );
			if ( null === $items_count || $items_count > self::MAX_UINT32 ) {
				return Azin_Rest::error( 'azin_invalid_input', 'تعداد اقلام استخراج‌شده نامعتبر است.', 400 );
			}
		}

		$text_excerpt = null;
		if ( array_key_exists( 'text_excerpt', $params ) && null !== $params['text_excerpt'] && '' !== $params['text_excerpt'] ) {
			if ( ! is_scalar( $params['text_excerpt'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'خلاصه متن OCR نامعتبر است.', 400 );
			}
			$excerpt = Azin_Util::str_cut( sanitize_textarea_field( trim( (string) $params['text_excerpt'] ) ), self::EXCERPT_MAX );
			$text_excerpt = '' === $excerpt ? null : $excerpt;
		}

		$error_text = null;
		if ( array_key_exists( 'error', $params ) && null !== $params['error'] && '' !== $params['error'] ) {
			if ( ! is_scalar( $params['error'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'متن خطا نامعتبر است.', 400 );
			}
			$err = Azin_Util::str_cut( sanitize_textarea_field( trim( (string) $params['error'] ) ), self::ERROR_MAX );
			$error_text = '' === $err ? null : $err;
		}

		// Per-user rate limit (telemetry is cheap, but keep it bounded).
		$user_id = get_current_user_id();
		$rl_key  = 'azin_rl_ocr_' . $user_id;
		$retry   = Azin_Util::rate_limit_retry( $rl_key, self::RATE_LIMIT );
		if ( $retry > 0 ) {
			return Azin_Rest::rate_limited_error( $retry );
		}
		Azin_Util::rate_limit_hit( $rl_key, self::RATE_WINDOW );

		$ok = $wpdb->insert(
			self::table(),
			array(
				'user_id'      => $user_id,
				'source_type'  => $source_type,
				'engine'       => $engine,
				'status'       => $status,
				'confidence'   => $confidence,
				'duration_ms'  => $duration_ms,
				'items_count'  => $items_count,
				'text_excerpt' => $text_excerpt,
				'error'        => $error_text,
				'created_at'   => Azin_Util::now_mysql(),
			),
			array( '%d', '%s', '%s', '%s', '%f', '%d', '%d', '%s', '%s', '%s' )
		);
		if ( ! $ok ) {
			return Azin_Rest::error( 'azin_server_error', 'ثبت گزارش OCR ناموفق بود. لطفاً دوباره تلاش کنید.', 500 );
		}
		return new WP_REST_Response(
			array(
				'id'      => (int) $wpdb->insert_id,
				'success' => true,
			),
			201
		);
	}

	/**
	 * DELETE /admin/ocr-jobs/{id} (admin-only helper).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_admin_delete( $request ) {
		$id  = absint( $request->get_param( 'id' ) );
		$row = self::get_job( $id );
		if ( ! $row ) {
			return Azin_Rest::error( 'azin_ocr_job_not_found', 'گزارش OCR مورد نظر یافت نشد.', 404 );
		}
		$ok = self::delete_job( $id );
		if ( ! $ok ) {
			return Azin_Rest::error( 'azin_server_error', 'حذف گزارش OCR ناموفق بود.', 500 );
		}
		return new WP_REST_Response( array( 'success' => true ), 200 );
	}

	/* ---------------------------------------------------------------------
	 * Admin helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Fetch one OCR job.
	 *
	 * @param int $id Job ID.
	 * @return object|null
	 */
	public static function get_job( $id ) {
		global $wpdb;
		$table = self::table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) );
	}

	/**
	 * Delete one OCR job.
	 *
	 * @param int $id Job ID.
	 * @return bool
	 */
	public static function delete_job( $id ) {
		global $wpdb;
		return false !== $wpdb->delete( self::table(), array( 'id' => (int) $id ), array( '%d' ) );
	}

	/**
	 * Recent OCR jobs for the admin report.
	 *
	 * @param int $limit Max rows.
	 * @return array<int, object>
	 */
	public static function admin_recent( $limit = 20 ) {
		global $wpdb;
		$table = self::table();
		$rows  = $wpdb->get_results( $wpdb->prepare( "SELECT * FROM {$table} ORDER BY created_at DESC, id DESC LIMIT %d", max( 1, (int) $limit ) ) );
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Counts by status for the admin report.
	 *
	 * @return array{success:int, fallback:int, failed:int, total:int}
	 */
	public static function admin_counts() {
		global $wpdb;
		$table  = self::table();
		$rows   = $wpdb->get_results( "SELECT status, COUNT(*) AS c FROM {$table} GROUP BY status" );
		$counts = array(
			'success'  => 0,
			'fallback' => 0,
			'failed'   => 0,
			'total'    => 0,
		);
		if ( is_array( $rows ) ) {
			foreach ( $rows as $row ) {
				$key = (string) $row->status;
				if ( isset( $counts[ $key ] ) ) {
					$counts[ $key ] = (int) $row->c;
				}
				$counts['total'] += (int) $row->c;
			}
		}
		return $counts;
	}

	/**
	 * Label for an OCR job status.
	 *
	 * @param string $status Status key.
	 * @return string
	 */
	public static function status_label( $status ) {
		$labels = array(
			'success'  => 'موفق',
			'fallback' => 'جایگزین / پشتیبان',
			'failed'   => 'ناموفق',
		);
		return isset( $labels[ $status ] ) ? $labels[ $status ] : (string) $status;
	}
}
