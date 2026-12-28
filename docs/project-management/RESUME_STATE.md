# نقطهٔ ادامه کار (RESUME_STATE) — V3 نهایی

> آخرین به‌روزرسانی: ۲۰۲۶-۱۲-۲۸ (Asia/Tehran) • نسخه: `3.0.0+4` • تگ: `v3.0.0` • Commit شواهد/انتشار: `dd9616f`

- **وضعیت:** نسخهٔ ۳ ساخته، تست و منتشر شد؛ APK/AAB امضاشده در GitHub Release `v3.0.0` و سایت زنده در دسترس‌اند. گزارش نهایی: [`FINAL_ACCEPTANCE_REPORT.md`](FINAL_ACCEPTANCE_REPORT.md) • تست‌ها: [`docs/testing/V3_TEST_REPORT.md`](../testing/V3_TEST_REPORT.md).
- **نسخه:** `pubspec.yaml` = `3.0.0+4` (versionCode 4) • بک‌اند زنده = افزونه 2.0.0 / API 2 / DB 2.3.0 • مدل بینایی پیش‌فرض = `deepseek-v4.1-flash` روی OpenCode Go.
- **آخرین Commitها:** `578e486` (کد/تست/مستندات V3، E2E، AI، سایز)، `dbb1e24`/`abeed84` (اصلاحات اسکریپت E2E)، `dd9616f` (شواهد E2E و مستندات نهایی، تگ `v3.0.0`). Release workflow `52311429349` روی `dd9616f` **SUCCESS** شد و APK/AAB را روی GitHub Release `v3.0.0` + سایت زنده منتشر کرد: APK 75,730,155 بایت، SHA-256 `f800e27ab4505f091fe233504a7b3b8f19dacb4b8ad57314805e940a0eea8a75`؛ AAB 60,041,255 بایت، SHA-256 `5c3dd72d6b4d6e0560b35b3dde87d8075f58130d07ccd54746ed431929496739`. manifest زنده: build 4 برای build<4 و up-to-date برای build 4.
- **تست‌های محلی:** Flutter **۴۵۳/۴۵۳**؛ PHP **۳۴۹/۳۴۹**؛ analyze ۰ error؛ format تمیز؛ secret scan ۰ HIGH/CRITICAL.
- **تست واقعی آپدیت:** `V3 Upgrade E2E` run [52307344202](https://github.com/nevermore021/ettehad-proforma/actions/runs/52307344202) — v1.0.0+2 امضاشده → ورود OTP → بنر/شیت آپدیت v1 → دانلود HTTPS → Package Installer → V3.0.0+4 → نشست/داده حفظ شد → «به‌روز است». UI 24 PASS، Shell 7 PASS، FAIL=0. شواهد: [`docs/testing/evidence/v3-upgrade-e2e-20261228/`](../testing/evidence/v3-upgrade-e2e-20261228/README.md).
- **آزمایشگاه OCR / باقی‌مانده‌ها:** بارگذاری نمونهٔ ادمین، اجرای خودکار مدل‌ها، CER/WER خودکار و مقایسهٔ تجمعی نسخه‌ها پیاده نشده؛ امضای رمزنگاری‌شدهٔ manifest نیست؛ تست روی گوشی arm64 واقعی انجام نشده؛ E2E پنل CSV/XLSX و XLSX واقعی Excel انجام نشده؛ بنچمارک مدل‌ها روی دو تصویر مصنوعی است.
- **اسرار:** کلید OpenCode Go فقط در `wp_options` سایت زنده (`azin_settings`)؛ keystore فقط در GitHub Secrets (برای Release/CI) و خارج از مخزن. هیچ کلیدی در repo/گزارش نیست.
- **گام بعدی پیشنهادی:** تست نصب APK نهایی روی گوشی arm64 واقعی، بازآزمایی مدل بینایی روی عکس‌های واقعی، تکمیل آزمایشگاه و امضای manifest.
