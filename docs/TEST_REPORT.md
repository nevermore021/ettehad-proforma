# گزارش تست — پیش‌فاکتور آذین

تاریخ اجرا: ۲۴ دسامبر ۲۰۲۶ (۱۴۰۵/۱۰/۰۳) — همه زمان‌ها Asia/Tehran.

این گزارش فقط نتایج **اجرا‌شده** را ثبت می‌کند. موارد اجرانشده در انتهای سند با صراحت آمده‌اند.

## به‌روزرسانی V4٫۰٫۰ (۲۹ دسامبر ۲۰۲۶ / شاخهٔ `feature/v4-scan-reconstruction` — Release Candidate، هنوز منتشر/مستقر نشده)

این بخش نتایج واقعی بازسازی V4 را ثبت می‌کند. پروداکشن و نسخهٔ منتشرشدهٔ ۳٫۰٫۰
تغییر نکردند. مستندات تفصیلی:
[`reconstruction/ARCHITECTURE_V4.md`](reconstruction/ARCHITECTURE_V4.md)،
[`reconstruction/GATEWAY_IMPLEMENTATION.md`](reconstruction/GATEWAY_IMPLEMENTATION.md)،
[`reconstruction/LIVE_PROBE_REPORT.md`](reconstruction/LIVE_PROBE_REPORT.md)،
[`reconstruction/PDF_50_SCENARIOS.md`](reconstruction/PDF_50_SCENARIOS.md)،
[`reconstruction/DATASET_AND_SAMPLES_AUDIT.md`](reconstruction/DATASET_AND_SAMPLES_AUDIT.md).

| مجموعه | تعداد | نتیجه | نحوهٔ اجرا / مدرک |
|---|---:|---|---|
| PHP unit suite (شامل ۶۲ assert جدید V4) | ۴۴۷ | **۴۴۷ PASS / ۰ FAIL** | PHP 8.3، `scripts/php-unit/run.php`، پس از نهایی‌شدن نسخهٔ افزونه ۲٫۱٫۰؛ `reconstruction/evidence/local_php_unit_run.log` |
| Flutter full suite در CI | ۶۹۵ | **۶۹۵/۶۹۵ PASS** | GitHub Actions CI run `52480482742` روی commit `034a3f0`؛ گزارش `flutter test`: `+695: All tests passed!`؛ analyze: ۲۱۵ info/warning، ۰ error |
| Local — scan core/parser/history/PDF import | ۹۳ | **۹۳/۹۳ PASS** | `flutter test --concurrency=2 test/v4_parser_fields_test.dart test/v4_history_test.dart test/v4_scan_core_test.dart test/v4_pdf_import_test.dart`؛ `evidence/local_v4_core_tests.log` |
| Local — scan/review/history UI | ۳۸ | **۳۸/۳۸ PASS** | `test/v4_scan_ui_test.dart test/v4_history_ui_test.dart`؛ شامل گیت تأیید صدور، ویرایش ردیف، bbox، rescan/compare، تاریخچه و RTL؛ `evidence/local_v4_ui_tests.log` |
| Local — PDF generation scenarios | ۶۴ | **۶۴/۶۴ PASS** | ۵۳ سناریوی PDF + ۱۱ تست کمکی/قطعیت/ذخیره/گارد opt-in؛ `evidence/local_v4_pdf_tests.log` |
| PHP lint / Backend lint CI | همهٔ فایل‌ها | **PASS** | job `Backend lint` در CI run `52480482742` |
| Benchmark واقعی OpenCode Go | ۱۰ مدل vision تلاش، ۷ امتیاز | نتایج کامل ثبت شد؛ ۳ خطای provider | `docs/ocr/evidence/v4-benchmark/REPORT.md` و `docs/ocr/V4_MODEL_COMPARISON.md` (تصاویر مصنوعی، prompt بنچمارک) |
| Live probe واقعی با prompt/schema تولیدی | ۵ اجرا / ۹ تلاش upstream (۷×HTTP 200، ۲×HTTP 400 پیش از رفع باگ) | DeepSeek 4/4 ردیف درست در دو سند؛ Gemini مستقیم ۴۲/۴۲ فیلد در سند تمیز؛ verifier اختلاف‌ها را پرچم کرد | `reconstruction/LIVE_PROBE_REPORT.md` و `docs/ocr/evidence/v4-live-gateway/` (کلید/نشست در فایل‌ها نیست) |
| Emulator V4 scan E2E | در انتظار تکمیل workflow | mock upstream برای پاسخ مدل؛ gateway/DB/UI واقعی | `reconstruction/EMULATOR_SCAN_E2E.md` و artifact `v4-scan-e2e-evidence` (نتیجهٔ اجرا پس از تکمیل ثبت می‌شود) |
| Release dry-run امضاشده | در انتظار تکمیل workflow | APK/AAB + گواهی + SHA-256؛ **هیچ انتشار/تگ/سایت** | workflow run `52480372464` (نتیجه و هش‌ها در `RELEASE_APPROVAL_V4.md`) |
| ۱۰۰۰ نمونه دست‌نویس واقعی | ۰ از ۱۰۰۰ | **BLOCKED** | نمونهٔ مالک/ZIP یافت نشد؛ `reconstruction/HANDWRITTEN_1000_REPORT.md` |
| ۲۰۰ تصویر واقعی با شرایط نوری مختلف | ۰ | **اجرا نشد** | فقط تصاویر مصنوعی/تخریبی آزمایش شدند |
| ۱۰۰ PDF چندصفحه‌ای واقعی ورودی | ۰ نمونهٔ واقعی | **اجرا نشد** | PDFهای تولیدی/آزمایشی و ورودی‌های ساختگی تست شدند |
| دستگاه واقعی arm64 / تست نفوذ مستقل جدید | ۰ | **اجرا نشد** | امولاتور CI و تحلیل/تست‌های ماشینی جای آن را نمی‌گیرند |

**موارد شکست‌خوردهٔ واقعی که در مسیر رفع شدند (پنهان نمی‌شوند):**
- ممیزی V3: ۷ باگ Flutter (شامل ذخیرهٔ دوبارهٔ آفلاین High)، باگ‌های backend/updater، و ۲ شکاف باز (F-08 گزارش ورود، F-09 صف آفلاین ردشده) — `docs/final-audit/workstreams/`.
- Live probe: Gemini verifier با HTTP 400 مواجه شد (payload نامتناسب: `temperature`/`thinking`)؛ model-aware payload اصلاح شد و Gemini direct/verifier با HTTP 200 تأیید شد. همچنین دو خطای header توسط DeepSeek (شمارهٔ فاکتور/تلفن) در ابتدا پرچم نمی‌شد؛ مقایسهٔ فیلدهای هویتی و RTL invoice-number اضافه شد.
- PDF: کرش یادداشت چندخطی و آدرس چندخطی خریدار (High)، برچسب ارز IRR و دقت برچسب مالیات (Low) کشف و اصلاح شد. ۱۲ شکست اولیهٔ تست PDF ناشی از ترتیب استخراج RTL/LTR و فرض‌های تست بود؛ با رندر واقعی PDF بررسی و تست‌ها تصحیح شدند؛ محدودیت bidi عبارات ترکیبی خاص ثبت شد.
- تست‌های نسخهٔ ممیزی که `۳.۰.۰` را hardcode می‌کردند پس از ارتقای نسخه به ۴٫۰٫۰ در CI شکستند؛ به `kAppVersion` وابسته شدند و CI نهایی سبز شد.

**Blockers و محدودیت‌های اصلی:** ۱۰۰۰ نمونه دست‌نویس واقعی (BLOCKED)، نبود
نمونه‌های واقعی برای ۲۰۰ عکس/۱۰۰ PDF، عدم استقرار backend 2.1.0 روی staging/production
و تأیید مالک هنوز گرفته نشده، امضای manifest آپدیت و PDF عمومی از ریسک‌های باز
ممیزی هستند. فهرست کامل: `reconstruction/REMAINING_ERRORS_AND_BLOCKERS.md`.

بخش‌های تاریخی زیر مربوط به نسخه‌های ۱٫۰٫۰/۲٫۰٫۰ هستند و برای V4 بازنویسی
نشده‌اند؛ اعداد V4 در جدول بالا و مستندات reconstruction ملاک است.

---

## ۱. خلاصه اجرا

| مجموعه | تعداد | نتیجه | نحوه اجرا |
|---|---:|---|---|
| Backend API زنده (`scripts/backend-test.mjs`) | ۹۶ | **۹۶/۹۶ PASS** | روی `https://mohsenfathiai.ir` واقعی، با کاربر موقت و پاک‌سازی کامل |
| پنل مدیریت وردپرس (`_work/backend/admin-ui-test.mjs`) | ۱۶ | **۱۶/۱۶ PASS** | ورود موقت مدیر، بررسی HTML/اکشن‌ها/DB، سپس حذف کاربر |
| تست‌های Flutter (`app/test`) | ۱۲۹ | **۱۲۹/۱۲۹ PASS** | `flutter test` روی Windows host (بدون گوشی) |
| ارزیابی OCR مصنوعی (Tesseract.js WASM + tessdata_best) | ۸ اجرا + جدول دسته‌ای | نتایج در `docs/MODELS.md` | Node/WASM، نه موتور بومی اندروید |
| تست دستگاه واقعی / Instrumentation | ۰ | **اجرا نشده** | گوشی/امولاتور در دسترس نبود |

جمع تست‌های خودکار پاس‌شده: **۲۴۱** (۹۶ API + ۱۶ پنل + ۱۲۹ Flutter). «سناریو» در این گزارش به مورد تست مستقل گفته شده، نه تعداد assertion.

## ۲. Backend زنده — ۹۶/۹۶

پلاگین `azin-proforma-api` نسخه `1.1.0`، DB نسخه `1.1.0`، روی WordPress 7.2 / PHP 8.1.34. پس از تست‌ها: `users=2` (کاربران اصلی)، `invoices=0`, `otp=0`, `leads=0`, `notifications=0`, `ocr=0`؛ کاربران و فایل‌های موقت پاک شدند.

پوشش:

- **احراز هویت OTP**: درخواست کد (هرگز کد را برنمی‌گرداند، `expires_in=600`, `admin_relay`)، کد اشتباه ۴۰۱، پنج تلاش اشتباه ← ۴۱۰، ارسال دوباره کد قبلی را باطل می‌کند، تأیید کد تازه ۲۰۰ و صدور توکن، کاربر بازگشتی همان `id` را می‌گیرد، درخواست چهارم ← ۴۲۹ + `Retry-After`، خروج فقط توکن فعلی را باطل می‌کند، `/auth/register` و `/auth/login` قدیمی ← ۴۱۰، `/auth/me` ۲۰۰، توکن غایب/خراب ← ۴۰۱ با پیام درست (نه خطای WPCC). (۱۸+ مورد)
- **کاتالوگ و برندها**: `/brands` سه برند با شکل تودرتوی `catalog` و شمارنده‌های واقعی ۱۶۷/۲۶۹/۵۵۱؛ `/catalog` پیش‌فرض و `?brand=iran-ettehad`، `?brand=azin`، `?brand=newpipe` با `brand_id` تزریق‌شده و شمارنده‌های منطبق؛ برند ناشناس ← ۴۰۴ `azin_brand_not_found`؛ `/app/config.catalog` خلاصه ایران اتصال شد؛ `remote_ai.enabled=false` و هیچ کلیدی لو نرفت.
- **فاکتورها**: ساخت ۲۰۱ با جمع‌های محاسبه‌شده سروری (subtotal ۱٬۷۹۰٬۰۰۰؛ تخفیف ۱۰٪=۱۷۹٬۰۰۰؛ حمل ۳۰٬۰۰۰؛ مالیات ۹٪=۱۴۷٬۶۹۰؛ کل ۱٬۷۸۸٬۶۹۰)، ۱۱ حالت ورودی نامعتبر ← ۴۰۰، لیست/صفحه‌بندی/فیلتر وضعیت، GET/PUT/PATCH/DELETE، جداسازی مالکیت (دسترسی کاربر دیگر ← ۴۰۴)، آپلود PDF ۲۰۰ + دریافت فایل، PDF جعلی/غایب ← ۴۰۰، حذف PDF هنگام حذف فاکتور. فیلدهای افزایشی `brand_id`, `brand_name`, `price_list_version` و Snapshot اقلام (`catalog_id`, `brand_id`, `brand_name`, `needs_review`, `note`) و `meta` ذخیره و بازگردانده شدند؛ PATCH فیلدهای ارسال‌نشده را حفظ کرد.
- **درخواست‌های مشاوره (لیدها)**: مهمان ۲۰۱ (`user_id=NULL`)، کاربر واردشده ۲۰۱ (`user_id` ثبت)، `consent:false` به‌صورت ۰ ذخیره؛ ورودی نامعتبر ۴۰۰؛ درخواست چهارم در ۱۰ دقیقه ← ۴۲۹ + `Retry-After`؛ حذف فقط با ادمین (کاربر عادی/مهمان ۴۰۳).
- **اعلان‌ها**: GET ۲۰۰ (اختصاصی + سراسری، ۳۰ تای آخر، شمارش خوانده‌نشده)؛ POST خواندن ۲۰۰ (وضعیت برای کاربر۲ جدا)؛ شناسه ناشناس ۴۰۴؛ ساخت/حذف با ادمین.
- **OCR Jobs**: POST ۲۰۱، برش excerpt به ۶۰۰ کاراکتر، ذخیره confidence/duration/items/error، ۵ اعتبارسنجی ۴۰۰، بدون توکن ۴۰۱، حذف ادمین.
- **AI**: `/ai/extract` بدون کلید ← ۵۰۳ `azin_ai_not_configured` با پیام دقیق و بدون افشای کلید.
- **به‌روزرسانی**: `/app/update` بدون مانیفست ← ۲۰۰ `{update_available:false,...}`؛ مسیر وجود مانیفست پس از انتشار روی سرور تست شد (بخش ۵).
- **امنیت/دسترسی**: rate limit روی OTP و لیدها؛ توکن مشتری روی مسیرهای WPCC به‌عنوان کلید WPCC تفسیر نمی‌شود؛ نقش `azin_customer` فقط `read`؛ حذف کاربر با WPCC به‌خاطر بارگذاری `wp-admin/includes/user.php` کار می‌کند؛ هیچ fatal/notice در پاسخ‌های `azin/v1` دیده نشد.

## ۳. پنل مدیریت — ۱۶/۱۶

در نسخه ۱٫۱٫۰: صفحه ۲۰۰ با همه بخش‌ها (OTP، برندها ۱۶۷/۲۶۹/۵۵۱، لیدها، اعلان‌ها، OCR، تنظیمات AI، وضعیت)؛ جست‌وجو و به‌روزرسانی لید از طریق `admin-post.php` (۳۰۲ + تغییر DB)؛ خروجی CSV با BOM و ۱۳ ستون؛ ساخت اعلان سراسری؛ دکمه «کپی شد / اطلاع دادم» برای OTP و سپس تأیید موفق؛ بدون fatal. کاربر مدیر موقت پس از تست حذف شد.

## ۴. اپ Flutter — ۱۲۹/۱۲۹

فایل‌ها: `app/test/finance_test.dart` (۲۶)، `catalog_test.dart` (۳۱)، `parser_test.dart` (۳۳)، `model_manager_test.dart` (۱۵)، `update_service_test.dart` (۲۳)، `widget_test.dart` (۱). خروجی: `All tests passed! (129)`.

پوشش:

- **مالی (۲۶)**: جمع خطوط، تخفیف مبلغی/درصدی، سقف ۱۰۰٪، منفی/خارج از بازه، گرد کردن نیم‌به‌بالا مطابق `round()` سرور، حمل، مالیات ۹٪/۹٫۵٪/۱۰٪/۱۵۰٪/منفی/NaN، مبلغ بزرگ، سبد خالی، ترتیب اقلام، عدم تخفیف روی حمل. فرمول اپ با تست سروری بالا هم‌خوان است.
- **کاتالوگ (۳۱)**: بارگذاری سه کاتالوگ واقعی، شمارش‌ها (۱۶۷/۱۱، ۲۶۹/۵۵، ۵۵۱/۱۳۵)، ۳۴۳/۲۶۷/۵۵۱ سلول قیمت، یکتایی شناسه‌ها، مثبت بودن قیمت‌ها، ساختار ستون‌ها، ردیف‌های بازه‌ای، جست‌وجوی فارسی/انگلیسی/سایز، فیلتر و مرتب‌سازی، Snapshot و واحدها (متر/عدد) و مصونیت Snapshot از تغییرات بعدی.
- **پارسر و AI (۳۳)**: تطبیق زانویی/سردنده/کپ با ردیف واقعی، متن خالی/بی‌معنی، تشخیص برند، استخراج خریدار/تلفن/شماره/تاریخ، ردیف دارای قیمت، کالای ناشناس با قیمت (با پرچم بازبینی)، کالای کاتالوگی بدون قیمت OCR (قیمت پیشنهادی + پرچم)، ارقام فارسی با جداکننده، فاکتور با مبالغ ناخوانا ← `needsAi`، تخفیف/حمل/مالیات، قوانین JSON هوش مصنوعی، نگاشت خروجی AI، قیمت جامانده ← قیمت کاتالوگ + پرچم، اختلاف قیمت AI با کاتالوگ ← هشدار، جمع ناسازگار، تلفن نامعتبر، پرچم `needs_review`، افت اطمینان، ساخت Draft با Snapshot.
- **مدیریت مدل (۱۵)**: همگام‌سازی متادیتا، آمادگی OCR، دانلود با SHA-256، ادامه دانلود با HTTP Range از `.part`، فایل بزرگ‌تر از حجم اعلامی، SHA نامطابق (حذف فایل + خطا)، حجم ناقص، HTTP 404، نشانگر تأیید مدل AI و تشخیص در اجرای بعدی، AI بدون نشانگر = نصب‌نشده، حذف کامل، آینه دلخواه، fallback خودکار، پیکربندی خالی.
- **به‌روزرسانی (۲۳)**: `isNewer`/`isForced`، مانیفست جدید/همسان/قدیمی/null، پرچم اجباری و `min_supported_build`، پارامترهای query، دانلود مستقیم و چندتکه‌ای، نبود SHA/URL، خطای ۵۰۰، عدم تطابق حجم، SHA نامطابق، نصب فایل غایب/موجود/خطای مجوز، وضعیت `UpdateController` و چرخه check → dismiss → download/verify → install.
- **فرمت‌دهنده (۱)**: ارقام فارسی، جداکننده تومان و نرمال‌سازی موبایل.

> `flutter test` روی Windows host اجرا شد. برای این کار وابستگی PDF از `pdfrx` (که hook بومی pdfium می‌خواست) به `printing` + `syncfusion_flutter_pdf` تغییر کرد. بنابراین «تست PDF viewer روی دستگاه» بخشی از ۱۲۹ تست نیست.

## ۵. تست‌های همگام‌سازی/انتشار (تکمیلی)

پس از ساخت APK/AAB و انتشار روی سایت، این موارد واقعاً بررسی شد (جزئیات در `docs/RELEASE_VERIFICATION.md`):

- APK امضاشده `75,336,195` بایت با SHA-256 `d1348b43f1aff863039049755d8dfdf6fcd7bd4ca95a4cc71fe5b18e4e140d1b` و AAB `59,663,563` بایت ساخته شد.
- `GET /app/update?...version_code=1` ← `update_available:true`، `latest.version:"1.0.0"`، `latest.build_number:2`؛ `version_code=2` ← `update_available:false` (به‌روز).
- دو قطعه سایت (`57,671,680` و `17,664,515` بایت) دانلود، به هم چسبانده و با فایل محلی مقایسه شد: اندازه و SHA-256 دقیقاً یکسان.
- صفحه دانلود روی سایت و APK عمومی GitHub هر دو ۲۰۰ برگرداندند؛ حجم APK در GitHub برابر `75,336,195` بایت و نوع `application/vnd.android.package-archive` بود. Release شامل APK/AAB/SHA256SUMS/update.json است.
- این تست‌ها با اسکریپت `scripts/publish-release.mjs` انجام شد؛ نصب واقعی روی گوشی و جریان کامل «به‌روزرسانی درون‌برنامه‌ای روی دستگاه» همچنان اجرانشده است.
- اجرای Actions: اجرای اول CI/Release روی GitHub به‌دلیل ناسازگاری اکشن ثالث `android-actions/setup-android@v3` با runner جدید (خطای `Failed to find package 'tools'`) در مرحله نصب Android SDK شکست خورد. workflowها اصلاح شدند تا از SDK از پیش نصب‌شده runner و `sdkmanager` خودش استفاده کنند. سپس **CI run `51583549855`** روی `develop` با نتیجه **success** کامل شد: lint بک‌اند، analyze و ۱۲۹ تست Flutter روی Linux، و ساخت APK/AAB ریلیز با کلید Secrets. جزئیات در `docs/RELEASE_VERIFICATION.md`. انتشار واقعی این نسخه با اسکریپت محلی انجام شد و workflow انتشار پس از اصلاح دوباره اجرا نشد.

## ۶. ارزیابی OCR (خلاصه واقعی)

جزئیات کامل و متن خام در `docs/MODELS.md` و `_work/ocr-test/out` (خارج مخزن):

- فاکتور مصنوعی با ارقام فارسی، `fas` PSM 3: اطمینان ۷۹، چک‌لیست فیلدها ۱۴/۱۷، **مبالغ درست ۰/۱۲**.
- همان فاکتور با ارقام لاتین، `fas+eng` PSM 3: اطمینان ۸۴، ۱۰/۱۷ فیلد، **مبالغ درست ۱۲/۱۲**.
- صفحه لیست قیمت فشرده (صفحه ۱): ۲۸٫۱ ثانیه، اطمینان ۷۴، بازیابی توکن یکتا ~۲۲٫۵٪؛ صفحه ۲: ۱۲٫۸ ثانیه، اطمینان ۵۶، ستون‌های عددی خراب.
- نتیجه‌گیری: OCR برای نام کالا مفید است ولی برای مبالغ ارقام فارسی و جداول فشرده قابل اتکا نیست؛ بنابراین قیمت‌های OCR هرگز بدون پرچم بازبینی یا fallback قطعی نمی‌شوند.

## ۷. اجرانشده‌ها (صادقانه)

- اجرای اپ روی گوشی/امولاتور اندروید (نصب، دوربین، گالری، Tesseract بومی اندروید، PDF viewer، چاپگر، نصب APK به‌روزرسانی).
- دانلود کامل ۲٫۴۸ گیگابایتی Gemma 4 و استنتاج روی گوشی (سرعت شبکه اجازه نداد؛ کد یکپارچه است ولی runtime تأیید نشده).
- ارسال واقعی پیامک/واتساپ/بله (سرویس‌دهنده پیکربندی نشده).
- سرویس AI آنلاین واقعی (کلید داده نشده؛ فقط ۵۰۳ و کد مسیر تست شده).
- تست بار/مقیاس بالا، تست نفوذ مستقل، تست دستگاه‌های متنوع.
- اجرای Docker/CI روی GitHub تا لحظه نگارش این گزارش (workflowها افزوده شده‌اند؛ نتیجه اجرای Actions در صفحه Actions قابل مشاهده است).
- تست استخراج PDF متنی/اسکن‌شده روی گوشی واقعی (منطق کد نوشته شده؛ در تست‌های واحد به‌دلیل وابستگی پلاگین رندر، اجرا نشده است).
