# TODO — نسخهٔ ۲ پیش‌فاکتور (پرامپت واحد، نسخه ۲)

> سند زنده. هر کار: شناسه، نیازمندی، وابستگی، معیار پذیرش، تست، مدرک، Commit، وضعیت.
> وضعیت‌ها: `NOT_STARTED`، `IN_PROGRESS`، `FAILED`، `BLOCKED`، `COMPLETED`، `VERIFIED`. **فقط `VERIFIED` تیک می‌خورد** (= با اجرای واقعی و مدرک ثبت‌شده تأیید شده). `COMPLETED` یعنی کد/کار انجام شده ولی بازبینی مستقل/اجرای دوباره نشده.
> وضعیت اولیه در ۲۰۲۶-۱۲-۲۵ فقط بر پایهٔ مدرک اجراشدهٔ همین نشست (نه ادعای نشست‌های قبل) تعیین شده است.
>
> **به‌روزرسانی ۲۰۲۶-۱۲-۲۸ (V3):** این فایل تاریخچهٔ برنامه‌ریزی V2 است و برای وضعیت نهایی V3 معتبر نیست. وضعیت نهایی V3 در [`docs/project-management/FINAL_ACCEPTANCE_REPORT.md`](docs/project-management/FINAL_ACCEPTANCE_REPORT.md)، ماتریس نهایی در انتهای [`docs/project-management/REQUIREMENTS_MATRIX.md`](docs/project-management/REQUIREMENTS_MATRIX.md) و شواهد تست در [`docs/testing/V3_TEST_REPORT.md`](docs/testing/V3_TEST_REPORT.md) ثبت شده است. موارد باز صریح: آزمایشگاه OCR (بارگذاری/اجرای خودکار مدل/CER-WER)، امضای manifest، تست گوشی arm64 واقعی، E2E پنل CSV/XLSX.

## شمارش (زنده)

| وضعیت | تعداد |
|---|---:|
| VERIFIED | 17 |
| COMPLETED | 14 |
| PARTIAL | 1 |
| IN_PROGRESS | 6 |
| FAILED | 0 |
| BLOCKED | 2 |
| NOT_STARTED | 51 |
| **جمع** | **91** |

> شمارش با اسکریپت از روی خود جدول‌ها (`_work/v2-audit/t1_2d/_count_todo.py`، ۱۴۰۵/۱۰/۰۴)؛ شمارش قبلی (۱۰۶) با ردیف‌ها هم‌خوان نبود.

## مرحله ۰ — ممیزی

| ID | نیازمندی | وابستگی | معیار پذیرش | تست | مدرک | Commit | وضعیت |
|---|---|---|---|---|---|---|---|
| T0.1a | اجرای واقعی نسخهٔ فعلی: `flutter test` کامل روی working tree | — | خروجی «All tests passed» + تعداد | `flutter test --no-pub --reporter expanded` | `_work/v2-audit/flutter_test_baseline.log` → ۲۸۹ pass، ۹۹s | bbb3c52 (HEAD) + working tree | VERIFIED |
| T0.1b | بازاجرای استخراج آذین/نیوپایپ از PDF رسمی و مقایسهٔ ساختاری با JSON مخزن | — | ۰ قلم تغییر | `extract_brand.py azin/newpipe` + diff ساختاری | `_work/v2-audit/pricing_reextract.log`، `_work/v2-audit/reextract/` → ۲۶۹+۵۵۱ قلم یکسان | bbb3c52 | VERIFIED |
| T0.1c | `verify_catalogs.py` سبز + SHA-256 PDFهای منبع تأیید | — | exit 0 | `verify_catalogs.py` | همان لاگ → «All pricing checks passed» | bbb3c52 | VERIFIED |
| T0.1d | تشخیص علت شکست CI آخر (`51635749199`) | — | علت مستند | لاگ job از API | ۴۲۹ Maven Central (موقتی، نه باگ کد) | — | VERIFIED |
| T0.1e | ممیزی کد/پنل/CI/مستندات و فهرست نقص‌ها (UI→API→DB، Mock/Placeholder) | — | گزارش با شواهد | بازبینی دستی + اسکریپت | — | — | IN_PROGRESS |
| T0.1f | نسخهٔ زندهٔ بک‌اند و پلاگین ثبت شود | — | عدد نسخه + health | GET health | `azin/v1/health` → `plugin_version 1.2.0`، `api_version 1` | — | VERIFIED |
| T0.2a | GOAL.md ساخته شود | — | فایل موجود | — | `docs/project-management/GOAL.md` | این commit | COMPLETED |
| T0.2b | TODO کامل (این فایل) | — | همهٔ بندهای پرامپت پوشش داده شود | — | این فایل | این commit | COMPLETED |
| T0.2c | REQUIREMENTS_MATRIX با تک‌تک نیازمندی‌های پرامپت ۲ | T0.2b | هر بند §۵–§۱۴ ردیف داشته باشد | شمارش | `REQUIREMENTS_MATRIX.md` | **شمارش با اسکریپت** (`_work/v2-audit/t0_2c/count_matrix.py`): منبع `RECEIVED_DIRECTIVES.md` ۹ بند / ۷۳ شناسه؛ ماتریس **۷۳/۷۳ ردیف، ۰ missing**. §۷ (شکاف‌های اسناد پایه) شناسه ندارد → BLOCKER-001/002 در BLOCKER_REGISTER. ردیف‌های تأییدشدهٔ امروز روی نسخهٔ HEAD (۷ ستون) به‌روز شد (P0-2→BLOCKED، P1-5، FIN-1→VERIFIED، FIN-2→VERIFIED، PDF-1، UX-1، EVID-1، PM-1/2)؛ خلاصهٔ وضعیت **از خود جدول بازشماری** شد: VERIFIED 9 / IN_PROGRESS 1 / PARTIAL 20 / NOT_STARTED 42 / BLOCKED 1 = 73. نسخهٔ ۴ستونهٔ نشست قبل (حذف ستون وضعیت/شواهد) دور ریخته شد. **معیار «§۵–§۱۴»** به پرامپت اصلی اشاره دارد که `MASTER PROMPT` یافت نشد (BLOCKER-001) → بندهای آن قابل شمارش نیست | `REQUIREMENTS_MATRIX.md` | IN_PROGRESS (۷۳/۷۳ نسبت به منبع موجود؛ §۵–§۱۴ = BLOCKED-001) |
| T0.3 | اسکن Secret کل تاریخچه + آرتیفکت‌های عمومی + فهرست چرخش کلیدها | — | گزارش با مقادیر ماسک‌شده | `scripts/security/secret-scan.mjs` | `docs/audits/secret-scan-2026-12-25.md`: CRITICAL 0 · HIGH 0 · MEDIUM 8 (۲ tracked = placeholder عمومی `…789`؛ ۶ فقط در تاریخچه) · INFO 109. HEAD و `backend/dist/azin-proforma-api.zip` پاک‌شده (`864f870`)، نصب ZIP روی WP local تأیید شد (۲۴ فایل، ۰ hit). **تاریخچهٔ گیت باز است → D-013 (WAITING_OWNER: rewrite + چرخش کلید F-10)** | `864f870`، `c38fbe8` | COMPLETED (تاریخچه → مالک) |
| T0.4 | ثبت بلاکرها/ریسک‌ها و تصمیم‌های نشست | — | فایل‌های DECISIONS و RISKS | — | `docs/project-management/DECISIONS.md` (D-001…D-016)، `RISKS_AND_BLOCKERS.md` (B-001…B-016)، `BLOCKER_REGISTER.md` به‌روز | این commit | COMPLETED |
| T0.5 | commit مستندات مرحلهٔ ۰ + push | T0.2a,b، T0.4 | SHA ثبت | `git log` | `9fc050a` (main == origin/main): DECISIONS D-001…D-016، RISKS B-001…B-016، BLOCKER_REGISTER، GOAL.md؛ کنترل کلید قبل از commit = ۰ hit (فقط run id های Actions و placeholder عمومی) | `9fc050a` | COMPLETED |

## مرحله ۱ — هستهٔ پیش‌فاکتور

| ID | نیازمندی | وابستگی | معیار پذیرش | تست | مدرک | Commit | وضعیت |
|---|---|---|---|---|---|---|---|
| T1.1a | نصب تازهٔ APK روی دستگاه/امولاتور | T0.x | `adb install` موفق، لاگ بدون FATAL | adb + logcat | **APK آزمایشی از CI run 51758482441 (commit `1256ac8`)**: `app-release.apk` 75,336,203 بایت، SHA-256 `f3efe096392ce8425606cad55387364ab811667a62cd32cd07d9163a09dd56b2` (== SHA256SUMS.txt CI، MATCH)، AAB `83e3ab53…cba1` MATCH؛ `apksigner verify` → v2 معتبر، cert `CN=Azin Proforma` SHA-256 `ee5ae5a9…f4f6`؛ `ir.mohsenfathiai.azin_proforma` v1.0.0 (2)، minSdk 30 / targetSdk 36، فقط `arm64-v8a`، Vazirmatn ×۵. کپی: `_work/v2-audit/apk/app-release-1256ac8.apk`. `_work/v2-audit/emu/` (job `pwsh-c7ac4e59e8da4ab1`: بوت TCG `ANDROID_I_WANT_MY_TCG=yes`، ۳۷ دقیقه، qemu CPU=0s، `emulator-5554 offline`، kill شد؛ `-accel-check`: «hypervisor driver is not installed») | — | BLOCKED (B-004: APK فقط arm64 است و امولاتور x86_64 API 30 آن را نصب نمی‌کند؛ بدون hypervisor. CPU VT/SLAT=True؛ AEHD driver نصب نیست؛ Windows HypervisorPlatform خاموش؛ شل non-admin؛ `dl.google.com/android/repository/*` و `/cli/*` همه ۴۰۴ → نصب AEHD از این شبکه ممکن نیست) |
| T1.1b | ورود با موبایل و OTP (روش واسطهٔ مدیر) | T1.1a | نشست معتبر | E2E | — | — | NOT_STARTED |
| T1.1c | Rate limit/قفل OTP؛ نشست دارای انقضا | T1.1b | تست منفی | API (local) + E2E | `_work/v2-audit/t1_1c/_run1.txt` + `_run2_repeat.txt` → **۱۸/۱۸ ×۲** روی WP local (کد یک‌بارمصرف: verify دوم 401؛ ۵ کد غلط → `attempts_remaining` 4,3,2,1 سپس 410 و قفل ردیف؛ کد درست پس از قفل → 410؛ ردیف منقضی + کد درست → 410؛ درخواست ۴م → 429 + `Retry-After` 592 header==body؛ `/auth/me` بدون/با توکن جعلی → 401؛ logout → توکن قبلی 401) — `scripts/wp-local/t1_1c_otp_lockout_local.mjs`. **E2E روی دستگاه و انقضای ۶۰ روزهٔ توکن: NOT TESTED** | — | COMPLETED |
| T1.2a | آذین/نیوپایپ: تطبیق قیمت/کد با PDF رسمی (منبع/صفحه/تاریخ) | — | ۱۰۰٪ ردیف‌ها | T0.1b | ✓ | bbb3c52 | VERIFIED |
| T1.2b | ایران اتصال PL1405-08: استخراج با page/column، بازبینی تصویری، checksum هر جدول | — | ۰ عدد حدسی؛ needs_review مستند | `scripts/pricing/extract_iran_ettehad.py` + `verify_catalogs.py` | `_work/v2-audit/ie/verify_report.txt` → ۱۶۷ variant، ۳۴۳ سلول، ۵۹ ستاره، checksum PASS، header self-check ۱۱/۱۱، ۸۱۷/۸۱۷ span، ۴۰۲/۴۰۲ سلول rawdict==text، بازتولیدپذیر. **بازبینی تصویری: NOT TESTED** (مدل بدون vision؛ Tesseract نیست) | `9ece4b5` | COMPLETED |
| T1.2c | diff گزارش PL1405-08 در برابر PL1405-02 | T1.2b | همهٔ ردیف‌ها matched یا flag | `scripts/pricing/diff_ie_versions.py` + `ie_ratio_check.py` | `_work/v2-audit/ie/PL1405-08_vs_PL1405-02-diff.md/.json` → ۱۶۷/۱۶۷ matched، added=0 removed=0، ۳۴۰ تغییر، star↔price=6، ۴ outlier از لایهٔ متن PDF تأیید (خطای لیست قدیم) | `9ece4b5` | VERIFIED |
| T1.2d | افزودن PL1405-08 به‌عنوان **نسخهٔ جدید** (پس از رفع «بلاکر تأیید» توسط خودمختاری مالک) | T1.2b,c | نسخه منتشر در DB پنل؛ PL1405-02 حفظ | import + REST واقعی روی WP ایزولهٔ local (127.0.0.1:8099، SQLite، PHP 8.3) | `_work/v2-audit/t1_2d/_run6_final.txt` + `_run7_repeat.txt` → **۳۸/۳۸ ×۲** (OTP admin واقعی، 403/429، preview، create 201، dup 409، publish، `/catalog` از DB = PL1405-08 با ۴۰۲/۴۰۲ سلول == JSON، delete 409، rollback، delete)؛ **از نسخهٔ داخل مخزن `_run8_repo_copy.txt` + `_run9_repo_final.txt` → ۳۸/۳۸ ×۲** (`scripts/wp-local/`)؛ `scripts/php-unit/run.php` ۱۲۰/۱۲۰. **روی سایت زنده: نیازمند تأیید مالک — اجرا نشد** | `140b77a` + `92d3e39` | VERIFIED |
| T1.3a | جست‌وجوی دقیق کد و نام (سه برند) | — | ۲۰ کوئری طلایی | تست مستقل (Python oracle → fixture JSON) | `app/test/fixtures/t1_3a_golden_search.json` (۲۰ کوئری، oracle مستقل `_work/v2-audit/t1_3/golden_search_oracle.py`)، `t1_3a_golden_search_test.dart` ۹/۹ پاس؛ کل suite Flutter ۳۰۴/۳۰۴ (`t1_3/_flutter_full.txt`)؛ CI `807a039`→format در `80ab7ea`؛ CI سبز روی `c38fbe8` (run 51772861059) | `807a039` + `80ab7ea` | VERIFIED |
| T1.3b | ساخت پیش‌فاکتور ۱۰ قلمی از سه برند در UI | T1.3a | سند ذخیره/صدور | E2E | — | — | NOT_STARTED |
| T1.3c | تخفیف درصدی/مبلغی، حمل، مالیات | T1.3b | محاسبهٔ مستقل برابر | تست مستقل + parity PHP | `app/test/fixtures/t1_3c_totals.json` ۳۱ سناریو از قیمت‌های واقعی PL1405-08، oracle مستقل Python (`t1_3/totals_oracle.py`)؛ Dart ۶/۶ پاس (`t1_3/_t1_3c_run1.txt`)؛ همان ۳۱ سناریو روی helpers واقعی پلاگین = ۳۱/۳۱ (`t1_3/_t1_3c_php_parity.json`)؛ **UI روی دستگاه: NOT TESTED (B-004)** | `807a039` + `80ab7ea` | VERIFIED (محاسبات) |
| T1.4a | محاسبات Decimal/BigInt؛ سیاست گردکردن مستند؛ اپ = بک‌اند | — | ۰ اختلاف روی ۱۰۰۰ مورد تصادفی | تست متقاطع (۳ موتور) | oracle مستقل Python با `fractions.Fraction` و نیم‌بالا floor-based (الگوریتم متفاوت از پیاده‌سازی) → `app/test/fixtures/t1_4a_cross_totals.json` (۱۰۰۰ تصادفی seed 20261225 + ۶۵ مرزی = ۱۰۶۵). **Dart** `InvoiceTotals.calculate`: ۱۰۶۵/۱۰۶۵ + bps ۱۰۶۵/۱۰۶۵ (`t1_4a_cross_totals_test.dart` ۶/۶؛ suite کامل ۳۱۰/۳۱۰). **PHP** helpers واقعی + مسیر واقعی `prepare_invoice` (`t1_4a_cross_totals_php.php`): ۲۰۷۲ PASS / ۰ FAIL، ۵۸ رد قراردادی. **REST واقعی** WP local (`t1_4a_cross_totals_rest_local.mjs`): ۱۱۰ مورد = ۱۱/۱۱ PASS، ۰ اختلاف؛ هر سه ×۲ تکرار. شواهد `_work/v2-audit/t1_4a/`. سیاست گردکردن: پول = تومان صحیح؛ تخفیف درصدی = نیم‌بالا روی `S×p/100`؛ مالیات = نیم‌بالا روی `taxable×bps/10000`، bps = گردکردن نیم‌بالا درصد به ۲ اعشار؛ **اختلاف سیاست ورودی (نه محاسبه)**: سرور quantity اعشاری می‌پذیرد (`1.5×1000=1500`)، اپ فقط int؛ سرور qty=0/tax<0/tax>100/shipping<0 را ۴۰۰ می‌دهد، اپ clamp می‌کند → B-017 | `be8a908` + این commit | VERIFIED (محاسبات؛ اپ = بک‌اند) |
| T1.4b | Snapshot قیمت/مشخصات هنگام صدور | — | تغییر لیست، سند را عوض نکند | تست واقعی روی WP local (REST + DB خام) | `scripts/wp-local/t1_4_invoice_integrity_local.mjs` → **۵۶/۵۶ ×۲** (`_work/v2-audit/t1_4/_run8_final.txt`, `_run9_final.txt`): انتشار لیست PL1405-09 پس از صدور → SHA-256 `items_json`/`meta_json`/جمع‌ها بدون تغییر؛ سند جدید لیست جدید را ارجاع می‌دهد؛ پیش‌نویس هنگام صدور لیست جاری را فریز می‌کند. **باگ واقعی رفع شد**: snapshot از لیست bundled پیش‌فرض (PL1405-02) گرفته می‌شد نه لیست مشتری (PL1405-08) → کنترل منفی HEAD = ۴۹/۵۶ (`_run7_negative_control_HEAD.txt`) | `be8a908` | VERIFIED (بک‌اند) |
| T1.4c | سند صادرشده تغییرناپذیر؛ اصلاح = نسخهٔ جدید | — | PATCH رد شود | تست API (واقعی) | همان اسکریپت: PATCH/PUT/DELETE روی سند صادرشده → ۴۰۹ `azin_invoice_locked`، ردیف byte-identical بعد از ۵ نوشتن ردشده؛ revise → `-R2` (revision=2، supersedes، ریشهٔ یکسان)، **سند اصلی SHA یکسان**؛ revise از نسخهٔ superseded → ۴۰۹؛ پیش‌نویس قابل ویرایش، صدور → lock؛ جعل revision/number ممکن نیست. اپ: `app/test/v2_invoice_revision_test.dart` پاس (در suite ۳۰۴) | `be8a908` | VERIFIED (بک‌اند) |
| T1.4d | شمارهٔ یکتا، تاریخ اعتبار، جلوگیری از صدور تکراری (idempotency) | — | دو کلیک = یک سند | تست API (واقعی) | همان اسکریپت: POST دوباره با همان `Idempotency-Key` → همان id + header `Idempotency-Replayed: true`، **۱ ردیف**؛ همان کلید + بدنهٔ متفاوت → ۴۰۹ `azin_idempotency_conflict`؛ کلید نامعتبر → ۴۰۰؛ شماره سروری `AZ-YYYYMMDD-NNNN` (NNNN = id)، شمارهٔ کلاینت نادیده گرفته می‌شود، دو سند دو شماره | `be8a908` | VERIFIED (بک‌اند) |
| T1.4e | پیش‌نویس آفلاین + همگام‌سازی | T1.4a | آفلاین ذخیره، آنلاین ارسال | تست | **نقص واقعی**: `saveInvoice` هیچ ذخیرهٔ آفلاینی نداشت → پیش‌نویس آفلاین از دست می‌رفت. اصلاح: صف پایدار `azin.pending_invoices.v1` (`PendingInvoice`: key/draft/queuedAt/ownerId/lastError/attempts)؛ سند جدید + خطای network → صف + `InvoiceQueuedOffline` (پیام «روی دستگاه ذخیره شد»)؛ ویرایش سند موجود → همان خطای سرور؛ `syncPendingInvoices` با **همان Idempotency-Key** (۲۰۱ → حذف از صف، ۴xx → می‌ماند با lastError، network/5xx/429 → توقف)، گارد double-sync، **scope مالک** (حساب دیگر ارسال نمی‌شود)، بنر `PendingInvoicesBanner`. تست: `t1_4e_offline_queue_test.dart` (۸) + `v2_invoice_revision_test.dart` به‌روزشده → **۱۰/۱۰ PASS در worktree تمیز با فقط فایل‌های همین commit** (`_work/v2-audit/t1_4e/_staged_tests.txt`)؛ suite کامل working tree ۳۱۸/۳۱۸؛ format 0 changed؛ analyze ۰ error. روی گوشی واقعی: NOT TESTED (B-004). نبودِ ذخیرهٔ آفلاین = B-018 (رفع شد) | `68b8b52` | VERIFIED (منطق؛ بدون دستگاه) |
| T1.5a | PDF: فونت Embedded، فارسی+لاتین، جدول چندصفحه‌ای بدون نصف‌شدن ردیف | — | ۳۰ ردیف، بدون بریدگی | تست + رندر | سرویس از نشست‌های قبل بازنویسی شده بود ولی تست/commit نشده (B-016) → این نشست فقط تأیید مستقل. تست Syncfusion: `invoice_pdf_service_test.dart` ۲۸/۲۸ (۱۰۰ ردیف چندصفحه‌ای، هر ردیف یک‌جا، فونت embedded، bidi، آرشیاو، legacy، draft). **تأیید مستقل PyMuPDF (بدون Dart)**: ۶ PDF × ۴۸ صفحه → ۷۱/۷۱ ساختاری (A4، ۴ زیرمجموعهٔ Vazirmatn embedded ۳–۱۵KB، متن فارسی روی هر صفحه؛ long100=۸ صفحه، long500=۳۵)؛ ۱۰۰ شمارهٔ ردیف هر کدام دقیقاً یک‌بار (۱–۹ … ۹۸–۱۰۰) بدون gap؛ header/table-header/footer روی هر صفحه؛ **oracle مستقل Fraction**: جمع ۱۰۰ ردیف = ۲۹۴٬۴۹۰٬۷۵۰ == عدد چاپ‌شده (فارسی+لاتین)؛ هر ۶۳ مبلغ ردیف / ۹ قیمت / ۷ تعداد در PDF به همان تعداد؛ **رندر ماشینی** ۴۸ صفحه: ۰ صفحهٔ خالی، ۰ overflow در حاشیهٔ ۸mm، PNG در `_work/v2-audit/t1_5/render/`. worktree تمیز با فقط ۳ فایل: suite ۲۱۳/۲۱۳، format ۵۸ فایل ۰ تغییر | `a777496` | VERIFIED (تست + رندر ماشینی؛ بازبینی بصری انسانی = NOT TESTED، D-016) |
| T1.5b | PDF: سربرگ، شمارهٔ صفحه، لوگو، مهر، امضا، QR، A4 | T1.5a | چک‌لیست کامل | تست + بازبین بصری | تست ✓ (سربرگ snapshot، «صفحه N از M»، جای مهر/امضا برچسب‌دار بدون تصویر جعلی، QR با finder pattern معتبر، A4؛ تأیید مستقل PyMuPDF همان‌ها را می‌بیند). بازبین بصری ✗: مدل بدون vision (D-016) → PNGهای رندر در `_work/v2-audit/t1_5/render/` برای بازبینی مالک. QR decode با اسکنر خارجی هم NOT TESTED | `a777496` | IN_PROGRESS (تست ✓ / بازبینی بصری انسانی باقی‌مانده) |
| T1.5c | مقایسهٔ موتور PDF فعلی با PDFCN و جایگزین‌ها | — | جدول تصمیم | پژوهش + نمونه | `docs/PDF_ENGINE_COMPARISON.md` | — | NOT_STARTED |
| T1.5d | آزمون PDF روی Android، Windows، مرورگر | T1.5b | باز شدن در هر سه | دستی | اسکرین‌شات | — | BLOCKED (B-004 برای Android؛ Windows/مرورگر = اجرای دستی توسط مالک) |
| T1.6a | اشتراک/چاپ/کپی پیش‌فاکتور | T1.5b | مسیر کامل | تست widget (مرز پلاگین) + E2E دستگاه | `app/test/t1_6a_share_print_copy_test.dart` — ۶ تست widget روی **صفحهٔ واقعی** `InvoicePreviewScreen`، assert در مرز پلاگین (SharePlatform، `PrintingPlatform.layoutPdf`، کانال Clipboard): (۱) منوی بیشتر ← «کپی متن خلاصه» ← Clipboard == متن اشتراک (شماره/خریدار/جمع/اعتبار/pdfUrl/برند) + snackbar؛ (۲) اشتراک بدون فایل → fallback Clipboard + «متن پیش‌فاکتور کپی شد.»؛ (۳) اشتراک با PDF واقعی → share sheet: دقیقاً ۱ `XFile` با `mimeType=application/pdf` + subject + text، بدون fallback؛ (۴) share sheet خطا بدهد → fallback (attempts==1، calls==0) — **B-019** ثبت شد؛ (۵) چاپ با PDF واقعی → `layoutPdf(name= pishfactor-<num>.pdf)` با bytes == bytes فایل؛ (۶) چاپ وقتی سرویس PDF فایل نمی‌سازد → «فایل PDF آماده نیست.» و `layoutPdf` صدا نمی‌شود. **۸/۸ (۶ T1.6a + ۲ T1.6b) در ۸ ثانیه**؛ worktree تمیز (HEAD + فقط این فایل‌ها) **۲۲۱/۲۲۱** (`_work/v2-audit/t1_6a/staged_full_t16b.txt`)، `dart format` ۰ تغییر، analyze ۰ error. یافته‌های هارنس: `SharePlus.instance` یک `static final` است که `SharePlatform.instance` را در اولین دسترسی یک‌بار capture می‌کند (fake باید در `setUpAll` نصب شود)؛ `SharedPreferences` باید قبل از هر `getInstance()` mock شود وگرنه flutter_tester hang می‌کند. **share sheet/دیالوگ چاپگر/واتساپ روی دستگاه: NOT TESTED (B-004)** | `aafe809` + `6bfd8e4` | VERIFIED (منطق در مرز پلاگین؛ دستگاه NOT TESTED) |
| T1.6b | بستن اپ و بازکردن از تاریخچه | T1.5b | سند همان snapshot | تست widget + E2E دستگاه | کد production (`_showHistory` در `invoice_preview_screen.dart`): منوی بیشتر ← «تاریخچه نسخه‌ها» ← `fetchInvoiceHistory(id)` ← sheet فقط‌خواندنی («تاریخچه نسخه‌های سند»). تست widget (`t1_6a_share_print_copy_test.dart`، همان فایل): (۷) `fetchInvoiceHistory` دقیقاً ۱ بار با id سند؛ sheet باز می‌شود؛ زنجیرهٔ نسخه **جدیدترین اول** (R2 بالای R1)؛ برچسب «نسخه N • صادرشده/پیش‌نویس • جمع • نسخه جاری» روی سند جاری؛ (۸) خطای API (ApiException 500) → پیام سرور به‌صورت snackbar خطا، sheet باز نمی‌شود. **۲/۲** (در همان ۸/۸)، worktree تمیز ۲۲۱/۲۲۱. **شکاف واقعی**: sheet فقط نمایش می‌دهد — **tap روی نسخهٔ قدیمی برای بازکردن آن پیاده نشده است** (GlassCard بدون `onTap`)؛ «بستن اپ و بازکردن از تاریخچه» به‌معنای E2E (kill ← reopen ← همان snapshot) روی دستگاه نیز NOT TESTED (B-004) | `224e19d` | PARTIAL (نمایش تاریخچه VERIFIED؛ tap-to-open پیاده نشده؛ E2E دستگاه NOT TESTED) |
| T1.6c | مسیر آزمون کامل مرحله ۱ روی دستگاه | T1.1…T1.6b | همهٔ گام‌ها | E2E | ویدیو/اسکرین‌شات | — | NOT_STARTED |
| T1.6d | گزارش مرحله ۱ + APK آزمایشی + چک‌لیست گوشی + **توقف برای تأیید** | T1.6c | گزارش فارسی | — | `docs/project-management/STAGE1_REPORT.md` (فارسی): APK آزمایشی از CI `82ac87f` (run 51811795583، artifact 17858847118) — `app-release.apk` ۷۵٬۴۶۷٬۳۵۹ بایت، **SHA-256 `a1928fd554b30faf006bd38ce7249c4866d4a09ce0d235c14fe67d0863da1f08`** (== SHA256SUMS)، AAB `fd8025ea…1fb4` (==)، `apksigner` v2 معتبر، cert `CN=Azin Proforma` SHA-256 `ee5ae5a9…f4f6` (همان cert نسخهٔ ۱۲۵۶ac8)، package `ir.mohsenfathiai.azin_proforma` v1.0.0 (2)، minSdk 30 / targetSdk 36، فقط `arm64-v8a`؛ لاگ `_work/v2-audit/apk/STAGE1_APK_82ac87f.txt`. **نسخه/-versionCode بامپ نشده** (هنوز 1.0.0+2 — شامل T1.4a/e و T1.5a ولی شمارهٔ نسخه تفاوتی ندارد). گزارش شامل: جدول ۲۳ ردیف مرحلهٔ ۱ با وضعیت، ماتریس تأیید مستقل، فهرست باقی‌مانده، چک‌لیست گوشی برای مالک، تصمیم‌های لازم. APK پس از commit‌های T1.6a/b (`224e19d`) دوباره ساخته نشده — کد production این commit‌ها فقط تست است، APK `82ac87f` همان کد runtime را دارد | این commit | COMPLETED (گزارش + APK + چک‌لیست؛ توقف شماره ۱ — انتظار تأیید مالک) |

## مرحله ۲ — کاتالوگ و موتور سایز

| ID | نیازمندی | وابستگی | معیار پذیرش | تست | مدرک | Commit | وضعیت |
|---|---|---|---|---|---|---|---|
| T2.1a | مدیریت نسخه‌های لیست قیمت (ایمپورت Excel/CSV/PDF/تصویر، پیش‌نمایش تغییرات غیرعادی، تأیید، انتشار، تاریخچه، بازگشت) | T1.2d | چرخهٔ کامل در پنل | E2E پنل | — | — | NOT_STARTED |
| T2.1b | فیلدهای کاتالوگ: دستهٔ نامحدود، نام، کد، ابعاد، جنس، استاندارد، تصویر، واحد فروش، تبدیل واحد، حداقل سفارش | — | مدل + UI + API | تست | — | — | NOT_STARTED |
| T2.1c | تفکیک قیمت کارخانه/خرید/فروش؛ قیمت خرید فقط نقش مجاز | — | ۴۰۳ برای غیرمجاز | تست امنیت | — | — | NOT_STARTED |
| T2.1d | موجودی بدون منبع معتبر = «نامشخص» | — | UI/API | تست | — | — | NOT_STARTED |
| T2.1e | افزودن برند جدید بدون تغییر کد | — | برند چهارم آزمایشی از پنل | E2E | — | — | NOT_STARTED |
| T2.2 | استخراج همهٔ سایزهای همهٔ کاتالوگ‌ها (برند، گروه، کد، متن اصلی، نوع اندازه، DN/NPS/OD، استاندارد، منبع، صفحه، تأیید) | T1.2b | جدول مرجع + گزارش پوشش هر برند | اسکریپت | `docs/catalog/SIZE_MASTER_TABLE.md`، `SIZE_STANDARDIZATION_RULES.md`، `size_reference.json` (۹۸۷ مرجع، سه برند)؛ ۶۹ تست `app/test/size_engine_test.dart` پاس | 53e3836 | COMPLETED |
| T2.3a | پارسر ورودی آزاد: «یک اینچ»، `1"`، «۲.۵ سانت»، `25mm`، `3/4`، `20×1/2`، «25 به 20»، ارقام فارسی/عربی/لاتین | T2.2 | ≥۶۰ مورد طلایی | تست واحد | ۶۹ تست `app/test/size_engine_test.dart` پاس (فارسی/عربی/لاتین، کسر، ترکیبی، بازه، مبهم) | 53e3836 | COMPLETED |
| T2.3b | جداسازی تبدیل ریاضی از معادل تجاری؛ تطبیق وابسته به برند/گروه؛ حفظ اختلاف برندها | T2.2 | موارد ابهام → چند گزینه، بدون انتخاب خودکار | تست | ۶۹ تست پاس؛ `nearNominal`/`unitConversion` همیشه `needsConfirmation=true`؛ مبهم → چند خوانش؛ `docs/catalog/BRAND_SIZE_MAPPING.md` | 53e3836 | COMPLETED |
| T2.3c | سایز خارج از جدول → Custom، فقط با تأیید مدیر وارد مرجع | T2.3a | مسیر تأیید | E2E | مدل `CustomSize` + Backend `class-azin-custom-sizes.php` (جدول `custom_sizes`، DB 2.3.0، REST `/custom-sizes` و `/admin/custom-sizes/{id}`، پنل مدیر `#azin-custom-sizes`) + اپ `custom_size_sheet.dart` و دکمهٔ ثبت در کاتالوگ + FakeAppController + تست PHP/E2E؛ هیچ سایز سفارشی محصول رسمی نمی‌شود | `cfebce1` | COMPLETED |
| T2.3d | اتصال موتور سایز به جست‌وجو/فیلتر/پیش‌فاکتور/PDF/ورود گروهی/OCR/مقایسه/پنل/API (یک موتور، همه‌جا) | T2.3a,b,c | همهٔ ۹ مسیر | تست یکپارچه | `smartSearchCatalog` در `app/lib/core/utils/catalog_search.dart` به `catalog_screen` و `catalog_picker` وصل شد (رتبهٔ کد دقیق، دلیل تطبیق، هشدار تبدیل/نزدیک نامی)؛ ۶ تست `v2_smart_search_test.dart` پاس. باقی: فیلتر، PDF، Excel/CSV، OCR، پنل، API (مقایسهٔ برند با موتور سایز وصل شد) | 688cf76 | IN_PROGRESS |
| T2.3e | گزارش هر برند: منابع، سایزهای استخراج/تطبیق، اختلاف‌ها، ابهام‌ها، درصد پوشش، نتیجهٔ تست | T2.2، T2.3b | سه گزارش | — | `docs/catalog/SIZE_TEST_REPORT.md`، `BRAND_SIZE_MAPPING.md`، `SIZE_STANDARDIZATION_RULES.md`، `SIZE_MASTER_TABLE.md` | 53e3836 | COMPLETED |

## مرحله ۳ — طراحی، امنیت، پنل

| ID | نیازمندی | وابستگی | معیار پذیرش | تست | مدرک | Commit | وضعیت |
|---|---|---|---|---|---|---|---|
| T3.1a | فهرست همهٔ صفحه‌ها، Dialogها، Bottom Sheetها | — | موجودی کامل، بدون صفحهٔ یتیم/بن‌بست | بازبینی | `PAGE_INVENTORY.md` به‌روزشده | — | NOT_STARTED |
| T3.1b | Design System واحد: سرمه‌ای، آبی صنعتی، سفید، نقره‌ای، کمی طلایی | — | توکن‌ها + کامپوننت‌ها | تست تم | `DESIGN_SYSTEM.md` به‌روزشده | — | NOT_STARTED |
| T3.2a | اصلاح همهٔ صفحه‌ها و Navigation؛ دکمهٔ بی‌عملکرد نماند | T3.1a,b | ۰ دکمهٔ بی‌عملکرد | بازبینی + تست | — | — | NOT_STARTED |
| T3.2b | وضعیت‌های Loading/Empty/Error/Offline همهٔ صفحه‌ها | T3.2a | پوشش کامل | تست ویجت | — | — | NOT_STARTED |
| T3.2c | دسترس‌پذیری + حفظ فرم نیمه‌کاره | T3.2a | سناریوها | تست ویجت | — | — | NOT_STARTED |
| T3.2d | اسکرین‌شات قبل/بعد در ۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰ | T3.2a | همهٔ صفحه‌ها × ۴ | `v2_screenshot_test` | `docs/screenshots/` | — | NOT_STARTED |
| T3.3a | کنترل دسترسی همهٔ APIها؛ IDOR صفر | — | ماتریس نقش×اندپوینت | تست امنیت | — | — | NOT_STARTED |
| T3.3b | SQLi/XSS/CSRF/OTP abuse/Replay؛ Rate Limit؛ نشست دارای انقضا | — | تست‌های منفی | تست امنیت | — | — | NOT_STARTED |
| T3.3c | امنیت آپلود؛ فایل خصوصی؛ لاگ؛ بکاپ؛ وابستگی‌ها | — | چک‌لیست | اسکن | — | — | NOT_STARTED |
| T3.3d | امضای APK و زنجیرهٔ به‌روزرسانی (امضای manifest، pin کردن Actions) | — | manifest امضاشده + verify | تست | — | — | NOT_STARTED |
| T3.3e | محیط Dev/Staging/Prod؛ بکاپ خودکار و آزمون Restore؛ صف/Retry؛ مانیتورینگ؛ لاگ فعالیت مدیر | — | چرخهٔ restore | E2E | — | — | NOT_STARTED |
| T3.4a | گزارش خطا از همهٔ صفحه‌ها (کاربر/صفحه/تاریخ/فنی/تصویر/خروجی) | — | ارسال از هر صفحه | E2E | اپ: `report_issue_sheet.dart` + ورودی در More/Catalog/Compare/Invoices/Models/Lead/Notifications/About/Editor/Preview + `postMultipart` + `AppController.submitReport`؛ بک‌اند: `class-azin-reports.php` (جدول `user_reports`، ذخیرهٔ خصوصی تصویر، رضایت صریح `consent_to_dataset`، جدول `report_events` و ثبت created/updated/status_changed/transferred_to_lab، `GET /reports/{id}` با history و `GET /admin/reports/{id}/events` مدیر، DB 2.2.0)؛ ۵ تست `v2_report_center_test.dart` + `php scripts/php-unit/run.php` ۱۷۰ pass؛ E2E زنده در CI (بررسی‌های history/events/پنل افزوده شد) | 0098301 + 688cf76 + `ecfb9b8` | COMPLETED |
| T3.4b | پنل گزارش‌ها: فیلتر/ارجاع/علت/اصلاح/نسخهٔ رفع/بستن | T3.4a | چرخهٔ کامل | E2E پنل | `class-azin-reports.php` + بخش پنل مدیر (`class-azin-admin.php`) با فیلتر/ارجاع/علت/اقدام اصلاحی/نسخهٔ رفع/بستن + جدول تاریخچهٔ وضعیت (`#azin-report-history`) + تست‌های PHP؛ E2E زنده در CI (بررسی HTML جدول تاریخچه) | 0098301 + `ecfb9b8` | COMPLETED |

## مرحله ۴ — OCR و AI

| ID | نیازمندی | وابستگی | معیار پذیرش | تست | مدرک | Commit | وضعیت |
|---|---|---|---|---|---|---|---|
| T4.1a | دیتاست ≥۱۰۰ تصویر دست‌نویس مستقل و دارای مجوز + نمونه‌های چاپی | — | manifest با منبع/مجوز | اسکریپت verify | `scripts/ocr-data/manifest.*` | — | NOT_STARTED |
| T4.1b | Ground Truth با بازبینی دوبارهٔ اعداد؛ Train/Val/Test جدا؛ مصنوعی جدا | T4.1a | نشت صفر | verify | — | — | NOT_STARTED |
| T4.2a | مقایسهٔ موتورها: فعلی، Unlimited OCR، FarsiOCR، Ketab OCR، PaddleOCR، Tesseract، موتور دست‌نویس — CER/WER/دقت قیمت و کد و جدول/زمان/حافظه/هزینه/نرخ ساختگی/مجوز | T4.1b | جدول کامل | بنچمارک | `docs/ocr/OCR_ENGINE_BENCHMARK.md` | — | NOT_STARTED |
| T4.2b | آزمایشگاه: آپلود تکی/گروهی، جواب صحیح، یک نمونه×چند مدل، مقایسه، تاریخچهٔ Benchmark | T4.2a | پنل کامل | E2E | `class-azin-lab.php` (نمونه/ground truth/گروه split بدون نشت/benchmark runs/REST ادمین) + بخش پنل مدیر + تست‌های PHP؛ موتورهای واقعی OCR هنوز به lab وصل نشده‌اند | 0098301 | IN_PROGRESS |
| T4.2c | انتقال گزارش کاربر به آزمایشگاه فقط با مجوز | T3.4b، T4.2b | بدون مجوز رد شود | تست | — | — | NOT_STARTED |
| T4.3a | جریان OCR: کیفیت/چرخش/پرسپکتیو → چاپی/دست‌نویس → متن/جدول → نرمال‌سازی اعداد → تطبیق کاتالوگ → اطمینان → تأیید انسانی | T4.1b | خروجی هر ردیف ۹ فیلد | تست | — | — | NOT_STARTED |
| T4.3b | UI: دوربین، گالری، PDF چندصفحه‌ای، متن کنار تصویر، اصلاح دستی، تأیید هر ردیف، ذخیرهٔ پیش‌نویس | T4.3a | همهٔ مسیرها | E2E | — | — | NOT_STARTED |
| T4.4a | AI Gateway سروری: Provider قابل تعویض، Timeout/Retry/سقف مصرف/ثبت هزینه؛ DeepSeek و GLM | — | fallback داخلی بدون آن‌ها | تست | — | — | NOT_STARTED |
| T4.4b | بررسی OpenCode Go (API رسمی، مجاز بودن)؛ جایگزین در صورت عدم suitability | — | گزارش تصمیم | پژوهش | `docs/ocr/OPENCODE_GO_INTEGRATION.md` به‌روزشده | — | NOT_STARTED |
| T4.4c | مدل‌های حجیم اختیاری، قابل دانلود و حذف | — | دانلود/حذف در UI | E2E | — | — | NOT_STARTED |

## مرحله ۵ — تجارت

| ID | نیازمندی | وابستگی | معیار پذیرش | تست | مدرک | Commit | وضعیت |
|---|---|---|---|---|---|---|---|
| T5.1a | CRM و پروندهٔ مشتری | T1.4x | CRUD + تاریخچه | E2E | — | — | NOT_STARTED |
| T5.1b | قیمت گروهی/اختصاصی؛ تخفیف پلکانی و زمان‌دار؛ سقف تخفیف و تأیید مدیر | T2.1c | سناریوها | تست | — | — | NOT_STARTED |
| T5.2a | تبدیل پیش‌فاکتور به سفارش؛ وضعیت‌ها و تاریخچه؛ اسناد؛ ارسال ناقص/مرجوعی | T1.4c | چرخهٔ کامل | E2E | — | — | NOT_STARTED |
| T5.2b | QR اصالت بدون نمایش اطلاعات حساس | T1.5b | verify HMAC | تست | — | — | NOT_STARTED |
| T5.2c | فرم دریافت لیست/مشاوره؛ اعلان داخل اپ؛ پیامک/واتساپ/بله؛ تبلیغ فقط با رضایت | — | ارسال تأییدنشده «موفق» نباشد | تست | — | — | NOT_STARTED |
| T5.2d | نقش‌ها، نمایندگان و پورسانت؛ گزارش فروش؛ سود فقط با قیمت تمام‌شدهٔ واقعی | — | گزارش‌ها | E2E پنل | — | — | NOT_STARTED |
| T5.3a | مقایسهٔ سه برند بر اساس مشخصات | T2.2 | مقایسهٔ فنی واقعی | تست | — | — | NOT_STARTED |
| T5.3b | استعلام هوشمند | T2.3d | سناریوها | E2E | — | — | NOT_STARTED |
| T5.3c | از ≥۱۰ شکاف واقعی، سه قابلیت برتر دیگر با دلیل انتخاب و کامل پیاده شود | — | سه قابلیت E2E | E2E | `PRODUCT_GAP_ANALYSIS.md` به‌روزشده | — | NOT_STARTED |
| T5.4a | انبار | T1.4x | CRUD | E2E | — | — | NOT_STARTED |
| T5.4b | پرداخت/چک/ماندهٔ حساب (بدون تأیید درگاه یا مدیر «موفق» نشود) | T5.4a | تست منفی | تست | — | — | NOT_STARTED |
| T5.4c | اشتراک اختیاری | T5.4b | مسیر اشتراک | E2E | — | — | NOT_STARTED |
| T5.4d | جداسازی کامل دادهٔ شرکت‌ها (multi-tenant) + هوش تجاری | T3.3a | تست نفوذ بین tenant | تست امنیت | — | — | NOT_STARTED |
| T5.4e | گزارش تحلیل ماندن/مهاجرت وردپرس | T5.4d | هزینه/امنیت/ریسک | — | `docs/backend-v2-report.md` به‌روزشده | — | NOT_STARTED |

## مرحله ۶ — تحویل

| ID | نیازمندی | وابستگی | معیار پذیرش | تست | مدرک | Commit | وضعیت |
|---|---|---|---|---|---|---|---|
| T6.1a | رگرسیون کامل + بازبینی مستقل نتایج حیاتی | همهٔ مراحل | ۱۰۰٪ تست‌های بحرانی | اجرای دوباره | `TEST_REPORT.md` | — | NOT_STARTED |
| T6.1b | ≥۱۰۰ سناریوی مستقل با Test ID/Requirement/محیط/Commit/ورودی/دستور/انتظار/نتیجه/مدرک/وضعیت | T6.1a | ≥۱۰۰ ردیف | — | `docs/testing/EVIDENCE_LEDGER.md` | — | NOT_STARTED |
| T6.1c | حالت‌های سخت: قطع/ضعف اینترنت، دوبار کلیک، هم‌زمانی، فایل خراب/بزرگ، کمبود فضا، Timeout، Crash | T6.1a | همهٔ سناریوها | تست | — | — | NOT_STARTED |
| T6.2a | مستندات کامل (API نسخه‌بندی، Migration قابل بازگشت، راهنماها) | — | به‌روز | بازبینی | `docs/` | — | NOT_STARTED |
| T6.2b | بکاپ خودکار + آزمون Restore ثبت‌شده | — | restore موفق | E2E | لاگ restore | — | — | NOT_STARTED |
| T6.3a | نسخه و Build هماهنگ؛ APK و AAB امضاشده با همان کلید قبلی؛ SHA-256 | T1.x | verify signer = v1 | apksigner | `.release-manifest.json` | — | NOT_STARTED |
| T6.3b | آزمون نصب تازه، ارتقا از ۱، دانلود ناقص، بازیابی | T6.3a | همهٔ موارد | adb | — | — | NOT_STARTED |
| T6.3c | Release فقط از Commit تست‌شده؛ ساخت RC؛ **توقف برای تأیید انتشار** | T6.3a,b | RC آماده | dry-run | RC + SHA | — | NOT_STARTED |

## توقف‌های اجباری

1. **پایان مرحلهٔ ۱ (T1.6d):** گزارش + APK آزمایشی + چک‌لیست گوشی → انتظار تأیید مالک.
2. **پایان T6.3c:** نسخهٔ کاندید → تأیید انتشار.

## ثبت تغییر وضعیت (زنده)

| تاریخ | کار | از → به | مدرک |
|---|---|---|---|
| ۲۰۲۶-۱۲-۲۵ | T0.1a | — → VERIFIED | ۲۸۹ تست Flutter سبز |
| ۲۰۲۶-۱۲-۲۵ | T0.1b، T0.1c، T0.1d، T0.1f، T1.2a | — → VERIFIED | بازاستخراج ۸۲۰ قلم یکسان؛ CI 429؛ health 1.2.0 |
| ۲۰۲۶-۱۲-۲۵ | T1.2b | IN_PROGRESS → COMPLETED | استخراج/checksum/بازتولید سبز؛ بازبینی تصویری NOT TESTED (بدون vision) |
| ۲۰۲۶-۱۲-۲۵ | T1.2c | NOT_STARTED → VERIFIED | `ie/PL1405-08_vs_PL1405-02-diff.md` ۱۶۷/۱۶۷ matched |
| ۲۰۲۶-۱۲-۲۵ | T1.2d | NOT_STARTED → VERIFIED (local) | `t1_2d/_run6_final.txt` ۳۸/۳۸، `_run7_repeat.txt` ۳۸/۳۸؛ php-unit ۱۲۰/۱۲۰؛ تغییر importer: پذیرش `*` = بدون قیمت |
| ۲۰۲۶-۱۲-۲۵ | B-004 | در حال رفع → BLOCKED (مستند) | بوت نرم‌افزاری TCG در ۳۷ دقیقه پیشرفت نکرد (qemu CPU=0s)؛ نصب AEHD نیازمند shell admin + دسترسی به dl.google.com (از این شبکه ۴۰۴). رفع: مالک یک‌بار `silent_install.bat` AEHD را با admin اجرا کند یا گوشی USB وصل باشد |
| ۲۰۲۶-۱۲-۲۵ | T1.2b/c/d | commit ثبت شد | `9ece4b5` (استخراج/diff)، `140b77a` (importer `*`)، `1256ac8` (گزارش import)؛ ستون Commit از «working tree» به hash واقعی اصلاح شد |
| ۲۰۲۶-۱۲-۲۵ | T1.2d | هارنس در مخزن | `92d3e39` — `scripts/wp-local/` (schema/bootstrap/localadmin + تست + fixture CSV + README)؛ اجرا از داخل مخزن: `_run8_repo_copy.txt` و `_run9_repo_final.txt` هر دو ۳۸/۳۸ exit 0؛ نتایج به‌صورت پیش‌فرض بیرون مخزن (`_work/v2-audit/t1_2d/`) |
| ۲۰۲۶-۱۲-۲۵ | T1.1c | NOT_STARTED → COMPLETED (backend) | `t1_1c/_run1.txt` و `_run2_repeat.txt` هر یک ۱۸/۱۸؛ `localadmin.php expire` اضافه شد؛ E2E دستگاه NOT TESTED |
| ۲۰۲۶-۱۲-۲۵ | T1.3a، T1.3c | NOT_STARTED → VERIFIED | تست‌های اوراکل مستقل (Python) + fixture در مخزن؛ Dart ۹/۹ و ۶/۶؛ parity PHP ۳۱/۳۱؛ CI سبز روی `c38fbe8` (run 51772861059: analyze+tests ✓، backend lint ✓، APK ✓) |
| ۲۰۲۶-۱۲-۲۵ | T0.3 | IN_PROGRESS → COMPLETED (تاریخچه باز) | CRITICAL 0 · HIGH 0؛ HEAD/dist ZIP پاک (`864f870`)؛ گزارش `c38fbe8`؛ rewrite + چرخش کلید = WAITING_OWNER (D-013، F-10) |
| ۲۰۲۶-۱۲-۲۵ | T0.4 | NOT_STARTED → COMPLETED | `DECISIONS.md` (D-011…D-016)، `RISKS_AND_BLOCKERS.md` (B-012…B-016)، `BLOCKER_REGISTER.md` به‌روز |
| ۲۰۲۶-۱۲-۲۵ | T1.4b/c/d | NOT_STARTED → VERIFIED (بک‌اند) | `t1_4_invoice_integrity_local.mjs` ۵۶/۵۶ ×۲ روی WP local؛ کنترل منفی HEAD ۴۹/۵۶؛ باگ snapshot لیست bundled نسخه‌دار رفع شد (`be8a908`)؛ رگرسیون T1.1c ۱۸/۱۸، T1.2d ۳۸/۳۸، T1.3c ۳۱/۳۱، php-unit ۱۲۲/۱۲۲ |
| ۲۰۲۶-۱۲-۲۵ | T1.1a | APK واقعی ثبت شد؛ نصب BLOCKED | artifact CI `azin-proforma-android-release` (zip SHA-256 `526c7410…a6bd1`) دانلود و extract شد؛ APK/AAB == SHA256SUMS، امضای v2 معتبر (cert `ee5ae5a9…f4f6`)؛ `native-code` فقط `arm64-v8a` → روی امولاتور x86_64 قابل نصب نیست |
| ۲۰۲۶-۱۲-۲۵ | T0.5 | NOT_STARTED → COMPLETED | commit `9fc050a` push شد (main == origin/main)؛ CI روی `be8a908` سبز (CI 51794449304، Security 51794449262) |
| ۲۰۲۶-۱۲-۲۵ | T1.4a | NOT_STARTED → VERIFIED | ۱۰۶۵ مورد oracle مستقل (Fraction) → Dart ۱۰۶۵/۱۰۶۵، PHP helpers+prepare_invoice ۲۰۷۲/۰، REST واقعی ۱۱۰/۱۱۰؛ ×۲؛ suite Flutter ۳۱۰/۳۱۰، php-unit ۱۲۲/۱۲۲؛ یافتهٔ B-017 (quantity اعشاری) |
| ۲۰۲۶-۱۲-۲۵ | T1.4e | NOT_STARTED → VERIFIED | commit `68b8b52` push شد؛ نقص واقعی (نبودِ ذخیرهٔ آفلاین) رفع شد؛ ۱۰/۱۰ در worktree تمیز، suite ۳۱۸/۳۱۸؛ CI Security سبز، CI در حال اجرا |
| ۲۰۲۶-۱۲-۲۵ | T1.5a | NOT_STARTED → VERIFIED | commit `a777496`: سرویس PDF + ۲۸ تست + fixtures وارد main؛ تأیید مستقل PyMuPDF ۷۱/۷۱ + oracle ۱۰۰ ردیف + رندر ۴۸ صفحه؛ worktree تمیز ۲۱۳/۲۱۳ |
| ۲۰۲۶-۱۲-۲۵ | T1.5b | NOT_STARTED → IN_PROGRESS | تست ✓ (`a777496`)؛ بازبین بصری انسانی باقی‌مانده (D-016) |
| ۲۰۲۶-۱۲-۲۵ | T1.5d | NOT_STARTED → BLOCKED | Android = B-004؛ Windows/مرورگر دستی = مالک |
| ۲۰۲۶-۱۲-۲۵ | T0.2c | NOT_STARTED → IN_PROGRESS | شمارش اسکریپتی ۷۳/۷۳ شناسهٔ `RECEIVED_DIRECTIVES.md` ردیف دارند؛ §۵–§۱۴ پرامپت اصلی = BLOCKER-001؛ ردیف‌های T1.4a/e و T1.5a به‌روز |
| ۲۰۲۶-۱۲-۲۵ | T1.6a | NOT_STARTED → VERIFIED (منطق) | `aafe809` + `6bfd8e4` (format): ۶ تست widget در مرز پلاگین؛ worktree تمیز ۲۱۹/۲۱۹؛ یافته‌های هارنس (SharePlus static final، SharedPreferences mock) |
| ۲۰۲۶-۱۲-۲۵ | T1.6b | NOT_STARTED → PARTIAL | `224e19d`: sheet تاریخچه ۲/۲ (ترتیب، «نسخه جاری»، خطای API)؛ tap-to-open پیاده نشده؛ worktree تمیز ۲۲۱/۲۲۱ |
| ۲۰۲۶-۱۲-۲۵ | T1.6d | NOT_STARTED → COMPLETED | `STAGE1_REPORT.md` + APK `82ac87f` (SHA-256 `a1928fd5…1f08`) + چک‌لیست گوشی؛ **توقف اجباری ۱** |

---

## بخش V3 — ۲۰۲۶-۱۲-۲۶

| شناسه | کار | وضعیت | شاهد |
|---|---|---|---|
| V3-UPD-01 | بازنویسی endpoint آپدیت V3 + تست PHP | VERIFIED | `class-azin-update.php`، PHP 195/195 |
| V3-UPD-02 | مدل/سرویس آپدیت: canOffer، HTTPS، SHA، resume، ZIP magic | VERIFIED | `v3_update_test.dart` |
| V3-UPD-03 | شیت آپدیت: اختیاری/اجباری با قفل، خطا، تلاش مجدد | VERIFIED | `v3_update_sheet_test.dart` |
| V3-UPD-04 | تست واقعی ارتقای v1→v3 روی Emulator | BLOCKED | B-004 |
| V3-UI-01 | AzinScrollBehavior (Glow overscroll) | VERIFIED | `v3_shell_rtl_test.dart` |
| V3-UI-02 | PageView RTL + keepalive + هماهنگی نوار تب | VERIFIED | `v3_shell_rtl_test.dart` (۴ اندازه) |
| V3-UI-03 | بازبینی بصری Emulator در ۴ اندازه | BLOCKED | B-004 |
| V3-SIZE-01 | فیلتر سایز کاتالوگ | VERIFIED | `v3_size_wiring_test.dart` |
| V3-SIZE-02 | برچسب سایز PDF | VERIFIED | `v3_size_labels_test.dart` |
| V3-SIZE-03 | سایز در OCR متن و AI JSON | VERIFIED | `v3_size_labels_test.dart` |
| V3-SIZE-04 | Excel/CSV با موتور سایز | NOT_STARTED (باز) | — |
| V3-REL-01 | بامپ `3.0.0+4` + Release Notes + publish V3 | VERIFIED | `pubspec.yaml`، `publish-release.mjs` |
| V3-REL-02 | ساخت APK/AAB امضاشده + SHA + تطبیق گواهی | COMPLETED (نتیجه در V3_TEST_REPORT) | `docs/testing/V3_TEST_REPORT.md` |
| V3-REL-03 | انتشار زنده و manifest سایت | BLOCKED (تأیید مالک) | B-003 |
| V3-DOC-01 | IN_APP_UPDATE / UI_UX_AUDIT_V3 / V3_TEST_REPORT | VERIFIED | همان فایل‌ها |
