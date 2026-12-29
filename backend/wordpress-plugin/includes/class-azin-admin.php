<?php
/**
 * Admin settings page: Settings → پیش‌فاکتور آذین.
 *
 * Sections:
 * - «درخواست‌های ورود» (OTP relay list / «کپی شد / اطلاع دادم» action)
 * - «برندها و کاتالوگ» (read-only brand + catalog summary)
 * - «درخواست‌های دریافت لیست» (leads: filters, search, update, CSV export)
 * - «اعلان‌ها» (create global notification + recent list)
 * - «گزارش OCR/AI» (recent jobs + counts)
 * - Remote AI settings + system status
 *
 * @package Azin_Proforma
 */

defined( 'ABSPATH' ) || exit;

/**
 * Admin UI.
 */
class Azin_Admin {

	const OPTION_GROUP = 'azin_proforma_settings';
	const PAGE_SLUG    = 'azin-proforma';

	/**
	 * Register admin hooks.
	 *
	 * @return void
	 */
	public static function init() {
		add_action( 'admin_menu', array( __CLASS__, 'menu' ) );
		add_action( 'admin_init', array( __CLASS__, 'register_settings' ) );
		add_action( 'admin_post_azin_otp_mark_relayed', array( __CLASS__, 'handle_mark_relayed' ) );
		add_action( 'admin_post_azin_lead_update', array( __CLASS__, 'handle_lead_update' ) );
		add_action( 'admin_post_azin_lead_csv', array( __CLASS__, 'handle_lead_csv' ) );
		add_action( 'admin_post_azin_notification_create', array( __CLASS__, 'handle_notification_create' ) );
		add_action( 'admin_post_azin_ai_discover', array( __CLASS__, 'handle_ai_discover' ) );
		add_action( 'admin_post_azin_price_version_form', array( 'Azin_Price_Versions', 'handle_admin_form' ) );
		add_action( 'admin_post_azin_price_version_action', array( 'Azin_Price_Versions', 'handle_admin_action' ) );
		add_action( 'admin_post_azin_price_version_csv', array( 'Azin_Price_Versions', 'handle_admin_csv' ) );
		Azin_Reports::init_admin();
		Azin_Lab::init_admin();
		Azin_Custom_Sizes::init_admin();
	}

	/**
	 * Add the Settings submenu page.
	 *
	 * @return void
	 */
	public static function menu() {
		add_options_page(
			'پیش‌فاکتور آذین',
			'پیش‌فاکتور آذین',
			'manage_options',
			self::PAGE_SLUG,
			array( __CLASS__, 'render_page' )
		);
	}

	/* ---------------------------------------------------------------------
	 * Settings API (remote AI + model override)
	 * ------------------------------------------------------------------ */

	/**
	 * Register the settings option, section and fields.
	 *
	 * @return void
	 */
	public static function register_settings() {
		register_setting(
			self::OPTION_GROUP,
			'azin_settings',
			array(
				'type'              => 'array',
				'description'       => 'تنظیمات افزونه پیش‌فاکتور آذین',
				'sanitize_callback' => array( __CLASS__, 'sanitize_settings' ),
				'default'           => Azin_Config::default_settings(),
				'show_in_rest'      => false,
			)
		);

		add_settings_section(
			'azin_remote_ai',
			'تنظیمات سرویس هوش مصنوعی آنلاین (اختیاری)',
			array( __CLASS__, 'render_ai_section' ),
			self::PAGE_SLUG
		);

		add_settings_field(
			'azin_remote_ai_url',
			'آدرس سرویس',
			array( __CLASS__, 'field_remote_ai_url' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_url' )
		);
		add_settings_field(
			'azin_remote_ai_model',
			'نام مدل',
			array( __CLASS__, 'field_remote_ai_model' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_model' )
		);
		add_settings_field(
			'azin_remote_ai_key',
			'کلید API',
			array( __CLASS__, 'field_remote_ai_key' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_key' )
		);
		add_settings_field(
			'azin_remote_ai_session',
			'شناسه نشست OpenCode Go',
			array( __CLASS__, 'field_remote_ai_session' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_session' )
		);
		add_settings_field(
			'azin_remote_ai_max_tokens',
			'حداکثر توکن پاسخ',
			array( __CLASS__, 'field_remote_ai_max_tokens' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_max_tokens' )
		);
		add_settings_field(
			'azin_remote_ai_thinking',
			'حالت تفکر مدل',
			array( __CLASS__, 'field_remote_ai_thinking' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_thinking' )
		);
		add_settings_field(
			'azin_remote_ai_fallback_models',
			'مدل‌های جایگزین (CSV)',
			array( __CLASS__, 'field_remote_ai_fallback_models' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_fallback_models' )
		);
		add_settings_field(
			'azin_remote_ai_verifier_model',
			'مدل بازبین (Verifier)',
			array( __CLASS__, 'field_remote_ai_verifier_model' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_verifier_model' )
		);
		add_settings_field(
			'azin_remote_ai_available_models',
			'مدل‌های قابل انتخاب (CSV)',
			array( __CLASS__, 'field_remote_ai_available_models' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_available_models' )
		);
		add_settings_field(
			'azin_remote_ai_verify_threshold',
			'آستانه بازبینی خودکار',
			array( __CLASS__, 'field_remote_ai_verify_threshold' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_verify_threshold' )
		);
		add_settings_field(
			'azin_remote_ai_max_attempts',
			'حداکثر تلاش مدل‌ها',
			array( __CLASS__, 'field_remote_ai_max_attempts' ),
			self::PAGE_SLUG,
			'azin_remote_ai',
			array( 'label_for' => 'azin_remote_ai_max_attempts' )
		);

		add_settings_section(
			'azin_otp_delivery',
			'کانال‌های ارسال کد ورود (ایمیل / تلگرام)',
			array( __CLASS__, 'render_otp_delivery_section' ),
			self::PAGE_SLUG
		);
	}

	/**
	 * Render the OTP delivery channel settings (email/SMTP/Telegram).
	 *
	 * Secrets are never printed back: only a masked hint and a clear checkbox.
	 *
	 * @return void
	 */
	public static function render_otp_delivery_section() {
		$settings = Azin_Config::get_settings();
		$tg_on    = ! empty( $settings['otp_telegram_enabled'] );
		$mail_on  = ! empty( $settings['otp_email_enabled'] );
		$smtp_on  = ! empty( $settings['otp_smtp_enabled'] );
		$tg_token = (string) ( $settings['otp_telegram_bot_token'] ?? '' );
		$smtp_pw  = (string) ( $settings['otp_smtp_password'] ?? '' );
		$sms_on   = ! empty( $settings['otp_sms_enabled'] );
		$sms_key  = (string) ( $settings['otp_sms_api_key'] ?? '' );
		$sms_attached = class_exists( 'Azin_SMS' ) && Azin_SMS::provider_attached();
		?>
		<p>کد تأیید ورود به‌صورت خودکار از طریق کانال‌های فعال ارسال می‌شود و همیشه در جدول «درخواست‌های ورود» همین صفحه برای پشتیبانی نمایش داده می‌شود. ایمیل و تلگرام مستقل‌اند؛ اگر یکی ناموفق باشد دیگری و پنل مدیر باقی می‌ماند.</p>
		<table class="form-table" role="presentation">
			<tr>
				<th scope="row">ایمیل</th>
				<td>
					<input type="hidden" name="azin_settings[otp_email_enabled]" value="0" />
					<label><input type="checkbox" name="azin_settings[otp_email_enabled]" value="1" <?php checked( $mail_on ); ?> /> ارسال کد با ایمیل</label>
					<p class="description">اگر خالی باشد، به ایمیل مدیر سایت (<code dir="ltr"><?php echo esc_html( (string) get_option( 'admin_email' ) ); ?></code>) ارسال می‌شود. برای اطمینان از تحویل، SMTP زیر را تنظیم کنید.</p>
				</td>
			</tr>
			<tr>
				<th scope="row"><label for="azin_otp_email_recipients">گیرندگان ایمیل</label></th>
				<td>
					<input type="text" id="azin_otp_email_recipients" name="azin_settings[otp_email_recipients]" value="<?php echo esc_attr( (string) ( $settings['otp_email_recipients'] ?? '' ) ); ?>" class="large-text" dir="ltr" placeholder="admin@example.com, sales@example.com" autocomplete="off" />
					<p class="description">حداکثر ۵ ایمیل، جدا با ویرگول. خالی = ایمیل مدیر سایت. هر ایمیل یک کپی از کد را دریافت می‌کند؛ فقط ایمیل‌های متعلق به تیم مجاز را وارد کنید.</p>
				</td>
			</tr>
			<tr>
				<th scope="row"><label for="azin_otp_email_from">فرستنده ایمیل</label></th>
				<td>
					<input type="email" id="azin_otp_email_from" name="azin_settings[otp_email_from]" value="<?php echo esc_attr( (string) ( $settings['otp_email_from'] ?? '' ) ); ?>" class="regular-text" dir="ltr" placeholder="no-reply@mohsenfathiai.ir" autocomplete="off" />
					<input type="text" name="azin_settings[otp_email_from_name]" value="<?php echo esc_attr( (string) ( $settings['otp_email_from_name'] ?? '' ) ); ?>" class="regular-text" placeholder="نام فرستنده (اختیاری)" />
					<p class="description">خالی = پیش‌فرض وردپرس. برای Gmail/SMTP معمولاً همان ایمیل حساب SMTP را وارد کنید.</p>
				</td>
			</tr>
			<tr>
				<th scope="row">SMTP اختصاصی (توصیه‌شده)</th>
				<td>
					<input type="hidden" name="azin_settings[otp_smtp_enabled]" value="0" />
					<label><input type="checkbox" name="azin_settings[otp_smtp_enabled]" value="1" <?php checked( $smtp_on ); ?> /> ارسال ایمیل از طریق SMTP به‌جای mail() هاست</label>
					<div style="display:grid;grid-template-columns:minmax(180px,1fr) 90px 120px;gap:8px;max-width:640px;margin-top:8px">
						<input type="text" name="azin_settings[otp_smtp_host]" value="<?php echo esc_attr( (string) ( $settings['otp_smtp_host'] ?? '' ) ); ?>" placeholder="smtp.gmail.com" dir="ltr" autocomplete="off" aria-label="SMTP host" />
						<input type="number" name="azin_settings[otp_smtp_port]" value="<?php echo esc_attr( (string) (int) ( $settings['otp_smtp_port'] ?? 587 ) ); ?>" min="1" max="65535" placeholder="587" dir="ltr" aria-label="SMTP port" />
						<select name="azin_settings[otp_smtp_secure]" aria-label="SMTP encryption">
							<?php foreach ( array( 'tls' => 'STARTTLS (587)', 'ssl' => 'SSL (465)', 'none' => 'بدون رمزنگاری' ) as $val => $label ) : ?>
								<option value="<?php echo esc_attr( $val ); ?>" <?php selected( (string) ( $settings['otp_smtp_secure'] ?? 'tls' ), $val ); ?>><?php echo esc_html( $label ); ?></option>
							<?php endforeach; ?>
						</select>
						<input type="text" name="azin_settings[otp_smtp_username]" value="<?php echo esc_attr( (string) ( $settings['otp_smtp_username'] ?? '' ) ); ?>" placeholder="نام کاربری SMTP (غالباً ایمیل کامل)" dir="ltr" autocomplete="off" style="grid-column:span 2" aria-label="SMTP username" />
						<input type="password" name="azin_settings[otp_smtp_password]" value="" placeholder="<?php echo '' !== $smtp_pw ? esc_attr( 'رمز ذخیره شده: ' . Azin_Util::mask_secret( $smtp_pw ) . ' — برای تغییر، جدید را وارد کنید' ) : esc_attr( 'رمز SMTP / App Password' ); ?>" dir="ltr" autocomplete="new-password" aria-label="SMTP password" />
					</div>
					<?php if ( '' !== $smtp_pw ) : ?>
						<label style="display:inline-flex;align-items:center;gap:6px;margin-top:6px"><input type="checkbox" name="azin_settings[otp_smtp_password_clear]" value="1" /> حذف رمز SMTP ذخیره‌شده</label>
					<?php endif; ?>
					<p class="description">مثال Gmail: <code dir="ltr">smtp.gmail.com:587</code> با STARTTLS و «App Password» (نه رمز اصلی حساب). رمز فقط در دیتابیس سرور ذخیره می‌شود و در این فرم نمایش داده نمی‌شود.</p>
				</td>
			</tr>
			<tr>
				<th scope="row">تلگرام</th>
				<td>
					<input type="hidden" name="azin_settings[otp_telegram_enabled]" value="0" />
					<label><input type="checkbox" name="azin_settings[otp_telegram_enabled]" value="1" <?php checked( $tg_on ); ?> /> ارسال خودکار کد به چت تلگرام</label>
					<p class="description">با فعال بودن این کانال، پس از هر درخواست ورود، کد ۶ رقمی فوراً به چت‌های زیر ارسال می‌شود.</p>
				</td>
			</tr>
			<tr>
				<th scope="row"><label for="azin_otp_telegram_chat_ids">شناسه چت‌های تلگرام</label></th>
				<td>
					<input type="text" id="azin_otp_telegram_chat_ids" name="azin_settings[otp_telegram_chat_ids]" value="<?php echo esc_attr( (string) ( $settings['otp_telegram_chat_ids'] ?? '' ) ); ?>" class="regular-text" dir="ltr" placeholder="123456789" autocomplete="off" />
					<p class="description">شناسه عددی چت خصوصی/گروه یا <code dir="ltr">@channel</code>؛ حداکثر ۵ مورد با ویرگول. برای دریافت شناسه می‌توانید به ربات <code dir="ltr">@userinfobot</code> پیام دهید.</p>
				</td>
			</tr>
			<tr>
				<th scope="row"><label for="azin_otp_telegram_bot_token">توکن ربات تلگرام</label></th>
				<td>
					<input type="password" id="azin_otp_telegram_bot_token" name="azin_settings[otp_telegram_bot_token]" value="" class="regular-text" dir="ltr" autocomplete="new-password" placeholder="<?php echo '' !== $tg_token ? esc_attr( 'توکن ذخیره شده: ' . Azin_Util::mask_secret( $tg_token ) . ' — برای تغییر، جدید را وارد کنید' ) : esc_attr( '123456789:AA...' ); ?>" />
					<?php if ( '' !== $tg_token ) : ?>
						<label style="display:inline-flex;align-items:center;gap:6px;margin-top:6px"><input type="checkbox" name="azin_settings[otp_telegram_bot_token_clear]" value="1" /> حذف توکن ذخیره‌شده</label>
					<?php endif; ?>
					<p class="description">توکن از <code dir="ltr">@BotFather</code>. توکن فقط در سرور ذخیره می‌شود و هرگز در پاسخ API، خروجی اپ یا لاگ‌ها نمایش داده نمی‌شود.</p>
				</td>
			</tr>
			<tr>
				<th scope="row"><label for="azin_otp_telegram_api_base">آدرس API تلگرام</label></th>
				<td>
					<input type="url" id="azin_otp_telegram_api_base" name="azin_settings[otp_telegram_api_base]" value="<?php echo esc_attr( (string) ( $settings['otp_telegram_api_base'] ?? 'https://api.telegram.org' ) ); ?>" class="regular-text code" dir="ltr" autocomplete="off" />
					<p class="description">پیش‌فرض <code dir="ltr">https://api.telegram.org</code>. فقط در صورت استفاده از درگاه/پروکسی سازگار با Bot API تغییر دهید.</p>
				</td>
			</tr>
			<tr>
				<th scope="row">پیامک (SMS) — رابط قابل تعویض</th>
				<td>
					<input type="hidden" name="azin_settings[otp_sms_enabled]" value="0" />
					<label><input type="checkbox" name="azin_settings[otp_sms_enabled]" value="1" <?php checked( $sms_on ); ?> /> ارسال کد با پیامک</label>
					<p class="description">
						افزونه هیچ سرویس پیامکی را مستقیم صدا نمی‌زند؛ برای فعال شدن واقعی باید یک ارائه‌دهنده با فیلتر <code dir="ltr">azin_sms_provider</code> متصل شود که متد <code dir="ltr">send($mobile, $text, $context)</code> دارد و <code dir="ltr">{ok, detail}</code> یا <code dir="ltr">WP_Error</code> برگرداند. مستندات و نمونه در <code dir="ltr">docs/API_CONTRACT.md</code> آمده است.
						وضعیت فعلی: <?php echo $sms_attached ? '<strong style="color:#008a20">ارائه‌دهنده متصل است</strong>' : '<strong style="color:#996800">هیچ ارائه‌دهنده‌ای متصل نیست</strong> (کانال sms در پاسخ API «disabled» گزارش می‌شود)'; ?>.
					</p>
				</td>
			</tr>
			<tr>
				<th scope="row"><label for="azin_otp_sms_provider">شناسه ارائه‌دهنده</label></th>
				<td>
					<input type="text" id="azin_otp_sms_provider" name="azin_settings[otp_sms_provider]" value="<?php echo esc_attr( (string) ( $settings['otp_sms_provider'] ?? '' ) ); ?>" class="regular-text" dir="ltr" placeholder="kavenegar / melipayamak / custom" autocomplete="off" />
					<p class="description">فقط برچسب/شناسه برای ثبت در context و پنل؛ اتصال واقعی از طریق فیلتر انجام می‌شود.</p>
				</td>
			</tr>
			<tr>
				<th scope="row"><label for="azin_otp_sms_sender">شماره/خط فرستنده</label></th>
				<td>
					<input type="text" id="azin_otp_sms_sender" name="azin_settings[otp_sms_sender]" value="<?php echo esc_attr( (string) ( $settings['otp_sms_sender'] ?? '' ) ); ?>" class="regular-text" dir="ltr" placeholder="10004346" autocomplete="off" />
					<p class="description">اختیاری؛ در context ارسالی به ارائه‌دهنده قرار می‌گیرد.</p>
				</td>
			</tr>
			<tr>
				<th scope="row"><label for="azin_otp_sms_api_key">کلید API پیامک</label></th>
				<td>
					<input type="password" id="azin_otp_sms_api_key" name="azin_settings[otp_sms_api_key]" value="" class="regular-text" dir="ltr" autocomplete="new-password" placeholder="<?php echo '' !== $sms_key ? esc_attr( 'کلید ذخیره شده: ' . Azin_Util::mask_secret( $sms_key ) . ' — برای تغییر، جدید را وارد کنید' ) : esc_attr( 'کلید API ارائه‌دهنده پیامک' ); ?>" />
					<?php if ( '' !== $sms_key ) : ?>
						<label style="display:inline-flex;align-items:center;gap:6px;margin-top:6px"><input type="checkbox" name="azin_settings[otp_sms_api_key_clear]" value="1" /> حذف کلید ذخیره‌شده</label>
					<?php endif; ?>
					<p class="description">کلید فقط در دیتابیس سرور ذخیره می‌شود، در این فرم نمایش داده نمی‌شود و در پاسخ API/جزئیات خطا افشا نمی‌شود. ارائه‌دهنده می‌تواند آن را از <code dir="ltr">Azin_Config::get_settings()['otp_sms_api_key']</code> بخواند.</p>
				</td>
			</tr>
		</table>
		<?php
	}

	/**
	 * Intro text for the remote AI section.
	 *
	 * @return void
	 */
	public static function render_ai_section() {
		echo '<p>در صورت تکمیل سه فیلد آدرس، نام مدل و کلید API، مسیر <code dir="ltr">POST /ai/extract</code> فعال می‌شود و تصویر ارسالی اپ به همان سرویس فرستاده می‌شود. کلید API هرگز در پاسخ‌های REST، کد اپ یا صفحه‌های عمومی نمایش داده نمی‌شود.</p>';
		echo '<p>برای OpenCode Go، آدرس پایه را <code dir="ltr">https://opencode.ai/zen/go/v1</code> بگذارید. مدل‌های دارای ورودی تصویر تأییدشده در این پروژه: <code dir="ltr">glm-5.4</code>، <code dir="ltr">glm-5.3-flash</code> و <code dir="ltr">deepseek-v4.1-flash</code>. مدل متنی <code dir="ltr">glm-5.3</code> و <code dir="ltr">deepseek-v4-pro</code> تصویر نمی‌پذیرند.</p>';
	}

	/**
	 * URL field.
	 *
	 * @return void
	 */
	public static function field_remote_ai_url() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="url" id="azin_remote_ai_url" name="azin_settings[remote_ai_url]" value="<?php echo esc_attr( (string) $settings['remote_ai_url'] ); ?>" class="large-text code" dir="ltr" placeholder="https://opencode.ai/zen/go/v1" autocomplete="off" />
		<p class="description">آدرس پایه سرویس سازگار با OpenAI (مثلاً <code dir="ltr">https://opencode.ai/zen/go/v1</code> برای OpenCode Go یا <code dir="ltr">https://api.openai.com/v1</code>). اگر آدرس کامل <code dir="ltr">.../chat/completions</code> را وارد کنید همان استفاده می‌شود؛ در غیر این صورت مسیر <code dir="ltr">/chat/completions</code> به انتهای آن افزوده می‌شود. برای غیرفعال کردن سرویس، این فیلد را خالی کنید.</p>
		<?php
	}

	/**
	 * Model field.
	 *
	 * @return void
	 */
	public static function field_remote_ai_model() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="text" id="azin_remote_ai_model" name="azin_settings[remote_ai_model]" value="<?php echo esc_attr( (string) $settings['remote_ai_model'] ); ?>" class="regular-text code" dir="ltr" placeholder="deepseek-v4.1-flash" autocomplete="off" />
		<p class="description">شناسه دقیق مدل در فیلد <code dir="ltr">model</code> درخواست chat-completions. برای پردازش تصویر باید مدل ورودی تصویر داشته باشد (مثلاً <code dir="ltr">glm-5.4</code>، <code dir="ltr">glm-5.3-flash</code> یا <code dir="ltr">deepseek-v4.1-flash</code>).</p>
		<?php
	}

	/**
	 * API key field (masked; never re-populated in the input).
	 *
	 * @return void
	 */
	public static function field_remote_ai_key() {
		$settings = Azin_Config::get_settings();
		$has_key  = '' !== (string) $settings['remote_ai_key'];
		$masked   = Azin_Util::mask_secret( (string) $settings['remote_ai_key'] );
		?>
		<input type="password" id="azin_remote_ai_key" name="azin_settings[remote_ai_key]" value="" class="regular-text" dir="ltr" autocomplete="new-password" placeholder="<?php echo $has_key ? esc_attr( 'برای تغییر، کلید جدید را وارد کنید' ) : esc_attr( 'کلید API را وارد کنید' ); ?>" />
		<p class="description">
			<?php if ( $has_key ) : ?>
				کلید ذخیره شده: <code dir="ltr"><?php echo esc_html( $masked ); ?></code> — برای حفظ کلید فعلی، این فیلد را خالی بگذارید.
			<?php else : ?>
				هنوز کلیدی ذخیره نشده است.
			<?php endif; ?>
		</p>
		<label for="azin_remote_ai_clear_key" style="display:inline-flex;align-items:center;gap:6px;margin-top:4px">
			<input type="checkbox" id="azin_remote_ai_clear_key" name="azin_settings[remote_ai_clear_key]" value="1" />
			حذف کلید ذخیره‌شده (غیرفعال‌سازی سرویس تا زمان ورود کلید جدید)
		</label>
		<?php
	}

	/**
	 * Stable OpenCode Go session header.
	 *
	 * @return void
	 */
	public static function field_remote_ai_session() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="text" id="azin_remote_ai_session" name="azin_settings[remote_ai_session]" value="<?php echo esc_attr( (string) $settings['remote_ai_session'] ); ?>" class="regular-text code" dir="ltr" placeholder="azin-proforma-v3" autocomplete="off" />
		<p class="description">فقط برای میزبان‌های <code dir="ltr">opencode.ai</code> به‌عنوان هدر <code dir="ltr">x-opencode-session</code> فرستاده می‌شود. خالی بگذارید تا مقدار پیش‌فرض <code dir="ltr">azin-proforma-v3</code> استفاده شود. این مقدار رمز نیست.</p>
		<?php
	}

	/**
	 * Maximum completion token budget.
	 *
	 * @return void
	 */
	public static function field_remote_ai_max_tokens() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="number" id="azin_remote_ai_max_tokens" name="azin_settings[remote_ai_max_tokens]" value="<?php echo esc_attr( (string) $settings['remote_ai_max_tokens'] ); ?>" class="small-text" min="1024" max="32000" step="512" dir="ltr" />
		<p class="description">سقف توکن خروجی مدل (۱۰۲۴ تا ۳۲۰۰۰؛ پیش‌فرض ۱۲۰۰۰). مدل‌های استدلالی پیش از JSON ممکن است هزاران توکن مصرف کنند؛ مقدار کم باعث بریده‌شدن پاسخ می‌شود.</p>
		<?php
	}

	/**
	 * Whether to disable the GLM thinking phase on OpenCode Go.
	 *
	 * @return void
	 */
	public static function field_remote_ai_thinking() {
		$settings = Azin_Config::get_settings();
		$value    = (string) $settings['remote_ai_thinking'];
		?>
		<select id="azin_remote_ai_thinking" name="azin_settings[remote_ai_thinking]">
			<option value="disabled" <?php selected( $value, 'disabled' ); ?>>غیرفعال (پیشنهادی برای OpenCode Go)</option>
			<option value="" <?php selected( $value, '' ); ?>>پیش‌فرض ارائه‌دهنده</option>
		</select>
		<p class="description">در OpenCode Go، گزینه «غیرفعال» پارامتر <code dir="ltr">thinking: {"type":"disabled"}</code> را می‌فرستد تا پاسخ JSON سریع‌تر و کامل‌تر برگردد (در بنچمارک V3 برای GLM و DeepSeek تأیید شد). برای سایر میزبان‌ها این پارامتر فرستاده نمی‌شود.</p>
		<?php
	}

	/**
	 * Fallback model chain (CSV). Applied only when the primary fails.
	 *
	 * @return void
	 */
	public static function field_remote_ai_fallback_models() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="text" id="azin_remote_ai_fallback_models" name="azin_settings[remote_ai_fallback_models]" value="<?php echo esc_attr( (string) $settings['remote_ai_fallback_models'] ); ?>" class="large-text code" dir="ltr" placeholder="glm-5.4,gemini-4-argon" autocomplete="off" />
		<p class="description">فهرست شناسه مدل‌ها با کاما، به ترتیب تلاش. برای OpenCode Go پیش‌فرض <code dir="ltr">glm-5.4,gemini-4-argon</code> است (GLM سریع‌تر، سپس Gemini). برای غیرفعال‌کردن جایگزینی این فیلد را خالی کنید. برای ارائه‌دهنده غیر OpenCode پیش‌فرض خالی است و هیچ شناسه OpenCode ارسال نمی‌شود.</p>
		<?php
	}

	/**
	 * Verifier model id (flag-only second opinion).
	 *
	 * @return void
	 */
	public static function field_remote_ai_verifier_model() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="text" id="azin_remote_ai_verifier_model" name="azin_settings[remote_ai_verifier_model]" value="<?php echo esc_attr( (string) $settings['remote_ai_verifier_model'] ); ?>" class="regular-text code" dir="ltr" placeholder="gemini-4-argon" autocomplete="off" />
		<p class="description">مدل بازبین فقط برای مقایسه و علامت‌گذاری اختلاف استفاده می‌شود و هرگز جایگزین خروجی اصلی نمی‌شود. پیش‌فرض OpenCode Go: <code dir="ltr">gemini-4-argon</code> (کند و گران اما دقیق‌تر؛ فقط برای اسناد مشکوک/اجباری). اگر خالی باشد بازبینی غیرفعال است.</p>
		<?php
	}

	/**
	 * Allowlist of models the app may select.
	 *
	 * @return void
	 */
	public static function field_remote_ai_available_models() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="text" id="azin_remote_ai_available_models" name="azin_settings[remote_ai_available_models]" value="<?php echo esc_attr( (string) $settings['remote_ai_available_models'] ); ?>" class="large-text code" dir="ltr" placeholder="deepseek-v4.1-flash,gemini-4-argon,glm-5.4,glm-5.3-flash,kimi-k3.2-flash,qwen3.8-max,minimax-m3" autocomplete="off" />
		<p class="description">مدل‌های مجاز برای انتخاب در اپ (CSV). مدل اصلی، جایگزین‌ها و بازبین به‌طور خودکار به این فهرست اضافه می‌شوند. مدل‌های متنی (بدون ورودی تصویر) را اضافه نکنید. پیش‌فرض OpenCode Go: هفت مدل بینایی‌سنجی‌شده V4؛ برای غیر OpenCode خالی است.</p>
		<?php
	}

	/**
	 * Auto-verification confidence threshold.
	 *
	 * @return void
	 */
	public static function field_remote_ai_verify_threshold() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="number" id="azin_remote_ai_verify_threshold" name="azin_settings[remote_ai_verify_threshold]" value="<?php echo esc_attr( (string) $settings['remote_ai_verify_threshold'] ); ?>" class="small-text" min="0" max="1" step="0.01" dir="ltr" />
		<p class="description">اگر اطمینان مدل کمتر از این مقدار (۰ تا ۱؛ پیش‌فرض ۰٫۸۵) باشد، بازبینی خودکار اجرا می‌شود. بازبینی همچنین با هر هشدار، هر ردیف نیازمند بازبینی، خروجی خالی یا استفاده از مدل جایگزین فعال می‌شود.</p>
		<?php
	}

	/**
	 * Maximum primary/fallback candidate attempts.
	 *
	 * @return void
	 */
	public static function field_remote_ai_max_attempts() {
		$settings = Azin_Config::get_settings();
		?>
		<input type="number" id="azin_remote_ai_max_attempts" name="azin_settings[remote_ai_max_attempts]" value="<?php echo esc_attr( (string) $settings['remote_ai_max_attempts'] ); ?>" class="small-text" min="1" max="6" step="1" dir="ltr" />
		<p class="description">حداکثر تعداد تلاش مدل اصلی/جایگزین در هر درخواست (۱ تا ۶؛ پیش‌فرض ۴). تلاش مجدد برای پاسخ بریده‌شده (length) و یک تماس بازبین جدا از این سقف‌اند.</p>
		<?php
	}

	/**
	 * Sanitize the settings option.
	 *
	 * @param mixed $input Raw submitted value.
	 * @return array<string, mixed>
	 */
	public static function sanitize_settings( $input ) {
		$old = Azin_Config::get_settings();
		$new = $old;
		if ( ! is_array( $input ) ) {
			return $old;
		}

		// Remote AI base URL.
		$raw_url = isset( $input['remote_ai_url'] ) && is_scalar( $input['remote_ai_url'] ) ? trim( (string) $input['remote_ai_url'] ) : '';
		$url     = '';
		if ( '' !== $raw_url ) {
			$clean  = esc_url_raw( $raw_url, array( 'http', 'https' ) );
			$scheme = $clean ? strtolower( (string) wp_parse_url( $clean, PHP_URL_SCHEME ) ) : '';
			$host   = $clean ? strtolower( trim( (string) wp_parse_url( $clean, PHP_URL_HOST ), '[]' ) ) : '';
			$is_loopback = in_array( $host, array( 'localhost', '127.0.0.1', '::1' ), true );
			$valid  = '' !== $clean && '' !== $host && ( 'https' === $scheme || ( 'http' === $scheme && $is_loopback ) );
			if ( ! $valid ) {
				add_settings_error( 'azin_settings', 'azin_remote_ai_url_invalid', 'آدرس سرویس هوش مصنوعی باید با https:// باشد (http فقط برای localhost/127.0.0.1 مجاز است).', 'error' );
				$url = (string) $old['remote_ai_url'];
			} else {
				$url = $clean;
			}
		}
		$new['remote_ai_url'] = $url;

		// Remote AI model.
		$model = isset( $input['remote_ai_model'] ) && is_scalar( $input['remote_ai_model'] ) ? sanitize_text_field( trim( (string) $input['remote_ai_model'] ) ) : '';
		if ( Azin_Util::str_len( $model ) > 120 ) {
			add_settings_error( 'azin_settings', 'azin_remote_ai_model_invalid', 'نام مدل بیش از حد طولانی است (حداکثر ۱۲۰ کاراکتر).', 'error' );
			$model = (string) $old['remote_ai_model'];
		}
		$new['remote_ai_model'] = $model;

		// Remote AI key: empty input keeps the stored key; explicit checkbox clears it.
		$old_key = (string) $old['remote_ai_key'];
		$clear   = ! empty( $input['remote_ai_clear_key'] );
		$raw_key = isset( $input['remote_ai_key'] ) && is_scalar( $input['remote_ai_key'] ) ? trim( (string) $input['remote_ai_key'] ) : '';
		$new_key = $old_key;
		if ( $clear ) {
			$new_key = '';
		} elseif ( '' !== $raw_key ) {
			$clean_key = preg_replace( '/[\x00-\x1F\x7F]+/', '', $raw_key );
			$clean_key = is_string( $clean_key ) ? trim( $clean_key ) : '';
			if ( '' === $clean_key || Azin_Util::str_len( $clean_key ) > 500 ) {
				add_settings_error( 'azin_settings', 'azin_remote_ai_key_invalid', 'کلید API نامعتبر است یا بیش از حد طولانی است.', 'error' );
				$new_key = $old_key;
			} else {
				$new_key = $clean_key;
			}
		}
		$new['remote_ai_key'] = $new_key;

		// OpenCode Go session header (not a secret).
		if ( array_key_exists( 'remote_ai_session', $input ) ) {
			$raw_session = is_scalar( $input['remote_ai_session'] ) ? trim( (string) $input['remote_ai_session'] ) : '';
			$clean_session = preg_replace( '/[\x00-\x1F\x7F]+/', '', $raw_session );
			if ( Azin_Util::str_len( (string) $clean_session ) > 120 ) {
				add_settings_error( 'azin_settings', 'azin_remote_ai_session_invalid', 'شناسه نشست حداکثر ۱۲۰ کاراکتر است.', 'error' );
			} else {
				$new['remote_ai_session'] = (string) $clean_session;
			}
		}

		// Completion token budget.
		if ( array_key_exists( 'remote_ai_max_tokens', $input ) ) {
			$raw_tokens = is_scalar( $input['remote_ai_max_tokens'] ) ? (int) $input['remote_ai_max_tokens'] : 0;
			if ( $raw_tokens < Azin_AI::MIN_MAX_TOKENS || $raw_tokens > Azin_AI::MAX_MAX_TOKENS ) {
				add_settings_error( 'azin_settings', 'azin_remote_ai_max_tokens_invalid', 'حداکثر توکن پاسخ باید بین ۱۰۲۴ و ۳۲۰۰۰ باشد.', 'error' );
			} else {
				$new['remote_ai_max_tokens'] = $raw_tokens;
			}
		}

		// GLM thinking mode on OpenCode Go.
		if ( array_key_exists( 'remote_ai_thinking', $input ) ) {
			$raw_thinking = is_scalar( $input['remote_ai_thinking'] ) ? (string) $input['remote_ai_thinking'] : '';
			if ( in_array( $raw_thinking, array( '', 'disabled' ), true ) ) {
				$new['remote_ai_thinking'] = $raw_thinking;
			}
		}

		// v4 gateway: fallback chain, verifier, picker allowlist, threshold,
		// maximum attempts. Lists are CSV; IDs are sanitized and de-duplicated.
		if ( array_key_exists( 'remote_ai_fallback_models', $input ) ) {
			$new['remote_ai_fallback_models'] = implode( ',', Azin_Config::sanitize_model_list( $input['remote_ai_fallback_models'] ) );
		}
		if ( array_key_exists( 'remote_ai_available_models', $input ) ) {
			$new['remote_ai_available_models'] = implode( ',', Azin_Config::sanitize_model_list( $input['remote_ai_available_models'] ) );
		}
		if ( array_key_exists( 'remote_ai_verifier_model', $input ) ) {
			$raw_verifier = $input['remote_ai_verifier_model'];
			if ( ! is_scalar( $raw_verifier ) ) {
				add_settings_error( 'azin_settings', 'azin_remote_ai_verifier_invalid', 'شناسه مدل بازبین نامعتبر است.', 'error' );
			} elseif ( '' === trim( (string) $raw_verifier ) ) {
				// Explicit empty clears verification (allowed for every provider).
				$new['remote_ai_verifier_model'] = '';
			} else {
				$clean_verifier = Azin_Config::sanitize_model_id( $raw_verifier );
				if ( '' === $clean_verifier ) {
					add_settings_error( 'azin_settings', 'azin_remote_ai_verifier_invalid', 'شناسه مدل بازبین نامعتبر است (فقط حروف/ارقام لاتین، نقطه، خط تیره، دونقطه و اسلش؛ حداکثر ۱۲۰ کاراکتر).', 'error' );
				} else {
					$new['remote_ai_verifier_model'] = $clean_verifier;
				}
			}
		}
		if ( array_key_exists( 'remote_ai_verify_threshold', $input ) ) {
			$raw_threshold = $input['remote_ai_verify_threshold'];
			if ( is_scalar( $raw_threshold ) && is_numeric( $raw_threshold ) && (float) $raw_threshold >= 0 && (float) $raw_threshold <= 1 ) {
				$new['remote_ai_verify_threshold'] = round( (float) $raw_threshold, 4 );
			} else {
				add_settings_error( 'azin_settings', 'azin_remote_ai_verify_threshold_invalid', 'آستانه بازبینی باید عددی بین ۰ و ۱ باشد.', 'error' );
			}
		}
		if ( array_key_exists( 'remote_ai_max_attempts', $input ) ) {
			$raw_attempts = $input['remote_ai_max_attempts'];
			if ( is_scalar( $raw_attempts ) && is_numeric( $raw_attempts ) && (int) $raw_attempts == (float) $raw_attempts && (int) $raw_attempts >= 1 && (int) $raw_attempts <= 6 ) {
				$new['remote_ai_max_attempts'] = (int) $raw_attempts;
			} else {
				add_settings_error( 'azin_settings', 'azin_remote_ai_max_attempts_invalid', 'حداکثر تلاش مدل‌ها باید عدد صحیحی بین ۱ و ۶ باشد.', 'error' );
			}
		}

		// Model override JSON is not part of the form but may be set programmatically.
		$models_json = isset( $old['models_json'] ) ? $old['models_json'] : '';
		if ( array_key_exists( 'models_json', $input ) ) {
			$candidate = $input['models_json'];
			if ( is_string( $candidate ) ) {
				$candidate = trim( $candidate );
			}
			if ( is_array( $candidate ) ) {
				$models_json = $candidate;
			} elseif ( is_string( $candidate ) && '' !== $candidate ) {
				$decoded = json_decode( $candidate, true );
				if ( is_array( $decoded ) ) {
					$models_json = $candidate;
				} else {
					add_settings_error( 'azin_settings', 'azin_models_json_invalid', 'ساختار models_json نامعتبر است (باید JSON معتبر باشد).', 'error' );
				}
			}
		}
		$new['models_json'] = $models_json;

		// ---- OTP delivery channels (v1.2.0) --------------------------------
		// Absent keys keep their previous value so programmatic option updates
		// (e.g. WPCC /options) never wipe existing channel configuration.
		foreach ( array( 'otp_email_enabled', 'otp_smtp_enabled', 'otp_telegram_enabled', 'otp_sms_enabled' ) as $flag ) {
			if ( array_key_exists( $flag, $input ) ) {
				$new[ $flag ] = ! empty( $input[ $flag ] );
			}
		}
		if ( array_key_exists( 'otp_email_recipients', $input ) ) {
			$raw_rcpt = is_scalar( $input['otp_email_recipients'] ) ? trim( (string) $input['otp_email_recipients'] ) : '';
			$parsed   = Azin_OTP_Delivery::parse_emails( $raw_rcpt );
			if ( '' !== $raw_rcpt && empty( $parsed ) ) {
				add_settings_error( 'azin_settings', 'azin_otp_email_recipients_invalid', 'هیچ ایمیل معتبری در فهرست گیرندگان پیدا نشد؛ مقدار قبلی حفظ شد.', 'error' );
			} else {
				$new['otp_email_recipients'] = implode( ', ', $parsed );
			}
		}
		if ( array_key_exists( 'otp_email_from', $input ) ) {
			$raw_from = is_scalar( $input['otp_email_from'] ) ? trim( (string) $input['otp_email_from'] ) : '';
			if ( '' === $raw_from ) {
				$new['otp_email_from'] = '';
			} elseif ( is_email( $raw_from ) ) {
				$new['otp_email_from'] = $raw_from;
			} else {
				add_settings_error( 'azin_settings', 'azin_otp_email_from_invalid', 'ایمیل فرستنده نامعتبر است؛ مقدار قبلی حفظ شد.', 'error' );
			}
		}
		if ( array_key_exists( 'otp_email_from_name', $input ) ) {
			$new['otp_email_from_name'] = Azin_Util::str_cut( sanitize_text_field( is_scalar( $input['otp_email_from_name'] ) ? (string) $input['otp_email_from_name'] : '' ), 120 );
		}
		if ( array_key_exists( 'otp_smtp_host', $input ) ) {
			$host = sanitize_text_field( is_scalar( $input['otp_smtp_host'] ) ? trim( (string) $input['otp_smtp_host'] ) : '' );
			$new['otp_smtp_host'] = Azin_Util::str_cut( preg_replace( '/[^A-Za-z0-9.\-:\[\]]/', '', $host ), 190 );
		}
		if ( array_key_exists( 'otp_smtp_port', $input ) ) {
			$port = absint( $input['otp_smtp_port'] );
			if ( $port >= 1 && $port <= 65535 ) {
				$new['otp_smtp_port'] = $port;
			} else {
				add_settings_error( 'azin_settings', 'azin_otp_smtp_port_invalid', 'پورت SMTP نامعتبر است (۱ تا ۶۵۵۳۵).', 'error' );
			}
		}
		if ( array_key_exists( 'otp_smtp_secure', $input ) ) {
			$secure = sanitize_key( (string) $input['otp_smtp_secure'] );
			if ( in_array( $secure, array( 'tls', 'ssl', 'none' ), true ) ) {
				$new['otp_smtp_secure'] = $secure;
			}
		}
		if ( array_key_exists( 'otp_smtp_username', $input ) ) {
			$new['otp_smtp_username'] = Azin_Util::str_cut( sanitize_text_field( is_scalar( $input['otp_smtp_username'] ) ? trim( (string) $input['otp_smtp_username'] ) : '' ), 190 );
		}
		$old_smtp_pw = (string) ( $old['otp_smtp_password'] ?? '' );
		$new_smtp_pw = $old_smtp_pw;
		if ( ! empty( $input['otp_smtp_password_clear'] ) ) {
			$new_smtp_pw = '';
		} elseif ( isset( $input['otp_smtp_password'] ) && is_scalar( $input['otp_smtp_password'] ) && '' !== trim( (string) $input['otp_smtp_password'] ) ) {
			$clean = trim( (string) preg_replace( '/[\x00-\x1F\x7F]+/', '', (string) $input['otp_smtp_password'] ) );
			if ( Azin_Util::str_len( $clean ) > 500 ) {
				add_settings_error( 'azin_settings', 'azin_otp_smtp_password_invalid', 'رمز SMTP بیش از حد طولانی است.', 'error' );
			} else {
				$new_smtp_pw = $clean;
			}
		}
		$new['otp_smtp_password'] = $new_smtp_pw;
		if ( array_key_exists( 'otp_telegram_chat_ids', $input ) ) {
			$raw_chats = is_scalar( $input['otp_telegram_chat_ids'] ) ? trim( (string) $input['otp_telegram_chat_ids'] ) : '';
			$chats     = Azin_OTP_Delivery::parse_chat_ids( $raw_chats );
			if ( '' !== $raw_chats && empty( $chats ) ) {
				add_settings_error( 'azin_settings', 'azin_otp_telegram_chats_invalid', 'شناسه چت تلگرام نامعتبر است (عدد چت یا @username)؛ مقدار قبلی حفظ شد.', 'error' );
			} else {
				$new['otp_telegram_chat_ids'] = implode( ', ', $chats );
			}
		}
		$old_tg_token = (string) ( $old['otp_telegram_bot_token'] ?? '' );
		$new_tg_token = $old_tg_token;
		if ( ! empty( $input['otp_telegram_bot_token_clear'] ) ) {
			$new_tg_token = '';
		} elseif ( isset( $input['otp_telegram_bot_token'] ) && is_scalar( $input['otp_telegram_bot_token'] ) && '' !== trim( (string) $input['otp_telegram_bot_token'] ) ) {
			$candidate = trim( (string) preg_replace( '/[\x00-\x1F\x7F]+/', '', (string) $input['otp_telegram_bot_token'] ) );
			if ( ! preg_match( '/^\d{5,}:[A-Za-z0-9_-]{20,}$/', $candidate ) ) {
				add_settings_error( 'azin_settings', 'azin_otp_telegram_token_invalid', 'ساختار توکن ربات تلگرام نامعتبر است؛ مقدار قبلی حفظ شد.', 'error' );
			} else {
				$new_tg_token = $candidate;
			}
		}
		$new['otp_telegram_bot_token'] = $new_tg_token;
		if ( array_key_exists( 'otp_telegram_api_base', $input ) ) {
			$base_raw = is_scalar( $input['otp_telegram_api_base'] ) ? trim( (string) $input['otp_telegram_api_base'] ) : '';
			$base_clean = '' === $base_raw ? 'https://api.telegram.org' : esc_url_raw( $base_raw, array( 'http', 'https' ) );
			$scheme = $base_clean ? strtolower( (string) wp_parse_url( $base_clean, PHP_URL_SCHEME ) ) : '';
			$host   = $base_clean ? (string) wp_parse_url( $base_clean, PHP_URL_HOST ) : '';
			if ( '' === $base_clean || '' === $host || ! in_array( $scheme, array( 'http', 'https' ), true ) ) {
				add_settings_error( 'azin_settings', 'azin_otp_telegram_api_invalid', 'آدرس API تلگرام نامعتبر است؛ مقدار قبلی حفظ شد.', 'error' );
			} else {
				$new['otp_telegram_api_base'] = untrailingslashit( $base_clean );
			}
		}

		// ---- Pluggable SMS channel (v2) -------------------------------------
		if ( array_key_exists( 'otp_sms_provider', $input ) ) {
			$provider_slug = strtolower( sanitize_text_field( is_scalar( $input['otp_sms_provider'] ) ? trim( (string) $input['otp_sms_provider'] ) : '' ) );
			$provider_slug = (string) preg_replace( '/[^a-z0-9_\-]/', '', $provider_slug );
			$new['otp_sms_provider'] = Azin_Util::str_cut( $provider_slug, 40 );
		}
		if ( array_key_exists( 'otp_sms_sender', $input ) ) {
			$new['otp_sms_sender'] = Azin_Util::str_cut( sanitize_text_field( is_scalar( $input['otp_sms_sender'] ) ? trim( (string) $input['otp_sms_sender'] ) : '' ), 50 );
		}
		$old_sms_key = (string) ( $old['otp_sms_api_key'] ?? '' );
		$new_sms_key = $old_sms_key;
		if ( ! empty( $input['otp_sms_api_key_clear'] ) ) {
			$new_sms_key = '';
		} elseif ( isset( $input['otp_sms_api_key'] ) && is_scalar( $input['otp_sms_api_key'] ) && '' !== trim( (string) $input['otp_sms_api_key'] ) ) {
			$candidate = trim( (string) preg_replace( '/[\x00-\x1F\x7F]+/', '', (string) $input['otp_sms_api_key'] ) );
			if ( Azin_Util::str_len( $candidate ) > 500 ) {
				add_settings_error( 'azin_settings', 'azin_otp_sms_api_key_invalid', 'کلید API پیامک بیش از حد طولانی است (حداکثر ۵۰۰ کاراکتر)؛ مقدار قبلی حفظ شد.', 'error' );
			} else {
				$new_sms_key = $candidate;
			}
		}
		$new['otp_sms_api_key'] = $new_sms_key;

		return $new;
	}

	/* ---------------------------------------------------------------------
	 * Shared helpers
	 * ------------------------------------------------------------------ */

	/**
	 * Admin notices keyed by `azin_notice` query arg.
	 *
	 * @return array<string, array{0:string, 1:string}>
	 */
	protected static function notices() {
		return array(
			'otp_relayed'          => array( 'success', 'وضعیت درخواست به «اطلاع داده شد» تغییر کرد.' ),
			'otp_missing'          => array( 'warning', 'درخواست مورد نظر پیدا نشد یا قبلاً اطلاع داده شده بود.' ),
			'lead_updated'         => array( 'success', 'اطلاعات سرنخ ذخیره شد.' ),
			'lead_invalid'         => array( 'error', 'ذخیره سرنخ ناموفق بود؛ شناسه یا وضعیت را بررسی کنید.' ),
			'notification_created' => array( 'success', 'اعلان عمومی ثبت شد.' ),
			'notification_invalid' => array( 'error', 'ثبت اعلان ناموفق بود؛ عنوان و متن را بررسی کنید.' ),
			'ai_discovered'        => array( 'success', 'تست اتصال انجام شد؛ فهرست مدل‌های سرویس دریافت و ذخیره شد.' ),
			'ai_discover_failed'   => array( 'error', 'تست اتصال به سرویس هوش مصنوعی ناموفق بود؛ جزئیات زیر را بررسی کنید. کلید یا آدرس را در تنظیمات اصلاح و ذخیره کنید.' ),
			'price_preview'        => array( 'info', 'پیش‌نمایش (dry-run) آماده شد؛ نتیجه را در بخش «نسخه‌های لیست قیمت» ببینید. هنوز چیزی ذخیره یا منتشر نشده است.' ),
			'price_created'        => array( 'success', 'نسخهٔ پیش‌نویس لیست قیمت ایجاد شد.' ),
			'price_published'      => array( 'success', 'نسخهٔ لیست قیمت منتشر شد؛ کاتالوگ فعال از پایگاه داده خوانده می‌شود.' ),
			'price_rolled_back'    => array( 'success', 'انتشار نسخه لغو شد؛ کاتالوگ به فایل همراه افزونه برگشت.' ),
			'price_deleted'        => array( 'success', 'نسخهٔ لیست قیمت حذف شد.' ),
			'price_error'          => array( 'error', 'عملیات نسخهٔ لیست قیمت ناموفق بود؛ جزئیات در بخش «نسخه‌های لیست قیمت» آمده است.' ),
		);
	}

	/**
	 * Redirect back to the page (preserving filters) with a notice.
	 *
	 * @param string $notice   Notice key.
	 * @param string $fragment Hash fragment.
	 * @return void
	 */
	protected static function redirect_back( $notice, $fragment = '' ) {
		$return = wp_get_referer();
		if ( ! $return ) {
			$return = admin_url( 'options-general.php?page=' . self::PAGE_SLUG );
		}
		$return = remove_query_arg( 'azin_notice', $return );
		$return = add_query_arg( 'azin_notice', $notice, $return );
		wp_safe_redirect( $return . ( '' !== $fragment ? '#' . $fragment : '' ) );
		exit;
	}

	/**
	 * Read lead filter values from the admin GET query.
	 *
	 * @return array{q:string, brand:string, channel:string, status:string, page:int}
	 */
	protected static function lead_query_from_get() {
		$filters = array(
			'q'       => isset( $_GET['azin_lead_q'] ) ? sanitize_text_field( wp_unslash( $_GET['azin_lead_q'] ) ) : '', // phpcs:ignore WordPress.Security.NonceVerification.Recommended
			'brand'   => isset( $_GET['azin_lead_brand'] ) ? sanitize_key( wp_unslash( $_GET['azin_lead_brand'] ) ) : '', // phpcs:ignore WordPress.Security.NonceVerification.Recommended
			'channel' => isset( $_GET['azin_lead_channel'] ) ? sanitize_key( wp_unslash( $_GET['azin_lead_channel'] ) ) : '', // phpcs:ignore WordPress.Security.NonceVerification.Recommended
			'status'  => isset( $_GET['azin_lead_status'] ) ? sanitize_key( wp_unslash( $_GET['azin_lead_status'] ) ) : '', // phpcs:ignore WordPress.Security.NonceVerification.Recommended
			'page'    => isset( $_GET['azin_lead_page'] ) ? max( 1, absint( wp_unslash( $_GET['azin_lead_page'] ) ) ) : 1, // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		);
		return $filters;
	}

	/**
	 * Build an admin page URL with optional extra query args.
	 *
	 * @param array<string, mixed> $args Extra args.
	 * @return string
	 */
	protected static function page_url( $args = array() ) {
		return add_query_arg( array_merge( array( 'page' => self::PAGE_SLUG ), $args ), admin_url( 'options-general.php' ) );
	}

	/* ---------------------------------------------------------------------
	 * admin-post handlers
	 * ------------------------------------------------------------------ */

	/**
	 * Handle the «کپی شد / اطلاع دادم» relayed button.
	 *
	 * @return void
	 */
	public static function handle_mark_relayed() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		$request_id = isset( $_POST['request_id'] ) ? absint( wp_unslash( $_POST['request_id'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		check_admin_referer( 'azin_otp_mark_relayed_' . $request_id );
		$ok = $request_id > 0 ? Azin_Auth::mark_otp_relayed( $request_id ) : false;
		self::redirect_back( $ok ? 'otp_relayed' : 'otp_missing', 'azin-otp-requests' );
	}

	/**
	 * Handle a lead status/note update from the admin table.
	 *
	 * @return void
	 */
	public static function handle_lead_update() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		$lead_id = isset( $_POST['lead_id'] ) ? absint( wp_unslash( $_POST['lead_id'] ) ) : 0; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		check_admin_referer( 'azin_lead_update_' . $lead_id );
		$status = isset( $_POST['status'] ) ? sanitize_key( wp_unslash( $_POST['status'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		$note   = isset( $_POST['note'] ) ? sanitize_textarea_field( wp_unslash( $_POST['note'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		$ok     = $lead_id > 0 && Azin_Leads::update_lead( $lead_id, $status, $note );
		self::redirect_back( $ok ? 'lead_updated' : 'lead_invalid', 'azin-leads' );
	}

	/**
	 * Export leads as an Excel-compatible UTF-8 CSV (BOM) with all columns.
	 *
	 * @return void
	 */
	public static function handle_lead_csv() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'azin_lead_csv' );
		$query   = self::lead_query_from_get();
		$filters = array(
			'q'       => $query['q'],
			'brand'   => $query['brand'],
			'channel' => $query['channel'],
			'status'  => $query['status'],
		);
		$rows    = Azin_Leads::get_export_rows( $filters, 10000 );
		$columns = array( 'id', 'user_id', 'mobile', 'name', 'brand', 'brand_name', 'channel', 'note', 'consent', 'status', 'ip_hash', 'created_at', 'updated_at' );

		nocache_headers();
		header( 'Content-Type: text/csv; charset=utf-8' );
		header( 'Content-Disposition: attachment; filename="azin-leads-' . gmdate( 'Ymd-His' ) . '.csv"' );
		echo "\xEF\xBB\xBF"; // UTF-8 BOM for Excel.
		$output = fopen( 'php://output', 'w' );
		if ( false === $output ) {
			exit;
		}
		fputcsv( $output, $columns );
		foreach ( $rows as $row ) {
			$line = array();
			foreach ( $columns as $column ) {
				$value = isset( $row->$column ) ? (string) $row->$column : '';
				// Guard against spreadsheet formula injection in free-text cells.
				if ( '' !== $value && in_array( $column, array( 'name', 'brand_name', 'note', 'mobile' ), true ) && in_array( $value[0], array( '=', '+', '-', '@', "\t", "\r" ), true ) ) {
					$value = "'" . $value;
				}
				$line[] = $value;
			}
			fputcsv( $output, $line );
		}
		fclose( $output );
		exit;
	}

	/**
	 * Create a global notification from the admin form.
	 *
	 * @return void
	 */
	public static function handle_notification_create() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'azin_notification_create' );
		$title = isset( $_POST['title'] ) ? sanitize_text_field( wp_unslash( $_POST['title'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		$body  = isset( $_POST['body'] ) ? sanitize_textarea_field( wp_unslash( $_POST['body'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		$type  = isset( $_POST['type'] ) ? sanitize_key( wp_unslash( $_POST['type'] ) ) : 'info'; // phpcs:ignore WordPress.Security.NonceVerification.Missing
		$result = Azin_Notifications::create_global( $title, $body, $type );
		self::redirect_back( is_wp_error( $result ) ? 'notification_invalid' : 'notification_created', 'azin-notifications' );
	}

	/**
	 * Admin-only connection test + model discovery. Read-only against the
	 * provider (`GET /models`); never displays or returns the API key.
	 *
	 * @return void
	 */
	public static function handle_ai_discover() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای این عملیات را ندارید.' ), '', array( 'response' => 403 ) );
		}
		check_admin_referer( 'azin_ai_discover' );
		$settings = Azin_Config::get_settings();
		$result   = Azin_AI::discover_models( $settings );
		set_transient( 'azin_ai_discovery_' . get_current_user_id(), $result, 15 * MINUTE_IN_SECONDS );
		$ok = isset( $result['auth'] ) && 'accepted' === $result['auth'];
		self::redirect_back( $ok ? 'ai_discovered' : 'ai_discover_failed', 'azin-ai-connectivity' );
	}

	/* ---------------------------------------------------------------------
	 * Page render
	 * ------------------------------------------------------------------ */

	/**
	 * Render the admin page.
	 *
	 * @return void
	 */
	public static function render_page() {
		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( esc_html( 'شما دسترسی لازم برای مشاهده این صفحه را ندارید.' ), '', array( 'response' => 403 ) );
		}
		global $wpdb;

		$settings     = Azin_Config::get_settings();
		$ai_enabled   = Azin_Config::remote_ai_configured( $settings );
		$pending_otps = Azin_Auth::admin_pending_otp( 50 );
		$history_otps = Azin_Auth::admin_history_otp( 10 );
		$counts       = count_users();
		$customer_cnt = isset( $counts['avail_roles']['azin_customer'] ) ? (int) $counts['avail_roles']['azin_customer'] : 0;
		$invoice_cnt  = (int) $wpdb->get_var( 'SELECT COUNT(*) FROM ' . Azin_DB::invoices_table() ); // phpcs:ignore WordPress.DB.PreparedSQL.NotPrepared
		$pending_cnt  = Azin_Auth::count_pending_otp();
		$manifest     = Azin_Update::manifest_summary();
		$models       = Azin_Config::models();
		$notice_key   = isset( $_GET['azin_notice'] ) ? sanitize_key( wp_unslash( $_GET['azin_notice'] ) ) : ''; // phpcs:ignore WordPress.Security.NonceVerification.Recommended
		$notices      = self::notices();
		$api_base     = rest_url( AZIN_PROFORMA_REST_NS . '/' );
		$options_url  = admin_url( 'options.php' );
		$admin_post   = admin_url( 'admin-post.php' );
		$ai_discovery = get_transient( 'azin_ai_discovery_' . get_current_user_id() );
		if ( ! is_array( $ai_discovery ) ) {
			$ai_discovery = null;
		}
		$ai_health    = Azin_AI::health_summary();

		// Brands & catalog.
		$brands = Azin_Catalog::brand_objects();

		// Leads.
		$lead_query    = self::lead_query_from_get();
		$lead_filters  = array(
			'q'       => $lead_query['q'],
			'brand'   => $lead_query['brand'],
			'channel' => $lead_query['channel'],
			'status'  => $lead_query['status'],
		);
		$lead_page     = $lead_query['page'];
		$per_page      = 20;
		$lead_total    = Azin_Leads::count_admin_rows( $lead_filters );
		$lead_pages    = max( 1, (int) ceil( $lead_total / $per_page ) );
		if ( $lead_total > 0 && $lead_page > $lead_pages ) {
			$lead_page = $lead_pages;
		}
		$lead_rows     = Azin_Leads::get_admin_rows( $lead_filters, $per_page, ( $lead_page - 1 ) * $per_page );
		$lead_count    = Azin_Leads::count_leads();

		// Query args used to build filter/pagination/export URLs.
		$lead_query_args = array_filter(
			array(
				'azin_lead_q'       => $lead_filters['q'],
				'azin_lead_brand'   => $lead_filters['brand'],
				'azin_lead_channel' => $lead_filters['channel'],
				'azin_lead_status'  => $lead_filters['status'],
			),
			static function ( $value ) {
				return '' !== $value;
			}
		);
		$lead_export_url = add_query_arg(
			array_merge(
				array(
					'action'   => 'azin_lead_csv',
					'_wpnonce' => wp_create_nonce( 'azin_lead_csv' ),
				),
				$lead_query_args
			),
			$admin_post
		);

		// Notifications.
		$recent_notifications = Azin_Notifications::admin_recent( 20 );
		$notification_count   = Azin_Notifications::count_notifications();

		// OCR telemetry.
		$ocr_counts = Azin_OCR::admin_counts();
		$ocr_recent = Azin_OCR::admin_recent( 20);

		// Brand filter options for the lead filter form.
		$brand_options = array();
		foreach ( $brands as $brand_item ) {
			$brand_options[ $brand_item['slug'] ] = $brand_item['name'];
		}

		$channel_labels = array(
			'sms'      => 'پیامک',
			'whatsapp' => 'واتساپ',
			'bale'     => 'بله',
		);
		$lead_status_labels = array(
			'pending'   => 'در انتظار',
			'contacted' => 'تماس گرفته شد',
			'sent'      => 'ارسال شد',
			'failed'    => 'ناموفق',
			'cancelled' => 'لغو شده',
		);
		?>
		<div class="wrap" dir="rtl">
			<h1>پیش‌فاکتور آذین</h1>

			<?php if ( '' !== $notice_key && isset( $notices[ $notice_key ] ) ) : ?>
				<div class="notice notice-<?php echo esc_attr( $notices[ $notice_key ][0] ); ?> is-dismissible"><p><?php echo esc_html( $notices[ $notice_key ][1] ); ?></p></div>
			<?php endif; ?>

			<?php settings_errors(); ?>

			<p>
				نسخه افزونه: <strong><?php echo esc_html( AZIN_PROFORMA_VERSION ); ?></strong>
				&nbsp;|&nbsp;
				آدرس پایه API: <code dir="ltr"><?php echo esc_html( $api_base ); ?></code>
				&nbsp;|&nbsp;
				پایگاه داده: <code dir="ltr"><?php echo esc_html( AZIN_PROFORMA_DB_VERSION ); ?></code>
			</p>

			<p>
				<a href="#azin-otp-requests">درخواست‌های ورود</a> |
				<a href="#azin-brands">برندها و کاتالوگ</a> |
				<a href="#azin-price-versions">نسخه‌های لیست قیمت</a> |
				<a href="#azin-leads">درخواست‌های دریافت لیست</a> |
				<a href="#azin-notifications">اعلان‌ها</a> |
				<a href="#azin-ocr">گزارش OCR/AI</a> |
				<a href="#azin-ai-settings">تنظیمات هوش مصنوعی</a> |
				<a href="#azin-status">وضعیت سامانه</a>
			</p>

			<!-- ============================ OTP ============================ -->
			<h2 id="azin-otp-requests">درخواست‌های ورود (OTP)</h2>
			<p>ورود کاربران اپلیکیشن فقط با شماره موبایل و کد تأیید ۶ رقمی انجام می‌شود. کد هر درخواست به‌صورت خودکار از کانال‌های فعال (ایمیل و/یا تلگرام — بخش <a href="#azin-otp-delivery">تنظیمات ارسال کد</a>) ارسال می‌شود و برای پشتیبانی در جدول زیر نیز نمایش داده می‌شود. کد تأیید هرگز از API به اپلیکیشن برگردانده نمی‌شود.</p>
			<p class="description">وضعیت ارسال خودکار هر درخواست در ستون «ارسال خودکار» ثبت می‌شود. اگر هر دو کانال ناموفق بودند، کد را دستی به کاربر اعلام کنید و سپس «کپی شد / اطلاع دادم» را بزنید. کدها ۱۰ دقیقه اعتبار دارند و هر کد حداکثر ۵ بار قابل بررسی است.</p>

			<?php if ( empty( $pending_otps ) ) : ?>
				<p>در حال حاضر درخواست ورود فعالی (در انتظار یا اطلاع‌داده‌شده) وجود ندارد.</p>
			<?php else : ?>
				<table class="widefat striped" style="max-width:1200px" id="azin-otp-pending-table">
					<thead>
						<tr>
							<th scope="col">کد تأیید</th>
							<th scope="col">موبایل</th>
							<th scope="col">نام</th>
							<th scope="col">زمان درخواست</th>
							<th scope="col">انقضا</th>
							<th scope="col">وضعیت</th>
							<th scope="col">ارسال خودکار</th>
							<th scope="col">عملیات</th>
						</tr>
					</thead>
					<tbody>
						<?php foreach ( $pending_otps as $otp ) : ?>
							<?php
							$created_ts  = (int) strtotime( (string) $otp->created_at . ' UTC' );
							$expires_ts  = (int) strtotime( (string) $otp->expires_at . ' UTC' );
							$remaining_m = max( 0, (int) ceil( ( $expires_ts - time() ) / 60 ) );
							$is_pending  = ( 'pending' === (string) $otp->status );
							?>
							<tr>
								<td>
									<input type="text" readonly value="<?php echo esc_attr( (string) $otp->code ); ?>" onclick="this.select();" style="width:82px;text-align:center;font-weight:700;letter-spacing:2px;direction:ltr" aria-label="کد تأیید درخواست <?php echo esc_attr( (string) $otp->id ); ?>" />
								</td>
								<td><code dir="ltr"><?php echo esc_html( (string) $otp->mobile ); ?></code></td>
								<td><?php echo esc_html( '' !== (string) $otp->name ? (string) $otp->name : '—' ); ?></td>
								<td><?php echo esc_html( wp_date( 'Y-m-d H:i:s', $created_ts ) ); ?></td>
								<td>
									<?php echo esc_html( wp_date( 'H:i:s', $expires_ts ) ); ?>
									<span class="description">(<?php echo esc_html( (string) $remaining_m ); ?> دقیقه مانده)</span>
								</td>
								<td>
									<?php if ( $is_pending ) : ?>
										<strong>در انتظار اطلاع</strong>
									<?php else : ?>
										<span style="color:#996800;font-weight:600">اطلاع داده شد</span>
									<?php endif; ?>
								</td>
								<td>
									<?php
									$delivery_raw = isset( $otp->delivery_status ) ? (string) $otp->delivery_status : '';
									$delivery     = '' !== $delivery_raw ? json_decode( $delivery_raw, true ) : null;
									if ( ! is_array( $delivery ) ) :
										?>
										<span class="description">ثبت نشده</span>
									<?php else : ?>
										<?php foreach ( array( 'email' => 'ایمیل', 'telegram' => 'تلگرام', 'sms' => 'پیامک' ) as $ch_key => $ch_label ) : ?>
											<?php
											$ch_status = isset( $delivery[ $ch_key ]['status'] ) ? (string) $delivery[ $ch_key ]['status'] : 'disabled';
											$ch_detail = isset( $delivery[ $ch_key ]['detail'] ) ? (string) $delivery[ $ch_key ]['detail'] : '';
											$ch_color  = 'sent' === $ch_status ? '#008a20' : ( 'failed' === $ch_status ? '#b32d2e' : '#646970' );
											?>
											<div style="white-space:nowrap;font-size:12px;line-height:1.8">
												<strong><?php echo esc_html( $ch_label ); ?>:</strong>
												<span style="color:<?php echo esc_attr( $ch_color ); ?>;font-weight:600"><?php echo esc_html( Azin_OTP_Delivery::status_label( $ch_status ) ); ?></span>
												<?php if ( 'failed' === $ch_status && '' !== $ch_detail ) : ?>
													<span class="description" title="<?php echo esc_attr( $ch_detail ); ?>"><?php echo esc_html( Azin_Util::str_cut( $ch_detail, 42 ) ); ?></span>
												<?php endif; ?>
											</div>
										<?php endforeach; ?>
									<?php endif; ?>
								</td>
								<td>
									<?php if ( $is_pending ) : ?>
										<form method="post" action="<?php echo esc_url( $admin_post ); ?>" style="margin:0">
											<input type="hidden" name="action" value="azin_otp_mark_relayed" />
											<input type="hidden" name="request_id" value="<?php echo esc_attr( (string) $otp->id ); ?>" />
											<?php wp_nonce_field( 'azin_otp_mark_relayed_' . (int) $otp->id, '_wpnonce', false ); ?>
											<button type="submit" class="button button-primary">کپی شد / اطلاع دادم</button>
										</form>
									<?php else : ?>
										<span class="description">—</span>
									<?php endif; ?>
								</td>
							</tr>
						<?php endforeach; ?>
					</tbody>
				</table>
			<?php endif; ?>

			<?php if ( ! empty( $history_otps ) ) : ?>
				<details style="margin-top:12px;max-width:1000px">
					<summary style="cursor:pointer">تاریخچه اخیر درخواست‌ها (<?php echo esc_html( (string) count( $history_otps ) ); ?>)</summary>
					<table class="widefat striped" style="margin-top:8px">
						<thead>
							<tr>
								<th scope="col">موبایل</th>
								<th scope="col">نام</th>
								<th scope="col">وضعیت</th>
								<th scope="col">زمان درخواست</th>
								<th scope="col">زمان تأیید/انقضا</th>
							</tr>
						</thead>
						<tbody>
							<?php foreach ( $history_otps as $otp ) : ?>
								<?php
								$status = (string) $otp->status;
								$label  = 'verified' === $status ? 'تأیید شده' : ( 'expired' === $status ? 'منقضی / باطل‌شده' : $status );
								$when   = 'verified' === $status && ! empty( $otp->verified_at ) ? (string) $otp->verified_at : (string) $otp->expires_at;
								?>
								<tr>
									<td><code dir="ltr"><?php echo esc_html( (string) $otp->mobile ); ?></code></td>
									<td><?php echo esc_html( '' !== (string) $otp->name ? (string) $otp->name : '—' ); ?></td>
									<td><?php echo esc_html( $label ); ?></td>
									<td><?php echo esc_html( wp_date( 'Y-m-d H:i:s', (int) strtotime( (string) $otp->created_at . ' UTC' ) ) ); ?></td>
									<td><?php echo esc_html( wp_date( 'Y-m-d H:i:s', (int) strtotime( $when . ' UTC' ) ) ); ?></td>
								</tr>
							<?php endforeach; ?>
						</tbody>
					</table>
					<p class="description">کدهای تأییدشده و منقضی‌شده برای حفظ حریم خصوصی در تاریخچه نمایش داده نمی‌شوند.</p>
				</details>
			<?php endif; ?>

			<hr />

			<!-- ======================= BRANDS & CATALOG ======================= -->
			<h2 id="azin-brands">برندها و کاتالوگ</h2>
			<p>خلاصه فقط‌خواندنی برندها و کاتالوگ‌های موجود در <code dir="ltr">backend/wordpress-plugin/data/</code>. آمار از روی فایل‌های واقعی کاتالوگ محاسبه می‌شود و هیچ محصول یا قیمتی حدس زده نمی‌شود.</p>
			<table class="widefat striped" style="max-width:1250px">
				<thead>
					<tr>
						<th scope="col">برند</th>
						<th scope="col">وضعیت تأیید</th>
						<th scope="col">تعداد واریانت</th>
						<th scope="col">تعداد دسته</th>
						<th scope="col">لیست / نسخه</th>
						<th scope="col">تاریخ منبع</th>
						<th scope="col">واریانت بدون قیمت</th>
					</tr>
				</thead>
				<tbody>
					<?php foreach ( $brands as $brand ) : ?>
						<?php
						$b_cat    = $brand['catalog'];
						$verified = Azin_Catalog::is_verified_status( (string) $brand['verification_status'] );
						$missing  = Azin_Catalog::missing_price_count( $brand['slug'] );
						?>
						<tr>
							<td>
								<strong><?php echo esc_html( (string) $brand['name'] ); ?></strong>
								<?php if ( '' !== (string) $brand['name_en'] ) : ?>
									<span class="description">(<?php echo esc_html( (string) $brand['name_en'] ); ?>)</span>
								<?php endif; ?>
								<br /><code dir="ltr"><?php echo esc_html( (string) $brand['slug'] ); ?></code>
							</td>
							<td>
								<?php if ( $verified ) : ?>
									<strong style="color:#008a20">تأییدشده (لیست رسمی)</strong>
								<?php else : ?>
									<strong style="color:#996800">در انتظار لیست رسمی</strong><br />
									<code dir="ltr"><?php echo esc_html( (string) $brand['verification_status'] ); ?></code>
								<?php endif; ?>
							</td>
							<td><?php echo esc_html( number_format_i18n( (int) $b_cat['variant_count'] ) ); ?></td>
							<td><?php echo esc_html( number_format_i18n( (int) $b_cat['category_count'] ) ); ?></td>
							<td>
								<?php echo '' !== (string) $b_cat['list_no'] ? esc_html( (string) $b_cat['list_no'] ) : '—'; ?>
								<?php if ( '' !== (string) $b_cat['version'] ) : ?>
									/ <?php echo esc_html( (string) $b_cat['version'] ); ?>
								<?php endif; ?>
							</td>
							<td><?php echo '' !== (string) $b_cat['source_date'] ? esc_html( (string) $b_cat['source_date'] ) : '—'; ?></td>
							<td><?php echo esc_html( number_format_i18n( (int) $missing ) ); ?></td>
						</tr>
					<?php endforeach; ?>
				</table>

			<?php Azin_Price_Versions::render_admin_section(); ?>

			<!-- ===================== USER REPORTS ===================== -->
			<hr />
			<?php Azin_Reports::render_admin_section(); ?>
			<?php Azin_Lab::render_admin_section(); ?>
			<?php Azin_Custom_Sizes::render_admin_section(); ?>

			<hr />

			<!-- ============================ LEADS ============================ -->
			<h2 id="azin-leads">درخواست‌های دریافت لیست و مشاوره</h2>
			<p>درخواست‌های ثبت‌شده از اپلیکیشن (<code dir="ltr">POST /contact-requests</code>). در نسخه ۱٫۱ هیچ پیامک/واتساپ/بله‌ای به‌صورت خودکار ارسال نمی‌شود؛ وضعیت «ارسال شد» فقط دستی و پس از انجام واقعی ثبت می‌شود.</p>

			<form method="get" action="<?php echo esc_url( admin_url( 'options-general.php' ) . '#azin-leads' ); ?>" style="display:flex;flex-wrap:wrap;gap:8px;align-items:flex-end;margin:12px 0;max-width:1200px">
				<input type="hidden" name="page" value="<?php echo esc_attr( self::PAGE_SLUG ); ?>" />
				<label>جست‌وجو
					<input type="search" name="azin_lead_q" value="<?php echo esc_attr( $lead_filters['q'] ); ?>" placeholder="موبایل، نام، برند، توضیحات" class="regular-text" />
				</label>
				<label>برند
					<select name="azin_lead_brand">
						<option value="">همه</option>
						<?php foreach ( $brand_options as $b_slug => $b_name ) : ?>
							<option value="<?php echo esc_attr( $b_slug ); ?>" <?php selected( $lead_filters['brand'], $b_slug ); ?>><?php echo esc_html( $b_name ); ?></option>
						<?php endforeach; ?>
					</select>
				</label>
				<label>کانال
					<select name="azin_lead_channel">
						<option value="">همه</option>
						<?php foreach ( $channel_labels as $c_key => $c_label ) : ?>
							<option value="<?php echo esc_attr( $c_key ); ?>" <?php selected( $lead_filters['channel'], $c_key ); ?>><?php echo esc_html( $c_label ); ?></option>
						<?php endforeach; ?>
					</select>
				</label>
				<label>وضعیت
					<select name="azin_lead_status">
						<option value="">همه</option>
						<?php foreach ( $lead_status_labels as $s_key => $s_label ) : ?>
							<option value="<?php echo esc_attr( $s_key ); ?>" <?php selected( $lead_filters['status'], $s_key ); ?>><?php echo esc_html( $s_label ); ?></option>
						<?php endforeach; ?>
					</select>
				</label>
				<button type="submit" class="button">اعمال فیلتر</button>
				<a class="button" href="<?php echo esc_url( self::page_url() . '#azin-leads' ); ?>">حذف فیلترها</a>
				<a class="button button-primary" href="<?php echo esc_url( $lead_export_url ); ?>">خروجی CSV (Excel)</a>
			</form>

			<p class="description">مجموع درخواست‌ها: <strong><?php echo esc_html( number_format_i18n( $lead_total ) ); ?></strong> (کل ثبت‌شده‌ها: <?php echo esc_html( number_format_i18n( $lead_count ) ); ?>) — صفحه <?php echo esc_html( (string) $lead_page ); ?> از <?php echo esc_html( (string) $lead_pages ); ?></p>

			<?php if ( empty( $lead_rows ) ) : ?>
				<p>درخواستی با این فیلترها یافت نشد.</p>
			<?php else : ?>
				<div style="overflow-x:auto;max-width:100%">
					<table class="widefat striped" style="min-width:1150px">
						<thead>
							<tr>
								<th scope="col">شناسه</th>
								<th scope="col">موبایل</th>
								<th scope="col">نام</th>
								<th scope="col">برند</th>
								<th scope="col">کانال</th>
								<th scope="col">توضیحات</th>
								<th scope="col">رضایت</th>
								<th scope="col">وضعیت فعلی</th>
								<th scope="col">زمان ثبت</th>
								<th scope="col">به‌روزرسانی</th>
							</tr>
						</thead>
						<tbody>
							<?php foreach ( $lead_rows as $lead ) : ?>
								<?php
								$lead_id_val = (int) $lead->id;
								$lead_status = (string) $lead->status;
								$lead_brand  = (string) $lead->brand_name !== '' ? (string) $lead->brand_name : (string) $lead->brand;
								?>
								<tr>
									<td><?php echo esc_html( (string) $lead_id_val ); ?></td>
									<td><code dir="ltr"><?php echo esc_html( (string) $lead->mobile ); ?></code></td>
									<td><?php echo esc_html( '' !== (string) $lead->name ? (string) $lead->name : '—' ); ?></td>
									<td>
										<?php echo '' !== $lead_brand ? esc_html( $lead_brand ) : '—'; ?>
										<?php if ( '' !== (string) $lead->brand ) : ?>
											<br /><code dir="ltr"><?php echo esc_html( (string) $lead->brand ); ?></code>
										<?php endif; ?>
									</td>
									<td><?php echo esc_html( isset( $channel_labels[ (string) $lead->channel ] ) ? $channel_labels[ (string) $lead->channel ] : (string) $lead->channel ); ?></td>
									<td style="max-width:220px">
										<?php echo '' !== (string) $lead->note ? esc_html( Azin_Util::str_cut( (string) $lead->note, 140 ) ) : '—'; ?>
										<?php if ( (int) $lead->user_id > 0 ) : ?>
											<br /><span class="description">کاربر: <?php echo esc_html( (string) (int) $lead->user_id ); ?></span>
										<?php endif; ?>
									</td>
									<td><?php echo ! empty( $lead->consent ) ? 'بله' : 'خیر'; ?></td>
									<td>
										<?php echo esc_html( isset( $lead_status_labels[ $lead_status ] ) ? $lead_status_labels[ $lead_status ] : $lead_status ); ?>
										<form method="post" action="<?php echo esc_url( $admin_post ); ?>" style="margin-top:6px;display:flex;flex-direction:column;gap:4px;min-width:170px">
											<input type="hidden" name="action" value="azin_lead_update" />
											<input type="hidden" name="lead_id" value="<?php echo esc_attr( (string) $lead_id_val ); ?>" />
											<?php wp_nonce_field( 'azin_lead_update_' . $lead_id_val, '_wpnonce', false ); ?>
											<select name="status" aria-label="وضعیت سرنخ <?php echo esc_attr( (string) $lead_id_val ); ?>">
												<?php foreach ( $lead_status_labels as $s_key => $s_label ) : ?>
													<option value="<?php echo esc_attr( $s_key ); ?>" <?php selected( $lead_status, $s_key ); ?>><?php echo esc_html( $s_label ); ?></option>
												<?php endforeach; ?>
											</select>
											<textarea name="note" rows="1" placeholder="یادداشت پیگیری" aria-label="یادداشت سرنخ <?php echo esc_attr( (string) $lead_id_val ); ?>" style="width:100%"><?php echo esc_textarea( (string) $lead->note ); ?></textarea>
											<button type="submit" class="button button-small">ذخیره</button>
										</form>
									</td>
									<td><?php echo esc_html( wp_date( 'Y-m-d H:i', (int) strtotime( (string) $lead->created_at . ' UTC' ) ) ); ?></td>
									<td><?php echo esc_html( wp_date( 'Y-m-d H:i', (int) strtotime( (string) $lead->updated_at . ' UTC' ) ) ); ?></td>
								</tr>
							<?php endforeach; ?>
						</tbody>
					</table>
				</div>

				<?php if ( $lead_pages > 1 ) : ?>
					<div class="tablenav" style="margin-top:8px">
						<div class="tablenav-pages">
							<?php if ( $lead_page > 1 ) : ?>
								<a class="button" href="<?php echo esc_url( add_query_arg( array_merge( $lead_query_args, array( 'page' => self::PAGE_SLUG, 'azin_lead_page' => $lead_page - 1 ) ), admin_url( 'options-general.php' ) ) . '#azin-leads' ); ?>">صفحه قبل</a>
							<?php endif; ?>
							<span class="displaying-num">صفحه <?php echo esc_html( (string) $lead_page ); ?> از <?php echo esc_html( (string) $lead_pages ); ?></span>
							<?php if ( $lead_page < $lead_pages ) : ?>
								<a class="button" href="<?php echo esc_url( add_query_arg( array_merge( $lead_query_args, array( 'page' => self::PAGE_SLUG, 'azin_lead_page' => $lead_page + 1 ) ), admin_url( 'options-general.php' ) ) . '#azin-leads' ); ?>">صفحه بعد</a>
							<?php endif; ?>
						</div>
					</div>
				<?php endif; ?>
			<?php endif; ?>

			<hr />

			<!-- ========================= NOTIFICATIONS ========================= -->
			<h2 id="azin-notifications">اعلان‌ها</h2>
			<p>اعلان‌های عمومی برای همه کاربران اپلیکیشن نمایش داده می‌شوند. کاربران آخرین ۳۰ اعلان خود و اعلان‌های عمومی را از <code dir="ltr">GET /notifications</code> دریافت می‌کنند.</p>

			<form method="post" action="<?php echo esc_url( $admin_post ); ?>" style="max-width:760px;margin-bottom:16px">
				<input type="hidden" name="action" value="azin_notification_create" />
				<?php wp_nonce_field( 'azin_notification_create' ); ?>
				<table class="form-table" role="presentation">
					<tr>
						<th scope="row"><label for="azin_notif_title">عنوان</label></th>
						<td><input type="text" id="azin_notif_title" name="title" class="large-text" maxlength="190" required placeholder="مثلاً: به‌روزرسانی لیست قیمت" /></td>
					</tr>
					<tr>
						<th scope="row"><label for="azin_notif_type">نوع</label></th>
						<td>
							<select id="azin_notif_type" name="type">
								<option value="info">اطلاع‌رسانی (info)</option>
								<option value="success">موفقیت (success)</option>
								<option value="warning">هشدار (warning)</option>
								<option value="promo">ترویجی (promo)</option>
							</select>
						</td>
					</tr>
					<tr>
						<th scope="row"><label for="azin_notif_body">متن اعلان</label></th>
						<td><textarea id="azin_notif_body" name="body" rows="4" class="large-text" required placeholder="متن پیام برای کاربران..."></textarea></td>
					</tr>
				</table>
				<?php submit_button( 'ثبت اعلان عمومی', 'primary', 'submit', false ); ?>
			</form>

			<h3>اعلان‌های اخیر (<?php echo esc_html( number_format_i18n( $notification_count ) ); ?>)</h3>
			<?php if ( empty( $recent_notifications ) ) : ?>
				<p>هنوز اعلانی ثبت نشده است.</p>
			<?php else : ?>
				<table class="widefat striped" style="max-width:1000px">
					<thead>
						<tr>
							<th scope="col">شناسه</th>
							<th scope="col">عنوان</th>
							<th scope="col">نوع</th>
							<th scope="col">مخاطب</th>
							<th scope="col">زمان</th>
						</tr>
					</thead>
					<tbody>
						<?php foreach ( $recent_notifications as $notification ) : ?>
							<tr>
								<td><?php echo esc_html( (string) (int) $notification->id ); ?></td>
								<td>
									<strong><?php echo esc_html( (string) $notification->title ); ?></strong>
									<br /><span class="description"><?php echo esc_html( Azin_Util::str_cut( (string) $notification->body, 140 ) ); ?></span>
								</td>
								<td><code dir="ltr"><?php echo esc_html( (string) $notification->type ); ?></code></td>
								<td><?php echo 0 === (int) $notification->user_id ? 'همه کاربران (عمومی)' : 'کاربر ' . esc_html( (string) (int) $notification->user_id ); ?></td>
								<td><?php echo esc_html( wp_date( 'Y-m-d H:i', (int) strtotime( (string) $notification->created_at . ' UTC' ) ) ); ?></td>
							</tr>
						<?php endforeach; ?>
					</tbody>
				</table>
			<?php endif; ?>

			<hr />

			<!-- ============================ OCR/AI ============================ -->
			<h2 id="azin-ocr">گزارش OCR و هوش مصنوعی</h2>
			<p>گزارش‌های تلمتری اپلیکیشن از <code dir="ltr">POST /ocr/jobs</code> (بدون هیچ داده شخصی اضافه؛ خلاصه متن حداکثر ۶۰۰ کاراکتر ذخیره می‌شود).</p>
			<table class="widefat striped" style="max-width:720px">
				<tbody>
					<tr>
						<th scope="row">موفق</th>
						<td style="color:#008a20"><strong><?php echo esc_html( number_format_i18n( (int) $ocr_counts['success'] ) ); ?></strong></td>
					</tr>
					<tr>
						<th scope="row">جایگزین / پشتیبان (fallback)</th>
						<td style="color:#996800"><strong><?php echo esc_html( number_format_i18n( (int) $ocr_counts['fallback'] ) ); ?></strong></td>
					</tr>
					<tr>
						<th scope="row">ناموفق</th>
						<td style="color:#b32d2e"><strong><?php echo esc_html( number_format_i18n( (int) $ocr_counts['failed'] ) ); ?></strong></td>
					</tr>
					<tr>
						<th scope="row">کل گزارش‌ها</th>
						<td><strong><?php echo esc_html( number_format_i18n( (int) $ocr_counts['total'] ) ); ?></strong></td>
					</tr>
				</tbody>
			</table>

			<?php if ( empty( $ocr_recent ) ) : ?>
				<p style="margin-top:10px">هنوز گزارش OCR/AI ثبت نشده است.</p>
			<?php else : ?>
				<div style="overflow-x:auto;max-width:100%;margin-top:10px">
					<table class="widefat striped" style="min-width:1150px">
						<thead>
							<tr>
								<th scope="col">شناسه</th>
								<th scope="col">کاربر</th>
								<th scope="col">منبع</th>
								<th scope="col">موتور</th>
								<th scope="col">وضعیت</th>
								<th scope="col">اطمینان</th>
								<th scope="col">مدت (ms)</th>
								<th scope="col">اقلام</th>
								<th scope="col">خلاصه متن</th>
								<th scope="col">خطا</th>
								<th scope="col">زمان</th>
							</tr>
						</thead>
						<tbody>
							<?php foreach ( $ocr_recent as $job ) : ?>
								<tr>
									<td><?php echo esc_html( (string) (int) $job->id ); ?></td>
									<td><?php echo esc_html( (string) (int) $job->user_id ); ?></td>
									<td><code dir="ltr"><?php echo esc_html( (string) $job->source_type ); ?></code></td>
									<td><code dir="ltr"><?php echo esc_html( (string) $job->engine ); ?></code></td>
									<td><?php echo esc_html( Azin_OCR::status_label( (string) $job->status ) ); ?></td>
									<td><?php echo esc_html( (string) $job->confidence ); ?></td>
									<td><?php echo esc_html( (string) (int) $job->duration_ms ); ?></td>
									<td><?php echo esc_html( (string) (int) $job->items_count ); ?></td>
									<td style="max-width:220px"><?php echo '' !== (string) $job->text_excerpt ? esc_html( Azin_Util::str_cut( (string) $job->text_excerpt, 80 ) ) : '—'; ?></td>
									<td style="max-width:180px"><?php echo '' !== (string) $job->error ? esc_html( Azin_Util::str_cut( (string) $job->error, 80 ) ) : '—'; ?></td>
									<td><?php echo esc_html( wp_date( 'Y-m-d H:i', (int) strtotime( (string) $job->created_at . ' UTC' ) ) ); ?></td>
								</tr>
							<?php endforeach; ?>
						</tbody>
					</table>
				</div>
			<?php endif; ?>

			<hr />

			<!-- ======================= AI SETTINGS ======================= -->
			<h2 id="azin-ai-settings">تنظیمات</h2>
			<form method="post" action="<?php echo esc_url( $options_url ); ?>">
				<?php settings_fields( self::OPTION_GROUP ); ?>
				<?php do_settings_sections( self::PAGE_SLUG ); ?>
				<?php submit_button( 'ذخیره تنظیمات' ); ?>
			</form>

			<!-- ==================== AI CONNECTIVITY (V5) ==================== -->
			<h2 id="azin-ai-connectivity">تست اتصال، کشف مدل‌ها و سلامت سرویس هوش مصنوعی</h2>
			<p>ابتدا تنظیمات بالا را ذخیره کنید؛ سپس دکمه زیر فقط با <code dir="ltr">GET /models</code> اتصال، احراز هویت و فهرست مدل‌های موجود را بررسی می‌کند. هیچ پیام تکمیل/تصویری ارسال نمی‌شود و هزینه‌ای ایجاد نمی‌کند. کلید API نه در نتیجه و نه در این صفحه نمایش داده نمی‌شود.</p>
			<form method="post" action="<?php echo esc_url( $admin_post ); ?>" style="margin-bottom:12px">
				<input type="hidden" name="action" value="azin_ai_discover" />
				<?php wp_nonce_field( 'azin_ai_discover' ); ?>
				<?php submit_button( 'تست اتصال و دریافت فهرست مدل‌ها', 'secondary', 'submit', false ); ?>
			</form>
			<?php if ( null !== $ai_discovery ) : ?>
				<?php
				$disc_ok = isset( $ai_discovery['auth'] ) && 'accepted' === $ai_discovery['auth'];
				?>
				<div class="notice notice-<?php echo $disc_ok ? 'success' : 'error'; ?> inline" style="max-width:1000px;padding:10px 14px">
					<p>
						<strong>آخرین تست:</strong>
						<code dir="ltr"><?php echo esc_html( (string) ( $ai_discovery['auth'] ?? 'نامشخص' ) ); ?></code>
						&nbsp;|&nbsp; کد HTTP: <code dir="ltr"><?php echo esc_html( (string) (int) ( $ai_discovery['http_status'] ?? 0 ) ); ?></code>
						&nbsp;|&nbsp; زمان پاسخ: <code dir="ltr"><?php echo esc_html( (string) (int) ( $ai_discovery['latency_ms'] ?? 0 ) ); ?> ms</code>
						&nbsp;|&nbsp; مدل‌ها: <strong><?php echo esc_html( (string) (int) ( $ai_discovery['models_count'] ?? 0 ) ); ?></strong>
						(تصویری: <?php echo esc_html( (string) (int) ( $ai_discovery['vision_models_count'] ?? 0 ) ); ?>)
						&nbsp;|&nbsp; زمان تست: <code dir="ltr"><?php echo esc_html( (string) ( $ai_discovery['checked_at'] ?? '' ) ); ?></code>
					</p>
					<?php if ( ! empty( $ai_discovery['error'] ) ) : ?>
						<p><strong>خطا:</strong> <code dir="ltr"><?php echo esc_html( (string) $ai_discovery['error'] ); ?></code></p>
					<?php endif; ?>
					<?php if ( ! empty( $ai_discovery['configured'] ) ) : ?>
						<p><strong>مدل‌های پیکربندی‌شده:</strong></p>
						<ul style="margin-top:0;list-style:disc;padding-right:22px">
							<?php foreach ( $ai_discovery['configured'] as $model_id => $model_info ) : ?>
								<li>
									<code dir="ltr"><?php echo esc_html( (string) $model_id ); ?></code>
									— نقش: <code dir="ltr"><?php echo esc_html( (string) ( $model_info['role'] ?? '' ) ); ?></code>
									— <?php echo ! empty( $model_info['available'] ) ? 'موجود ✅' : 'در فهرست سرویس دیده نشد ⚠️'; ?>
								</li>
							<?php endforeach; ?>
						</ul>
					<?php endif; ?>
					<?php if ( ! empty( $ai_discovery['expected_missing'] ) ) : ?>
						<p><strong>مدل‌های پیش‌فرض OpenCode که الان در فهرست نیستند:</strong>
							<?php foreach ( $ai_discovery['expected_missing'] as $missing_id ) : ?>
								<code dir="ltr"><?php echo esc_html( (string) $missing_id ); ?></code>&nbsp;
							<?php endforeach; ?>
						</p>
					<?php endif; ?>
					<?php if ( ! empty( $ai_discovery['models'] ) ) : ?>
						<details>
							<summary>نمایش کامل مدل‌های دریافتی (<?php echo esc_html( (string) count( $ai_discovery['models'] ) ); ?> مدل)</summary>
							<p style="max-height:220px;overflow:auto;direction:ltr;text-align:left;margin-top:6px">
								<?php foreach ( $ai_discovery['models'] as $model_entry ) : ?>
									<code><?php echo esc_html( (string) ( $model_entry['id'] ?? '' ) ); ?></code><?php echo ! empty( $model_entry['modalities'] ) ? ' [' . esc_html( implode( ',', array_map( 'strval', $model_entry['modalities'] ) ) ) . ']' : ''; ?><br />
								<?php endforeach; ?>
							</p>
						</details>
					<?php endif; ?>
				</div>
			<?php endif; ?>
			<h3>سلامت تجمعی مدل‌ها (از درخواست‌های واقعی استخراج)</h3>
			<p class="description">این جدول فقط از تلاش‌های واقعی مسیر <code dir="ltr">POST /ai/extract</code> پر می‌شود؛ شامل مدل، موفق/ناموفق، آخرین تأخیر و آخرین خطاست (بدون کلید، پرامپت یا تصویر).</p>
			<table class="widefat striped" style="max-width:1000px">
				<thead>
					<tr>
						<th>مدل</th>
						<th>تلاش</th>
						<th>موفق</th>
						<th>ناموفق</th>
						<th>آخرین تأخیر</th>
						<th>آخرین خطا</th>
						<th>آخرین موفقیت</th>
					</tr>
				</thead>
				<tbody>
					<?php if ( empty( $ai_health['models'] ) ) : ?>
						<tr><td colspan="7">هنوز درخواست واقعی ثبت نشده است (یا پس از استقرار نسخه 2.2.0 هنوز استخراجی انجام نشده).</td></tr>
					<?php else : ?>
						<?php foreach ( $ai_health['models'] as $model_id => $row ) : ?>
							<tr>
								<td><code dir="ltr"><?php echo esc_html( (string) $model_id ); ?></code></td>
								<td><?php echo esc_html( (string) (int) ( $row['attempts'] ?? 0 ) ); ?></td>
								<td><?php echo esc_html( (string) (int) ( $row['ok'] ?? 0 ) ); ?></td>
								<td><?php echo esc_html( (string) (int) ( $row['failed'] ?? 0 ) ); ?></td>
								<td><code dir="ltr"><?php echo esc_html( (string) (int) ( $row['last_latency_ms'] ?? 0 ) ); ?> ms</code></td>
								<td><code dir="ltr"><?php echo esc_html( (string) ( $row['last_error'] ?? '—' ) ); ?></code></td>
								<td><?php echo esc_html( (string) ( $row['last_ok_at'] ?? '—' ) ); ?></td>
							</tr>
						<?php endforeach; ?>
					<?php endif; ?>
				</tbody>
			</table>
			<p class="description">
				جمع کل درخواست‌ها: <?php echo esc_html( (string) (int) $ai_health['totals']['requests'] ); ?>
				— موفق: <?php echo esc_html( (string) (int) $ai_health['totals']['ok'] ); ?>
				— ناموفق: <?php echo esc_html( (string) (int) $ai_health['totals']['failed'] ); ?>
				<?php if ( ! empty( $ai_health['updated_at'] ) ) : ?>
					— آخرین به‌روزرسانی: <code dir="ltr"><?php echo esc_html( (string) $ai_health['updated_at'] ); ?></code>
				<?php endif; ?>
			</p>

			<hr />

			<!-- ============================ STATUS ============================ -->
			<h2 id="azin-status">وضعیت سامانه</h2>
			<table class="widefat striped" style="max-width:900px">
				<tbody>
					<tr>
						<th scope="row" style="width:300px">کاربران اپلیکیشن (نقش <code dir="ltr">azin_customer</code>)</th>
						<td><?php echo esc_html( number_format_i18n( $customer_cnt ) ); ?></td>
					</tr>
					<tr>
						<th scope="row">تعداد پیش‌فاکتورها</th>
						<td><?php echo esc_html( number_format_i18n( $invoice_cnt ) ); ?></td>
					</tr>
					<tr>
						<th scope="row">درخواست‌های ورود در انتظار/اطلاع‌داده‌شده</th>
						<td><?php echo esc_html( number_format_i18n( $pending_cnt ) ); ?></td>
					</tr>
					<tr>
						<th scope="row">درخواست‌های دریافت لیست (کل / در انتظار)</th>
						<td>
							<?php echo esc_html( number_format_i18n( $lead_count ) ); ?>
							/
							<?php echo esc_html( number_format_i18n( Azin_Leads::count_admin_rows( array( 'status' => 'pending' ) ) ) ); ?>
						</td>
					</tr>
					<tr>
						<th scope="row">اعلان‌ها (کل)</th>
						<td><?php echo esc_html( number_format_i18n( $notification_count ) ); ?></td>
					</tr>
					<tr>
						<th scope="row">گزارش‌های OCR/AI (کل)</th>
						<td><?php echo esc_html( number_format_i18n( (int) $ocr_counts['total'] ) ); ?></td>
					</tr>
					<tr>
						<th scope="row">سرویس هوش مصنوعی آنلاین</th>
						<td>
							<?php if ( $ai_enabled ) : ?>
								<strong style="color:#008a20">فعال</strong>
								— مدل: <code dir="ltr"><?php echo esc_html( (string) $settings['remote_ai_model'] ); ?></code>
								— آدرس: <code dir="ltr"><?php echo esc_html( (string) $settings['remote_ai_url'] ); ?></code>
							<?php else : ?>
								<strong style="color:#996800">غیرفعال</strong>
								<span class="description">(مسیر <code dir="ltr">/ai/extract</code> پاسخ 503 می‌دهد)</span>
							<?php endif; ?>
						</td>
					</tr>
					<tr>
						<th scope="row">کلید API سرویس هوش مصنوعی</th>
						<td>
							<?php if ( '' !== (string) $settings['remote_ai_key'] ) : ?>
								ذخیره شده: <code dir="ltr"><?php echo esc_html( Azin_Util::mask_secret( (string) $settings['remote_ai_key'] ) ); ?></code>
							<?php else : ?>
								ذخیره نشده است
							<?php endif; ?>
						</td>
					</tr>
					<tr>
						<th scope="row">مدل‌های همراه اپلیکیشن</th>
						<td>
							OCR: <?php echo esc_html( (string) count( $models['ocr'] ) ); ?> مدل
							&nbsp;|&nbsp;
							هوش مصنوعی محلی: <?php echo esc_html( (string) count( $models['local_ai'] ) ); ?> مدل
						</td>
					</tr>
					<tr>
						<th scope="row">فایل به‌روزرسانی (<code dir="ltr">update.json</code>)</th>
						<td>
							<?php if ( null === $manifest ) : ?>
								ثبت نشده است — مسیر <code dir="ltr">/app/update</code> پاسخ «به‌روزرسانی موجود نیست» می‌دهد.
							<?php else : ?>
								نسخه <strong><?php echo esc_html( (string) $manifest['version'] ); ?></strong>
								(build <?php echo esc_html( (string) $manifest['build_number'] ); ?>)
								— <?php echo esc_html( (string) $manifest['published_at'] ); ?>
								— حجم: <?php echo esc_html( size_format( (int) $manifest['size'] ) ); ?>
								— اجباری: <?php echo $manifest['mandatory'] ? 'بله' : 'خیر'; ?>
								— APK: <?php echo $manifest['has_apk'] ? 'لینک کامل' : 'تکه‌ای (' . esc_html( (string) $manifest['parts_count'] ) . ' قسمت)'; ?>
							<?php endif; ?>
						</td>
					</tr>
				</tbody>
			</table>
		</div>
		<?php
	}
}
