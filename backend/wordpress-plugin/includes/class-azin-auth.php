<?php
/**
 * App authentication: opaque bearer tokens and phone-only OTP relayed by the
 * WordPress administrator.
 *
 * Password registration/login from the original contract is intentionally
 * retired: those endpoints return HTTP 410.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Authentication and OTP service.
 */
class Azin_Auth {

	const TOKEN_META        = 'azin_auth_tokens';
	const TOKEN_TTL         = 5184000; // 60 days.
	const MAX_TOKENS        = 10;
	const OTP_TTL           = 600; // 10 minutes.
	const OTP_MAX_ATTEMPTS  = 5;
	const OTP_MOBILE_LIMIT  = 3;
	const OTP_MOBILE_WINDOW = 600; // 10 minutes.
	const OTP_IP_LIMIT      = 10;
	const OTP_IP_WINDOW     = 3600; // 1 hour.

	/**
	 * Resolved authentication result for the current request.
	 *
	 * @var array<string, mixed>|null
	 */
	protected static $auth = null;

	/**
	 * Authorization header rescued before WPCC sees it.
	 *
	 * WPCC (WP Control Center) filters `rest_authentication_errors` at
	 * priority 20 and treats EVERY `Authorization: Bearer ...` header that is
	 * not a `wpcc_...` key as an invalid WPCC API key, returning
	 * `wpcc_invalid_api_key` for all REST routes (and counting failures per
	 * IP). App tokens are opaque 64-hex strings, so on `azin/v1` routes we
	 * stash the header at priority 1 and remove it from `$_SERVER` before
	 * WPCC runs. WPCC routes and WPCC keys are untouched.
	 *
	 * @var string
	 */
	protected static $stashed_authorization = '';

	/**
	 * Whether authentication was attempted in this request.
	 *
	 * @var bool
	 */
	protected static $auth_checked = false;

	/**
	 * Is the current HTTP request targeting our REST namespace?
	 *
	 * Used from `rest_authentication_errors`, where no WP_REST_Request is
	 * passed, so the route is inferred from REQUEST_URI / rest_route.
	 *
	 * @return bool
	 */
	protected static function is_azin_rest_request() {
		$uri = isset( $_SERVER['REQUEST_URI'] ) && is_string( $_SERVER['REQUEST_URI'] ) ? $_SERVER['REQUEST_URI'] : '';
		if ( '' !== $uri && preg_match( '#/wp-json/azin/v1(?:/|\?|$)#', $uri ) ) {
			return true;
		}
		if ( isset( $_GET['rest_route'] ) && is_string( $_GET['rest_route'] ) ) { // phpcs:ignore WordPress.Security.NonceVerification.Recommended
			$route = ltrim( wp_unslash( $_GET['rest_route'] ), '/' ); // phpcs:ignore WordPress.Security.NonceVerification.Recommended, WordPress.Security.ValidatedSanitizedInput.InputNotSanitized
			if ( 'azin/v1' === $route || 0 === strpos( $route, 'azin/v1/' ) ) {
				return true;
			}
		}
		return false;
	}

	/**
	 * `rest_authentication_errors` filter (priority 1): rescue our app
	 * Authorization header so WPCC cannot reject it as an invalid WPCC key.
	 *
	 * @param mixed $result Current filter value.
	 * @return mixed
	 */
	public static function capture_rest_authorization( $result ) {
		if ( ! self::is_azin_rest_request() ) {
			return $result;
		}
		$header = '';
		if ( isset( $_SERVER['HTTP_AUTHORIZATION'] ) && is_string( $_SERVER['HTTP_AUTHORIZATION'] ) ) {
			$header = trim( (string) wp_unslash( $_SERVER['HTTP_AUTHORIZATION'] ) );
		} elseif ( isset( $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ) && is_string( $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ) ) {
			$header = trim( (string) wp_unslash( $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ) );
		}
		if ( '' === $header && function_exists( 'getallheaders' ) ) {
			$headers = getallheaders();
			if ( is_array( $headers ) ) {
				foreach ( $headers as $name => $value ) {
					if ( 'authorization' === strtolower( (string) $name ) && is_string( $value ) ) {
						$header = trim( $value );
						break;
					}
				}
			}
		}
		// Only opaque 64-hex app tokens are rescued. WPCC keys (`wpcc_...`) are
		// left in place so WPCC can authenticate admin calls to our admin-only
		// helper routes (and normal WPCC routes are never affected).
		if ( '' !== $header && preg_match( '/\ABearer\s+([A-Fa-f0-9]{64})\z/i', $header, $matches ) ) {
			self::$stashed_authorization = 'Bearer ' . strtolower( trim( $matches[1] ) );
			unset( $_SERVER['HTTP_AUTHORIZATION'], $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] );
		}
		return $result;
	}

	/**
	 * Register authentication routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/auth/request-code',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_request_code' ),
				'permission_callback' => '__return_true',
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/auth/verify-code',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_verify_code' ),
				'permission_callback' => '__return_true',
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/auth/me',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'rest_me' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/auth/logout',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_logout' ),
				'permission_callback' => array( 'Azin_Rest', 'require_auth' ),
			)
		);
		// Retired password endpoints: explicit 410 instead of silently vanishing.
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/auth/register',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_deprecated_register' ),
				'permission_callback' => '__return_true',
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/auth/login',
			array(
				'methods'             => 'POST',
				'callback'            => array( __CLASS__, 'rest_deprecated_login' ),
				'permission_callback' => '__return_true',
			)
		);
	}

	/* ---------------------------------------------------------------------
	 * Token authentication
	 * ------------------------------------------------------------------ */

	/**
	 * Read the Authorization header from server vars / request headers.
	 *
	 * @param WP_REST_Request|null $request REST request, when available.
	 * @return string
	 */
	protected static function authorization_header( $request = null ) {
		if ( '' !== self::$stashed_authorization ) {
			return self::$stashed_authorization;
		}
		if ( $request instanceof WP_REST_Request ) {
			$header = $request->get_header( 'authorization' );
			if ( is_string( $header ) && '' !== trim( $header ) ) {
				return $header;
			}
		}
		if ( isset( $_SERVER['HTTP_AUTHORIZATION'] ) && is_string( $_SERVER['HTTP_AUTHORIZATION'] ) ) {
			return $_SERVER['HTTP_AUTHORIZATION'];
		}
		if ( isset( $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ) && is_string( $_SERVER['REDIRECT_HTTP_AUTHORIZATION'] ) ) {
			return $_SERVER['REDIRECT_HTTP_AUTHORIZATION'];
		}
		if ( function_exists( 'apache_request_headers' ) ) {
			$headers = apache_request_headers();
			if ( is_array( $headers ) ) {
				foreach ( $headers as $name => $value ) {
					if ( 'authorization' === strtolower( (string) $name ) ) {
						return (string) $value;
					}
				}
			}
		}
		if ( function_exists( 'getallheaders' ) ) {
			$headers = getallheaders();
			if ( is_array( $headers ) ) {
				foreach ( $headers as $name => $value ) {
					if ( 'authorization' === strtolower( (string) $name ) ) {
						return (string) $value;
					}
				}
			}
		}
		return '';
	}

	/**
	 * Extract the 64-hex bearer token, or an empty string.
	 *
	 * @param WP_REST_Request|null $request REST request, when available.
	 * @return string
	 */
	protected static function bearer_token( $request = null ) {
		$header = self::authorization_header( $request );
		if ( '' === $header ) {
			return '';
		}
		if ( preg_match( '/^\s*Bearer\s+([A-Fa-f0-9]{64})\s*$/', $header, $matches ) ) {
			return strtolower( $matches[1] );
		}
		return '';
	}

	/**
	 * Authenticate the current request using an app bearer token.
	 *
	 * Sets the WordPress current user on success so capability checks
	 * (`manage_options`) behave exactly like a normal logged-in request.
	 *
	 * @param WP_REST_Request|null $request REST request, when available.
	 * @return array<string, mixed>|null Auth context or null.
	 */
	public static function authenticate( $request = null ) {
		if ( self::$auth_checked ) {
			return self::$auth;
		}
		self::$auth_checked = true;
		self::$auth         = null;

		$token = self::bearer_token( $request );
		if ( '' === $token ) {
			return null;
		}
		$hash = hash( 'sha256', $token );

		global $wpdb;
		$rows = $wpdb->get_results(
			$wpdb->prepare(
				"SELECT user_id, meta_value FROM {$wpdb->usermeta} WHERE meta_key = %s AND meta_value LIKE %s",
				self::TOKEN_META,
				'%' . $wpdb->esc_like( $hash ) . '%'
			)
		);
		if ( ! is_array( $rows ) ) {
			return null;
		}

		foreach ( $rows as $row ) {
			$tokens = maybe_unserialize( $row->meta_value );
			if ( ! is_array( $tokens ) ) {
				continue;
			}
			$matched = null;
			foreach ( $tokens as $entry ) {
				if ( ! is_array( $entry ) || empty( $entry['hash'] ) || ! isset( $entry['expires'] ) ) {
					continue;
				}
				if ( hash_equals( (string) $entry['hash'], $hash ) ) {
					$matched = $entry;
					break;
				}
			}
			if ( null === $matched ) {
				continue;
			}

			$user_id = (int) $row->user_id;
			$clean   = self::prune_tokens( $tokens );
			if ( count( $clean ) !== count( $tokens ) ) {
				self::store_tokens( $user_id, $clean );
			}
			if ( (int) $matched['expires'] <= time() ) {
				continue;
			}
			$user = get_userdata( $user_id );
			if ( ! $user ) {
				continue;
			}

			wp_set_current_user( $user_id );
			self::$auth = array(
				'user_id' => $user_id,
				'hash'    => $hash,
				'expires' => (int) $matched['expires'],
			);
			return self::$auth;
		}

		return null;
	}

	/**
	 * Remove expired token entries while preserving order.
	 *
	 * @param array<int, mixed> $tokens Stored token entries.
	 * @return array<int, mixed>
	 */
	protected static function prune_tokens( $tokens ) {
		$now  = time();
		$kept = array();
		foreach ( $tokens as $entry ) {
			if ( ! is_array( $entry ) || empty( $entry['hash'] ) || ! isset( $entry['expires'] ) ) {
				continue;
			}
			if ( (int) $entry['expires'] > $now ) {
				$kept[] = $entry;
			}
		}
		return array_values( $kept );
	}

	/**
	 * Persist the token list for a user.
	 *
	 * @param int               $user_id User ID.
	 * @param array<int, mixed> $tokens  Token entries.
	 * @return void
	 */
	protected static function store_tokens( $user_id, $tokens ) {
		update_user_meta( (int) $user_id, self::TOKEN_META, array_values( $tokens ) );
	}

	/**
	 * Sanitize a device label.
	 *
	 * @param mixed $device Raw value.
	 * @return string
	 */
	protected static function sanitize_device( $device ) {
		if ( ! is_scalar( $device ) ) {
			return '';
		}
		return Azin_Util::str_cut( sanitize_text_field( (string) $device ), 120 );
	}

	/**
	 * Issue a new opaque token and store only its SHA-256 hash.
	 *
	 * @param int    $user_id User ID.
	 * @param string $device  Optional device label.
	 * @return array{token:string, expires_at:string, expires:int}
	 */
	public static function issue_token( $user_id, $device = '' ) {
		$user_id = (int) $user_id;
		$token   = bin2hex( random_bytes( 32 ) );
		$now     = time();
		$expires = $now + self::TOKEN_TTL;
		$hash    = hash( 'sha256', $token );

		$tokens = get_user_meta( $user_id, self::TOKEN_META, true );
		if ( ! is_array( $tokens ) ) {
			$tokens = array();
		}
		$tokens = self::prune_tokens( $tokens );

		$entry = array(
			'hash'    => $hash,
			'expires' => $expires,
			'created' => $now,
			'device'  => self::sanitize_device( $device ),
		);
		array_unshift( $tokens, $entry );
		usort(
			$tokens,
			static function ( $a, $b ) {
				$left  = isset( $a['created'] ) ? (int) $a['created'] : 0;
				$right = isset( $b['created'] ) ? (int) $b['created'] : 0;
				return $right <=> $left;
			}
		);
		$tokens = array_slice( $tokens, 0, self::MAX_TOKENS );
		self::store_tokens( $user_id, $tokens );

		return array(
			'token'      => $token,
			'expires_at' => gmdate( 'c', $expires ),
			'expires'    => $expires,
		);
	}

	/**
	 * Revoke only the token presented on the current request.
	 *
	 * @return bool
	 */
	public static function revoke_current() {
		if ( ! is_array( self::$auth ) || empty( self::$auth['user_id'] ) || empty( self::$auth['hash'] ) ) {
			return false;
		}
		$user_id = (int) self::$auth['user_id'];
		$tokens  = get_user_meta( $user_id, self::TOKEN_META, true );
		if ( ! is_array( $tokens ) ) {
			return true;
		}
		$kept = array();
		foreach ( $tokens as $entry ) {
			if ( ! is_array( $entry ) || empty( $entry['hash'] ) ) {
				continue;
			}
			if ( hash_equals( (string) $entry['hash'], (string) self::$auth['hash'] ) ) {
				continue;
			}
			$kept[] = $entry;
		}
		self::store_tokens( $user_id, $kept );
		return true;
	}

	/* ---------------------------------------------------------------------
	 * Users
	 * ------------------------------------------------------------------ */

	/**
	 * Public user shape used by auth/me and verify responses.
	 *
	 * @param WP_User $user User object.
	 * @return array<string, mixed>
	 */
	public static function user_payload( $user ) {
		$user_id = (int) $user->ID;
		$roles   = isset( $user->roles ) ? (array) $user->roles : array();
		$role    = '';
		foreach ( $roles as $name ) {
			$role = (string) $name;
			break;
		}
		return array(
			'id'         => $user_id,
			'name'       => (string) $user->display_name,
			'mobile'     => (string) get_user_meta( $user_id, 'azin_mobile', true ),
			'email'      => (string) $user->user_email,
			'company'    => (string) get_user_meta( $user_id, 'azin_company', true ),
			'role'       => $role,
			'created_at' => Azin_Util::iso_from_mysql( (string) $user->user_registered ),
		);
	}

	/**
	 * Find an app user by normalized mobile usermeta.
	 *
	 * @param string $mobile Normalized mobile.
	 * @return WP_User|null
	 */
	protected static function find_user_by_mobile( $mobile ) {
		$users = get_users(
			array(
				'meta_key'   => 'azin_mobile',
				'meta_value' => $mobile,
				'number'     => 1,
				'orderby'    => 'ID',
				'order'      => 'ASC',
			)
		);
		if ( is_array( $users ) && ! empty( $users ) && $users[0] instanceof WP_User ) {
			return $users[0];
		}
		return null;
	}

	/**
	 * Ensure an app customer exists for a mobile number.
	 *
	 * Existing users matched by `azin_mobile` are reused. New users get
	 * `user_login = mobile`, role `azin_customer` and deliberately an empty
	 * email address (no fabricated address).
	 *
	 * @param string $mobile Normalized mobile.
	 * @param string $name   Optional display name.
	 * @return array{0: WP_User|null, 1: bool, 2: WP_Error|null} [user, created, error]
	 */
	protected static function get_or_create_user( $mobile, $name ) {
		$user = self::find_user_by_mobile( $mobile );
		if ( $user ) {
			return array( $user, false, null );
		}

		// Legacy/edge case: an app customer already uses the mobile as login.
		$by_login = get_user_by( 'login', $mobile );
		if ( $by_login && in_array( 'azin_customer', (array) $by_login->roles, true ) ) {
			update_user_meta( (int) $by_login->ID, 'azin_mobile', $mobile );
			return array( $by_login, false, null );
		}

		$login        = $mobile;
		$display_name = '' !== $name ? $name : 'کاربر ' . substr( $mobile, -4 );
		if ( username_exists( $login ) ) {
			$suffix = 1;
			do {
				$candidate = $mobile . '_' . $suffix;
				++$suffix;
			} while ( username_exists( $candidate ) && $suffix < 100 );
			$login = $candidate;
		}

		$args = array(
			'user_login'   => $login,
			'user_pass'    => wp_generate_password( 48, true, true ),
			'user_email'   => '',
			'display_name' => $display_name,
			'nickname'     => $display_name,
			'role'         => 'azin_customer',
		);

		$result = wp_insert_user( $args );
		if ( is_wp_error( $result ) ) {
			// A concurrent request may have created the user first.
			$existing = self::find_user_by_mobile( $mobile );
			if ( $existing ) {
				return array( $existing, false, null );
			}
			return array( null, false, $result );
		}

		$user = get_userdata( (int) $result );
		if ( ! $user ) {
			return array( null, false, new WP_Error( 'azin_user_create_failed', 'ایجاد حساب کاربری ناموفق بود.' ) );
		}
		update_user_meta( (int) $user->ID, 'azin_mobile', $mobile );
		update_user_meta( (int) $user->ID, 'azin_registered_via', 'app' );
		return array( $user, true, null );
	}

	/**
	 * Give an existing default-named user a real name when one is supplied.
	 *
	 * @param WP_User $user User object (modified in place).
	 * @param string  $name Supplied name.
	 * @return void
	 */
	protected static function maybe_apply_name( $user, $name ) {
		if ( '' === $name || ! ( $user instanceof WP_User ) ) {
			return;
		}
		$current = (string) $user->display_name;
		if ( $current === $name ) {
			return;
		}
		$is_default = ( '' === $current || 0 === strpos( $current, 'کاربر ' ) );
		if ( ! $is_default ) {
			return;
		}
		$updated = wp_update_user(
			array(
				'ID'           => (int) $user->ID,
				'display_name' => $name,
				'nickname'     => $name,
			)
		);
		if ( ! is_wp_error( $updated ) ) {
			$user->display_name = $name;
		}
	}

	/* ---------------------------------------------------------------------
	 * OTP
	 * ------------------------------------------------------------------ */

	/**
	 * Convert a stored OTP row to a safe admin-facing array (not used by REST).
	 *
	 * @param object $row DB row.
	 * @return array<string, mixed>
	 */
	public static function otp_row_to_array( $row ) {
		return array(
			'id'          => (int) $row->id,
			'mobile'      => (string) $row->mobile,
			'name'        => (string) $row->name,
			'code'        => (string) $row->code,
			'status'      => (string) $row->status,
			'attempts'    => (int) $row->attempts,
			'user_id'     => (int) $row->user_id,
			'ip_hash'     => (string) $row->ip_hash,
			'created_at'  => (string) $row->created_at,
			'expires_at'  => (string) $row->expires_at,
			'verified_at' => $row->verified_at ? (string) $row->verified_at : null,
		);
	}

	/**
	 * Mark stale pending/relayed OTP rows as expired.
	 *
	 * @return void
	 */
	public static function expire_stale_codes() {
		global $wpdb;
		$table = Azin_DB::otp_table();
		$wpdb->query(
			$wpdb->prepare(
				"UPDATE {$table} SET status = 'expired' WHERE status IN ('pending','relayed') AND expires_at <= %s",
				Azin_Util::now_mysql()
			)
		);
	}

	/**
	 * Invalidate previous pending/relayed codes for a mobile.
	 *
	 * @param string $mobile     Normalized mobile.
	 * @param int    $except_id  Row ID to keep.
	 * @return void
	 */
	protected static function invalidate_previous_codes( $mobile, $except_id ) {
		global $wpdb;
		$table = Azin_DB::otp_table();
		$wpdb->query(
			$wpdb->prepare(
				"UPDATE {$table} SET status = 'expired' WHERE mobile = %s AND id <> %d AND status IN ('pending','relayed')",
				$mobile,
				(int) $except_id
			)
		);
	}

	/**
	 * Best-effort email of the OTP to the site administrator.
	 *
	 * The admin panel list is the guaranteed relay channel; this is only a
	 * convenience notification. Never throws, never logs the code.
	 *
	 * @param string $mobile       Normalized mobile.
	 * @param string $name         Optional name.
	 * @param string $code         6-digit code.
	 * @param string $expires_mysql Expiry in UTC MySQL format.
	 * @return bool Whether wp_mail reported success.
	 */
	protected static function mail_admin_otp( $mobile, $name, $code, $expires_mysql ) {
		$admin_email = (string) get_option( 'admin_email' );
		if ( ! is_email( $admin_email ) ) {
			return false;
		}
		$site_name = wp_specialchars_decode( (string) get_bloginfo( 'name' ), ENT_QUOTES );
		$subject   = '[' . AZIN_PROFORMA_NAME . '] کد تأیید ورود ' . $mobile;
		$expires   = wp_date( 'Y-m-d H:i:s', (int) strtotime( $expires_mysql . ' UTC' ) );
		$panel_url = admin_url( 'options-general.php?page=azin-proforma#azin-otp-requests' );

		$lines   = array();
		$lines[] = 'سلام،';
		$lines[] = '';
		$lines[] = 'درخواست ورود به اپلیکیشن «' . AZIN_PROFORMA_NAME . '» ثبت شد.';
		$lines[] = 'شماره موبایل: ' . $mobile;
		if ( '' !== $name ) {
			$lines[] = 'نام: ' . $name;
		}
		$lines[] = 'کد تأیید: ' . $code;
		$lines[] = 'اعتبار کد: ۱۰ دقیقه (تا ' . $expires . ' به وقت سایت)';
		$lines[] = 'تعداد تلاش مجاز برای هر کد: ' . self::OTP_MAX_ATTEMPTS . ' بار';
		$lines[] = '';
		$lines[] = 'این کد را فقط به درخواست‌کننده‌ای اعلام کنید که همین شماره موبایل را وارد کرده است.';
		$lines[] = 'مدیریت درخواست‌های ورود: ' . $panel_url;
		$lines[] = '';
		$lines[] = $site_name;

		try {
			return (bool) wp_mail( $admin_email, $subject, implode( "\n", $lines ) );
		} catch ( Throwable $e ) {
			return false;
		}
	}

	/**
	 * Fetch a raw OTP row by ID.
	 *
	 * @param int $id Row ID.
	 * @return object|null
	 */
	protected static function get_otp_row( $id ) {
		global $wpdb;
		$table = Azin_DB::otp_table();
		return $wpdb->get_row( $wpdb->prepare( "SELECT * FROM {$table} WHERE id = %d", (int) $id ) );
	}

	/* ---------------------------------------------------------------------
	 * REST handlers
	 * ------------------------------------------------------------------ */

	/**
	 * POST /auth/request-code.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_request_code( $request ) {
		$params = Azin_Util::json_params( $request );
		$raw    = array_key_exists( 'mobile', $params ) ? $params['mobile'] : '';
		$mobile = Azin_Util::normalize_mobile( $raw );
		if ( '' === $mobile ) {
			return Azin_Rest::error( 'azin_invalid_input', 'شماره موبایل نامعتبر است. لطفاً شماره را به شکل ۰۹۱۲۱۲۳۴۵۶۷ وارد کنید.', 400 );
		}

		$name = '';
		if ( array_key_exists( 'name', $params ) && null !== $params['name'] && '' !== $params['name'] ) {
			if ( ! is_scalar( $params['name'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'نام وارد شده نامعتبر است.', 400 );
			}
			$name = Azin_Util::str_cut( sanitize_text_field( (string) $params['name'] ), 190 );
		}

		$ip         = Azin_Util::request_ip();
		$mobile_key = 'azin_rl_otp_m_' . md5( $mobile );
		$ip_key     = 'azin_rl_otp_ip_' . md5( $ip );
		$retry      = max(
			Azin_Util::rate_limit_retry( $mobile_key, self::OTP_MOBILE_LIMIT ),
			Azin_Util::rate_limit_retry( $ip_key, self::OTP_IP_LIMIT )
		);
		if ( $retry > 0 ) {
			return Azin_Rest::rate_limited_error( $retry );
		}
		Azin_Util::rate_limit_hit( $mobile_key, self::OTP_MOBILE_WINDOW );
		Azin_Util::rate_limit_hit( $ip_key, self::OTP_IP_WINDOW );

		global $wpdb;
		$table   = Azin_DB::otp_table();
		$code    = (string) random_int( 100000, 999999 );
		$now     = Azin_Util::now_mysql();
		$expires = gmdate( 'Y-m-d H:i:s', time() + self::OTP_TTL );

		$inserted = $wpdb->insert(
			$table,
			array(
				'mobile'      => $mobile,
				'name'        => $name,
				'code'        => $code,
				'status'      => 'pending',
				'attempts'    => 0,
				'user_id'     => 0,
				'ip_hash'     => Azin_Util::ip_hash( $ip ),
				'created_at'  => $now,
				'expires_at'  => $expires,
				'verified_at' => null,
			),
			array( '%s', '%s', '%s', '%s', '%d', '%d', '%s', '%s', '%s', '%s' )
		);
		if ( ! $inserted ) {
			return Azin_Rest::error( 'azin_server_error', 'خطای داخلی سرور. لطفاً دوباره تلاش کنید.', 500 );
		}
		$request_id = (int) $wpdb->insert_id;

		self::invalidate_previous_codes( $mobile, $request_id );

		// Deliver the code through every enabled channel (email / Telegram)
		// and keep the admin panel as the always-available fallback. Results
		// are persisted per request for support and auditing.
		$delivery = Azin_OTP_Delivery::deliver( $mobile, $name, $code, $expires );
		$wpdb->update(
			$table,
			array( 'delivery_status' => wp_json_encode( $delivery ) ),
			array( 'id' => $request_id ),
			array( '%s' ),
			array( '%d' )
		);
		$delivery_summary = Azin_OTP_Delivery::summary_for_api( $delivery );

		return new WP_REST_Response(
			array(
				'request_id' => $request_id,
				'expires_in' => self::OTP_TTL,
				'delivery'   => $delivery_summary,
				'message'    => Azin_OTP_Delivery::public_message( $delivery_summary ),
			),
			200
		);
	}

	/**
	 * POST /auth/verify-code.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function rest_verify_code( $request ) {
		$params = Azin_Util::json_params( $request );
		$mobile = Azin_Util::normalize_mobile( array_key_exists( 'mobile', $params ) ? $params['mobile'] : '' );
		if ( '' === $mobile ) {
			return Azin_Rest::error( 'azin_invalid_input', 'شماره موبایل نامعتبر است. لطفاً شماره را به شکل ۰۹۱۲۱۲۳۴۵۶۷ وارد کنید.', 400 );
		}
		if ( ! array_key_exists( 'code', $params ) || ! is_scalar( $params['code'] ) || '' === trim( (string) $params['code'] ) ) {
			return Azin_Rest::error( 'azin_invalid_input', 'کد تأیید را وارد کنید.', 400 );
		}
		$code = preg_replace( '/\D+/', '', Azin_Util::to_digits( (string) $params['code'] ) );
		$code = is_string( $code ) ? $code : '';

		$name = '';
		if ( array_key_exists( 'name', $params ) && null !== $params['name'] && '' !== $params['name'] ) {
			if ( ! is_scalar( $params['name'] ) ) {
				return Azin_Rest::error( 'azin_invalid_input', 'نام وارد شده نامعتبر است.', 400 );
			}
			$name = Azin_Util::str_cut( sanitize_text_field( (string) $params['name'] ), 190 );
		}

		$device = '';
		if ( array_key_exists( 'device', $params ) && is_scalar( $params['device'] ) ) {
			$device = (string) $params['device'];
		}
		if ( '' === trim( $device ) && isset( $_SERVER['HTTP_USER_AGENT'] ) && is_string( $_SERVER['HTTP_USER_AGENT'] ) ) {
			$device = $_SERVER['HTTP_USER_AGENT'];
		}

		// v2: brute-force protection on code verification. A 6-digit code with
		// only per-row attempt limits is still guessable across many pending
		// requests; limit attempts per mobile and per IP in addition to the
		// atomic per-code counter below.
		$ip         = Azin_Util::request_ip();
		$mobile_key = 'azin_rl_verify_m_' . md5( $mobile );
		$ip_key     = 'azin_rl_verify_ip_' . md5( $ip );
		$retry      = max(
			Azin_Util::rate_limit_retry( $mobile_key, 10 ),
			Azin_Util::rate_limit_retry( $ip_key, 60 )
		);
		if ( $retry > 0 ) {
			return Azin_Rest::rate_limited_error( $retry );
		}
		Azin_Util::rate_limit_hit( $mobile_key, 600 );
		Azin_Util::rate_limit_hit( $ip_key, 600 );

		self::expire_stale_codes();
		global $wpdb;
		$table = Azin_DB::otp_table();
		$row   = $wpdb->get_row(
			$wpdb->prepare(
				"SELECT * FROM {$table} WHERE mobile = %s AND status IN ('pending','relayed') ORDER BY id DESC LIMIT 1",
				$mobile
			)
		);

		if ( ! $row ) {
			$last = $wpdb->get_row(
				$wpdb->prepare( "SELECT * FROM {$table} WHERE mobile = %s ORDER BY id DESC LIMIT 1", $mobile )
			);
			if ( $last && 'expired' === (string) $last->status ) {
				return Azin_Rest::error( 'azin_code_expired', 'کد تأیید منقضی شده است. لطفاً کد جدید دریافت کنید.', 410 );
			}
			if ( $last && 'verified' === (string) $last->status ) {
				return Azin_Rest::error( 'azin_invalid_code', 'این کد قبلاً استفاده شده است. لطفاً کد جدید دریافت کنید.', 401 );
			}
			return Azin_Rest::error( 'azin_invalid_code', 'کد تأیید نادرست است. لطفاً کد جدید دریافت کنید.', 401 );
		}

		// The name may have been supplied at request-code time; fall back to it
		// when verify-code omits `name` so the new account gets a real display
		// name instead of the default «کاربر …».
		if ( '' === $name && isset( $row->name ) && is_string( $row->name ) && '' !== $row->name ) {
			$name = Azin_Util::str_cut( sanitize_text_field( $row->name ), 190 );
		}

		if ( (int) $row->attempts >= self::OTP_MAX_ATTEMPTS ) {
			$wpdb->query( $wpdb->prepare( "UPDATE {$table} SET status = 'expired' WHERE id = %d", (int) $row->id ) );
			return Azin_Rest::error( 'azin_code_expired', 'تعداد تلاش‌های ناموفق بیش از حد مجاز است. لطفاً کد جدید دریافت کنید.', 410 );
		}
		if ( strtotime( (string) $row->expires_at . ' UTC' ) <= time() ) {
			$wpdb->query( $wpdb->prepare( "UPDATE {$table} SET status = 'expired' WHERE id = %d", (int) $row->id ) );
			return Azin_Rest::error( 'azin_code_expired', 'کد تأیید منقضی شده است. لطفاً کد جدید دریافت کنید.', 410 );
		}

		if ( ! hash_equals( (string) $row->code, $code ) ) {
			// Atomic increment: concurrent guesses can never lose an attempt,
			// and the status flips to expired exactly when the cap is reached.
			$wpdb->query(
				$wpdb->prepare(
					"UPDATE {$table} SET status = IF(attempts + 1 >= %d, 'expired', status), attempts = attempts + 1 WHERE id = %d AND status IN ('pending','relayed') AND attempts < %d",
					self::OTP_MAX_ATTEMPTS,
					(int) $row->id,
					self::OTP_MAX_ATTEMPTS
				)
			);
			$fresh    = self::get_otp_row( (int) $row->id );
			$attempts = $fresh ? (int) $fresh->attempts : self::OTP_MAX_ATTEMPTS;
			if ( $attempts >= self::OTP_MAX_ATTEMPTS ) {
				return Azin_Rest::error( 'azin_code_expired', 'تعداد تلاش‌های ناموفق بیش از حد مجاز است. لطفاً کد جدید دریافت کنید.', 410 );
			}
			return Azin_Rest::error(
				'azin_invalid_code',
				'کد تأیید نادرست است. لطفاً دوباره تلاش کنید.',
				401,
				array( 'attempts_remaining' => self::OTP_MAX_ATTEMPTS - $attempts )
			);
		}

		// Atomically claim the code before creating/issuing anything.
		$now     = Azin_Util::now_mysql();
		$claimed = $wpdb->query(
			$wpdb->prepare(
				"UPDATE {$table} SET status = 'verified', verified_at = %s WHERE id = %d AND status IN ('pending','relayed') AND attempts < %d AND expires_at > %s",
				$now,
				(int) $row->id,
				self::OTP_MAX_ATTEMPTS,
				$now
			)
		);
		if ( ! $claimed ) {
			return Azin_Rest::error( 'azin_code_expired', 'این کد قبلاً استفاده شده یا منقضی شده است. لطفاً کد جدید دریافت کنید.', 410 );
		}

		list( $user, $created, $error ) = self::get_or_create_user( $mobile, $name );
		if ( $error || ! ( $user instanceof WP_User ) ) {
			// Release the code so the user can retry if user creation failed.
			$wpdb->query(
				$wpdb->prepare(
					"UPDATE {$table} SET status = %s, verified_at = NULL WHERE id = %d",
					(string) $row->status,
					(int) $row->id
				)
			);
			return Azin_Rest::error( 'azin_server_error', 'خطا در ایجاد حساب کاربری. لطفاً دوباره تلاش کنید.', 500 );
		}

		$wpdb->query(
			$wpdb->prepare(
				"UPDATE {$table} SET user_id = %d WHERE id = %d",
				(int) $user->ID,
				(int) $row->id
			)
		);
		if ( ! $created ) {
			self::maybe_apply_name( $user, $name );
		}

		$token = self::issue_token( (int) $user->ID, $device );

		return new WP_REST_Response(
			array(
				'token'      => $token['token'],
				'expires_at' => $token['expires_at'],
				'user'       => self::user_payload( $user ),
			),
			200
		);
	}

	/**
	 * GET /auth/me.
	 *
	 * @return WP_REST_Response
	 */
	public static function rest_me() {
		$user = wp_get_current_user();
		return new WP_REST_Response( array( 'user' => self::user_payload( $user ) ), 200 );
	}

	/**
	 * POST /auth/logout.
	 *
	 * @return WP_REST_Response
	 */
	public static function rest_logout() {
		self::revoke_current();
		return new WP_REST_Response( array( 'success' => true ), 200 );
	}

	/**
	 * Retired POST /auth/register.
	 *
	 * @return WP_Error
	 */
	public static function rest_deprecated_register() {
		return Azin_Rest::error(
			'azin_auth_deprecated',
			'ثبت‌نام با رمز عبور غیرفعال شده است. لطفاً شماره موبایل خود را وارد کرده و کد تأیید را دریافت کنید.',
			410
		);
	}

	/**
	 * Retired POST /auth/login.
	 *
	 * @return WP_Error
	 */
	public static function rest_deprecated_login() {
		return Azin_Rest::error(
			'azin_auth_deprecated',
			'ورود با رمز عبور غیرفعال شده است. لطفاً شماره موبایل خود را وارد کرده و کد تأیید را دریافت کنید.',
			410
		);
	}

	/* ---------------------------------------------------------------------
	 * Admin helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Pending/relayed, unexpired OTP requests for the admin panel.
	 *
	 * @param int $limit Max rows.
	 * @return array<int, object>
	 */
	public static function admin_pending_otp( $limit = 50 ) {
		global $wpdb;
		$table = Azin_DB::otp_table();
		self::expire_stale_codes();
		$rows = $wpdb->get_results(
			$wpdb->prepare(
				"SELECT * FROM {$table} WHERE status IN ('pending','relayed') AND expires_at > %s ORDER BY id DESC LIMIT %d",
				Azin_Util::now_mysql(),
				max( 1, (int) $limit )
			)
		);
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Recent finished OTP requests for the admin panel.
	 *
	 * @param int $limit Max rows.
	 * @return array<int, object>
	 */
	public static function admin_history_otp( $limit = 10 ) {
		global $wpdb;
		$table = Azin_DB::otp_table();
		self::expire_stale_codes();
		$rows = $wpdb->get_results(
			$wpdb->prepare(
				"SELECT * FROM {$table} WHERE status IN ('verified','expired') ORDER BY id DESC LIMIT %d",
				max( 1, (int) $limit )
			)
		);
		return is_array( $rows ) ? $rows : array();
	}

	/**
	 * Mark an OTP request as relayed by the admin.
	 *
	 * @param int $id Row ID.
	 * @return bool
	 */
	public static function mark_otp_relayed( $id ) {
		global $wpdb;
		$table = Azin_DB::otp_table();
		$done  = $wpdb->query(
			$wpdb->prepare(
				"UPDATE {$table} SET status = 'relayed' WHERE id = %d AND status = 'pending'",
				(int) $id
			)
		);
		return (bool) $done;
	}

	/**
	 * Count unexpired pending/relayed OTP requests.
	 *
	 * @return int
	 */
	public static function count_pending_otp() {
		global $wpdb;
		$table = Azin_DB::otp_table();
		return (int) $wpdb->get_var(
			$wpdb->prepare(
				"SELECT COUNT(*) FROM {$table} WHERE status IN ('pending','relayed') AND expires_at > %s",
				Azin_Util::now_mysql()
			)
		);
	}

	/**
	 * Remove OTP rows belonging to a WP user being deleted.
	 *
	 * Runs on `delete_user` before usermeta is removed, so both user_id and
	 * mobile lookups still work. This keeps WPCC/admin user deletion tidy.
	 *
	 * @param int $user_id User being deleted.
	 * @return void
	 */
	public static function on_delete_user( $user_id ) {
		$user_id = (int) $user_id;
		if ( $user_id <= 0 ) {
			return;
		}
		global $wpdb;
		$table  = Azin_DB::otp_table();
		$mobile = (string) get_user_meta( $user_id, 'azin_mobile', true );
		$wpdb->query( $wpdb->prepare( "DELETE FROM {$table} WHERE user_id = %d", $user_id ) );
		if ( '' !== $mobile ) {
			$wpdb->query( $wpdb->prepare( "DELETE FROM {$table} WHERE mobile = %s", $mobile ) );
		}
	}
}
