# TODO — اجرای نسخه ۲ پیش‌فاکتور آذین

> سند زنده. شناسه‌ها با `docs/project-management/MASTER_TODO.md` یکی هستند. فقط `VERIFIED` یعنی تأییدشده.

| Task ID | Goal | Requirement | عنوان | مسئول | وابستگی | وضعیت | معیار پذیرش | تست/مدرک | Commit/فایل | زمان | نتیجه واقعی |
|---|---|---|---|---|---|---|---|---|---|---|---|
| T-001 | G-V2 | P0-1 | اسکن تاریخچه و فهرست چرخش کلیدها | security | — | PARTIAL | audit-security: ۰ secret در Git؛ chat_id/موبایل افشا؛ rotation: wpcc_key/github_token/telegram_bot_token | پس از حذف relay اسکن نهایی و ثبت BLOCKER-002 | ۲h | نیمه | undefined |
| T-002 | G-V2 | P0-2, URGENT-UI-LOGIN, VIS-1 | امولاتور Android 11 + نصب APK + پیمایش + اسکرین‌شات | lead | resource download | IN_PROGRESS | system image x86_64-30 دانلود؛ AVD/بوت/نصب بعدی | — | ۴h | در جریان | undefined |
| T-003 | G-V2 | P0-3 | تست آپدیت v1→v2 حفظ داده/امضا | lead | T-002, T-012 | NOT_STARTED | — | — | ۳h | — | undefined |
| T-004 | G-V2 | P0-4, REL-1 | dry-run workflow انتشار | lead | — | NOT_STARTED | — | افزودن dry_run input و اجرای امن | ۳h | — | undefined |
| T-005 | G-V2 | FIN-1 | مالی دقیق Integer/BigInt و مالیات ۲رقمی | app | — | COMPLETED_UNTESTED | bdf0aff؛ ۱۱ تست pass؛ backend intdiv | تست زنده پس از استقرار | ۳h | انجام (تست واحد) | undefined |
| T-006 | G-V2 | FIN-2 | Immutable invoices + revisions/history + idempotency/revise UI | backend+app | — | PARTIAL | ac4d785؛ ۲ تست Flutter (fake API)؛ PHP lint | deploy + تست زنده/هم‌زمانی؛ هماهنگی UI کامل | ۸h | کد کامل، زنده نه | undefined |
| T-007 | G-V2 | SEC-1, SEC-2 | OTP verify rate-limit + atomic attempts؛ F-01 manifest signature؛ F-02 CI secrets | backend+ci | — | PARTIAL | rate-limit/atomic در ac4d785؛ manifest signature و pin actions نه | امضای manifest (Ed25519/PKCS7) + signer check APK | ۱۰h | — | undefined |
| T-008 | G-V2 | URGENT-OTP, P1-7 | OTP خودکار ایمیل+تلگرام+پنل؛ تست زنده؛ رابط SMS provider | backend | — | VERIFIED | زنده تست شد: request 29–31 delivery email=sent telegram=sent؛ email در صندوق تست دریافت شد؛ message_id 4453 | افزودن صف/تایم‌اوت و provider SMS | ۶h | انجام‌شده (بدون SMS) | undefined |
| T-009 | G-V2 | URGENT-UI-LOGIN | بازنویسی صفحه ورود با SafeArea/کیبورد/TextScale + ۱۰ تست | app | — | COMPLETED_UNTESTED | bba4e74؛ ۱۰ تست در ۵ اندازه pass | اسکرین‌شات امولاتور | ۳h | کد/تست انجام | undefined |
| T-010 | G-V2 | P1-1 | تطبیق قیمت‌ها با PDF منبع + گزارش مغایرت | pricing | — | NOT_STARTED | — | — | ۶h | — | undefined |
| T-011 | G-V2 | P1-2 | استخراج PL1405-08 و گزارش تغییرات (پس از تأیید مالک) | pricing | — | NOT_STARTED | PDF شناسایی شد | — | ۶h | منتظر تأیید | undefined |
| T-012 | G-V2 | P1-3 | ورود لیست قیمت از پنل (CSV/XLSX/PDF preview/publish/rollback) | backend | — | NOT_STARTED | قرارداد با backend نهایی شد | — | ۱۲h | — | undefined |
| T-013 | G-V2 | P1-4 | واحد فروش/تبدیل/اعتبار قیمت | app+backend | T-012 | NOT_STARTED | — | — | ۸h | — | undefined |
| T-014 | G-V2 | P1-5, PDF-1 | PDF مرجع (QR/مهر/امضا/چندصفحه/استخراج متن) | pdf | — | NOT_STARTED | v1 PDF پایه؛ pdf-engine نیمه‌کاره | — | ۱۰h | — | undefined |
| T-015 | G-V2 | P1-6, HW-1..3, OCR-1 | OCR دست‌نویس: ۱۰۰ نمونه+GT+بنچمارک+تصحیح ارقام فارسی | ocr | — | NOT_STARTED | v1: ۰/۱۲ مبلغ فارسی | — | ۳۰h | — | undefined |
| T-016 | G-V2 | P2-1..P2-3 | CRM/قیمت گروهی/تأیید/مقایسه فنی/سفارش/QR/نمایندگان/گزارش | backend+app | — | NOT_STARTED | قرارداد orders/verify طراحی شد | — | ۴۰h | — | undefined |
| T-017 | G-V2 | SIZE-1..7 | موتور سایزبندی و استانداردسازی ابعاد + ورودی آزاد + سایز سفارشی | catalog | — | NOT_STARTED | — | — | ۲۴h | — | undefined |
| T-018 | G-V2 | REP-1, LAB-1..3 | مرکز گزارش کاربران + آزمایشگاه ارزیابی AI | backend+app | — | NOT_STARTED | — | — | ۳۰h | — | undefined |
| T-019 | G-V2 | GAP-1, UI-1..3, NAV-1, DOC-UX-1 | ۳ قابلیت + بازسازی UI/UX + ۸ سند + اسکرین‌شات | ux+app | T-002 | NOT_STARTED | audit app انجام شد | — | ۴۰h | — | undefined |
| T-020 | G-V2 | PERF-1, QA-1 | بار/هم‌زمانی/بکاپ واقعی/Restore/Logging Trace | qa+ops | — | NOT_STARTED | — | — | ۱۶h | — | undefined |
| T-021 | G-V2 | DONE-1, REL-1, REL-2 | RC نسخه ۲: بامپ نسخه‌ها، بیلد امضاشده، SHA، توقف برای تأیید مالک | lead | T-002..T-020 | NOT_STARTED | — | — | ۱۲h | — | undefined |

## اولویت بعدی (ادامه از همین‌جا)

1. T-002 امولاتور: استخراج system image، ساخت AVD، بوت، نصب APK، اسکرین‌شات همهٔ صفحات (قبل/بعد).
2. T-006/T-012: ادامهٔ بک‌اند v2 (Price Versions، Orders، Verify، SMS provider) و تست محلی؛ استقرار فقط با تأیید مالک.
3. T-014 PDF مرجع و QR؛ T-015 OCR دست‌نویس؛ T-019 مستندات UX/شکاف‌ها با شواهد واقعی.
4. پس از تثبیت: T-021 بامپ نسخه ۲ و RC، توقف برای تأیید انتشار.

## شواهد کلیدی

- `_work/flutter_test_v2.log` → 152 pass؛ `_work/v2_finance_test.log` → 11 pass؛ `_work/v2_revision_test.log` → 2 pass؛ `_work/auth_layout_test.log` → 10 pass.
- `docs/audits/*.md` (۴ ممیزی).
- `docs/RELEASE_VERIFICATION.md` (v1).
- `docs/requirements/RECEIVED_DIRECTIVES.md` (بازسازی الزامات مالک).
