# شواهد تست واقعی ارتقای v1.0.0 → V3.0.0 روی امولاتور — ۲۰۲۶-۱۲-۲۸

- **Workflow:** `V3 Upgrade E2E` (`.github/workflows/v3-upgrade-e2e.yml`)
- **Run سبز:** <https://github.com/nevermore021/ettehad-proforma/actions/runs/52307344202> — commit `abeed84` (کد اپ/بک‌اند همان `578e486`؛ تفاوت فقط دو اصلاح اسکریپت E2E)
- **ورودی اجرا:** `interrupt_download=false` (این اجرای اصلی ارتقا؛ تست قطع شبکه برای v1 که resume ندارد best-effort است و در توضیح محدودیت‌ها آمده)
- **APK تست v1:** `v1.0.0-build2-x86_64-test.apk` — SHA-256 `0ef40fe836306c877bbf97617c2476452f876ee37366c60741514332d8501dfb` (از tag `v1.0.0`، امضاشده با release keystore؛ فقط ABI x86_64 در worktree موقت اضافه شد)
- **APK تست V3:** `v3.0.0-build4-x86_64-test.apk` — SHA-256 `0d04ba852a325f7f3c8a09f695e92ea60289bb282f7f4992d1f83be694a92c6f` (از HEAD، امضاشده با همان keystore؛ فقط ABI x86_64)
- **نتیجه:** Shell checks: **PASS=7 / FAIL=0**؛ UI driver: **PASS=24 / FAIL=0 / SKIP=0 / WARN=1** (WARN فقط برای مقایسهٔ hex گواهی در `dumpsys`؛ `apksigner` تساوی گواهی را تأیید کرد و Package Manager نصب را پذیرفت).
- **شواهد کامل:** artifact `v3-upgrade-e2e-evidence` در همان run و کپی محلی `D:\myproject\azin-deliverables\v3-upgrade-e2e-evidence-52307344202.zip` (۲۹MB، شامل XMLهای UiAutomator، لاگ‌ها و همهٔ اسکرین‌شات‌ها). این پوشه نسخهٔ سبک و ماندگار شواهد است.

## چه چیزی اثبات شد

1. APK امضاشدهٔ v1.0.0 (build 2) روی امولاتور API 30 x86_64 نصب و اجرا شد؛ ورود واقعی با شمارهٔ تست و OTP محلی انجام شد.
2. v1 خودش manifest محلی V3 (build 4) را خواند و بنر «نسخه جدید ۳.۰.۰ آماده است» و شیت آپدیت را نمایش داد.
3. دانلود واقعی قطعهٔ APK از **HTTPS عمومی** (cloudflared → آپلودهای WP محلی) انجام شد؛ اپ v1 اندازه/SHA را بررسی کرد و فایل نهایی در پوشهٔ آپدیت قرار گرفت.
4. Package Installer واقعی اندروید از طریق UiAutomator باز و «install»/«done» تأیید شد؛ `versionName=3.0.0` و `versionCode=4` روی دستگاه تأیید شد.
5. داده‌های خصوصی اپ و نشست v1 حفظ شدند: دایرکتوری داده با همان uid/gid/inode، فایل‌های قبلی موجود، `azin.cache.user.v1` موجود؛ V3 مستقیماً وارد شل شد و OTP نخواست.
6. V3 نمایش داد که به‌روز است («شما از آخرین نسخه استفاده می‌کنید»، نسخهٔ فعلی ۳.۰.۰ ساخت ۴) و دیگر آپدیت build 4 را پیشنهاد نکرد.
7. لاگ دسترسی وردپرس درخواست‌های واقعی اپ را ثبت کرد: `app/update` با `version_code=2` (v1)، `app/update` با `version_code=4` (V3)، `/auth/me` با ۲۰۰، و دانلود قطعه با UA `AzinProformaUpdater/1.0`.

## تصاویر کلیدی

| فایل | توضیح |
|---|---|
| `screenshots/v1-01-login.png` | صفحهٔ ورود v1.0.0 |
| `screenshots/v1-04-home-logged-in.png` | خانهٔ v1 پس از ورود + بنر آپدیت |
| `screenshots/v1-06-update-sheet.png` | شیت آپدیت v1: نسخه ۳٫۰٫۰، ساخت ۴، دانلود تکه‌ای |
| `screenshots/installer-01..03.png` | دیالوگ‌های واقعی Package Installer |
| `screenshots/v3-01-home-logged-in.png` | V3 پس از ارتقا، وارد‌شده بدون OTP |
| `screenshots/v3-04-update-sheet.png` | V3: «شما از آخرین نسخه استفاده می‌کنید» |

## محدودیت‌های صریح

- این تست از **build تستی x86_64** استفاده کرد چون امولاتور GitHub Actions x86_64 است؛ APK تحویلی production فقط arm64 است. کد اپ، نسخه، امضا و مسیر آپدیت یکسان است؛ فقط ABI و API base (loopback) در build تستی تغییر کرده است.
- توقف/ادامهٔ دانلود (Range/resume) در v1 وجود ندارد؛ v1 در قطع شبکه از صفر شروع می‌کند. resume در V3 با تست‌های واحد/ویجت و فایل واقعی ۷۵٫۷MB تأیید شده است. این اجرا `interrupt_download=false` داشت تا مسیر اصلی ارتقا قطعی ثبت شود.
- `litertlm_dart` بستهٔ بومی arm64 دارد و در build تستی x86_64 غیرفعال است؛ این تست OCR/مدل محلی را اجرا نمی‌کند.
- `install unknown apps` با appops در محیط تست grant شد؛ در دستگاه واقعی کاربر باید مجوز را تأیید کند. خود امضا توسط Android Package Manager بررسی شد و نصب درجا موفق بود.
- نصب APK نهایی arm64 روی گوشی واقعی arm64 یا Page/Play همچنان تست نشده است (آیتم صریح NOT TESTED در گزارش نهایی).
