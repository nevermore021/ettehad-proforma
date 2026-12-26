# پیش‌فاکتور ۳٫۰٫۰ — یادداشت انتشار (build 4)

> نسخه ۳ کاندید انتشار محلی است؛ انتشار عمومی/استقرار زنده فقط با تأیید صریح مالک انجام می‌شود.

## تغییرات اصلی نسخه ۳

- **سیستم آپدیت داخلی (بازنویسی کامل):** قرارداد manifest نسخه‌بندی‌شده با `version`, `version_code`, `minimum_supported_version`, `release_notes`, `apk_download_url`, `apk_size`, `sha256`, `release_date`, `update_type` (`optional` / `mandatory` / `none`), `supported_platform`, `download_enabled` در endpoint `/app/update` و مدل Dart.
  - پذیرش فقط `versionCode` بالاتر؛ نسخه مساوی/قدیمی‌تر پیشنهاد نمی‌شود.
  - URL فقط HTTPS؛ هر URL یا part غیر HTTPS در سرور حذف و `download_enabled=false` می‌شود (و اگر یکی از partها نامعتبر باشد کل لیست partها کنار گذاشته می‌شود تا APK خراب ساخته نشود).
  - دانلود با HTTP Range و ادامه از فایل `.part` پس از قطع/لغو؛ سرور نادیده‌گیرنده Range → شروع تمیز از ابتدا؛ دانلود چندبخشی با آفست درست هر بخش.
  - بررسی حجم و SHA-256؛ فایل نامعتبر حذف می‌شود و هرگز برای نصب ارائه نمی‌شود.
  - بررسی امضای سازگار با نسخه نصب‌شده بر عهده Android Package Manager است؛ UI این محدودیت را شفاف بیان می‌کند و ادعای نصب بی‌تعامل ندارد.
  - UI: نسخه فعلی/جدید، توضیحات، حجم، درصد واقعی، وضعیت «اعتبارسنجی» و «آماده‌سازی نصب»، خطای قابل فهم، تلاش مجدد، لغو در حالت اختیاری.
  - آپدیت اجباری: حذف دکمه «فعلاً ادامه می‌دهم»، `PopScope(canPop: false)` و شیت غیرقابل‌بستن (`isDismissible: false`, `enableDrag: false`).
- **رفع بریدگی سمت چپ هنگام سوایپ RTL:**
  - ریشه: نبود سوایپ صفحه در MainShell، استفاده Flutter از `StretchingOverscrollIndicator` (کشیده‌شدن محتوای لیست افقی در overscroll شبیه بریدگی لبه) و پدینگ‌های فیزیکی `left`.
  - `AzinScrollBehavior` با `GlowingOverscrollIndicator` در کل اپ؛ `PageView` RTL-آگاه با `ClampingScrollPhysics`، `Clip.hardEdge` و keepalive؛ جایگزینی پدینگ‌های فیزیکی با `EdgeInsetsDirectional`.
- **موتور سایز در مسیرهای باقی‌مانده T2.3d:**
  - فیلتر سایز در کاتالوگ (`filterCatalogBySize`): سایز مبهم بدون انتخاب خودکار، سایز غیرکاتالوگی با پیشنهاد «ثبت سایز سفارشی»، مسیر تبدیل واحد/نزدیک به اسمی با هشدار «تأیید دستی» و شمارش موارد نیازمند بازبینی.
  - PDF: برچسب سایز از `buildInvoiceSizeLabel`؛ اقلام کاتالوگی همان «سایز: x»؛ سایز دستی/سفارشی با متن اصلی + «سایز سفارشی — تأیید لازم» و معادل ریاضی با تصریح «معادل تجاری نیست».
  - OCR/AI: تشخیص سایز در خطوط نامطابق با موتور سایز، پرچم بازبینی برای سایز مبهم/سفارشی، و ناهم‌خوانی سایز مدل با کاتالوگ در خروجی AI.
- **نسخه:** `3.0.0+4` (Version Name 3.0.0، Version Code 4)؛ DB بدون تغییر نسبت به `2.3.0`؛ امضا با همان keystore نسخه قبل.

## یادداشت‌های صداقت

- تست ارتقای واقعی v1→v3 روی Emulator به دلیل نبود hypervisor/شتاب سخت‌افزاری در این محیط BLOCKED است؛ جزئیات و شواهد در `docs/project-management/BLOCKER_REGISTER.md` و `docs/testing/V3_TEST_REPORT.md`.
- انتشار زنده backend/V3 و آپلود manifest روی سایت انجام نشده (نیازمند تأیید مالک).
