# نقطهٔ ادامه کار (RESUME_STATE)

- **Goal:** `goal-f2a148a8-63a4-434a-9253-e7c618582632` (فعال، ۶۰ دور).
- **آخرین Commit:** `ac4d785` روی `main` (origin همگام).
- **هدف بعدی:** ادامهٔ کار از T-002 (امولاتور) و T-012/T-014/T-015/T-019.
- **امولاتور:** `C:\dev\android\emulator\emulator.exe` (37.4.5)؛ system image API 30 default در `C:\important_mohsen\_work\emu\download\sysimg30_default.zip` (در حال دانلود/resume)؛ مسیر مقصد `C:\dev\android\system-images\android-30\default\x86_64` (یا google_apis). بعد: `avdmanager create avd -n azin30 -k "system-images;android-30;default;x86_64" -d pixel_5`؛ `emulator -avd azin30 -no-window -no-audio -gpu swiftshader_indirect -no-snapshot`؛ `adb wait-for-device`؛ `adb install -r app/build/.../app-release.apk`.
- **بک‌اند:** کد 2.0.0 در `backend/wordpress-plugin` + ZIP `backend/dist/azin-proforma-api.zip` (ساخته‌شده، مستقر نشده). **استقرار زنده فقط با تأیید مالک.** نسخه زنده: 1.2.0.
- **اپ:** `1.0.0+2`؛ نسخهٔ v2 باید `2.0.0+3` (پیشنهاد ops) شود؛ APK فعلی v1 build 2 در `app/build/app/outputs/flutter-apk/app-release.apk` (۷۱٫۸۵MB) و AAB.
- **تست‌ها:** `flutter test --no-pub` → 152 pass؛ `flutter analyze` 0 error (warning/info باقی)؛ `php -l` پاک.
- **اسرار:** `C:\important_mohsen\.secrets\secrets.json` (wpcc_key, github_token, telegram_bot_token, android_keystore_password, telegram_chat_id)؛ keystore `.secrets\azin-release.jks` alias `azin-proforma`.
- **نکات:** PowerShell نیاز به PATH کامل دارد (flutter/jdk/node/git/gh)؛ git = `C:\dev\tools\mingit\cmd\git.exe` در PowerShell ممکن است در PATH نباشد؛ از مسیر کامل استفاده شود. PHP = `C:\dev\tools\php81\php.exe`.
- **مانع:** اسناد پایه مفقود (BLOCKER-001)؛ hypervisor برای امولاتور (BLOCKER-004)؛ تأیید استقرار/انتشار (003).
