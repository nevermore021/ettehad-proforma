<?php
/**
 * OTP delivery channels: email (wp_mail or explicit SMTP) and Telegram Bot.
 *
 * Every channel is best-effort and independent: a failure in one never blocks
 * the admin-panel relay, never prevents the other channel, and never exposes
 * the code in logs, API responses or the database except the hashed/OTP row
 * that already stores it for verification.
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Delivery service used by Azin_Auth::rest_request_code().
 */
class Azin_OTP_Delivery {

	const STATUS_SENT     = 'sent';
	const STATUS_FAILED   = 'failed';
	const STATUS_DISABLED = 'disabled';

	/**
	 * Human labels for admin UI.
	 *
	 * @param string $status Status key.
	 * @return string
	 */
	public static function status_label( $status ) {
		$labels = array(
			self::STATUS_SENT     => 'ارسال شد',
			self::STATUS_FAILED   => 'ناموفق',
			self::STATUS_DISABLED => 'غیرفعال',
		);
		return isset( $labels[ $status ] ) ? $labels[ $status ] : '—';
	}

	/**
	 * Remove secrets/control chars from an error before storing/displaying it.
	 *
	 * @param string $text  Raw error text.
	 * @param array  $extra Additional secret values to redact.
	 * @return string
	 */
	protected static function safe_error( $text, $extra = array() ) {
		$text = preg_replace( '/[\x00-\x1F\x7F]+/', ' ', (string) $text );
		$text = is_string( $text ) ? trim( $text ) : '';
		foreach ( $extra as $secret ) {
			$secret = (string) $secret;
			if ( '' !== $secret ) {
				$text = str_replace( $secret, '[redacted]', $text );
			}
		}
		return Azin_Util::str_cut( $text, 220 );
	}

	/**
	 * Public (API) summary: statuses only, never internal errors or recipients.
	 *
	 * @param array $result Full delivery result.
	 * @return array{email:string,telegram:string,sms:string,admin_panel:string}
	 */
	public static function summary_for_api( $result ) {
		return array(
			'email'       => isset( $result['email']['status'] ) ? (string) $result['email']['status'] : self::STATUS_DISABLED,
			'telegram'    => isset( $result['telegram']['status'] ) ? (string) $result['telegram']['status'] : self::STATUS_DISABLED,
			'sms'         => isset( $result['sms']['status'] ) ? (string) $result['sms']['status'] : self::STATUS_DISABLED,
			'admin_panel' => 'available',
		);
	}

	/**
	 * Build the message shown to the app user from real channel outcomes.
	 *
	 * @param array $summary API summary.
	 * @return string
	 */
	public static function public_message( $summary ) {
		$channels = array();
		if ( self::STATUS_SENT === ( $summary['email'] ?? '' ) ) {
			$channels[] = 'ایمیل مدیر';
		}
		if ( self::STATUS_SENT === ( $summary['telegram'] ?? '' ) ) {
			$channels[] = 'تلگرام';
		}
		if ( self::STATUS_SENT === ( $summary['sms'] ?? '' ) ) {
			$channels[] = 'پیامک';
		}
		if ( ! empty( $channels ) ) {
			return 'کد تأیید ارسال شد. لطفاً ' . implode( ' و ', $channels ) . ' را بررسی کنید و کد ۶ رقمی را وارد نمایید.';
		}
		return 'ارسال خودکار ایمیل/تلگرام/پیامک در حال حاضر موفق نبود؛ کد در پنل مدیر سایت ثبت شده است. لطفاً از پشتیبانی درخواست کد کنید.';
	}

	/**
	 * Deliver a freshly generated OTP through all enabled channels.
	 *
	 * @param string $mobile        Normalized Iranian mobile.
	 * @param string $name          Optional customer name.
	 * @param string $code          6-digit code.
	 * @param string $expires_mysql Expiry (UTC MySQL).
	 * @return array{email:array<string,mixed>,telegram:array<string,mixed>,sms:array<string,mixed>}
	 */
	public static function deliver( $mobile, $name, $code, $expires_mysql ) {
		$settings = Azin_Config::get_settings();
		$result   = array();
		$result['telegram'] = self::deliver_telegram( $settings, $mobile, $name, $code, $expires_mysql );
		$result['email']    = self::deliver_email( $settings, $mobile, $name, $code, $expires_mysql );
		// SMS is opt-in: only runs when enabled AND a provider is attached via
		// the `azin_sms_provider` filter. No vendor HTTP call is built in.
		if ( class_exists( 'Azin_SMS' ) ) {
			$result['sms'] = Azin_SMS::deliver_otp( $settings, $mobile, $name, $code, $expires_mysql );
		} else {
			$result['sms'] = array( 'enabled' => false, 'status' => self::STATUS_DISABLED, 'detail' => '', 'at' => gmdate( 'c' ) );
		}
		return $result;
	}

	/**
	 * Send one OTP message to each configured Telegram chat.
	 *
	 * @param array  $settings      Settings.
	 * @param string $mobile        Mobile.
	 * @param string $name          Name.
	 * @param string $code          OTP.
	 * @param string $expires_mysql Expiry.
	 * @return array<string,mixed>
	 */
	protected static function deliver_telegram( $settings, $mobile, $name, $code, $expires_mysql ) {
		$out = array(
			'enabled' => ! empty( $settings['otp_telegram_enabled'] ),
			'status'  => self::STATUS_DISABLED,
			'detail'  => '',
			'at'      => gmdate( 'c' ),
		);
		if ( ! $out['enabled'] ) {
			return $out;
		}
		$token = trim( (string) ( $settings['otp_telegram_bot_token'] ?? '' ) );
		$chats = self::parse_chat_ids( (string) ( $settings['otp_telegram_chat_ids'] ?? '' ) );
		if ( '' === $token || empty( $chats ) ) {
			$out['status'] = self::STATUS_FAILED;
			$out['detail'] = 'توکن یا شناسه چت تلگرام تنظیم نشده است.';
			return $out;
		}
		$api_base = trim( (string) ( $settings['otp_telegram_api_base'] ?? '' ) );
		if ( '' === $api_base ) {
			$api_base = 'https://api.telegram.org';
		}
		$api_base = untrailingslashit( $api_base );
		$api_scheme = strtolower( (string) wp_parse_url( $api_base, PHP_URL_SCHEME ) );
		$api_host   = (string) wp_parse_url( $api_base, PHP_URL_HOST );
		if (
			! in_array( $api_scheme, array( 'https', 'http' ), true ) ||
			'' === $api_host ||
			! filter_var( $api_base, FILTER_VALIDATE_URL )
		) {
			$out['status'] = self::STATUS_FAILED;
			$out['detail'] = 'آدرس API تلگرام نامعتبر است.';
			return $out;
		}
		// Keep the bot token out of any debug output/URL query; the token is
		// part of the path by design of the Bot API and is redacted on errors.
		$api_base = rtrim( $api_base, '/' );

		$expires_local = wp_date( 'H:i', (int) strtotime( $expires_mysql . ' UTC' ) );
		$lines         = array(
			'🔐 کد تأیید ورود — پیش‌فاکتور آذین',
			'',
			'کد: ' . $code,
			'شماره موبایل: ' . $mobile,
			'' !== $name ? 'نام: ' . $name : '',
			'اعتبار: ۱۰ دقیقه (تا ' . $expires_local . ' به وقت سایت)',
			'',
			'این کد را در اپلیکیشن وارد کنید. اگر درخواست ورود نداده‌اید، این پیام را نادیده بگیرید.',
		);
		$text = implode( "\n", array_values( array_filter( $lines, 'strlen' ) ) );

		$sent      = 0;
		$last_err  = '';
		foreach ( $chats as $chat_id ) {
			$response = wp_remote_post(
				$api_base . '/bot' . $token . '/sendMessage',
				array(
					'timeout' => 10,
					'body'    => array(
						'chat_id'                  => $chat_id,
						'text'                     => $text,
						'disable_web_page_preview' => 'true',
					),
				)
			);
			if ( is_wp_error( $response ) ) {
				$last_err = self::safe_error( $response->get_error_message(), array( $token ) );
				continue;
			}
			$http = (int) wp_remote_retrieve_response_code( $response );
			$body = json_decode( (string) wp_remote_retrieve_body( $response ), true );
			if ( 200 === $http && is_array( $body ) && ! empty( $body['ok'] ) ) {
				$sent++;
				continue;
			}
			$desc     = is_array( $body ) && isset( $body['description'] ) ? (string) $body['description'] : 'HTTP ' . $http;
			$last_err = self::safe_error( 'Telegram: ' . $desc, array( $token ) );
		}

		if ( $sent > 0 ) {
			$out['status'] = self::STATUS_SENT;
			$out['detail'] = $sent . ' از ' . count( $chats ) . ' چت';
			if ( '' !== $last_err ) {
				$out['detail'] .= ' — برخی ناموفق: ' . $last_err;
			}
		} else {
			$out['status'] = self::STATUS_FAILED;
			$out['detail'] = '' !== $last_err ? $last_err : 'ارسال تلگرام ناموفق بود.';
		}
		return $out;
	}

	/**
	 * Send the OTP email through wp_mail (PHP mail or configured SMTP).
	 *
	 * @param array  $settings      Settings.
	 * @param string $mobile        Mobile.
	 * @param string $name          Name.
	 * @param string $code          OTP.
	 * @param string $expires_mysql Expiry.
	 * @return array<string,mixed>
	 */
	protected static function deliver_email( $settings, $mobile, $name, $code, $expires_mysql ) {
		$out = array(
			'enabled' => ! empty( $settings['otp_email_enabled'] ),
			'status'  => self::STATUS_DISABLED,
			'detail'  => '',
			'at'      => gmdate( 'c' ),
		);
		if ( ! $out['enabled'] ) {
			return $out;
		}
		$recipients = self::parse_emails( (string) ( $settings['otp_email_recipients'] ?? '' ) );
		if ( empty( $recipients ) ) {
			$admin_email = (string) get_option( 'admin_email' );
			if ( is_email( $admin_email ) ) {
				$recipients[] = $admin_email;
			}
		}
		if ( empty( $recipients ) ) {
			$out['status'] = self::STATUS_FAILED;
			$out['detail'] = 'گیرنده ایمیل معتبری تنظیم نشده است.';
			return $out;
		}

		$from      = '';
		$from_name = sanitize_text_field( (string) ( $settings['otp_email_from_name'] ?? '' ) );
		if ( '' === $from_name ) {
			$from_name = wp_specialchars_decode( (string) get_bloginfo( 'name' ), ENT_QUOTES );
		}
		$cfg_from = trim( (string) ( $settings['otp_email_from'] ?? '' ) );
		if ( is_email( $cfg_from ) ) {
			$from = $cfg_from;
		}

		$smtp_password = (string) ( $settings['otp_smtp_password'] ?? '' );
		$bot_token     = (string) ( $settings['otp_telegram_bot_token'] ?? '' );
		$secrets       = array( $smtp_password, $bot_token );

		$site_name     = wp_specialchars_decode( (string) get_bloginfo( 'name' ), ENT_QUOTES );
		$expires_local = wp_date( 'Y-m-d H:i', (int) strtotime( $expires_mysql . ' UTC' ) );
		$panel_url     = admin_url( 'options-general.php?page=azin-proforma#azin-otp-requests' );

		$lines   = array();
		$lines[] = 'سلام،';
		$lines[] = '';
		$lines[] = 'درخواست ورود به اپلیکیشن «پیش‌فاکتور» ثبت شد.';
		$lines[] = 'شماره موبایل: ' . $mobile;
		if ( '' !== $name ) {
			$lines[] = 'نام: ' . $name;
		}
		$lines[] = '';
		$lines[] = 'کد تأیید: ' . $code;
		$lines[] = '';
		$lines[] = 'اعتبار کد: ۱۰ دقیقه (تا ' . $expires_local . ' به وقت سایت)';
		$lines[] = 'کد یک‌بارمصرف است و پس از ۵ تلاش ناموفق باطل می‌شود.';
		$lines[] = '';
		$lines[] = 'اگر شما این درخواست را نداده‌اید، این ایمیل را نادیده بگیرید و کد را در اختیار کسی قرار ندهید.';
		$lines[] = '';
		$lines[] = 'مدیریت درخواست‌های ورود: ' . $panel_url;
		$lines[] = $site_name;
		$body    = implode( "\n", $lines );
		$subject = '[' . AZIN_PROFORMA_NAME . '] کد تأیید ورود ' . $mobile;

		$failed  = '';
		$catcher = static function ( $error ) use ( &$failed ) {
			if ( is_wp_error( $error ) ) {
				$failed = (string) $error->get_error_message();
			}
		};
		$smtp_hook = null;
		if ( ! empty( $settings['otp_smtp_enabled'] ) && '' !== trim( (string) ( $settings['otp_smtp_host'] ?? '' ) ) ) {
			$smtp_hook = static function ( $phpmailer ) use ( $settings, $from, $from_name, $smtp_password ) {
				$phpmailer->isSMTP();
				$phpmailer->Host    = trim( (string) $settings['otp_smtp_host'] );
				$port               = (int) ( $settings['otp_smtp_port'] ?? 587 );
				$phpmailer->Port    = $port > 0 ? $port : 587;
				$secure             = strtolower( (string) ( $settings['otp_smtp_secure'] ?? 'tls' ) );
				$user               = trim( (string) ( $settings['otp_smtp_username'] ?? '' ) );
				$phpmailer->SMTPAuth   = '' !== $user;
				$phpmailer->Username   = $user;
				$phpmailer->Password   = $smtp_password;
				$phpmailer->SMTPAutoTLS = 'tls' === $secure;
				if ( 'ssl' === $secure || 'tls' === $secure ) {
					$phpmailer->SMTPSecure = $secure;
				} else {
					$phpmailer->SMTPSecure = '';
				}
				$phpmailer->Timeout = 8;
				if ( '' !== $from ) {
					$phpmailer->setFrom( $from, $from_name );
				}
			};
			add_action( 'phpmailer_init', $smtp_hook, 99 );
		}
		$from_filter = null;
		if ( '' !== $from ) {
			$from_filter = static function () use ( $from ) {
				return $from;
			};
			add_filter( 'wp_mail_from', $from_filter, 99 );
		}
		$from_name_filter = null;
		if ( '' !== $from_name ) {
			$from_name_filter = static function () use ( $from_name ) {
				return $from_name;
			};
			add_filter( 'wp_mail_from_name', $from_name_filter, 99 );
		}
		add_action( 'wp_mail_failed', $catcher );

		$headers = array( 'Content-Type: text/plain; charset=UTF-8' );
		$ok      = false;
		try {
			$ok = (bool) wp_mail( $recipients, $subject, $body, $headers );
		} catch ( Throwable $e ) {
			$failed = (string) $e->getMessage();
			$ok     = false;
		} finally {
			remove_action( 'wp_mail_failed', $catcher );
			if ( $smtp_hook ) {
				remove_action( 'phpmailer_init', $smtp_hook, 99 );
			}
			if ( $from_filter ) {
				remove_filter( 'wp_mail_from', $from_filter, 99 );
			}
			if ( $from_name_filter ) {
				remove_filter( 'wp_mail_from_name', $from_name_filter, 99 );
			}
		}

		if ( $ok && '' === $failed ) {
			$out['status'] = self::STATUS_SENT;
			$out['detail'] = count( $recipients ) . ' گیرنده';
		} else {
			$out['status'] = self::STATUS_FAILED;
			$out['detail'] = self::safe_error( '' !== $failed ? $failed : 'wp_mail returned false', $secrets );
		}
		return $out;
	}

	/**
	 * Parse a comma/space separated list of valid emails.
	 *
	 * @param string $raw Raw value.
	 * @return array<int,string>
	 */
	public static function parse_emails( $raw ) {
		$items = preg_split( '/[\s,;]+/', trim( (string) $raw ) );
		$out   = array();
		foreach ( is_array( $items ) ? $items : array() as $item ) {
			$item = trim( (string) $item );
			if ( '' !== $item && is_email( $item ) ) {
				$out[] = $item;
			}
		}
		return array_slice( array_values( array_unique( $out ) ), 0, 5 );
	}

	/**
	 * Parse Telegram chat IDs (numeric IDs or @channel names).
	 *
	 * @param string $raw Raw value.
	 * @return array<int,string>
	 */
	public static function parse_chat_ids( $raw ) {
		$items = preg_split( '/[\s,;]+/', trim( (string) $raw ) );
		$out   = array();
		foreach ( is_array( $items ) ? $items : array() as $item ) {
			$item = trim( (string) $item );
			if ( preg_match( '/^-?\d{5,20}$/', $item ) || preg_match( '/^@[A-Za-z0-9_]{4,64}$/', $item ) ) {
				$out[] = $item;
			}
		}
		return array_slice( array_values( array_unique( $out ) ), 0, 5 );
	}
}
