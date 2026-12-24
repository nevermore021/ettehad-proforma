# بررسی انتشار نسخه ۱٫۰٫۰ (build 2)

تاریخ بررسی: ۲۰۲۶-۱۲-۲۴ (۱۴۰۵/۱۰/۰۳)، Asia/Tehran.

## مصنوعات

| فایل | اندازه (بایت) | SHA-256 |
|---|---:|---|
| `azin-proforma-1.0.0-arm64.apk` | 75,336,195 | `d1348b43f1aff863039049755d8dfdf6fcd7bd4ca95a4cc71fe5b18e4e140d1b` |
| `azin-proforma-1.0.0-arm64.aab` | 59,663,563 | `b71c2b930c695b072a55ec467d1f13ef445aa0d9298f58a5cc31a1d62b4103d5` |

- امضا با keystore ریلیز `azin-proforma` (کلید و رمزها خارج از مخزن). APK فقط arm64-v8a؛ کتابخانه‌های x86/x86_64/armeabi-v7a از بسته حذف شدند (نسخه نخست ۸۶٫۴ مگابایت، نسخه نهایی ۷۱٫۸۵ مگابایت).
- نسخه `1.0.0+2` → versionName `1.0.0`، versionCode `2`؛ minSdk 30، targetSdk/compileSdk 36.
- AAB ۵۶٫۹ مگابایت (قابل آپلود در Google Play).

## سایت

| مورد | نتیجه |
|---|---|
| صفحه دانلود سایت | `https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/download/index.html` → HTTP 200 (`text/html`) |
| APK مستقیم روی سایت | میزبان upload_max_filesize=64M دارد و APK 71.85MB است؛ بنابراین APK مستقیم روی سایت قرار نگرفت و صفحه دانلود، دانلود APK را به GitHub Release عمومی هدایت می‌کند. |
| فایل‌های آپدیت درون‌برنامه‌ای | دو قطعه در `wp-content/uploads/azin-proforma/releases/1.0.0/`: `azin-proforma-1.0.0-arm64-d1348b43f1-part01-1.bin` (57,671,680 بایت) و `...-part02-1.bin` (17,664,515 بایت) — نام‌ها در مانیفست مرجع‌اند (`-1` از dedup خودکار WPCC هنگام آپلود مجدد است) |
| `update.json` | `https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/update.json` — مانیفست مسطح با ۱۴ تغییر، `size=75336195`, `sha256=d1348b…`, `apk_parts` دو قطعه، `apk_url=""` |
| بازسازی قطعات | هر دو قطعه از URL عمومی دانلود شد؛ الحاق آن‌ها 75,336,195 بایت و SHA-256 `d1348b43…` دقیقاً مطابق فایل محلی بود |
| `/app/update` برای build 1 | HTTP 200، `update_available:true`، `latest.version:"1.0.0"`، `latest.build_number:2` |
| `/app/update` برای build 2 | HTTP 200، `update_available:false` (به‌روز) |
| health | پلاگین `1.1.0`، API `1` |

مانیفست زنده (خلاصه):

```json
{
  "version": "1.0.0",
  "build_number": 2,
  "size": 75336195,
  "sha256": "d1348b43f1aff863039049755d8dfdf6fcd7bd4ca95a4cc71fe5b18e4e140d1b",
  "apk_url": "",
  "apk_parts": [
    {"url": "https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/1.0.0/azin-proforma-1.0.0-arm64-d1348b43f1-part01-1.bin", "size": 57671680},
    {"url": "https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/1.0.0/azin-proforma-1.0.0-arm64-d1348b43f1-part02-1.bin", "size": 17664515}
  ]
}
```

## GitHub Release

- نشانی: <https://github.com/nevermore021/ettehad-proforma/releases/tag/v1.0.0>
- فایل‌ها: `azin-proforma-1.0.0-arm64.apk` (75,336,195)، `azin-proforma-1.0.0-arm64.aab` (59,663,563)، `SHA256SUMS-1.0.0.txt` (192)، `update.json` (3790).
- HEAD روی APK عمومی: HTTP 200، `content-length: 75336195`، `content-type: application/vnd.android.package-archive` (با ریدایرکت به CDN دارایی‌های Release).
- APK مستقیم: <https://github.com/nevermore021/ettehad-proforma/releases/download/v1.0.0/azin-proforma-1.0.0-arm64.apk>
- مخزن عمومی است تا لینک دانلود بدون احراز هویت کار کند؛ هیچ secretی در آن نیست (اسکن مقادیر حساس پیش از commit: صفر).

## اسکریپت انتشار

`scripts/publish-release.mjs` (اجرا با `--apk --aab --version 1.0.0 --build 2 --tag v1.0.0 --notes docs/RELEASE_NOTES_1.0.0.md --github`) این کارها را انجام داد:

1. آپلود قطعات APK و نوشتن `update.json` (برای فایل‌های موجود از `file/save` برای بازنویسی استفاده شد؛ upload در WPCC نام تکراری را با `-1` یکتا می‌کند).
2. بررسی زنده endpoint برای build قبل/فعلی.
3. دانلود واقعی قطعات از سایت، بازسازی و مقایسه SHA-256.
4. ساخت صفحه دانلود فارسی و آپلود در سایت.
5. ساخت/به‌روزرسانی GitHub Release و آپلود APK/AAB/SHA256SUMS/update.json (uploads.github.com).

نکته‌های عملیاتی: WPCC upload برای نام تکراری پسوند `-1` می‌زند؛ بنابراین نام فایل‌ها را از پاسخ سرور در مانیفست استفاده کنید، نه نام محلی. `file/save` فقط فایل موجود را ویرایش می‌کند و برای ساخت فایل جدید باید upload کرد. `android-actions/setup-android@v3` روی runner فعلی خطای `Failed to find package 'tools'` می‌دهد؛ workflowها به `sdkmanager` پیش‌نصب‌شده تغییر کردند.

## اجرانشده

- نصب APK روی گوشی/امولاتور و تست واقعی جریان «دانلود → بررسی SHA-256 → نصب‌کننده اندروید → حفظ داده‌ها».
- تست‌های instrumentation/دستگاه.

## GitHub Actions (نتیجه واقعی)

- اولین اجرای CI/Release (روی commit `b663007`) در job اندروید به‌دلیل ناسازگاری `android-actions/setup-android@v3` با runner فعلی (`Failed to find package 'tools'`) شکست خورد؛ علت در workflowها اصلاح شد (استفاده از `sdkmanager` از پیش نصب‌شده). PRهای خودکار Dependabot بسته و پیکربندی آن حذف شد.
- **CI run `51583549855`** (push روی `develop`، commit `c4fd508`) با نتیجه **success** کامل شد:
  - `Backend lint (PHP 8.1 / Node / Python)` ✅
  - `Flutter analyze + tests` ✅ (روی Linux؛ همان ۱۲۹ تست)
  - `Android release APK + AAB` ✅ (ساخت با keystore از GitHub Secrets)
  - لینک: <https://github.com/nevermore021/ettehad-proforma/actions/runs/51583549855>
- اجرای `51584014597` روی `main` (commit `a279a2d`) در لحظه نگارش: lint و analyze/tests سبز؛ job اندروید در حال ساخت بود (لینک: <https://github.com/nevermore021/ettehad-proforma/actions/runs/51584014597>).
- Workflow انتشار (`release.yml`) پس از اصلاح، دیگر اجرا نشد؛ انتشار واقعی این نسخه با `scripts/publish-release.mjs` از محیط محلی انجام شد. اسرار CI (کلید WPCC، keystore امضا، توکن GitHub، بات تلگرام) فقط در GitHub Secrets هستند.
- workflow اطلاع‌رسانی تلگرام (`notify.yml`) با موفقیت اجرا شد: ربات `@Trendyadminbot`، ارسال ۱ پیام، `message_id=4452` برای چت مدیر. (اجرای `51584020071` — success)
