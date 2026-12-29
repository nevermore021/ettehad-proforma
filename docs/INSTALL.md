# نصب، ساخت و انتشار

> **نسخهٔ بعدی (V4٫۰٫۰ / افزونهٔ ۲٫۱٫۰):** دستورالعمل‌های نصب/ارتقا،
> تنظیمات چندمدلی و چک‌لیست تأیید در
> [`reconstruction/INSTALL_V4.md`](reconstruction/INSTALL_V4.md) آمده است.
> این نسخه هنوز روی پروداکشن مستقر/منتشر نشده و نیازمند تأیید مالک است؛
> بخش‌های زیر مربوط به نسخه‌های ۱ تا ۳ هستند.

## ۱. پیش‌نیازها

- Flutter **3.50.2** / Dart **3.14.2**، JDK **17**
- Android SDK: Platform **36**، Build-Tools **36.0.0**، NDK **28.2.13676358**، CMake **3.22.1** + Ninja (برای پلاگین `jni` که از `litertlm_dart` می‌آید)
- Node 22 برای اسکریپت‌های انتشار/تست؛ Python 3.12 برای اسکریپت‌های قیمت (اختیاری، فقط بازتولید کاتالوگ)
- دسترسی به Google Maven/Maven Central یا آینه (در ایران: Aliyun + pub.flutter-io.cn)

نمونه نصب اجزای SDK روی Linux/CI:

```bash
yes | sdkmanager "platforms;android-36" "build-tools;36.0.0" \
  "ndk;28.2.13676358" "cmake;3.22.1"
```

روی ویندوز بدون Android Studio، بسته CMake رسمی را از GitHub (Kitware 3.22.1) بگیرید، در `%ANDROID_HOME%\cmake\3.22.1` باز کنید و `ninja.exe` (v1.11.1) را کنار `cmake.exe` بگذارید؛ سپس `%ANDROID_HOME%\cmake\3.22.1\bin` در PATH باشد. آینه‌های Gradle فقط برای محیط محلی در `GRADLE_USER_HOME/init.d` قرار می‌گیرند و جزو مخزن نیستند.

## ۲. ساخت اپ

```bash
cd app
flutter pub get
flutter test
flutter analyze --no-fatal-infos --no-fatal-warnings
```

### امضای ریلیز

1. یک keystore بسازید (فقط یک‌بار؛ نسخه پشتیبان امن بگیرید):

```bash
keytool -genkeypair -v -keystore azin-release.jks -alias azin-proforma \
  -keyalg RSA -keysize 2048 -validity 10000 -dname "CN=Azin Proforma, O=Azin New Pipe Iran, C=IR"
```

2. فایل `app/android/key.properties` (در `.gitignore`) با این کلیدها:

```properties
storePassword=...
keyPassword=...
keyAlias=azin-proforma
storeFile=C:/path/to/azin-release.jks
```

اگر این فایل نباشد، بیلد ریلیز با کلید debug امضا می‌شود (فقط برای توسعه). برای انتشار واقعی همیشه کلید ریلیز را از GitHub Secrets بدهید.

3. ساخت:

```bash
flutter build apk --release --target-platform android-arm64
flutter build appbundle --release --target-platform android-arm64
```

خروجی‌ها: `app/build/app/outputs/flutter-apk/app-release.apk` (تک APK arm64) و `app/build/app/outputs/bundle/release/app-release.aab`. اپ `minSdk=30`، `targetSdk=36`، `version=1.0.0+2` و `abiFilters=arm64-v8a` دارد.

> چرا arm64/API 30؟ مدل محلی `litertlm_dart` فقط arm64 و Android 11+ را پشتیبانی می‌کند. دستگاه‌های قدیمی‌تر باید نسخه سبک بدون مدل محلی دریافت کنند (در نقشه راه).

## ۳. نصب سرور (WordPress)

1. فایل `backend/dist/azin-proforma-api.zip` را در وردپرس نصب و فعال کنید (یا `node scripts/deploy-backend.mjs`). ZIP شامل کد PHP و `data/brands.json` + چهار کاتالوگ است.
2. با فعال‌سازی، جداول `wp_azin_*` و نقش `azin_customer` و تنظیمات پیش‌فرض ساخته می‌شوند (DB version 1.1.0).
3. صحت:

```bash
curl https://mohsenfathiai.ir/wp-json/azin/v1/health
curl https://mohsenfathiai.ir/wp-json/azin/v1/app/config
```

4. در پیشخوان: **پیش‌فاکتور آذین**. بخش «هوش مصنوعی» امکان تنظیم URL/کلید/مدل سرویس آنلاین (DeepSeek/GLM/Vision-compatible) را می‌دهد. تا وقتی هر سه مقدار URL، کلید و مدل خالی باشند، `/ai/extract` با `503 azin_ai_not_configured` پاسخ می‌دهد.
5. تنظیمات ایمیل/OTP: کد ورود برای مدیر سایت (`admin_email`) ایمیل می‌شود؛ پنل OTPهای در انتظار را نشان می‌دهد. تحویل کد به کاربر از طریق پشتیبانی/هماهنگی مدیر انجام می‌شود. **هیچ سرویس پیامکی متصل نیست**.

متغیرهای محیطی اسکریپت‌ها: `WPCC_KEY` (یا `.secrets/secrets.json` بیرون مخزن)، `AZIN_BASE_URL` (پیش‌فرض `https://mohsenfathiai.ir`). هرگز این مقادیر را در مخزن/کامیت/لاگ عمومی نگذارید.

## ۴. GitHub Actions و Git Flow

گردش کار: `main` پایدار، `develop` ادغام، `feature/*`، `release/*`، `hotfix/*`؛ نسخه‌ها SemVer (`v1.0.0`). تگ `v*` خط انتشار را اجرا می‌کند.

Workflowها:

- `.github/workflows/ci.yml`: PHP lint، بررسی سینتکس Node/Python، `flutter pub get`، `dart format --output=none --set-exit-if-changed`، `flutter analyze --no-fatal-infos --no-fatal-warnings`، `flutter test`، ساخت APK و AAB (با امضای ریلیز در صورت وجود Secrets)، خلاصه SHA-256 و بارگذاری artifact.
- `.github/workflows/release.yml`: روی تگ `v*` (یا اجرای دستی) — build و تست، ایجاد GitHub Release با APK/AAB/SHA256/changelog، و (در صورت وجود `WPCC_KEY`) آپلود APK و مانیفست به سایت.
- `.github/workflows/security.yml`: گitleaks، بررسی وابستگی‌ها/الگوهای ساده سکرت.

Secrets لازم (Settings → Secrets and variables → Actions):

| نام | توضیح |
|---|---|
| `ANDROID_KEYSTORE_BASE64` | خروجی base64 فایل JKS |
| `ANDROID_KEYSTORE_PASSWORD` | رمز keystore |
| `ANDROID_KEY_ALIAS` | مثلاً `azin-proforma` |
| `ANDROID_KEY_PASSWORD` | رمز کلید |
| `WPCC_KEY` | کلید WPCC برای آپلود نسخه/مانیفست و تست زنده اختیاری |
| `WP_BASE_URL` | پیش‌فرض `https://mohsenfathiai.ir` |

Workflow هنگام بیلد، keystore را فقط در مسیر موقت بازسازی و در پایان حذف می‌کند. اگر Secrets ست نشده باشند، CI بیلد را با کلید debug می‌سازد و انتشار سایت/ریلیز را رد می‌کند.

## ۵. انتشار نسخه و به‌روزرسانی درون‌برنامه‌ای

قالب فایل `wp-content/uploads/azin-proforma/update.json` (توجه: این فایل **مسطح** است؛ خود افزونه آن را در پاسخ `/app/update` داخل `{update_available, current_version_code, latest}` می‌پیچد):

```json
{
  "version": "1.0.0",
  "build_number": 2,
  "published_at": "2026-12-24T12:00:00Z",
  "changelog": ["..."],
  "mandatory": false,
  "min_supported_build": 0,
  "size": 75336195,
  "sha256": "<sha256 فایل APK>",
  "apk_url": "",
  "apk_parts": [
    {"url": "https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/1.0.0/…-part01.bin", "size": 57671680},
    {"url": "https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/1.0.0/…-part02.bin", "size": 17664515}
  ],
  "release_url": "https://github.com/nevermore021/ettehad-proforma/releases/tag/v1.0.0"
}
```

> APK فعلی ۷۱٫۸۵ مگابایت است و از سقف ۶۴ مگابایتی میزبان بیشتر است؛ بنابراین به دو قطعه تقسیم و در `apk_parts` معرفی می‌شود. اگر APK روزی کمتر از سقف شد، آن را مستقیم آپلود کنید، `apk_url` را پر و `apk_parts` را خالی بگذارید. اسکریپت `node scripts/publish-release.mjs --apk … --aab … --version 1.0.0 --build 2 --tag v1.0.0 --github` هر دو حالت و نوشتن مانیفست/صفحه دانلود/Release را خودکار انجام می‌دهد.

اگر APK بزرگ‌تر از سقف آپلود میزبان باشد، آن را به قطعات < ۶۰ مگابایت بشکنید و در `apk_parts` با `{url,size}` به ترتیب بگذارید؛ `apk_url` را خالی بگذارید. اپ قطعات را پشت سر هم دانلود و فایل نهایی را با `sha256` و `size` بررسی می‌کند.

مسیر `GET /wp-json/azin/v1/app/update?platform=android&version_code=<build>&abi=arm64-v8a` مانیفست را برمی‌گرداند و اپ فقط وقتی `latest.build_number > build فعلی` باشد پیشنهاد به‌روزرسانی می‌دهد. برای انتشار رسمی: نسخه pubspec را افزایش دهید (مثلاً `1.0.1+3`)، تگ بزنید، APK/AAB را بسازید و مانیفست را به‌روز کنید. برای عقب‌گرد، نسخه قبلی را روی Release/سایت نگه دارید و مانیفست/تگ را به نسخه قبلی برگردانید؛ کاربر می‌تواند APK نسخه قبل را دستی نصب کند (امضای یکسان لازم است).

## ۶. تنظیمات AI (DeepSeek / GLM / Vision)

در پنل «پیش‌فاکتور آذین → هوش مصنوعی»:

- `remote_ai_url`: آدرس endpoint سازگار OpenAI (مثلاً endpoint چت completions یا سرویس واسط خودتان)
- `remote_ai_key`: کلید API (فقط سرور؛ در پاسخ‌ها/اپ نمایش داده نمی‌شود)
- `remote_ai_model`: نام مدل (مثلاً مدل DeepSeek/GLM یا مدل vision)

سرور درخواست اپ (`POST /ai/extract` با تصویر base64 و/یا متن OCR) را به سرویس بیرونی می‌فرستد، JSON را نرمال می‌کند و نتیجه را برمی‌گرداند. کلید در اپ نیست. اگر سرویس تنظیم نشده باشد ۵۰۳ برمی‌گردد و اپ به مدل محلی/بازبینی دستی می‌رود. مدل‌های DeepSeek/GLM ممکن است ورودی تصویری را نپذیرند؛ برای تصویر از مدل vision سازگار یا fallback مبتنی بر OCR استفاده کنید.

## ۷. مدل‌ها و ذخیره‌سازی

- مدل‌های OCR در حافظه اسناد اپ (`<documents>/tessdata/`) و مدل محلی در `<app support>/models/` ذخیره می‌شوند؛ APK حاوی هیچ مدلی نیست.
- دانلود مدل محلی ~۲٫۴۸ گیگابایت؛ Wi-Fi و حداقل ۳ گیگابایت فضای آزاد توصیه می‌شود. آدرس جایگزین از بخش «مدل‌ها» قابل تنظیم است.
- وضعیت تأیید مدل‌ها: `docs/MODELS.md`.

## ۸. عیب‌یابی سریع

- **خطای CMake/Ninja** ← نسخه ۳٫۲۲٫۱ و Ninja نصب نیست؛ به بخش پیش‌نیازها برگردید.
- **خطای `Could not find androidx...` / AGP** ← دسترسی Google Maven مسدود است؛ آینه/init script محلی یا VPN/CI.
- **`sdkmanager` خطای دانلود** ← دسترسی `dl.google.com`؛ نسخه‌های SDK را از آینه/بسته رسمی نصب کنید.
- **دکمه اسکن می‌گوید مدل OCR نصب نیست** ← بخش «مدل‌ها» → دانلود مدل فارسی (`fas`) و اختیاری `eng`.
- **AI آنلاین ۵۰۳** ← کلید/URL/مدل را در پنل تنظیم کنید یا از مدل محلی/ورود دستی استفاده کنید.
- **کد OTP را ندارید** ← مدیر سایت در پیشخوان، بخش «درخواست‌های ورود» کد و شماره را می‌بیند و به کاربر اعلام می‌کند.
- **نصب به‌روزرسانی** ← اجازه «نصب برنامه‌های ناشناس» را برای اپ فعال کنید؛ SHA-256 در سرور باید با فایل یکی باشد.
