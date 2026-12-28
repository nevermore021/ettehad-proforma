# Upgrade E2E — device/UI driver results

- Transport: `cloudflared`
- v1 APK: `v1.0.0-build2-x86_64-test.apk` (build 2)
- V3 APK: `v3.0.0-build4-x86_64-test.apk` (build 4, sha256 `0d04ba852a325f7f3c8a09f695e92ea60289bb282f7f4992d1f83be694a92c6f`)
- Checks: PASS=24 FAIL=0 SKIP=0 WARN=1

| Status | Check | Detail |
|---|---|---|
| PASS | signed v1.0.0 (build 2) test APK installs on the API 30 x86_64 emulator | Performing Streamed Install Success  |
| PASS | install-unknown-apps appop is granted for the package (so the system installer, not Settings, is the gate) | REQUEST_INSTALL_PACKAGES: allow |
| PASS | installed app reports versionName 1.0.0 / versionCode 2 | {"version_code": 2, "version_name": "1.0.0", "first_install_time": "2026-12-28 13:54:01", "last_update_time": "2026-12-28 13:54:01", "primary_cpu_abi": "x86_64", "signatures": ["signatures=PackageSignatures{417a085 versi |
| PASS | v1.0.0 accepts the test mobile and requests a code from the local backend | 09125550001 |
| PASS | v1.0.0 completes the real phone-OTP login and reaches the main shell | OTP via local wp_azin_otp_requests |
| PASS | v1.0.0 persisted user data before the upgrade (cached user/invoice prefs found) | user-cache-in-prefs=True, files=5 |
| PASS | v1.0.0's updater reads the local manifest and shows the home update banner | نسخه جدید ۳.۰.۰ آماده است |
| PASS | v1.0.0's real updater reads the local manifest and offers V3.0.0 (build 4) | update sheet opened from the home banner |
| PASS | update sheet identifies current v1.0.0 (build 2) | نسخه فعلی:\s*1\.0\.0\s*\(ساخت 2\) |
| PASS | update sheet offers V3.0.0 as ready to install | نسخه 3\.0\.0 اماده نصب است |
| PASS | update sheet shows build 4 | ساخت 4 |
| PASS | update sheet shows the multi-part download badge | دانلود تکهای |
| PASS | Android package installer installed V3.0.0 (build 4) over v1.0.0 (build 2) | {"version_code": 4, "version_name": "3.0.0", "first_install_time": "2026-12-28 13:54:01", "last_update_time": "2026-12-28 13:56:02", "primary_cpu_abi": "x86_64", "signatures": ["signatures=PackageSignatures{417a085 versi |
| PASS | system installer confirmation UI was driven through the real Android package installer | install, done |
| PASS | the upgraded app runs the x86_64 test build on the emulator | x86_64 |
| WARN | signing certificate comparison | dumpsys did not expose comparable signature hex |
| PASS | package manager records the new build as an update (lastUpdateTime present and differs from firstInstallTime) | firstInstallTime=2026-12-28 13:54:01 lastUpdateTime=2026-12-28 13:56:02 |
| PASS | app data directory survived the upgrade (same uid/gid/inode, not recreated) | before='10167 10167 131740' after='10167 10167 131740' |
| PASS | pre-upgrade private app files (session/prefs) are still present after the upgrade | before=5 after=5 missing=[] |
| PASS | v1.0.0's persisted user cache (azin.cache.user.v1) survived the upgrade | prefs bytes=51606394 |
| PASS | V3.0.0 opens directly into the logged-in shell: the v1 session survived the upgrade (no OTP prompt) |  |
| PASS | V3 home screen does not offer an update to itself |  |
| PASS | V3 update sheet confirms the app is up to date (no update is offered again after upgrading) | شما از آخرین نسخه استفاده می‌کنید |
| PASS | V3 update sheet shows current version 3.0.0 (build 4) |  |
| PASS | V3 update sheet has no download button while up to date |  |

