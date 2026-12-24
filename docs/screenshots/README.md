# شواهد تصویری نسخه ۲

> **این‌ها اسکرین‌شات امولاتور نیستند.** در نبود شتاب سخت‌افزاری امولاتور (BLOCKER-004؛ لاگ‌ها در `_work/emu/`)، درخت واقعی ویجت‌های Flutter با فونت Vazirmatn و دادهٔ نمونهٔ تستی در `flutter_tester` رندر و با `RepaintBoundary.toImage` به PNG ذخیره شده‌اند. اندازهٔ منطقی هر تصویر در نام فایل است؛ رندر با `pixelRatio: 1.5` (مثلاً ۳۶۰×۸۰۰ → ۵۴۰×۱۲۰۰) انجام شده است.

- تست تولیدکننده: `app/test/v2_screenshot_test.dart` (۴ تست، همه PASS؛ هیچ RenderFlex/Overflow exception در این صفحات و اندازه‌ها ثبت نشد).
- اجرا: `cd app && flutter test --no-pub test/v2_screenshot_test.dart`
- دادهٔ نمونه: دو فاکتور آزمایشی با قیمت واقعی کالای کاتالوگ «زانویی ۹۰ درجه ۶ اینچ درزدار سنگین» (۲٬۹۲۰٬۰۰۰ تومان + ۹٪ مالیات = ۳٬۱۸۲٬۸۰۰)؛ کاربر و اعلان نمونه. این داده‌ها فقط fixture تست‌اند و در دیتابیس محصول نیستند.

| صفحه | ۳۶۰×۸۰۰ | ۳۹۳×۸۷۳ | ۴۱۲×۹۱۵ | ۴۸۰×۹۶۰ |
|---|---|---|---|---|
| ورود (وضعیت فعلی پس از رفع SafeArea/Overflow) | [auth_360x800.png](auth_360x800.png) | [auth_393x873.png](auth_393x873.png) | [auth_412x915.png](auth_412x915.png) | [auth_480x960.png](auth_480x960.png) |
| خانه | [home_360x800.png](home_360x800.png) | [home_393x873.png](home_393x873.png) | [home_412x915.png](home_412x915.png) | [home_480x960.png](home_480x960.png) |
| قیمت‌نامه | [catalog_360x800.png](catalog_360x800.png) | [catalog_393x873.png](catalog_393x873.png) | [catalog_412x915.png](catalog_412x915.png) | [catalog_480x960.png](catalog_480x960.png) |
| پیش‌فاکتورها | [invoices_360x800.png](invoices_360x800.png) | [invoices_393x873.png](invoices_393x873.png) | [invoices_412x915.png](invoices_412x915.png) | [invoices_480x960.png](invoices_480x960.png) |
| بیشتر | [more_360x800.png](more_360x800.png) | [more_393x873.png](more_393x873.png) | [more_412x915.png](more_412x915.png) | [more_480x960.png](more_480x960.png) |

## آنچه هنوز تصویر ندارد
اسکرین‌شات **قبل از اصلاح** ورود (نسخه v1 در تصویر ثبت نشده؛ شواهد قبل از اصلاح = کد commit `e97ea86` + توضیح در `docs/UI_UX_AUDIT.md`)، صفحات ویرایشگر/پیش‌نمایش/اسکن/مدل‌ها/لید/اعلان‌ها/شیت‌ها، و هر صفحه روی دستگاه/امولاتور واقعی. پس از رفع BLOCKER-004 باید تصاویر امولاتور در همین پوشه افزوده شود.
