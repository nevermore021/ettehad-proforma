# نقطهٔ ادامه کار (RESUME_STATE)

> آخرین به‌روزرسانی: ۲۰۲۶-۱۲-۲۶ (نسخه V3 — `3.0.0+4`، آپدیت داخلی، RTL/UI، اتصال موتور سایز)

- **Goal:** فعال. توقف اجباری لغو شده (D-024)؛ ادامهٔ مراحل تا انتها مجاز است؛ فقط انتشار/استقرار زنده/هزینه/پیام واقعی نیازمند تأیید مالک است.
- **آخرین Commitهای `main` (pushشده تا `a2d5bb7`):**
  - `9db20d4` — dart format سه فایل موجود
  - `28e07c9` — feat(update): قرارداد manifest V3، دانلود resume/verify و قفل آپدیت اجباری
  - `65c222b` — fix(ui): سوایپ RTL با PageView، Glow overscroll و پدینگ directional
  - `018deb7` — feat(size): اتصال موتور سایز به فیلتر کاتالوگ، PDF و OCR/AI
  - `a2d5bb7` — chore(release): بامپ `3.0.0+4` و فیلدهای V3 در publish-release.mjs
  - Commit بعدی: اسناد V3 + گزارش تست + SHA نسخه ۳
- **نسخه:** `app/pubspec.yaml` = `3.0.0+4` (versionCode 4)؛ بک‌اند DB = `2.3.0` (بدون migration جدید).
- **Workflowها (push `9818370`):** CI ✅ (`52019271845`)، Security ✅ (`52019271928`)، Live E2E ✅ (`52019271906` شامل Live API/panel E2E، DB upgrade 1.1.0→2.3.0 + backup/restore، privacy nginx/apache، App E2E emulator x86_64)؛ Release dry-run ✅ روی `89d7c6f` (`52018120802`)؛ انتشار واقعی انجام نشد.
- **وضعیت تست فعلی (۲۰۲۶-۱۲-۲۶):**
  - `flutter test --no-pub` → **۳۸۱/۳۸۱ pass** (شامل `v3_update_test`, `v3_update_sheet_test`, `v3_shell_rtl_test`, `v3_size_wiring_test`, `v3_size_labels_test`, `v3_update_large_test` برای APK واقعی ۷۵٫۷ مگابایتی)
  - `flutter analyze --no-fatal-infos --no-fatal-warnings` → exit 0 (۰ error؛ ۱۴۱ issue info/warning)
  - `dart format --output=none --set-exit-if-changed lib test` → ۰ تغییر
  - `php scripts/php-unit/run.php` → **PASS 198 / FAIL 0** (پس از رفع باگ مالکیت سایز سفارشی + ۲ تست سازگاری v1/حجم ۷۵٫۷MB)؛ `php -l` همه فایل‌ها OK
  - Secret scan: CRITICAL=0 HIGH=0 MEDIUM=38 INFO=286
- **آپدیت داخلی:** معماری/سخت‌گیری‌ها/تست‌های خودکار کامل؛ گواهی امضای APK نسخه ۳ با نسخه ۱.۰.۰ یکسان است (`ee5ae5a9…f4f6`)؛ دانلود واقعی ۷۵٫۷MB دو قطعه‌ای با لغو/ادامه Range و SHA-256 PASS؛ **تست ارتقای واقعی روی Emulator BLOCKED** (B-004). آپدیت‌کننده v1.0.0 ایراد کدی دارد (بدون resume، دور زدن آپدیت اجباری، بدون بررسی ZIP) که از سمت سرور رفع نمی‌شود → کاربران v1 باید یک بار دستی نصب کنند.
- **UI/RTL:** ریشه بریدگی رفع شد (Glow overscroll + PageView RTL + directional padding)؛ تست ویجت ۶/۶ در ۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰؛ تأیید بصری Emulator BLOCKED.
- **موتور سایز T2.3d:** فیلتر کاتالوگ، PDF (برچسب سایز سفارشی/مبهم)، OCR/AI، مقایسه (کلید نرمال‌شده)، Custom Size، API و DB متصل؛ Excel/CSV قیمت در PHP بدون موتور Dart باقی است (باز).
- **مانع‌های باز:** B-004 (Emulator/گوشی: hypervisor نیست، AVD x86_64، APK arm64)، B-003 (انتشار/استقرار زنده)، B-002/D-013 (بازنویسی تاریخچه + چرخش کلید)، B-007 (کلید SMS/AI)، E2E زندهٔ وردپرس V3.
- **کارهای بعدی:**
  1. تأیید مالک برای انتشار زنده بک‌اند V3 و آپلود manifest/APK روی سایت (`node scripts/publish-release.mjs --apk ... --aab ... --version 3.0.0 --build 4 --notes docs/RELEASE_NOTES_3.0.0.md --github`).
  2. اجرای تست واقعی v1→v3 روی گوشی arm64 Android 11+ با ADB (B-004).
  3. بررسی‌های باز: امضای manifest (R-03)، pin اکشن‌های CI (R-04)، Excel/CSV با موتور سایز، OCR دست‌نویس/بنچمارک.
- **اسرار:** `C:\important_mohsen\.secrets\owner-provided-2026-12-26.json` (کلیدهای WP/GitHub)؛ keystore `.secrets\azin-release.jks` alias `azin-proforma`.
- **نکات محیط:** PATH خالی؛ Flutter `C:\dev\flutter\flutter\bin` (3.50.2)؛ Node `C:\dev\tools\node\node-v22.11.0-win-x64`؛ PHP `C:\dev\tools\php81`. Push با Authorization Basic. بیلد محلی نیازمند `GRADLE_USER_HOME` با init script اصلاح‌شده (`_work/gradle-home-v3`) تا Aliyun mirror به build پلاگین Flutter اضافه نشود.
- **فرمان بعدی:** «از RESUME_STATE ادامه بده؛ منتشر کن / تست دستگاه را اجرا کن.»
