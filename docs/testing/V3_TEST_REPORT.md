# گزارش تست نسخه ۳ (V3_TEST_REPORT)

این گزارش دو لایه دارد: **اجرای پایه ۲۰۲۶-۱۲-۲۶** (بخش‌های ۱ تا ۶) و **اجرای نهایی ۲۰۲۶-۱۲-۲۸** (بخش ۷ برای موتور سایز و بخش ۸ برای وضعیت نهایی V3). در تناقض، بخش ۸ معتبر است. نسخه: `3.0.0+4` (versionCode 4).

> همه اعداد این گزارش از اجرای واقعی در همین محیط هستند. هر مورد اجرا‌نشده با `NOT TESTED` یا `BLOCKED` مشخص شده است.
> **به‌روزرسانی ۲۰۲۶-۱۲-۲۸:** تست واقعی ارتقا روی امولاتور دیگر BLOCKED نیست و در GitHub Actions اجرا و PASS شد؛ جزئیات در §۸.

## ۱. خلاصه نتایج

| رده | دستور | نتیجه |
|---|---|---|
| Flutter analyze | `flutter analyze --no-fatal-infos --no-fatal-warnings` | **exit 0** — ۰ error، ۱۴۱ issue (info/warning) |
| Flutter format | `dart format --output=none --set-exit-if-changed lib test` | **exit 0** — ۰ تغییر (Flutter/Dart 3.50.2 / 3.14.2) |
| Flutter tests | `flutter test --no-pub` | **۳۸۱/۳۸۱ pass** (شامل ۴۲ تست جدید V3) |
| PHP unit tests | `php scripts/php-unit/run.php` | **PASS 198 / FAIL 0** (شامل ۱۳ تست V3 update + ۲ تست سازگاری v1/حجم ۷۵٫۷ مگابایت + ۱ تست رگرسیون مالکیت سایز سفارشی) |
| PHP lint | `php -l` روی همه فایل‌های افزونه | **OK** |
| Secret scan | `node scripts/security/secret-scan.mjs` | **CRITICAL=0 HIGH=0** (MEDIUM=38 INFO=289) |
| تطبیق گواهی امضای v1.0.0 و build فعلی | `apksigner verify --print-certs` روی هر دو APK | **یکسان** — `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` (CN=Azin Proforma) |
| دانلود واقعی ۷۵٫۷ مگابایت (دو قطعه، Range، SHA-256) | `flutter test --no-pub test/v3_update_large_test.dart` با APK واقعی | **PASS** (لغو در ۵۰٪، ادامه با Range/206، SHA برابر) |
| Release APK build | `flutter build apk --release --target-platform android-arm64` | **موفق** — 75,730,243 بایت |
| Release AAB build | `flutter build appbundle --release --target-platform android-arm64` | **موفق** — 59,990,165 بایت |
| امضا/شناسه APK | `apksigner verify --verbose --print-certs` + `aapt2 dump badging` | **Verifies** (v2=true)، گواهی سازگار با نسخه ۱ |
| تست دستگاه/Emulator | نصب v1→ارتقا→v3 | **BLOCKED** (B-004) |
| CI (push `9818370`) | GitHub Actions run `52019271845` | **SUCCESS** — lint بک‌اند، Flutter analyze+tests، ساخت APK/AAB امضاشده |
| Security (push `9818370`) | GitHub Actions run `52019271928` | **SUCCESS** |
| Live E2E (push `9818370`) | GitHub Actions run `52019271906` | **SUCCESS** — Live API + admin panel E2E (پس از رفع باگ مالکیت سایز سفارشی)، DB upgrade 1.1.0→2.3.0 + backup/restore، Report image privacy (nginx و apache)، App E2E on Android emulator (x86_64) |
| Release dry-run (workflow_dispatch `89d7c6f`) | GitHub Actions run `52018120802` | **SUCCESS** — فقط build/sign/checksum؛ هیچ انتشار/تگی انجام نشد |

## ۲. تست‌های جدید نسخه ۳

| شناسه | فایل | تعداد | پوشش | نتیجه |
|---|---|---:|---|---|
| V3-T-UPD-01 | `app/test/v3_update_test.dart` | ۱۵ | قرارداد `UpdateInfo` (version_code، notes، platform، download_enabled)، `fromJson` fallback، `canOffer` (build بالاتر/مساوی/قدیمی، HTTPS، SHA، disabled، non-android، mandatory)، رد URL غیر HTTPS/disabled بدون HTTP، resume با Range (206)، سرور نادیده‌گیرنده Range (200) → restart تمیز، دانلود چندبخشی با آفست، حفظ `.part` در لغو/پاسخ ناقص، حذف فایل در SHA اشتباه، رد فایل غیر APK در نصب، `AzinScrollBehavior` | **PASS** |
| V3-T-UPD-02 | `app/test/v3_update_sheet_test.dart` | ۴ | شیت اختیاری/اجباری، نمایش نسخه/حجم/دکمه‌ها، قفل شیت اجباری (`PopScope`/غیرقابل‌بستن) | **PASS** |
| V3-T-UI-01 | `app/test/v3_shell_rtl_test.dart` | ۶ | سوایپ RTL دوطرفه در ۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰؛ هماهنگی `NavigationBar` با PageView؛ عدم وجود `StretchingOverscrollIndicator`؛ بازگشت محتوای لیست افقی RTL به داخل viewport پس از overscroll؛ `AzinScrollBehavior` | **PASS** |
| V3-T-SIZE-01 | `app/test/v3_size_wiring_test.dart` | 8 | `filterCatalogBySize` (تطبیق دقیق، مبهم بدون انتخاب خودکار، خارج از کاتالوگ → پیشنهاد سایز سفارشی، تأیید دستی برای تبدیل واحد/نزدیک اسمی) + UI فیلتر سایز کاتالوگ | **PASS** |
| V3-T-UPD-03 | `app/test/v3_update_large_test.dart` | ۱ | دانلود APK واقعی ۷۵٫۷ مگابایتی (دو قطعه 57,671,680 + 18,058,563 بایت) روی HTTPS محلی؛ لغو در ۵۰٪، حفظ `.part`، ادامه با `Range` و پاسخ ۲۰۶، دریافت قطعه دوم، تطبیق SHA-256 واقعی و `onVerifying` | **PASS** |
| V3-T-SIZE-02 | `app/test/v3_size_labels_test.dart` | ۸ | `buildInvoiceSizeLabel` (کاتالوگی ساده، سایز دستی با «سایز سفارشی — تأیید لازم» + معادل ریاضی و «معادل تجاری نیست»، مبهم بدون mm، غیرکاتالوگی)؛ تشخیص سایز در OCR متن نامطابق؛ پرچم سایز مبهم/سفارشی در AI JSON | **PASS** |
| V3-T-PHP-01 | `scripts/php-unit/run.php` بخش «Update manifest contract (V3 in-app update)» | ۱۳ | فیلدهای قرارداد V3، missing manifest، build مساوی/قدیمی‌تر، min_supported_build، non-android، parts HTTPS/HTTP، SHA نامعتبر، `download_enabled=false`، mandatory، admin summary | **PASS** |

تست‌های رگرسیون قبلی نیز همگی در اجرای کامل ۳۸۰ تستی PASS شدند (از جمله `parser_test`، `invoice_pdf_service_test`، `v2_screens_test`، `update_service_test`، تست‌های مالی/نسخه/گزارش).

## ۳. ساخت Release و بررسی APK/AAB

- Commit ساخت: `a2d5bb7` (کد) — اسناد/گزارش پس از ساخت در commit جدا اضافه شد.
- Flutter: 3.50.2 / Dart 3.14.2؛ JDK 17.0.21.1؛ AGP 9.3.1؛ Build Tools 36.0.0؛ targetSdk 36.
- امضا: keystore `C:\important_mohsen\.secrets\azin-release.jks`، alias `azin-proforma` (خارج از repo؛ هرگز commit/چاپ نشد).
- APK:
  - مسیر ساخت: `app/build/app/outputs/flutter-apk/app-release.apk`
  - مسیر تحویل: `C:\important_mohsen\deliverables\azin-proforma-3.0.0-arm64.apk`
  - حجم: **75,730,243 بایت** (۷۲٫۲ مگابایت)
  - SHA-256: `38d66c6d8d2416958e77dd2953378c47cc612f2223d38a5deffc6ebb6ee4416b`
  - `package`: `ir.mohsenfathiai.azin_proforma` • `versionCode=4` • `versionName=3.0.0` • `native-code: arm64-v8a`
  - `apksigner verify`: **Verifies** • v2 scheme true • Signer DN: `CN=Azin Proforma, OU=Azin New Pipe Iran, O=Azin New Pipe Iran, L=Tehran, ST=Tehran, C=IR`
  - گواهی SHA-256: `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` — **دقیقاً همان گواهی نسخه ۱** (docs/audits/security-audit.md) → امضا سازگار با نسخه نصب‌شده.
- AAB:
  - مسیر: `C:\important_mohsen\deliverables\azin-proforma-3.0.0-arm64.aab`
  - حجم: **59,990,165 بایت**
  - SHA-256: `ec2daf324a0278aed3e4b8f9f6d832c763ff5b224b8c8035f343e5c7dbdc2731`
- `SHA256SUMS-v3.txt` در کنار فایل‌ها ذخیره شد.
- نکته محیط بیلد: `~/.gradle/init.gradle` سراسری (Aliyun mirror) به build پلاگین Flutter اضافه می‌شد و خطای `FAIL_ON_PROJECT_REPOS` می‌داد؛ بیلد با `GRADLE_USER_HOME` موقت `_work/gradle-home-v3` و init script اصلاح‌شده (بدون mirror روی build پلاگین Flutter) انجام شد. هیچ تغییری در کد repo یا تنظیمات سراسری کاربر داده نشد.

## ۴. تست واقعی آپدیت و نصب — BLOCKED

سناریوی خواسته‌شده (نصب نسخه قبلی، اجرا، ارائه نسخه ۳ از سرور، دانلود/قطع/ادامه، SHA-256، نصب نسخه ۳، بررسی داده‌های قبلی و بررسی مجدد نسخه) و تست‌های تصویری/سوایپ روی Emulator **اجرا نشد**. شواهد بازبینی‌شده در همین نشست:

- `emulator -accel-check` → `Android Emulator hypervisor driver is not installed on this machine`.
- `adb devices` → هیچ دستگاهی متصل نیست.
- AVD `azin30` → `abi.type = x86_64`؛ system-images نصب‌شده فقط `android-30/default/x86_64` و `google_apis`؛ APK فقط `arm64-v8a` است.
- بوت TCG نرم‌افزاری در تلاش قبلی ~۳۷ دقیقه بدون بوت کامل بود (BLOCKER-004).

جایگزین لازم: گوشی arm64 Android 11+ متصل با USB/ADB، یا نصب درایور AEHD با دسترسی مدیر و system image arm64. تا آن زمان ادعای «آپدیت VERIFIED» یا «نصب روی دستگاه» نمی‌شود.

## ۴.۱ باگ واقعی کشف‌شده در Live E2E و رفع آن

در اجرای اول E2E (run `52018084907`) یک تست شکست خورد: `FAIL owner reads own custom size — status=404`.

- **علت:** در `Azin_Custom_Sizes::validate_custom_size_input()` فیلد placeholder `user_id => 0` برگردانده می‌شد و `create_custom_size()` با `array_merge( array( 'user_id' => $user_id ), $clean )` آن را با ۰ بازنویسی می‌کرد (در `array_merge` کلیدهای رشته‌ای بعدی مقدار قبلی را بازنویسی می‌کنند). در نتیجه همه رکوردهای سایز سفارشی با `user_id=0` ذخیره می‌شدند و صاحب رکورد نمی‌توانست آن را بخواند (۴۰۴).
- **رفع:** `create_custom_size()` اکنون `$clean['user_id'] = (int) $user_id;` را مستقیم می‌نویسد (commit `9818370`).
- **تست رگرسیون:** تست PHP «custom size insert stores owner user_id (not 0) and format count matches» اضافه شد (PHP 196/196).
- **تأیید:** اجرای مجدد Live E2E (run `52019271906`) — همه جاب‌ها از جمله `Live API + admin panel E2E` موفق شدند.

## ۴.۲ تطبیق اثر انگشت امضای APK نسخه ۱ و build فعلی

| فایل | SHA-256 فایل | apksigner | گواهی SHA-256 | DN |
|---|---|---|---|---|
| `azin-proforma-1.0.0-arm64.apk` (Release v1.0.0) | `d1348b43f1aff863039049755d8dfdf6fcd7bd4ca95a4cc71fe5b18e4e140d1b` | Verifies، v2=true | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` | `CN=Azin Proforma, OU=Azin New Pipe Iran, O=Azin New Pipe Iran, L=Tehran, ST=Tehran, C=IR` |
| `azin-proforma-3.0.0-arm64.apk` (build فعلی) | `38d66c6d8d2416958e77dd2953378c47cc612f2223d38a5deffc6ebb6ee4416b` | Verifies، v2=true | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` | همان |

نتیجه: گواهی امضا دقیقاً یکسان است؛ نصب نسخه ۳ روی نسخه ۱ از نظر Android Package Manager سازگار است.

## ۴.۳ بررسی آپدیت‌کننده APK قدیمی v1.0.0

- تست اجرای واقعی APK نسخه ۱ روی دستگاه arm64 انجام نشد (BLOCKED — B-004؛ AVD محلی x86_64 است و APK فقط arm64).
- تحلیل کد `v1.0.0` (`git show v1.0.0:app/lib/core/services/update_service.dart` و `update_sheet.dart`) و تست قرارداد سرور (PHP) انجام شد:
  - v1.0.0 فیلدهای قدیمی (`build_number`, `apk_url`, `apk_parts`, `size`, `sha256`, `mandatory`, `min_supported_build`) را می‌خواند؛ سرور V3 همه را حفظ کرده است (تست PHP PASS).
  - v1.0.0 دانلود دو قطعه‌ای و تطبیق SHA-256 را دارد؛ برای دانلود کامل با شبکه پایدار قابل استفاده است.
  - **ایرادهای کد v1.0.0 که سرور نمی‌تواند رفع کند:** بدون resume (حذف `.part` و بدون `Range`)، آپدیت اجباری قابل دور زدن (دکمه «فعلاً ادامه می‌دهم» + شیت قابل بستن)، بدون بررسی ZIP/APK قبل از نصب.
  - **توصیه صریح:** کاربران v1.0.0 باید **یک بار APK نسخه ۳ را دستی نصب کنند**. سرور می‌تواند آپدیت پیشنهاد دهد اما نمی‌تواند رفتار ناامن/غیرقابل‌اعتماد کد قدیمی را اصلاح کند.
  - endpoint زنده سایت هنوز manifest نسخه ۱.۰.۰ (build 2) را برمی‌گرداند؛ تا استقرار manifest نسخه ۳، v1.0.0 آپدیتی نمی‌بیند.

## ۴.۴ محتویات APK از نظر مدل‌های حجیم

- در APK هیچ وزن مدلی وجود ندارد: نه فایل `.litertlm`/`.gguf`/`.tflite`/`.task`/`.onnx` و نه `traineddata`.
- `assets/` فقط شامل لوگو، فونت‌های Vazirmatn، سه فایل JSON کاتالوگ (حداکثر ~۲۶۲KB) و `tessdata_config.json` است.
- فایل‌های بزرگ APK: `libLiteRtLm.so` (۲۵٫۶MB، کتابخانه اجرای مدل محلی Gemma؛ مدل ۲٫۴۸GB جداگانه دانلود می‌شود)، `libapp.so` و `libflutter.so`، `libtesseract.so` (۵MB) و `libleptonica.so` (۲٫۹MB) و classes.dex.
- بنابراین «مدل حجیم» داخل APK نیست؛ حجم ۷۵٫۷MB ناشی از runtimeها و کتابخانه‌هاست و مسیر دانلود دو قطعه‌ای با همین حجم تست شد.

## ۵. موارد NOT TESTED / BLOCKED

- ارتقای واقعی v1→v3 و نصب APK روی دستگاه/Emulator — **BLOCKED**.
- اسکرین‌شات واقعی Emulator در ۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰ — **BLOCKED** (اسکرین‌شات‌های رندر ویجت Flutter با همان اندازه‌ها در `docs/screenshots/` به‌روز شدند).
- استقرار زنده بک‌اند V3، آپلود manifest/APK روی سایت، GitHub Release — **انجام نشد** (نیازمند تأیید مالک؛ B-003).
- Live E2E روی WordPress زنده برای V3 — **NOT TESTED** (نیازمند استقرار زنده).
- Release workflow برای `9818370` با `dry_run=true` اجرا نشد؛ dry-run موفق روی `89d7c6f` (فقط تفاوت: رفع باگ PHP و اسناد) و CI run `52019271845` روی `9818370` ساخت APK/AAB امضاشده را با موفقیت انجام داد.
- تست واقعی «ارتقای از نسخه قبلی» روی GitHub Actions emulator انجام **نشد**: جاب `App E2E on Android emulator (x86_64)` در Live E2E موفق است اما نسخه debug/x86_64 را با سرور محلی تست می‌کند، نه ارتقای APK امضاشده arm64 نسخه ۱/۲ به نسخه ۳ از manifest.
- OCR دست‌نویس/بنچمارک ≥۱۰۰ نمونه — **NOT TESTED** (خارج از محدوده این تغییر).
- Excel/CSV قیمت با موتور سایز — اکنون در PHP خالص پیاده و واحد‌تست شده است (بخش ۷)؛ E2E زندهٔ وردپرس/رندر پنل/دانلود admin-post هنوز **NOT TESTED** است.

## ۶. ثبت نهایی Commit `617ac2e` (تست‌های ۷۵٫۷ مگابایت و سازگاری v1)

- Commit: `617ac2e1e22a84abe3a3c959dfab66a701301a70` — شامل `v3_update_large_test.dart`، ۲ تست جدید PHP و اسناد به‌روزرسانی‌شده.
- GitHub Actions روی همین Commit:
  - CI `52023393801`: **SUCCESS** — Flutter analyze + tests (۳۸۱ تست شامل تست ۷۵٫۷MB)، Backend lint، ساخت APK/AAB امضاشده.
  - Security `52023393875`: **SUCCESS**.
  - Live E2E `52023393877`: **SUCCESS** — Live API + admin panel E2E، DB upgrade 1.1.0→2.3.0 + backup/restore، privacy nginx/apache، App E2E روی emulator x86_64.
- بازسازی محلی APK Release از همین Commit: SHA-256 `38d66c6d8d2416958e77dd2953378c47cc612f2223d38a5deffc6ebb6ee4416b` (بایت‌به‌بایت یکسان با ساخت قبلی؛ کد اپ تغییری نداشت).
- فایل تحویل: `C:\important_mohsen\deliverables\azin-proforma-3.0.0-arm64.apk` — 75,730,243 بایت.

## ۷. به‌روزرسانی T2.3d / V3-15 — موتور سایز PHP برای ورود/خروجی CSV/XLSX (۲۰۲۶-۱۲-۲۸)

این بخش اجرای واقعی همین نشست است و اعداد بالای گزارش (PASS 198 در ۲۰۲۶-۱۲-۲۶) را بازنویسی نمی‌کند.

- **دستور:** `D:\myproject\wpcc\tools\php83\php.exe -d extension_dir=D:\myproject\wpcc\tools\php83\ext -d extension=zip scripts/php-unit/run.php`
- **نتیجه:** **PASS: 335 / FAIL: 0** (PHP 8.3.14؛ baseline پیش از تغییر ۱۹۸/۱۹۸؛ ۱۳۷ assertion جدید). تنها warning خروجی `Azin_Test_WPDB::$insert_id` در stub تست است که پیش از این تغییر هم وجود داشت.
- **php -l:** بدون خطا روی `class-azin-size.php`، `class-azin-price-versions.php`، `azin-proforma-api.php` (و `class-azin-admin.php` پس از بازگردانی یک‌خطی که به lead سپرده شد — بخش «باقی‌مانده»).
- **پوشش واقعی تست‌ها:**
  - هم‌خوانی مرجع: کپی `data/size_reference.json` با SHA-256 برابر `docs/catalog/size_reference.json`؛ پارسر PHP برای **۹۸۷/۹۸۷** ردیف، `normalized_key/kind/measurement_type/confidence/confidence_label/status/flags/parts/range_to_parts` را بازتولید می‌کند (۰ عدم‌تطابق).
  - تحلیل خودی همهٔ ردیف‌های رسمی با brand/category/variant خودشان: **۸۴۶ `matched` + ۱۴۰ `matched_needs_review` + ۱ `ambiguous` (`4*110`)**؛ **۹۸۶** ردیف به همان واریانت مرجع `auto_mapped` می‌شوند؛ هیچ ردیف رسمی به‌اشتباه `out_of_catalog`/`needs_confirmation`/`non_dimensional`/`unparsed` نمی‌شود.
  - گرامر: mm، اینچ/کسر/عدد مختلط، cm، ارقام و واژه‌های فارسی، محدوده، ترکیبی هیبرید، M10/branch/مدل/متن، DN25 و NPS 1.
  - قواعد «بدون معادل‌سازی کاذب»: `exact_raw`/`exact_normalized` تنها حالت `auto_mapped=true`؛ `unit_conversion`، `near_nominal` و `range_cover` همیشه `needs_confirmation=true`/`auto_mapped=false`؛ ابهام (`4*110`, `2/5` بدون برند, `20` بدون برند) و خارج از کاتالوگ (`77 mm`, `99 mm`, `DN25`, `3"`) هرگز `match` نمی‌گیرند؛ qualifier/orientation/order سخت‌گیرانه؛ `equivalence_claim="none"` و `dn/nps/od="unknown"` برای همهٔ ردیف‌های مرجع.
  - یکپارچگی ورود: `rows[].size_info` و `first_rows[].size_info`، `size_review`، `summary.size_*`، هشدارهای `size_*` (بدون بلاک‌کردن import)، حفظ `size` خام و شکل قدیمی `catalog`؛ سازگاری import قدیمی.
  - parity CSV↔XLSX: `size_info` یکسان per variant، catalog یکسان، export بایت‌به‌بایت یکسان.
  - خروجی CSV: ۳۲ ستون، long format، `*` برای قیمت خالی، محافظ تزریق فرمول، ورود مجدد بدون خطا/`unknown_column` با catalog یکسان، بازتولید metadata برای payload قدیمی بدون `size_info`، شناسایی DN25/NPS 1، پرچم `out_of_catalog`/`unit_conversion`/`near_nominal`.
- **تست‌نشده / باز:** E2E زندهٔ وردپرس (رندر پنل مدیریت، admin-post/nonce/هدرهای دانلود، `create_payload` با `$wpdb` واقعی، ارسال payload > چند مگابایت)، XLSX واقعی Excel (فقط XLSX مصنوعی harness)، Playwright. هوک `admin_post_azin_price_version_csv` در `Azin_Admin::init()` توسط lead اضافه شد (در `class-azin-admin.php` موجود است)، اما مسیر واقعی دانلود در وردپرس تست نشده است.
- **کارایی اندازه‌گیری‌شده (harness، PHP 8.3.14):** ورود ۱۰۰۰ ردیف با ۲ ستون قیمت → plan ‏~۰٫۶۸s، payload ‏۱٫۷۲MB؛ ۵۰۰۰ ردیف → plan ‏~۳٫۱۲s، payload ‏۸٫۴۲MB، اوج حافظهٔ PHP ‏~۷۲MB (با `memory_limit=128M` در harness کامل شد؛ سربار وردپرس/پنل جداگانه است). سقف ۵۰۰۰ ردیف تغییر نکرد.
- **بدون migration:** payload نسخه‌ها JSON است؛ DB `2.3.0` و نسخهٔ افزونه `2.0.0` تغییر نکردند. ردیف V3-15 ماتریس با همین صراحت (`VERIFIED (تست PHP؛ E2E زنده تست نشده)`) به‌روزرسانی شد.

## ۸. گزارش نهایی نسخه ۳ — ۲۰۲۶-۱۲-۲۸ (Commit `578e486` + اصلاحات اسکریپت E2E تا `abeed84`)

> این بخش وضعیت نهایی و قابل‌راستی‌آزمایی V3 را ثبت می‌کند. اعداد بخش‌های ۱ تا ۶ (۳۸۱ تست Flutter، ۱۹۸ تست PHP، BLOCKED بودن امولاتور) مربوط به اجرای پایهٔ ۲۰۲۶-۱۲-۲۶ هستند و با این بخش جایگزین می‌شوند.

### ۸.۱ تست‌های محلی

| رده | دستور | نتیجهٔ واقعی |
|---|---|---|
| Flutter tests | `flutter test --no-pub` (cwd `app/`, Flutter 3.50.2 / Dart 3.14.2) | **۴۵۳/۴۵۳ PASS** — log: `_helpers/flutter_full_test.log` (خارج از مخزن)؛ شامل ۲۲ تست `v3_shell_rtl_test`، ۲۴ تست `v3_rtl_surfaces_test`، ۴ تست `v3_swipe_visual_test` (۱۶ PNG)، ۶ تست `v3_ai_remote_test`، تست‌های آپدیت/حجم ۷۵٫۷MB و تست‌های رگرسیون |
| Flutter analyze | `flutter analyze --no-fatal-infos --no-fatal-warnings` | **exit 0**، ۰ error، ۱۴۳ issue (info/warning)؛ توسط ui-auditor اجرا شد |
| Flutter format | `dart format --output=none --set-exit-if-changed lib test` | **exit 0** — ۰ تغییر |
| PHP tests | `php -d extension_dir=... -d extension=zip scripts/php-unit/run.php` | **PASS 349 / FAIL 0** — شامل ۱۴ تست جدید AI/OpenCode و ۱۳۷ assertion موتور سایز (بخش ۷: ۳۳۵ تست) |
| PHP lint | `php -l` همهٔ فایل‌های افزونه | **۰ خطا** |
| Secret scan | `node scripts/security/secret-scan.mjs --no-history` | **CRITICAL=0 HIGH=0 MEDIUM=11** |
| بنچمارک بینایی | `node scripts/ocr-lab/v3_vision_benchmark.mjs ...` | ۶ فراخوانی تصویری + ۱ probe؛ همه HTTP 200/JSON معتبر؛ DeepSeek 94.7٪، GLM-5.4 83.1٪، GLM-5.3-Flash 65.2٪ — [`V3_VISION_BENCHMARK.md`](../ocr/V3_VISION_BENCHMARK.md) |
| تست زندهٔ AI | `POST https://mohsenfathiai.ir/wp-json/azin/v1/ai/extract` با توکن واقعی | HTTP 200، provider=`opencode_go`، model=`deepseek-v4.1-flash`، latency_ms=4684 (کل ۶٫۳s)، brand/invoice/date/currency/items/totals استخراج شد؛ همهٔ ردیف‌ها در حالت فقط‌تصویر `needs_review=true` |
| استقرار زنده | `node scripts/deploy-backend.mjs` + WPCC | `install 201`, `activate 200`, plugin=2.0.0, health 200؛ DB از 1.2.0 به **2.3.0** مهاجرت کرد؛ ۳ کاربر و ۵ OTP حفظ شدند؛ بکاپ DB: `database-20261228-110548-WIpUnp.sql` |

### ۸.۲ GitHub Actions

| Workflow | Run | Commit | نتیجه |
|---|---|---|---|
| CI | [52299296423](https://github.com/nevermore021/ettehad-proforma/actions/runs/52299296423) | `578e486` | **SUCCESS** — Backend lint، Flutter 453 تست، analyze، ساخت APK/AAB امضاشده |
| Security | [52299296477](https://github.com/nevermore021/ettehad-proforma/actions/runs/52299296477) | `578e486` | **SUCCESS** |
| Live E2E | [52299296424](https://github.com/nevermore021/ettehad-proforma/actions/runs/52299296424) | `578e486` | **SUCCESS** — Live API/panel، DB upgrade 1.1.0→2.3.0 + backup/restore، Report privacy (apache/nginx)، App E2E emulator x86_64 |
| **V3 Upgrade E2E** | [52307344202](https://github.com/nevermore021/ettehad-proforma/actions/runs/52307344202) | `abeed84` (کد اپ/بک‌اند `578e486`) | **SUCCESS** — Shell PASS=7/FAIL=0؛ UI PASS=24/FAIL=0/SKIP=0/WARN=1 (WARN فقط hex گواهی در dumpsys) |
| CI / Security / Live E2E روی `abeed84` | `52307340391` / `52307340272` / `52307340384` | `abeed84` | هر سه **SUCCESS** |
| CI / Security / Live E2E روی `dd9616f` | `52311417403` / `52311417618` / `52311417366` | `dd9616f` | هر سه **SUCCESS** |
| **Release** | [52311429349](https://github.com/nevermore021/ettehad-proforma/actions/runs/52311429349) | `dd9616f` (tag `v3.0.0`) | **SUCCESS** — build/sign/test + انتشار GitHub Release و سایت + تأیید دانلود قطعات |

### ۸.۳ تست واقعی آپدیت (v1.0.0 → V3.0.0)

- APKهای **release-signed** با همان keystore نسخهٔ ۱: v1.0.0+2 از tag `v1.0.0` (commit `b663007d...`) و V3.0.0+4 از HEAD؛ برای امولاتور x86_64 فقط ABI تستی و API لوپ‌بک تغییر کرد. `apksigner` گواهی هر دو را یکسان و v2 معتبر تأیید کرد (`apks/` در شواهد).
- دنبالهٔ موفق: نصب v1 → ورود OTP واقعی → بنر و شیت آپدیت v1 → دانلود قطعه از **HTTPS عمومی** (cloudflared → WP محلی) → تأیید SHA-256 توسط v1 → Package Installer واقعی (تپ `install` و `done`) → `versionName=3.0.0`, `versionCode=4` → حفظ دایرکتوری/فایل‌ها/نشست → V3 بدون OTP وارد شد → شیت V3: «شما از آخرین نسخه استفاده می‌کنید» و «نسخهٔ فعلی ۳.۰.۰ (ساخت ۴)» → دیگر پیشنهاد آپدیت نداد.
- لاگ وردپرس: `app/update?version_code=2` (v1)، `app/update?version_code=4` (V3)، `/auth/me` ۲۰۰ (۲ بار)، دانلود قطعه با UA `AzinProformaUpdater/1.0` — همه ثبت شدند.
- شواهد ماندگار: [`evidence/v3-upgrade-e2e-20261228/README.md`](evidence/v3-upgrade-e2e-20261228/README.md) + ۱۰ اسکرین‌شات کلیدی + `report.md`/`ui-results.json`/`shell-results.tsv`؛ artifact کامل `v3-upgrade-e2e-evidence` (۲۹MB) در GitHub Actions و کپی محلی `D:\myproject\azin-deliverables\v3-upgrade-e2e-evidence-52307344202.zip`.
- **APK نهایی production (arm64):** ساختهٔ Release workflow `52311429349` از tag `v3.0.0` (commit `dd9616f`، کد اپ `578e486`) — **75,730,155 بایت**، SHA-256 **`f800e27ab4505f091fe233504a7b3b8f19dacb4b8ad57314805e940a0eea8a75`**، `apksigner`: **Verifies**، v2=true، گواهی `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` (همان v1)، package `ir.mohsenfathiai.azin_proforma`, versionCode 4, versionName 3.0.0, ABI arm64-v8a. AAB: 60,041,255 بایت، SHA-256 `5c3dd72d6b4d6e0560b35b3dde87d8075f58130d07ccd54746ed431929496739`.
- **انتشار زنده:** GitHub Release `v3.0.0` با APK/AAB/SHA256SUMS/update.json؛ `update.json` زنده با ۲ قطعه و SHA `f800e27a…`؛ بازسازی قطعات سایت = 75,730,155 بایت با همان SHA؛ `version_code=2` → optional، `version_code=4` → none، `version_code=1` → mandatory. صفحهٔ دانلود سایت به نسخهٔ ۳٫۰٫۰ به‌روز شد. API live: `POST /ai/extract` با DeepSeek V4.1 Flash در ۶٫۳ ثانیه پاسخ ۲۰۰ داد؛ DB زنده 2.3.0 و داده‌های قبلی حفظ شدند.

### ۸.۴ موارد باقی‌ماندهٔ صریح

- **NOT TESTED:** نصب APK نهایی arm64 روی گوشی واقعی arm64/Play؛ تست قطع/ادامهٔ دانلود درون v1 (کد v1 resume ندارد)؛ XLSX واقعی Excel و رندر/دانلود admin-post پنل در وردپرس زنده؛ OCR/مدل محلی Gemma روی دستگاه؛ عکس‌های واقعی گوشی برای بنچمارک مدل.
- **PARTIAL:** آزمایشگاه OCR (بارگذاری نمونه/اجرای خودکار مدل/CER-WER خودکار/مقایسهٔ تجمعی نسخه‌ها پیاده نشده)؛ امضای رمزنگاری‌شدهٔ manifest؛ pin کردن اکشن‌های CI؛ پشتیبانی چند ABI.
- **ریسک:** OpenCode Go سرویس کدنویسی است؛ استفادهٔ تجاری/منطقه/حفظ داده باید توسط مالک بررسی شود. DeepSeek در یک قیمت از دو تصویر خطا داشت؛ تأیید دستی الزامی است.
