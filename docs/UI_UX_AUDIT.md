# ممیزی UI/UX — نسخه ۲

## آنچه رفع شد (با شواهد اجرای واقعی)
1. **صفحه ورود — Safe Area/Overflow (درخواست فوری مالک):**
   - علت: `AppBackground` فقط `SafeArea(bottom:false)` داشت؛ `AuthScreen` بدون `SafeArea(bottom:true)` و با `resizeToAvoidBottomInset:false` + `padding bottom:` دستی؛ در صفحه‌های کوتاه/کیبورد محتوا زیر نوار ناوبری می‌رفت و ردیف‌های افقی Overflow داشتند.
   - رفع: `SafeArea(top:false,bottom:true)` + `resizeToAvoidBottomInset:true` + یک `SingleChildScrollView` با `minHeight` امن + چیدمان فشرده بر اساس ارتفاع واقعی + `Wrap` در ردیف گام/ویرایش شماره + `Flexible` در ردیف ارسال مجدد + فوکوس و اسکرول خودکار به دکمه.
   - تست: `app/test/auth_layout_test.dart` — ۱۰ تست: ۵ اندازه (۳۶۰×۸۰۰، ۳۹۳×۸۷۳، ۴۱۲×۹۱۵، ۴۸۰×۹۶۰، ۳۲۰×۵۶۸)، کیبورد ۲۸۰px، گام کد، پیام خطا، TextScale ۱.۲۵. همه pass با فونت واقعی Vazirmatn.
   - **مدرک تصویری امولاتور: هنوز نه** (BLOCKER-004 موقت).
2. **کنتراست متن:** `goldSoft` (آلفا ۲۰٪) به‌عنوان رنگ متن در ۲۱ نقطه استفاده شده بود (نسبت ≈1.47:1). توکن `goldText #FFE3A3` (۱۱٫۹:۱ روی surfaceHigh) جایگزین شد؛ `textLow` از #7183A0 به #8A9BB8 (۵٫۳۱:۱) ارتقا یافت. (bdf0aff)
3. **ردیف فیلترهای پیش‌فاکتورها:** Row با Spacer → Wrap (جلوگیری از Overflow در ۳۶۰dp).
4. **گام ۲ ورود:** متن بر اساس وضعیت واقعی کانال‌های تحویل (ایمیل/تلگرام/پنل) نمایش داده می‌شود.

## آنچه باقی است (اجرا نشده)
- بازبینی بصری همهٔ صفحات روی امولاتور در ۴ اندازه و اسکرین‌شات قبل/بعد (T-002/T-019).
- دکمه‌های ۳۲px تعداد، چیپ‌های ۳۰px، ۱۱۵ fontSize زیر ۱۱، Semantics محدود (۳)، clamp شدن textScale (app F-27) — نیازمند تغییر Design System.
- ادعاهای نادرست update (resume/امضا/اجبار) و draft autosave (F-07/F-10/F-11/F-21).
- OCR review gate (F-06)؛ multi-image AI (F-05).
- صفحات اسکن (کنار تصویر/ردیفی) و مرکز گزارش کاربران.

## ابزار اندازه‌گیری
- تست‌های widget با فونت واقعی Vazirmatn و MediaQuery padding/viewInsets واقعی.
- Contrast با محاسبه WCAG (نسبت‌ها در همین سند).
