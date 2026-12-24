# نقش‌ها و تیم

> **صداقت:** اجرای واقعی Multi-Agent در این محیط محدود بود: ۹ subagent راه‌اندازی شد؛ ۵ نفر (audit-backend، audit-app، audit-ops، audit-security، audit-ocr-pdf) کار را کامل کردند یا گزارش دادند؛ ۴ نفر (pdf-engine، ocr-data، pm-docs، pm-docs-2) به‌دلیل محدودیت سهمیه مدل (QUOTA/429) نیمه‌کاره متوقف شدند و بک‌اند نیز پس از ارسال قرارداد متوقف شد. بنابراین بخشی از نقش‌ها به‌صورت «workstream» توسط lead انجام شد و ادعای اجرای ۱۵ عامل واقعی وجود ندارد.

| # | نقش | مسئول واقعی | ورودی | خروجی | وابستگی | معیار پذیرش | تست/گزارش |
|---|---|---|---|---|---|---|---|
| 1 | Chief Product Architect | lead | الزامات مالک، audits | معماری v2، تصمیمات | — | هماهنگی قرارداد app/backend | DECISION_LOG |
| 2 | Project Manager / Delivery Lead | lead | audits | ماتریس، TODO، این اسناد | — | ۷۳ ردیف + شمارش | REQUIREMENTS_MATRIX |
| 3 | Senior Flutter Architect | lead | app-audit | مدل‌ها/کنترلر/UI | audits | 152 تست pass | v2_finance_parser/v2_invoice_revision |
| 4 | Senior Backend Architect | subagent backend + lead | backend-audit | plugin 2.0.0 | audits | قرارداد نهایی | ac4d785؛ lint |
| 5 | UI/UX Lead | lead (کار نیمه‌کاره) | app-audit | بازطراحی صفحات | emulator | اسکرین‌شات قبل/بعد | در انتظار امولاتور |
| 6 | Design System Engineer | lead | theme/common | توکن‌ها، کنتراست | — | WCAG AA | goldText/textLow (bdf0aff) |
| 7 | PDF Engineering Specialist | subagent pdf-engine (نیمه‌کاره) | docs/MODELS | PDF مرجع/QR | — | تست مرجع | هنوز نه |
| 8 | OCR & Document AI Specialist | subagent ocr-lab (نیمه‌کاره) | docs/MODELS | بنچمارک | data | ≥۸ موتور | هنوز نه |
| 9 | Handwriting Recognition Researcher | subagent ocr-data (نیمه‌کاره) | منابع عمومی | ۱۰۰ نمونه+GT | — | ۱۰۰ نمونه مجاز | هنوز نه |
| 10 | OpenCode Go & AI Integration Specialist | lead | — | گزارش/Provider | — | ارزیابی واقعی | هنوز نه |
| 11 | Search & Multimodal Embedding Specialist | lead | — | OpenEmbed/جست‌وجوی فازی | OCR | امتیاز شباهت | هنوز نه |
| 12 | Database & Data Integrity Engineer | backend + lead | schema | migration 2.0.0 | — | migration/revisions | dbDelta idempotency؛ rollback نه |
| 13 | Cybersecurity Specialist | subagent audit-security | repo | ۱۵ یافته | — | ۰ Critical | security-audit.md |
| 14 | QA Automation Engineer | lead | — | تست‌ها/شواهد | emulator | ≥۱۰۰ سناریو | 152 Flutter؛ API زنده v2 نه |
| 15 | Independent Technical Auditor | (هنوز اجرا نشده) | ماتریس/شواهد | تأیید مستقل | RC | بازتولید شواهد | BLOCKER |

## وضعیت subagentهای واقعی
| نام | نقش | نتیجه |
|---|---|---|
| audit-backend | ممیزی بک‌اند | کامل: ۲۵ یافته + ۶ الحاقیه |
| audit-app | ممیزی اپ | کامل: ۳۲ یافته + ۹ شکاف |
| audit-ops | ممیزی CI/انتشار | کامل |
| audit-security | امنیت/تاریخچه/وابستگی | کامل: ۱۵ یافته |
| audit-ocr-pdf | OCR/PDF | QUOTA — خروجی نیمه‌کاره (ocrpdf/) |
| ocr-data | مجموعه دست‌نویس | QUOTA — بدون خروجی |
| ocr-lab | بنچمارک | QUOTA — بدون خروجی |
| pdf-engine | PDF | QUOTA — فقط pdf_fixtures ناقص (حذف شد) |
| pm-docs/pm-docs-2 | اسناد | QUOTA — بدون خروجی؛ lead نوشت |
| backend | بک‌اند v2 | قرارداد نهایی داد؛ QUOTA پیش از پیاده‌سازی کامل؛ lead بخشی را پیاده کرد |
