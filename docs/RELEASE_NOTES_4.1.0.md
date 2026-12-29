# پیش‌فاکتور آذین — نسخه ۴٫۱٫۰ (build 6) — Release Candidate

> **وضعیت:** نامزد انتشار روی شاخهٔ `feature/v4-scan-reconstruction`،
> ساخته‌شده برای تأیید مالک؛ **هنوز منتشر یا روی پروداکشن مستقر نشده**.
> `versionCode=6`، اندروید ۱۱+ (arm64-v8a)، همان کلید امضای نسخه‌های قبلی.
> این نسخه یک گام **استخراج/AI** روی پایهٔ ۴٫۰٫۰+۵ است و **به‌روزرسانی
> اجباری/امن را کامل نمی‌کند** (وضعیت در
> `docs/update/MANDATORY_UPDATE_V5_STATUS.md`).

## تغییرات اصلی

- **شرایط پرداخت (`payment_terms`):** در قرارداد AI سرور (system prompt،
  schema، normalize) و کلاینت (ExtractionResult، draft metadata، serialize/
  deserialize) اضافه شد؛ در صفحهٔ بازبینی به‌صورت کارت «شرایط پرداخت» نمایش
  داده می‌شود. اگر سند شرایط پرداخت نداشته باشد خالی می‌ماند و مدل اجازهٔ حدس
  ندارد.
- **ورودی فایل تصویر/TIFF:** گزینهٔ جدید «انتخاب فایل تصویر
  (JPG/PNG/WEBP/TIFF)» در شیت اسکن؛ TIFF/TIF روی دستگاه decode و برای گیت‌وی
  vision به JPEG تبدیل می‌شود (فایل اصلی دست‌نخورده می‌ماند). برچسب منبع
  «فایل تصویر» در بازبینی/تاریخچه.
- **سرور ۲٫۲٫۰ — تست اتصال و کشف مدل ادمین:** دکمهٔ «تست اتصال و دریافت
  فهرست مدل‌ها» با `GET /models` (فقط `manage_options` + nonce)، نمایش
  auth/HTTP/latency/مدل‌های موجود/غایب؛ کلید API هرگز نمایش/ذخیره نمی‌شود.
- **سرور ۲٫۲٫۰ — سلامت تجمعی:** ثبت شمارنده‌های موفق/ناموفق، آخرین تأخیر و
  خطای هر مدل از تلاش‌های واقعی `/ai/extract` و جدول سلامت در پنل.
- **ابزار امضای مستقل مانیفست:** `scripts/update-manifest-sign.mjs`
  (Ed25519، self-test 19/19) و قرارداد
  `docs/reconstruction/UPDATE_MANIFEST_V5_CONTRACT.md`؛ **متصل به انتشار/اپ
  نیست** و قابلیت به‌روزرسانی اجباری محسوب نمی‌شود.

## آنچه در این نسخه نیست

- تأیید امضای مانیفست در اپ، سیاست اجباری سمت سرور، گیت قبل از MainShell،
  بررسی دوره‌ای/resume، سرعت/زمان، پیش‌بررسی گواهی APK، پشتیبان/بازیابی و
  rollback.
- cache/idempotency درخواست‌های AI، آداپتور بومی Anthropic، تست مستقیم
  OpenAI/Gemini/Qwen/DeepSeek/GLM/Ollama.
- نصب/بنچمارک PaddleOCR/Docling/MinerU/Surya/EasyOCR.
- دقت اثبات‌شده روی ۱۰۰۰ دست‌نویس واقعی / ۲۰۰ عکس واقعی / ۱۰۰ PDF واقعی.

## شواهد و تأیید

- مستندات: `docs/AI_CONNECTIVITY_V5.md`،
  `docs/OCR_ENGINE_EVALUATION_V5.md`،
  `docs/reconstruction/REMAINING_ERRORS_AND_BLOCKERS.md`.
- شواهد probe زنده: `docs/ocr/evidence/v5-connectivity/models-discovery.json`.
- نتایج CI/امضا/هش/قرارداد و E2E این نسخه پس از تکمیل پایپ‌لاین در
  `docs/RELEASE_VERIFICATION.md` و `docs/reconstruction/RELEASE_APPROVAL_V5.md`
  ثبت می‌شود.
  - CI `52519460156` روی `3c9b411`: **success**، Flutter **698/698**، analyze
    0 error، backend lint و Android build سبز.
  - E2E `52519460142`: **success**، 15/15 assertion groups، 34/34 mock
    checks، plugin 2.2.0.
  - Release dry-run `52519484610`: **success** (بدون انتشار/تگ)؛ APK 76,124,523
    بایت SHA-256 `a1eb6c5c6c2b7c8b9d9e1ea64d97e4c5618e3a03b0b1ca42444a543edf586287`؛
    AAB 60,329,259 بایت SHA-256
    `f2dfafc49a22916e90ab1d334c1e6c3afff16a6d34279d260cf83be5e06a10c5`؛
    هر دو با گواهی production. بستهٔ تحویل:
    `D:\myproject\azin-deliverables\v4.1.0-rc`.

## محدودیت‌های شناخته‌شده

- دقت استخراج روی دادهٔ واقعی/دست‌نویس همچنان اندازه‌گیری نشده (BLOCKED).
- تست ادمین جدید روی WordPress واقعی/مرورگر انجام نشده؛ فقط تست واحد PHP.
- 4.1.0+6 فقط پس از موفقیت CI/ساخت/امضای همان commit «تأییدشده» تلقی می‌شود.
