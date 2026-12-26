# نقطهٔ ادامه کار (RESUME_STATE)

> آخرین به‌روزرسانی: ۲۰۲۶-۱۲-۲۶ (سایز سفارشی سرتاسری + DB 2.3.0)

- **Goal:** `goal-347efd89-a2b8-4f09-8095-38dfc90ca91e` — فعال. توقف اجباری ۱ لغو شده (D-024)؛ ادامهٔ مراحل TODO تا انتها مجاز است، فقط انتشار/استقرار زنده/هزینه/پیام واقعی نیازمند تأیید مالک است.
- **آخرین Commitها روی `main` (pushشده تا `48e808f`):**
  - `a46a9c1` — UI/دسترس‌پذیری، `v2_screens_test`، T1.6b/B-019، اسکرین‌شات‌ها
  - `53e3836` — موتور سایز `size_engine.dart` + ۶۹ تست + `docs/catalog/*`
  - `8aef86c` — اسناد/اسکریپت‌های OCR و دیتاست + اسکنر Secret + php-unit bootstrap
  - `f1f2bec` — بامپ `2.0.0+3`، Release Notes، تست دود PDF، اسناد PM
  - `0098301` — بک‌اند مرکز گزارش کاربران (`class-azin-reports.php`) و آزمایشگاه (`class-azin-lab.php`)، جداول جدید (DB 2.1.0)، تست PHP ۱۵۹ pass
  - `688cf76` — اپ: فرم گزارش خطا با رضایت صریح + اتصال موتور سایز به جست‌وجوی کاتالوگ و انتخاب کالای پیش‌فاکتور + ۱۱ تست جدید
  - `48e808f` — اصلاحات E2E زنده/ذخیرهٔ خصوصی/امولاتور؛ همهٔ workflowها سبز
  - `ecfb9b8` — تاریخچهٔ تغییر وضعیت گزارش‌ها (`report_events`، DB 2.2.0، REST/پنل/API، تست PHP ۱۷۰ pass، E2E)
  - `cfebce1` — سایز سفارشی سرتاسری (`custom_sizes`، DB 2.3.0، REST/پنل/API/اپ، تست PHP ۱۸۲ pass، E2E)
- **working tree:** فقط اسناد PM این commit (TODO، ماتریس، DECISIONS D-025/D-026، CHANGELOG، DAILY_PROGRESS، RESUME_STATE) — پس از commit باید تمیز باشد.
- **وضعیت تست فعلی (۲۰۲۶-۱۲-۲۶):**
  - `flutter test --no-pub --reporter expanded` → **۳۳۹/۳۳۹ pass** (`_work/v2-audit/round13/flutter_verify.txt`)
  - `flutter analyze --no-fatal-infos --no-fatal-warnings` → exit 0 / ۰ error (۱۳۰ issue: warning/info)
  - `dart format --output=none --set-exit-if-changed lib test` → ۰ تغییر
  - `php scripts/php-unit/run.php` → **PASS 182 / FAIL 0**؛ `php -l` همهٔ فایل‌ها OK
  - Secret scan (آخرین اجرا): CRITICAL=0 HIGH=0 MEDIUM=10 INFO=206 (`_work/v2-audit/round13/secret-scan.*`)
- **نسخه:** `app/pubspec.yaml` = `2.0.0+3` (versionCode 3 > 2 آخرین انتشار `v1.0.0`) (D-023). بک‌اند زنده `1.2.0` — استقرار زنده انجام نشده (نیازمند تأیید مالک).
- **decisions جدید:** D-025 (ذخیرهٔ خصوصی گزارش + رضایت صریح + گارد split در آزمایشگاه)، D-026 (قواعد اتصال موتور سایز به جست‌وجو و برچسب «تأیید کنید» برای تبدیل/نزدیک نامی).
- **مرحلهٔ جاری:** مرحله ۲ (کاتالوگ و سایز) + مرحله ۳ (گزارش کاربران/پنل) در جریان؛ مراحل ۴ (OCR/AI)، ۵ (قابلیت‌های تجاری)، ۸ و ۹ باقی است.
- **کارهای فوری بعدی:**
  1. T2.3d: اتصال `size_engine.dart` به فیلتر، PDF (نمایش/برچسب سایز)، Excel/CSV، OCR، مقایسهٔ برند، پنل، API و DB (فقط جست‌وجو و picker وصل شده).
  2. T2.3c: مسیر تأیید Custom Size در پنل/API/DB.
  3. T2.1a–e: پنل نسخه‌های قیمت (ایمپورت Excel/CSV/PDF/تصویر، preview، rollback)، تفکیک قیمت خرید/فروش، موجودی نامشخص، افزودن برند.
  4. T3.3: تست‌های امنیتی (IDOR/OTP/upload/rate limit) و T3.4: E2E زندهٔ وردپرس برای مرکز گزارش و آزمایشگاه.
  5. T4: دیتاست ۱۰۰ نمونهٔ دست‌نویس مجاز، بنچمارک موتورها، AI Gateway، OpenCode Go (بررسی مستند موجود).
  6. T5: CRM، قیمت‌گذاری، سفارش، سه قابلیت منتخب.
  7. T8 تست کامل ≥۱۰۰ سناریو + Backup/Restore؛ سپس T9 ساخت APK/AAB کاندید `2.0.0+3`، SHA-256 و توقف برای تأیید انتشار.
- **مانع‌های باز:** B-004 (گوشی واقعی/امولاتور)، B-003 (انتشار/استقرار زنده)، B-002/D-013 (بازنویسی تاریخچه + چرخش کلید)، B-007 (کلید SMS/AI)، E2E زندهٔ وردپرس انجام نشده.
- **اسرار:** `C:\important_mohsen\.secrets\owner-provided-2026-12-26.json` (کلیدهای WP و GitHub). keystore `.secrets\azin-release.jks` alias `azin-proforma`.
- **نکات محیط:** PATH خالی؛ Flutter `C:\dev\flutter\flutter\bin`؛ Node `C:\dev\tools\node\node-v22.11.0-win-x64`؛ PHP `C:\dev\tools\php81`؛ Python `C:\Users\HP\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`. Push: `git -c credential.helper= -c http.extraheader="Authorization: Basic <base64(x-access-token:TOKEN)>" push origin main` (با Bearer گیر می‌کند).
- **فرمان بعدی:** «از RESUME_STATE ادامه بده؛ T2.3d و مسیر Custom Size را تمام کن.»
