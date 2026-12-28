# شواهد تصویری نسخه ۲ و ۳

> **این‌ها اسکرین‌شات امولاتور یا دستگاه واقعی نیستند.** در نبود شتاب سخت‌افزاری امولاتور
> (BLOCKER-004)، درخت واقعی ویجت‌های Flutter با فونت Vazirmatn و دادهٔ نمونهٔ تستی در
> `flutter_tester` رندر و با `RepaintBoundary.toImage` به PNG ذخیره شده‌اند. اندازهٔ منطقی هر تصویر
> در نام فایل است؛ رندر با `pixelRatio: 1.5` (مثلاً ۳۶۰×۸۰۰ → ۵۴۰×۱۲۰۰) انجام شده است.
> **شواهد امولاتور/CI جداگانه توسط Lead تهیه می‌شود.**

## بازتولید (۲۰۲۶-۱۲-۲۸)

همهٔ ۱۵۹ فایل PNG این پوشه در اجرای ۲۰۲۶-۱۲-۲۸ با دستورهای زیر بازتولید/ساخته شدند (فایل‌هایی که
بایت‌هایشان تغییری نکرده در git «modified» نیستند):

```powershell
cd D:\myproject\ettehad-proforma\app
$env:FLUTTER_STORAGE_BASE_URL = 'https://mirrors.cloud.tencent.com/flutter'
$env:PUB_HOSTED_URL          = 'https://pub.flutter-io.cn'
& 'C:\src\flutter-3.50.2\bin\flutter.bat' test --no-pub test/v2_screenshot_test.dart test/v2_screens_test.dart   # 61/61 PASS
& 'C:\src\flutter-3.50.2\bin\flutter.bat' test --no-pub test/v3_swipe_visual_test.dart                          # 4/4 PASS
```

- تست‌های تولیدکنندهٔ اصلی: `app/test/v2_screenshot_test.dart` و `app/test/v2_screens_test.dart`
  (که اکنون در **چهار اندازه** اجرا می‌شود) و تست بصری جدید `app/test/v3_swipe_visual_test.dart`.
- دادهٔ نمونه: دو فاکتور آزمایشی با قیمت واقعی کالای کاتالوگ «زانویی ۹۰ درجه ۶ اینچ درزدار سنگین»
  (۲٬۹۲۰٬۰۰۰ تومان + ۹٪ مالیات = ۳٬۱۸۲٬۸۰۰)؛ کاربر و اعلان نمونه. این داده‌ها فقط fixture تست‌اند و
  در دیتابیس محصول نیستند.
- آیکون‌های MaterialIcons در `flutter_tester` بارگذاری نمی‌شوند و به‌صورت مربع دیده می‌شوند؛ این
  از قبل هم بود و فقط به فونت ربط دارد، نه چیدمان. این PNGها برای بازبینی چیدمان/RTL هستند و
  golden pixel-diff خودکار ندارند.

## ۱. چهار اندازهٔ الزامی (VIS-1)

| صفحه | ۳۶۰×۸۰۰ | ۳۹۳×۸۷۳ | ۴۱۲×۹۱۵ | ۴۸۰×۹۶۰ |
|---|---|---|---|---|
| ورود | [auth_360x800.png](auth_360x800.png) | [auth_393x873.png](auth_393x873.png) | [auth_412x915.png](auth_412x915.png) | [auth_480x960.png](auth_480x960.png) |
| خانه | [home_360x800.png](home_360x800.png) | [home_393x873.png](home_393x873.png) | [home_412x915.png](home_412x915.png) | [home_480x960.png](home_480x960.png) |
| قیمت‌نامه | [catalog_360x800.png](catalog_360x800.png) | [catalog_393x873.png](catalog_393x873.png) | [catalog_412x915.png](catalog_412x915.png) | [catalog_480x960.png](catalog_480x960.png) |
| پیش‌فاکتورها | [invoices_360x800.png](invoices_360x800.png) | [invoices_393x873.png](invoices_393x873.png) | [invoices_412x915.png](invoices_412x915.png) | [invoices_480x960.png](invoices_480x960.png) |
| بیشتر | [more_360x800.png](more_360x800.png) | [more_393x873.png](more_393x873.png) | [more_412x915.png](more_412x915.png) | [more_480x960.png](more_480x960.png) |

## ۲. صفحات و شیت‌ها در چهار اندازه (`screen_*`)

پوشش `v2_screens_test.dart` (۱۱ سناریو × ۴ اندازه = ۴۴ تست): قیمت‌نامه (پیش‌فرض/جست‌وجو/فیلتر
دسته/مرتب‌سازی)، مقایسه (تک‌برند و مشترک)، مدل‌ها (بالا و AI)، لید، اعلان‌ها + شیت جزئیات، درباره
(بالا و پیوندها)، شیت آپدیت، شیت اسکن، شیت منبع قیمت، پیش‌نمایش پیش‌فاکتور، ویرایشگر (بالا/اقلام/
جمع‌ها). نام‌گذاری: `screen_<نام>_<اندازه>.png`. برای هر نام، چهار فایل `360x800`، `393x873`،
`412x915`، `480x960` موجود است.

پوشش `v3_rtl_surfaces_test.dart` (۶ سناریو × ۴ اندازه = ۲۴ تست): شیت سایز سفارشی
(`screen_custom_size_*`)، سایز سفارشی مبهم (`screen_custom_size_ambiguous_*`)، شیت گزارش خطا
(`screen_report_issue_*` و `screen_report_issue_bottom_*`)، شیت انتخاب کالا
(`screen_catalog_picker_*` و `screen_catalog_picker_search_*`)، دیالوگ خروج
(`screen_confirm_dialog_*`)، شیت جزئیات کالا (`screen_catalog_variant_sheet_*`).

گروه stress: `screen_*_320x568_ts125.png` (۳۲۰×۵۶۸ با بزرگ‌نمایی متن ۱٫۲۵؛ خارج از ماتریس چهار
اندازه ولی بخشی از مجموعه تست).

## ۳. شواهد خاص V3 (سوایپ RTL و بریدگی سمت چپ)

`v3_swipe_visual_test.dart` (۴ اندازه × ۴ تصویر = ۱۶ PNG؛ ۴/۴ PASS):

| الگو | چه چیزی را نشان می‌دهد |
|---|---|
| `v3_swipe_mid_<size>.png` | سوایپ خانه→قیمت‌نامه در حالت نگه‌داشته: صفحهٔ خانه به راست رفته و قیمت‌نامه از چپ وارد شده؛ هر دو در لبهٔ viewport برش شده‌اند |
| `v3_tab_catalog_<size>.png` | قیمت‌نامه پس از تثبیت، دقیقاً `[0, width]` |
| `v3_strip_overscroll_<size>.png` | نوار برندهای خانه در overscroll لبهٔ شروع (درگ به چپ در offset=0) — بدون کشش/جابه‌جایی محتوا |
| `v3_strip_end_<size>.png` | نوار برندها در انتهای RTL؛ کارت آخر کامل و با حاشیهٔ ۱۸dp |

تست‌های عددی مرتبط (بدون تصویر) در `app/test/v3_shell_rtl_test.dart` (۲۲/۲۲ PASS) هستند: ترتیب
RTL نوار پایین و PageView، سوایپ دوطرفه، overscroll دو لبه بدون `StretchEffect`، حفظ وضعیت
تب‌ها، تپ در میانهٔ انیمیشن چندصفحه‌ای، و نبود overflow در هر ۴ تب/۴ اندازه. جزئیات در
`docs/ui/UI_UX_AUDIT_V3.md`.

## آنچه هنوز تصویر ندارد

اسکرین‌شات **قبل از اصلاح** (شواهد قبل = کد commitهای قبلی و توضیح در `docs/ui/UI_UX_AUDIT_V3.md`)،
و هر گونه اسکرین‌شات **دستگاه/امولاتور واقعی**. پس از رفع BLOCKER-004 یا اجرای CI تصویر امولاتور
باید در همین پوشه افزوده شود؛ این README و PNGها ادعای تأیید دستگاه ندارند.
