# تست واقعی ارتقای درون‌برنامه‌ای v1.0.0 (build 2) → V3.0.0 (build 4) روی امولاتور

این سند workflow و اسکریپت‌های تست E2E ارتقای واقعی را توضیح می‌دهد: نصب APK امضاشدهٔ نسخهٔ ۱.۰.۰ (ساخت ۲) روی امولاتور x86_64، ورود با OTP، بستهٔ به‌روزرسانی که خودِ اپ نسخهٔ ۱ از مانیفست محلی می‌خواند، دانلود واقعی از HTTPS، قطع اختیاری شبکه و تلاش مجدد، تأیید نصب‌کنندهٔ اندروید (Package Installer)، بررسی نسخه/امضا/داده‌ها و سپس اجرای V3 و اطمینان از «به‌روز بودن».

> **وضعیت اجرا: ✅ اجرا و PASS شد (۲۰۲۶-۱۲-۲۸).** اجرای سبز: <https://github.com/nevermore021/ettehad-proforma/actions/runs/52307344202> روی commit `abeed84` (کد اپ/بک‌اند `578e486`). نتیجه: Shell PASS=7/FAIL=0؛ UI PASS=24/FAIL=0/SKIP=0/WARN=1 (WARN فقط مقایسهٔ hex گواهی در `dumpsys`؛ تطبیق گواهی با `apksigner` و پذیرش نصب توسط Package Manager موفق بود). این اجرا با `interrupt_download=false` انجام شد؛ v1 اصلاً resume ندارد و resume مربوط به V3 در تست‌های واحد/فایل واقعی ۷۵٫۷MB پوشش داده شده است. شواهد ماندگار و تصاویر: [`evidence/v3-upgrade-e2e-20261228/README.md`](evidence/v3-upgrade-e2e-20261228/README.md).

## فایل‌ها

| فایل | نقش |
|---|---|
| `.github/workflows/v3-upgrade-e2e.yml` | workflow دستی (`workflow_dispatch`)؛ build دو APK تستی امضاشده، راه‌اندازی WP محلی، اجرای امولاتور، جمع‌آوری شواهد و پاک‌سازی |
| `scripts/e2e/v3_upgrade_e2e.sh` | هماهنگ‌کنندهٔ اجرا داخل `reactivecircus/android-emulator-runner`: انتخاب تونل HTTPS، ساخت و تأیید مانیفست/قطعات، اجرای driver رابط کاربری، جمع‌آوری لاگ سرور و ساخت `report.md` |
| `scripts/e2e/v3_upgrade_ui.py` | driver وابسته به `adb` + UiAutomator روی APKهای واقعی: نصب v1، ورود OTP، شیت آپدیت v1، دانلود/قطع/تلاش مجدد، نصب‌کنندهٔ سیستم، بررسی نسخه/امضا/داده و اجرای V3 |
| `scripts/e2e/v3_upgrade_manifest.py` | `prepare`: تقسیم APK به قطعات <۵۵MiB و ساخت `update.json` (قرارداد V3 + فیلدهای legacy v1)؛ `verify`: بررسی پاسخ واقعی `/app/update` برای build 2 و 4 و دانلود همهٔ قطعات از URL عمومی HTTPS و بازسازی SHA-256 |
| `scripts/e2e/v1_test_abi_patch.py` | patch فقط‌تستی روی worktree موقت tag `v1.0.0`: افزودن همان خصیصهٔ opt-in `azinTestAbis` به Gradle نسخهٔ ۱ (سازگار با CRLF ذخیره‌شده در tag) |
| `app/android/app/build.gradle.kts` | خصیصهٔ opt-in `azinTestAbis` مخصوص build تست؛ رفتار پیش‌فرض production همان `arm64-v8a` و حذف `lib/x86_64` است |
| `docs/testing/emulator_upgrade_e2e.md` | همین سند |

فایل‌های موجودِ release/CI، منطق آپدیت اپ، backend و مستندات آپدیت (جز این سند) تغییر نکرده‌اند. هیچ commit/push یا انتشار روی سایت زنده انجام نشده است.

## چه چیزی اثبات می‌شود

1. **APKهای واقعی و امضاشده:** دو APK **release** (نه debug/profile) با همان keystore انتشار (`app/android/key.properties` موقت) ساخته می‌شوند:
   - نسخهٔ ۱: `1.0.0+2` از tag ثابت `v1.0.0` در یک worktree موقت (تگ و تاریخچه دست‌نخورده)؛ commit تأییدشده: `b663007d42bfbd134c655536638e0642502f8e4e`.
   - نسخهٔ ۳: `3.0.0+4` از commit جاری (HEAD) که trigger شده است.
   - هر دو با `--dart-define=AZIN_API_BASE=http://127.0.0.1:8080/wp-json/azin/v1` ساخته می‌شوند تا به استک محلی وصل شوند. اپ در build تست، `x86_64` دارد تا روی امولاتور اجرا شود.
   - `apksigner` و `aapt2` پیش از هر چیز تأیید می‌کنند: package یکسان، versionCode 2 و 4، versionName 1.0.0 و 3.0.0، هر دو با امضای v2 معتبر، **یکسان بودن گواهی امضا**، وجود `lib/x86_64/libflutter.so` و `libapp.so` و نبود هیچ کتابخانهٔ arm64 در buildهای تستی.
2. **مانیفست واقعی روی API محلی:** `wp-content/uploads/azin-proforma/update.json` در کانتینر WP محلی نوشته می‌شود: `version=3.0.0`، `version_code=4`، `build_number=4`، `min_supported_build=2`، `mandatory=false`، `sha256` و `size` واقعی APK، `apk_parts` با URLهای HTTPS و `apk_url=""`. پاسخ واقعی `GET /wp-json/azin/v1/app/update` برای build 2 باید `update_available=true` و `update_type=optional` باشد و برای build 4 باید `update_available=false` و `update_type=none`. `verify` همهٔ قطعات را از URL عمومی HTTPS دانلود و SHA-256 کل را بازسازی می‌کند (و تست محلی نشان داد قطعهٔ دستکاری‌شده رد می‌شود).
3. **HTTPS برای دانلود APK:** URLهای دانلود باید HTTPS باشند (سرور V3 URL غیر HTTPS را حذف می‌کند و اپ V3 هم اجازه نمی‌دهد). مسیر اصلی: **cloudflared quick tunnel** به استک WP محلی (فایل‌های قطعه در `uploads/azin-proforma/releases/3.0.0/`). مسیر جایگزین خودکار: یک **GitHub prerelease موقت** با assetهای عمومی که در پایان (trap اسکریپت و گام cleanup workflow) حذف می‌شود. پیش‌فرض `auto` است: اول cloudflared، در صورت شکست fallback.
4. **ورود واقعی v1 با OTP:** اپ v1 روی امولاتور اجرا می‌شود، شمارهٔ تست `09125550001` را وارد می‌کند، درخواست کد از API محلی می‌فرستد و کد ۶ رقمی از mu-plugin تستی `scripts/e2e/azin-e2e-otp.php` (`azin-e2e/v1/otp`، فقط در استک موقت) خوانده و وارد می‌شود. ورود باید به `MainShell` برسد (`auth/verify-code` با ۲۰۰ در access log).
5. **آپدیت‌کنندهٔ خودِ نسخهٔ ۱:** پس از ورود، بررسی خودکار آپدیت در v1 انجام می‌شود؛ بنر خانه «نسخه جدید ۳.۰.۰ آماده است» ظاهر می‌شود (چون `mandatory=false` و `min_supported_build=2`، آپدیت اختیاری است). اسکریپت روی بنر می‌زند و شیت آپدیت v1 را باز می‌کند، سپس وجود موارد زیر را در UI بررسی می‌کند: «نسخه فعلی 1.0.0 (ساخت 2)»، «نسخه 3.0.0 آماده نصب است»، «ساخت 4» و نشان «دانلود تکه‌ای». اگر بنر خانه در ۲۰ ثانیه دیده نشود، اسکریپت به‌جای آن از مسیر «بیشتر → به‌روزرسانی اپلیکیشن» همان شیت واقعی را باز می‌کند (WARN ثبت می‌شود) و بررسی‌های شیت همچنان انجام می‌شوند.
6. **دانلود واقعی و پیشرفت:** با زدن دکمهٔ «دانلود و نصب به‌روزرسانی»، خود v1 قطعات را از manifest می‌گیرد. پیشرفت دانلود از طریق اندازهٔ فایل `.part` (با `adb root`، اگر موجود باشد) و متن‌های UI ثبت می‌شود. پس از پایان، v1 فایل نهایی را در پوشهٔ `updates` می‌گذارد؛ اسکریپت SHA-256 همان فایل روی دستگاه را با SHA-256 APK ورودی مقایسه می‌کند (شاهد مستقیم تأیید SHA توسط v1). سپس v1 با `open_filex` نصب‌کنندهٔ اندروید را باز می‌کند.
7. **قطع اختیاری شبکه و تلاش مجدد (best-effort):** اگر `adb root` فعال باشد، یک watcher روی خود دستگاه به محض رسیدن `.part` به ≥۱MiB حالت هواپیما را روشن می‌کند تا دانلود قطع شود. انتظار می‌رود شیت v1 خطا نشان دهد و **فایل `.part` را حذف کند** (v1 قابلیت resume/Range ندارد)، سپس اسکریپت شبکه را برمی‌گرداند و دکمهٔ دانلود را دوباره می‌زند تا v1 از صفر دانلود کند. اگر دانلود قبل از قطع کامل شود، این مورد `SKIP` می‌شود و تست اصلی ادامه می‌یابد. با `interrupt_download=false` غیرفعال می‌شود.
8. **نصب‌کنندهٔ واقعی اندروید:** `REQUEST_INSTALL_PACKAGES` برای پکیج با `adb shell appops set ... allow` از قبل اجازه داده می‌شود (در شواهد ثبت می‌شود؛ تنظیم محیط تست است) و verifier تستی خاموش می‌شود. اسکریپت صفحه‌های Package Installer را از طریق UiAutomator می‌بیند، از هر صفحه screenshot + XML ذخیره می‌کند و دکمه‌های مثبت شناخته‌شده را می‌زند (`Update`/`Install`/`Install anyway`/`Continue`/`OK` و در پایان `Open`/`Done`). دکمه‌های منفی (`Cancel`/`Don't install`/...) هرگز زده نمی‌شوند.
9. **تأیید نسخه و امضا پس از نصب:** `dumpsys package` باید `versionName=3.0.0` و `versionCode=4` را نشان دهد؛ `primaryCpuAbi=x86_64` باشد؛ `lastUpdateTime` با `firstInstallTime` متفاوت باشد؛ و hex گواهی امضای قبل/بعد هم‌پوشانی داشته باشد (علاوه بر تطبیق کامل گواهی APKها با `apksigner`). خودِ Android هم در صورت عدم تطابق امضا نصب را رد می‌کند.
10. **حفظ داده‌ها:** پیش از ارتقا، ورود v1 ذخیره می‌شود؛ اسکریپت (در صورت وجود root) پیش و پس از نصب بررسی می‌کند: `uid/gid/inode` دایرکتوری دادهٔ اپ یکسان باشد، فایل‌های `shared_prefs`/`files` قبلی هنوز وجود داشته باشند و کلید `azin.cache.user.v1` در SharedPreferences باقی مانده باشد. شاهد رفتاری اصلی: V3 **بدون هیچ OTP** مستقیماً وارد `MainShell` می‌شود. در access log سرور، `auth/me` با ۲۰۰ ثبت می‌شود (نشست ذخیره‌شده پذیرفته شده است). در این تست فاکتور یا دادهٔ تجاری جدیدی ساخته نمی‌شود؛ تمرکز روی نشست/کش کاربر و یکپارچگی دایرکتوری داده است.
11. **عدم پیشنهاد دوبارهٔ آپدیت در V3:** پس از اجرای V3، اسکریپت صبر می‌کند تا بررسی خودکار آپدیت انجام شود؛ خانه نباید بنر «نسخه جدید ۳.۰.۰» یا «به‌روزرسانی الزامی» داشته باشد. سپس از تب «بیشتر» به «به‌روزرسانی اپلیکیشن» می‌رود؛ زیرعنوان باید «نسخه فعلی ۳.۰.۰» باشد و شیت باید «شما از آخرین نسخه استفاده می‌کنید» و «نسخه فعلی: 3.0.0 (ساخت 4)» را نشان دهد و دکمهٔ دانلود نداشته باشد. در access log نیز درخواست `/app/update?...version_code=4` و پاسخ «بدون آپدیت» دیده می‌شود.
12. **شواهد سمت سرور:** access log کانتینر WP در `logs/wp-access.log` ذخیره می‌شود و اسکریپت این‌ها را بررسی می‌کند (اگر access log در `docker compose logs` موجود باشد): درخواست `app/update` با `version_code=2`، درخواست `app/update` با `version_code=4`، `verify-code` با ۲۰۰ و `auth/me` با ۲۰۰. برای اینکه درخواست‌های curl/urllib خودِ workflow (preflight و verify میزبان) با درخواست‌های اپ اشتباه نشوند، این شمارش‌ها فقط خطوطی را می‌شمارند که User-Agent کلاینت Dart را دارند (`Dart/… (dart:io)`). برای مسیر cloudflared، درخواست قطعات فقط با User-Agent `AzinProformaUpdater/1.0` شمرده می‌شود (یعنی دانلود از خود آپدیت‌کنندهٔ v1؛ verify میزبان با UA دیگری دانلود می‌کند). اگر access log در دسترس نباشد، این بخش `WARN` می‌شود و بررسی‌های UI/پکیج مبنا می‌مانند.

## چرا HTTP روی 127.0.0.1 در release جواب می‌دهد؟

APKهای production در manifest دارای `android:usesCleartextTraffic="false"` هستند و این تست هم همان manifest را دارد. اما engine فلاتر در hook اتصال HTTP، **loopback را همیشه مجاز** می‌کند (`_getHttpConnectionHookClosure` → `_isLoopback(uri.host)`؛ در سورس engine: `flutter/lib/ui/hooks.dart`). به همین دلیل API با `http://127.0.0.1:8080` و `adb reverse tcp:8080 tcp:8080` در build تستی release کار می‌کند، بدون هیچ تغییری در manifest امنیتی production. URL دانلود APK همچنان باید HTTPS باشد؛ این مورد توسط سرور و اپ V3 اعمال می‌شود و مسیرهای tunnel/ prerelease آن را فراهم می‌کنند.

## تغییر ABI و حفظ رفتار production

در `app/android/app/build.gradle.kts`:

- `azinTestAbis` (از `-PazinTestAbis=...` یا env `ORG_GRADLE_PROJECT_azinTestAbis=...`) فقط مقادیر مجاز `armeabi-v7a, arm64-v8a, x86, x86_64` را می‌پذیرد.
- **بدون این خصیصه:** همان خط قبلی `abiFilters += listOf("arm64-v8a")` اجرا می‌شود و `lib/x86_64/**` همچنان حذف می‌شود — دقیقاً رفتار قبلی؛ buildهای production/Release workflow هیچ‌وقت این خصیصه را ست نمی‌کنند.
- **با `azinTestAbis=x86_64`:** چون Flutter Gradle plugin هنگام apply شدن، `abiFilters` را با ABIهای پیش‌فرض پر می‌کند، اسکریپت `abiFilters` را clear و فقط ABIهای opted-in را اضافه می‌کند؛ `lib/x86_64/**` دیگر حذف نمی‌شود و همهٔ ABIهای opted-in‌نشده (از جمله `arm64-v8a`) در `packaging.jniLibs.excludes` حذف می‌شوند. همراه با `flutter build apk --release --target-platform android-x64`، APK فقط `x86_64` می‌سازد تا assertionهای `aapt2`/`unzip` (وجود `lib/x86_64` و نبود `lib/arm64-v8a`) تضمین شوند. buildهای debug بدون تغییر می‌مانند.
- build نسخهٔ ۱ از tag `v1.0.0`: اسکریپت `v1_test_abi_patch.py` فقط در worktree موقت همان سه تغییر لازم را روی `build.gradle.kts` اعمال می‌کند (با حفظ CRLF ذخیره‌شده در tag) و سپس build انجام و worktree حذف می‌شود. هیچ commit/تگ/history تغییر نمی‌کند. commit tag در workflow assert می‌شود.
- Buildهای تستی علاوه بر ABI، فقط `--dart-define=AZIN_API_BASE` و `--build-name/--build-number` می‌گیرند؛ امضا با همان keystore انتشار است.

**توجه:** اثبات نهایی اینکه Release production هنوز فقط `arm64-v8a` می‌سازد، یک Release dry-run جداگانه است (خارج از این workflow). تغییر Gradle از نوع opt-in است و مسیر بدون خصیصه را بایت‌به‌بایت مثل قبل نگه می‌دارد.

**چرا UiAutomator می‌تواند UI فلاتر را ببیند؟** وقتی `uiautomator dump` اجرا می‌شود، `UiAutomation` در سیستم اندروید به‌عنوان سرویس دسترسی‌پذیری فعال می‌شود؛ در AOSP (`AccessibilityManagerService.updateAccessibilityEnabledSettingLocked`) مقدار `ACCESSIBILITY_ENABLED` وقتی UiAutomation در حال اجراست ۱ می‌شود. Flutter نیز با دیدن `accessibilityManager.isEnabled()==true` درخت Semantics را فعال می‌کند و بریج اندرویدی آن، TextField را با کلاس `android.widget.EditText` و مقدار متنی و بقیهٔ ویجت‌ها را با `content-desc`/`text` در دسترس می‌گذارد (در سورس engine: `AccessibilityBridge.java`، `BaseRoleConfigurator.java`). به همین دلیل اسکریپت می‌تواند متن دکمه‌ها را پیدا کند و مقدار فیلدها را پس از تایپ بررسی کند. این رفتار با یک اجرای واقعی روی امولاتور هنوز تأیید نشده و بزرگ‌ترین ریسک «اولین اجرا» است؛ در صورت بروز مشکل، `ui/failure-*.xml` نشان می‌دهد درخت دسترسی‌پذیری چه چیزی برگردانده است.

## نحوهٔ اجرا (برای lead)

پیش‌نیازها:

- secrets موجود release: `ANDROID_KEYSTORE_BASE64`، `ANDROID_KEYSTORE_PASSWORD`، `ANDROID_KEY_PASSWORD`، `ANDROID_KEY_ALIAS` (هیچ‌کدام در لاگ چاپ نمی‌شوند).
- `GITHUB_TOKEN` خودکار با `permissions: contents: write` (برای ساخت/حذف prerelease موقت در fallback). مخزن عمومی است؛ در صورت private شدن، fallback قبل از شروع به‌درستی رد می‌شود.
- `WPCC_KEY` لازم **نیست** و استفاده نمی‌شود؛ هیچ تماسی با سایت زنده یا Release واقعی گرفته نمی‌شود.

مراحل:

1. فایل‌ها را در مخزن commit و به branch اصلی push کنید (workflow باید روی default branch باشد تا `gh workflow run` ببیندش). فایل‌های این کار در `git status` این‌ها هستند:
   `.github/workflows/v3-upgrade-e2e.yml`، `scripts/e2e/v3_upgrade_e2e.sh`، `scripts/e2e/v3_upgrade_ui.py`، `scripts/e2e/v3_upgrade_manifest.py`، `scripts/e2e/v1_test_abi_patch.py`، `app/android/app/build.gradle.kts`، `docs/testing/emulator_upgrade_e2e.md`.
2. اجرای دستی:
   ```bash
   gh workflow run "V3 Upgrade E2E" --ref main
   # یا صریح:
   gh workflow run "V3 Upgrade E2E" --ref main -f transport=auto -f interrupt_download=true
   gh run list --workflow "V3 Upgrade E2E" --limit 3
   gh run watch <run-id>
   ```
   یا از Actions → «V3 Upgrade E2E» → Run workflow. ورودی‌ها:
   - `transport`: `auto` (پیش‌فرض؛ اول cloudflared بعد prerelease موقت)، `cloudflared` (فقط تونل؛ در صورت شکست fail)، `github-release` (فقط prerelease موقت).
   - `interrupt_download`: پیش‌فرض `true`؛ برای حذف کامل مرحلهٔ قطع شبکه `false` بگذارید.
3. دانلود شواهد بعد از اجرا:
   ```bash
   gh run download <run-id> -n v3-upgrade-e2e-evidence -D evidence-upgrade
   gh run download <run-id> -n v3-upgrade-e2e-test-apks -D test-apks
   ```
   اگر اجرا fail شد، Job Summary و `report.md` و `screenshots/failure-*.png` و XMLهای `ui/failure-*.xml` و `logs/logcat-azin.txt` مسیر تشخیص را نشان می‌دهند.

## شواهد مورد انتظار در artifact `v3-upgrade-e2e-evidence`

`evidence/upgrade-e2e/` شامل:

- `report.md` — گزارش کامل: مشخصات APKها و SHA-256، transport، جدول checkهای shell و UI، خروجی خلاصهٔ access log، محدودیت‌ها. همان محتوا به Job Summary هم اضافه می‌شود.
- `shell-results.tsv` — checkهای shell/transport.
- `ui-results.json` + `ui-report.md` — checkهای دستگاه/UI به‌صورت ماشین‌خوان و جدول خوانا، همراه `facts` (نسخه‌ها، امضاها، وضعیت interruption، وضعیت root و ...).
- `screenshots/` — حداقل این تصاویر در موفقیت:
  `v1-01-login.png`، `v1-02-login-mobile-entered.png`، `v1-03-otp-step.png`، `v1-04-home-logged-in.png`، `v1-05-home-update-banner.png`، `v1-06-update-sheet.png`، `installer-01.png` … (هر صفحهٔ نصب‌کننده)، `v3-01-home-logged-in.png`، `v3-02-home-no-update-banner.png`، `v3-03-more-update-entry.png`، `v3-04-update-sheet.png`؛ در صورت وقوع قطع شبکه: `v1-07-download-interrupted.png`؛ در صورت خطا: `failure-<step>.png`.
- `ui/` — XML خام UiAutomator برای همان صفحه‌ها (`v1-06-update-sheet.xml`، `installer-01.xml` …، `v3-04-update-sheet.xml`، `failure-*.xml`).
- `logs/ui-driver.log`، `logs/ui-driver.stdout.log`، `logs/logcat.txt` (کامل)، `logs/logcat-azin.txt` (فیلترشده مربوط به پکیج/نصب‌کننده/فلومتر/خطاها)، `logs/download-progress.log` (اندازه‌های `.part` در طول دانلود)، `logs/cut-watcher.log` (اگر interruption اجرا شده)، `logs/shell.log`.
- `logs/wp-access.log` (کل لاگ کانتینر WP)، `logs/server-app-requests.log` (خطوط مرتبط)، `logs/server-summary.txt` (شمارنده‌ها).
- `logs/cloudflared.log` و `logs/cloudflared.stdout.log` (در مسیر تونل)، `logs/initial-update-response.json` (پاسخ اولیهٔ API قبل از اجرا).
- `manifest/update.json`، `manifest/prepare-meta.json`، `manifest/verify-result.json` — مانیفست دقیق و نتیجهٔ بررسی قرارداد API و دانلود عمومی.
- `apks/v1-apksigner.txt`، `apks/v3-apksigner.txt`، `apks/v1-badging.txt`، `apks/v3-badging.txt`، فهرست entryهای هر APK و `apks/SHA256SUMS.txt`.
- `device/package-before.json`، `device/package-after.json`، `device/before-files.txt`، `device/after-files.txt`، و snapshotهای SharedPreferences (پیش/پس) در صورت وجود `adb root`. در نبود root این فایل‌ها ممکن است ناقص باشند و checks مربوطه `SKIP/WARN` شوند.

artifact دوم (`v3-upgrade-e2e-test-apks`) شامل دو APK تستی امضاشده است: `v1.0.0-build2-x86_64-test.apk` و `v3.0.0-build4-x86_64-test.apk` (retention 7 روز). این‌ها APK تستی با API محلی هستند و نباید با نسخهٔ production اشتباه شوند.

## توالی workflow

1. checkout کامل (تگ‌ها) و اعتبارسنجی نحو/YAML/commit تگ `v1.0.0`.
2. KVM، Java 17، Flutter `3.50.2`، پکیج‌های Android SDK (`platforms;android-36`، `build-tools;36.0.0`، `ndk;28.2.13676358`، `cmake;3.22.1`)، نصب `cloudflared`.
3. decode موقت keystore به `$RUNNER_TEMP/azin-signing/keystore.jks` (فقط برای این job؛ در cleanup حذف می‌شود؛ هیچ مقدار secret چاپ نمی‌شود).
4. build نسخهٔ ۱ از tag در worktree موقت + patch تستی + امضا؛ build نسخهٔ ۳ از HEAD با `ORG_GRADLE_PROJECT_azinTestAbis=x86_64` و `--target-platform android-x64`. خروجی‌ها به `$RUNNER_TEMP/azin-e2e-apks/`.
5. تأیید `apksigner`/`aapt2`/`unzip` برای هر دو APK.
6. بالا آوردن WP+MySQL محلی (`scripts/e2e/compose.apache.yml`)، نصب WP، فعال‌سازی `azin-proforma-api`، کپی mu-plugin تستی OTP، بررسی ۲۰۰ بودن `/app/update`.
7. اجرای `scripts/e2e/v3_upgrade_e2e.sh` داخل `reactivecircus/android-emulator-runner@v2` (API 30، `google_apis`، `x86_64`، `pixel_5`، بدون snapshot) — داخل اسکریپت: تونل/مانیفست/verify، اجرای UI driver، جمع‌آوری access log و گزارش. `adb reverse tcp:8080 tcp:8080` در UI driver برقرار می‌شود.
8. جمع‌آوری لاگ‌های stack، آپلود evidence و APKها، سپس cleanup: حذف prerelease موقت (اگر ساخته شده)، `docker compose down -v`، حذف worktree/keys/موقت‌ها و `app/android/key.properties`.

## امنیت و پاک‌سازی

- هیچ تماسی با سایت زنده، WPCC یا GitHub Release واقعی برقرار نمی‌شود؛ `update.json` فقط داخل کانتینر محلی نوشته می‌شود.
- تونل cloudflared یک URL عمومی تصادفی و موقت است و در پایان کشته می‌شود؛ محتوای آن فقط استک تستی با داده‌های ساختگی و OTP helper تستی است. تا زمان اجرا، هر کسی که URL تصادفی را بداند می‌تواند به استک تستی دسترسی بگیرد (بدون داده واقعی)؛ برای کاهش ریسک، زمان اجرا کوتاه است و تونل در cleanup بسته می‌شود.
- در fallback، یک prerelease با تگ قطعی `e2e-upgrade-<run_id>-<run_attempt>` ساخته می‌شود و در trap اسکریپت و همچنین گام cleanup (با `if: always()`) حذف می‌شود. assetها فقط APK تستی x86_64 با API لوکال هستند.
- keystore فقط در `$RUNNER_TEMP/azin-signing` با `umask 077` است؛ `key.properties` پس از build و در cleanup حذف می‌شود. لاگ‌ها هیچ secret یا رمز keystore را چاپ نمی‌کنند.
- `workflow` فقط `workflow_dispatch` است و `permissions: contents: write` می‌خواهد (برای prerelease موقت). `actions/checkout` روی push اجرا نمی‌شود.

## عیب‌یابی رایج

- **cloudflared خطا داد:** `transport=auto` خودش به GitHub prerelease موقت می‌رود. برای تشخیص `logs/cloudflared*.log` را ببینید. اگر fallback هم شکست خورد، پیام‌های `shell.log` و `report.md` را ببینید (مثلاً private بودن مخزن یا نبود `GH_TOKEN`).
- **پیدا نشدن متن‌های UI / خطای «could not find tappable text»:** `screenshots/failure-*.png` و `ui/failure-*.xml` و `logs/ui-driver.log` را ببینید. ممکن است دسترسی‌پذیری Flutter دیر فعال شود، متن دکمه‌ها در نسخهٔ دیگری متفاوت باشد یا صفحه‌ای غیرمنتظره (دیالوگ سیستمی) باز شده باشد. اسکریپت در هر مرحله diagnostic می‌گیرد.
- **گیر کردن در نصب‌کننده:** اگر صفحهٔ «Install unknown apps / Settings» ظاهر شد، یعنی appop درست اعمال نشده؛ `logs/ui-driver.log` مقدار `appops get` را دارد. اسکریپت دکمه‌های مثبت رایج را می‌زند؛ اگر متن دکمه ناشناخته بود، XML آن صفحه در `ui/installer-*.xml` ذخیره می‌شود و می‌توان دکمه را به `_POSITIVE_CONFIRM` افزود.
- **interruption اجرا نشد:** اگر دانلود سریع‌تر از watcher تمام شود یا `adb root` در دسترس نباشد، `SKIP/WARN` ثبت می‌شود؛ تست اصلی fail نمی‌شود. با `-f interrupt_download=false` می‌توانید مرحله را کلاً حذف کنید.
- **دامنهٔ ۹۰ دقیقه:** job timeout 90 دقیقه است (buildها + boot امولاتور + تست). اگر runner کند باشد، `timeout-minutes` را افزایش دهید.
- **ادغام با کار هم‌زمان سایر agentها:** این workflow از commit جاری build می‌کند؛ اگر تغییرات ناتمام دیگری روی `app/lib` یا backend در همان commit باشد، build/تست متأثر می‌شود. قبل از trigger مطمئن شوید HEAD سبز است.

## چه چیزی در این محیط اعتبارسنجی شده و چه چیزی هنوز نه

**انجام‌شده (محلی، بدون اجرای Actions):**

- `bash -n` روی `scripts/e2e/v3_upgrade_e2e.sh` و همهٔ بلوک‌های `run` workflow (پس از جایگزینی expressionها).
- `python3 -m py_compile` روی سه helper پایتون؛ parse شدن YAML workflow و بررسی ساختار job/stepها.
- اجرای `v1_test_abi_patch.py` روی worktree واقعی tag `v1.0.0`: خروجی درست، حفظ CRLF، اجرای دوباره به‌درستی رد شد و تنها همان یک فایل تغییر کرد.
- تست mock کامل `v3_upgrade_manifest.py`: `prepare` با APK ساختگی ۶۰MiB (دو قطعه)، سپس `verify` روی mock API + سرور HTTPS با گواهی self-signed و `SSL_CERT_FILE`؛ همهٔ checkها PASS و در تست منفی، قطعهٔ دستکاری‌شده رد شد.
- تست واحد توابع نرمال‌سازی/تطبیق متن UI (شامل ZWNJ، ارقام فارسی، «تأیید/تایید»، «به‌روزرسانی/بهروزرسانی»، «تکه‌ای/تکهای») و انتخاب دکمهٔ نصب‌کننده روی XML نمونه.

**هنوز اثبات‌نشده تا وقتی lead اجرا کند:**

- Compile واقعی هر دو APK (build با keystore واقعی و Flutter 3.50.2)؛ این ماشین Android SDK/NDK و دسترسی به secrets/hypervisor ندارد.
- اجرای واقعی workflow روی GitHub Actions، ساخت تونل cloudflared/GitHub prerelease، دانلود قطعات از تونل واقعی.
- UI واقعی Flutter release روی امولاتور: ورود OTP، باز شدن شیت v1، دانلود، interruption، دکمه‌های نصب‌کنندهٔ اندروید در API 30 و رفتار V3. این ریسک‌ها با diagnosticهای متعدد پوشش داده شده‌اند اما اولین اجرا ممکن است به تنظیم کوچک متن دکمه/زمان‌بندی نیاز داشته باشد.
- ارتقای واقعی روی دستگاه arm64؛ ABIهای production؛ نصب/ارتقای نسخهٔ منتشرشدهٔ واقعی. این تست «مسیر آپدیت درون‌برنامه‌ای» را با APKهای تستی هم‌امضا و هم‌نسخه اثبات می‌کند، جایگزین تست device واقعی برای arm64 یا انتشار production نیست.
- **نکتهٔ x86_64 و litertlm:** بستهٔ `litertlm_dart` فقط archive بومی اندروید `arm64` منتشر می‌کند؛ hook آن برای `android_x86_64` عمداً code asset را skip می‌کند («The build proceeds without this CodeAsset») تا build x86_64 سبز شود. در نتیجه در APK تستی x86_64، استنتاج محلی LiteRT-LM در دسترس نیست؛ این تست فقط ورود، آپدیت، دانلود/نصب و UI شل/آپدیت را اجرا می‌کند و هیچ‌جا به AI/OCR محلی نیاز ندارد. جاب Live E2E موجود هم با همان وابستگی‌ها اپ را روی امولاتور x86_64 (build دیباگ) اجرا می‌کند. hook و README نسخهٔ 0.21.0 در `D:\DevCache\pub\hosted\pub.flutter-io.cn\litertlm_dart-0.21.0` بررسی شد، اما build واقعی release x86_64 هنوز اجرا نشده است (در فهرست «هنوز اثبات‌نشده» بالا).
- تست منفی «امضای متفاوت باید توسط Android رد شود» (نیازمند APK با کلید دیگر است و در این تست انجام نمی‌شود؛ تطابق امضا با apksigner و نصب موفق با همان امضا اثبات می‌شود).
- انتشار manifest نسخهٔ ۳ روی سایت زنده و GitHub Release واقعی — عمداً جزو این کار نیست و انجام نشده است.
