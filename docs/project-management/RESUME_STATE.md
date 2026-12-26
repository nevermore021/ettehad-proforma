# نقطهٔ ادامه کار (RESUME_STATE)

> آخرین به‌روزرسانی: ۲۰۲۶-۱۲-۲۶ (پس از دستور قطعی مالک برای رفع توقف و ادامهٔ پروژه)

- **Goal:** `goal-347efd89-a2b8-4f09-8095-38dfc90ca91e` — فعال (resume پس از blocked). سقف ۶۰ دور.
- **توقف اجباری ۱:** **لغو شد** (دستور مالک ۲۰۲۶-۱۲-۲۶؛ D-024). ادامهٔ همهٔ مراحل TODO تا انتها مجاز است.
- **آخرین Commit روی `main` = `origin/main`:** `6226a44` (گزارش مرحله ۱ + TODO/RISKS). CI روی آن سبز بود.
- **working tree:** ~۳۸ فایل tracked modified + ~۶۹ فایل untracked از نشست‌های قبل (B-016) — شامل بامپ نسخه `2.0.0+3`، فیکس‌های accessibility (`common.dart` + صفحات)، تست‌های `v2_screens_test.dart` / `size_engine_test.dart` / `pdf_smoke_test.dart`، `class-azin-reports.php`، اسناد کاتالوگ. **این‌ها باید بررسی، تست و در commitهای مشخص ثبت شوند** (دستور مالک: «فایل‌های تغییرکرده و تست‌های accessibility را بررسی و اصلاح کن؛ Secret Scan را اجرا کن»).
- **وضعیت تست فعلی working tree (۲۰۲۶-۱۲-۲۶):** `flutter test --no-pub --reporter expanded` → **۳۲۶/۳۲۶ پاس** (۵۶s) — `_work/v2-audit/round11/flutter_test_worktree.txt`؛ `dart format --set-exit-if-changed lib test` → ۰ تغییر؛ `flutter analyze` → ۰ error، ۱۷ warning، ۱۱۱ info (CI با `--no-fatal-infos --no-fatal-warnings` اجرا می‌شود → سبز).
- **نسخه:** آخرین انتشار عمومی = GitHub Release `v1.0.0` (۲۰۲۶-۱۲-۲۴)؛ `update.json` آن `build_number: 2`، `version: 1.0.0` → **`2.0.0+3` (versionCode 3) بزرگ‌تر است ✓ (D-023)**. `app/pubspec.yaml` الان `2.0.0+3`. بک‌اند زنده `1.2.0` (تغییر داده نشده؛ استقرار زنده فقط با تأیید مالک).
- **decisions جدید:** D-019 (B-017: عدد/شاخه صحیح، متر تا ۳ اعشار)، D-020 (B-019: اصلاح snackbar خطای Share)، D-021 (T1.6b: tap-to-open فقط‌خواندنی)، D-022 (PDFCN: در صورت دسترسی مقایسه، وگرنه موتور فعلی)، D-023 (نسخه `2.0.0+3`)، D-024 (لغو توقف اجباری ۱ + ادامهٔ TODO تا انتها).
- **مرحلهٔ جاری:** مرحله ۲ (کاتالوگ و موتور سایز) آغاز شده؛ هم‌زمان بستن باقی‌مانده‌های مرحله ۱ (B-019، T1.6b tap-to-open).
- **اسرار:** `C:\important_mohsen\.secrets\secrets.json` (github_token و…). keystore `.secrets\azin-release.jks` alias `azin-proforma`.
- **نکات محیط:** PATH خالی؛ Flutter واقعی `C:\dev\flutter\flutter\bin\flutter.bat` (env.ps1 مسیر غلط دارد)؛ git `C:\dev\tools\mingit\cmd\git.exe`؛ Android SDK `C:\dev\android`؛ JDK `C:\dev\tools\jdk\jdk-17.0.21.1+2`؛ Python `C:\Users\HP\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe`؛ PHP `C:\dev\php\bin\php.exe` (8.3 برای WP local) یا `C:\dev\tools\php81\php.exe`.
- **مانع‌های باز:** B-004 (گوشی واقعی/امولاتور — تست دستگاه NOT TESTED؛ ادامهٔ کار را متوقف نمی‌کند)، B-003 (استقرار/انتشار زنده — تأیید مالک)، B-002/D-013 (تاریخچهٔ git + چرخش کلید — مالک)، B-007 (کلید SMS/AI)، B-013 (web_search ۴۰۲؛ web_fetch OK).
- **دستور کار جاری:** بستن B-019 و T1.6b → سپس مراحل ۲ تا ۶ TODO؛ هر قابلیت: کد + تست + مدرک + Commit.
