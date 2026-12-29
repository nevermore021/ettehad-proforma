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

---

# بررسی نامزد نسخه ۴٫۱٫۰ (build 6) — V5

تاریخ: ۲۰۲۶-۱۲-۲۹. این بخش **فقط نامزد انتشار روی شاخه** است؛ هیچ tag،
GitHub Release، آپلود سایت یا استقرار production انجام نشد. پروداکشن همچنان
دست‌نخورده است. جزئیات دامنه/شکاف‌ها: `docs/reconstruction/RELEASE_APPROVAL_V5.md`.

## Commit و اجراهای CI/CD

- Commit کد/بک‌اند/تست: `3c9b411` روی `feature/v4-scan-reconstruction`
  (به‌روزرسانی‌های مستندات پس از ساخت در commit مستندات آمده‌اند).
- **CI** — run [`52519460156`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52519460156):
  **success**.
  - Backend lint (PHP/Node/Python): success، همه فایل‌های PHP `No syntax errors`.
  - Flutter analyze + tests: **698/698 PASS** (`+698: All tests passed!`)؛
    analyze **0 error**، ۲۶ warning و ۱۹۰ info (جمع ۲۱۶ issue؛ warningهای
    موجود قبلی در کدهای دست‌نخورده).
  - Android release APK + AAB: success.
- **V4 Scan E2E** — run [`52519460142`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52519460142):
  **success**؛ **15/15 assertion groups**، **34/34 mock checks**
  (`alternate=no`)، `plugin_version=2.2.0`، دو تاریخچه، PDF واقعی
  **588,113 بایت** با magic `%PDF-`. Artifact
  `v4-scan-e2e-evidence` id `18144218861` (24,676,646 بایت) در
  `_helpers/v5-e2e`.
- **Release dry-run** — run [`52519484610`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52519484610):
  **success**، `DRY_RUN=true TAG=`؛ تست‌ها ۶۹۸/۶۹۸؛ artifact
  `release-artifacts` id `18144223677` (94,903,395 بایت) در
  `_helpers/v5-release`؛ **هیچ انتشار/تگی انجام نشد**.

## مصنوعات امضاشده (تأیید محلی)

| فایل | اندازه (بایت) | SHA-256 | گواهی امضا (SHA-256) |
|---|---:|---|---|
| `app-release.apk` | 76,124,523 | `a1eb6c5c6c2b7c8b9d9e1ea64d97e4c5618e3a03b0b1ca42444a543edf586287` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |
| `app-release.aab` | 60,329,259 | `f2dfafc49a22916e90ab1d334c1e6c3afff16a6d34279d260cf83be5e06a10c5` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |

- هش محاسبه‌شده محلی با `SHA256SUMS.txt` و لاگ workflow یکسان است.
- `apksigner verify --print-certs` روی APK گواهی production را نشان می‌دهد؛
  `keytool -printcert -jarfile` روی AAB همان گواهی را نشان می‌دهد.
- `aapt2 dump badging`: `ir.mohsenfathiai.azin_proforma`، `versionCode=6`،
  `versionName=4.1.0`، minSdk 30، target/compileSdk 36، `native-code:
  arm64-v8a`، مجوزها INTERNET/ACCESS_NETWORK_STATE/REQUEST_INSTALL_PACKAGES/
  READ_MEDIA_IMAGES.
- پلاگین: ZIP با ۲۹ فایل، ۳۰۰,۱۰۳ بایت، SHA-256
  `cc99c7ef3d2248b77061647aead2174eff4efe8461c3ec4f80d808163ee37bee`،
  نسخه ۲٫۲٫۰.

## تست‌های محلی/زنده

- PHP: `run.php` **447/447**، `ai_v5_run.php` **24/24**.
- Flutter هدفمند: `v4_parser_fields_test` + `v5_extraction_tiff_test`
  **33/33**.
- `node scripts/update-manifest-sign.mjs --self-test`: **19/19** (ابزار
  مستقل؛ متصل به انتشار/اپ نیست).
- Probe زنده `GET /models`: HTTP 200، auth accepted، 42 مدل، latency
  1116 ms؛ همه ۷ مدل مجاز موجود؛ شواهد:
  `docs/ocr/evidence/v5-connectivity/models-discovery.json`.
- اسکن secret: ۶۷۸ فایل، ۰ یافته.

## آنچه تأیید نشده (نباید به‌عنوان PASS گزارش شود)

- به‌روزرسانی اجباری/امن (امضا در اپ، سیاست سرور، گیت استارتاپ، periodic/
  resume، سرعت/زمان، گواهی APK pre-check، backup/rollback) تحویل نشد.
- E2E پنل ادمین جدید (تست اتصال/سلامت) روی WordPress واقعی انجام نشد؛ فقط
  تست واحد PHP و probe Node.
- اتصال مستقیم OpenAI/Anthropic/Gemini/Qwen/DeepSeek/GLM/Ollama تست نشد
  (کلید مستقیم/Ollama موجود نبود)؛ cache/idempotency و آداپتور Anthropic
  بومی پیاده‌سازی نشد.
- نصب/بنچمارک PaddleOCR/Docling/MinerU/Surya/EasyOCR انجام نشد.
- دقت روی ۱۰۰۰ دست‌نویس واقعی، ۲۰۰ عکس واقعی و ۱۰۰ PDF واقعی چندصفحه‌ای
  اندازه‌گیری نشد (BLOCKED)؛ دستگاه فیزیکی arm64 و تست نفوذ مستقل انجام نشد.
- Release/AAB فقط dry-run است؛ برای نصب/انتشار به تأیید صریح مالک نیاز دارد.

---

# بررسی نامزد نسخه ۴٫۲٫۰ (build 7) — V6 (به‌روزرسانی اجباری/امن)

تاریخ: ۲۰۲۶-۱۲-۲۹. نامزد شاخه؛ **هیچ tag/Release/آپلود سایت/استقرار production
انجام نشد**. این نسخه پیشرفت مهمی در به‌روزرسانی اجباری دارد اما کامل نیست:
`docs/update/MANDATORY_UPDATE_V6_STATUS.md`.

## Commit و اجراها

- Commit کد/تست/بک‌اند: `7b5662d` (به‌روزرسانی مستندات در commit بعدی).
- **CI** — run [`52525758773`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52525758773):
  **success**؛ Flutter **713/713 PASS**؛ analyze **0 error** (۲۶ warning، ۱۹۳
  info، جمع ۲۱۹)؛ backend lint و Android build سبز.
- **V4 Scan E2E** — run [`52525758826`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52525758826):
  **success**؛ 15/15 assertion groups، 34/34 mock checks، پلاگین **2.2.1**،
  ۲ تاریخچه، PDF **588,135 بایت**؛ artifact `18147855245` در `_helpers/v6-e2e`.
- **Release dry-run** — run [`52525757893`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52525757893):
  **success**، `DRY_RUN=true TAG=`؛ signer self-test **19/19**؛ نبودن secret
  کلید فقط هشدار dry-run؛ artifact `18148285464` در `_helpers/v6-release`.

## مصنوعات امضاشده (تأیید محلی)

| فایل | اندازه (بایت) | SHA-256 | گواهی (SHA-256) |
|---|---:|---|---|
| `app-release.apk` | 76,255,323 | `69e9b5f5a33ff70693422a764858c61b1e4a55ce46b518007abb22ad6c6325da` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |
| `app-release.aab` | 60,412,807 | `5c329da3b9da6571cdcca421af30937ea40c9676f850751f08f24163604d8bc4` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |

- `aapt2`: package `ir.mohsenfathiai.azin_proforma`، `versionName=4.2.0`،
  `versionCode=7`، minSdk 30، target/compileSdk 36، `arm64-v8a`؛ مجوزها
  INTERNET/ACCESS_NETWORK_STATE/REQUEST_INSTALL_PACKAGES/READ_MEDIA_IMAGES.
- پلاگین ZIP: ۲۹ فایل، ۳۰۰,۳۶۴ بایت، SHA-256
  `16c2293d6d4b0f686d00a001c3a2e1b7e596797877a40b4618e8c218b59ed425`،
  نسخه 2.2.1.

## تست‌های محلی

- PHP: `run.php` **447/447**، `ai_v5_run.php` **24/24**،
  `update_v5_run.php` **10/10**؛ `php -l` تمیز.
- Flutter هدفمند: `v5_update_manifest_test.dart` **10/10** (شامل fixture
  امضاشده با کلید production و تأیید با کلید pinned)،
  `v5_update_gate_test.dart` **5/5**؛ تست‌های موجود updater/RootGate
  **61/61** (بدون تضعیف assertion).
- Signer self-test **19/19**؛ `--check-key` تطابق کلید خارجی با کلید pinned.
- اسکن secret: ۶۸۸ فایل، ۰ یافته.

## آنچه در این نسخه تأیید نشده (صادقانه)

- ذخیرهٔ مانیفست/سیاست امضاشده روی دستگاه (state فقط در حافظه؛ cold start
  آفلاین می‌تواند از «ادامه» استفاده کند).
- پیش‌بررسی گواهی امضای APK، backup/restore و rollback.
- E2E امولاتور با مانیفست امضاشده/release build یا دستگاه فیزیکی.
- secret `AZIN_MANIFEST_SIGNING_KEY` در GitHub پیکربندی نشده؛ انتشار واقعی سایت
  عمداً fail-closed است.
- سیاست از پنل WP قابل ویرایش نیست؛ نیاز به امضا/بازنشر مانیفست دارد.
- ترتیب استقرار: تا نصب پلاگین 2.2.1 و مانیفست امضاشده، اپ release 4.2.0
  مانیفست بدون امضای فعلی production را رد می‌کند (صفحهٔ خطا/ادامه).
- شکاف‌های AI/OCR/داده واقعی نسخه 4.1.0 باقی است.

---

# بررسی نامزد نسخه ۴٫۳٫۰ (build 8) — V7 (کش آفلاین مانیفست امضاشده)

تاریخ: ۲۰۲۶-۱۲-۲۹. نامزد شاخه؛ **هیچ tag/Release/آپلود/استقرار production
انجام نشد**. کد روی commit `4db90aa`؛ مستندات در commit بعدی.

- **CI `52532578484`**: success؛ Flutter **717/717**؛ analyze 0 error (۲۶
  warning/۱۹۴ info، جمع ۲۲۰)؛ backend lint و Android build سبز.
- **E2E `52532578617`**: success؛ 15/15 assertion groups، 34/34 mock checks،
  پلاگین 2.2.1، PDF **588,100 بایت**؛ artifact `18150516025`.
- **Release dry-run `52532583878`**: success، `DRY_RUN=true TAG=`، self-test
  امضاگر 19/19، بدون انتشار؛ artifact `18150696326`.
- APK: 76,255,323 بایت، SHA-256
  `7d4ac49b45b8eb6cfa1b04cc4d88333da80f234d13e55fb411889e2086ab229c`،
  versionName 4.3.0/versionCode 8، arm64-v8a، گواهی production.
- AAB: 60,417,604 بایت، SHA-256
  `956e2d639ae29f9761e5f0b44257f3e829c6e952301389dc37c63fdec4f36984`.
- تست‌های محلی: `v5_update_offline_cache_test` **4/4**؛ مجموع updater/RootGate
  **77/77**؛ PHP 447+24+10 (بدون تغییر بک‌اند).
- **تأییدنشده:** نصب تازه + اجرای کاملاً آفلاین بدون کش اولیه؛ پیش‌بررسی گواهی
  APK؛ backup/rollback؛ E2E اجباری امضاشده/دستگاه فیزیکی؛ secret کلید امضا؛
  ویرایش سیاست از پنل؛ شکاف‌های AI/OCR/دادهٔ واقعی.
