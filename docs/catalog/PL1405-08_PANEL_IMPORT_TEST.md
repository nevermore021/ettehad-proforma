# PL1405-08 — تست واقعی افزودن به پنل از طریق REST (T1.2d)

- تاریخ: ۱۴۰۵/۱۰/۰۴ (۲۰۲۶-۱۲-۲۵) — Asia/Tehran
- نتیجه: **۳۸/۳۸ چک PASS، EXIT=0** — دو اجرای مستقل پشت‌سرهم (`_run6_final.txt`، `_run7_repeat.txt`)
- محدوده: **WordPress ایزولهٔ local** (`127.0.0.1:8099`). **سایت زنده دست نخورد** (نیازمند تأیید مالک).

## ۱. محیط اجرا (بازتولیدپذیر)

| جزء | مقدار |
|---|---|
| پوشه | `C:\important_mohsen\_work\wplocal\` (بیرون مخزن) |
| WordPress | کپی از `C:\dev\sda-wp\wordpress` (core 7.x) |
| PHP | `C:\dev\php\bin\php.exe` 8.3.37 — **SQLite 3.54.1** |
| DB | `sqlite-database-integration` 1.8.0 → `wp-content/data/azinlocal.sqlite` |
| افزونه | `azin-proforma-api` کپی‌شده از مخزن (بعد از sync فایل `class-azin-price-versions.php`) |
| نصب | `php schema.php` (ساخت ۱۲ جدول core + seed `siteurl`) → `php bootstrap.php` (populate_options/roles، admin id=1، activate → ۹ جدول `wp_azin_*`) |
| سرو | `php -S 127.0.0.1:8099 -t wordpress` |
| ابزار کمکی | `localadmin.php` (`mobile` / `otp` / `reset`) — معادل WPCC `db/query` در محیط local، بدون کلید |

### دو مانع محیطی که رفع شد (ثبت برای تکرار)
1. **PHP 8.1 (`C:\dev\tools\php81`) با SQLite 3.36.0 کار نمی‌کند**: drop-in حداقل ۳.۳۷.۰ می‌خواهد (`The SQLite version 3.36.0 is not supported`) و هر query fail می‌شود → `is_blog_installed()` خطا را «جدول وجود دارد» تفسیر و `dead_db()` می‌زند. راه‌حل: PHP 8.3 (`C:\dev\php`).
2. **نصب از صفر با این drop-in ممکن نیست**: `wp_not_installed()` → `is_blog_installed()` **قبل از** `wp_installing()` ارزیابی می‌شود؛ با options خالی ولی جداول موجود → dead_db. راه‌حل: فاز ۱ (SHORTINIT) جداول را می‌سازد + یک ردیف `siteurl` seed می‌کند؛ فاز ۲ `populate_options()`/`populate_roles()` را صریح صدا می‌زند.

## ۲. سناریو (همه از طریق HTTP واقعی، بدون stub)

| بخش | چک‌ها | نتیجه |
|---|---|---:|
| توکن مدیر از مسیر واقعی OTP | `request-code` 200 → خواندن کد از DB → `verify-code` 200 (token 64-hex) → `auth/me` id=1 | ۴/۴ |
| کنترل دسترسی | بی‌نام → ۴۰۳ `azin_forbidden`؛ مشتری → ۴۰۳ | ۲/۲ |
| **OTP rate-limit واقعی** | درخواست ۲ و ۳: ۲۰۰؛ درخواست ۴ در پنجره → **۴۲۹ `azin_rate_limited`, `retry_after=591`** | ۳/۳ |
| وضعیت اولیه | لیست خالی، active=null؛ `/catalog` = PL1405-02 با ۱۶۷ واریانت | ۲/۲ |
| Preview (dry-run) | 200، ok=true، ۰ خطا، format=csv، ۴۰۲ ردیف / ۱۱ دسته / ۱۶۷ واریانت / added=0 / removed=0، bytes=47906 == فایل | ۵/۵ |
| رد ورودی نامعتبر | قیمت غیرعددی → ok=false؛ PDF → ۴۰۰ `azin_pdf_import_unsupported`؛ بدون brand → ۴۰۰ | ۳/۳ |
| ساخت draft | ۲۰۱، published=false، sha256 فایل == `61bee587…`، list_no=PL1405-08؛ تکراری → ۴۰۹ `azin_price_version_exists`؛ draft `/catalog` را عوض نمی‌کند | ۵/۵ |
| انتشار | publish 200؛ لیست: published + active؛ `/catalog` از DB → **PL1405-08**، ۱۶۷ واریانت، ۳۴۳ سلول عددی، ۵۹ ستاره، مجموع ۵,۴۸۴,۴۶۶,۰۰۰؛ `/brands` PL1405-08 | ۵/۵ |
| برابری با JSON | **۴۰۲/۴۰۲ سلول سرویس‌شده == JSON استخراج‌شده، ۰ mismatch** | ۱/۱ |
| حذف | published → ۴۰۹ `azin_price_version_active` | ۱/۱ |
| Rollback | 200؛ `/catalog` دقیقاً == وضعیت اولیه (PL1405-02)؛ active=null، ۱ archived؛ حذف archived → ۲۰۰؛ لیست خالی | ۵/۵ |

## ۳. تغییر کد لازم بود (و تست شد)

**نقص یافت‌شده:** کاتالوگ canonical قیمت «بدون قیمت» را `null` (نمایش `*`) نگه می‌دارد — در PL1405-08: ۵۹ سلول، از جمله **۱۸ واریانت کاملاً بدون قیمت** (double-nipple، elbow-180 بزرگ، reducer-inch بزرگ) و ۱۴ واریانت با یک ستون null. importer فعلی هر سلول خالی/`*` را خطا می‌داد → این ۱۸ واریانت **حذف** می‌شدند و ۱۴ ستون گم می‌شدند (در اجرای اول: `removed=167`، بعد `removed=18`).

**تغییر** (`class-azin-price-versions.php`): نشانهٔ صریح `*` به‌عنوان «بدون قیمت» پذیرفته و به‌صورت `null` (نه `0`) نگه داشته می‌شود — در هر دو حالت long و wide. سلول **خالی** همچنان خطاست (`missing_price`/`invalid_price`) تا فراموشی ستون بی‌صدا «بدون قیمت» نشود.

- `is_no_price_marker()` جدید
- long: `prices[$pkey] = ['value' => null, 'label' => …]`؛ نگاشت `(int)` → null-preserving
- wide: `prices[$pc_idx] = null`؛ `isset` → `array_key_exists` (وگرنه کلید null گم می‌شد)
- کاتالوگ نهایی: `prices_out[k] = null` (قبلاً `(int) null` = ۰)
- تشخیص تکرار کلید: `isset` → `array_key_exists`

**تست unit** (`scripts/php-unit/run.php`): ۱۱۰ → **۱۲۰ PASS / ۰ FAIL** (۱۰ تست جدید: marker در long/wide، null نه ۰، واریانت همه-null حفظ، سلول خالی رد، کلید تکراری با `*` رد). baseline قبلی: `t1_2d/phpunit_baseline.txt`، بعد: `t1_2d/phpunit_after.txt`.

## ۴. قالب ورودی

کاتالوگ ۱۱ دسته با ستون‌های قیمت متفاوت دارد → **فرمت long** (یک ردیف per واریانت×ستون؛ `price_key`, `price_label`, `price`). مبدل: `scripts/pricing/catalog_to_import_csv.py` → `PL1405-08-import.csv` (۴۰۲ ردیف، ۳۴۳ عددی، ۵۹ `*`، SHA-256 `61bee5878c40cd3045cdd380d1c2308d1b3841c5d85ea87f222db982d026ded0`).

## ۵. چیزی که تأیید نشد

- **پنل HTML (فرم import در wp-admin): NOT TESTED** — فقط REST تست شد (همان کد `preview_payload`/`create_payload` را صدا می‌زند، اما خود فرم/nonce/آپلود فایل multipart نه).
- **روی سایت زنده: اجرا نشد** — نیازمند تأیید صریح مالک (D-002).
- **اپ Flutter در برابر این سرور local: NOT TESTED** (T1.1x).

## ۶. بازتولید

```
cd C:\important_mohsen\_work\wplocal
C:\dev\php\bin\php.exe localadmin.php reset
C:\dev\tools\node\node-v22.11.0-win-x64\node.exe C:\important_mohsen\_work\v2-audit\t1_2d\t1_2d_price_versions_local.mjs
```
