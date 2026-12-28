# سیستم آپدیت داخلی (In-App Update) — نسخه ۳

این سند قرارداد، پیاده‌سازی، سخت‌گیری‌ها، تست‌ها و محدودیت‌های واقعی سیستم آپدیت داخلی نسخه ۳ را توضیح می‌دهد.

## ۱. معماری

```
WordPress (class-azin-update.php)
  wp-content/uploads/azin-proforma/update.json   ← manifest نسخه‌بندی‌شده (V3)
        │  GET /wp-json/azin/v1/app/update?platform=android&version_code=N&abi=arm64-v8a
        ▼
Flutter
  UpdateInfo (models.dart)      ← پارس قرارداد V3 (با fallback به aliasهای v1)
  UpdateLogic / UpdateService   ← بررسی، دانلود Range/resume، SHA-256، آماده‌سازی نصب
  UpdateController              ← state: idle/checking/available/downloading/verifying/ready/error
  UpdateSheet                   ← UI اختیاری/اجباری، درصد واقعی، خطا، تلاش مجدد، لغو
```

- منبع حقیقت: فایل `wp-content/uploads/azin-proforma/update.json` که توسط `scripts/publish-release.mjs` نوشته می‌شود.
- سرور فیلدهای V3 را به‌صورت **additive** برمی‌گرداند؛ فیلدهای v1 (`build_number`, `size`, `apk_url`, `apk_parts`, `mandatory`, `min_supported_build`, `changelog`) برای سازگاری با نسخه‌های قبلی حفظ شده‌اند.
- `scripts/publish-release.mjs` هنگام انتشار، فیلدهای V3 را می‌نویسد و پس از آپلود، endpoint را برای build قدیمی/فعلی بررسی می‌کند.

## ۲. قرارداد manifest

| فیلد | نوع | توضیح |
|---|---|---|
| `version` | string | نام نسخه، مثلاً `3.0.0` |
| `version_code` | int | build number یکتا؛ مبنای مقایسه |
| `minimum_supported_version` | string | کمینه نسخه پشتیبانی‌شده (فقط نمایش/قرارداد) |
| `min_supported_build` | int | اگر `version_code` نصب‌شده کمتر از این باشد → آپدیت اجباری |
| `release_notes` | string | متن تغییرات (اگر نبود از `changelog` ساخته می‌شود) |
| `apk_download_url` | string | URL مستقیم HTTPS (در نبود آن `apk_url`) |
| `apk_parts` | array | قطعات `{url, size}` فقط با URL HTTPS و size مثبت |
| `apk_size` | int | حجم نهایی APK (بایت) |
| `sha256` | string | ۶۴ رقم hex کوچک |
| `release_date` | string | ISO date |
| `update_type` | string | `optional` / `mandatory` / `none` (سرور بر اساس build و min_supported محاسبه می‌کند) |
| `supported_platform` | string | پیش‌فرض `android` |
| `download_enabled` | bool | در سرور از نو محاسبه می‌شود: `has_source && sha_ok && effective_size > 0` |

### نرمال‌سازی سمت سرور (`normalize_manifest`)

- URL دانلود غیر HTTPS → حذف (`apk_url=''`) و `download_enabled=false`.
- هر part غیر HTTPS یا نامعتبر → **کل** `apk_parts` خالی می‌شود تا APK ناقص/خراب هرگز از قطعات ناهمگون ساخته نشود.
- SHA نامعتبر → `sha256=''`, `download_enabled=false`.
- `download_enabled` درخواستی `false` هرگز به `true` ارتقا نمی‌یابد.
- `supported_platform` خالی → `android`.
- `update_type` در پاسخ `/app/update`: `none` وقتی نسخه `<=` نسخه نصب‌شده یا پلتفرم/دانلود آماده نیست؛ `mandatory` وقتی `min_supported_build > version_code` نصب‌شده؛ در غیر این صورت `optional`.
- نسخه مساوی یا پایین‌تر هرگز به‌عنوان به‌روزرسانی پیشنهاد نمی‌شود (فقط `latest.version_code > version_code`).

## ۳. منطق اپ (`UpdateLogic.canOffer`)

به‌روزرسانی فقط وقتی پیشنهاد می‌شود که همه شرایط زیر برقرار باشد:

1. `version_code` مانیفست بزرگ‌تر از `versionCode` نصب‌شده باشد.
2. پلتفرم شامل `android` باشد (`supportsPlatform`).
3. `download_enabled == true`.
4. حداقل یک منبع دانلود HTTPS معتبر وجود داشته باشد (`apk_download_url` معتبر یا `apk_parts` همگی HTTPS).
5. `sha256` دقیقاً ۶۴ رقم hex باشد و حجم مثبت باشد.
6. `update_type != none`.

نوع اجباری: `update_type == mandatory` یا `version_code < min_supported_build`.

## ۴. دانلود و ادامه (resume)

- دانلود در فایل موقت `...apk.part` با `http.Client.send(Request)` انجام می‌شود.
- اگر `.part` موجود و اندازه آن بین ۰ و حجم کل باشد:
  - سرآیند `Range: bytes=<offset>-` ارسال می‌شود (برای هر بخش چندبخشی، آفست درست بخش محاسبه می‌شود).
  - پاسخ `206`: ادامه از همان آفست با `append`.
  - پاسخ `200` (سرور Range را نادیده گرفت): فایل بخش از ابتدا truncate و از صفر نوشته می‌شود.
- قطع/لغو یا پایان ناقص: `.part` حفظ می‌شود؛ تلاش بعدی از همان‌جا ادامه می‌دهد.
- درصد پیشرفت واقعی از بایت‌های دریافت‌شده/حجم کل (`onProgress(received, total)`).
- خطای شبکه → پیام فارسی قابل فهم + دکمه «تلاش مجدد» که `downloadAndInstall` را دوباره اجرا می‌کند.
- متن حالت‌ها: «در حال اعتبارسنجی…» (`onVerifying`) و «آماده‌سازی نصب…».

## ۵. اعتبارسنجی فایل و نصب

- اندازه فایل نهایی باید دقیقاً برابر حجم اعلام‌شده باشد؛ در غیر این صورت فایل حذف و خطا اعلام می‌شود.
- SHA-256 محاسبه و با مانیفست مقایسه می‌شود؛ عدم تطابق → حذف فایل (هم `.part` هم نهایی) و خطا؛ فایل هرگز به نصب ارائه نمی‌شود.
- پیش از نصب، امضای ZIP/APK (4 بایت `PK\x03\x04`) بررسی می‌شود؛ فایل غیر APK رد می‌شود.
- نصب با پلاگین `open_filex` و Intent سیستم Android انجام می‌شود. Android برای هر نصب از منبع خارجی تأیید کاربر را الزامی می‌کند؛ مجوز `REQUEST_INSTALL_PACKAGES` در Manifest اعلام شده است. برنامه ادعای نصب بی‌تعامل ندارد.
- سازگاری امضا (کلید امضای یکسان با نسخه نصب‌شده) توسط Android Package Manager بررسی و در صورت ناسازگاری نصب رد می‌شود؛ UI این را شفاف بیان می‌کند. APK نسخه ۳ با همان keystore نسخه ۱/۲ امضا می‌شود (تطبیق گواهی در گزارش تست ثبت شده است).
- پس از بازگشت کاربر به برنامه، بررسی نسخه دوباره اجرا می‌شود؛ اگر نسخه نصب‌شده به‌روز شده باشد، دیگر پیشنهادی نمایش داده نمی‌شود.

## ۶. UI آپدیت (`update_sheet.dart`)

- نسخه فعلی (`versionName` + `versionCode`) و نسخه جدید، توضیحات (`release_notes`)، حجم به مگابایت، نوار پیشرفت با درصد واقعی.
- حالت اختیاری: دکمه بستن/«بعداً»، دکمه «دریافت آپدیت»، امکان لغو دانلود.
- حالت اجباری (`lock`): شیت `isDismissible: false` و `enableDrag: false`، `PopScope(canPop: false)`، بدون دکمه دور زدن. تنها اقدام ممکن «انتخاب دکمه بازگشت سیستم» نیست؛ کاربر باید آپدیت را نصب کند.
- خطاها: متن فارسی + دکمه «تلاش مجدد».
- هیچ کلید امضا/Secret در کد اپ، manifest یا لاگ منتشر نمی‌شود (SHA-256 عمومی است).

## ۷. تست‌های خودکار (اجراشده)

- `app/test/v3_update_test.dart` — قرارداد مدل، `canOffer`، رد HTTP/non-HTTPS/disabled، resume با `Range` (206)، سرور نادیده‌گیرنده Range (200)، دانلود چندبخشی با آفست، حفظ `.part` در لغو/پاسخ ناقص، حذف فایل در SHA اشتباه، رد فایل غیر APK در نصب، `AzinScrollBehavior`.
- `app/test/v3_update_sheet_test.dart` — رندر شیت اختیاری/اجباری، متن‌ها و دکمه‌ها.
- `scripts/php-unit/run.php` بخش «Update manifest contract (V3 in-app update)» — ۱۳ تست سرور: فیلدها، build مساوی/قدیمی، min_supported، non-android، parts HTTPS/HTTP، SHA نامعتبر، `download_enabled=false`، mandatory، admin summary.
- `app/test/update_service_test.dart` — تست‌های قبلی سرویس آپدیت (به‌روزشده با fixture امضای ZIP).

## ۷.۱ سازگاری با آپدیت‌کننده نسخه ۱.۰.۰ (تست‌شده با تحلیل کد و قرارداد سرور)

- APK نسخه ۱.۰.۰ (`d1348b43…`) فقط فیلدهای قدیمی را می‌خواند: `build_number`, `apk_url`, `apk_parts[{url,size}]`, `sha256`, `size`, `changelog`, `mandatory`, `min_supported_build`, `published_at`, `release_url`. سرور V3 همه این فیلدها را کنار فیلدهای V3 برمی‌گرداند (تست PHP «legacy v1 fields remain for the 1.0.0 updater»).
- آپدیت‌کننده v1.0.0 از دانلود تکه‌ای پشتیبانی می‌کند و برای فایل ۷۵٫۷ مگابایتی با دو قطعه (57,671,680 + 18,058,563 بایت) کار می‌کند، مشروط به اینکه شبکه قطع نشود.
- **ایرادهای کد v1.0.0 که از سمت سرور قابل رفع نیستند:**
  1. بدون ادامه دانلود (resume): در شروع هر تلاش فایل `.part` حذف می‌شود و هیچ هدر `Range` ارسال نمی‌شود؛ قطع اینترنت یعنی شروع از صفر.
  2. آپدیت اجباری قابل دور زدن است: دکمه «فعلاً ادامه می‌دهم» وجود دارد و شیت با کشیدن/بازگشت/لمس بیرون بسته می‌شود (بدون `PopScope` و بدون قفل شیت).
  3. پیش از نصب، امضای ZIP/APK بررسی نمی‌شود (فقط SHA-256 فایل).
- **نتیجه:** با manifest نسخهٔ ۳، کاربر v1.0.0 بنر «نسخه جدید ۳.۰.۰ آماده است» را می‌بیند و می‌تواند از داخل همان اپ دانلود و نصب کند (در تست واقعی امولاتور تأیید شد). **به‌روزرسانی v1 با قطع شبکه قابل ادامه نیست** و آپدیت اجباری در کد قدیمی قابل دور زدن است؛ این محدودیت‌ها با کد v1 قابل رفع نیستند و در نسخهٔ ۳ اصلاح شده‌اند. توصیهٔ ما برای اطمینان بیشتر: نصب دستی نسخهٔ ۳ در صورت قطعی مکرر شبکه.
- وضعیت سرور زنده (پس از انتشار `v3.0.0`): `GET /wp-json/azin/v1/app/update?version_code=2` → `update_available=true`، `update_type=optional`، `version=3.0.0`، `build_number=4`، `size=75730155`، دو قطعه، `sha256=f800e27a…`؛ `version_code=4` → `update_available=false`/`none`؛ `version_code=1` → `mandatory` (min_supported_build=2). بازسازی دو قطعهٔ سایت همان SHA/حجم APK را داد.

## ۷.۲ تست بارگذاری فایل واقعی ۷۵٫۷ مگابایتی (دو قطعه، Range، SHA-256)

تست `app/test/v3_update_large_test.dart` با APK واقعی `azin-proforma-3.0.0-arm64.apk` (بایت دقیق 75,730,243 و SHA-256 واقعی) اجرا شد:
- سرور HTTPS محلی با دو قطعه مطابق سقف هاست (57,671,680 + 18,058,563 بایت).
- تلاش اول در ۵۰٪ لغو شد؛ فایل `.part` حفظ شد.
- تلاش دوم هدر `Range: bytes=<offset>-` فرستاد؛ سرور پاسخ `206` با `Content-Range` استاندارد داد؛ قطعه دوم از صفر دانلود شد.
- نتیجه: فایل نهایی 75,730,243 بایت، SHA-256 برابر با APK واقعی، `.part` حذف شد، `onVerifying` صدا زده شد. **PASS** (زمان اجرا ~۹ ثانیه).

## ۸. تست واقعی ارتقا روی Emulator — وضعیت: ✅ VERIFIED (۲۰۲۶-۱۲-۲۸)

سناریوی کامل «نصب نسخهٔ قبلی (v1.0.0 build 2) → اجرا → ورود OTP → ارائهٔ نسخهٔ ۳ از manifest محلی → مشاهدۀ بنر/شیت آپدیت → دانلود واقعی از HTTPS → تأیید SHA-256 → نصب با Package Installer واقعی → بررسی داده‌ها/نشست → اجرای V3 → بررسی مجدد و نمایش «به‌روز است»» روی **امولاتور API 30 x86_64** در GitHub Actions (KVM) اجرا و PASS شد:

- **Run:** <https://github.com/nevermore021/ettehad-proforma/actions/runs/52307344202> — commit `abeed84` (کد اپ/بک‌اند `578e486`).
- **APKهای تست:** هر دو release-signed با همان keystore نسخهٔ ۱؛ v1 از tag `v1.0.0`، V3 از HEAD؛ فقط ABI x86_64 و API base لوپ‌بک در build تستی تغییر کرده است (production arm64 دست‌نخورده). `apksigner` گواهی هر دو را یکسان تأیید کرد.
- **نتیجهٔ UI:** PASS=24 / FAIL=0 / SKIP=0 / WARN=1 (WARN فقط برای hex گواهی در `dumpsys`؛ تطبیق گواهی مستقل و پذیرش نصب موفق بود).
- **نتیجهٔ Shell/سرور:** PASS=7 / FAIL=0؛ لاگ وردپرس درخواست‌های واقعی `app/update` با `version_code=2` و `version_code=4`، `/auth/me` با ۲۰۰ و دانلود قطعه با UA v1 را ثبت کرد.
- **داده‌ها:** دایرکتوری داده با همان uid/gid/inode، فایل‌های قبلی و `azin.cache.user.v1` حفظ شدند؛ V3 بدون OTP وارد شد.
- **قطع/ادامه:** این اجرا با `interrupt_download=false` انجام شد چون v1 اصلاً resume ندارد؛ ادامهٔ دانلود V3 با تست‌های `v3_update_test.dart` / `v3_update_large_test.dart` (فایل واقعی ۷۵٫۷MB، Range/206، SHA-256) پوشش داده شده است. در قطع شبکه، v1 از صفر شروع می‌کند.
- **شواهد ماندگار:** [`docs/testing/evidence/v3-upgrade-e2e-20261228/README.md`](../testing/evidence/v3-upgrade-e2e-20261228/README.md) + اسکرین‌شات‌ها + artifact کامل GitHub Actions.
- **محدودیت:** APK تحویلی arm64 روی گوشی واقعی arm64 نصب نشده است؛ این تست با build تستی x86_64 از همان کد/نسخه/امضا انجام شد. `litertlm_dart` در x86_64 غیرفعال است و OCR/مدل محلی در این تست اجرا نشد.
