<?php
/**
 * Minimal WordPress stubs for the pure-PHP unit harness.
 *
 * This is NOT a WordPress bootstrap: it only defines the handful of functions
 * used by pure helpers in class-azin-util.php, class-azin-invoices.php,
 * class-azin-price-versions.php, class-azin-sms.php, class-azin-otp-delivery.php
 * and class-azin-orders.php. No database, HTTP or WordPress installation is
 * needed. Run: php scripts/php-unit/run.php
 *
 * @package Azin_Proforma
 */

define( 'ABSPATH', __DIR__ . '/' );
define( 'AZIN_PROFORMA_REST_NS', 'azin/v1' );
define( 'AZIN_PROFORMA_DIR', dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/' );
if ( ! defined( 'WP_CONTENT_DIR' ) ) {
	define( 'WP_CONTENT_DIR', rtrim( sys_get_temp_dir(), '/\\' ) . '/azin-php-unit-wp-content' );
}

if ( ! function_exists( 'trailingslashit' ) ) {
	function trailingslashit( $value ) {
		return rtrim( (string) $value, '/\\' ) . '/';
	}
}
if ( ! function_exists( 'wp_parse_url' ) ) {
	function wp_parse_url( $url, $component = -1 ) {
		return parse_url( $url, $component );
	}
}
if ( ! class_exists( 'WP_REST_Response' ) ) {
	class WP_REST_Response {
		public $data;
		public $status;
		public function __construct( $data = null, $status = 200 ) {
			$this->data   = $data;
			$this->status = (int) $status;
		}
		public function get_data() {
			return $this->data;
		}
		public function get_status() {
			return $this->status;
		}
	}
}
if ( ! class_exists( 'WP_REST_Request' ) ) {
	class WP_REST_Request {
		protected $params = array();
		protected $method = 'GET';
		protected $headers = array();
		protected $json = null;
		protected $files = array();
		protected $query = null;
		protected $body = null;
		public function __construct( $params = array(), $method = 'GET', $headers = array(), $json = null, $files = array(), $query = null, $body = null ) {
			$this->params = is_array( $params ) ? $params : array();
			$this->method = strtoupper( (string) $method );
			if ( is_array( $headers ) ) {
				foreach ( $headers as $name => $value ) {
					$this->headers[ strtolower( str_replace( '_', '-', (string) $name ) ) ] = $value;
				}
			}
			$this->json  = is_array( $json ) ? $json : null;
			$this->files = is_array( $files ) ? $files : array();
			$this->query = is_array( $query ) ? $query : null;
			$this->body  = is_array( $body ) ? $body : null;
		}
		public function get_param( $key ) {
			return array_key_exists( $key, $this->params ) ? $this->params[ $key ] : null;
		}
		public function get_json_params() {
			return $this->json;
		}
		public function get_body_params() {
			return null === $this->body ? array() : $this->body;
		}
		public function get_query_params() {
			return null === $this->query ? $this->params : $this->query;
		}
		public function get_header( $name ) {
			$key = strtolower( str_replace( '_', '-', (string) $name ) );
			return array_key_exists( $key, $this->headers ) ? $this->headers[ $key ] : null;
		}
		public function get_method() {
			return $this->method;
		}
		public function get_file_params() {
			return $this->files;
		}
	}
}
if ( ! function_exists( 'register_rest_route' ) ) {
	function register_rest_route( $namespace, $route, $args = array() ) {
		return true;
	}
}

if ( ! isset( $GLOBALS['azin_test_options'] ) ) {
	$GLOBALS['azin_test_options'] = array();
}
if ( ! isset( $GLOBALS['azin_test_filters'] ) ) {
	$GLOBALS['azin_test_filters'] = array();
}
if ( ! isset( $GLOBALS['azin_test_option_autoload'] ) ) {
	$GLOBALS['azin_test_option_autoload'] = array();
}
if ( ! isset( $GLOBALS['azin_test_transients'] ) ) {
	$GLOBALS['azin_test_transients'] = array();
}

class WP_Error {
	protected $code;
	protected $message;
	protected $data;

	public function __construct( $code = '', $message = '', $data = '' ) {
		$this->code    = $code;
		$this->message = $message;
		$this->data    = $data;
	}
	public function get_error_code() {
		return $this->code;
	}
	public function get_error_message() {
		return $this->message;
	}
	public function get_error_data() {
		return $this->data;
	}
}

function is_wp_error( $thing ) {
	return $thing instanceof WP_Error;
}

function apply_filters( $tag, $value, ...$args ) {
	foreach ( ( $GLOBALS['azin_test_filters'][ $tag ] ?? array() ) as $callback ) {
		$value = $callback( $value, ...$args );
	}
	return $value;
}

function get_option( $name, $default = false ) {
	return array_key_exists( $name, $GLOBALS['azin_test_options'] ) ? $GLOBALS['azin_test_options'][ $name ] : $default;
}

function add_option( $name, $value = '', $deprecated = '', $autoload = 'yes' ) {
	if ( array_key_exists( $name, $GLOBALS['azin_test_options'] ) ) {
		return false;
	}
	$GLOBALS['azin_test_options'][ $name ] = $value;
	$GLOBALS['azin_test_option_autoload'][ $name ] = $autoload;
	return true;
}

function update_option( $name, $value, $autoload = null ) {
	$GLOBALS['azin_test_options'][ $name ] = $value;
	if ( null !== $autoload ) {
		$GLOBALS['azin_test_option_autoload'][ $name ] = $autoload ? 'yes' : 'no';
	}
	return true;
}

function get_transient( $name ) {
	if ( ! array_key_exists( $name, $GLOBALS['azin_test_transients'] ) ) {
		return false;
	}
	$item = $GLOBALS['azin_test_transients'][ $name ];
	if ( (int) $item['expires'] > 0 && (int) $item['expires'] <= time() ) {
		unset( $GLOBALS['azin_test_transients'][ $name ] );
		return false;
	}
	return $item['value'];
}

function set_transient( $name, $value, $expiration = 0 ) {
	$expiration = (int) $expiration;
	$GLOBALS['azin_test_transients'][ $name ] = array(
		'value'   => $value,
		'expires' => $expiration > 0 ? time() + $expiration : 0,
	);
	return true;
}

function delete_transient( $name ) {
	unset( $GLOBALS['azin_test_transients'][ $name ] );
	return true;
}

function rest_url( $path = '' ) {
	return 'https://example.test/wp-json/' . ltrim( (string) $path, '/' );
}

function add_query_arg( $args, $url = null ) {
	if ( ! is_array( $args ) ) {
		return $url;
	}
	$sep = false === strpos( (string) $url, '?' ) ? '?' : '&';
	return $url . $sep . http_build_query( $args );
}

function wp_salt( $scheme = 'auth' ) {
	return 'azin-unit-test-salt';
}

function wp_generate_password( $length = 12, $special = true, $extra = false ) {
	return bin2hex( random_bytes( max( 1, (int) $length / 2 ) ) );
}

function is_email( $email ) {
	return false !== filter_var( (string) $email, FILTER_VALIDATE_EMAIL );
}

function sanitize_text_field( $value ) {
	return trim( strip_tags( (string) $value ) );
}

function sanitize_textarea_field( $value ) {
	return trim( strip_tags( (string) $value ) );
}

function sanitize_key( $key ) {
	return preg_replace( '/[^a-z0-9_\-]/', '', strtolower( (string) $key ) );
}

if ( ! function_exists( 'absint' ) ) {
	function absint( $maybeint ) {
		return abs( (int) $maybeint );
	}
}

function wp_json_encode( $value ) {
	return json_encode( $value, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES );
}

function get_current_user_id() {
	return isset( $GLOBALS['azin_test_user_id'] ) ? (int) $GLOBALS['azin_test_user_id'] : 0;
}

function current_user_can( $capability ) {
	$caps = isset( $GLOBALS['azin_test_caps'] ) && is_array( $GLOBALS['azin_test_caps'] ) ? $GLOBALS['azin_test_caps'] : array();
	return ! empty( $caps[ (string) $capability ] );
}

/**
 * Minimal $wpdb stub: every query returns "no row" by default. Tests may set
 * `$GLOBALS['wpdb']->get_row_handler` to return a row object (e.g. a price
 * version) for snapshot resolution tests.
 */
class Azin_Test_WPDB {
	public $prefix = 'wp_';
	public $insert_id = 0;
	public $get_row_handler = null;
	public $get_results_handler = null;
	public $get_var_handler = null;
	public $insert_handler = null;
	public $update_handler = null;
	public $delete_handler = null;
	public $query_handler = null;
	public $insert_calls = array();
	public $update_calls = array();
	public $delete_calls = array();
	public $query_calls = array();
	public function prepare( $query, ...$args ) {
		return (string) $query;
	}
	public function esc_like( $text ) {
		return addcslashes( (string) $text, '_%\\' );
	}
	public function get_row( $query = '' ) {
		if ( is_callable( $this->get_row_handler ) ) {
			return call_user_func( $this->get_row_handler, $query );
		}
		return null;
	}
	public function get_results( $query = '' ) {
		if ( is_callable( $this->get_results_handler ) ) {
			return call_user_func( $this->get_results_handler, $query );
		}
		return array();
	}
	public function get_var( $query = '' ) {
		if ( is_callable( $this->get_var_handler ) ) {
			return call_user_func( $this->get_var_handler, $query );
		}
		return null;
	}
	public function get_col( $query = '' ) {
		return array();
	}
	public function query( $query = '' ) {
		$this->query_calls[] = (string) $query;
		if ( is_callable( $this->query_handler ) ) {
			return call_user_func( $this->query_handler, $query );
		}
		return 0;
	}
	public function insert( $table, $data, $format = null ) {
		$this->insert_calls[] = array( 'table' => $table, 'data' => $data, 'format' => $format );
		if ( is_callable( $this->insert_handler ) ) {
			return call_user_func( $this->insert_handler, $table, $data, $format );
		}
		return false;
	}
	public function update( $table, $data, $where, $format = null, $where_format = null ) {
		$this->update_calls[] = array( 'table' => $table, 'data' => $data, 'where' => $where, 'format' => $format, 'where_format' => $where_format );
		if ( is_callable( $this->update_handler ) ) {
			return call_user_func( $this->update_handler, $table, $data, $where, $format, $where_format );
		}
		return 0;
	}
	public function delete( $table, $where, $where_format = null ) {
		$this->delete_calls[] = array( 'table' => $table, 'where' => $where, 'where_format' => $where_format );
		if ( is_callable( $this->delete_handler ) ) {
			return call_user_func( $this->delete_handler, $table, $where, $where_format );
		}
		return 0;
	}
}
$GLOBALS['wpdb'] = new Azin_Test_WPDB();

$azin_root = dirname( __DIR__, 2 ) . '/backend/wordpress-plugin/includes/';
require_once $azin_root . 'class-azin-util.php';
require_once $azin_root . 'class-azin-db.php';
require_once $azin_root . 'config.php';
require_once $azin_root . 'class-azin-catalog.php';
require_once $azin_root . 'class-azin-invoices.php';
require_once $azin_root . 'class-azin-price-versions.php';
require_once $azin_root . 'class-azin-sms.php';
require_once $azin_root . 'class-azin-otp-delivery.php';
require_once $azin_root . 'class-azin-orders.php';
require_once $azin_root . 'class-azin-reports.php';
require_once $azin_root . 'class-azin-custom-sizes.php';
require_once $azin_root . 'class-azin-lab.php';
require_once $azin_root . 'class-azin-update.php';
require_once $azin_root . 'class-azin-ai.php';
require_once $azin_root . 'class-azin-rest.php';

if ( ! function_exists( 'esc_url_raw' ) ) {
	/** Minimal URL sanitizer stub for admin sanitize_settings tests. */
	function esc_url_raw( $url, $protocols = null ) {
		return trim( (string) $url );
	}
}
if ( ! function_exists( 'add_settings_error' ) ) {
	/** Capture admin settings errors for tests. */
	function add_settings_error( $setting, $code, $message, $type = 'error' ) {
		if ( ! isset( $GLOBALS['azin_test_settings_errors'] ) || ! is_array( $GLOBALS['azin_test_settings_errors'] ) ) {
			$GLOBALS['azin_test_settings_errors'] = array();
		}
		$GLOBALS['azin_test_settings_errors'][] = array( 'setting' => $setting, 'code' => $code, 'message' => $message, 'type' => $type );
	}
}
