# ماتریس الزامات نسخه ۲ — پیش‌فاکتور آذین

آخرین به‌روزرسانی: ۲۰۲۶-۱۲-۲۴ (Asia/Tehran) • آخرین Commit پایه: `ac4d785` • هدف: `goal-f2a148a8-63a4-434a-9253-e7c618582632`

> **منبع ردیف‌ها:** `docs/requirements/RECEIVED_DIRECTIVES.md` (بازسازی ساخت‌یافتهٔ پیام‌های مالک: پرامپت نسخه ۲، الحاقیه، مأموریت ۳ قابلیت/UI، OCR دست‌نویس/OpenCode Go، فرمان خودمختار، موتور سایزبندی، مرکز گزارش/آزمایشگاه).
> **دو سند پایه `MASTER PROMPT` و `COMMERCIAL EXPANSION MASTER PROMPT` در `docs/requirements` یافت نشدند** (جست‌وجوی مکرر در مخزن و ورک‌اسپیس). این موضوع `BLOCKER-001` است؛ با دریافت آن‌ها ردیف‌ها تکمیل می‌شوند.

## خلاصه وضعیت

| وضعیت | تعداد |
|---|---:|
| VERIFIED | 8 |
| COMPLETED_UNTESTED | 3 |
| IN_PROGRESS | 1 |
| PARTIAL | 20 |
| NOT_STARTED | 39 |
| BLOCKED | 2 |
| FAILED | 0 |
| **جمع** | **73** |

**قاعده وضعیت‌ها:** `VERIFIED` فقط با اجرای واقعی و شاهد ثبت‌شده؛ `COMPLETED_UNTESTED` کد/تست واحد دارد اما تست زنده/دستگاه ندارد؛ `PARTIAL` بخشی پیاده یا فقط بخشی تست شده؛ `NOT_STARTED` هنوز اجرا نشده؛ `BLOCKED` نیازمند اقدام مالک/منبع بیرونی.

## وضعیت واقعی (خلاصه ممیزی)

- نسخه زنده سایت: پلاگین **1.2.0** (OTP ایمیل+تلگرام)؛ نسخهٔ کاری مخزن پلاگین **2.0.0** (Immutable/Revisions/Idempotency) هنوز **مستقر نشده** (نیازمند تأیید مالک).
- اپ: `1.0.0+2` در مخزن؛ نسخهٔ v2 هنوز بامپ نشده؛ تست‌ها: **152/152 Flutter** (شامل ۱۰ تست چیدمان ورود، ۱۱ تست مالی/پارسر v2، ۲ تست نسخه/Idempotency) در آخرین اجرا pass؛ analyzer 0 error.
- امولاتور: emulator 37.4.5 و system image API 30 در حال آماده‌سازی؛ **هنوز بوت/اسکرین‌شات انجام نشده**.
- ۴ ممیزی کامل در `docs/audits/`: backend (۲۵ یافته + ۶ الحاقیه)، app (۳۲ یافته + ۹ شکاف)، security (۱۵ یافته: ۰ Critical، ۲ High، ۸ Medium)، ops.
- امنیت: توکن/کلید/رمز در تاریخچه Git یافت **نشد** (۲۰۱ blob، ۹ commit)؛ اما یک **شماره موبایل** در لاگ عمومی Actions run `51605338769` بود که run حذف و workflow حذف شد (ولی در تاریخچه Git باقی است — `BLOCKER-002`) و یک `chat_id` در ZIP عمومی v1.1.0 قرار داشت (`BLOCKER-002`). فهرست چرخش: `wpcc_key`، `github_token`، `telegram_bot_token` (به‌دلیل قرار داشتن در `_work/store-secrets.cjs` و ZIPهای قدیمی)؛ keystore قابل چرخش نیست و باید محافظت شود.
- **هیچ انتشار عمومی v2 انجام نشده** و نخواهد شد مگر با تأیید صریح مالک.

## ردیف‌های الزامات

| شناسه | خواسته (خلاصه) | منبع | وضعیت | فایل/مسیر | شواهد | شکاف/اقدام بعدی |
|---|---|---|---|---|---|---|
| **P0-1** | اسکن کل تاریخچه مخزن برای توکن/کلید/داده کاربران؛ فهرست کلیدهای چرخشی | §1 | PARTIAL | docs/audits/security-audit.md | _work/audit/security-audit.md (201 blobs, 9 commits, 0 secret values leaked; chat_id + mobile exposed) | اسکن مجدد پس از حذف relay؛ فهرست چرخش در BLOCKER-002 |
| **P0-2** | نصب APK روی امولاتور Android 11+ و پیمایش همه صفحه‌ها؛ رفع کرش/چیدمان | §1 | BLOCKED | C:/dev/android/emulator; app/test/v2_screenshot_test.dart | emulator 37.4.5 + AVD azin30 ساخته شد؛ اجرا با TCG/بدون شتاب سخت‌افزاری بلافاصله خارج شد (لاگ _work/emu/emulator*.log)؛ نصب درایور نیاز به Admin دارد. جانشین: ۲۰ تصویر رندر واقعی ویجت در ۴ اندازه + ۴ تست بدون Overflow (225 تست کل پاس) | BLOCKER-004: نصب AEHD/WHPX با دسترسی مدیر یا اتصال گوشی Android 11+ با ADB |
| **P0-3** | تست کامل آپدیت v1→v2 با حفظ داده و همان کلید امضا | §1 | BLOCKED |  | — | نیازمند امولاتور (BLOCKER-004) + استقرار بک‌اند v2 (BLOCKER-003) |
| **P0-4** | اجرای مجدد workflow انتشار در حالت dry-run بدون انتشار عمومی | §1 | VERIFIED | .github/workflows/release.yml; scripts/publish-release.mjs | CI run 51634834372 = success (dry_run=true): tests/analyze/format + build/sign APK+AAB با keystore Secrets + SHA256SUMS artifact (93.9MB)؛ هیچ Release/tag/site upload انجام نشد (tags: فقط v1.0.0)؛ APK sha c6275463… ، AAB sha 83e3ab53… | — |
| **P1-1** | تطبیق قیمت‌ها/کدهای سه برند با PDF منبع؛ گزارش مغایرت‌ها | §1 | NOT_STARTED | docs/PRICE_SOURCES.md | مستندات v1 فقط provenance دارد؛ تطبیق مستقل انجام نشده | نیازمند اسکریپت تطبیق+گزارش |
| **P1-2** | افزودن PL1405-08 ایران اتصال به‌صورت نسخه جدید پس از گزارش تغییرات | §1 | NOT_STARTED | docs/PRICE_SOURCES.md §6 | فایل PDF رسمی شناسایی شده (sha256 64f3250d…) | نیازمند استخراج، مقایسه و تأیید مالک |
| **P1-3** | ورود/انتشار لیست قیمت از پنل (Excel/CSV/PDF) با پیش‌نمایش و بازگشت | §1 | COMPLETED_UNTESTED | class-azin-price-versions.php; class-azin-admin.php; scripts/php-unit/run.php | PHP lint 18/18؛ 104 PHP unit tests pass (CSV/XLSX/هدرها/اعتبارسنجی/diff/publish-rollback helpers)؛ DB-first catalog در REST؛ ادمین UI افزوده شد؛ PDF خام پشتیبانی نمی‌شود (متن جدولی paste) | استقرار/تست زنده نشده (BLOCKER-003)؛ import کامل جایگزین می‌کند (removed rows) |
| **P1-4** | جست‌وجو، واحد فروش و تبدیل، اعتبار قیمت | §1 | NOT_STARTED | — | — | نیازمند پیاده‌سازی |
| **P1-5** | پیش‌فاکتور: محاسبات ریالی دقیق، Snapshot، PDF فارسی، اشتراک و چاپ | §1 | PARTIAL | app/lib/core/models/models.dart; docs/PDF_STANDARD_REPORT.md (pending) | BigInt+مالیات ۲رقمی (bdf0aff, 11 تست)؛ Snapshot در v1؛ PDF/چاپ در v1 کد دارد ولی تست مرجع تازه نیاز دارد | تکمیل تست PDF و QR/صفحه‌بندی |
| **P1-6** | OCR ارقام فارسی: مجموعه آزمون واقعی، مقایسه موتورها و پیش‌پردازش؛ هدف ≥۹۵٪ | §1 | NOT_STARTED | docs/MODELS.md | v1: ۰/۱۲ مبلغ با ارقام فارسی، ۱۲/۱۲ لاتین | ocr-lab/ocr-data نیمه‌کاره (QUOTA)؛ نیاز به جمع‌آوری داده و بنچمارک |
| **P1-7** | ورود پیامکی پشت رابط قابل تعویض؛ روش مدیر/ایمیل/تلگرام فعال بماند | §1 | COMPLETED_UNTESTED | class-azin-otp-delivery.php; class-azin-sms.php; class-azin-admin.php | فیلتر azin_sms_provider + ۴ تست PHP؛ email/telegram/pnl زنده تست‌شده؛ settings ماسک‌شده | بدون کلید/provider واقعی SMS؛ استقرار 2.0.0 پس از تأیید مالک |
| **P2-1** | CRM، قیمت گروهی/اختصاصی، تخفیف و تأیید مدیر | §1 | NOT_STARTED | — | — | خارج از دامنه فعلی؛ Roadmap |
| **P2-2** | مقایسه سه برند بر پایه مشخصات فنی، استعلام هوشمند با تأیید کاربر | §1 | NOT_STARTED | app/lib/features/catalog/compare_screen.dart | v1 فقط مقایسه قیمت بر اساس دسته/سایز | نیازمند مدل مشخصات فنی/معادل‌سازی |
| **P2-3** | سفارش و تاریخچه وضعیت، QR، اسناد، اعلان‌ها، نمایندگان، گزارش‌ها | §1 | PARTIAL | class-azin-orders.php; invoice_pdf_service.dart (QR در جریان) | کد بک‌اند orders/status history/verify HMAC + تست PHP؛ PDF QR توسط pdf-v2 در جریان؛ نمایندگان/گزارش‌ها نه؛ UI سفارش نه | نیازمند UI سفارش/QR و اتصال زنده |
| **P3-1** | انبار، پرداخت، اشتراک، چندمستأجری، هوش تجاری | §1 | NOT_STARTED | — | — | خارج از V2؛ Roadmap |
| **P3-2** | تأیید دانلود/اجرای Gemma 4 روی دستگاه؛ یا گزینه سروری | §1 | NOT_STARTED | docs/MODELS.md | دانلود نیمه‌کاره ۳۹۰MB؛ inference نه | نیازمند سخت‌افزار/گوشی/دانلود کامل |
| **P3-3** | ارزیابی ماندن روی وردپرس یا مهاجرت پیش از چندمستأجری (گزارش) | §1 | NOT_STARTED | — | — | گزارش معماری نوشته نشده |
| **AUD-1** | اجرای مسیر واقعی UI→API→DB برای هر قابلیت؛ کشف Mock/Placeholder؛ مدرک تصویری | §2 | PARTIAL | docs/audits/app-audit.md | audit app: ۰ TODO/mock/placeholder در کد v1؛ مدرک تصویری امولاتور هنوز نه | اسکرین‌شات و تست دستی در انتظار امولاتور |
| **SEC-1** | کنترل دسترسی همه APIها؛ IDOR/افقی/عمودی؛ SQLi/XSS/CSRF/OTP | §2 | PARTIAL | docs/audits/backend-audit.md; docs/audits/security-audit.md | audit backend v1.1: IDOR/SQLi/XSS/CSRF یافت نشد؛ findings High درباره immutability/OTP verify (این دو در v2 کد رفع شد) | نیازمند تست زنده امنیتی v2 |
| **SEC-2** | Rate Limit/Session/Expiry/Replay؛ آپلود PDF/Excel/CSV/تصویر؛ فایل خصوصی؛ وابستگی‌ها؛ APK/زنجیره آپدیت | §2 | PARTIAL | docs/audits/security-audit.md | F-01/F-02 High (زنجیره آپدیت بدون امضا؛ secrets CI)؛ IDOR نبود؛ بدون directory listing | امضای manifest/بررسی signer APK؛ Pin Actions |
| **FIN-1** | محاسبات Decimal دقیق، بدون Float؛ مستندسازی گردکردن/تخفیف/مالیات/حمل/تبدیل؛ یکسان Flutter/Backend | §2 | COMPLETED_UNTESTED | app/lib/core/models/models.dart; backend/…/class-azin-invoices.php | BigInt/bps در app (bdf0aff، ۱۱ تست pass)؛ backend intdiv (lint)؛ Not deployed | نیازمند استقرار/تست زنده v2 |
| **FIN-2** | شناسه یکتا/نسخه تغییرات؛ Immutable؛ اصلاح با نسخه جدید؛ Snapshot؛ هم‌زمانی/تکرار؛ تطبیق مستقل | §2 | PARTIAL | class-azin-invoices.php rest_revise/history/idempotency; app preview _revise | کد+unit/fake test (v2_invoice_revision_test ۲ pass)؛ اعداد سرور و هم‌زمانی زنده تست نشده | deploy + live tests (needs owner approval) |
| **PDF-1** | ورود PDFCN فقط با مقایسه؛ مجموعه PDF مرجع (fa/en/RTL/جدول/QR/مهر/امضا/A4/extract) | §2 | NOT_STARTED | app/lib/core/services/invoice_pdf_service.dart | v1: فونت embedded، A4، شماره صفحه؛ بدون QR/امضا؛ header تکرار نمی‌شود | pdf-engine نیمه‌کاره؛ تست مرجع ساخته نشده |
| **OCR-1** | ارزیابی واقعی موتورها (Unlimited/OpenEmbed/…)؛ نسخه/مجوز/RAM/زمان؛ جدول/کد/واحد/قیمت؛ واقعی جدا از مصنوعی؛ hallucination | §2 | NOT_STARTED | docs/MODELS.md | v1 فقط Tesseract.js مصنوعی: ۰/۱۲ مبلغ فارسی | نیازمند بنچمارک |
| **OCR-2** | OpenEmbed: دقیق سپس Fuzzy/Semantic با امتیاز و دلیل؛ شباهت معنایی ≠ یکسان بودن فنی | §2 | NOT_STARTED | — | — | پیاده‌سازی نشده |
| **UX-1** | آزمایش ≥۳ اندازه/سخت‌افزار؛ اینترنت ضعیف/قطع؛ عملیات طولانی؛ حفظ فرم؛ Design System واحد؛ دسترس‌پذیری | §2 | PARTIAL | app/test/auth_layout_test.dart; app/lib/core/theme/app_colors.dart | ۱۰ تست چیدمان ۵ اندازه + کیبورد + textScale (bba4e74)؛ کنتراست goldText/textLow رفع شد؛ سایر صفحات نه | نیازمند اسکرین‌شات امولاتور و بازبینی بقیه صفحات |
| **PERF-1** | زمان پاسخ API بار عادی/سنگین؛ هم‌زمانی؛ RAM/CPU/دیسک؛ قطع سرویس؛ بکاپ واقعی+Restore؛ RPO/RTO | §2 | NOT_STARTED | — | — | تست بار/بکاپ/بازیابی انجام نشده |
| **QA-1** | معماری/وابستگی‌ها؛ کد مرده؛ Logging/Error واحد با Trace ID؛ Migration نسخه‌بندی/بازگشت؛ مستندات | §2 | PARTIAL | docs/audits/*.md | audit‌ها انجام شد؛ trace ID نیست؛ migration dbDelta 2.0.0 بدون rollback | نیازمند logging/trace و مستندات |
| **REL-1** | هماهنگی نسخه/Build؛ نصب تازه/ارتقا؛ امضا؛ Manifest/قطعات؛ دانلود ناقص/خراب/فضا؛ Rollback؛ SHA تطبیق | §2 | PARTIAL | docs/RELEASE_VERIFICATION.md | v1: SHA=asset=manifest تأیید شد؛ امضای v1 ثبت شد؛ امولاتور/آپدیت نه | در انتظار v2 build و تست |
| **ARCH-1** | تحلیل وابستگی/اثر معماری پیش از قابلیت؛ PDFCN/shadcn فقط با بررسی؛ مهاجرت WP فقط با تحلیل؛ Roadmap | §2 | PARTIAL | docs/project-management/DECISION_LOG.md | تصمیمات ثبت شد؛ roadmap رسمی نوشته نشد | تکمیل Roadmap |
| **EVID-1** | هر تست Test ID/Requirement/محیط/Commit/ورودی/دستور/انتظار/واقعی/مدرک/وضعیت؛ قابل تکرار | §2 | PARTIAL | docs/TEST_REPORT.md; docs/audits/ | لاگ‌ها در _work؛ ساختار Test ID کامل نیست | نیازمند قالب شواهد واحد |
| **DONE-1** | تعریف نهایی موفقیت (۸ بند) | §2 | NOT_STARTED | — | — | هنوز محقق نشده؛ FINAL_ACCEPTANCE_REPORT: NOT READY |
| **REL-2** | توقف و دریافت تأیید صریح مالک پیش از انتشار عمومی | §2 | VERIFIED | docs/project-management/BLOCKER_REGISTER.md | هیچ انتشار عمومی v2 انجام نشد؛ v1 قبلاً منتشر شده | ادامه کار محلی/RC مجاز |
| **GAP-1** | بررسی ≥۱۰ شکاف، انتخاب ۳ قابلیت حرفه‌ای و پیاده‌سازی کامل با UI/API/DB/E2E | §3 | PARTIAL | docs/PRODUCT_GAP_ANALYSIS.md; docs/THREE_NEW_FEATURES.md | تحلیل ۱۳ شکاف + انتخاب ۳ قابلیت مستند شد؛ قابلیت ۱ (نسخه‌بندی) کد+تست؛ قابلیت ۲ (نسخه‌های قیمت) کد+۱۰۴ تست PHP؛ قابلیت ۳ (گزارش/آزمایشگاه) هنوز پیاده نشده | E2E زنده/UI برای ۳ قابلیت نشده |
| **UI-1** | ممیزی همه صفحات؛ رفع Spacing/Alignment/Overflow/SafeArea/جدول/Empty/Error/Navigation | §3 | PARTIAL | docs/UI_UX_AUDIT.md; docs/screenshots/; app/test/v2_screenshot_test.dart | ورود بازنویسی+۱۰ تست؛ ۵ صفحه × ۴ اندازه رندر واقعی ویجت بدون Overflow؛ ردیف فیلترها Wrap؛ کنتراست رفع شد؛ UI Screens agent در حال گسترش پوشش | بقیه صفحات + امولاتور (BLOCKER-004) |
| **UI-2** | Design System واحد و حرفه‌ای فارسی/RTL | §3 | PARTIAL | app/lib/core/theme/*; app/lib/widgets/common.dart | توکن‌های رنگ/فاصله در v1؛ goldText/textLow جدید | DESIGN_SYSTEM.md نوشته نشده |
| **UI-3** | برای هر صفحه: اسکرین‌شات قبل/مدرک/اصلاح/امولاتور/بعد/تست عملکرد | §3 | NOT_STARTED | — | — | نیازمند امولاتور |
| **NAV-1** | Page Inventory واقعی و نقشه Navigation؛ بدون صفحه یتیم/بن‌بست | §3 | NOT_STARTED | — | — | PAGE_INVENTORY/NAVIGATION_AUDIT نوشته نشده |
| **VIS-1** | تست بصری ۴ اندازه (۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰): Overflow/RenderFlex/…؛ اسکرین‌شات امولاتور | §3 | PARTIAL | docs/screenshots/*.png; docs/VISUAL_REGRESSION_REPORT.md | ۲۰ تصویر رندر flutter_tester (auth/home/catalog/invoices/more × ۴ اندازه) + ۴ تست بدون Exception؛ ۱۰ تست چیدمان ورود؛ ۲۲۵ تست Flutter pass | اسکرین‌شات امولاتور نه (BLOCKER-004)؛ صفحات بیشتر در جریان (ui-screens) |
| **DOC-UX-1** | ۸ فایل الزامی UX/GAP/UI (PRODUCT_GAP_ANALYSIS, THREE_NEW_FEATURES, PAGE_INVENTORY, …) | §3 | NOT_STARTED | — | — | نوشته نشده |
| **HW-1** | جمع‌آوری ≥۱۰۰ نمونه دست‌نویس مستقل با منبع/مجوز/تنوع | §4 | NOT_STARTED | — | docs/ocr خالی؛ ocr-data با QUOTA شکست | نیازمند جمع‌آوری |
| **HW-2** | Ground Truth مستقل + CER/WER/دقت عدد/قیمت/کد/واحد + split بدون نشت | §4 | NOT_STARTED | — | — | نیازمند داده |
| **HW-3** | مقایسه ≥۸ موتور OCR/HWR | §4 | NOT_STARTED | docs/MODELS.md | v1 فقط Tesseract | نیازمند بنچمارک |
| **AI-1** | بررسی واقعی OpenCode Go (API/مدل/محدودیت/احراز)؛ جایگزین مجاز | §4 | NOT_STARTED | — | — | تحقیق نشده |
| **AI-2** | AI Provider Interface مستقل؛ کلید فقط backend؛ timeout/retry/rate-limit/هزینه؛ fallback | §4 | NOT_STARTED | backend/…/class-azin-ai.php | v1 فقط endpoint سازگار OpenAI با 503؛ provider interface نه | نیازمند پیاده‌سازی |
| **AI-3** | تحلیل متن OCR، اصلاح، استخراج فیلدها، تطبیق، پیشنهاد مشابه، توضیح اطمینان | §4 | PARTIAL | app/lib/core/services/{invoice_parser,ai_service}.dart | prompt و mapper در v1؛ discount_type/valid_until در v2 اضافه شد (bdf0aff) | نیازمند provider واقعی |
| **HYB-1** | معماری Hybrid OCR: نوع ورودی→پیش‌پردازش→چاپی/دست‌نویس→جدول→فیلد→تطبیق→اطمینان→تأیید انسانی | §4 | NOT_STARTED | — | — | مستند/پیاده‌سازی نشده |
| **OCRU-1** | UI حرفه‌ای OCR: انتخاب محدوده، متن کنار تصویر، اصلاح، تأیید/رد ردیف، ادامه آفلاین | §4 | PARTIAL | app/lib/features/scan/scan_processing_screen.dart | v1: OCR flow + بازبینی ساده؛ انتخاب محدوده/کنار تصویر/تأیید ردیفی نه | نیازمند بازطراحی |
| **E2E-OCR-1** | ≥۱۰۰ نمونه سرتاسری تصویر→OCR→تأیید→پیش‌فاکتور→PDF؛ ≥۲۰ سناریوی خطا | §4 | NOT_STARTED | — | — | — |
| **SEC-OCR-1** | OCR/AI حق حدس قیمت/اختراع کد ندارد؛ ارجاع به تصویر؛ منبع/صفحه؛ تأیید انسانی؛ عدم ارسال بدون مجوز | §4 | PARTIAL | app/lib/core/services/invoice_parser.dart | v1: قیمت نامطمئن با پرچم؛ قیمت ساختگی نه؛ ارجاع به region/page نه | نیازمند reference region |
| **DOC-OCR-1** | ۷ فایل docs/ocr الزامی | §4 | NOT_STARTED | docs/ocr | فقط پوشه خالی | نوشته نشده |
| **DONE-OCR-1** | اجرای واقعی OCR؛ موارد اجرانشده صریح | §4 | NOT_STARTED | docs/MODELS.md | — | — |
| **PM-1** | ساخت ۱۳ فایل docs/project-management | §5 | VERIFIED | docs/project-management/*; docs/REQUIREMENTS_MATRIX.md; TODO.md | ۱۳+ فایل (شامل V2_STATUS.json) + ماتریس ۷۳ ردیف + TODO + docs/audits (۴ ممیزی) | به‌روزرسانی زنده ادامه دارد |
| **PM-2** | ساختار Task با شناسه/وضعیت/مدرک/Commit؛ فقط VERIFIED تأییدشده | §5 | VERIFIED | TODO.md; docs/project-management/MASTER_TODO.md | ۲۱ Task با شناسه/وابستگی/وضعیت/مدرک؛ فقط شواهد اجراشده VERIFIED | ادامه به‌روزرسانی |
| **TEAM-1** | ≥۱۵ نقش تخصصی؛ اعلام صادقانه Multi-Agent واقعی | §5 | IN_PROGRESS | docs/project-management/AGENT_ASSIGNMENTS.md | نقش‌ها تعریف شد؛ subagentها به‌دلیل QUOTA متوقف شدند؛ صادقانه ثبت شد | ادامه به‌صورت workstream |
| **QUAL-1** | ممنوعیت گزارش‌به‌جای‌اجرا/Mock/تست ساختگی/ادعای بدون مدرک | §5 | VERIFIED | docs/audits/*.md | این سند و ماتریس فقط شواهد اجراشده را VERIFIED می‌کند | ادامه رعایت |
| **RES-1** | بدون سرویس پولی/API پولی بدون تأیید؛ اولویت رایگان/محلی | §5 | VERIFIED | — | هیچ هزینه پولی انجام نشد | ادامه رعایت |
| **REL-3** | انتشار عمومی/استقرار زنده/حذف-مهاجرت/پیام/پرداخت فقط با تأیید مالک | §5 | VERIFIED | docs/project-management/BLOCKER_REGISTER.md | OTP 1.2.0 با درخواست مستقیم مالک مستقر شد؛ v2 منتشر نشد | تأیید مالک برای استقرار v2 لازم است |
| **FINAL-1** | گزارش نهایی فارسی A–G + Blocker Register | §5 | NOT_STARTED | — | — | پس از اتمام کارها |
| **URGENT-OTP** | ارسال خودکار OTP هم ایمیل هم ربات تلگرام؛ هر دو کامل | §6 | VERIFIED | class-azin-otp-delivery.php; class-azin-admin.php | زنده: request 29/30/31 → email=sent, telegram=sent؛ ایمیل روی صندوق تست Guerrilla دریافت و کد مطابقت کرد؛ Telegram message_id 4453؛ پنل مدیر ستون «ارسال خودکار» | بهبود: صف/تایم‌اوت هم‌زمان (audit A-01) |
| **URGENT-UI-LOGIN** | رفع بیرون‌زدن صفحه ورود از پایین/Safe Zone، خط‌به‌خط | §6 | PARTIAL | app/lib/features/auth/auth_screen.dart; app/test/auth_layout_test.dart | ۱۰ تست چیدمان در ۵ اندازه+کیبورد+TextScale+خطا pass؛ commit bba4e74؛ اسکرین‌شات امولاتور نه | نیازمند تأیید بصری امولاتور |
| **URGENT-OCR-MODELS** | مدل‌های OCR قوی‌تر/حجیم‌تر و حرفه‌ای‌تر | §6 | NOT_STARTED | docs/MODELS.md | v1: tessdata_best fas/eng؛ Gemma 4 | بخشی از OCR-1/HW-3 |
| **SIZE-1** | استخراج کامل جدول‌های سایزبندی هر سه برند؛ تفکیک اینچ/میلی‌متر/سانتی‌متر؛ DN/NPS/OD؛ اختلاف‌ها | §8 | NOT_STARTED | — | — | پیاده‌سازی/تحلیل نشده |
| **SIZE-2** | جدول مرجع مرکزی سایزها با منبع/صفحه/اعتماد؛ تطبیق برند+گروه محصول | §8 | NOT_STARTED | — | — | — |
| **SIZE-3** | ورودی آزاد سایز (اینچ/میل/سانت/کسر/اعشار/ترکیبی/فارسی-عربی) با ابهام و چند گزینه | §8 | NOT_STARTED | — | — | — |
| **SIZE-4** | اتصال سایزبندی به جست‌وجو/فیلتر/انتخاب/پیش‌فاکتور/سفارشی/Excel/OCR/مقایسه/پنل/API | §8 | NOT_STARTED | app/lib/core/utils/catalog_utils.dart | v1 فقط نرمال‌سازی ساده سایز در جست‌وجو | — |
| **SIZE-5** | مدیریت سایز سفارشی با حفظ ورودی اصلی؛ تأیید مدیر؛ عدم تبدیل خودکار | §8 | NOT_STARTED | — | — | — |
| **SIZE-6** | تست‌های سایزبندی + گزارش هر برند | §8 | NOT_STARTED | — | — | — |
| **SIZE-7** | ۵ فایل docs/catalog الزامی | §8 | NOT_STARTED | docs/catalog | پوشه وجود ندارد | — |
| **REP-1** | مرکز گزارش کاربران از همه صفحات؛ ذخیره تصویر/فایل؛ پنل مدیریت؛ تاریخچه/وضعیت/کنترل دسترسی | §9 | NOT_STARTED | — | — | — |
| **LAB-1** | آزمایشگاه نمونه تصاویر/PDF؛ Ground Truth؛ اجرای چند مدل؛ CER/WER/دقت/زمان/هزینه؛ split | §9 | NOT_STARTED | — | — | — |
| **LAB-2** | اتصال گزارش‌های تأییدشده کاربران به آزمایشگاه با مجوز | §9 | NOT_STARTED | — | — | — |
| **LAB-3** | اتصال واقعی هر دو بخش به اپ/Backend/DB/پنل + تست+مستندات | §9 | NOT_STARTED | — | — | — |

## یادداشت‌های صداقت

- «کامل» در معنای مالک = اجرای واقعی UI→API→DB. در این ماتریس فقط `URGENT-OTP` (ایمیل+تلگرام زنده) و چند الزام فرآیندی/قانونی `VERIFIED` هستند؛ بقیه صادقانه ناقص/انجام‌نشده ثبت شده‌اند.
- ارقام تست از اجرای واقعی همین نشست: `flutter test` → 152 pass (`_work/flutter_test_v2.log`)، `v2_finance_parser_test.dart` → 11 pass، `v2_invoice_revision_test.dart` → 2 pass، `auth_layout_test.dart` → 10 pass؛ `php -l` همهٔ فایل‌ها بدون خطا.
- امولاتور/دستگاه، OCR handwritten، بنچمارک موتورها، PDF مرجع، بکاپ/بازیابی و بار هنوز اجرا نشده‌اند.
