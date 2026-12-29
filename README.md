# پیش‌فاکتور — Azin Proforma

اپلیکیشن اندروید و سامانهٔ وردپرسی «پیش‌فاکتور» برای **آذین نیو پایپ ایران**: قیمت‌نامهٔ رسمی سه برند، پردازش تصویر با OCR داخلی و مدل بینایی آنلاین، ساخت و صدور پیش‌فاکتور با PDF فارسی، و پنل مدیریت.

> **نسخهٔ منتشرشده و پروداکشن (دست‌نخورده):** `3.0.0+4` (Version Code 4) • افزونهٔ 2.0.0 / API 2 / DB 2.3.0 روی `mohsenfathiai.ir`.
>
> **نسخهٔ بعدی (Release Candidate روی شاخه):** `4.0.0+5` (Version Code 5، افزونهٔ 2.1.0، DB 2.3.0) روی `feature/v4-scan-reconstruction` ساخته و آزمایش شده اما **هنوز منتشر/مستقر نشده**؛ نیازمند تأیید مالک است. خلاصه: [`docs/RELEASE_NOTES_4.0.0.md`](docs/RELEASE_NOTES_4.0.0.md)، معماری: [`docs/reconstruction/ARCHITECTURE_V4.md`](docs/reconstruction/ARCHITECTURE_V4.md)، شواهد/بلاکرها: [`docs/reconstruction/RELEASE_APPROVAL_V4.md`](docs/reconstruction/RELEASE_APPROVAL_V4.md)، [`docs/reconstruction/REMAINING_ERRORS_AND_BLOCKERS.md`](docs/reconstruction/REMAINING_ERRORS_AND_BLOCKERS.md).
>
> **مهم:** تست ۱۰۰۰ نمونهٔ دست‌نویس واقعی **BLOCKED** است (نمونه‌ای در دسترس نبود)؛ اعداد بنچمارک روی تصاویر مصنوعی، دقت دست‌نویس واقعی نیستند — [`docs/reconstruction/HANDWRITTEN_1000_REPORT.md`](docs/reconstruction/HANDWRITTEN_1000_REPORT.md).

> **نسخهٔ جاری:** `3.0.0+4` (Version Code 4، arm64-v8a، Android 11+) • **بک‌اند زنده:** افزونهٔ 2.0.0 / API 2 / DB 2.3.0 روی `mohsenfathiai.ir` • آخرین به‌روزرسانی: ۲۰۲۶-۱۲-۲۸.

## پیوندها

| مورد | نشانی |
|---|---|
| سایت و پنل مدیریت | <https://mohsenfathiai.ir/> (ورود مدیران: `/wp-admin/`) |
| API زنده | <https://mohsenfathiai.ir/wp-json/azin/v1/health> |
| مخزن کد | <https://github.com/nevermore021/ettehad-proforma> |
| انتشار نسخه‌ها | <https://github.com/nevermore021/ettehad-proforma/releases> |
| دانلود APK نسخه ۳ | <https://github.com/nevermore021/ettehad-proforma/releases/download/v3.0.0/azin-proforma-3.0.0-arm64.apk> |
| صفحهٔ دانلود سایت | <https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/download/index.html> |

## تغییرات اصلی نسخه ۳

- **آپدیت داخلی بازنویسی‌شده:** manifest نسخه‌بندی‌شده (`version_code`, `update_type`, `sha256`, `apk_parts`, ...)، فقط نسخهٔ بالاتر، URL فقط HTTPS، دانلود با Range/resume، بررسی حجم/SHA-256/ZIP، نصب با Package Installer اندروید و قفل کامل آپدیت اجباری. جزئیات: [`docs/update/IN_APP_UPDATE.md`](docs/update/IN_APP_UPDATE.md).
- **رفع بریدگی سمت چپ و سوایپ RTL:** علت اصلی `StretchingOverscrollIndicator` اندروید ۱۲+ روی نوارهای افقی RTL بود؛ `AzinScrollBehavior` در کل اپ آن را با Glow جایگزین کرد. `PageView` RTL-آگاه اضافه شد و باگ تپ تب در میانهٔ انیمیشن نیز رفع شد. ممیزی: [`docs/ui/UI_UX_AUDIT_V3.md`](docs/ui/UI_UX_AUDIT_V3.md).
- **پردازش تصویر واقعی با OpenCode Go:** تصویر از اپ به `POST /ai/extract` و از سرور به OpenCode Go فرستاده می‌شود؛ کلید فقط روی سرور است. مدل پیش‌فرض **`deepseek-v4.1-flash`** با `thinking: disabled` است. اپ حتی بدون مدل OCR محلی می‌تواند تصویر را تحلیل کند و نتیجه را به‌صورت پیش‌نویس قابل بازبینی (شامل کد کالا، برند، سایز، تعداد، قیمت و هشدارها) نشان می‌دهد. مقایسهٔ مدل‌ها: [`docs/ocr/V3_VISION_BENCHMARK.md`](docs/ocr/V3_VISION_BENCHMARK.md).
- **موتور سایز در Excel/CSV:** پورت PHP موتور سایز با مرجع مشترک ۹۸۷ ردیفی؛ `size_info` و پرچم‌های بازبینی در ورود و خروجی CSV ادمین. تبدیل ریاضی واحد هرگز معادل تجاری اعلام نمی‌شود.
- **مرکز گزارش:** ثبت گزارش از خانه/ورود/اسکن و سایر صفحات، ارسال خروجی OCR برای نمایش کنار تصویر در پنل، رضایت جداگانهٔ دیتاست (پیش‌فرض خاموش و فقط boolean معتبر) و حذف فیلدهای داخلی از پاسخ کاربر.
- **استقرار زنده:** مهاجرت DB از 1.2.0 به 2.3.0 با حفظ داده‌ها (۳ کاربر، ۵ OTP) و بکاپ پیش از ارتقا.

## امکانات

- **ورود فقط با موبایل:** OTP شش‌رقمی با ایمیل مدیر/تلگرام/پنل؛ محدودیت نرخ، انقضا و ابطال کدهای قدیمی.
- **سه برند:** ایران اتصال (PL1405-02؛ ۱۶۷ واریانت)، آذین لوله (۲۶۹ واریانت)، نیوپایپ (۵۵۱ واریانت)؛ منبع PDF رسمی و SHA-256 در [`docs/PRICE_SOURCES.md`](docs/PRICE_SOURCES.md).
- **جست‌وجو/فیلتر/مرتب‌سازی/مقایسه:** جست‌وجوی سایزآگاه با موتور سایز، فیلتر دسته/برند/سایز، مقایسهٔ برندها بر پایهٔ کلید نرمال‌شدهٔ سایز.
- **پیش‌فاکتور:** چندقلمی، انتخاب از کاتالوگ یا دستی، تخفیف/حمل/مالیات، Snapshot قیمت، پیش‌نویس، تاریخچه، ویرایش، PDF فارسی/RTL چندصفحه‌ای، اشتراک/چاپ/کپی.
- **اسکن:** دوربین/گالری/PDF؛ OCR داخلی Tesseract یا مدل بینایی آنلاین (OpenCode Go)؛ هر خروجی نامطمئن با «نیازمند بازبینی» و قابل اصلاح دستی نمایش داده می‌شود. مدل محلی Gemma اختیاری است و ۲٫۴۸GB جداگانه دانلود می‌شود.
- **سایز سفارشی:** ثبت سایز خارج از کاتالوگ با تأیید مدیر؛ هرگز محصول رسمی محسوب نمی‌شود.
- **مدل‌ها، اعلان‌ها، درخواست لیست/مشاوره** و پنل مدیریت کامل (OTP، کاتالوگ، لیدها + CSV، گزارش‌ها، آزمایشگاه OCR، سایز سفارشی، اعلان‌ها، تنظیمات AI).
- **آپدیت داخلی:** manifest نسخه‌بندی‌شده، دانلود قطعه‌ای با resume، اعتبارسنجی SHA-256 و امضای Android، حالت اجباری/اختیاری.

## وضعیت تست و صداقت

- **Flutter:** ۴۵۳ تست PASS (شامل ۲۲ تست RTL شل، ۲۴ تست سطوح RTL در ۴ اندازه، ۴ تست اسکرین‌شات سوایپ، ۶ تست AI remote و تست‌های آپدیت/حجم ۷۵٫۷MB)؛ `flutter analyze` بدون error؛ `dart format` تمیز.
- **PHP:** ۳۴۹ تست PASS (شامل موتور سایز CSV/XLSX، قرارداد آپدیت V3 و AI/OpenCode)؛ `php -l` همهٔ فایل‌ها OK.
- **CI/Security/Live E2E:** برای commitهای `578e486` و `dbb1e24`/`abeed84` اجرا و سبز شدند (CI شامل ساخت APK/AAB امضاشده، Live API/panel، DB upgrade 1.1.0→2.3.0 + backup/restore و Report privacy روی nginx/apache).
- **آپدیت واقعی:** workflow `V3 Upgrade E2E` نسخهٔ امضاشدهٔ v1.0.0 (build 2) را روی امولاتور x86_64 نصب، وارد اپ می‌کند و از طریق updater خود v1، بیلد تستی امضاشدهٔ V3 (build 4، همان کد و همان keystore، فقط ABI x86_64) را دانلود و با Package Installer نصب می‌کند؛ سپس نشست/داده و «به‌روز بودن» را بررسی می‌کند. جزئیات و شواهد در [`docs/testing/V3_TEST_REPORT.md`](docs/testing/V3_TEST_REPORT.md) و [`docs/testing/emulator_upgrade_e2e.md`](docs/testing/emulator_upgrade_e2e.md).
- **محدودیت‌ها:** APK تحویلی arm64 است و نصب آن روی گوشی arm64 واقعی انجام نشده (امولاتور x86_64 با بیلد تستی ABI جایگزین تأیید شد). بنچمارک مدل‌ها روی دو تصویر مصنوعی و یک اجرا برای هر مدل است. آزمایشگاه OCR بارگذاری/اجرای خودکار مدل و CER/WER خودکار ندارد. امضای رمزنگاری‌شدهٔ manifest پیاده‌سازی نشده است. خروجی CSV/XLSX در PHP تست واحد دارد اما رندر پنل/admin-post در وردپرس زنده تست نشده است. امکانات جانبی مثل ERP، پرداخت آنلاین و انبار اضافه نشده‌اند.

## معماری

```
app/                         Flutter 3.50.2 / Dart 3.14.2 (Riverpod, Material 3 RTL)
  lib/core/                  API client، مدل‌ها، موتور سایز، آپدیت، OCR/AI، PDF
  lib/features/              shell، auth، home، catalog، invoices، scan، reports، update، more
  test/                      تست‌های واحد/ویجت/اسکرین‌شات
backend/wordpress-plugin/    افزونهٔ Azin Proforma API 2.0.0 (DB 2.3.0، PHP 8.1)
  includes/                  REST، OTP، کاتالوگ/قیمت، سایز، فاکتور، گزارش/آزمایشگاه، AI، آپدیت، ادمین
  data/                      brands/catalogs + size_reference.json
scripts/                     deploy، publish-release، e2e، ocr-lab/benchmark، php-unit، pricing
docs/                        API، آپدیت، UI، OCR، تست، امنیت، PM، ممیزی‌ها
.github/workflows/           CI، Security، Live E2E، V3 Upgrade E2E، Release
```

## ساخت از سورس

نیازها: Flutter 3.50.2 (Dart 3.14.2)، JDK 17، Android SDK (platform 36، build-tools 36.0.0، NDK 28.2.13676358، CMake 3.22.1)، Node 22.

```bash
cd app
flutter pub get
flutter test --no-pub
flutter analyze --no-fatal-infos --no-fatal-warnings
# امضا: key.properties + keystore (خارج از مخزن)
flutter build apk --release --target-platform android-arm64
```

Backend/تست:

```bash
php -d extension=zip scripts/php-unit/run.php   # 349 pass (ZipArchive needed)
node scripts/deploy-backend.mjs                 # ساخت ZIP و استقرار با WPCC_KEY
node scripts/ocr-lab/v3_benchmark.mjs --help     # benchmark مدل‌ها (کلید از env/فایل بیرونی)
```

کلیدها هرگز در مخزن نیستند. `key.properties`، keystore، `.secrets/` و فایل‌های env در `.gitignore` هستند و برای CI فقط از GitHub Secrets استفاده می‌شود.

## مستندات کلیدی

- [docs/RELEASE_NOTES_3.0.0.md](docs/RELEASE_NOTES_3.0.0.md) — یادداشت انتشار نسخه ۳
- [docs/update/IN_APP_UPDATE.md](docs/update/IN_APP_UPDATE.md) — سیستم آپدیت و تست واقعی
- [docs/ui/UI_UX_AUDIT_V3.md](docs/ui/UI_UX_AUDIT_V3.md) — ممیزی و رفع بریدگی RTL
- [docs/testing/V3_TEST_REPORT.md](docs/testing/V3_TEST_REPORT.md) — گزارش کامل تست نسخه ۳
- [docs/ocr/V3_VISION_BENCHMARK.md](docs/ocr/V3_VISION_BENCHMARK.md) — مقایسهٔ واقعی مدل‌های بینایی
- [docs/ocr/OPENCODE_GO_INTEGRATION.md](docs/ocr/OPENCODE_GO_INTEGRATION.md) — معماری اتصال OpenCode Go
- [docs/audits/v3-report-lab-security-audit.md](docs/audits/v3-report-lab-security-audit.md) — ممیزی گزارش/آزمایشگاه/امنیت
- [docs/project-management/FINAL_ACCEPTANCE_REPORT.md](docs/project-management/FINAL_ACCEPTANCE_REPORT.md) — پذیرش نهایی
- [docs/API_CONTRACT.md](docs/API_CONTRACT.md) — قرارداد API
- [docs/INSTALL.md](docs/INSTALL.md) — نصب/ساخت/انتشار

## اعتبار و مجوز

فونت Vazirmatn (SIL OFL 1.1)، مدل‌های OCR از `tessdata_best` (Apache-2.0)، Gemma 4 E2B (Apache-2.0)، کتابخانه‌های PDF (Apache-2.0 / Syncfusion Community — شرایط استفادهٔ تجاری Syncfusion را بررسی کنید). کد اختصاصی برای آذین نیو پایپ ایران تهیه شده است.
