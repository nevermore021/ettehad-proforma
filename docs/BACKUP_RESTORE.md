# پشتیبان‌گیری و بازگردانی

## چه چیزی باید پشتیبان‌گیری شود؟

1. **پایگاه داده وردپرس** — جدول‌های `wp_azin_otp_requests`, `wp_azin_invoices`, `wp_azin_contact_requests`, `wp_azin_notifications`, `wp_azin_ocr_jobs`، جدول کاربران/متادیتا (نقش `azin_customer`) و گزینه `azin_settings`/`azin_db_version`. (پیشوند جدول ممکن است متفاوت باشد.)
2. **`wp-content/uploads/azin-proforma/`** — مدل‌های OCR، `update.json`، APK/AAB یا قطعات انتشار، PDFهای پیش‌فاکتورها (مسیر واقعی ذخیره‌سازی فاکتورها زیر uploads افزونه است؛ کل پوشه `wp-content/uploads/azin-proforma` و در صورت وجود پوشه PDFها را کامل بگیرید).
2b. **`azin-private/` بیرون از web root** — تصاویر پیوست گزارش‌های کاربران از نسخهٔ ۲ در پوشهٔ کنار پوشهٔ وردپرس (`dirname(ABSPATH)/azin-private/reports`) ذخیره می‌شوند تا هیچ سروری نتواند مستقیم آن‌ها را سرو کند. این پوشه را هم در بکاپ فایل‌ها بگیرید (مثال: `tar -czf azin-private-$(date +%F).tar.gz ../azin-private`). اگر `AZIN_PRIVATE_STORAGE_DIR` تعریف شده باشد، همان مسیر را بکاپ بگیرید.
3. **افزونه** — `wp-content/plugins/azin-proforma-api/` (نسخه ۱٫۱٫۰) و در مخزن `backend/wordpress-plugin/` + `backend/dist/azin-proforma-api.zip`.
4. **سورس و کلیدها** — مخزن Git/Release؛ کلید امضای APK و `key.properties` به‌صورت آفلاین رمزنگاری‌شده (نه در بکاپ عمومی).

## پشتیبان‌گیری

### دستی (cPanel/Plesk/SSH)

- DB: از phpMyAdmin یا WP-CLI:

```bash
wp db export azin-backup-$(date +%F).sql --tables=$(wp db tables 'wp_azin_*' --all-tables-with-prefix | tr '\n' ' ')
# یا کل دیتابیس:
wp db export full-backup-$(date +%F).sql
```

- فایل‌ها:

```bash
tar -czf azin-uploads-$(date +%F).tar.gz wp-content/uploads/azin-proforma
tar -czf azin-plugin-$(date +%F).tar.gz wp-content/plugins/azin-proforma-api
```

### افزونه/سرویس مدیریت

- از افزونه پشتیبان‌گیری وردپرس یا بکاپ پنل میزبان (شامل دیتابیس + فایل‌ها) استفاده کنید؛ زمان‌بندی روزانه و نگهداری حداقل ۷ نسخه.
- پشتیبان‌ها را در فضای ابری/سرور دیگر (رمزنگاری‌شده) نگه دارید. فایل SQL شامل شماره تلفن‌ها و توکن‌های هش‌شده/کدهای OTP است: محرمانه.

### قبل از هر انتشار

- از DB و uploads بکاپ بگیرید؛ شماره نسخه و SHA-256 APK/AAB را ثبت کنید؛ APK/AAB نسخه قبل را در Release نگه دارید.

## بازگردانی

### پایگاه داده

```bash
wp db import full-backup-YYYY-MM-DD.sql
# یا فقط جدول‌های افزونه در صورت نیاز:
mysql -u USER -p DB < azin-backup-YYYY-MM-DD.sql
```

پس از بازگردانی، `wp-content/uploads/azin-proforma` و پوشهٔ خصوصی `azin-private` (کنار پوشهٔ وردپرس) را از آرشیو همان تاریخ برگردانید (PDFها، update.json، مدل‌ها، تصاویر گزارش‌ها) و اگر نسخه افزونه تغییر کرده بود، ZIP متناسب را نصب/فعال کنید. سپس:

```bash
php -l wp-content/plugins/azin-proforma-api/azin-proforma-api.php
curl https://mohsenfathiai.ir/wp-json/azin/v1/health
curl https://mohsenfathiai.ir/wp-json/azin/v1/app/config
```

با اولین درخواست، `maybe_upgrade()` نسخه DB را در صورت نیاز ارتقا می‌دهد.

### فایل‌ها و مانیفست به‌روزرسانی

- `uploads/azin-proforma/update.json` باید به نسخه‌ای اشاره کند که فایل APK آن در `releases/` موجود و SHA-256 آن درست است. برای عقب‌گرد، `latest.build_number` را به build نسخه سالم قبلی کاهش دهید و URL/SHA-256 آن را بگذارید؛ کاربرانی که build بالاتر دارند دیگر به‌روزرسانی نمی‌بینند (خودکار عقب‌گرد نمی‌شوند؛ باید APK نسخه قبل را دستی نصب کنند).
- اگر اپ در دسترسی به مدل‌ها مشکل دارد، پوشه مدل‌ها/فایل‌ها و دسترسی خواندن (`644` برای فایل، `755` برای پوشه) را بررسی کنید. اپ صحت مدل‌ها را با SHA-256 دوباره بررسی می‌کند.

### بازگردانی کامل پس از خرابی سرور

1. وردپرس/افزونه‌ها/قالب را بازگردانید (یا مطابق `docs/INSTALL.md` بسازید).
2. DB و uploads را از آخرین بکاپ سالم بریزید.
3. افزونه `azin-proforma-api` نسخه `1.1.0` را فعال کنید.
4. seed تنظیمات: URL/کلید/مدل AI، ایمیل مدیر OTP و سایر تنظیمات را دوباره وارد کنید (کلیدها در بکاپ DB هستند؛ مطمئن شوید بکاپ امن است).
5. کلید WPCC/CI Secrets را بررسی و در صورت لزوم بچرخانید.
6. تست دود: health/config/brands (با توکن)، یک OTP آزمایشی، ساخت فاکتور آزمایشی و حذف آن، `/app/update`.

## تمرین بازیابی

- حداقل ماهی یک‌بار روی محیط staging/لوکال بازیابی را تمرین کنید و زمان و صحت آن را ثبت کنید.
- پس از بازیابی، تست کنید که PDFهای موجود قابل دریافت‌اند، مدل‌های OCR در app دوباره pin می‌شوند (یا دوباره دانلود می‌شوند) و update manifest سالم است.
- خروجی CSV لیدها را پیش از تغییرات بزرگ بگیرید.

## حذف داده کاربر (درخواست حریم خصوصی)

۱) فاکتورها/PDFهای کاربر را از پنل/دیتابیس حذف کنید؛ ۲) لیدها را به‌صورت ناشناس/حذف کنید؛ ۳) کاربر را از وردپرس حذف کنید تا hook OTP/متادیتا پاک شود؛ ۴) اعلان‌های اختصاصی او را حذف و در صورت نیاز رکوردهای OCR مرتبط را پاک کنید. از عملیات حذف بکاپ تازه بگیرید و نتیجه را ثبت کنید.
