# V3 Upgrade E2E — real in-app upgrade report (v1.0.0 build 2 → V3.0.0 build 4)

- Generated (UTC): 2026-12-28T13:56:52Z
- CI run: https://github.com/nevermore021/ettehad-proforma/actions/runs/52307344202
- Loopback API base compiled into both test APKs: `http://127.0.0.1:8080/wp-json/azin/v1` (reached from the emulator through `adb reverse tcp:8080 tcp:8080`)
- Public HTTPS source for the V3 APK parts: **cloudflared** (`https://alternatives-ver-older-blades.trycloudflare.com`, ephemeral, stopped at the end)
- Temporary GitHub prerelease tag: `e2e-upgrade-52307344202-1` (created only for the `github-release` transport; deleted in the script exit trap and workflow cleanup)
- v1 test APK: `v1.0.0-build2-x86_64-test.apk` — 1.0.0+2 — sha256 `0ef40fe836306c877bbf97617c2476452f876ee37366c60741514332d8501dfb`
- V3 test APK: `v3.0.0-build4-x86_64-test.apk` — 3.0.0+4 — sha256 `0d04ba852a325f7f3c8a09f695e92ea60289bb282f7f4992d1f83be694a92c6f`

## Shell / transport checks

| Status | Check | Detail |
|---|---|---|
| PASS | public HTTPS transport verified: cloudflared quick tunnel -> local WordPress uploads | API contract + all parts downloaded and SHA-256 reconstructed |
| PASS | real in-app upgrade driver completed (real signed v1.0.0 -> V3.0.0 APKs, real installer) | see ui-report.md |
| PASS | WordPress access log shows the v1.0.0 app (Dart HTTP UA) requesting /app/update with version_code=2 | requests=1 |
| PASS | WordPress access log shows the V3.0.0 app (Dart HTTP UA) requesting /app/update with version_code=4 | requests=1 |
| PASS | WordPress access log shows a successful OTP verify-code login from the app (200, Dart UA) | requests=1 |
| PASS | WordPress access log shows authenticated /auth/me requests from the app (Dart UA) | requests=2 |
| PASS | v1.0.0 updater downloaded every APK part from the HTTPS tunnel (user-agent AzinProformaUpdater/1.0) | part requests=1 expected=1 |

Shell checks: **PASS=7 FAIL=0**; UI driver exit code: **0**.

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

## Server-side request evidence (WordPress access log)

```text
transport=cloudflared
access_log_lines_match_wp_json=24
app_update_requests_version_code_2_dart_ua=1
app_update_requests_version_code_4_dart_ua=1
part_requests_with_v1_updater_user_agent=1
expected_parts=1
app_otp_verify_code_200_dart_ua=1
app_auth_me_200_dart_ua=2
```

## Artifacts in this evidence bundle

- `ui-results.json` — machine-readable device/UI checks and facts (versions, signatures, interruption, data-dir evidence)
- `screenshots/` — PNGs: v1 login, home update banner, v1 update sheet, interrupted download, installer dialogs, V3 logged-in home, V3 up-to-date sheet, failure diagnostics
- `ui/` — UiAutomator XML hierarchies of the key screens and every installer dialog
- `logs/` — `ui-driver.log`, `logcat.txt`, `logcat-azin.txt`, `wp-access.log`, `server-app-requests.log`, `cloudflared*.log`, `download-progress.log`, `cut-watcher.log`, `shell.log`
- `manifest/` — `update.json`, `prepare-meta.json`, `verify-result.json` (API contract for build 2/build 4 + public HTTPS download/SHA-256 verification)
- `apks/` — apksigner/aapt2 outputs and `SHA256SUMS.txt` for the two signed test APKs
- `device/` — package info before/after, SharedPreferences snapshots and app-private file listings (when `adb root` was available)

The signed test APKs themselves are uploaded as the separate `v3-upgrade-e2e-test-apks` artifact.

## Honest limitations

- The test uses x86_64-capable *test* release builds signed with the same release keystore; production release configuration remains arm64-v8a-only (the opt-in `azinTestAbis` property is unset in normal builds). The test APKs are compiled with the loopback API base; OTP and API calls go to the ephemeral local stack, never the live site.
- `litertlm_dart` publishes an Android arm64-only native archive and its build hook intentionally skips the `android_x86_64` code asset, so local LiteRT-LM inference is unavailable in the x86_64 test APK. This E2E never invokes local AI/OCR; it only exercises login, in-app update, download/install and shell/update UI.
- OTP delivery goes through the CI-only mu-plugin endpoint (`e2e-ci-only-key`), which exists only in the ephemeral WP container; it is not part of the plugin.
- The emulator runs `google_apis` (userdebug), so `adb root` normally allows reading the app-private data for before/after evidence and an on-device network cut. If `adb root` is unavailable, those file-level checks are reported as SKIP/WARN and session persistence is proven only via the V3 UI.
- The installer automation taps the real system package-installer dialogs. The "install unknown apps" app-op is pre-granted via `adb shell appops` (logged in the UI checks); Android still verifies the APK signature explicitly.
- v1.0.0 has no resume support (its updater deletes `.part` and restarts), so the interruption step documents that limitation rather than proving resume. Resume/Range is covered by unit/widget tests for V3, not by this manual v1 upgrade path.
- Interruption simulation is best-effort: if the download completes before the watcher cuts the network, that check is reported as SKIP and the run continues.
