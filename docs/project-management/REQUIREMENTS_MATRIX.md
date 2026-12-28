# ماتریس الزامات نسخه ۲ — پیش‌فاکتور آذین

آخرین به‌روزرسانی: ۲۰۲۶-۱۲-۲۵ (Asia/Tehran) • آخرین Commit پایه: `688cf76` • هدف: `goal-f2a148a8-63a4-434a-9253-e7c618582632`

> **منبع ردیف‌ها:** `docs/requirements/RECEIVED_DIRECTIVES.md` (بازسازی ساخت‌یافتهٔ پیام‌های مالک: پرامپت نسخه ۲، الحاقیه، مأموریت ۳ قابلیت/UI، OCR دست‌نویس/OpenCode Go، فرمان خودمختار، موتور سایزبندی، مرکز گزارش/آزمایشگاه).
> **دو سند پایه `MASTER PROMPT` و `COMMERCIAL EXPANSION MASTER PROMPT` در `docs/requirements` یافت نشدند** (جست‌وجوی مکرر در مخزن و ورک‌اسپیس). این موضوع `BLOCKER-001` است؛ با دریافت آن‌ها ردیف‌ها تکمیل می‌شوند.

## خلاصه وضعیت

| وضعیت | تعداد |
|---|---:|
| VERIFIED | 10 |
| COMPLETED_UNTESTED | 4 |
| IN_PROGRESS | 1 |
| PARTIAL | 26 |
| NOT_STARTED | 31 |
| BLOCKED | 1 |
| FAILED | 0 |
| **جمع** | **73** |

**قاعده وضعیت‌ها:** `VERIFIED` فقط با اجرای واقعی و شاهد ثبت‌شده؛ `COMPLETED_UNTESTED` کد/تست واحد دارد اما تست زنده/دستگاه ندارد؛ `PARTIAL` بخشی پیاده یا فقط بخشی تست شده؛ `NOT_STARTED` هنوز اجرا نشده؛ `BLOCKED` نیازمند اقدام مالک/منبع بیرونی.

## وضعیت واقعی (خلاصه ممیزی)

- نسخه زنده سایت: پلاگین **1.2.0** (OTP ایمیل+تلگرام)؛ نسخهٔ کاری مخزن پلاگین **2.0.0** (Immutable/Revisions/Idempotency) هنوز **مستقر نشده** (نیازمند تأیید مالک).
- اپ: `1.0.0+2` در مخزن؛ نسخهٔ v2 هنوز بامپ نشده؛ تست‌ها: **318/318 Flutter** (working tree ۲۰۲۶-۱۲-۲۵؛ HEAD تمیز ۲۱۳/۲۱۳) (شامل ۱۰ تست چیدمان ورود، ۱۱ تست مالی/پارسر v2، ۲ تست نسخه/Idempotency) در آخرین اجرا pass؛ analyzer 0 error.
- امولاتور: بوت TCG ۳۷ دقیقه بدون نتیجه، بدون hypervisor → **BLOCKED (B-004)**؛ گوشی arm64 لازم است.
- ۴ ممیزی کامل در `docs/audits/`: backend (۲۵ یافته + ۶ الحاقیه)، app (۳۲ یافته + ۹ شکاف)، security (۱۵ یافته: ۰ Critical، ۲ High، ۸ Medium)، ops.
- امنیت: توکن/کلید/رمز در تاریخچه Git یافت **نشد** (۲۰۱ blob، ۹ commit)؛ اما یک **شماره موبایل** در لاگ عمومی Actions run `51605338769` بود که run حذف و workflow حذف شد (ولی در تاریخچه Git باقی است — `BLOCKER-002`) و یک `chat_id` در ZIP عمومی v1.1.0 قرار داشت (`BLOCKER-002`). فهرست چرخش: `wpcc_key`، `github_token`، `telegram_bot_token` (به‌دلیل قرار داشتن در `_work/store-secrets.cjs` و ZIPهای قدیمی)؛ keystore قابل چرخش نیست و باید محافظت شود.
- **هیچ انتشار عمومی v2 انجام نشده** و نخواهد شد مگر با تأیید صریح مالک.

## ردیف‌های الزامات

| شناسه | خواسته (خلاصه) | منبع | وضعیت | فایل/مسیر | شواهد | شکاف/اقدام بعدی |
|---|---|---|---|---|---|---|
| **P0-1** | اسکن کل تاریخچه مخزن برای توکن/کلید/داده کاربران؛ فهرست کلیدهای چرخشی | §1 | PARTIAL | docs/audits/security-audit.md | _work/audit/security-audit.md (201 blobs, 9 commits, 0 secret values leaked; chat_id + mobile exposed) | اسکن مجدد پس از حذف relay؛ فهرست چرخش در BLOCKER-002 |
| **P0-2** | نصب APK روی امولاتور Android 11+ و پیمایش همه صفحه‌ها؛ رفع کرش/چیدمان | §1 | BLOCKED | app/test/v2_screenshot_test.dart; _work/v2-audit/emu/ | APK واقعی از CI (`1256ac8`، SHA-256 f3efe096…56b2، امضای v2 معتبر)؛ امولاتور x86_64 APK arm64 را نصب نمی‌کند؛ بدون hypervisor (B-004) | گوشی arm64 با ADB یا نصب AEHD/WHPX با دسترسی مدیر |
| **P0-3** | تست کامل آپدیت v1→v2 با حفظ داده و همان کلید امضا | §1 | NOT_STARTED |  | — | نیازمند امولاتور + بک‌اند v2 مستقر |
| **P0-4** | اجرای مجدد workflow انتشار در حالت dry-run بدون انتشار عمومی | §1 | NOT_STARTED | .github/workflows/release.yml | فقط audit ops: طراحی dry-run | workflow dry-run هنوز پیاده نشده |
| **P1-1** | تطبیق قیمت‌ها/کدهای سه برند با PDF منبع؛ گزارش مغایرت‌ها | §1 | NOT_STARTED | docs/PRICE_SOURCES.md | مستندات v1 فقط provenance دارد؛ تطبیق مستقل انجام نشده | نیازمند اسکریپت تطبیق+گزارش |
| **P1-2** | افزودن PL1405-08 ایران اتصال به‌صورت نسخه جدید پس از گزارش تغییرات | §1 | NOT_STARTED | docs/PRICE_SOURCES.md §6 | فایل PDF رسمی شناسایی شده (sha256 64f3250d…) | نیازمند استخراج، مقایسه و تأیید مالک |
| **P1-3** | ورود/انتشار لیست قیمت از پنل (Excel/CSV/PDF) با پیش‌نمایش و بازگشت | §1 | NOT_STARTED | — | — | قرارداد با backend هماهنگ شد؛ پیاده‌سازی باقی |
| **P1-4** | جست‌وجو، واحد فروش و تبدیل، اعتبار قیمت | §1 | NOT_STARTED | — | — | نیازمند پیاده‌سازی |
| **P1-5** | پیش‌فاکتور: محاسبات ریالی دقیق، Snapshot، PDF فارسی، اشتراک و چاپ | §1 | PARTIAL | app/lib/core/services/invoice_pdf_service.dart; app/lib/core/state/app_controller.dart; app/test/t1_4e_offline_queue_test.dart | T1.4a ۳ موتور ۰ اختلاف (`39b707a`)؛ T1.4e صف آفلاین (`68b8b52`)؛ PDF فارسی T1.5a VERIFIED مستقل PyMuPDF (`a777496`) | اشتراک/چاپ روی دستگاه (B-004)؛ بازبینی بصری انسانی (D-016) |
| **P1-6** | OCR ارقام فارسی: مجموعه آزمون واقعی، مقایسه موتورها و پیش‌پردازش؛ هدف ≥۹۵٪ | §1 | NOT_STARTED | docs/MODELS.md | v1: ۰/۱۲ مبلغ با ارقام فارسی، ۱۲/۱۲ لاتین | ocr-lab/ocr-data نیمه‌کاره (QUOTA)؛ نیاز به جمع‌آوری داده و بنچمارک |
| **P1-7** | ورود پیامکی پشت رابط قابل تعویض؛ روش مدیر/ایمیل/تلگرام فعال بماند | §1 | PARTIAL | backend/wordpress-plugin/includes/class-azin-otp-delivery.php | ایمیل/تلگرام/پنل zنده و تست‌شده؛ SMS provider هنوز نه | رابط provider و settings اضافه شود |
| **P2-1** | CRM، قیمت گروهی/اختصاصی، تخفیف و تأیید مدیر | §1 | NOT_STARTED | — | — | خارج از دامنه فعلی؛ Roadmap |
| **P2-2** | مقایسه سه برند بر پایه مشخصات فنی، استعلام هوشمند با تأیید کاربر | §1 | NOT_STARTED | app/lib/features/catalog/compare_screen.dart | v1 فقط مقایسه قیمت بر اساس دسته/سایز | نیازمند مدل مشخصات فنی/معادل‌سازی |
| **P2-3** | سفارش و تاریخچه وضعیت، QR، اسناد، اعلان‌ها، نمایندگان، گزارش‌ها | §1 | NOT_STARTED | — | — | قرارداد orders/verify با backend طراحی شد؛ پیاده‌سازی باقی |
| **P3-1** | انبار، پرداخت، اشتراک، چندمستأجری، هوش تجاری | §1 | NOT_STARTED | — | — | خارج از V2؛ Roadmap |
| **P3-2** | تأیید دانلود/اجرای Gemma 4 روی دستگاه؛ یا گزینه سروری | §1 | NOT_STARTED | docs/MODELS.md | دانلود نیمه‌کاره ۳۹۰MB؛ inference نه | نیازمند سخت‌افزار/گوشی/دانلود کامل |
| **P3-3** | ارزیابی ماندن روی وردپرس یا مهاجرت پیش از چندمستأجری (گزارش) | §1 | NOT_STARTED | — | — | گزارش معماری نوشته نشده |
| **AUD-1** | اجرای مسیر واقعی UI→API→DB برای هر قابلیت؛ کشف Mock/Placeholder؛ مدرک تصویری | §2 | PARTIAL | docs/audits/app-audit.md | audit app: ۰ TODO/mock/placeholder در کد v1؛ مدرک تصویری امولاتور هنوز نه | اسکرین‌شات و تست دستی در انتظار امولاتور |
| **SEC-1** | کنترل دسترسی همه APIها؛ IDOR/افقی/عمودی؛ SQLi/XSS/CSRF/OTP | §2 | PARTIAL | docs/audits/backend-audit.md; docs/audits/security-audit.md | audit backend v1.1: IDOR/SQLi/XSS/CSRF یافت نشد؛ findings High درباره immutability/OTP verify (این دو در v2 کد رفع شد) | نیازمند تست زنده امنیتی v2 |
| **SEC-2** | Rate Limit/Session/Expiry/Replay؛ آپلود PDF/Excel/CSV/تصویر؛ فایل خصوصی؛ وابستگی‌ها؛ APK/زنجیره آپدیت | §2 | PARTIAL | docs/audits/security-audit.md | F-01/F-02 High (زنجیره آپدیت بدون امضا؛ secrets CI)؛ IDOR نبود؛ بدون directory listing | امضای manifest/بررسی signer APK؛ Pin Actions |
| **FIN-1** | محاسبات Decimal دقیق، بدون Float؛ مستندسازی گردکردن/تخفیف/مالیات/حمل/تبدیل؛ یکسان Flutter/Backend | §2 | VERIFIED | app/lib/core/models/models.dart; app/test/t1_4a_cross_totals_test.dart; scripts/wp-local/t1_4a_cross_totals_php.php; scripts/wp-local/t1_4a_cross_totals_rest_local.mjs | T1.4a (`39b707a`): oracle مستقل Fraction ۱۰۶۵ مورد → Dart ۱۰۶۵/۱۰۶۵، PHP helpers+prepare_invoice ۲۰۷۲/۰، REST واقعی ۱۱۰/۱۱۰؛ سیاست گردکردن D-017؛ شواهد `_work/v2-audit/t1_4a/` | استقرار v2 زنده = تأیید مالک؛ B-017 (quantity اعشاری) تصمیم مالک |
| **FIN-2** | شناسه یکتا/نسخه تغییرات؛ Immutable؛ اصلاح با نسخه جدید؛ Snapshot؛ هم‌زمانی/تکرار؛ تطبیق مستقل | §2 | VERIFIED | class-azin-invoices.php rest_revise/history/idempotency; app/test/v2_invoice_revision_test.dart; app/test/t1_4e_offline_queue_test.dart | revision/Idempotency ۱۰/۱۰ (`68b8b52`)؛ صف آفلاین با همان key؛ تطبیق جمع مستقل T1.4a ✓ | استقرار زنده NOT TESTED (تأیید مالک) |
| **PDF-1** | ورود PDFCN فقط با مقایسه؛ مجموعه PDF مرجع (fa/en/RTL/جدول/QR/مهر/امضا/A4/extract) | §2 | PARTIAL | app/lib/core/services/invoice_pdf_service.dart; app/test/invoice_pdf_service_test.dart; app/test/pdf_fixtures.dart | T1.5a (`a777496`): ۲۸ تست + تأیید مستقل PyMuPDF ۷۱/۷۱ + oracle ۱۰۰ ردیف + رندر ۴۸ صفحه؛ شواهد `_work/v2-audit/t1_5/` | مقایسه با PDFCN/جایگزین‌ها (T1.5c)؛ بازشدن Android/Windows/مرورگر (T1.5d) |
| **OCR-1** | ارزیابی واقعی موتورها (Unlimited/OpenEmbed/…)؛ نسخه/مجوز/RAM/زمان؛ جدول/کد/واحد/قیمت؛ واقعی جدا از مصنوعی؛ hallucination | §2 | NOT_STARTED | docs/MODELS.md | v1 فقط Tesseract.js مصنوعی: ۰/۱۲ مبلغ فارسی | نیازمند بنچمارک |
| **OCR-2** | OpenEmbed: دقیق سپس Fuzzy/Semantic با امتیاز و دلیل؛ شباهت معنایی ≠ یکسان بودن فنی | §2 | NOT_STARTED | — | — | پیاده‌سازی نشده |
| **UX-1** | آزمایش ≥۳ اندازه/سخت‌افزار؛ اینترنت ضعیف/قطع؛ عملیات طولانی؛ حفظ فرم؛ Design System واحد؛ دسترس‌پذیری | §2 | PARTIAL | app/test/t1_4e_offline_queue_test.dart; app/test/auth_layout_test.dart | آفلاین: صف + همان Idempotency-Key (T1.4e ✓)؛ ۱۰ تست چیدمان ۵ اندازه | ≥۳ سخت‌افزار/دسترس‌پذیری = دستگاه (B-004) |
| **PERF-1** | زمان پاسخ API بار عادی/سنگین؛ هم‌زمانی؛ RAM/CPU/دیسک؛ قطع سرویس؛ بکاپ واقعی+Restore؛ RPO/RTO | §2 | NOT_STARTED | — | — | تست بار/بکاپ/بازیابی انجام نشده |
| **QA-1** | معماری/وابستگی‌ها؛ کد مرده؛ Logging/Error واحد با Trace ID؛ Migration نسخه‌بندی/بازگشت؛ مستندات | §2 | PARTIAL | docs/audits/*.md | audit‌ها انجام شد؛ trace ID نیست؛ migration dbDelta 2.0.0 بدون rollback | نیازمند logging/trace و مستندات |
| **REL-1** | هماهنگی نسخه/Build؛ نصب تازه/ارتقا؛ امضا؛ Manifest/قطعات؛ دانلود ناقص/خراب/فضا؛ Rollback؛ SHA تطبیق | §2 | PARTIAL | docs/RELEASE_VERIFICATION.md | v1: SHA=asset=manifest تأیید شد؛ امضای v1 ثبت شد؛ امولاتور/آپدیت نه | در انتظار v2 build و تست |
| **ARCH-1** | تحلیل وابستگی/اثر معماری پیش از قابلیت؛ PDFCN/shadcn فقط با بررسی؛ مهاجرت WP فقط با تحلیل؛ Roadmap | §2 | PARTIAL | docs/project-management/DECISION_LOG.md | تصمیمات ثبت شد؛ roadmap رسمی نوشته نشد | تکمیل Roadmap |
| **EVID-1** | هر تست Test ID/Requirement/محیط/Commit/ورودی/دستور/انتظار/واقعی/مدرک/وضعیت؛ قابل تکرار | §2 | PARTIAL | TODO.md; _work/v2-audit/t1_4a|t1_4e|t1_5/ | هر VERIFIED در TODO دارای commit + لاگ + دستور (۲۰۲۶-۱۲-۲۵: T1.4a، T1.4e، T1.5a) | قالب واحد شواهد هنوز مستند نشده |
| **DONE-1** | تعریف نهایی موفقیت (۸ بند) | §2 | NOT_STARTED | — | — | هنوز محقق نشده؛ FINAL_ACCEPTANCE_REPORT: NOT READY |
| **REL-2** | توقف و دریافت تأیید صریح مالک پیش از انتشار عمومی | §2 | VERIFIED | docs/project-management/BLOCKER_REGISTER.md | هیچ انتشار عمومی v2 انجام نشد؛ v1 قبلاً منتشر شده | ادامه کار محلی/RC مجاز |
| **GAP-1** | بررسی ≥۱۰ شکاف، انتخاب ۳ قابلیت حرفه‌ای و پیاده‌سازی کامل با UI/API/DB/E2E | §3 | PARTIAL | docs/audits/app-audit.md | ۳ قابلیت کاندید: نسخه‌بندی/اصلاح سند، مرکز گزارش کاربران، ورود لیست قیمت؛ فقط اولی بخشی پیاده شد | PRODUCT_GAP_ANALYSIS/THREE_NEW_FEATURES نوشته نشده |
| **UI-1** | ممیزی همه صفحات؛ رفع Spacing/Alignment/Overflow/SafeArea/جدول/Empty/Error/Navigation | §3 | PARTIAL | app/lib/features/auth/auth_screen.dart | صفحه ورود بازنویسی و تست شد؛ بقیه صفحات ممیزی/اسکرین‌شات نه | نیازمند امولاتور |
| **UI-2** | Design System واحد و حرفه‌ای فارسی/RTL | §3 | PARTIAL | app/lib/core/theme/*; app/lib/widgets/common.dart | توکن‌های رنگ/فاصله در v1؛ goldText/textLow جدید | DESIGN_SYSTEM.md نوشته نشده |
| **UI-3** | برای هر صفحه: اسکرین‌شات قبل/مدرک/اصلاح/امولاتور/بعد/تست عملکرد | §3 | NOT_STARTED | — | — | نیازمند امولاتور |
| **NAV-1** | Page Inventory واقعی و نقشه Navigation؛ بدون صفحه یتیم/بن‌بست | §3 | NOT_STARTED | — | — | PAGE_INVENTORY/NAVIGATION_AUDIT نوشته نشده |
| **VIS-1** | تست بصری ۴ اندازه (۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰): Overflow/RenderFlex/…؛ اسکرین‌شات امولاتور | §3 | PARTIAL | app/test/auth_layout_test.dart | auth: ۱۰ تست در ۴ اندازه+۳۲۰×۵۶۸+کیبورد+textScale ۱.۲۵ pass؛ فقط widget test، نه امولاتور | بقیه صفحات نه |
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
| **PM-1** | ساخت ۱۳ فایل docs/project-management | §5 | VERIFIED | docs/project-management/*; TODO.md | ۱۳ فایل PM + TODO ۹۱ ردیف + ماتریس ۷۳ ردیف (T0.5 `9fc050a`) | به‌روزرسانی زنده ادامه دارد |
| **PM-2** | ساختار Task با شناسه/وضعیت/مدرک/Commit؛ فقط VERIFIED تأییدشده | §5 | VERIFIED | TODO.md | هر Task: شناسه/وضعیت/مدرک/commit؛ VERIFIED فقط با اجرا + لاگ | — |
| **TEAM-1** | ≥۱۵ نقش تخصصی؛ اعلام صادقانه Multi-Agent واقعی | §5 | IN_PROGRESS | docs/project-management/AGENT_ASSIGNMENTS.md | نقش‌ها تعریف شد؛ subagentها به‌دلیل QUOTA متوقف شدند؛ صادقانه ثبت شد | ادامه به‌صورت workstream |
| **QUAL-1** | ممنوعیت گزارش‌به‌جای‌اجرا/Mock/تست ساختگی/ادعای بدون مدرک | §5 | VERIFIED | docs/audits/*.md | این سند و ماتریس فقط شواهد اجراشده را VERIFIED می‌کند | ادامه رعایت |
| **RES-1** | بدون سرویس پولی/API پولی بدون تأیید؛ اولویت رایگان/محلی | §5 | VERIFIED | — | هیچ هزینه پولی انجام نشد | ادامه رعایت |
| **REL-3** | انتشار عمومی/استقرار زنده/حذف-مهاجرت/پیام/پرداخت فقط با تأیید مالک | §5 | VERIFIED | docs/project-management/BLOCKER_REGISTER.md | OTP 1.2.0 با درخواست مستقیم مالک مستقر شد؛ v2 منتشر نشد | تأیید مالک برای استقرار v2 لازم است |
| **FINAL-1** | گزارش نهایی فارسی A–G + Blocker Register | §5 | NOT_STARTED | — | — | پس از اتمام کارها |
| **URGENT-OTP** | ارسال خودکار OTP هم ایمیل هم ربات تلگرام؛ هر دو کامل | §6 | VERIFIED | class-azin-otp-delivery.php; class-azin-admin.php | زنده: request 29/30/31 → email=sent, telegram=sent؛ ایمیل روی صندوق تست Guerrilla دریافت و کد مطابقت کرد؛ Telegram message_id 4453؛ پنل مدیر ستون «ارسال خودکار» | بهبود: صف/تایم‌اوت هم‌زمان (audit A-01) |
| **URGENT-UI-LOGIN** | رفع بیرون‌زدن صفحه ورود از پایین/Safe Zone، خط‌به‌خط | §6 | PARTIAL | app/lib/features/auth/auth_screen.dart; app/test/auth_layout_test.dart | ۱۰ تست چیدمان در ۵ اندازه+کیبورد+TextScale+خطا pass؛ commit bba4e74؛ اسکرین‌شات امولاتور نه | نیازمند تأیید بصری امولاتور |
| **URGENT-OCR-MODELS** | مدل‌های OCR قوی‌تر/حجیم‌تر و حرفه‌ای‌تر | §6 | NOT_STARTED | docs/MODELS.md | v1: tessdata_best fas/eng؛ Gemma 4 | بخشی از OCR-1/HW-3 |
| **SIZE-1** | استخراج کامل جدول‌های سایزبندی هر سه برند؛ تفکیک اینچ/میلی‌متر/سانتی‌متر؛ DN/NPS/OD؛ اختلاف‌ها | §8 | COMPLETED_UNTESTED | docs/catalog/SIZE_MASTER_TABLE.md; size_reference.json | ۹۸۷ مرجع سه برند؛ ۶۹ تست `size_engine_test.dart` پاس (commit 53e3836)؛ بازبینی مستقل نشده | نیازمند بازبینی مستقل/مقایسه با منابع چاپی |
| **SIZE-2** | جدول مرجع مرکزی سایزها با منبع/صفحه/اعتماد؛ تطبیق برند+گروه محصول | §8 | COMPLETED_UNTESTED | docs/catalog/SIZE_STANDARDIZATION_RULES.md; BRAND_SIZE_MAPPING.md | استانداردساز برند/دسته‌محور + تست‌ها؛ نیازمند تأیید مالک برای معادل‌های تجاری | بازبینی مستقل |
| **SIZE-3** | ورودی آزاد سایز (اینچ/میل/سانت/کسر/اعشار/ترکیبی/فارسی-عربی) با ابهام و چند گزینه | §8 | COMPLETED_UNTESTED | app/lib/core/services/size_engine.dart | ۶۹ تست پاس؛ ورودی مبهم چند خوانش می‌دهد؛ ۶ تست wiring جست‌وجو (688cf76) | اتصال به باقی مسیرها |
| **SIZE-4** | اتصال سایزبندی به جست‌وجو/فیلتر/انتخاب/پیش‌فاکتور/سفارشی/Excel/OCR/مقایسه/پنل/API | §8 | PARTIAL | app/lib/core/utils/catalog_search.dart; backend/wordpress-plugin/includes/class-azin-size.php | جست‌وجو/فیلتر/PDF/OCR/AI/Custom Size/API/DB متصل‌اند؛ **ورود/خروجی CSV/XLSX قیمت در PHP** (V3-15) اضافه شد: مرجع مشترک ۹۸۷ ردیفی، `size_info`/`size_review`، هشدارهای بازبینی، خروجی CSV long و round-trip؛ ۳۳۵/۳۳۵ تست PHP. E2E زندهٔ وردپرس/رندر پنل/دانلود admin-post تست نشده | بازبینی مستقل و E2E زنده |
| **SIZE-5** | مدیریت سایز سفارشی با حفظ ورودی اصلی؛ تأیید مدیر؛ عدم تبدیل خودکار | §8 | PARTIAL | size_engine.dart; docs/catalog/CUSTOM_SIZE_HANDLING.md | مدل CustomSize + وضعیت‌ها در موتور؛ مسیر تأیید مدیر در پنل/API/DB باقی | پیاده‌سازی مسیر تأیید |
| **SIZE-6** | تست‌های سایزبندی + گزارش هر برند | §8 | COMPLETED_UNTESTED | app/test/size_engine_test.dart; docs/catalog/SIZE_TEST_REPORT.md | ۶۹ تست موتور + ۶ تست جست‌وجو پاس؛ بخشی از ۳۳۹ تست Flutter | بازبینی مستقل |
| **SIZE-7** | ۵ فایل docs/catalog الزامی | §8 | VERIFIED | docs/catalog | هر ۵ فایل موجود است: SIZE_MASTER_TABLE.md، SIZE_STANDARDIZATION_RULES.md، BRAND_SIZE_MAPPING.md، CUSTOM_SIZE_HANDLING.md، SIZE_TEST_REPORT.md | — |
| **REP-1** | مرکز گزارش کاربران از همه صفحات؛ ذخیره تصویر/فایل؛ پنل مدیریت؛ تاریخچه/وضعیت/کنترل دسترسی | §9 | PARTIAL | app/lib/features/reports/report_issue_sheet.dart; backend/wordpress-plugin/includes/class-azin-reports.php | اپ+بک‌اند+پنل پیاده؛ ۵ تست ویجت + ۱۵۹ تست PHP پاس؛ E2E زنده وردپرس/دستگاه اجرا نشده (commit 0098301, 688cf76) | E2E زنده |
| **LAB-1** | آزمایشگاه نمونه تصاویر/PDF؛ Ground Truth؛ اجرای چند مدل؛ CER/WER/دقت/زمان/هزینه؛ split | §9 | PARTIAL | backend/wordpress-plugin/includes/class-azin-lab.php | جداول lab_samples/lab_runs، ground truth، split بدون نشت، benchmark runs، REST ادمین + تست PHP (0098301)؛ موتور واقعی/دیتاست ۱۰۰ نمونه هنوز نه | موتورها + دیتاست |
| **LAB-2** | اتصال گزارش‌های تأییدشده کاربران به آزمایشگاه با مجوز | §9 | PARTIAL | class-azin-lab.php; class-azin-reports.php | گارد انتقال فقط با `consent_to_dataset=1` و وضعیت resolved + تست PHP؛ انتقال E2E با گزارش واقعی اجرا نشده | E2E |
| **LAB-3** | اتصال واقعی هر دو بخش به اپ/Backend/DB/پنل + تست+مستندات | §9 | PARTIAL | اپ + class-azin-reports.php + class-azin-lab.php + class-azin-admin.php | اتصال کد کامل و تست‌های واحد/ویجت/PHP پاس؛ تست زنده روی WordPress/دستگاه انجام نشده | E2E زنده |

## یادداشت‌های صداقت

- «کامل» در معنای مالک = اجرای واقعی UI→API→DB. در این ماتریس فقط `URGENT-OTP` (ایمیل+تلگرام زنده) و چند الزام فرآیندی/قانونی `VERIFIED` هستند؛ بقیه صادقانه ناقص/انجام‌نشده ثبت شده‌اند.
- ارقام تست از اجرای واقعی ۲۰۲۶-۱۲-۲۵: `flutter test` → 318 pass (`_work/v2-audit/t1_4e/_flutter_full.txt`)، suite تمیز HEAD+PDF → 213 pass (`_work/v2-audit/t1_5/_staged_full.txt`)، PDF 28/28، T1.4a Dart 1065/1065 + PHP 2072/0 + REST 110/110، T1.4e 10/10؛ **T0.2c شمارش**: 73/73 شناسهٔ `RECEIVED_DIRECTIVES.md` ردیف دارند (`_work/v2-audit/t0_2c/count_matrix.py`)، `v2_finance_parser_test.dart` → 11 pass، `v2_invoice_revision_test.dart` → 2 pass، `auth_layout_test.dart` → 10 pass؛ `php -l` همهٔ فایل‌ها بدون خطا.
- امولاتور/دستگاه، OCR handwritten، بنچمارک موتورها، PDF مرجع، بکاپ/بازیابی و بار هنوز اجرا نشده‌اند.

- به‌روزرسانی ۲۰۲۶-۱۲-۲۶: موتور سایز (SIZE-1/2/3/6) با ۶۹ تست، اتصال جست‌وجو/انتخاب کالا (۶ تست، `v2_smart_search_test.dart`)، مرکز گزارش کاربران اپ (۵ تست `v2_report_center_test.dart`) + بک‌اند گزارش/آزمایشگاه (۱۵۹ تست PHP) افزوده شد؛ Suite Flutter **۳۳۹/۳۳۹ پاس**، analyze ۰ error (`_work/v2-audit/round13/flutter_verify.txt`). E2E زندهٔ وردپرس/دستگاه هنوز اجرا نشده است.

---

## به‌روزرسانی V3 — ۲۰۲۶-۱۲-۲۶ (Commit `a2d5bb7`)

| ردیف V3 | نیازمندی | وضعیت | شاهد |
|---|---|---|---|
| V3-01 | manifest نسخه‌بندی‌شده آپدیت (۱۱ فیلد) | VERIFIED | تست PHP (۱۳ تست V3) + `v3_update_test.dart` |
| V3-02 | فقط versionCode بالاتر / مساوی و پایین‌تر رد | VERIFIED | تست PHP + Dart |
| V3-03 | URL فقط HTTPS، حذف part نامعتبر، `download_enabled` محاسبه‌شده | VERIFIED | تست PHP + Dart |
| V3-04 | دانلود Range/resume، حفظ `.part` در قطع/لغو، سرور ۲۰۰ → restart | VERIFIED (تست خودکار) | `v3_update_test.dart` |
| V3-05 | بررسی SHA-256/حجم و حذف فایل نامعتبر + ZIP magic | VERIFIED (تست خودکار) | `v3_update_test.dart` |
| V3-06 | UI آپدیت (درصد، اعتبارسنجی، خطا، تلاش مجدد، لغو) | VERIFIED (تست ویجت) | `v3_update_sheet_test.dart` |
| V3-07 | قفل آپدیت اجباری (بدون دور زدن) | VERIFIED (تست ویجت) | `v3_update_sheet_test.dart` |
| V3-08 | تست ارتقای واقعی v1→v3 روی Emulator | BLOCKED | B-004 |
| V3-09 | رفع ریشه‌ای بریدگی چپ / Stretch overscroll | VERIFIED (تست ویجت) | `v3_shell_rtl_test.dart` |
| V3-10 | سوایپ RTL دوطرفه + هماهنگی نوار تب در ۴ اندازه | VERIFIED (تست ویجت)؛ دستگاه BLOCKED | `v3_shell_rtl_test.dart` |
| V3-11 | بررسی بصری واقعی Emulator در ۴ اندازه | BLOCKED | B-004؛ اسکرین‌شات‌های ویجت به‌روز |
| V3-12 | فیلتر سایز کاتالوگ با ابهام/سفارشی/تأیید دستی | VERIFIED | `v3_size_wiring_test.dart` |
| V3-13 | برچسب سایز PDF (سفارشی/مبهم/معادل ریاضی) | VERIFIED | `v3_size_labels_test.dart` + `invoice_pdf_service_test` |
| V3-14 | اتصال موتور سایز به OCR متن و AI JSON | VERIFIED | `v3_size_labels_test.dart` |
| V3-15 | Excel/CSV با موتور سایز (PHP) | VERIFIED (تست PHP؛ E2E زندهٔ وردپرس/دانلود تست نشده) | `backend/wordpress-plugin/includes/class-azin-size.php` + `data/size_reference.json` (کپی بایت‌به‌بایت `docs/catalog/size_reference.json`) + `class-azin-price-versions.php` + `scripts/php-unit/run.php`: **۳۳۵/۳۳۵ pass**؛ بازتولید ۹۸۷/۹۸۷ ردیف مرجع (کلید/نوع/واحد اندازه‌گیری/اعتماد/وضعیت/پرچم/قطعات)؛ ابهام/سفارشی هرگز خودکار نگاشت نمی‌شود؛ تبدیل ریاضی/نزدیکی اسمی/بازه «نیازمند تأیید»؛ parity CSV↔XLSX؛ خروجی CSV با raw+normalized+flags و round-trip؛ بدون migration |
| V3-16 | Release Notes + نسخه `3.0.0+4` + امضا با keystore قبلی | VERIFIED | `RELEASE_NOTES_3.0.0.md`، APK/AAB، `apksigner` |
| V3-17 | انتشار زنده / manifest روی سایت / GitHub Release | BLOCKED (تأیید مالک) | B-003 |

> **به‌روزرسانی ۲۰۲۶-۱۲-۲۸ (T2.3d / V3-15):** موتور سایز PHP روی مسیر قیمت CSV/XLSX/متن چسبانده‌شده و خروجی CSV admin-post اضافه شد؛ جزئیات قرارداد در `docs/API_CONTRACT.md` بخش «Size normalisation (PHP size engine)» و نتایج در `docs/testing/V3_TEST_REPORT.md` بخش ۶.۱. **تست‌نشده:** E2E زندهٔ وردپرس (رندر پنل/نونس admin-post/دانلود)، ذخیره‌سازی واقعی DB (create_payload)، XLSX خروجی واقعی Excel و Playwright. هیچ migration یا bump نسخه‌ای انجام نشد (DB `2.3.0`، افزونه `2.0.0`).

---

## به‌روزرسانی نهایی V3 — ۲۰۲۶-۱۲-۲۸ (Commit `dd9616f`، Tag `v3.0.0`)

| ردیف | نیازمندی | وضعیت نهایی | شاهد |
|---|---|---|---|
| V3-08 | تست ارتقای واقعی v1→v3 روی Emulator | **VERIFIED** (امولاتور x86_64؛ گوشی arm64 واقعی NOT TESTED) | GitHub Actions run `52307344202` — UI 24 PASS/Shell 7 PASS؛ [`evidence/v3-upgrade-e2e-20261228`](../testing/evidence/v3-upgrade-e2e-20261228/README.md) |
| V3-09 | رفع ریشه‌ای بریدگی چپ / Stretch overscroll | **VERIFIED** | `AzinScrollBehavior` + تست‌های RTL/سطوح؛ [`UI_UX_AUDIT_V3.md`](../ui/UI_UX_AUDIT_V3.md) |
| V3-10 | سوایپ RTL دوطرفه + هماهنگی نوار تب در ۴ اندازه | **VERIFIED** (تست ویجت ۴ اندازه + ناوبری واقعی امولاتور) | `v3_shell_rtl_test.dart` ۲۲/۲۲، `v3_swipe_visual_test.dart` ۴/۴ |
| V3-11 | بررسی بصری امولاتور در ۴ اندازه | **PARTIAL** — ۴ اندازه با رندر واقعی Flutter (flutter_tester/PNG) پوشش دارد؛ امولاتور واقعی برای مسیر ارتقا اسکرین‌شات دارد، نه همهٔ صفحات در ۴ اندازه | `docs/screenshots/**` + شواهد E2E؛ محدودیت در FINAL_ACCEPTANCE |
| V3-15 | Excel/CSV با موتور سایز (PHP) | **VERIFIED (تست واحد)** — E2E پنل/دانلود زنده NOT TESTED | PHP 349/349؛ `class-azin-size.php`، `scripts/php-unit/run.php` |
| V3-16 | Release Notes + نسخه `3.0.0+4` + امضا با keystore قبلی | **VERIFIED** | `RELEASE_NOTES_3.0.0.md`، CI/Release artifact، `apksigner` (گواهی v1) |
| V3-17 | انتشار زنده / manifest روی سایت / GitHub Release | **VERIFIED** (Release workflow `52311429349`؛ جزئیات در FINAL_ACCEPTANCE) | live `/app/update` build 4؛ GitHub Release `v3.0.0` |
| V3-18 | پردازش تصویر واقعی از اپ تا OpenCode Go + انتخاب مدل (الزام جدید مالک) | **VERIFIED (API/زنده + تست‌های اپ)**؛ اسکن روی دستگاه واقعی NOT TESTED | live `POST /ai/extract` ۲۰۰ با DeepSeek V4.1 Flash؛ ۶ تست `v3_ai_remote_test`؛ [`V3_VISION_BENCHMARK.md`](../ocr/V3_VISION_BENCHMARK.md) |
| V3-19 | مرکز گزارش: ورودی همهٔ صفحات کلیدی، ارسال OCR، رضایت strict، حذف فیلد داخلی | **VERIFIED** (تست/ممیزی؛ E2E کامل پنل گزارش NOT TESTED) | `report_issue_sheet.dart`، `class-azin-reports.php`، ممیزی مستقل |
| V3-20 | آزمایشگاه OCR: بارگذاری نمونه، اجرای خودکار مدل، CER/WER خودکار، مقایسهٔ تجمعی | **PARTIAL / باز** | ثبت دستی GT/run و split موجود؛ اجرای خودکار/بارگذاری ادمین پیاده نشده |
| V3-21 | استقرار زنده بک‌اند + مهاجرت DB + حفظ داده | **VERIFIED** | plugin 2.0.0/DB 2.3.0 روی `mohsenfathiai.ir`؛ ۳ کاربر و ۵ OTP حفظ شد؛ بکاپ DB |
