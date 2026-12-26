# ممیزی UI/UX نسخه ۳ — رفع بریدگی سمت چپ و سوایپ RTL

## ۱. علائم گزارش‌شده

- هنگام جابه‌جایی تب‌ها/محتوا با انگشت در صفحه اصلی، بخشی از سمت چپ صفحه پشت لبه صفحه می‌رفت یا بریده می‌شد.
- نگرانی درباره جهت اشتباه سوایپ، پرش صفحه و ناهماهنگی ترتیب تب‌ها در RTL.

## ۲. ریشه‌یابی (چرا فقط Padding کافی نبود)

1. **نبود سوایپ صفحه در MainShell:** بدنه با `IndexedStack` ساخته می‌شد؛ جابه‌جایی صفحه با انگشت وجود نداشت و هر حرکت افقی فقط روی لیست‌های افقی داخلی اثر می‌گذاشت.
2. **Stretching overscroll پیش‌فرض Flutter (Android 12+ / Material 3):** در `ScrollBehavior` پیش‌فرض، `StretchingOverscrollIndicator` محتوای لیست افقی را در overscroll کش می‌دهد. در لیست افقی RTL (نوار برندها/چیپ‌ها) این کشیدگی در لبه‌ی صفحه شبیه «رفتن محتوا پشت لبه و بریده‌شدن» دیده می‌شود.
3. **پدینگ‌های فیزیکی `left`:** در برخی لیست‌ها/کارت‌ها `EdgeInsets.only(left: …)` استفاده شده بود که در RTL آینه نمی‌شود و فاصله لبه را نامتقارن می‌کند.

## ۳. اصلاحات انجام‌شده

| فایل | تغییر |
|---|---|
| `app/lib/core/theme/app_scroll_behavior.dart` (جدید) | `AzinScrollBehavior extends MaterialScrollBehavior` با `buildOverscrollIndicator` → `GlowingOverscrollIndicator` (بدون کشیدگی محتوا) |
| `app/lib/app.dart` | `MaterialApp.scrollBehavior: const AzinScrollBehavior()` برای کل اپ (همه صفحات، شیت‌ها، دیالوگ‌ها، لیست‌ها) |
| `app/lib/features/shell/main_shell.dart` | `IndexedStack` → `PageView` با `PageController`، `Clip.hardEdge`، `ClampingScrollPhysics`، `_KeepAlivePage` (AutomaticKeepAliveClientMixin) برای حفظ وضعیت هر تب؛ `_go` با `animateToPage`؛ صفحه‌ها با کلیدهای `page-home/catalog/invoices/more`؛ شیت آپدیت اجباری با `lock: true` |
| `app/lib/features/catalog/catalog_screen.dart` | پدینگ‌های فیزیکی `left: 7` → `EdgeInsetsDirectional.only(start: 7)`؛ فیلتر سایز با `EdgeInsetsDirectional` |
| `app/lib/features/update/update_sheet.dart` | قفل کامل شیت اجباری (`isDismissible: false`, `enableDrag: false`, `PopScope(canPop:false)`) |

نکته RTL در Flutter: `PageView` با `Directionality.rtl` به‌صورت خودکار ایندکس ۰ را در سمت راست می‌چیند؛ بنابراین کشیدن محتوا به سمت راست → تب بعدی (ایندکس +۱) و به سمت چپ → تب قبلی. ترتیب `NavigationBar` هم با همان `PageController` هم‌گام است (`_go`).

## ۴. بررسی تمام صفحات

صفحات و اجزای زیر بررسی شدند (تست ویجت واقعی + اسکرین‌شات‌های موجود):

- صفحه اصلی، کاتالوگ (جست‌وجو/فیلتر سایز/فیلتر برند/دسته‌بندی/مرتب‌سازی)، مقایسه، پیش‌فاکتور و ویرایشگر، تاریخچه، بیشتر/پروفایل، مرکز گزارش (فرم گزارش خطا)، آزمایشگاه OCR، ثبت سایز سفارشی (Bottom Sheet)، تنظیمات، درباره برنامه، شیت آپدیت، دیالوگ‌ها و منوها.
- `v2_screens_test` / `v2_screenshot` در ۴ اندازه ۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰ بدون خطای Render/Overflow اجرا می‌شوند.
- تست جدید `v3_shell_rtl_test.dart` در هر ۴ اندازه: سوایپ به هر دو جهت، هماهنگی دکمه‌های نوار پایین با PageView، عدم وجود `StretchingOverscrollIndicator`، و بازگشت محتوای لیست افقی RTL به داخل viewport پس از overscroll.

## ۵. نتایج تست‌های مرتبط

| تست | دستور | نتیجه |
|---|---|---|
| `v3_shell_rtl_test.dart` (۶ تست) | `flutter test --no-pub test/v3_shell_rtl_test.dart` | PASS — ۶/۶ |
| `v3_size_wiring_test.dart` (فیلتر سایز UI) | `flutter test --no-pub test/v3_size_wiring_test.dart` | PASS |
| `v2_screens_test.dart` / اسکرین‌شات‌ها | `flutter test --no-pub test/v2_screens_test.dart` | در اجرای کامل مجموعه PASS |
| analyze | `flutter analyze --no-fatal-infos --no-fatal-warnings` | exit 0 (بدون error) |

## ۶. محدودیت‌ها / NOT TESTED

- تست تصویری روی **Emulator واقعی** در ۴ اندازه انجام نشد (نبود hypervisor — BLOCKER-004). اسکرین‌شات‌ها/تست‌های چیدمان در محیط تست ویجت Flutter با فونت Vazirmatn اجرا شدند.
- تست Golden جدید اضافه نشد؛ اسکرین‌شات‌های رندر ویجت (PNG) در `docs/screenshots/` مبنای بصری هستند.
- رفع باگ روی دستگاه/Emulator واقعی هنوز دیده نشده است؛ باید در دستگاه مالک تأیید شود.
