# ممیزی UI/UX نسخه ۳ — بریدگی سمت چپ هنگام سوایپ RTL

> بازبینی مستقل `ui-auditor` (۲۰۲۶-۱۲-۲۸) روی کاندید `65c222b` و کد فعلی.
> **هیچ ادعایی دربارهٔ دستگاه/امولاتور واقعی در این سند نیست.** شواهد این سند از تست‌های ویجت
> و رندر `flutter_tester` است؛ اسکرین‌شات واقعی امولاتور/CI به‌صورت جداگانه توسط Lead تهیه می‌شود.

## ۱. علائم گزارش‌شدهٔ مالک

- هنگام جابه‌جایی تب‌ها/محتوا با انگشت در صفحه اصلی، بخشی از سمت چپ صفحه پشت لبهٔ صفحه می‌رفت یا بریده می‌شد.
- نیاز به سوایپ طبیعی تب‌ها در RTL و نگرانی از جهت اشتباه سوایپ، پرش صفحه و ناهماهنگی ترتیب تب‌ها.

## ۲. ریشه‌یابی واقعی

### ۲.۱ علت اصلی: کشش overscroll اندروید ۱۲+ روی لیست‌های افقی RTL

- در `MaterialScrollBehavior` پیش‌فرض، اندروید از `StretchingOverscrollIndicator` استفاده می‌کند.
  در Flutter 3.50.2 این افکت در `StretchEffect` محتوای کل viewport را در محور اصلی **کشیده/جابه‌جا**
  می‌کند (روی Impeller با فیلتر شیدر و در غیر آن با `Transform`).
- نوارهای افقی برنامه در RTL `axisDirection == AxisDirection.left` دارند: آیتم ۰ در **راست** است و
  آیتم‌های بعدی به سمت **چپ** می‌آیند. وقتی لیست در ابتدای شروع (`offset == 0`) است، کشیدن انگشت
  به سمت **چپ** (درگ به چپ = تلاش برای رفتن به قبل از آیتم ۰) همان overscroll آغازین است؛ در این
  حالت `StretchEffect` با لنگر در لبهٔ راست، محتوا را به سمت چپ می‌کشد/می‌کشد و viewport با
  `Clip.hardEdge` آن را دقیقاً از لبهٔ چپ می‌بُرد. این همان «رفتن سمت چپ پشت لبهٔ صفحه» است.
  (در مقابل، کشیدن انگشت به سمت **راست** در offset=0 در RTL به‌سمت آیتم‌های بعدی اسکرول می‌کند؛
  این جهت‌ها در تست‌ها به‌صورت تجربی تأیید شده‌اند: درگ راست، `pixels` را از ۰ به ۱۴۰ برد.)
- این رفتار روی **همهٔ** نوارهای افقی وجود داشت: نوار برندها در خانه، انتخاب برند و چیپ‌های دسته در
  قیمت‌نامه، و نوارهای برند/دسته در شیت انتخاب کالا.
- `AzinScrollBehavior` با جایگزینی `GlowingOverscrollIndicator` (به‌جای Stretch) محتوا را در
  overscroll اصلاً جابه‌جا نمی‌کند؛ فقط بازخورد لبه (glow) می‌ماند. چون روی `MaterialApp.scrollBehavior`
  تنظیم شده، همهٔ Scrollableها (شامل شیت‌های مودال و PageView) را پوشش می‌دهد.

### ۲.۲ نبود سوایپ تب در MainShell — علت بریدگی نبود، قابلیت جاافتاده بود

- بدنه قبلاً `IndexedStack` بود؛ هر حرکت افقی فقط به لیست‌های افقی داخلی می‌رسید و جابه‌جایی صفحه
  با انگشت وجود نداشت. `PageView` RTL-آگاه این را اضافه می‌کند:
  - `Directionality.rtl` ⇒ `axisDirection = left`؛ صفحهٔ ۰ (خانه) در راست و تب بعدی در چپ است.
  - در نتیجه کشیدن محتوا به **راست** ⇒ تب بعدی (index +1) و کشیدن به **چپ** در تب اول/لبهٔ شروع
    ⇒ overscroll (صفحه ثابت می‌ماند).
  - ترتیب `NavigationBar` سفارشی هم RTL است (خانه در راست‌ترین، بیشتر در چپ‌ترین) و همان
    `_pageController` را هدایت می‌کند.
- `Clip.hardEdge` مقدار **پیش‌فرض** `PageView` است و صریح‌کردنش فقط نیت را مستند می‌کند؛ خودش
  رفع‌کننده نیست. برش در حین ترنزیشن بین دو صفحه، رفتار موردانتظار PageView است.

### ۲.۳ پدینگ‌های فیزیکی — رد فرضیه به‌عنوان علت اصلی

- در کل `app/lib` فقط ۷ پدینگ فیزیکی `left/right` وجود داشت (به‌جز `Positioned`های تزئینی و
  `EdgeInsets.fromLTRB`های متقارن):
  - `common.dart` (زیرعنوان SectionTitle)، `catalog_picker.dart` (۳ فاصلهٔ چیپ)،
    `auth_screen.dart` (prefixIcon)، `invoice_editor_screen.dart` (۲ مورد: badge نوار AppBar و
    آیکون هشدار). در RTL همهٔ این‌ها راست=start بودند و **درست** کار می‌کردند؛ پس علت بریدگی
    نبودند. ۴ مورد نخست (در دامنهٔ این ممیزی) به `EdgeInsetsDirectional` تبدیل شد؛ خروجی RTL
    عملاً یکسان است.
  - ۲ مورد `invoice_editor_screen.dart` عمداً دست‌نخورده ماند (فایل هم‌زمان توسط Lead در حال
    ویرایش بود و این پدینگ‌ها در RTL درست‌اند؛ تبدیل آن‌ها فقط پاک‌سازی معنایی است).
  - `catalog_screen.dart` تغییر پدینگ `left: 7 → EdgeInsetsDirectional` که در سند قبلی به
    commit `65c222b` نسبت داده شده بود، در واقع در commit `018deb7` (اتصال موتور سایز) انجام
    شده است؛ در `65c222b` این فایل اصلاً تغییر نکرده بود.
- نتیجه: ادعای «پدینگ‌های فیزیکی left علت بریدگی بودند» در سند قبلی **بیش‌برآورد** بود.

### ۲.۴ یافتهٔ واقعی اضافه: تپ تب در میانهٔ انیمیشن چندصفحه‌ای گم می‌شد

- در کد قبلی `_index` فقط از `onPageChanged` به‌روز می‌شد و `_go` با `if (index == _index) return`
  خروج می‌کرد. هنگام `animateToPage` از ۰ به ۳، `onPageChanged` صفحات میانی ۱ و ۲ را هم گزارش
  می‌کند؛ اگر در آن لحظه (حدود ۶۰–۱۲۰ms) کاربر روی «پیش‌فاکتورها» (index=2) بزند و `_index`
  موقتاً ۲ باشد، تپ نادیده گرفته می‌شد و پیلوت تا تب ۳ می‌رفت (نوار پایین و صفحه ناهم‌خوان).
- اصلاح در `main_shell.dart`: افزودن `_targetIndex`؛ تپ، `_index` را فوراً ست می‌کند و تا رسیدن به
  مقصد، `onPageChanged`های میانی نادیده گرفته می‌شوند؛ یک درگ انگشت روی خود PageView
  (`ScrollNotification` با `depth == 0` و `dragDetails != null`) هدف برنامه‌ای را لغو می‌کند تا
  هایلایت نوار از انگشت پیروی کند. در پایان انیمیشن هدف پاک می‌شود.
- این باگ در تست جدید بازتولید و رفعش تأیید شد (در ۸۰ms بعد از تپ «بیشتر»، تپ «پیش‌فاکتورها»
  باید به صفحهٔ ۲ برسد).

## ۳. تغییرات این ممیزی

| فایل | تغییر |
|---|---|
| `app/lib/features/shell/main_shell.dart` | `_targetIndex` + `_onPageChanged` + `NotificationListener<ScrollNotification>` برای همگام‌سازی درست نوار پایین با PageView در تپ‌های میانی/پشت‌سرهم؛ ثابت‌های `_tabCount`/`_tabAnimation`؛ مستندسازی رفتار RTL |
| `app/lib/widgets/common.dart` | `SectionTitle` زیرعنوان: `EdgeInsets.only(right: 13…)` → `EdgeInsetsDirectional.only(start: 13…)` |
| `app/lib/features/invoices/catalog_picker.dart` | ۳ فاصلهٔ چیپ: `EdgeInsets.only(left: 7)` → `EdgeInsetsDirectional.only(end: 7)` |
| `app/lib/features/auth/auth_screen.dart` | پدینگ `prefixIcon`: `EdgeInsetsDirectional.only(start: 14, end: 6)` |
| `app/lib/features/home/home_screen.dart` | فقط کلیدهای تست `home-brand-strip` و `home-brand-<slug>` (بدون تغییر ظاهری) |
| `app/lib/features/catalog/catalog_screen.dart` | فقط کلیدهای تست `category-chip-all` / `category-chip-<id>` (بدون تغییر ظاهری) |
| `app/test/v2_ui_helpers.dart` | `screenSizes` از ۲ به **۴ اندازهٔ الزامی** (۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰) |
| `app/test/v2_screens_test.dart` | توضیح بالای فایل با ۴ اندازه هم‌راستا شد |
| `app/test/v2_screenshot_test.dart` | هاست اسکرین‌شات همان `AzinScrollBehavior` برنامه را می‌گیرد (قبلاً نمی‌گرفت، پس اسکرین‌شات‌ها رفتار واقعی overscroll را نشان نمی‌دادند) |
| `app/test/v3_shell_rtl_test.dart` | بازنویسی کامل؛ ۲۲ تست (۵ تست × ۴ اندازه + ۲ تست سراسری) — جزئیات در §۵ |
| `app/test/v3_rtl_surfaces_test.dart` (جدید) | ۲۴ تست (۶ تست × ۴ اندازه): شیت سایز سفارشی (عادی/مبهم)، شیت گزارش خطا (+انتهای فرم)، شیت انتخاب کالا (+جست‌وجو)، دیالوگ خروج، شیت سایز/قیمت کالا |
| `app/test/v3_swipe_visual_test.dart` (جدید) | ۴ تست (هر اندازه یک تست) و ۱۶ PNG: `v3_swipe_mid_*`، `v3_tab_catalog_*`، `v3_strip_overscroll_*`، `v3_strip_end_*` |
| `docs/screenshots/**` | بازتولید `home/catalog/invoices/more/auth_*` و `screen_*` برای ۴ اندازه + PNGهای جدید؛ اضافه‌شدن `screen_*_393x873` و `screen_*_480x960` و شیت‌های جدید (۷۲ فایل جدید، مجموعاً ۱۲۷ PNG تازه‌رندر در این اجرا) |
| `docs/screenshots/README.md` | به‌روزرسانی فهرست شواهد و هشدار «امولاتور نیست» |

فایل‌های `core/services/**`، `scan/**`، `invoice_editor_screen.dart`، `invoice_preview_screen.dart`،
`app/android/**`، `.github/**` و `backend/**` در این ممیزی دست‌نخورده‌اند (Lead هم‌زمان روی آن‌ها
کار می‌کرد).

## ۴. آیا اصلاح کاندید کافی است؟

**بله برای علت شناخته‌شدهٔ بریدگی، با شروط زیر:**

- برای سناریوی «لیست افقی RTL در overscroll»: `AzinScrollBehavior` علت را در **کل برنامه** حذف
  می‌کند (نه فقط نوار برندها) و تست‌ها نشان می‌دهند در overscroll لبهٔ شروع و پایان،
  `StretchEffect`/`StretchingOverscrollIndicator` در درخت نیست، `position.pixels` تغییر نمی‌کند و
  قاب کارت‌ها ثابت می‌ماند.
- `PageView` RTL + همگام‌سازی درست نوار پایین، سوایپ دوطرفه و تپ تب‌ها را تأمین می‌کند؛ درگ در
  حین انیمیشن چندصفحه‌ای، هدف را لغو می‌کند.
- **شروط/محدودیت‌ها:** (۱) تأیید روی دستگاه/امولاتور واقعی (از جمله رفتار overscroll یاژ OEM و
  ناوبری حرکتی سیستم) هنوز انجام نشده و باید با شواهد CI/دستگاه Lead تأیید شود. (۲) لیست‌های
  افقی داخلی در نزاع ژست برنده‌اند: سوایپ تب از **داخل** نوار برند/دسته فقط نوار را اسکرول می‌کند
  (حتی در لبهٔ آن به PageView تحویل داده نمی‌شود)؛ سوایپ تب از ناحیهٔ هدر/محتوای غیرافقی کار
  می‌کند. این یک محدودیت UX شناخته‌شده است، نه بریدگی. (۳) `GlowingOverscrollIndicator` برای همهٔ
  پلتفرم‌ها فعال شد؛ برنامه Android-only است. (۴) برش کارت‌های نیمه‌نمایان در لبهٔ viewport یک
  لیست، رفتار طبیعی اسکرول است و در تست‌ها از overscroll کششی تفکیک شده است.

## ۵. تست‌ها و نتایج واقعی (اجرا‌شده در ۲۰۲۶-۱۲-۲۸)

محیط: Windows، Flutter `3.50.2` در `C:\src\flutter-3.50.2` (Dart 3.14.2)،
`FLUTTER_STORAGE_BASE_URL=https://mirrors.cloud.tencent.com/flutter`،
`PUB_HOSTED_URL=https://pub.flutter-io.cn`. (اسکریپت‌های Node/اندروید اجرا نشدند.)
همهٔ دستورها از پوشهٔ `app/` اجرا شدند:

| # | دستور | نتیجه |
|---|---|---|
| ۱ | `flutter test --no-pub test/v3_shell_rtl_test.dart` | **PASS — 22/22** |
| ۲ | `flutter test --no-pub test/v3_rtl_surfaces_test.dart` | **PASS — 24/24** |
| ۳ | `flutter test --no-pub test/v3_swipe_visual_test.dart` | **PASS — 4/4** (۱۶ PNG بازتولید شد) |
| ۴ | `flutter test --no-pub test/v2_screenshot_test.dart test/v2_screens_test.dart` | **PASS — 61/61** (۴ + ۵۷؛ ۱۲۷ PNG بازتولید/ساخته شد) |
| ۵ | `flutter analyze --no-fatal-infos --no-fatal-warnings` | **exit 0** — ۱۴۳ issue (همگی info/warning؛ ۰ error). موارد مربوط به فایل‌های این ممیزی: فقط infoهای ازپیش‌موجود `deprecated_member_use` برای `package:flutter/material.dart` |

جمع تست‌های اجرا‌شده و PASS: **۱۱۱**. اجرای کامل `flutter test --no-pub` (کل مجموعه) در این
نشست توسط من انجام نشد؛ Lead پس از این تغییرات اجرا می‌کند. هیچ نتیجهٔ دستگاهی/امولاتوری ادعا
نمی‌شود.

### ۵.۱ پوشش `v3_shell_rtl_test.dart` (۲۲ تست)

برای هر چهار اندازه (۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰):

1. **RTL order, two-way swipe and nav sync**: ترتیب فیزیکی نوار پایین (خانه > قیمت‌نامه > اسکن >
   پیش‌فاکتورها > بیشتر از راست به چپ)، `axisDirection == left` برای PageView،
   `ScrollConfiguration` = `AzinScrollBehavior`، `Clip.hardEdge`، پرکردن دقیق viewport توسط
   صفحهٔ فعال، درگ به چپ در تب ۰ = overscroll بدون جابه‌جایی صفحه، درگ راست = تب ۱، درگ چپ =
   بازگشت، تپ هر ۴ تب و بررسی Semantics `selected`، و نبود `StretchingOverscrollIndicator` /
   `StretchEffect` در هر ۴ تب.
2. **RTL strips stay inside the viewport and do not stretch**: ترتیب راست‌به‌چپ و حاشیهٔ ۱۸dp
   نوار برندهای خانه، کارت آخر در انتهای نوار کاملاً داخل حاشیه، overscroll لبهٔ شروع (درگ چپ در
   offset=0) و لبهٔ پایان (درگ راست در maxScrollExtent) بدون کشش/جابه‌جایی و بدون تصاحب ژست توسط
   PageView؛ همین بررسی‌ها برای چیپ‌های برند و دستهٔ قیمت‌نامه (فاصلهٔ ۱۸+۷dp، ترتیب RTL، overscroll
   لبهٔ شروع دسته‌ها).
3. **tab state survives swipes and nav taps**: حفظ متن جست‌وجوی «زانویی» و offset اسکرول
   قیمت‌نامه بعد از سوایپ به خانه/بازگشت؛ حفظ offset اسکرول خانه بعد از رفت‌وبرگشت به «بیشتر»؛
   زنده‌ماندن هر ۴ صفحه (`skipOffstage: false`).
4. **tap on a tab during a multi-tab animation wins**: تپ «بیشتر»، ۸۰ms صبر، تپ «پیش‌فاکتورها» ⇒
   پایان روی صفحهٔ ۲ و انتخاب درست نوار؛ سپس دو تپ پشت‌سرهم ⇒ تپ آخر برنده.
5. **all four tabs lay out without overflow**: تپ هر ۴ تب، بررسی پرکردن دقیق viewport، اسکرول
   لیست عمودی اصلی تا میانه و انتها (برای lay out شدن ردیف‌های خارج از صفحه) و بررسی نبود
   RenderFlex/exception.

دو تست سراسری: overscroll نوار برند با درگ راست (در محدودهٔ اسکرول) فقط اسکرول می‌کند و کشش ایجاد
نمی‌کند؛ و `AzinScrollBehavior` از نوع `MaterialScrollBehavior` است.

### ۵.۲ پوشش `v3_rtl_surfaces_test.dart` (۲۴ تست)

در هر ۴ اندازه: شیت «ثبت سایز سفارشی» (حالت عادی + حالت مبهم `4*110` با ChoiceChip)، شیت «گزارش
خطا» در بالا و انتهای فرم، شیت «افزودن کالا از قیمت‌نامه» (+ جست‌وجو)، دیالوگ تأیید خروج، و شیت
جزئیات/قیمت کالا از قیمت‌نامه. همه با `ErrorCollector` (هر RenderFlex/exception ⇒ fail) و بررسی
داخل‌ماندن دکمه‌ها/محتوا در عرض صفحه. PNGها: `screen_custom_size_*`،
`screen_custom_size_ambiguous_*`، `screen_report_issue_*`، `screen_report_issue_bottom_*`،
`screen_catalog_picker_*`، `screen_catalog_picker_search_*`، `screen_confirm_dialog_*`،
`screen_catalog_variant_sheet_*`.

### ۵.۳ پوشش `v2_screens_test.dart` و `v2_screenshot_test.dart` (۶۱ تست)

- `v2_screens_test` اکنون در **چهار اندازه** اجرا می‌شود (قبلاً فقط ۳۶۰×۸۰۰ و ۴۱۲×۹۱۵):
  Catalog (جست‌وجو/فیلتر/مرتب‌سازی)، Compare، Models، Lead، Notifications+detail، About+links،
  UpdateSheet، ScanSheet، PriceSourceSheet، InvoicePreview، InvoiceEditor (۳ حالت اسکرول) ⇒
  ۱۱ × ۴ = ۴۴ تست + ۹ تست stress ۳۲۰×۵۶۸@۱٫۲۵ + ۴ تست دسترس‌پذیری = ۵۷ تست.
- `v2_screenshot_test`: ۴ اندازه × auth/home/catalog/invoices/more؛ هاست اکنون
  `AzinScrollBehavior` دارد.
- همهٔ `screen_*` و `home/catalog/invoices/more/auth_*` در این اجرا بازتولید شدند؛ فایل‌های
  `*_393x873` و `*_480x960` برای صفحات `screen_*` تازه‌ساخته شدند.

### ۵.۴ شواهد تصویری جدید (`v3_*`)

| الگو | محتوا |
|---|---|
| `v3_swipe_mid_<size>.png` | سوایپ خانه→قیمت‌نامه در حالت نگه‌داشته‌شده: صفحهٔ خانه به راست رفته و قیمت‌نامه از چپ وارد شده؛ هر دو در لبهٔ viewport برش خورده‌اند |
| `v3_tab_catalog_<size>.png` | قیمت‌نامه پس از تثبیت، دقیقاً `[0, width]` |
| `v3_strip_overscroll_<size>.png` | نوار برندها در overscroll لبهٔ شروع (درگ چپ) — بدون کشش/جابه‌جایی |
| `v3_strip_end_<size>.png` | نوار برندها در انتهای RTL؛ کارت آخر کامل و با حاشیهٔ ۱۸dp |

بررسی چشمی من روی `v3_swipe_mid_360x800.png` و `v3_strip_overscroll_360x800.png`: صفحهٔ خانه در
حین سوایپ از راست خارج و قیمت‌نامه از چپ وارد می‌شود و در overscroll نوار، محتوا جابه‌جا/کشیده
نشده است. (آیکون‌های Material در رندر `flutter_tester` به‌صورت مربع نمایش داده می‌شوند چون فونت
MaterialIcons در این تست بارگذاری نمی‌شود؛ این از قبل هم بود و به چیدمان ربطی ندارد.)

## ۶. محدودیت‌ها / NOT TESTED

- **دستگاه/امولاتور واقعی: NOT TESTED در این ممیزی.** هیچ اسکرین‌شات یا نتیجهٔ اجرای واقعی
  اندروید در این سند نیست؛ آن بخش جداگانه توسط Lead/CI انجام می‌شود. رفع بریدگی روی دستگاه
  باید با آن شواهد تأیید شود.
- **تحویل ژست از لیست افقی به PageView**: سوایپ تب فقط از نواحی غیرافقی (هدر/بدنه) شروع می‌شود؛
  داخل نوار برند یا چیپ‌های دسته، ژست به لیست داخلی می‌رسد و حتی در لبهٔ لیست به PageView
  تحویل داده نمی‌شود. این محدودیت عمداً بدون تغییر رها شد (جلوگیری از رفتار غیرمنتظرهٔ اسکرول).
- **Golden/pixel-diff**: تست‌های PNG «رندر واقعی + بررسی نبود exception/overflow» هستند اما
  مقایسهٔ پیکسلی خودکار (golden) اضافه نشد؛ شواهد بصری برای بازبینی انسانی/CI هستند.
- **Overscroll سیستم/ناوبری حرکتی اندروید** و رفتارهای خاص OEM پوشش داده نشد.
- پدینگ‌های فیزیکی باقی‌مانده در `invoice_editor_screen.dart` (۲ مورد) از نظر RTL درست‌اند و
  دست‌نخورده ماندند.
- تست‌های `v3_shell_rtl_test` مقادیر `pixels` و نبود `StretchEffect` را می‌سنجند؛ رنگ/شدت
  glow به‌صورت پیکسلی assert نشده است.
- اجرای کامل کل مجموعه تست Flutter و همچنین `dart format` نهایی روی همهٔ فایل‌ها در این نشست
  انجام نشد (فایل‌های تغییریافتهٔ این ممیزی با `dart format` فرمت شده‌اند).

## ۷. بازتولید

```powershell
cd D:\myproject\ettehad-proforma\app
$env:FLUTTER_STORAGE_BASE_URL = 'https://mirrors.cloud.tencent.com/flutter'
$env:PUB_HOSTED_URL          = 'https://pub.flutter-io.cn'
& 'C:\src\flutter-3.50.2\bin\flutter.bat' test --no-pub test/v3_shell_rtl_test.dart
& 'C:\src\flutter-3.50.2\bin\flutter.bat' test --no-pub test/v3_rtl_surfaces_test.dart
& 'C:\src\flutter-3.50.2\bin\flutter.bat' test --no-pub test/v3_swipe_visual_test.dart
& 'C:\src\flutter-3.50.2\bin\flutter.bat' test --no-pub test/v2_screenshot_test.dart test/v2_screens_test.dart
& 'C:\src\flutter-3.50.2\bin\flutter.bat' analyze --no-fatal-infos --no-fatal-warnings
```

نکتهٔ محیط (خارج از مخزن، در commit نیست): SDK موجود در `C:\src\flutter-3.50.2` ابتدا Dart SDK
ناقص داشت (`dart-sdk/lib` وجود نداشت ⇒ `dart compile kernel` و hook بومی `objective_c` شکست
می‌خورد). فایل درست `dart-sdk-windows-x64.zip` با حجم ۲۳۱٬۴۶۹٬۷۴۷ بایت از آینهٔ Tencent دریافت و
استخراج شد؛ `FLUTTER_NATIVE_ASSETS=false` راه‌حل نیست چون `litertlm_dart`/`objective_c` آن را
الزامی می‌کنند. این تعمیر فقط روی SDK ماشین انجام شد و به repo ربطی ندارد.

## ۸. ارجاع‌ها

- `app/lib/features/shell/main_shell.dart`
- `app/lib/core/theme/app_scroll_behavior.dart`
- `app/lib/app.dart` (نصب `AzinScrollBehavior` روی `MaterialApp`)
- `app/test/v3_shell_rtl_test.dart`، `app/test/v3_rtl_surfaces_test.dart`،
  `app/test/v3_swipe_visual_test.dart`
- `docs/screenshots/README.md` و PNGهای `v3_*` / `screen_*`
- سندهای قدیمی‌تر مربوط به V3 (`docs/testing/V3_TEST_REPORT.md` و Matrix) توسط Lead/سایر
  agentها به‌روزرسانی می‌شوند و جزو دامنهٔ این ممیزی نبودند.
