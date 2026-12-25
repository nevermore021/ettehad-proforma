# PL1405-08 — گزارش تأیید استخراج (T1.2b) و diff با PL1405-02 (T1.2c)

- تاریخ: ۱۴۰۵/۱۰/۰۴ (۲۰۲۶-۱۲-۲۵) — Asia/Tehran
- منبع: `iran-ettehad-1405.09.18.pdf` — SHA-256 `64f3250d7e505a9ee3d0780dc68cc51b8684a8cee9658e77935697e293212f80`، ۲ صفحه، خروجی Google Sheets (بدون خطوط افقی سلولی)
- خروجی: `backend/wordpress-plugin/data/catalog.iran-ettehad.PL1405-08.json` — SHA-256 `569c9c0cd5d01f6b3d81acd0e097163abf76a9f5a1eb29360cd34377df543249` (۶۲۴۰۳ بایت)
- شواهد: `C:\important_mohsen\_work\v2-audit\ie\` (بیرون مخزن)

## ۱. روش

| مرحله | ابزار | نتیجه |
|---|---|---|
| استخراج | `scripts/pricing/extract_iran_ettehad.py` (PyMuPDF، مختصات word/span) | EXIT=0 |
| self-check سرستون‌ها | `check_headers()` — کلمات header باید در ±۱۶ پوینت مرکز ستونِ اعلام‌شده باشند | ۱۱/۱۱ OK |
| negative test | ترتیب اشتباه ستون‌های CAP | fail: `no header word ['سنگین'] found above column heavy` ✓ |
| checksum | مجموع اعداد خام لایهٔ متن ↔ JSON | PASS |
| accounting | هر span ناحیهٔ داده دقیقاً یک مصرف‌کننده | ۸۱۷/۸۱۷ |
| راستی‌آزمایی سطح رندر (بدون OCR) | ترتیب کاراکترهای rawdict (visual x-order) == متن استخراج‌شده | ۴۰۲/۴۰۲ سلول قیمت، ۰ blank |
| negative (ارقام معکوس) | معکوس‌کردن ارقام → mismatch | ✓ |
| بازتولیدپذیری | اجرای دوبارهٔ extractor | JSON یکسان به‌جز `extracted_at` |
| اعتبارسنجی | `scripts/pricing/verify_catalogs.py` | «All pricing checks passed» EXIT=0 |

## ۲. اعداد

- ۱۶۷ variant در ۱۱ دسته: cap 14، nipple 9، double-nipple 9، elbow-45 9، elbow-180 12، reducer-inch 17، reducer-mm 29، tee-inch 23، tee-mm 28، springer 1، elbow-90 16
- ۳۴۳ سلول عددی، ۵۹ سلول «بدون قیمت» (`*`)، مجموع ۵,۴۸۴,۴۶۶,۰۰۰ تومان
- فونت‌ها embedded: ArialMT / Arial-BoldMT / Lora-Bold / TimesNewRomanPS-BoldMT

### یافتهٔ حیاتی: جابه‌جایی ستون‌های CAP
در PL1405-08 سرستون‌های جدول CAP نسبت به PL1405-02 جابه‌جا شده‌اند: word-level header `سنگین` x=[53.5,78.7] → ستون چپ (66.11) = **heavy**؛ `سبک` x=[113.2,133.0] → ستون راست (122.38) = **light**. بدون self-check، ۲۸ سلول قیمت کپ با برچسب سبک/سنگین جابه‌جا ثبت می‌شد. نسبت‌های یکنواخت با PL1405-02 (درزدار ≈×۱.۲۲–۱.۲۵، مانیسمان ≈×۱.۴–۱.۶) شاهد مستقل درستی برچسب‌هاست.

### اصلاحات سایزهای مخدوش
`5"*21/2"` → `5"*2 1/2"`، `6"*21*2"` → `6"*2 1/2"` (`source_size` حفظ می‌شود) → idها با کاتالوگ قدیم یکی شدند.

## ۳. diff با PL1405-02 (T1.2c)

`scripts/pricing/diff_ie_versions.py` + `scripts/pricing/ie_ratio_check.py` → `PL1405-08_vs_PL1405-02-diff.md/.json`، `PL1405-08_ratio_outliers.json`

| مورد | مقدار |
|---|---:|
| variant قدیم / جدید / matched | ۱۶۷ / ۱۶۷ / ۱۶۷ |
| added / removed | ۰ / ۰ |
| سلول عددی هم‌جفت | ۳۴۰ (همه تغییر کرده) |
| ستاره → قیمت | ۳: reducer-inch-10in-6in sch40 ۵۶,۷۰۰,۰۰۰؛ 10in-8in sch40 ۶۰,۴۸۰,۰۰۰؛ elbow90-16in sgp ۳۰۰,۰۰۰,۰۰۰ |
| قیمت → ستاره | ۳: elbow90-14in sch20، elbow90-16in sch20، reducer-mm-10-4 welded_heavy |

**۴ outlier نسبت** (همگی از لایهٔ متن PDF تأیید شدند — خطای لیست قدیم، نه استخراج): cap-4 heavy ۴۱۰,۰۰۰ → ۲۲۸,۰۰۰؛ elbow90-6in sch40 ۳۴M → ۷۵M؛ reducer-mm-8-3 sch40 ۳.۲M → ۷.۳۵M؛ tee-inch-10-6 sch40 ۷.۹M → ۱۹.۹۵M.

## ۴. چیزی که تأیید نشد

- **بازبینی تصویری: NOT TESTED.** مدلِ اجراکننده vision ندارد و Tesseract روی سیستم نصب نیست. جایگزین مکانیکی (rawdict visual-order، هیستوگرام ارقام، self-check سرستون، negative tests) انجام شد، اما **جای نگاه انسانی به رندرها را نمی‌گیرد**. رندرها برای بازبینی دستی: `_work/v2-audit/ie/render/` (p1.png, p2.png, p1_cap.png, p1_e90_top/bot.png, p2_tee_inch_range.png, p2_springer.png, p1_title.png).
- انتشار روی سایت زنده (نیازمند تأیید مالک) — در سند جداگانه: `PL1405-08_PANEL_IMPORT_TEST.md`.

## ۵. وضعیت TODO

| کار | وضعیت | دلیل |
|---|---|---|
| T1.2b | **COMPLETED** (نه VERIFIED) | بازبینی تصویری NOT TESTED |
| T1.2c | **VERIFIED** | diff کامل + outlierها از منبع تأیید |
