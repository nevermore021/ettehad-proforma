<?php
/**
 * Pluggable SMS provider interface for OTP delivery.
 *
 * This plugin ships NO vendor HTTP calls. A site owner (or another plugin)
 * attaches a provider through the `azin_sms_provider` filter:
 *
 *     add_filter( 'azin_sms_provider', function ( $provider ) {
 *         return new My_SMS_Provider(); // object with send( $mobile, $text, $context )
 *     } );
 *
 * `send()` must return `array( 'ok' => bool, 'detail' => string )` or a
 * WP_Error. The provider is the only component that talks to the SMS vendor;
 * it can read its credentials from `Azin_Config::get_settings()` (for example
 * `otp_sms_api_key` / `otp_sms_sender`) and is responsible for timeouts/retries.
 *
 * When `otp_sms_enabled` is on AND a provider object is attached, OTP delivery
 * adds an `sms` channel (`sent|failed|disabled`) to the `delivery` summary.
 * Without a provider the channel is reported as `disabled` and email/Telegram/
 * admin-panel delivery keep working unchanged.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * SMS provider bridge.
 */
class Azin_SMS {

	const STATUS_SENT     = 'sent';
	const STATUS_FAILED   = 'failed';
	const STATUS_DISABLED = 'disabled';

	/**
	 * Resolve the attached provider object, if any.
	 *
	 * @return object|null Object exposing send( $mobile, $text, $context ).
	 */
	public static function provider() {
		$provider = apply_filters( 'azin_sms_provider', null );
		if ( is_object( $provider ) && method_exists( $provider, 'send' ) ) {
			return $provider;
		}
		return null;
	}

	/**
	 * Whether a usable provider object is currently attached.
	 *
	 * @return bool
	 */
	public static function provider_attached() {
		return null !== self::provider();
	}

	/**
	 * Whether the SMS channel is enabled in settings.
	 *
	 * @param array<string,mixed>|null $settings Optional settings.
	 * @return bool
	 */
	public static function is_enabled( $settings = null ) {
		if ( null === $settings ) {
			$settings = Azin_Config::get_settings();
		}
		return ! empty( $settings['otp_sms_enabled'] );
	}

	/**
	 * Build the OTP SMS text.
	 *
	 * @param string $code         6-digit code.
	 * @param string $name         Optional customer name.
	 * @param string $expires_mysql Expiry (UTC MySQL).
	 * @return string
	 */
	public static function otp_text( $code, $name = '', $expires_mysql = '' ) {
		$lines = array(
			'پیش‌فاکتور آذین — کد تأیید ورود',
			'کد: ' . (string) $code,
		);
		if ( '' !== (string) $name ) {
			$lines[] = 'نام: ' . (string) $name;
		}
		$lines[] = 'اعتبار: ۱۰ دقیقه. این کد را در اختیار دیگران قرار ندهید.';
		return implode( "\n", $lines );
	}

	/**
	 * Redact secrets/control characters and truncate provider detail text.
	 *
	 * @param mixed        $text    Raw detail.
	 * @param array<int,string> $secrets Extra secret strings to redact.
	 * @return string
	 */
	public static function safe_detail( $text, $secrets = array() ) {
		$text = is_scalar( $text ) ? (string) $text : '';
		$text = preg_replace( '/[\x00-\x1F\x7F]+/', ' ', $text );
		$text = is_string( $text ) ? trim( $text ) : '';
		foreach ( $secrets as $secret ) {
			$secret = is_scalar( $secret ) ? (string) $secret : '';
			if ( '' !== $secret ) {
				$text = str_replace( $secret, '[redacted]', $text );
			}
		}
		return function_exists( 'mb_substr' ) ? mb_substr( $text, 0, 220, 'UTF-8' ) : substr( $text, 0, 220 );
	}

	/**
	 * Deliver an OTP through the attached provider, when enabled.
	 *
	 * Never throws: provider exceptions/WP_Errors become `failed` and never
	 * block the other channels. The API key is not passed in `$context`; the
	 * provider reads it from Azin_Config::get_settings() (or its own storage).
	 *
	 * @param array<string,mixed> $settings      Settings.
	 * @param string              $mobile        Normalized mobile.
	 * @param string              $name          Optional name.
	 * @param string              $code          OTP code.
	 * @param string              $expires_mysql Expiry (UTC MySQL).
	 * @return array{enabled:bool,status:string,detail:string,at:string}
	 */
	public static function deliver_otp( $settings, $mobile, $name, $code, $expires_mysql ) {
		$out = array(
			'enabled' => ! empty( $settings['otp_sms_enabled'] ),
			'status'  => self::STATUS_DISABLED,
			'detail'  => '',
			'at'      => gmdate( 'c' ),
		);
		if ( ! $out['enabled'] ) {
			return $out;
		}
		$provider = self::provider();
		if ( ! $provider ) {
			// Enabled without a provider: report disabled, not failed; email /
			// Telegram / admin panel remain available.
			$out['detail'] = 'ارائه‌دهنده پیامک متصل نشده است (فیلتر azin_sms_provider).';
			return $out;
		}

		$api_key = isset( $settings['otp_sms_api_key'] ) ? (string) $settings['otp_sms_api_key'] : '';
		$sender  = isset( $settings['otp_sms_sender'] ) ? (string) $settings['otp_sms_sender'] : '';
		$context = array(
			'type'       => 'otp',
			'code'       => (string) $code,
			'name'       => (string) $name,
			'expires_at' => (string) $expires_mysql,
			'sender'     => $sender,
			'provider'   => isset( $settings['otp_sms_provider'] ) ? (string) $settings['otp_sms_provider'] : '',
		);
		$text = self::otp_text( $code, $name, $expires_mysql );

		try {
			$result = $provider->send( (string) $mobile, $text, $context );
		} catch ( Throwable $e ) {
			$result = new WP_Error( 'azin_sms_exception', (string) $e->getMessage() );
		}

		if ( is_wp_error( $result ) ) {
			$out['status'] = self::STATUS_FAILED;
			$out['detail'] = self::safe_detail( $result->get_error_message(), array( $api_key ) );
			return $out;
		}
		if ( is_array( $result ) && ! empty( $result['ok'] ) ) {
			$out['status'] = self::STATUS_SENT;
			$out['detail'] = self::safe_detail( isset( $result['detail'] ) ? $result['detail'] : '', array( $api_key ) );
			return $out;
		}
		$detail = is_array( $result ) && isset( $result['detail'] ) ? $result['detail'] : 'پاسخ نامعتبر از ارائه‌دهنده پیامک';
		$out['status'] = self::STATUS_FAILED;
		$out['detail'] = self::safe_detail( '' !== (string) $detail ? $detail : 'ارسال پیامک ناموفق بود.', array( $api_key ) );
		return $out;
	}
}
