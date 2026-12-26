# تاریخچه تغییرات (مدیریت پروژه)

## 2026-12-24 — کارگاه نسخه ۲
- ممیزی‌ها: backend (۲۵+۶)، app (۳۲+۹)، security (۱۵)، ops؛ کپی در `docs/audits/`.
- OTP خودکار: ایمیل + تلگرام + پنل مدیر؛ پلاگین 1.2.0 زنده؛ تست واقعی ایمیل/تلگرام — `bba4e74`.
- رفع صفحه ورود (SafeArea/کیبورد/Overflow) + ۱۰ تست چیدمان — `bba4e74`.
- مالی دقیق BigInt/مالیات ۲رقمی، تخفیف درصدی AI، valid_until، قیمت ۶رقمی، صفحه‌بندی کامل، goldText/textLow — `bdf0aff`.
- نسخهٔ ۲ بک‌اند: Immutable/Revisions/History/Idempotency، OTP verify rate-limit/atomic — `ac4d785` + UI اصلاح سند و ۲ تست.
- حذف workflow موقت OTP relay (نشت شماره) و پاک‌سازی run — `df1424f`.
- ماتریس ۷۳ ردیف + TODO + اسناد مدیریت پروژه.

## 2026-12-26 — مرکز گزارش، آزمایشگاه و اتصال موتور سایز
- اپلیکیشن `2.0.0+3` (commit `f1f2bec`)، موتور سایز `size_engine.dart` + ۶۹ تست (commit `53e3836`)، اسناد OCR/امنیت (commit `8aef86c`)، UI/دسترس‌پذیری + T1.6b/B-019 (commit `a46a9c1`).
- بک‌اند مرکز گزارش کاربران `class-azin-reports.php` + آزمایشگاه `class-azin-lab.php` + جداول جدید و DB 2.1.0 + تست PHP ۱۵۹ pass (commit `0098301`).
- اپ: فرم گزارش خطا با رضایت صریح و پیوست تصویر، ورودی از همهٔ صفحه‌های اصلی، multipart upload + ۵ تست (commit `688cf76`).
- اتصال موتور سایز به جست‌وجوی کاتالوگ و انتخاب کالای پیش‌فاکتور با دلیل تطبیق و هشدار معادل نبودن + ۶ تست؛ Suite Flutter **۳۳۹/۳۳۹** pass، analyze ۰ error (`688cf76`).
- تاریخچهٔ تغییر وضعیت گزارش‌ها: جدول `report_events` + DB `2.2.0`، ثبت رویداد در ایجاد/ویرایش/تغییر وضعیت/انتقال آزمایشگاه، REST مدیر `GET /admin/reports/{id}/events`، تاریخچه در جزئیات گزارش کاربر (بدون یادداشت داخلی) و جدول تاریخچه در پنل مدیر + تست‌های PHP و E2E.
- سایز سفارشی سرتاسری: جدول `custom_sizes` + DB `2.3.0`، REST `/custom-sizes` و `/admin/custom-sizes/{id}`، پنل مدیر `#azin-custom-sizes`، اپ `custom_size_sheet.dart` و دکمهٔ ثبت در کاتالوگ، FakeAppController، تست PHP/E2E؛ هیچ سایز سفارشی محصول رسمی نمی‌شود.
