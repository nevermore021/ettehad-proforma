# مهاجرت به نسخهٔ ۲ افزونه (Backend) — Deploy / Migration / Rollback

**نسخه:** `azin-proforma-api` **2.0.0** (DB version `2.0.0`، `api_version: 2`، namespace همان `azin/v1`).
**دامنه:** فقط `backend/wordpress-plugin/**` (به‌علاوهٔ اسناد/تست‌ها). این سند دستور استقرار نیست؛ استقرار زنده فقط توسط lead و با تأیید صریح مالک انجام می‌شود. در این working session هیچ فراخوانی زنده/استقرار/کامیت انجام نشد.

> ⚠️ نسخهٔ زنده در زمان نوشتن: **1.2.0**. نسخهٔ `2.0.0` هنوز مستقر نشده است؛ بنابراین شمارهٔ DB از `1.2.0` به `2.0.0` می‌رود (نه از 2.0.0 به 2.0.1). تغییرات schema فقط **افزایشی** هستند: dbDelta روی activate/`maybe_upgrade` سه جدول جدید را می‌سازد و ستون‌های v2 قبلی (`revision`, `root_invoice_id`, ... و `delivery_status`) را تکمیل می‌کند.

## ۱. پیش‌نیازها و محدودیت‌ها

- WordPress ≥ 6.5، PHP 8.1، MySQL/MariaDB با InnoDB (تراکنش‌ها و `SELECT ... FOR UPDATE` برای publish استفاده می‌شوند)، `ZipArchive` + `DOMDocument` برای XLSX (در صورت نبود: ورودی CSV پشتیبانی می‌شود و XLSX با خطای روشن رد می‌شود).
- **پشتیبان‌گیری قبل از استقرار** (اجباری):
  1. دامپ جدول‌های `wp_azin_invoices`, `wp_azin_otp_requests`, `wp_azin_contact_requests`, `wp_azin_notifications`, `wp_azin_ocr_jobs`, `wp_azin_idempotency` (و در صورت وجود: `wp_azin_price_versions`, `wp_azin_orders`, `wp_azin_order_status_history`).
  2. دامپ گزینه‌های `azin_settings`, `azin_db_version` (و در صورت وجود `azin_verify_secret` — مقدار آن را در لاگ/سند عمومی نگذارید).
  3. پشتیبان فایل‌های `wp-content/uploads/azin-proforma/` و کل پوشهٔ افزونه/فایل ZIP فعلی.
  4. SHA-256 بکاپ را ثبت کنید. روش‌های پیشنهادی در `docs/BACKUP_RESTORE.md`.
- WPCC db/query فقط **خواندنی** است؛ برای پاک‌سازی داده‌های تستِ سندهای صادرشده (غیرقابل‌حذف از API) یا بکاپ، دسترسی DB جدا لازم است. `scripts/backend-test-v2.mjs` این را در ابتدای اجرا تشخیص می‌دهد و در صورت خواندنی‌بودن، بخش issued را اجرا نمی‌کند (exit code 2) تا داده‌ای جا نماند.
- استقرار/تست زنده فقط بعد از تأیید صریح مالک؛ پیشنهاد: ابتدا روی staging/کپی DB.

## ۲. تغییرات Schema (فقط افزودنی)

همه با `dbDelta` ساخته می‌شوند (`Azin_DB::create_tables()`):

### جدول `{$prefix}azin_price_versions`
`id`, `brand_slug VARCHAR(40)`, `version VARCHAR(64)`, `list_no VARCHAR(64)`, `source_date VARCHAR(32)`,
`effective_from DATE NULL`, `price_valid_until DATE NULL`, `status VARCHAR(20) DEFAULT 'draft'`,
`payload LONGTEXT` (JSON: rows/catalog/detected/warnings/summary/context), `source_name VARCHAR(190)`,
`source_sha256 CHAR(64)`, `parent_version VARCHAR(64)`, `created_by BIGINT UNSIGNED`, `created_at DATETIME`,
`published_at DATETIME NULL`.
کلیدها: `PRIMARY KEY(id)`, `UNIQUE(brand_slug, version)`, `KEY(brand_slug, status)`, `KEY(created_at)`.
«یک published در هر برند» با تراکنش + قفل ردیف‌های برند تضمین می‌شود (MySQL ایندکس یکتای شرطی ندارد).

### جدول `{$prefix}azin_orders`
`id`, `order_no VARCHAR(64) NULL` (**UNIQUE**؛ ابتدا NULL، سپس `ORD-YYYYMMDD-NNNN`)،
`invoice_id BIGINT UNSIGNED NOT NULL` (**UNIQUE** — یک سفارش به‌ازای هر revision)، `invoice_number VARCHAR(64)`,
`invoice_revision INT UNSIGNED`, `root_invoice_id BIGINT UNSIGNED`, `user_id`, `brand_id`, `brand_name`,
`status VARCHAR(20) DEFAULT 'pending'`, `total BIGINT`, `currency VARCHAR(8) DEFAULT 'IRT'`, `order_note TEXT NULL`,
`created_by`, `created_at`, `updated_at`؛ ایندکس‌های `user_id`, `status`, `created_at`.

### جدول `{$prefix}azin_order_status_history`
`id`, `order_id`, `from_status VARCHAR(20)`, `to_status VARCHAR(20)`, `actor_type VARCHAR(20)`, `actor_id`,
`note TEXT NULL`, `created_at DATETIME`؛ ایندکس‌های `order_id`, `created_at`. فقط append؛ API ویرایش/حذف ندارد.

### گزینه‌ها
- `azin_settings`: کلیدهای جدید `otp_sms_enabled` (`false`), `otp_sms_provider` (`''`), `otp_sms_sender` (`''`), `otp_sms_api_key` (`''`). `seed_settings()` defaults را با موجود merge می‌کند و تنظیمات فعلی (ایمیل/SMTP/تلگرام/AI) را بازنویسی نمی‌کند.
- `azin_verify_secret`: هنگام اولین خواندن/ساخت توکن verify به‌صورت خودکار با `bin2hex(random_bytes(32))` ساخته می‌شود؛ `autoload=no`؛ هرگز در API برنمی‌گردد. مقدار قبلی (اگر بود) حفظ می‌شود.
- `azin_db_version`: `2.0.0`. اگر مقدار فعلی `2.0.0` نباشد، `Azin_DB::maybe_upgrade()` روی `init` (priority 1) `activate()` را اجرا می‌کند: `create_tables()` + `ensure_role()` + `seed_settings()` + `ensure_upload_dirs()`.

### داده‌های موجود
- **هیچ backfill لازم نیست.** `azin_invoices` موجود بدون revision با `revision=1` و ... ساخته می‌شود؛ سندهای `issued` قدیمی به‌عنوان قفل‌شده/غیرقابل‌ویرایش رفتار می‌کنند. سندهای `draft` قدیمی با `is_current=1` قابل ویرایش می‌مانند.
- `meta_json` سندهای قدیمی دست‌نخورده می‌ماند؛ `verify_*` فقط در پاسخ خواندن compute می‌شوند و ذخیره نمی‌شوند.
- کاتالوگ‌های bundled (`data/*.json`) هرگز بازنویسی نمی‌شوند. تا وقتی نسخه‌ای publish نشده، `/catalog` و `/brands` همان دادهٔ فایل همراه را با فیلدهای افزودنی (`active_source:"bundled"`, `price_version_id:null`, ...) برمی‌گردانند.
- **snapshot لیست قیمت در `meta` سند:** از این نسخه، هنگام صدور یا revise سند، سرور بر اساس `brand_id` + `price_list_version` (نسخه یا `list_no`) لیست استفاده‌شده را resolve می‌کند (نسخهٔ DB حتی آرشیو‌شده → لیست bundled منطبق → کاتالوگ فعال) و `price_list_no`, `price_list_date`, `active_source`, `seller_name` و در صورت وجود `price_list_version`, `source_sha256`, `price_version_id`, `price_valid_until` را در `meta` ذخیره می‌کند. این کلیدها persist می‌شوند (برخلاف `verify_*`). سندهای قدیمی‌تر این کلیدها را ندارند؛ PDF باید به `invoice.price_list_version`/`brand_name` fallback کند. `seller_name` نام شرکت صادرکننده است (پیش‌فرض «آذین نیو پایپ ایران»، قابل تغییر با فیلتر `azin_seller_name`). نیازی به backfill نیست؛ سندهای صادرشدهٔ قبلی دست‌نخورده می‌مانند.
- جدول‌های جدید خالی شروع می‌کنند: orders/history خالی؛ price_versions خالی.

## ۳. مراحل استقرار (فقط lead، پس از تأیید مالک)

1. بکاپ بخش ۱ را بگیرید و مسیر/SHA-256 را ثبت کنید.
2. ZIP جدید افزونه را از `backend/wordpress-plugin` بسازید (`backend/dist/azin-proforma-api.zip` — ساخت/بازسازی ZIP بخشی از این تحویل نیست؛ طبق روند lead).
3. نصب ZIP با WPCC (`plugins/install`) و activate/update. در نصب zip معمولاً فایل‌ها جایگزین می‌شوند؛ `activate` یا `maybe_upgrade` جدول‌ها را می‌سازد.
4. بررسی سریع:
   - `GET /wp-json/azin/v1/health` → `plugin_version:"2.0.0"`, `api_version:2`.
   - `SHOW TABLES LIKE 'wp_azin_%'` باید شامل `azin_price_versions`, `azin_orders`, `azin_order_status_history` باشد.
   - `SHOW COLUMNS FROM wp_azin_invoices` شامل `revision, root_invoice_id, supersedes_id, is_current, issued_at, locked_at`؛ `wp_azin_otp_requests` شامل `delivery_status`.
   - `GET /app/config` → `catalog.active_source` (`bundled` یا `db`) و `endpoints.orders`, `endpoints.verify_invoice`؛ هیچ کلید/رمز جدیدی در پاسخ نباشد.
   - `GET /catalog?brand=iran-ettehad` با توکن کاربر → 200؛ شکل قبلی حفظ شده و `price_version_id`, `active_source`, `effective_from`, `price_valid_until`, `published_at` اضافه شده‌اند.
5. پنل: Settings → پیش‌فاکتور آذین → بخش «نسخه‌های لیست قیمت» باید فرم آپلود/پیش‌نمایش و جدول خالی نمایش دهد؛ بخش پیامک در کانال‌های ارسال کد با وضعیت «هیچ ارائه‌دهنده‌ای متصل نیست» دیده شود (تغییر تنظیمات لازم نیست). **این بخش‌ها روی WordPress زنده رندر/کلیک نشده‌اند؛ اولین بررسی واقعی UI باید در همین مرحله انجام شود.**
6. تست زنده (با تأیید lead): `node scripts/backend-test-v2.mjs`. اگر WPCC db/query فقط SELECT بپذیرد، اسکریپت بخش issued (immutability/orders/verify/IDOR سندها) را SKIP می‌کند و exit code 2 می‌دهد؛ برای اجرای کامل یا باید کانال پاک‌سازی DB فراهم شود یا `AZIN_V2_ALLOW_ISSUED_LEFTOVERS=1` (با پذیرش باقی‌ماندن سند/سفارش تست) استفاده شود. ارجاع: `docs/backend-v2-report.md`.
7. تست‌های واحد بدون WordPress (قابل اجرا روی هر ماشین با PHP 8.1): `C:\dev\tools\php81\php.exe scripts/php-unit/run.php` → انتظار `PASS: 110 FAIL: 0` (در این working session همین نتیجه گرفته شد).
8. پاک‌سازی: اسکریپت v2 برند `zz-test-<runId>` و کاربران موقت را حذف می‌کند. اگر اجرای تست نیمه‌کاره ماند، با admin API نسخه‌های برند تست را rollback/delete و با DB ردیف‌های همان user_idها/برند را پاک کنید. هیچ برند واقعی را publish/rollback نکنید.
9. تنظیمات SMS: پیش‌فرض خاموش است؛ برای فعال‌سازی واقعی، provider را با فیلتر `azin_sms_provider` در یک mu-plugin/افزونهٔ جدا متصل و سپس `otp_sms_enabled` را روشن کنید. بدون provider، حتی با روشن‌بودن، `sms` برابر `disabled` می‌ماند و ایمیل/تلگرام/پنل بدون تغییر کار می‌کنند.

## ۴. Rollback (بازگشت)

### الف) بازگشت کد افزونه به 1.2.0 (بدون حذف داده)
- فایل/ZIP نسخهٔ 1.2.0 را دوباره نصب/فعال کنید. کد 1.2.0 جدول‌های جدید را نمی‌شناسد و به آن‌ها کاری ندارد؛ کاتالوگ bundled سرو می‌شود (نسخه‌های DB publish‌شده نادیده گرفته می‌شوند)، SMS/verify/orders از API حذف می‌شوند.
- توجه: `azin_db_version` ممکن است روی `2.0.0` بماند؛ `maybe_upgrade` نسخهٔ 1.2.0 مقدار متفاوت می‌بیند و `activate()` خودش را اجرا می‌کند (dbDelta فقط جدول‌های شناخته‌شده؛ option به `1.2.0`). جدول‌های جدید و ردیف‌های orders/price_versions پاک نمی‌شوند و با استقرار مجدد 2.0.0 دوباره دیده می‌شوند.
- `azin_settings` کلیدهای SMS اضافه را نگه می‌دارد؛ 1.2.0 آن‌ها را نادیده می‌گیرد. `azin_verify_secret` بی‌اثر می‌ماند (می‌توانید نگه دارید تا QRهای قبلی بعد از بازگشت همان توکن را بدهند).
- اگر قبل از rollback کد، نسخهٔ DB فعال است و نمی‌خواهید بعد از بازگشت همان کاتالوگ DB فعال بماند: ابتدا از پنل/API همان نسخه را `rollback` کنید (به bundled برمی‌گردد)، سپس کد را برگردانید. (اختیاری؛ 1.2.0 به‌هرحال DB را نمی‌خواند.)
- هیچ `DROP TABLE` یا حذف option در rollback کد لازم نیست.

### ب) حذف کامل schema (تخریبی — فقط با بکاپ تأییدشده و تأیید صریح مالک)
پس از بازگشت کد و بکاپ، در صورت نیاز:
```sql
DROP TABLE IF EXISTS wp_azin_order_status_history;
DROP TABLE IF EXISTS wp_azin_orders;
DROP TABLE IF EXISTS wp_azin_price_versions;
-- فقط اگر افزونه 2.0.0 کاملاً کنار گذاشته می‌شود و داده‌های v2 لازم نیست:
-- DELETE FROM wp_options WHERE option_name = 'azin_verify_secret';
-- DELETE FROM wp_options WHERE option_name = 'azin_db_version';  -- activation بعدی آن را می‌سازد
```
(پیشوند `wp_` را با پیشوند واقعی جایگزین کنید. تنظیمات SMS را در صورت نیاز دستی از `azin_settings` حذف کنید — کلیدهای `otp_sms_*`.) **هرگز قبل از بکاپ/تأیید اجرا نشود.**

### ج) چرخش secret verify
حذف گزینهٔ `azin_verify_secret` (یا مقدار جدید ۶۴ کاراکتری) باعث می‌شود همهٔ `verify_token`های قبلی نامعتبر شوند؛ اپ باید اسناد را دوباره بخواند تا توکن جدید بگیرد. این کار روی `invoice` داده‌ها اثری ندارد.

## ۵. ریسک‌ها و نکات عملیاتی

- **تست زنده انجام نشده**؛ جدول‌ها/راوت‌ها/UI باید اولین بار روی staging یا پس از تأیید lead تست شوند. `php -l` و unit harness شواهد محلی هستند، نه جایگزین تست WordPress/DB.
- **WPCC db/query خواندنی**: پاک‌سازی سندهای issued تست از API ممکن نیست (immutability). جزئیات در گزارش.
- **PDF خام** پشتیبانی نمی‌شود؛ text_payload مسیر جایگزین است. استخراج جدول PDF خارج از این تحویل است.
- **XLSX** فقط اولین کاربرگ و مقادیر cached؛ فرمول‌ها ارزیابی نمی‌شوند. فایل‌های بزرگ/پیچیده را ابتدا با پیش‌نمایش بسنجید. حداکثر ۵ مگابایت/۵۰۰۰ ردیف.
- **حذف variant** در import واقعی است (لیست کامل فرض می‌شود)؛ پیش‌نمایش `removed` را نشان می‌دهد. برای به‌روزرسانی جزئی، ستون‌ها/ردیف‌های کامل همان دسته‌ها را وارد کنید یا از long/wide کامل استفاده کنید.
- **یک published در هر برند** با قفل تراکنشی؛ در صورت خطای DB، تراکنش rollback می‌شود و نسخهٔ قبلی فعال می‌ماند.
- سازگاری عقب‌رو: پاسخ `/catalog` فیلدهای افزودنی دارد؛ کلاینت‌های قدیمی آن‌ها را نادیده می‌گیرند. `delivery` از 1.2.0 شیء است و v2 فقط `sms` را اضافه می‌کند.
- **Rate limit** عمومی مبتنی بر transient است (غیراتمیک)؛ محدودیت verify OTP/verify invoice در کد اضافه شده اما همزمانی شدید را به WAF/CDN بسپارید (ریسک شناخته‌شدهٔ RATE-01).
- **secret در `azin_settings`** (از جمله `otp_sms_api_key`) plaintext در option است (ریسک A-03)؛ در UI ماسک می‌شود و در API/خطاها افشا نمی‌شود، اما دسترسی DB/بکاپ باید محدود باشد.
