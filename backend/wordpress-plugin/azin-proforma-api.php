<?php
/**
 * Plugin Name: Azin Proforma API
 * Plugin URI: https://mohsenfathiai.ir/
 * Description: REST API, phone OTP relay and admin settings for the Azin Proforma (پیش‌فاکتور آذین) Android app.
 * Version: 2.2.1
 * Requires at least: 6.5
 * Requires PHP: 8.1
 * Author: Azin New Pipe Iran
 * License: GPL-2.0-or-later
 * License URI: https://www.gnu.org/licenses/gpl-2.0.html
 * Text Domain: azin-proforma-api
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

define( 'AZIN_PROFORMA_FILE', __FILE__ );
define( 'AZIN_PROFORMA_DIR', plugin_dir_path( __FILE__ ) );

require_once AZIN_PROFORMA_DIR . 'includes/config.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-util.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-db.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-catalog.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-sms.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-auth.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-otp-delivery.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-leads.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-notifications.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-ocr.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-invoices.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-orders.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-size.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-price-versions.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-reports.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-lab.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-custom-sizes.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-ai.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-update.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-admin.php';
require_once AZIN_PROFORMA_DIR . 'includes/class-azin-rest.php';

register_activation_hook( __FILE__, array( 'Azin_DB', 'activate' ) );

add_action( 'rest_api_init', array( 'Azin_Rest', 'register_routes' ) );
add_action( 'rest_api_init', 'azin_proforma_load_user_admin_includes', 1 );
add_action( 'init', array( 'Azin_DB', 'maybe_upgrade' ), 1 );
add_action( 'delete_user', array( 'Azin_Auth', 'on_delete_user' ) );
add_filter( 'rest_post_dispatch', array( 'Azin_Rest', 'add_rate_limit_headers' ), 10, 1 );
add_filter( 'rest_pre_dispatch', 'azin_proforma_rest_pre_dispatch', 10, 3 );
// Priority 1: rescue our app bearer token before WPCC's priority-20 handler
// mistakes it for an invalid WPCC API key (see Azin_Auth::capture_rest_authorization).
add_filter( 'rest_authentication_errors', array( 'Azin_Auth', 'capture_rest_authorization' ), 1 );

Azin_Admin::init();

/**
 * Make `wp_delete_user()` available during REST requests.
 *
 * WP Control Center's DELETE /wpcc/v1/users/{id} handler calls
 * `wp_delete_user()` without loading `wp-admin/includes/user.php`, which is
 * not loaded on REST requests and causes a fatal error. Loading the admin
 * user API here (on rest_api_init, before dispatch) fixes that endpoint and
 * lets our `delete_user` cleanup hook run. Harmless if another plugin or a
 * future WPCC release loads it already.
 *
 * @return void
 */
function azin_proforma_load_user_admin_includes() {
	if ( ! function_exists( 'wp_delete_user' ) ) {
		require_once ABSPATH . 'wp-admin/includes/user.php';
	}
}

/**
 * Keep our REST namespace free of PHP notices/warnings in responses.
 *
 * Errors are still logged according to the site's normal configuration; only
 * on-screen display is suppressed for `azin/v1` requests.
 *
 * @param mixed           $result  Dispatch result (short-circuit value).
 * @param WP_REST_Server  $server  REST server.
 * @param WP_REST_Request $request Request.
 * @return mixed
 */
function azin_proforma_rest_pre_dispatch( $result, $server, $request ) {
	if ( $request instanceof WP_REST_Request ) {
		$route = (string) $request->get_route();
		if ( 0 === strpos( $route, '/' . AZIN_PROFORMA_REST_NS ) && function_exists( 'ini_set' ) ) {
			@ini_set( 'display_errors', '0' ); // phpcs:ignore WordPress.PHP.NoSilencedErrors.Discouraged, WordPress.PHP.IniSet.display_errors_Disallowed
		}
	}
	return $result;
}
