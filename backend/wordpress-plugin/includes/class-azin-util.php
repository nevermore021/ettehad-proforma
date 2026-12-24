<?php
/**
 * Small, dependency-free helpers shared by the Azin Proforma API plugin.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Utility helpers.
 */
class Azin_Util {

	/**
	 * Current UTC time in MySQL format.
	 *
	 * @return string
	 */
	public static function now_mysql() {
		return gmdate( 'Y-m-d H:i:s' );
	}

	/**
	 * Convert a UTC MySQL datetime into an ISO-8601 string.
	 *
	 * @param string $mysql Datetime in UTC.
	 * @return string
	 */
	public static function iso_from_mysql( $mysql ) {
		$mysql = (string) $mysql;
		if ( '' === $mysql || 0 === strpos( $mysql, '0000-00-00' ) ) {
			return gmdate( 'c' );
		}
		$timestamp = strtotime( $mysql . ' UTC' );
		if ( false === $timestamp ) {
			return gmdate( 'c' );
		}
		return gmdate( 'c', $timestamp );
	}

	/**
	 * Validate a strict `YYYY-MM-DD` date.
	 *
	 * @param mixed $value Candidate date.
	 * @return bool
	 */
	public static function is_iso_date( $value ) {
		if ( ! is_string( $value ) || ! preg_match( '/^\d{4}-\d{2}-\d{2}$/', $value ) ) {
			return false;
		}
		$date = DateTimeImmutable::createFromFormat( '!Y-m-d', $value );
		return ( $date instanceof DateTimeImmutable ) && ( $date->format( 'Y-m-d' ) === $value );
	}

	/**
	 * Convert Persian and Arabic-Indic digits to Latin digits.
	 *
	 * @param string $value Input string.
	 * @return string
	 */
	public static function to_digits( $value ) {
		$value = (string) $value;
		$map   = array(
			'۰' => '0', '۱' => '1', '۲' => '2', '۳' => '3', '۴' => '4',
			'۵' => '5', '۶' => '6', '۷' => '7', '۸' => '8', '۹' => '9',
			'٠' => '0', '١' => '1', '٢' => '2', '٣' => '3', '٤' => '4',
			'٥' => '5', '٦' => '6', '٧' => '7', '٨' => '8', '٩' => '9',
		);
		return strtr( $value, $map );
	}

	/**
	 * Normalize an Iranian mobile number to `09xxxxxxxxx`.
	 *
	 * Accepts 09xxxxxxxxx, 9xxxxxxxxx, +989xxxxxxxxx, 00989xxxxxxxxx and
	 * common separators. Returns an empty string when invalid.
	 *
	 * @param mixed $raw Raw input.
	 * @return string
	 */
	public static function normalize_mobile( $raw ) {
		if ( ! is_scalar( $raw ) ) {
			return '';
		}
		$value = trim( (string) $raw );
		$value = self::to_digits( $value );
		$value = preg_replace( '/[\s\-\(\)\.]+/', '', $value );
		$value = preg_replace( '/^\+/', '', $value );
		if ( ! is_string( $value ) ) {
			return '';
		}
		if ( preg_match( '/^0098(\d{10})$/', $value, $matches ) ) {
			$value = '0' . $matches[1];
		} elseif ( preg_match( '/^98(\d{10})$/', $value, $matches ) ) {
			$value = '0' . $matches[1];
		} elseif ( preg_match( '/^9(\d{9})$/', $value, $matches ) ) {
			$value = '0' . $value;
		}
		return preg_match( '/^09\d{9}$/', $value ) ? $value : '';
	}

	/**
	 * Multibyte-safe string length with a plain strlen fallback.
	 *
	 * @param string $value Input.
	 * @return int
	 */
	public static function str_len( $value ) {
		$value = (string) $value;
		return function_exists( 'mb_strlen' ) ? (int) mb_strlen( $value, 'UTF-8' ) : strlen( $value );
	}

	/**
	 * Truncate a string to a maximum number of characters.
	 *
	 * @param string $value Input.
	 * @param int    $max   Maximum characters.
	 * @return string
	 */
	public static function str_cut( $value, $max ) {
		$value = (string) $value;
		$max   = (int) $max;
		if ( self::str_len( $value ) <= $max ) {
			return $value;
		}
		return function_exists( 'mb_substr' ) ? mb_substr( $value, 0, $max, 'UTF-8' ) : substr( $value, 0, $max );
	}

	/**
	 * Parse a numeric value (int/float/numeric string, Persian digits allowed).
	 *
	 * @param mixed $value Raw value.
	 * @return int|float|null
	 */
	public static function to_number( $value ) {
		if ( is_int( $value ) || is_float( $value ) ) {
			if ( is_float( $value ) && ( is_nan( $value ) || is_infinite( $value ) ) ) {
				return null;
			}
			return $value;
		}
		if ( is_string( $value ) ) {
			$value = trim( self::to_digits( $value ) );
			$value = str_replace( array( ',', '٬', ' ', "\xc2\xa0" ), '', $value );
			if ( '' === $value || ! is_numeric( $value ) ) {
				return null;
			}
			$number = $value + 0;
			if ( is_float( $number ) && ( is_nan( $number ) || is_infinite( $number ) ) ) {
				return null;
			}
			return $number;
		}
		return null;
	}

	/**
	 * Parse a non-negative integer value (integer-valued floats accepted).
	 *
	 * @param mixed $value Raw value.
	 * @return int|null
	 */
	public static function to_nonneg_int( $value ) {
		$number = self::to_number( $value );
		if ( null === $number || $number < 0 || floor( $number ) !== (float) $number || $number > 9000000000000000 ) {
			return null;
		}
		return (int) $number;
	}

	/**
	 * Parse a positive number; integral values are returned as int.
	 *
	 * @param mixed $value Raw value.
	 * @return int|float|null
	 */
	public static function to_positive_number( $value ) {
		$number = self::to_number( $value );
		if ( null === $number || $number <= 0 || $number > 1000000 ) {
			return null;
		}
		if ( is_float( $number ) && floor( $number ) === $number && $number <= PHP_INT_MAX ) {
			return (int) $number;
		}
		return $number;
	}

	/**
	 * Extract the JSON object body of a REST request.
	 *
	 * @param WP_REST_Request $request Request.
	 * @return array<string, mixed>
	 */
	public static function json_params( $request ) {
		$params = $request->get_json_params();
		if ( ! is_array( $params ) ) {
			$params = $request->get_body_params();
		}
		return is_array( $params ) ? $params : array();
	}

	/**
	 * Convert a scalar REST value to a string safely.
	 *
	 * @param mixed $value Raw value.
	 * @return string
	 */
	public static function scalar_string( $value ) {
		return is_scalar( $value ) ? trim( (string) $value ) : '';
	}

	/**
	 * Client IP used for rate limiting (per contract: REMOTE_ADDR).
	 *
	 * @return string
	 */
	public static function request_ip() {
		$ip = isset( $_SERVER['REMOTE_ADDR'] ) ? trim( (string) $_SERVER['REMOTE_ADDR'] ) : '';
		return filter_var( $ip, FILTER_VALIDATE_IP ) ? $ip : '0.0.0.0';
	}

	/**
	 * Hash an IP for storage in the OTP/contact tables.
	 *
	 * @param string $ip IP address.
	 * @return string 64-char hex.
	 */
	public static function ip_hash( $ip ) {
		return hash( 'sha256', (string) $ip . '|' . wp_salt( 'auth' ) );
	}

	/**
	 * Cast a manifest boolean-ish value.
	 *
	 * @param mixed $value Raw value.
	 * @return bool
	 */
	public static function to_bool( $value ) {
		if ( is_bool( $value ) ) {
			return $value;
		}
		if ( is_string( $value ) ) {
			$lower = strtolower( trim( $value ) );
			if ( in_array( $lower, array( '1', 'true', 'yes', 'on' ), true ) ) {
				return true;
			}
			if ( in_array( $lower, array( '', '0', 'false', 'no', 'off' ), true ) ) {
				return false;
			}
		}
		return (bool) $value;
	}

	/**
	 * Mask a secret for display in the admin panel.
	 *
	 * @param string $secret Secret value.
	 * @return string
	 */
	public static function mask_secret( $secret ) {
		$secret = (string) $secret;
		if ( '' === $secret ) {
			return '';
		}
		if ( strlen( $secret ) <= 6 ) {
			return str_repeat( '•', 8 );
		}
		return str_repeat( '•', 8 ) . substr( $secret, -4 );
	}

	/**
	 * Read a transient rate-limit state.
	 *
	 * @param string $key Transient key.
	 * @return array{count:int, reset:int}
	 */
	public static function rate_limit_state( $key ) {
		$state = get_transient( $key );
		if ( ! is_array( $state ) || ! isset( $state['count'], $state['reset'] ) ) {
			return array( 'count' => 0, 'reset' => 0 );
		}
		if ( (int) $state['reset'] <= time() ) {
			return array( 'count' => 0, 'reset' => 0 );
		}
		return array( 'count' => (int) $state['count'], 'reset' => (int) $state['reset'] );
	}

	/**
	 * Seconds until a rate limit window resets; 0 when under the limit.
	 *
	 * @param string $key   Transient key.
	 * @param int    $limit Maximum hits in the window.
	 * @return int
	 */
	public static function rate_limit_retry( $key, $limit ) {
		$state = self::rate_limit_state( $key );
		if ( $state['count'] >= (int) $limit ) {
			return max( 1, $state['reset'] - time() );
		}
		return 0;
	}

	/**
	 * Record one hit against a fixed-window rate limit.
	 *
	 * @param string $key    Transient key.
	 * @param int    $window Window length in seconds.
	 * @return int New count.
	 */
	public static function rate_limit_hit( $key, $window ) {
		$now   = time();
		$state = self::rate_limit_state( $key );
		if ( $state['reset'] <= $now ) {
			$state = array(
				'count' => 0,
				'reset' => $now + (int) $window,
			);
		}
		++$state['count'];
		set_transient( $key, $state, max( 1, $state['reset'] - $now ) );
		return (int) $state['count'];
	}
}
