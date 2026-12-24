# Design System — پیش‌فاکتور

## اصول
- فارسی/RTL واقعی، Mobile-First، تیره (سرمه‌ای)، تجاری و کم‌شلوغی.
- یک منبع توکن: `app/lib/core/theme/app_colors.dart` و `app_theme.dart` + کامپوننت‌های مشترک `app/lib/widgets/common.dart`.

## رنگ‌ها (تغییرات v2)
| توکن | مقدار | کاربرد | کنتراست |
|---|---|---|---|
| navy900 | #06142E | پس‌زمینه | — |
| surface / surfaceHigh | #0B1D3D / #10264D | کارت‌ها | — |
| gold | #E3B25A | لهجه/آیکون/برچسب درشت | ۸٫۵۸:۱ روی surface |
| **goldText** (جدید) | #FFE3A3 | **متن/عدد طلایی** | ۱۱٫۹:۱ روی surfaceHigh |
| goldSoft | 0x33E3B25A | فقط پس‌زمینه/پرکننده | — (هرگز متن نه) |
| textMid | #A9B8D0 | متن ثانویه | ۷٫۴۳:۱ |
| **textLow** (بهبود) | #8A9BB8 | متن کم‌رنگ | ۵٫۳۱:۱ (قبلاً ۳٫۸۸) |
| blue300 | #8AC6FF | لینک/اکشن | — |
| success/warning/danger | #39D98A / #FFB547 / #FF6B6B | وضعیت | — |

**قاعده:** رنگ‌های آلفا فقط برای پس‌زمینه/حاشیه؛ متن باید توکن opaque داشته باشد.

## فاصله‌گذاری و چیدمان
- padding افقی صفحات ۱۶–۲۰؛ کارت‌ها `GlassCard(padding: ۱۵–۱۸, radius: ۲۰–۲۲)`.
- در صفحه‌های اسکرول‌دار: `SafeArea` پایین + `SingleChildScrollView` + `minHeight` + `Center` برای صفحه‌های بلند؛ کیبورد با `Scaffold.resizeToAvoidBottomInset`.
- ردیف‌های افقی چندآیتمی → `Wrap` یا `Flexible`؛ بدون `Spacer` در کنار محتوای متغیر.
- دکمه اصلی: `GradientButton(height≈52)`؛ دکمه ثانویه: `SoftButton(height 44–48)`؛ حداقل هدف لمس توصیه‌شده ۴۸dp (بخشی از v1 کمتر است — بدهی).

## تایپوگرافی
- Vazirmatn (Regular/Medium/SemiBold/Bold/ExtraBold) embedded؛ عنوان صفحه ۲۰–۲۹، متن ۱۲–۱۴، برچسب ۱۰٫۵–۱۲.
- اعداد فارسی با `faDigits`/`formatNumber` (جداکننده هزار)، واحد «تومان».

## کامپوننت‌ها
`AppBackground`، `AppLogo`، `GlassCard`، `GradientButton`، `SoftButton`، `AppChip`، `InlineError`، `InfoBanner`، `Badge`، `SkeletonBox`، `EmptyState`، `OfflineBanner`، `showConfirmDialog`، `showAppSheet`، `showAppSnack`.

## بدهی‌های باقی‌مانده
- بسیاری از `fontSize`های literal کوچک؛ عدم پشتیبانی کامل از TextScale تا ۲٫۰؛ Semantics کم؛ برخی رنگ‌های literal؛ دکمه‌های ۳۲px.
