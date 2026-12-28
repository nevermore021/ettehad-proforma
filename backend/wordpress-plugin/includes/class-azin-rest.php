<?php
/**
 * REST bootstrap, public endpoints and shared REST helpers.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * REST controller helpers.
 */
class Azin_Rest {

	/**
	 * Register all `azin/v1` routes.
	 *
	 * @return void
	 */
	public static function register_routes() {
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/health',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'health' ),
				'permission_callback' => '__return_true',
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/app/config',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'app_config' ),
				'permission_callback' => '__return_true',
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/catalog',
			array(
				'methods'             => 'GET',
				'callback'            => array( __CLASS__, 'catalog' ),
				'permission_callback' => array( __CLASS__, 'require_auth' ),
			)
		);
		register_rest_route(
			AZIN_PROFORMA_REST_NS,
			'/brands',
			array(
				'methods'             => 'GET',
				'callback'            => array( 'Azin_Catalog', 'rest_brands' ),
				'permission_callback' => array( __CLASS__, 'require_auth' ),
			)
		);

		Azin_Auth::register_routes();
		Azin_Invoices::register_routes();
		Azin_AI::register_routes();
		Azin_Update::register_routes();
		Azin_Leads::register_routes();
		Azin_Notifications::register_routes();
		Azin_OCR::register_routes();
		Azin_Orders::register_routes();
		Azin_Price_Versions::register_routes();
		Azin_Reports::register_routes();
		Azin_Lab::register_routes();
		Azin_Custom_Sizes::register_routes();
	}

	/**
	 * Build a WordPress REST error with the contract's `data.status`.
	 *
	 * @param string               $code    Error code.
	 * @param string               $message Persian user-facing message.
	 * @param int                  $status  HTTP status.
	 * @param array<string, mixed> $extra   Extra data fields.
	 * @return WP_Error
	 */
	public static function error( $code, $message, $status, $extra = array() ) {
		return new WP_Error(
			(string) $code,
			(string) $message,
			array_merge( array( 'status' => (int) $status ), is_array( $extra ) ? $extra : array() )
		);
	}

	/**
	 * Build a 429 rate-limit error including seconds until reset.
	 *
	 * @param int $retry_after Seconds until the window resets.
	 * @return WP_Error
	 */
	public static function rate_limited_error( $retry_after ) {
		return self::error(
			'azin_rate_limited',
			'تعداد درخواست‌ها بیش از حد مجاز است. لطفاً کمی بعد دوباره تلاش کنید.',
			429,
			array( 'retry_after' => max( 1, (int) $retry_after ) )
		);
	}

	/**
	 * REST permission callback for app-token protected routes.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return true|WP_Error
	 */
	public static function require_auth( $request ) {
		$auth = Azin_Auth::authenticate( $request );
		if ( null === $auth ) {
			return self::error(
				'azin_unauthorized',
				'برای دسترسی به این بخش باید وارد حساب کاربری خود شوید یا نشست شما منقضی شده است. لطفاً دوباره وارد شوید.',
				401
			);
		}
		return true;
	}

	/**
	 * REST permission callback for admin-only helper routes.
	 *
	 * Accepts a WPCC API key acting as an administrator (WPCC has already set
	 * the current user before dispatch) or an app token belonging to a user
	 * with `manage_options`.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return true|WP_Error
	 */
	public static function require_admin( $request ) {
		Azin_Auth::authenticate( $request );
		if ( ! current_user_can( 'manage_options' ) ) {
			return self::error( 'azin_forbidden', 'دسترسی مدیر سایت برای این عملیات لازم است.', 403 );
		}
		return true;
	}

	/**
	 * Add the Retry-After header to rate-limited responses.
	 *
	 * @param WP_REST_Response $response Response.
	 * @return WP_REST_Response
	 */
	public static function add_rate_limit_headers( $response ) {
		if ( ! ( $response instanceof WP_REST_Response ) ) {
			return $response;
		}
		$data = $response->get_data();
		if (
			is_array( $data )
			&& isset( $data['code'], $data['data'] )
			&& 'azin_rate_limited' === $data['code']
			&& is_array( $data['data'] )
			&& isset( $data['data']['retry_after'] )
		) {
			$response->header( 'Retry-After', (string) max( 1, (int) $data['data']['retry_after'] ) );
		}
		return $response;
	}

	/**
	 * GET /health.
	 *
	 * @return WP_REST_Response
	 */
	public static function health() {
		return new WP_REST_Response(
			array(
				'ok'             => true,
				'plugin_version' => AZIN_PROFORMA_VERSION,
				'api_version'    => AZIN_PROFORMA_API_VERSION,
				'time'           => gmdate( 'c' ),
			),
			200
		);
	}

	/**
	 * GET /app/config.
	 *
	 * Public bootstrap metadata. Never includes the remote AI key or any
	 * other secret; `remote_ai` only carries an `enabled` boolean.
	 *
	 * @return WP_REST_Response
	 */
	public static function app_config() {
		$catalog  = Azin_Config::catalog_data();
		$settings = Azin_Config::get_settings();
		$models   = Azin_Config::models();
		$remote   = array(
			'enabled' => Azin_Config::remote_ai_configured( $settings ),
		);
		if ( $remote['enabled'] ) {
			$remote['provider'] = Azin_Config::remote_ai_is_opencode( $settings ) ? 'opencode_go' : 'openai_compatible';
			$remote['model']    = (string) $settings['remote_ai_model'];
		}
		$models['remote_ai'] = $remote;

		$endpoints = array(
			'request_code'     => '/auth/request-code',
			'verify_code'      => '/auth/verify-code',
			'register'         => '/auth/register',
			'login'            => '/auth/login',
			'me'               => '/auth/me',
			'logout'           => '/auth/logout',
			'catalog'          => '/catalog',
			'brands'           => '/brands',
			'invoices'         => '/invoices',
			'contact_requests' => '/contact-requests',
			'notifications'    => '/notifications',
			'ocr_jobs'         => '/ocr/jobs',
			'ai_extract'       => '/ai/extract',
			'update'           => '/app/update',
			'orders'           => '/orders',
			'verify_invoice'   => '/verify/invoice/{id}',
		);

		$data = array(
			'app'       => array(
				'name'             => AZIN_PROFORMA_NAME,
				'brand'            => is_array( $catalog ) && isset( $catalog['brand'] ) ? (string) $catalog['brand'] : '',
				'min_android_api'  => AZIN_PROFORMA_MIN_ANDROID_API,
				'server_time'      => gmdate( 'c' ),
			),
			'catalog'   => Azin_Config::catalog_summary(),
			'models'    => $models,
			'endpoints' => $endpoints,
		);

		return new WP_REST_Response( $data, 200 );
	}

	/**
	 * GET /catalog?brand=<slug> (auth required, default iran-ettehad).
	 *
	 * Returns the catalog JSON for the requested brand with `brand_id`
	 * populated, plus `variant_count` and `server_time`. Unknown brands get
	 * `404 azin_brand_not_found`; known brands without a verified list get a
	 * valid empty catalog.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return WP_REST_Response|WP_Error
	 */
	public static function catalog( $request ) {
		$brand_raw = $request->get_param( 'brand' );
		$slug      = 'iran-ettehad';
		if ( null !== $brand_raw && '' !== $brand_raw ) {
			if ( ! is_scalar( $brand_raw ) ) {
				return self::error( 'azin_brand_not_found', 'برند مورد نظر یافت نشد.', 404 );
			}
			$slug = Azin_Catalog::sanitize_slug( (string) $brand_raw );
			if ( '' === $slug ) {
				$slug = 'iran-ettehad';
			}
		}
		$catalog = Azin_Catalog::catalog_for_slug( $slug );
		if ( null === $catalog ) {
			return self::error( 'azin_brand_not_found', 'برند مورد نظر یافت نشد.', 404 );
		}
		$catalog['brand_id']      = $slug;
		$catalog['variant_count'] = Azin_Config::catalog_variant_count( $catalog );
		$catalog['server_time']   = gmdate( 'c' );
		return new WP_REST_Response( $catalog, 200 );
	}
}
