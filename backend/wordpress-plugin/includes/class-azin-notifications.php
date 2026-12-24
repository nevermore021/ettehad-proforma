<?php
/**
 * In-app notifications (global + per-user) and admin creation.
 *
 * `GET /notifications` lists the latest 30 notifications visible to the
 * authenticated user (own + global). `POST /notifications/{id}/read` marks
 * one as read. Global read state is kept in usermeta
 * `azin_read_notifications` (ids) + `azin_read_notifications_at` (id => ISO
 * timestamp) so the API can return a `read_at` value; user-specific rows use
 * the `read_at` column.
 *
 * Admin-only REST helpers create/delete global notifications; the admin page
 * uses the same service methods.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Notifications service.
 */
class Azin_Notifications {

	const READ_META    = 'azin_read_notifications';
	const READ_AT_META = 'azin_read_notifications_at';
	const MAX_TITLE    = 190;
	const MAX_BODY     = 5000;
	const LIST_LIMIT   = 30;

	/**
	 * Register routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/notifications',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_list' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/notifications/(?P<id>\d+)/read',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_read' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		// Admin-only helpers (WPCC key admin session or an admin app token).
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/admin/notifications',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_admin_create' ),
				'permission_callback' => array( 'Azin_Rest', 'require_admin' ),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/admin/notifications/(?P<id>\d+)',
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
		return Azin_DB::table( 'notifications' );
	}

	/**
	 * Sanitize a notification type key.
	 *
	 * @param mixed $type Raw type.
	 * @return string
	 */
	protected static function sanitize_type( $type ) {
		if ( ! is_scalar( $type ) ) {
			return 'info';
		}
		$type = strtolower( preg_replace( '/[^a-zA-Z0-9_\-]/', '', (string) $type ) );
		$type = is_string( $type ) ? substr( $type, 0, 20 ) : '';
		return '' === $type ? 'info' : $type;
	}

	/**
	 * Read a user's global-read state.
	 *
	 * @param int $user_id User ID.
	 * @return array{ids: array<int, int>, at: array<string, string>}
	 */
	protected static function read_state( $user_id ) {
		$ids = get_user_meta( $user_id, self::READ_META, true );
		$ids = is_array( $ids ) ? array_values( array_unique( array_map( 'intval', $ids ) ) ) : array();
		$at  = get_user_meta( $user_id, self::READ_AT_META, true );
		$at  = is_array( $at ) ? $at : array();
		return array( 'ids' => $ids, 'at' => $at );
	}

	/**
	 * Format a notification row for the API.
	 *
	 * @param object               $row     DB row.
	 * @param array<string, mixed> $state   Read state from read_state().
	 * @return array<string, mixed>
	 */
	protected static function format_row( $row, $state ) {
		$id       = (int) $row->id;
		$is_glob  = 0 === (int) $row->user_id;
		$read_at  = null;
		if ( $is_glob ) {
			if ( in_array( $id, $state['ids'], true ) ) {
				$at      = isset( $state['at'][ (string) $id ] ) && is_scalar( $state['at'][ (string) $id ] ) ? (string) $state['at'][ (string) $id ] : '';
				$read_at = '' !== $at ? $at : gmdate( 'c' );
			}
		} elseif ( ! empty( $row->read_at ) && '0000-00-00 00:00:00' !== (string) $row->read_at ) {
			$read_at = Azin_Util::iso_from_mysql( (string) $row->read_at );
		}
		return array(
			'id'         => $id,
			'title'      => (string) $row->title,
			'body'       => (string) $row->body,
			'type'       => (string) $row->type,
			'read_at'    => $read_at,
			'created_at' => Azin_Util::iso_from_mysql( (string) $row->created_at ),
		);
	}

	/**
	 * GET /notifications.
	 *
	 * @return WP_REST_Response
	 */
	public static function rest_list() {
		global $wpdb;
		$user_id = get_current_user_id();
		$table   = self::table();
		$rows    = $wpdb->get_results(
			$wpdb->prepare(
				"SELECT * FROM {$table} WHERE user_id = 0 OR user_id = %d ORDER BY created_at DESC, id DESC LIMIT %d",
				$user_id,
				self::LIST_LIMIT
			)
		);
		$state   = self::read_state( $user_id );
		$items   = array();
		$unread  = 0;
		if ( is_array( $rows ) ) {
			foreach ( $rows as $row ) {
				$item    = self::format_row( $row, $state );
				$items[] = $item;
				if ( null === $item['read_at'] ) {
					++$unread;
				}
			}
		}
		return new WP_REST_Response(
			array(
				'items'  => $items,
				'unread' => $unread,
			),
			200
		);
	}

	/**
	 * POST /notifications/{id}/read.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_read( $request ) {
		global $wpdb;
		$user_id = get_current_user_id();
		$id      = absint( $request->get_param( 'id' ) );
		$table   = self::table();
		$row     = $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", $id ) );
		if ( ! $row || ( 0 !== (int) $row->user_id && (int) $row->user_id !== $user_id ) ) {
			return Azin_Rest::error( 'azin_notification_not_found', 'اعلان مورد نظر یافت نشد.', 404 );
		}
		$now = Azin_Util::now_mysql();
		if ( 0 === (int) $row->user_id ) {
			$state = self::read_state( $user_id );
			if ( ! in_array( $id, $state['ids'], true ) ) {
				$state['ids'][] = $id;
				update_user_meta( $user_id, self::READ_META, array_values( array_unique( $state['ids'] ) ) );
			}
			if ( ! isset( $state['at'][ (string) $id ] ) ) {
				$state['at'][ (string) $id ] = Azin_Util::iso_from_mysql( $now );
				update_user_meta( $user_id, self::READ_AT_META, $state['at'] );
			}
		} else {
			$wpdb->update(
				$table,
				array( 'read_at' => $now ),
				array(
					'id'      => $id,
					'user_id' => $user_id,
				),
				array( '%s' ),
				array( '%d', '%d' )
			);
		}
		return new WP_REST_Response( array( 'success' => true ), 200 );
	}

	/**
	 * Create a global notification (admin service; used by admin page + admin REST).
	 *
	 * @param string $title Title.
	 * @param string $body  Body text.
	 * @param string $type  Type key (default info).
	 * @return int|WP_Error Inserted ID or error.
	 */
	public static function create_global( $title, $body, $type = 'info' ) {
		global $wpdb;
		$title = trim( sanitize_text_field( (string) $title ) );
		$body  = trim( sanitize_textarea_field( (string) $body ) );
		$type  = self::sanitize_type( $type );
		if ( '' === $title ) {
			return new WP_Error( 'azin_invalid_input', 'عنوان اعلان الزامی است.' );
		}
		if ( Azin_Util::str_len( $title ) > self::MAX_TITLE ) {
			return new WP_Error( 'azin_invalid_input', 'عنوان اعلان نباید بیشتر از ۱۹۰ کاراکتر باشد.' );
		}
		if ( '' === $body ) {
			return new WP_Error( 'azin_invalid_input', 'متن اعلان الزامی است.' );
		}
		if ( Azin_Util::str_len( $body ) > self::MAX_BODY ) {
			return new WP_Error( 'azin_invalid_input', 'متن اعلان بیش از حد طولانی است.' );
		}
		$ok = $wpdb->insert(
			self::table(),
			array(
				'user_id'    => 0,
				'title'      => $title,
				'body'       => $body,
				'type'       => $type,
				'read_at'    => null,
				'created_at' => Azin_Util::now_mysql(),
			),
			array( '%d', '%s', '%s', '%s', '%s', '%s' )
		);
		if ( ! $ok ) {
			return new WP_Error( 'azin_server_error', 'ثبت اعلان ناموفق بود.' );
		}
		return (int) $wpdb->insert_id;
	}

	/**
	 * Delete a notification by ID (admin helper).
	 *
	 * @param int $id Notification ID.
	 * @return bool
	 */
	public static function delete_notification( $id ) {
		global $wpdb;
		return false !== $wpdb->delete( self::table(), array( 'id' => (int) $id ), array( '%d' ) );
	}

	/**
	 * Get one notification row.
	 *
	 * @param int $id ID.
	 * @return object|null
	 */
	public static function get_notification( $id ) {
		global $wpdb;
		$table = self::table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) );
	}

	/**
	 * Admin: recent notifications (global + user-specific).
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
	 * Admin: total notification count.
	 *
	 * @return int
	 */
	public static function count_notifications() {
		global $wpdb;
		$table = self::table();
		return (int) $wpdb->get_var( "SELECT COUNT(*) FROM {$table}" );
	}

	/**
	 * POST /admin/notifications (admin-only helper for automation/tests).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_admin_create( $request ) {
		$params = Azin_Util::json_params( $request );
		$title  = isset( $params['title'] ) && is_scalar( $params['title'] ) ? (string) $params['title'] : '';
		$body   = isset( $params['body'] ) && is_scalar( $params['body'] ) ? (string) $params['body'] : '';
		$type   = isset( $params['type'] ) && is_scalar( $params['type'] ) ? (string) $params['type'] : 'info';
		$result = self::create_global( $title, $body, $type );
		if ( is_wp_error( $result ) ) {
			$data = $result->get_error_data();
			$code = $result->get_error_code();
			return Azin_Rest::error( 'azin_invalid_input' === $code ? 'azin_invalid_input' : 'azin_server_error', $result->get_error_message(), 'azin_invalid_input' === $code ? 400 : 500 );
		}
		return new WP_REST_Response( array( 'id' => (int) $result, 'success' => true ), 201 );
	}

	/**
	 * DELETE /admin/notifications/{id} (admin-only helper).
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_admin_delete( $request ) {
		$id  = absint( $request->get_param( 'id' ) );
		$row = self::get_notification( $id );
		if ( ! $row ) {
			return Azin_Rest::error( 'azin_notification_not_found', 'اعلان مورد نظر یافت نشد.', 404 );
		}
		if ( ! self::delete_notification( $id ) ) {
			return Azin_Rest::error( 'azin_server_error', 'حذف اعلان ناموفق بود.', 500 );
		}
		return new WP_REST_Response( array( 'success' => true ), 200 );
	}
}
