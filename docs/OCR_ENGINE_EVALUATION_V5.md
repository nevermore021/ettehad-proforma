# ارزیابی موتورهای OCR و استخراج اسناد — V5

تاریخ snapshot متادیتا: **2026-12-29T10:08:52Z** (GitHub API) و
**2026-12-29T12:17Z** (PyPI/npm و probe اتصال). این سند فقط **شواهد
بازیابی‌شده در همان زمان** را ثبت می‌کند؛ ستاره‌ها و تاریخ انتشار متغیرند و
هیچ‌کدام معیار کیفیت نیستند.

## 1. خلاصه تصمیم

برای این پروژه (اپ Flutter اندروید + پلاگین WordPress/PHP روی هاست اشتراکی)
**هیچ موتور سنگین Python/PyTorch/GPU در این دور نصب یا بنچمارک نشد**. مسیر
تأییدشده همان معماری V4 است:

1. PDF با متن بومی روی دستگاه خوانده می‌شود؛ PDF اسکن‌شده/تصویر به‌صورت
   vision-first به گیت‌وی سازگار با OpenAI (OpenCode Go) می‌رود.
2. پیش‌پردازش سبک روی دستگاه (چرخش/بزرگ‌نمایی/فشرده‌سازی) و تبدیل TIFF به
   JPEG؛ در این دور پشتیبانی ورود فایل تصویر TIFF/TIF اضافه شد.
3. استخراج ساختاریافته با مدل اصلی + fallback + verifier و قواعد قطعی
   (اعداد، جمع‌ها، تاریخ‌ها، شرایط پرداخت، اعتماد/بازبینی).
4. Tesseract فقط fallback اختیاری/آفلاین می‌ماند؛ کیفیت آن روی دست‌نویس واقعی
   اثبات نشده است.

اگر مالک یک سرویس Python جداگانه (VPS با RAM/CPU کافی یا GPU) فراهم کند،
**RapidOCR (ONNX Runtime)** یا **PaddleOCR** گزینه‌های منطقی‌تری برای
OCR محلی فارسی/جدول‌خوانی هستند؛ اما این پیشنهاد **بدون تست نصب/دقت** است و
نباید به‌عنوان قابلیت تحویل‌شده گزارش شود.

## 2. جدول snapshot (منبع: GitHub REST API)

| پروژه | Stars | لایسنس | آخرین Release (تاریخ UTC) | کامیت ۳۰ روز اخیر* | زبان/پشته |
|---|---:|---|---|---:|---|
| [PaddleOCR](https://github.com/PaddlePaddle/PaddleOCR) | 95,136 | Apache-2.0 | v3.8.0 (2026-12-03) | 1 | Python + PaddlePaddle |
| [Docling](https://github.com/docling-project/docling) | 72,558 | MIT | v2.159.2 (2026-12-23) | 100+ | Python |
| [MinerU](https://github.com/opendatalab/MinerU) | 88,840 | NOASSERTION | mineru-4.5.6-released (2026-12-26) | 100+ | Python |
| [Surya](https://github.com/datalab-to/surya) | 21,703 | Apache-2.0 | v0.24.1 (2026-12-04) | 23 | Python/PyTorch |
| [EasyOCR](https://github.com/JaidedAI/EasyOCR) | 30,255 | Apache-2.0 | v1.7.2 (2024-09-24) | 0 | Python/PyTorch |
| [Tesseract](https://github.com/tesseract-ocr/tesseract) | 78,150 | Apache-2.0 | 5.5.6 (2026-12-19) | 100+ | C++ |
| [DeepSeek-OCR](https://github.com/deepseek-ai/DeepSeek-OCR) | 24,284 | MIT | release ندارد؛ last push 2026-01-27 | 0 | Python + GPU |
| [DeepSeek-OCR-2](https://github.com/deepseek-ai/DeepSeek-OCR-2) | 3,782 | Apache-2.0 | release ندارد؛ last push 2026-02-03 | 0 | Python + GPU |
| [Qwen3-VL](https://github.com/QwenLM/Qwen3-VL) | 20,383 | Apache-2.0 | release ندارد؛ last push 2026-01-30 | 0 | Python + GPU |

\* تعداد از endpoint کامیت‌های ۳۰ روزه؛ برای پروژه‌های پرترافیک سقف
`per_page=100` اعمال شده و «100+» یعنی حداقل ۱۰۰ کامیت در snapshot.

شواهد خام: `scripts/ocr-lab/v5_ocr_research_github.json` و
`scripts/ocr-lab/v5_ocr_research_pypi.json` (اسکریپت‌های بازیابی:
`v5_ocr_research_fetch.mjs` و `v5_ocr_research_pypi.mjs`).

## 3. هزینه/وابستگی‌های نصب (PyPI snapshot)

| بسته | نسخه | تعدد وابستگی مستقیم | حجم فایل‌های چرخ (wheel) در snapshot | نکته |
|---|---|---:|---:|---|
| paddleocr | 3.8.0 | 9 | 148 KB | به paddlex 3.8.0 با **72** وابستگی و paddlepaddle نیاز دارد |
| paddlepaddle | 3.3.1 | 9 | **2,020,491,040 B (~2.02 GB)** | کل wheelها؛ بزرگ‌ترین wheel 195 MB |
| docling | 2.159.2 | 1 | 5 KB | وابستگی‌های transitive سنگین (PyTorch/model) جدا محاسبه شود |
| mineru | 4.5.6 | 57 | 1.18 MB | ۵۷ وابستگی مستقیم |
| surya-ocr | 0.24.1 | 17 | 105 KB | نیازمند PyTorch |
| easyocr | 1.7.2 | 12 | 2.87 MB | نیازمند PyTorch؛ آخرین release 2024 |
| pytesseract | 0.3.13 | 2 | 14.7 KB | فقط wrapper؛ باینری Tesseract جدا لازم است |
| rapidocr | 3.10.1 | 13 | 27.3 MB | ONNX؛ گزینه سبک‌تر برای سرویس جدا |
| rapidocr-onnxruntime | 1.4.4 | 9 | 14.9 MB | نسخه قدیمی‌تر ONNX |
| torch | 2.16.0 | 19 | **9,065,835,094 B (~9.07 GB)** | ۱۹ وابستگی؛ عملاً برای هاست اشتراکی نامناسب |
| onnxruntime | 1.32.0 | 6 | ~528 MB | بدون GPU هم سنگین‌تر از کل پلاگین PHP است |
| transformers | 5.27.1 | 77 | 14.0 MB | ۷۷ وابستگی |
| vllm | 0.36.0 | 95 | 435 MB | ۹۵ وابستگی؛ GPU |
| tesseract.js (npm) | 7.0.0 | — | — | نسخه NPM؛ برای اپ Flutter بومی نیست |

**نکته:** حجم wheel با حجم مدل‌های دانلودی و حافظه اجرا برابر نیست؛ هیچ‌کدام
از این اعداد «هزینه نصب اندازه‌گیری‌شده روی سرور/اندروید» نیست. نصب انجام نشد،
چون هاست PHP اشتراکی امکان Python/PyTorch/GPU پایدار ندارد و اپ اندروید نیز
بسته ۲ تا ۹ گیگابایتی را نمی‌تواند حمل کند.

## 4. ارزیابی گزینه‌ها برای این پروژه

| گزینه | تناسب فنی | جمع‌بندی برای آذین |
|---|---|---|
| PaddleOCR | قوی در فارسی/چینی/جدول؛ فعال، لایسنس آزاد | برای سرویس Python جدا مناسب است؛ روی هاست فعلی/اندروید نصب نمی‌شود. نصب/دقت فارسی اندازه‌گیری نشده. |
| Docling | عالی برای PDF ساختاریافته/جدول؛ MIT | برای pipeline سند در سرور جدا؛ نه در PHP/اندروید. مدل‌های سنگین. |
| MinerU | تبدیل PDF پیچیده به Markdown/JSON | همان محدودیت؛ لایسنس NOASSERTION نیازمند بررسی حقوقی. |
| Surya | OCR/layout/table در ۹۰+ زبان | نیازمند PyTorch؛ مناسب سرویس GPU/سرور. |
| EasyOCR | ساده و شناخته‌شده | توسعه ۱۴ ماه متوقف (snapshot)؛ PyTorch سنگین؛ برای production جدید پیشنهاد نمی‌شود. |
| Tesseract | سبک، لایسنس Apache، C++ | تنها گزینه واقع‌گرایانه در دستگاه/سرور فعلی به‌صورت اختیاری. فارسی و جدول/دست‌نویس آن با داده واقعی سنجیده نشده. |
| DeepSeek-OCR / OCR-2 | مدل‌های vision-OCR جذاب | نیازمند GPU و کد/weights؛ release رسمی ندارند؛ عملاً برای این استقرار مناسب نیست. |
| Qwen3-VL | مدل vision-language قوی | GPU؛ release رسمی ندارد؛ در عوض Qwen از طریق گیت‌وی سرویس‌دهنده استفاده می‌شود. |
| معماری فعلی (PDF بومی + vision گیت‌وی + قواعد + Tesseract اختیاری) | بدون نصب سنگین، سازگار با اپ/هاست | **انتخاب‌شده**؛ دقت واقعی روی دست‌نویس همچنان BLOCKED است. |

## 5. چه چیزی در V5 اضافه شد (قابل اثبات)

- ورودی فایل تصویر در UI اسکن (`JPG/JPEG/PNG/WEBP/TIF/TIFF`) با تبدیل TIFF
  به JPEG برای گیت‌وی؛ تست `app/test/v5_extraction_tiff_test.dart` (۲ تست).
- استخراج و انتقال `payment_terms` در قرارداد AI (سرور/کلاینت) و نمایش کارت
  «شرایط پرداخت» در بازبینی؛ تست‌های Flutter (۳۱ تست فایل فیلدها، شامل
  `payment_terms`) و ۲۴ تست PHP `ai_v5_run.php`.
- هیچ موتور OCR جدیدی (PaddleOCR/Docling/MinerU/Surya/EasyOCR) نصب یا
  فراخوانی نشد.

## 6. محدودیت‌ها و کارهای لازم برای تصمیم بعدی

1. **بدون بنچمارک واقعی موتورها**: نه سرعت، نه RAM و نه دقت فارسی/جدول روی
   اسناد واقعی اندازه‌گیری نشد. جدول بالا فقط metadata است.
2. **داده واقعی**: ۰/۱۰۰۰ دست‌نویس، ۰/۲۰۰ عکس واقعی و ۰/۱۰۰ PDF واقعی
   چندصفحه‌ای (خارج از fixtureهای تولیدی) در دسترس نیست — همان B-1.
3. **رقابت/تکرارپذیری**: snapshot ستاره‌ها تاریخ‌دار است؛ برای به‌روزرسانی
   `node scripts/ocr-lab/v5_ocr_research_fetch.mjs` و
   `v5_ocr_research_pypi.mjs` را دوباره اجرا کنید.
4. اگر مالک سرویس OCR جدا بخواهد: پیشنهاد مشخص، API واحد `POST /document-ocr`
   روی سرور Python با RapidOCR/PaddleOCR و بازگرداندن متن+bbox+جدول، سپس
   همان گیت‌وی vision فعلی برای صحت‌سنجی نهایی است. قبل از آن باید لایسنس،
   RAM واقعی، پشتیبانی فارسی و هزینه GPU/CPU با تست سنجیده شود.

