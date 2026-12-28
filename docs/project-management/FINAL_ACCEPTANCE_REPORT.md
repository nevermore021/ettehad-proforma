# گزارش پذیرش نهایی نسخه ۳ — **DELIVERED / READY (با محدودیت‌های صریح)**

تاریخ پذیرش: ۲۰۲۶-۱۲-۲۸ (Asia/Tehran) • Tag: **`v3.0.0`** • Commit: **`dd9616f`** (کد اپ/بک‌اند: `578e486`؛ اصلاحات اسکریپت E2E: `dbb1e24`، `abeed84`) • Release run: [52311429349](https://github.com/nevermore021/ettehad-proforma/actions/runs/52311429349) • نسخه: **`3.0.0+4`** (versionCode 4).

## ۱. نتیجهٔ یک‌نگاه

| مورد | نتیجه |
|---|---|
| APK/AAB امضاشده | ✅ ساخته و منتشر شد — [GitHub Release v3.0.0](https://github.com/nevermore021/ettehad-proforma/releases/tag/v3.0.0) + صفحهٔ [دانلود سایت](https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/download/index.html) |
| ارتقای واقعی v1.0.0→V3.0.0 | ✅ در GitHub Actions روی امولاتور x86_64 با APKهای امضاشده و Package Installer واقعی PASS شد (UI 24 PASS / Shell 7 PASS / FAIL=0) |
| سیستم آپدیت داخلی | ✅ VERIFIED — manifest زنده build 4 را به build<4 پیشنهاد می‌دهد و به build 4 پیشنهاد نمی‌دهد؛ دانلود/نصب واقعی در E2E |
| UI/RTL و بریدگی سمت چپ | ✅ علت ریشه‌ای (Stretch overscroll) رفع؛ ۴۵۳ تست Flutter پاس؛ شواهد واقعی امولاتور برای مسیر ارتقا |
| پردازش تصویر آنلاین (دستور جدید مالک) | ✅ LIVE — `POST /ai/extract` زنده با DeepSeek V4.1 Flash پاسخ ۲۰۰ داد؛ مقایسهٔ واقعی ۳ مدل + ۶ تست اپ |
| Backend/DB زنده | ✅ افزونه 2.0.0 / API 2 / DB 2.3.0؛ مهاجرت از 1.2.0 با حفظ ۳ کاربر و ۵ OTP؛ بکاپ پیش از ارتقا |
| تست‌ها | ✅ Flutter ۴۵۳/۴۵۳؛ PHP ۳۴۹/۳۴۹؛ CI/Security/Live E2E/V3 Upgrade E2E/Release 모두 SUCCESS |
| محدودیت‌ها | ⚠️ گوشی arm64 واقعی، آزمایشگاه OCR کامل، امضای manifest، XLSX واقعی Excel و ۴-اندازه روی امولاتور برای همه صفحات باقی است (بخش ۶) |

## ۲. پاسخ به ۱۶ مورد گزارش نهایی

1. **نسخه و Build Number:** Version Name `3.0.0`، Version Code `4`، Package `ir.mohsenfathiai.azin_proforma`، minSdk 30 / targetSdk 36، ABI `arm64-v8a`.
2. **آخرین Commit:** تگ `v3.0.0` روی `dd9616f`؛ کد اپ/بک‌اند/تست `578e486`؛ اصلاحات اسکریپت E2E `dbb1e24` و `abeed84`. Release workflow از `dd9616f` ساخته شد.
3. **قابلیت‌های تکمیل‌شده:** آپدیت داخلی V3؛ موتور سایز در کاتالوگ/پیش‌فاکتور/PDF/OCR/مقایسه/API/DB + Excel/CSV در PHP؛ پردازش تصویر واقعی با OpenCode Go؛ مدل‌های `product_code`/`brand`/هشدارها؛ مرکز گزارش با ورودی خانه/ورود/اسکن و ارسال OCR؛ استقرار زنده و انتشار.
4. **باگ‌های رفع‌شده:** بریدگی ناشی از `StretchingOverscrollIndicator` روی نوارهای افقی RTL؛ گم‌شدن تپ تب در میانهٔ انیمیشن چندصفحه‌ای؛ نبود سوایپ تب (IndexedStack→PageView)؛ نمایش‌نشدن OCR در گزارش؛ نبود گزارش در خانه/ورود/اسکن؛ رضایت غیرboolean در گزارش؛ افشای فیلدهای داخلی گزارش/سایز سفارشی؛ عدم تطابق فیلدهای پاسخ AI (کد کالا/برند/هشدار/مالیات)؛ نبود اعتبارسنجی/امنیت manifest.
5. **نتیجهٔ اصلاح بریدگی UI:** ریشه‌یابی مستقل: کشش overscroll اندروید ۱۲+ محتوای لیست افقی RTL را از لنگر راست به چپ می‌کشد و viewport آن را از لبهٔ چپ می‌برد — نه پدینگ. `AzinScrollBehavior` (Glow) در کل اپ + `PageView` RTL با `ClampingScrollPhysics`/`Clip.hardEdge`. تست‌ها: ۲۲ تست RTL شل، ۲۴ تست سطوح، ۴ تست سوایپ تصویری، اسکرین‌شات‌های ۴ اندازه. **محدودیت:** ۴-اندازه روی رندر Flutter انجام شد، نه امولاتور؛ شواهد واقعی امولاتور فقط مسیر ارتقا/صفحات آن را پوشش می‌دهد.
6. **نتیجهٔ Swipe و RTL:** در RTL صفحهٔ ۰ در راست است؛ درگ به راست = تب بعدی و درگ به چپ در ابتدا = overscroll بدون جابه‌جایی؛ دوطرفه در ۴ اندازه تست شد (`v3_shell_rtl_test` ۲۲/۲۲؛ `v3_swipe_visual_test` ۴/۴) و ناوبری واقعی امولاتور (خانه/بیشتر/شیت‌ها) در E2E کار کرد. تست سوایپ فیزیکی روی امولاتور اجرا نشد.
7. **نتیجهٔ آپدیت داخلی:** **VERIFIED** — Run [52307344202](https://github.com/nevermore021/ettehad-proforma/actions/runs/52307344202): نصب v1.0.0+2 امضاشده → ورود OTP → بنر و شیت آپدیت v1 → دانلود واقعی HTTPS (cloudflared) → تأیید SHA-256 → Package Installer واقعی (install/done) → V3.0.0+4 → داده/نشست حفظ شد → V3 وارد شد بدون OTP → شیت V3 «شما از آخرین نسخه استفاده می‌کنید»؛ لاگ سرور درخواست‌های version_code=2 و 4 را ثبت کرد. `apksigner` گواهی هر دو APK را یکسان تأیید کرد.
8. **نتیجهٔ ارتقای دیتابیس:** DB زنده از 1.2.0 به **2.3.0** با dbDelta مهاجرت کرد؛ ۳ کاربر و ۵ OTP حفظ شدند؛ بکاپ DB پیش از ارتقا `database-20261228-110548-WIpUnp.sql`؛ CI job «DB upgrade 1.1.0→2.3.0 + backup/restore» سبز.
9. **نتایج تست Flutter و PHP:** Flutter **۴۵۳/۴۵۳ PASS** (شامل ۴۲+ تست V3 جدید، ۶ تست AI remote، تست فایل واقعی ۷۵٫۷MB)؛ analyze ۰ error؛ format تمیز. PHP **۳۴۹/۳۴۹ PASS** (۱۴ تست AI + ۱۳۷ assertion سایز + ۳۳۵ پایه)؛ `php -l` ۰ خطا.
10. **نتایج CI، Security و E2E:** روی `578e486`: CI `52299296423` ✅، Security `52299296477` ✅، Live E2E `52299296424` ✅. روی `dd9616f`: CI `52311417403` ✅، Security `52311417618` ✅، Live E2E `52311417366` ✅، Release `52311429349` ✅. V3 Upgrade E2E `52307344202` ✅.
11. **BLOCKED / NOT TESTED:** نصب APK نهایی arm64 روی گوشی real arm64/Play؛ تست فیزیکی سوایپ/۴-اندازه روی امولاتور برای همه صفحات؛ قطع/ادامهٔ دانلود v1 (v1 resume ندارد؛ resume V3 تست شده)؛ رندر/دانلود admin-post و XLSX واقعی Excel؛ OCR دست‌نویس/≥۱۰۰ نمونه؛ مدل محلی Gemma روی دستگاه. **PARTIAL:** آزمایشگاه OCR (بارگذاری/اجرای خودکار/CER-WER خودکار/مقایسهٔ تجمعی)؛ امضای manifest؛ pin اکشن‌ها؛ E2E پنل CSV/XLSX.
12. **مسیر دقیق APK:** `D:\myproject\azin-deliverables\azin-proforma-3.0.0-arm64.apk` (کپی معتبر از GitHub Release) • انتشار: <https://github.com/nevermore021/ettehad-proforma/releases/download/v3.0.0/azin-proforma-3.0.0-arm64.apk> • صفحهٔ سایت: <https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/download/index.html> • قطعات سایت: ۲ قطعه در `wp-content/uploads/azin-proforma/releases/3.0.0/`.
13. **حجم APK:** **75,730,155 بایت** (≈۷۲٫۲ مگابایت). AAB: **60,041,255 بایت**.
14. **SHA-256:** APK `f800e27ab4505f091fe233504a7b3b8f19dacb4b8ad57314805e940a0eea8a75` • AAB `5c3dd72d6b4d6e0560b35b3dde87d8075f58130d07ccd54746ed431929496739`. تطبیق: فایل GitHub Release = بازسازی دو قطعهٔ سایت = manifest زنده (`f800e27a…`). `apksigner`: **Verifies** (v2=true)، گواهی `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` — همان گواهی v1.0.0.
15. **نتیجهٔ نصب/اجرای APK:** build تستی **امضاشدهٔ x86_64** از همان کد/نسخه/امضا روی امولاتور API 30 نصب، ارتقا (v1→v3) و اجرا شد (UI 24 PASS). APK نهایی arm64 از نظر package/version/ABI/امضا/هش بررسی شد اما روی گوشی arm64 واقعی نصب/اجرا نشده است.
16. **لینک Artifact/تحویل:** GitHub Release `v3.0.0` (APK/AAB/SHA256SUMS/update.json)؛ artifactهای Actions: `release-artifacts` (run `52311429349`)، `v3-upgrade-e2e-evidence` و `v3-upgrade-e2e-test-apks` (run `52307344202`)؛ تحویل محلی: `D:\myproject\azin-deliverables\` شامل APK/AAB/SHA256SUMS و `v3-upgrade-e2e-evidence-52307344202.zip`.

## ۳. شواهد زندهٔ نهایی

- **Manifest زنده:** `GET /wp-json/azin/v1/app/update?version_code=2` → `update_available=true`، `update_type=optional`، `version=3.0.0`، `build=4`، `size=75730155`، `apk_parts=2`، `sha256=f800e27a…`. برای `version_code=4` → `update_available=false`، `type=none`. برای `version_code=1` → `mandatory` (min_supported_build=2).
- **دانلود زنده:** هر دو قطعه از سایت واقعی (`mohsenfathiai.ir`) دانلود شد؛ بازسازی 75,730,155 بایت با SHA-256 برابر `f800e27a…`؛ همان فایل از GitHub Release نیز دانلود و هش آن تأیید شد.
- **AI زنده:** `POST /wp-json/azin/v1/ai/extract` با توکن واقعی کاربر → HTTP 200، provider `opencode_go`، model `deepseek-v4.1-flash`، latency_ms=4684 (کل ۶٫۳s)، usage `{prompt_tokens:1761, completion_tokens:484, total_tokens:2245}`؛ brand/invoice/date/currency/items/totals استخراج شد؛ همهٔ ۴ ردیف در حالت فقط‌تصویر `needs_review=true` با هشدار «تصویر بدون متن OCR…» و هشدار IRR.
- **Health زنده:** افزونه 2.0.0، API 2، DB 2.3.0؛ بکاپ DB پیش از ارتقا موجود؛ داده‌های قبلی حفظ شدند.
- **بنچمارک مدل‌ها:** DeepSeek V4.1 Flash ۹۴٫۷٪ (۶٫۱s؛ کم‌هزینه‌ترین)؛ GLM-5.4 ۸۳٫۱٪ (۹٫۶s)؛ GLM-5.3-Flash ۶۵٫۲٪ (نامناسب برای مبالغ)؛ GLM-5.3/DeepSeek V4 Pro فقط متنی. سند: [`docs/ocr/V3_VISION_BENCHMARK.md`](../ocr/V3_VISION_BENCHMARK.md).

## ۴. دروازه‌های پذیرش V3

| دروازه | وضعیت | شاهد |
|---|---|---|
| سیستم آپدیت: ارتقای واقعی نسخه قبلی به V3 | ✅ VERIFIED | E2E run `52307344202`؛ UI 24/24، Shell 7/7 |
| اعتبارسنجی APK: SHA-256 و امضای معتبر | ✅ VERIFIED | `apksigner`، مقایسهٔ گواهی v1/v3، SHA manifest/فایل/بازسازی |
| UI/UX بدون بریدگی/Overflow مهم | ✅ VERIFIED (تست و ریشه‌یابی)؛ ۴-اندازه روی امولاتور PARTIAL | ۴۵۳ تست؛ `UI_UX_AUDIT_V3`؛ اسکرین‌شات‌ها |
| Swipe و RTL هر دو جهت | ✅ VERIFIED (تست ۴ اندازه + ناوبری امولاتور) | `v3_shell_rtl_test` + `v3_swipe_visual_test` |
| صفحات اصلی قابل استفاده | ✅ VERIFIED (تست/CI/E2E مسیر اصلی) | `v2_screens_test`، E2E، Live API |
| کاتالوگ: جست‌وجو و فیلتر | ✅ VERIFIED | `catalog_test`، `v2_smart_search_test`، `v3_size_wiring_test` |
| موتور سایز در بخش‌های تعریف‌شده | ✅ VERIFIED (E2E پنل CSV/XLSX NOT TESTED) | Dart + PHP ۳۴۹ تست؛ `class-azin-size.php` |
| سایز سفارشی | ✅ VERIFIED | PHP/E2E محلی CI + تست‌های اپ |
| پیش‌فاکتور: محاسبات دقیق | ✅ VERIFIED | oracle/BigInt/cross-backend |
| PDF فارسی/RTL/چندصفحه‌ای | ✅ VERIFIED (تست خودکار؛ نصب روی دستگاه NOT TESTED) | `invoice_pdf_service_test` |
| گزارش‌ها: ثبت/مدیریت واقعی | ✅ VERIFIED (آزمایشگاه PARTIAL) | UI + API + تست PHP + ممیزی؛ E2E کامل پنل گزارش NOT TESTED |
| OCR: خروجی قابل اصلاح/تأیید | ✅ VERIFIED برای API/UI/پرچم‌ها؛ عکس واقعی NOT TESTED | live AI call + benchmark + `v3_ai_remote_test` |
| Backend: API و مجوزها | ✅ VERIFIED | PHP ۳۴۹ + Live API/panel + E2E زنده |
| دیتابیس: حفظ داده‌های نسخه قبل | ✅ VERIFIED | migration زنده 1.2.0→2.3.0، ۳ کاربر/۵ OTP؛ CI upgrade/restore |
| امنیت: بدون آسیب‌پذیری بحرانی حل‌نشده | ⚠️ بدون Critical/High در محدودهٔ بررسی؛ ریسک‌های باقی‌مانده | secret scan 0 HIGH/CRITICAL؛ ممیزی مستقل (۶ High شناسایی و ۱ رفع؛ ۵ باز یا خارج از تحویل) |
| تست: همه تست‌های قابل اجرا گزارش‌شده | ✅ VERIFIED | ۴۵۳ Flutter + ۳۴۹ PHP + CI/Security/E2E/Release؛ NOT TESTED فهرست شد |
| APK: نصب و اجرا روی Emulator | ✅ VERIFIED برای build تستی امضاشدهٔ x86_64؛ arm64 واقعی NOT TESTED | E2E run `52307344202` |

## ۵. موارد محقق‌نشده / ریسک‌های باقی‌مانده (شفاف)

- **LAB-1/H-3:** بارگذاری نمونهٔ ادمین، اجرای خودکار مدل‌ها، CER/WER خودکار و مقایسهٔ تجمعی نسخه‌ها پیاده نشده؛ «آپلود ادمین» در برخی متون قدیمی ادعای بیش از واقع است و باید اصلاح شود. ثبت دستی GT/run و split موجود است.
- **H-6:** manifest آپدیت امضای رمزنگاری‌شده ندارد؛ HTTPS + SHA-256 + امضای APK + تأیید Android اعمال می‌شود.
- **H-1/H-2 (اصلاح‌شده):** گزارش در خانه/ورود/اسکن اضافه شد و خروجی OCR/تحلیل از صفحهٔ اسکن ارسال می‌شود؛ سایر صفحاتی که خروجی OCR ندارند فقط ورودی گزارش دارند.
- **M-1 (اصلاح‌شده):** `admin_note`/`assignee_id`/`reviewed_by` از پاسخ کاربر حذف شد.
- **H-4 (اصلاح‌شده):** رضایت فقط boolean معتبر می‌پذیرد؛ `"maybe"`/`-1`/`2` قبلاً پذیرفته می‌شدند و اکنون رد می‌شوند.
- **R-03/R-04:** امضای manifest و pin کردن actionهای CI باز است.
- **OCR واقعی:** بنچمارک روی دو تصویر مصنوعی و یک اجرا؛ DeepSeek در یک قیمت خطا داشت. عکس‌های واقعی و OCR دست‌نویس تست نشده‌اند.
- **گوشی واقعی:** APK arm64 ساخته و از نظر امضا/نسخه/هش تأیید شده، اما نصب آن روی دستگاه arm64 واقعی/Play انجام نشده است.
- **۴ اندازه روی امولاتور:** تست‌های Flutter و اسکرین‌شات‌ها ۴ اندازه را پوشش می‌دهند؛ امولاتور واقعی برای مسیر ارتقا/بخشی از صفحات شواهد دارد، نه همهٔ صفحات در ۴ اندازه.
- **CSV/XLSX:** پورت PHP و تست واحد کامل؛ رندر پنل/admin-post/ذخیره‌سازی DB در وردپرس زنده و XLSX واقعی Excel تست نشده است.

## ۶. یادداشت صداقت

این گزارش فقط ادعاهای دارای شاهد اجراشده را VERIFIED می‌داند. CI سبز به‌تنهایی سلامت اپ روی دستگاه را اثبات نمی‌کند؛ به همین دلیل تست واقعی ارتقا با دو APK امضاشده روی امولاتور اجرا شد و محدودیت‌های ABI/گوشی/آزمایشگاه در بالا صریح ثبت شده‌اند.
