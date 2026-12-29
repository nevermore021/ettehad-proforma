# اتصال هوش مصنوعی — وضعیت V5 (4.1.0+6 / پلاگین 2.2.0)

این سند دقیقاً تفکیک می‌کند که **در کد این دور اضافه/تأیید شده**، **فقط با
probe زنده تست شده** و **هنوز تحقق نیافته است**. production و release
منتشرشده دست‌نخورده‌اند.

## 1. آنچه از V4 وجود داشت (و در 4.0.0+5 تأیید شد)

- آداپتور OpenAI-compatible در PHP (`class-azin-ai.php`) + هدرهای OpenCode
  (`Authorization` و `x-opencode-session`) و استفاده از `/models` برای
  محدودیت‌های temperature/thinking.
- فیلدهای ادمین برای URL، کلید (ماسک‌شده و بدون بازنمایش)، مدل اصلی،
  fallbackها (CSV)، مدل verifier و لیست مدل‌های قابل انتخاب.
- انتخاب مدل در اپ از `/app/config`، اعتبارسنجی allowlist سمت سرور،
  failover ترتیبی، سقف تلاش/زمان و verifier مستقل (فقط پرچم‌گذاری، بدون
  جایگزینی مقادیر اصلی).
- هر پاسخ `/ai/extract` شامل `latency_ms`، مدل درخواستی/استفاده‌شده،
  `fallback_used`، آرایه `attempts` با مدل/وضعیت/کد HTTP/تأخیر/خطا و نتیجه
  verifier است؛ این اطلاعات در تاریخچه اسکن هم منعکس می‌شود.
- E2E واقعی V4 (run `52492307307`) مسیر چندمدلی/fallback/verifier و
  استخراج PDF واقعی را روی هارنس محلی تأیید کرد (نه روی production).

## 2. افزوده‌های این دور (4.1.0+6 / 2.2.0)

### 2.1 سرور — تست اتصال/کشف مدل ادمین

- `Azin_AI::models_endpoint()` آدرس `/models` را از base URL، آدرس کامل
  `chat/completions` یا آدرس صریح `/models` می‌سازد.
- `Azin_AI::summarize_models_discovery()` پاسخ را **بدون کلید/هدر** خلاصه
  می‌کند: وضعیت HTTP، `accepted/rejected/unreachable`، تأخیر، تعداد مدل،
  تعداد مدل‌های تصویری، حضور مدل‌های پیکربندی‌شده و مدل‌های پیش‌فرض OpenCode
  که در فهرست نیستند، به‌همراه فهرست کامل (id + modality).
- `Azin_AI::discover_models()` فقط `GET {base}/models` را با `wp_remote_get`
  (timeout 20s، بدون redirect، sslverify) صدا می‌زند؛ هیچ completion/تصویری
  ارسال نمی‌کند و هزینه‌ای ندارد. نتیجه sanitized در option
  `azin_ai_last_discovery` نگه داشته می‌شود.
- در صفحه تنظیمات (فقط `manage_options` + nonce):
  دکمه **«تست اتصال و دریافت فهرست مدل‌ها»**، نمایش auth/HTTP/latency/مدل‌های
  موجود و غایب. handler: `admin_post_azin_ai_discover`؛ نتیجه ۱۵ دقیقه در
  transient کاربر ذخیره می‌شود. کلید API هیچ‌جا نمایش داده نمی‌شود.

### 2.2 سرور — سلامت تجمعی

- `Azin_AI::record_health()` از همان `gateway.attempts` که REST برمی‌گرداند،
  شمارنده‌های per-model (attempts/ok/failed/last latency/last error/
  last ok time) و totals را در option `azin_ai_health` (autoload=false، حداکثر
  ۳۰ مدل) به‌روزرسانی می‌کند. در `rest_extract` برای موفق و ناموفق ثبت می‌شود.
- جدول سلامت در صفحه تنظیمات: مدل، تلاش/موفق/ناموفق، آخرین تأخیر/خطا/موفقیت
  و جمع کل. **هیچ کلید/پرامپت/تصویری ذخیره نمی‌شود.**
- محدودیت صادقانه: این سلامت از مسیر REST `/ai/extract` تغذیه می‌شود؛ اگر
  استخراج از مسیر دیگری (مثلاً مستقیم `gateway_extract` در هارنس) انجام شود
  ثبت نمی‌شود. هنوز روی WordPress واقعی مستقر نشده و در مرورگر E2E نشده است.

### 2.3 استخراج

- `payment_terms` به system prompt/schema/normalize_result سرور و به
  `ExtractionResult`/کلاینت اضافه شد و در بازبینی نمایش داده می‌شود (بدون
  حدس‌زدن؛ اگر چاپ نشده باشد خالی می‌ماند).
- پشتیبانی TIFF/TIF از طریق ورودی فایل تصویر در شیت اسکن (جزئیات در
  `docs/OCR_ENGINE_EVALUATION_V5.md`).

## 3. شواهد اجراشده در این دور

| تست | نتیجه | توضیح |
|---|---|---|
| `node scripts/ocr-lab/v5_ai_connectivity_probe.mjs` | **PASS** | `GET https://opencode.ai/zen/go/v1/models` → HTTP 200، auth accepted، **42 مدل**، latency 1116 ms (اجرای دوم 12:17Z). هر ۷ مدل مجاز/پیکربندی‌شده در فهرست حاضرند: deepseek-v4.1-flash، glm-5.4، gemini-4-argon، glm-5.3-flash، kimi-k3.2-flash، qwen3.8-max، minimax-m3. |
| شواهد خام | ذخیره شد | `docs/ocr/evidence/v5-connectivity/models-discovery.json` (+ نسخه timestamped). شامل host، مدل‌ها و وضعیت direct providers؛ بدون کلید/نشست. |
| `php scripts/php-unit/run.php` | **447 PASS / 0 FAIL** | تست‌های قبلی بدون رگرسیون. |
| `php scripts/php-unit/ai_v5_run.php` | **24 PASS / 0 FAIL** | payment_terms (۶) + discovery endpoint/summarize/auth/missing/no-key (۱۴) + health aggregation (۴). |
| `php -l` فایل‌های تغییریافته | تمیز | `class-azin-ai.php`, `class-azin-admin.php` (و قبلاً `config.php`). |
| `flutter test test/v4_parser_fields_test.dart test/v5_extraction_tiff_test.dart` | **33 PASS** | ۳۱ تست فیلدها + ۲ تست TIFF/برچسب. |
| `flutter analyze` | **0 error** | تعداد info/warningهای موجود قبلی حفظ/بررسی می‌شود؛ CI مرجع است. |

**تست نشده/غیرقابل تست در این محیط:**
- اتصال مستقیم به OpenAI/Anthropic/Gemini/Qwen/DeepSeek/GLM با کلید مستقیم:
  هیچ کلید مستقیمی موجود نبود. فقط گیت‌وی OpenCode تست شد. برای این ارائه‌دهنده‌ها
  آداپتور OpenAI-compatible قابل استفاده است (base URL قابل تغییر)، اما
  Anthropic Messages API بومی پیاده‌سازی نشده و Ollama محلی در دسترس نبود.
- اجرای handler ادمین `discover_models()` با `wp_remote_get` روی WordPress
  واقعی: فقط helperها و منطق خلاصه‌سازی با تست واحد پوشش داده شده‌اند؛
  هارنس PHP `wp_remote_get` ندارد و `discover_models()` در آن مسیر
  `wp_http_unavailable` برمی‌گرداند. probe زنده با Node انجام شد.
- E2E مرورگر ادمین برای دکمه تست/جدول سلامت: انجام نشد.

## 4. شکاف‌های باقی‌مانده (تحقق‌نیافته)

1. **cache/idempotency** درخواست‌های تکراری (کلید `force`) پیاده‌سازی نشد.
2. **آداپتور بومی Anthropic** و presets تست‌شده برای هر ارائه‌دهنده مستقیم
   وجود ندارد؛ فقط OpenAI-compatible با base/key/model قابل تنظیم است.
3. **health پایدار/لاگ خطا در سطح فرآیند** (مثلاً فایل/دیتابیس جدای از
   option) و هشدار/نوتیفیکیشن خودکار روی نرخ خطا اضافه نشده؛ فقط جدول
   تجمعی option است.
4. **deploy و E2E در staging/production** انجام نشده (طبق سیاست).
5. **API key کاربر/ادمین**: ادمین WordPress کلید را وارد می‌کند (موجود و
   تست‌شده در V4)؛ کاربر عادی کلید وارد نمی‌کند و مدل را از allowlist
   انتخاب می‌کند. اگر منظور «هر کاربر کلید خودش» است، پیاده‌سازی نشده است.
6. **دقت استخراج روی داده واقعی** (دست‌نویس/عکس/PDF واقعی) همچنان BLOCKED
   است؛ ۳۳ تست جدید/قدیمی روی fixture و contract است، نه دقت واقعی.

## 5. نتیجه‌گیری

اتصال به گیت‌وی OpenCode و کشف مدل‌ها به‌صورت زنده در این محیط **تأیید شد**؛
قابلیت تست اتصال/کشف مدل و سلامت تجمعی در کد ادمین اضافه و با تست واحد
پوشش داده شد، اما هنوز روی WordPress مستقر و E2E نشده و cache/آداپتورهای
مستقیم/providerهای جایگزین کامل نیست. بنابراین «اتصال هوش مصنوعی» نسبت به V4
پیشرفت قابل‌اثبات دارد، اما تحویل کامل همه موارد درخواستی نیست.

