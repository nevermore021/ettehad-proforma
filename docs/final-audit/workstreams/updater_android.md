# Updater, Android release artifacts, and manifest authenticity — independent audit

- Task: shared `task-9` (owner: `updater-auditor`)
- Repository: `D:\myproject\ettehad-proforma`, branch `audit/v3.0.0-final` (uncommitted working-tree fixes; no commit/push/switch)
- Date: 2026-12-28 (Asia/Tehran)
- Production and the published v3.0.0 release: **read-only**. No deployment, no tag/release/asset/site write, no manifest modification, no OTP/DB write.
- Raw evidence logs referenced below live in `docs/final-audit/workstreams/_*.log`; binary/artifact evidence is in `D:\myproject\azin-deliverables\_audit_tmp\` (outside the repo).

## 1. Executive summary

| Area | Result |
|---|---|
| Delivered APK / AAB hashes vs public v3.0.0 release and live site | **Match** (APK `f800e27a…8a75`, AAB `5c3dd72d…6739`, `update.json` `f118ac24…b556`) |
| APK identity / SDK / ABI | `ir.mohsenfathiai.azin_proforma`, 3.0.0 (versionCode 4), minSdk 30 / targetSdk 36, **arm64-v8a only** (10 native libs), multiple `PK`-magic/`Verifies` OK, 16 KB page alignment OK |
| Signature | APK v2-signed only (v1/v3 false), one signer, 2048-bit RSA; cert SHA-256 `ee5ae5a9…d33f4f6` — **same certificate as v1.0.0 release and both x86_64 E2E test APKs**; AAB JAR-signed, same cert; `jarsigner` + `keytool` OK |
| Permissions / hardening | `INTERNET`, `ACCESS_NETWORK_STATE`, `REQUEST_INSTALL_PACKAGES`, `READ_EXTERNAL_STORAGE` (max 32), `READ_MEDIA_IMAGES/VIDEO/AUDIO` + own dynamic-receiver permission. `allowBackup=false`, `usesCleartextTraffic=false`, `extractNativeLibs=false`, not debuggable, exported components only MainActivity + DUMP-guarded ProfileInstallReceiver. **VIDEO/AUDIO/EXTERNAL_STORAGE over-grant confirmed and fixed in source**; delivered APK remains affected until a new build. |
| TAG / commit / release linkage | Tag `v3.0.0` (annotated `6584518a…`) → commit `dd9616f`; Release run `52311429349` ran on `dd9616f`, success. Local HEAD `42a37ec` is only docs + lab changes after the tag. E2E run `52307344202` used `abeed84`; **no app/backend/updater code differs between `abeed84` and `dd9616f`** (only docs/evidence). |
| Updater product code | **3 confirmed bug classes fixed** (cancel ignored on final chunk; cancel+immediate-retry can overlap writes to the same `.part`; stale `readyPath` dead-end / stale artifact install), each with regression tests that fail on pre-fix code and pass after. |
| Release pipeline | **3 confirmed issues fixed**: `workflow_dispatch` tag input was ignored in favour of the branch name; existing GitHub assets were skipped by name without digest verification; no signer-certificate gate before publishing (build.gradle falls back to debug signing when `key.properties` is missing). |
| Open residual risk | **S-1 unsigned update manifest = HIGH (open)**. Details in §7. Do not downgrade: HTTPS + SHA-256 from the same unsigned manifest are not a cryptographic authenticity root; Android rejects unsigned/foreign-signed APKs, so impact is mainly force-update/DoS, spoofed changelog/version, and installation of another release-key-signed artifact — arbitrary code needs the release key. |
| Tests run by me | Flutter update files: **48 passed** + large fixture **1 passed** (6m16s with flutter-auditor's fix); PHP suite **385 PASS / 0 FAIL**; release-pipeline Node tests **28 passed**; real signature guard accepts delivered APK/AAB and rejects a wrong expected fingerprint. |
| Blocked / NOT TESTED | Merged-manifest proof after permission removal requires a new build/release; fresh emulator/arm64-device E2E, Play/AAB delivery, real (not mocked) GitHub asset reconciliation, and legacy-v1 resume are **not tested**. See §9. |

## 2. Delivered artifacts and hashes (independently recomputed)

`D:\myproject\azin-deliverables` (and matching copies in `release-v3\`):

| File | Bytes | SHA-256 (computed) |
|---|---:|---|
| `azin-proforma-3.0.0-arm64.apk` | 75,730,155 | `f800e27ab4505f091fe233504a7b3b8f19dacb4b8ad57314805e940a0eea8a75` |
| `azin-proforma-3.0.0-arm64.aab` | 60,041,255 | `5c3dd72d6b4d6e0560b35b3dde87d8075f58130d07ccd54746ed431929496739` |
| `SHA256SUMS-3.0.0.txt` | 192 | `b443c26414f86c617b5a04dddd9ae51fd5a4a856fc3a652c7744d3bb48af7425` |
| `update.json` (live site; same as GitHub release asset) | 9,974 | `f118ac2407aee6b9caf3f5146768373284b2f81cb5c57e636f9ad3416f5ab556` |
| `v3-upgrade-e2e-evidence-52307344202.zip` | 29,208,197 | `430100d1db1e83ff0bb206176a95504f445599636a3e2aa1a419cfbf845af5a9` |

Cross-checks:

- `SHA256SUMS-3.0.0.txt` content matches both computed hashes.
- Public GitHub release **v3.0.0** (release id `500986573`, tag v3.0.0, created 2026-12-28T14:06:39Z, published 14:24:14Z) asset `digest` fields from the API:
  - `azin-proforma-3.0.0-arm64.apk` size 75,730,155, `sha256:f800e27a…8a75`
  - `azin-proforma-3.0.0-arm64.aab` size 60,041,255, `sha256:5c3dd72d…6739`
  - `SHA256SUMS-3.0.0.txt` size 192, `sha256:b443c264…7425`
  - `update.json` size 9,974, `sha256:f118ac24…b556`
  - `v3-upgrade-e2e-evidence-52307344202.zip` size 29,208,197, `sha256:430100d1…5a9`
- Live `https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/update.json` was fetched and hashed to `f118ac24…b556`; the GitHub release `update.json` download has the same hash. (A local pre-publish snapshot `live-v3\update.json` is 9,973 bytes and differs in formatting only; all assertions use the live/GitHub file.)
- Live parts supplied in `live-v3\part1.bin` + `part2.bin` = 57,671,680 + 18,058,475 = **75,730,155 bytes**; concatenation SHA-256 = `f800e27a…8a75` = delivered APK byte-for-byte. Live HEAD requests to both part URLs return HTTP 200 with those exact Content-Lengths.
- v1.0.0 release APK (`D:\myproject\azin-deliverables\v1\azin-proforma-1.0.0-arm64.apk`, 75,336,195 bytes) SHA-256 = `d1348b43f1aff863039049755d8dfdf6fcd7bd4ca95a4cc71fe5b18e4e140d1b`, matching the public v1.0.0 GitHub release digest and `SHA256SUMS-1.0.0.txt` content shown in the v1.0.0 release tag.

## 3. APK verification (delivered `azin-proforma-3.0.0-arm64.apk`)

Tools: JDK Temurin 17.0.19, Android build-tools at `D:\android-tools\bt\android-16` (`apksigner` 0.9, `aapt2` 2.20-13193326, `zipalign`), bundletool 1.18.3 (jar SHA-256 `a099cfa1…8e29`, verified against GitHub release digest).

### 3.1 Identity, SDK, ABIs, native libraries

- `aapt2 dump badging`: `package: name='ir.mohsenfathiai.azin_proforma' versionCode='4' versionName='3.0.0'`, `minSdkVersion:'30'`, `targetSdkVersion:'36'`, compileSdk 36. `versionName` matches the updater tag/`pubspec.yaml` (`version: 3.0.0+4`).
- Native libs — **only `lib/arm64-v8a/`** (10, all stored uncompressed by size = compressed size):
  `libapp.so` 12,321,752; `libLiteRtLm.so` 25,624,592; `libflutter.so` 11,346,352; `libtesseract.so` 4,968,192; `libleptonica.so` 2,878,240; `libdartjni.so` 131,792; `libjpeg.so` 251,888; `libpngx.so` 219,880; `libdatastore_shared_counter.so` 7,784; `libStreamProxy.so` 11,072. No x86/x86_64/armeabi-v7a directories.
- `zipalign -c -P 16 -v 4` → exit 0: every `.so` reported `(OK)` and `Verification successful` (16 KB page alignment satisfied).
- `extractNativeLibs=false` in the manifest; APK is 512 entries. No unexpected `assets` files: Flutter assets, fonts, Tesseract test images and static brand/model JSON are the expected items; no `secret`/`credential`/`.env`/`.jks`/token-named asset entries.

### 3.2 Signature / certificate

`apksigner verify --verbose --print-certs` (exit 0):

- `Verifies`; **v1 (JAR): false; v2: true; v3: false; v3.1: false; v4: false; SourceStamp: false**; 1 signer.
- DN: `CN=Azin Proforma, OU=Azin New Pipe Iran, O=Azin New Pipe Iran, L=Tehran, ST=Tehran, C=IR`
- Certificate SHA-256: `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6`
- SHA-1: `3d41ed2cf18519a88052ae3d6f6154c006108d9c`; RSA 2048-bit; public-key SHA-256 `f296eed9…5f92c`.
- `keytool` (AAB cert): serial `81de7604af86390e`, valid 2026-12-24 → 2054-05-11, SHA-256 identical.
- v1.0.0 APK signer certificate SHA-256 is **identical** (`ee5ae5a9…`), as are the two x86_64 E2E test APKs' recorded `apksigner` outputs in the evidence bundle. Android can therefore upgrade v1.0.0 → V3 in place; it also means the release key signs CI test builds (observation O-4).
- v2-only is valid for `minSdk 30`; no v3 proof-of-rotation/key-rotation capability is present. Observation O-1.

### 3.3 Permissions (compiled manifest, from `aapt2 dump permissions`)

| Permission | Delivered APK | Source | Assessment |
|---|---|---|---|
| `INTERNET`, `ACCESS_NETWORK_STATE` | yes | main manifest | Required |
| `REQUEST_INSTALL_PACKAGES` | yes | main manifest | Required for in-app update install flow |
| `READ_EXTERNAL_STORAGE` (maxSdk 32) | **yes** | `open_filex 4.7.0` library manifest lines 5–7 | **Unused; removed in source** (A-1) |
| `READ_MEDIA_IMAGES` | yes | `open_filex` lines 9 | Kept; image picking remains permitted |
| `READ_MEDIA_VIDEO` | **yes** | `open_filex` line 10 | **Unused; removed in source** (A-1) |
| `READ_MEDIA_AUDIO` | **yes** | `open_filex` line 11 | **Unused; removed in source** (A-1) |
| `…DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION` | yes | AndroidX/core merged | Library-internal signature permission |
| CAMERA, location, WRITE_EXTERNAL_STORAGE, MANAGE_EXTERNAL_STORAGE, READ_SMS, etc. | no | — | Correctly absent |

Trace: `app/pubspec.lock` resolves `open_filex 4.7.0`; its `android/src/main/AndroidManifest.xml` declares all four storage/media grants. `image_picker_android 0.8.13+26` and `android_file_picker 2.4.1` manifests declare no storage permissions; source grep of `image_picker_android`/`android_file_picker` found no `READ_EXTERNAL_STORAGE`/`READ_MEDIA_*` requests (camera flow uses external camera app; app manifest has no CAMERA). App calls `ImagePicker.pickImage`/`pickMultiImage` (report screenshot + scan) and `FilePicker.pickFile(type custom, pdf)`; both use Android's Photo Picker / Storage Access Framework. App calls `OpenFilex.open` only for:

- the verified APK under `getApplicationSupportDirectory()/updates` (`update_service.dart:65`), and
- the generated invoice PDF in the app's temporary/cache directory (`invoice_preview_screen.dart:219`).

`OpenFilePlugin.pathRequiresPermission()` (open_filex source lines 189–203) returns `false` for canonical paths under the app data dir or external files dir, so those calls never request these runtime permissions. No other `OpenFilex` call exists in `app/lib` (grep).

### 3.4 Manifest hardening / components

Compiled `AndroidManifest.xml` (`aapt2 dump xmltree`) shows:

- `android:usesCleartextTraffic="false"`, `android:allowBackup="false"`, `android:fullBackupContent="false"`, `android:extractNativeLibs="false"`; no `networkSecurityConfig` (therefore no domain cleartext allow-list), no `debuggable="true"`, no `testOnly="true"`.
- Exported components: only `MainActivity` (MAIN/LAUNCHER, expected) and `androidx.profileinstaller.ProfileInstallReceiver` (protected by `android.permission.DUMP`, AndroidX standard). All providers (`ImagePickerFileProvider`, `openfile.FileProvider`, `PrintFileProvider`, `ShareFileProvider`, `androidx.startup.InitializationProvider`) are `exported=false`; services and the SharePlus receiver are `exported=false`.
- `MainActivity` handles no custom deep links; only launcher intent-filter.
- Note (O-5): Dart's `HttpClient`/`package:http` sockets do not reliably honor Android's `usesCleartextTraffic` platform policy; the E2E test APKs used `http://127.0.0.1:8080` and the access log recorded real API requests despite this flag. The default production API base is HTTPS (`https://mohsenfathiai.ir/wp-json/azin/v1`), and the updater enforces HTTPS on manifest-provided URLs in Dart code. Do not rely on the manifest flag alone as the updater's HTTPS control.

### 3.5 R8/minification

`app/android/app/build.gradle.kts:88-89` sets `isMinifyEnabled = false` and `isShrinkResources = false` for release; no R8 rule files. Release build signing config is the `release` keystore when `app/android/key.properties` exists, otherwise **debug** (see R-3). The delivered APK's v2 signer is the production certificate, confirming it was built with the release keystore. (No artifact-level R8 proof is meaningful when disabled; verified from build configuration, not from bytecode.)

## 4. AAB verification

- `bundletool 1.18.3 validate --bundle=…` exit 0; `dump manifest` shows the same package, versionCode 4, versionName 3.0.0, minSdk 30, targetSdk 36, compileSdk 36, and the same permission set and application flags (`allowBackup=false`, `usesCleartextTraffic=false`, `extractNativeLibs=false`, no debuggable/testOnly).
- Only module `base` (no feature modules/asset packs); `BundleConfig.pb` present; optimizations `uncompressNativeLibraries.enabled=true` (PAGE_ALIGNMENT_16K) and `storeArchive.enabled=true`.
- 527 entries: `base/manifest/AndroidManifest.xml` 14,679; `base/dex/classes.dex` 7,632,152 + `classes2.dex` 6,986,868; `base/resources.pb` 385,750; `base/assets/flutter_assets/**`; `base/lib/arm64-v8a/` (same 10 libraries with identical sizes as APK); `BUNDLE-METADATA` native debug symbols (e.g. `libLiteRtLm.so.sym`); `META-INF/AZIN-PRO.RSA/.SF/MANIFEST.MF`.
- `jarsigner -verify` exit 0 (“jar verified”), SHA256withRSA 2048-bit; `keytool -printcert -jarfile` SHA-256 equals `ee5ae5a9…f4f6` (same as APK).
- In-app updater consumes the **APK**, not this AAB. Play/Play Console delivery and AAB-generated splits were not tested.

## 5. Release / commit / E2E linkage

- Local tag `v3.0.0` is annotated object `6584518a7b2a1b69961ea6fd68a4128db1f422bb`, peeling to commit **`dd9616fd0e8f26c99a116a2c88ef7cab96a2bd46`** (`docs(v3): record real upgrade E2E…`).
- GitHub Actions run **`52311429349`** (“Release”, event `push`, head branch `v3.0.0`, head SHA `dd9616f…`, conclusion `success`, created 2026-12-28T14:06:43Z). Release id `500986573` was created at 14:06:39Z; its published timestamp 14:24:14Z is consistent with a tag-push release whose assets finished uploading at ~14:24Z. `release.target_commitish` reports `main`, but the tag and the Release run both pin `dd9616f`, and the asset SHA-256 values equal those built/uploaded by that run.
- Release workflow log copy inspected at `D:\myproject\azin-deliverables\release-run-logs\`; log scan for secret-echo patterns found only shell template placeholders (`$ANDROID_KEYSTORE_PASSWORD`, etc.) and masked `***` env values — no secret values. No keystore/key.properties files are tracked or present in the repo; `app/android/.gitignore` excludes `key.properties`, `**/*.jks`, `**/*.keystore`.
- E2E run **`52307344202`** (“V3 Upgrade E2E”, `workflow_dispatch`, head SHA `abeed84…`, conclusion `success`, attempt 1, created 13:42:43Z). Artifacts: evidence `sha256:430100d1…5a9` (29,208,197 B) and test APKs `sha256:5f94b933…f37fa` (45,981,125 B). The local evidence zip hash equals the evidence artifact digest and the release asset digest.
- `git diff --name-only abeed84..dd9616f -- app backend/wordpress-plugin scripts .github` is **empty**; the only changes between the E2E commit and the release tag commit are docs/README/evidence files (22 files, docs-only). The updater/Android code exercised by E2E is therefore identical to the code built for v3.0.0.
- Local HEAD `42a37ec` is 2 commits after the tag; committed changes since the tag are docs + `class-azin-lab.php` + `backend/dist/azin-proforma-api.zip` only. All audit fixes described below are **uncommitted working-tree changes after the release**, so **v3.0.0 artifacts do not contain them**.
- E2E evidence inspected (extracted copy `D:\myproject\azin-deliverables\upgrade-e2e-success\evidence`):
  - `report.md` records shell checks 7 PASS / 0 FAIL and UI checks 24 PASS / 0 FAIL / 0 SKIP / 1 WARN; `ui-results.json` independently counted: PASS 24, WARN 1 (`dumpsys` did not expose comparable signature hex), `ok=true`, started 13:53:51Z, finished 13:56:52Z, transport `cloudflared`.
  - `apks/SHA256SUMS.txt`: v1 test APK `0ef40fe8…1dfb`, V3 test APK `0d04ba85…c6f`; their `apksigner` outputs (v1/v3) show the same production certificate `ee5ae5a9…`. `v1-badging.txt` = versionCode 2 / 1.0.0 / minSdk 30 / target 36; `v3-badging.txt` = versionCode 4 / 3.0.0 / minSdk 30 / target 36. (The signed test APK bytes themselves are in the separate test-apk artifact and were **not** re-hashed by me; only their recorded checksums/apksigner outputs inside the evidence bundle were inspected.)
  - `device/package-after.json`: versionCode 4, versionName 3.0.0, primary ABI x86_64, `first_install_time 13:54:01`, `last_update_time 13:56:02` (update in place); `package-before.json` corresponds to versionCode 2 / 1.0.0.
  - `manifest/update.json` + `manifest/verify-result.json`: local test manifest served build 4, size 52,034,816, sha256 `0d04ba85…`, one part on an ephemeral cloudflared HTTPS URL, `min_supported_build=2`, `mandatory=false`; old (build 2) response offers and new (build 4) response does not; the v1 legacy fields are present.
  - `logs/wp-access.log` (35 lines) contains app/update requests with `version_code=2` and `version_code=4`, 2 part requests (1 with `AzinProformaUpdater/1.0`), and `/auth/me` entries consistent with the recorded checks. My broad regex counts (5 lines containing `version_code=2`, 2 with `version_code=4`) include readiness/probe requests, so I rely on the recorded per-user-agent assertions rather than claiming a different count.
  - Evidence contains 14 screenshots and 13 log files; `logs/` and `ui/`/`device/` snapshots are present.
- Limitation: I did **not** independently re-run the emulator workflow; the E2E result above is inspection of the published evidence and its digests, not a fresh device run.

## 6. Live updater service checks (read-only, 2026-12-28 ~19:50–20:05 +03:30)

`GET https://mohsenfathiai.ir/wp-json/azin/v1/app/update?platform=android&version_code=<n>&abi=arm64-v8a`:

| version_code | update_available | update_type | latest.version / version_code | min_supported_build | download_enabled | size | parts | sha256 (prefix) |
|---:|---|---|---|---:|---|---:|---:|---|
| 1 | true | **mandatory** | 3.0.0 / 4 | 2 | true | 75,730,155 | 2 | `f800e27ab450…` |
| 2 | true | optional | 3.0.0 / 4 | 2 | true | 75,730,155 | 2 | `f800e27ab450…` |
| 3 | true | optional | 3.0.0 / 4 | 2 | true | 75,730,155 | 2 | `f800e27ab450…` |
| 4 | false | none | 3.0.0 / 4 | 2 | true | 75,730,155 | 2 | `f800e27ab450…` |
| 5 | false | none | 3.0.0 / 4 | 2 | true | 75,730,155 | 2 | `f800e27ab450…` |
| platform=ios | false | none | — | — | — | — | — | — |

- Live `update.json`: version 3.0.0, version_code/build_number 4, minimum_supported_version 1.0.0, min_supported_build 2, mandatory false, supported_platform android, download_enabled true, published_at 2026-12-28T14:14:19.847Z, size/apk_size 75,730,155, sha256 `f800e27a…8a75`, `apk_url`/`apk_download_url` empty, release_url v3.0.0; two HTTPS parts at `https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/releases/3.0.0/azin-proforma-3.0.0-arm64-f800e27ab4-part01.bin` (57,671,680) and `…part02.bin` (18,058,475); changelog contains release bullets.
- Both live part URLs answer HEAD 200 `application/octet-stream` with those exact lengths; `update.json` HEAD 200 length 9,974.
- Legacy v1 compatibility: the live response contains both v3 fields and v1 fields (`build_number`, `size`, `apk_url`, `apk_parts`, `mandatory`, `min_supported_build`, `changelog`, `published_at`, `release_url`). v1.0.0 source at tag `v1.0.0` reads those; E2E confirmed the v1 app updates to V3. Known v1-only limitations (no Range/resume; mandatory UI can be dismissed; no ZIP/signature precheck) are documented in `docs/update/IN_APP_UPDATE.md` and cannot be fixed server-side.
- Note: the v1 app had no resume, so the real E2E upgrade ran uninterrupted; V3 resume is covered by unit/widget/loopback tests, not by the emulator upgrade.

## 7. Findings

### Summary

| ID | Severity | Status | Title |
|---|---|---|---|
| U-1 | Medium | **Fixed** (uncommitted) | Cancel on the final chunk is ignored; installer opens after user cancelled |
| U-2 | Medium | **Fixed** (uncommitted) | Immediate retry after cancel can overlap two downloads writing the same `.part` |
| U-3 | Medium | **Fixed** (uncommitted) | `readyPath` never invalidated: missing file dead-end; old verified APK installable after newer build offered |
| A-1 | Medium (privacy) | **Fixed in source; delivered APK affected until rebuild** | `open_filex` injects READ_MEDIA_VIDEO/AUDIO + READ_EXTERNAL_STORAGE (maxSdk 32) not needed by the app |
| R-1 | Medium | **Fixed** (uncommitted) | `workflow_dispatch` tag input is ignored (branch name becomes release tag) |
| R-2 | Medium | **Fixed** (uncommitted) | `publish-release.mjs` skipped existing GitHub assets by name without verifying bytes → stale asset risk |
| R-3 | Medium | **Fixed in pipeline; gradle fallback remains** | No signer-certificate gate; release build silently falls back to debug signing if `key.properties` is absent |
| S-1 | **High (open)** | **Open — accepted risk decision required** | Update manifest is not cryptographically signed; SHA-256 comes from the same unsigned manifest |
| B-1 | Low/Medium | **Fixed concurrently by backend audit; verified here** | Backend accepted zero-size/mismatched parts and `not-android` platform substring; now closed |
| T-1 | Low (test quality) | **Fixed by flutter-auditor; verified here** | Large-update test had stale size constants and a 3-minute timeout that flakes on loaded hosts |
| D-1 | Low (docs) | **Open** | `docs/update/IN_APP_UPDATE.md` still quotes old size/part bytes and a false “real APK” claim |
| R-4 | Low (hygiene) | **Open** | Root `.release-manifest.json` is still the v1.0.0 manifest while v3.0.0 is live |
| O-1 | Info/Low | Open (recommendation) | APK is v2-signed only (no v3 proof-of-rotation); valid for minSdk 30 |
| O-2 | Low (latent) | Open | `check()` hardcodes `abi=arm64-v8a` even for x86_64 test builds; backend ignores `abi` today |
| O-3 | Low | Open (not tested) | HTTPS-only check applies to the initial manifest URL; HTTP redirects are followed by default |
| O-4 | Low (key governance) | Open (observation) | Production release key signs public x86_64 E2E test APKs |
| O-5 | Info | Open (design note) | `usesCleartextTraffic=false` does not reliably govern Dart sockets; updater enforces HTTPS in code |

### U-1 — Cancel during the final chunk still finalizes and opens the installer (Medium, fixed)

- **Location (pre-fix):** `app/lib/core/services/update_service.dart` original `downloadUpdate` lines ~268–300. Post-fix: cancellation epoch at `update_service.dart:75,129,143`, checks `:231,274`, and the missing post-loop check added at `:298`; controller cancel state at `:623`.
- **Reproduction (regression test `U-1 cancel during the final chunk keeps .part and never installs` in `app/test/v3_update_recovery_test.dart`):** download a body delivered as one chunk; call `service.cancel()` from `onProgress` when `received >= total`. Expected: `UpdateException` containing `لغو`, no final `.apk`, full `.part` kept. Pre-fix actual: `Future<File>` returned (see `_updater_recovery_before_fix.log`: `Expected: throws UpdateException ... Actual: <Future<File>>`), SHA verifies, `UpdateController._install()` opens Android installer after the user pressed cancel.
- **Root cause:** cancellation was checked at the start of each part and before each chunk write, but not after the stream ends. If cancel is triggered by the last chunk's progress callback, the loop exits normally and the method proceeds to size check, SHA verification, rename and install.
- **Fix:** per-run cancellation epoch (`_cancelEpoch` captured at start; `cancel()` increments it; `isCancelled()` is `_cancelEpoch != cancelEpoch`), plus a post-loop cancellation check before size/SHA handling. The complete `.part` remains, so the next attempt verifies it without re-downloading; no installer is opened.
- **Regression result:** fails on pre-fix code, passes after fix; the same test then verifies the complete `.part` is reused on the next call with exactly 1 HTTP request and correct bytes. Full updater suite passes (48 + large 1).

### U-2 — Cancel then immediate retry can start a second download writing the same `.part` (Medium, fixed)

- **Location (pre-fix):** `app/lib/core/services/update_service.dart` original `_cancelled` bool reset at every `downloadUpdate` start; `cancelDownload()` in the controller set `downloading:false` immediately. Post-fix: epoch `:75,129,143`; controller `_downloadInFlight` guard `:455,503-511`; extraction to `_performDownload` `:542`.
- **Reproduction (`U-2 retry after cancel waits for the cancelled attempt to finish`):** controlled HTTP client keeps request #1 open; cancel while it is pending; immediately call `downloadAndInstall()` again. Pre-fix actual: `requests == 2` before request #1 finished (second call starts a new `downloadUpdate` which resets the shared cancel flag, so the first run stops being cancelled and both can append to the same `.part`; final bytes/state can be corrupted or install launched twice). Expected/fixed: retry waits for the cancelled run to wind down; only then starts request #2; final file equals the APK, one installer open, error cleared.
- **Root cause:** single mutable `_cancelled` flag shared by all attempts, reset at the start of each attempt; UI immediately leaves the busy state on cancel, so a retry can overlap the old attempt.
- **Fix:** per-invocation cancellation epoch so an old cancellation cannot be cleared by a new run; controller serializes downloads behind the in-flight future (`_downloadInFlight`) and only proceeds with the retry if the pending attempt ended with an error. If the pending attempt succeeded, the second tap is a no-op.
- **Residual limitation:** cancellation remains cooperative at chunk boundaries; it does not abort an HTTP request blocked on a stalled socket, and there is no explicit read timeout. A retry will wait for that in-flight attempt to settle. This is pre-existing behaviour, now not allowed to corrupt state; not runtime-tested under a stalled network.

### U-3 — Verified-ready state never invalidated (Medium, fixed)

- **Location:** `UpdateController.check` (`update_service.dart:460-480`), `downloadAndInstall` existence check (~`:518-532`), `_install` missing-file guard (`:601`). Pre-fix there was no `sameArtifact` logic and no file-existence check.
- **Reproduction A (`U-3 missing verified APK is downloaded again instead of dead-ending`):** download+verify+open installer; delete the verified `.apk` (e.g. OS/storage cleanup while the provider stays alive); tap the action again. Pre-fix: `_install` → `installApk` throws “file not found; download again”, but `readyPath` remains, so every retry repeats that error and never re-downloads (test actual: downloads 1, expected 2). Fixed: stale path is dropped and a fresh download completes (downloads 2, opens 2, error null, file restored).
- **Reproduction B (`U-3 stale ready file is cleared when the offered build changes`):** verified build 4 is ready but install returns permission-denied; then a manifest check offers a different build 5. Pre-fix: `check()` left `readyPath` at the old build 4 file and `downloadAndInstall()` installed build 4 instead of the offered build. Fixed: `sameArtifact` compares effective versionCode + size + SHA-256; `check()` clears `readyPath` unless the offered artifact is identical and an update is still offered; the next action downloads and installs the new build.
- **Root cause:** `UpdateUiState.readyPath` was treated as permanently valid for the lifetime of the controller, independent of file presence and of the currently offered manifest.
- **Fix:** existence check before reusing ready state; re-download when missing; invalidate on artifact change/no-update; `_install` also clears a missing ready path defensively. Same-artifact re-check keeps the file (no forced re-download).
- **Regression result:** both tests fail pre-fix (logs show `Expected <2> Actual <1>` for downloads and `Expected null Actual '…3.0.0+4.apk'` for readyPath) and pass post-fix.

### A-1 — Unnecessary storage/media permissions injected by `open_filex` (Medium privacy, source fixed; delivered APK still affected)

- **Location:** `app/android/app/src/main/AndroidManifest.xml:6-18` (manifest override `tools:node="remove"` at lines 16–18, explanation at 8–15), source dependency `D:\DevCache\pub\hosted\pub.flutter-io.cn\open_filex-4.7.0\android\src\main\AndroidManifest.xml:5-11`; `OpenFilePlugin.java:189-203`.
- **Evidence:** delivered APK and AAB both declare `READ_EXTERNAL_STORAGE` (max 32), `READ_MEDIA_IMAGES`, `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO`, while no app code requests audio/video or external-storage access (see §3.3). The only library declaring them is `open_filex 4.7.0`; its plugin requests permissions only when `pathRequiresPermission()` is true (file outside app data/external-files dirs), which is never the case for the two app call sites. Image and PDF picking use system components requiring no storage permission; `image_picker_android`/`android_file_picker` manifests/sources declare none. `READ_MEDIA_IMAGES` is kept deliberately.
- **Fix applied:** remove `READ_MEDIA_VIDEO`, `READ_MEDIA_AUDIO`, and `READ_EXTERNAL_STORAGE` at manifest-merge time with `tools:node="remove"`; add `xmlns:tools`; keep `READ_MEDIA_IMAGES`. Static guard test `app/test/v3_android_manifest_test.dart` (2 tests) asserts these removals, the required permissions, cleartext/backup=false, and no `debuggable`/`testOnly=true`.
- **Not proven yet / blocker:** the delivered APK/AAB still contain the extra grants; no new APK was built in this audit (no Android platform SDK/`android.jar` installed locally; only build-tools exist). The merged-manifest effect must be proven by a new build + `aapt2 dump permissions` on the resulting APK. This is a **new build/release action requiring approval**; source-level test passes.
- **Severity rationale:** no functional break expected; least-privilege/privacy and store-review exposure (broad media access) rather than exploitability.

### R-1 — Release tag input ignored on `workflow_dispatch` (Medium, fixed)

- **Location (pre-fix):** `.github/workflows/release.yml` old “Read version from pubspec” step: `TAG="${GITHUB_REF_NAME:-${{ github.event.inputs.tag }}}"`. On `workflow_dispatch`, `GITHUB_REF_NAME` is the branch (`main`), so the `${...:-...}` fallback never uses the supplied `tag` input. A manual release would create/update a release tagged `main` (and the `--target` default was `main`), while the site manifest would use the pubspec version.
- **Fix:** new `scripts/resolve_release_tag.sh` (called at `release.yml:56-62`) with tested inputs: dispatch uses `INPUT_TAG`; empty tag on dispatch means dry-run (`dry_run=true`) and never the branch name; tag push uses `GITHUB_REF_NAME`; publishing requires `TAG == "v$VERSION"` from `app/pubspec.yaml` (else exit 1); workflow passes `--target "$GITHUB_SHA"` to the publish script (`release.yml:132`) so a newly created tag/release points at the commit that was actually built. `tag` input description updated.
- **Tests:** `scripts/e2e/release_workflow_test.mjs` — **9 passed, 0 failed**, running the actual bash script with simulated event/input/ref envs (dispatch with tag, dispatch empty tag, dispatch dry_run true/unset, tag push, branch push refusal, mismatched tag refusal) plus static workflow/script wiring checks. `bash -n` exit 0; YAML parsed OK (PyYAML).
- **Residual:** not exercised in real GitHub Actions (no trigger/push/tag allowed); scenario simulation covers shell logic, not GitHub runner environment. `dry_run=true` with a non-matching tag is allowed (no publication occurs).

### R-2 — Existing GitHub release assets were skipped by name (Medium, fixed)

- **Location (pre-fix):** `scripts/publish-release.mjs` old lines ~430–446: `existing = new Set(release.assets.map(name)); if (existing.has(asset.name)) skip`. On a retry/re-publish, rebuilt APK/AAB/`SHA256SUMS`/`update.json` were uploaded to the site and manifest updated, but GitHub kept the old bytes with the same names — producing mismatched release assets versus the site manifest. Also old assets from previous builds were not checked.
- **Fix:** new `scripts/lib/github_release_assets.mjs`; `publish-release.mjs:24,447` now calls `reconcileGitHubReleaseAssets` for the expected assets. It lists all release assets, verifies each existing asset by size + SHA-256 (uses GitHub `digest`; for older assets without `digest`, downloads and hashes the bytes), skips only exact matches, deletes stale same-name assets and re-uploads (retry on 422/429/5xx), checks upload response digest/size, and re-lists the release afterwards requiring every expected asset to exist with the expected digest/size.
- **Tests:** `scripts/e2e/release_assets_test.mjs` — **9 passed, 0 failed**: match skip, stale replacement, legacy asset without digest (equal → skip; different → replace), missing upload, wrong upload digest rejection, upload-not-persisted detected by final verification, 422 retry, multi-asset verification. No real release was touched.
- **Residual:** script still writes site manifest before uploading GitHub assets; if GitHub upload fails after a site write, the site can be ahead of GitHub. The script now fails loudly and attempts retries, but the publish is not transactional. Recommend publishing GitHub assets before switching the live manifest or adding a rollback in a future change. Not tested against the live API (read-only mandate).

### R-3 — No production signer gate; debug-signing fallback in release builds (Medium, pipeline-fixed)

- **Location:** release build can silently use debug signing when `app/android/key.properties` is absent — `app/android/app/build.gradle.kts:81-90`; pre-fix `publish-release.mjs:88` only checked ZIP magic (`PK\x03\x04`); release workflow ensured the keystore secret was set but never verified the resulting certificate.
- **Fix:** new `scripts/verify_release_signature.mjs`:
  - pins production cert SHA-256 `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` (the same constant is in the job env at `release.yml:33`);
  - runs `apksigner verify --print-certs` on the APK and requires exit 0 + Signer #1 SHA-256 == expected; on the AAB it runs `jarsigner -verify` and `keytool -printcert -jarfile` and requires the same fingerprint; fails closed if a tool is missing or the cert differs;
  - `publish-release.mjs:97-105` invokes this guard for every publish path before any upload (including `--skip-site` GitHub-only runs);
  - new `release.yml:98-104` step runs the guard on the built APK/AAB before checksum/publish and before upload-artifact, including dry-runs.
- **Tests:** `scripts/e2e/release_signature_test.mjs` — **10 passed, 0 failed** (success APK / APK+AAB; debug/foreign APK; apksigner verify failure; apksigner missing; AAB cert mismatch; jarsigner failure; missing APK; parser constants). Running the real guard against the delivered v3 APK+AAB → exit 0 with both fingerprints; running with a deliberately wrong `EXPECTED_RELEASE_CERT_SHA256` → exit 1 with a certificate-mismatch refusal (`_release_signature_real.log`, `_release_signature_negative.log`).
- **Residual:** `build.gradle.kts` still falls back to debug signing if someone builds locally without `key.properties`; such an artifact can now never be published by this pipeline, but the fallback itself is unchanged (outside this task's edit scope / Android build config owned by others). Not exercised by a real debug-signed build or a real workflow run.

### S-1 — Unsigned manifest authenticity risk — **HIGH (OPEN)**

**What exists:** `GET /app/update` serves fields normalized from `wp-content/uploads/azin-proforma/update.json`. The APK's integrity check compares the downloaded bytes to `sha256` and `size` **read from that same unsigned JSON**; then Android's Package Manager checks that the APK is signed by a certificate compatible with the installed app. The app does not verify a signature on the manifest, does not pin the expected manifest key/endpoint, and does not pin the APK signer certificate in-app (it relies on Android's install-time signature check). The manifest file, GitHub release `update.json` asset, and SHA256SUMS are all unsigned.

**Threat model and realistic impact:**

| Attacker capability | Can do | Cannot do (mitigated) |
|---|---|---|
| Change `update.json` / API response (compromised WP admin/plugin, uploads write, WPCC key leak, hijack of the host) or break TLS/DNS/CA to the site | Raise `version_code`/`min_supported_build`, flip `mandatory`, inject changelog/URLs, set `sha256`/size to arbitrary values, point at any HTTPS URL; make app download arbitrary bytes/force installer; cause persistent “update available” DoS; feed misleading update notes; withhold fixes by never advancing manifest | Without the release key cannot produce an APK Android will install: unsigned/foreign-signed APKs are rejected by Package Manager; cannot downgrade (versionCode must be ≥ installed). SHA-256 check passes whatever the attacker writes, so it is **not** an authenticity control against this attacker. |
| Serve an APK already signed by the release key (e.g. CI-produced x86_64 test APK, any future release-key-signed build with higher/equal versionCode) | Alternate which legitimate release-key-signed artifact is installed (x86_64 test APK is not installable on arm64 production devices; on x86_64 emulators/test devices it is installable because versionCode 4 equals current and same cert; and E2E test build uses loopback API) | Cannot make arbitrary code for arm64 unless the release key is compromised. |
| Release signing key compromise | Full arbitrary code via APK; manifest signature would not help unless the signing key is rotated/revoked | Not observed; keystore not in repo/logs (secret checks performed). |

**Why High (and not silently Medium):** the trust anchor for update *policy and target selection* is the same host/unsigned file that supplies the artifact; compromise of WordPress/upload path or TLS terminates the update channel. SHA-256 from the same document only protects against accidental corruption and in-transit bit errors, not against a party who can alter the manifest. The concrete security boundary against malicious code is solely the Android release signature (plus versionCode monotonicity), and that boundary has not been tested by an on-device negative install in this audit. The blast radius includes forced update flows, app availability, trust in changelog/version text, and installation of any other release-key-signed artifact. The lead's direction is retained: **High, open; do not downgrade silently**.

**Recommended remediation (new work, not implemented here):**
1. Sign the manifest with a dedicated Ed25519 (or minisign) key; embed only the public key in the app; ship `update.json` + `update.json.sig` (or a signed envelope incl. key id, issued_at, version_code); verify signature before trusting `version_code`, `min_supported_build`, changelog or URLs. Prefer key separation from the Android APK signing key; define rotation.
2. Enforce anti-rollback/monotonic floor from a locally stored highest seen version/manifest timestamp (not merely manifest `version_code > installed`), and reject stale manifests below a floor.
3. Optionally pre-verify the downloaded APK signer certificate/package/versionCode against a pinned release cert digest before invoking the installer (defense in depth/better error messaging); Android still performs the authoritative install-time check.
4. Move to APK Signature Scheme v3 for key-rotation support; add v3 signing in the release configuration (currently v2 only).
5. Publish the manifest from a least-privilege, audited pipeline (GitHub release signed asset preferred) and consider serving it from immutable release storage; protect WP uploads/update endpoint from arbitrary writes; monitor manifest changes out-of-band.
6. Add on-device negative test: install v3, then attempt to install a foreign-signed/unsigned APK via the same flow and assert rejection; test replay of an older signed manifest and confirm no downgrade.

### B-1 — Backend manifest validation gaps (fixed by concurrent backend audit; verified here)

- During this audit, the backend workstream modified `backend/wordpress-plugin/includes/class-azin-update.php` and `scripts/php-unit/run.php` (not edited by me; uncommitted in the shared tree).
- Gaps in the baseline code: (a) a parts list with a zero/missing size could still leave `download_enabled=true` when a positive top-level `apk_size` was supplied; (b) when both declared total size and parts existed, their sum mismatch was not rejected (clients would download parts then fail the size check; wasted bandwidth/fail-closed after download); (c) `supported_platform` was matched by substring, so `not-android` would be offered to Android.
- Current code: `class-azin-update.php:183-199` clears invalid/mismatched parts and fails closed; `:266-269` tokenizes platform lists and requires an exact `android` token. New PHP tests (visible in `_php_unit_run.log`) include “update manifest rejects parts whose sum differs from the declared apk_size (download disabled)”, “rejects a zero-size part even when top-level apk_size is positive”, “keeps parts enabled when their sum equals declared apk_size”, “platform substring ‘not-android’ is not offered to Android”, “accepts an explicit platform list containing android”.
- Verification: full PHP suite **PASS: 385 FAIL: 0**, exit 0, including the update-manifest section and legacy v1 field tests. I reviewed the diff; this is credited to the backend-audit workstream.

### T-1 — Large-update fixture stale constants and tight timeout (Low test-quality, fixed by flutter-auditor; verified here)

- Baseline `app/test/v3_update_large_test.dart:17-18` used `kReleaseApkBytes = 75730243` and part2 `18058563`, but the delivered/published V3.0.0 APK is **75,730,155** bytes with part2 **18,058,475** (live-manifest parts confirmed). Its 3-minute timeout was observed to fail on loaded hosts (lead's full-suite baseline; the file also took ~4+ minutes in my initial baseline run for the four-file group). The test only reads the real release APK if `AZIN_UPDATE_TEST_APK` is set; otherwise it generates a synthetic 75 MB payload, so the old comment “real APK” was misleading.
- flutter-auditor fixed the fixture in the working tree (`v3_update_large_test.dart:21-22` constants 75,730,155 / 18,058,475, assertions `:91-101`, timeout 8 min at `:284`), leaving all other update tests untouched.
- My verification on the fixed file: `flutter test --no-pub test/v3_update_large_test.dart --reporter expanded` → **1 passed, 0 failed, exit 0, 6m16s** (`_updater_large_test_after_fix.log`, file SHA-256 at run time `28fa877bd86f28eaaab9e58324e83cb241bff3fcc9300dc0828202c731afa9c3`). This confirms both the stale-constant and timing findings, with a residual note that a 6m16s single test is heavy in CI (8-minute timeout now).
- **D-1 (open docs):** `docs/update/IN_APP_UPDATE.md:103,113-117` still claims 75,730,243 bytes / part2 18,058,563 and “real APK” for the old test run; not updated here (doc owned outside this task's write scope). Needs correction to 75,730,155 / 18,058,475 and accurate synthetic-vs-real description.

### R-4 / O-observed notes (open, low)

- **R-4:** repo root `.release-manifest.json` still describes v1.0.0 (version 1.0.0, build 2, old parts/hashes) while v3.0.0 is live; publish script only rewrites it in the CI runner and does not commit it. Low documentation/verification hygiene; recommend updating/removing or clearly marking it as stale.
- **O-1:** APK v2-only. For minSdk 30 this is accepted and installs normally. No v3/v3.1 key-rotation capability; recommend enabling v3 for future key rotation. No v1 JAR signature — also fine at this minSdk.
- **O-2:** `UpdateService.check()` sends `abi=arm64-v8a` unconditionally (`update_service.dart:99`) even in the x86_64 E2E test build; the backend ignores `abi` today (`class-azin-update.php` has no `abi` consumer), so no current failure. If ABI-routing is added server-side, report the device ABI instead. Latent Low.
- **O-3:** `UpdateInfo.isHttpsUrl` is enforced only on manifest-supplied URLs (`update_service.dart:162-166, 236-241`). `http.Request` follows redirects by default (package:http); a server response can redirect to an HTTP/off-host location. The final SHA-256 check still covers integrity, so this is not an authenticity bypass by itself, but the “HTTPS-only” claim is not enforced across redirects. Not tested; recommend explicit redirect policy or per-hop HTTPS validation. Low.
- **O-4:** The production release keystore signed the public x86_64 E2E test APKs (artifact `v3-upgrade-e2e-test-apks` in a public workflow run; both test APKs' cert = production cert). They are x86_64-only, built with loopback API base, versionCode 4/2, so not installable on production arm64 devices; but they demonstrate that release-key-signed artifacts beyond the store releases exist publicly. Ensure key custody/CI secret access is tight; consider artifact retention/cleanup. No key material was found in repo/logs during this audit.
- **O-5:** as in §3.4: Dart HTTP is not reliably constrained by `usesCleartextTraffic=false`; observed loopback HTTP traffic in E2E. The updater's code-level HTTPS guard is the effective control for update URLs; production API base is HTTPS. Not changed.

## 8. Tests and commands run (by me)

| Command | Result | Log / evidence |
|---|---|---|
| `flutter test --no-pub test/update_service_test.dart test/v3_update_test.dart test/v3_update_sheet_test.dart test/v3_update_recovery_test.dart test/v3_android_manifest_test.dart --reporter expanded` (Flutter 3.50.2, cwd `app`) | **48 passed, 0 failed**, exit 0 (03:19 on loaded host) | `docs/final-audit/workstreams/_updater_final_tests.log` |
| `flutter test --no-pub test/v3_update_large_test.dart --reporter expanded` (with flutter-auditor's fixture fix) | **1 passed, 0 failed**, exit 0, 06:16 | `_updater_large_test_after_fix.log` |
| Pre-fix regression run of `test/v3_update_recovery_test.dart` against `git show HEAD:` `update_service.dart` (temporarily restored, then fixed file restored; hash verified) | **4 failed** exactly as expected (U-1 cancel ignored, U-2 requests 2 vs 1, U-3 downloads 1 vs 2, U-3 readyPath not null); exit 1 | `_updater_recovery_before_fix.log` |
| `dart format --output=none --set-exit-if-changed` on the 3 changed Dart files | 0 changed, exit 0 | terminal |
| `dart analyze lib/core/services/update_service.dart test/v3_update_recovery_test.dart test/v3_android_manifest_test.dart` | exit 0; 1 pre-existing info (`prefer_initializing_formals` at `update_service.dart:59`); no warnings/errors in new code | terminal |
| `php.exe -d extension_dir=… -d extension=zip scripts/php-unit/run.php` (PHP 8.3) | **PASS: 385 FAIL: 0**, exit 0 (includes update-manifest contract + backend security regression tests) | `_php_unit_run.log` |
| `node --check` on publish-release, verify_release_signature, github_release_assets, 3 test scripts | all exit 0 | `_release_pipeline_tests.log` |
| `node scripts/e2e/release_assets_test.mjs` | **9 passed, 0 failed**, exit 0 | same |
| `node scripts/e2e/release_signature_test.mjs` | **10 passed, 0 failed**, exit 0 | same |
| `node scripts/e2e/release_workflow_test.mjs` | **9 passed, 0 failed**, exit 0 | same |
| `bash -n scripts/resolve_release_tag.sh`; PyYAML `safe_load(.github/workflows/release.yml)` | exit 0; YAML parses, job `release` | same |
| `APKSIGNER=… node scripts/verify_release_signature.mjs <delivered APK> <delivered AAB>` | exit 0; both certificates `ee5ae5a9…f4f6` | `_release_signature_real.log` |
| Same CLI with `EXPECTED_RELEASE_CERT_SHA256=000…` against delivered APK | exit 1, certificate-mismatch refusal (negative control) | `_release_signature_negative.log` |
| `apksigner verify --verbose --print-certs` APK; `apksigner verify` AAB (expected non-APK failure) + `jarsigner -verify` + `keytool -printcert -jarfile` AAB | APK exit 0 v2-only; AAB jarsigner/keytool exit 0 same cert | `D:\myproject\azin-deliverables\_audit_tmp\apksigner-verify.txt`, `apksigner-v1.txt`, `jarsigner-aab-verify.txt`, `keytool-aab-cert.txt` |
| `aapt2 dump badging/permissions/xmltree --file AndroidManifest.xml` APK | exit 0; values in §3 | `_audit_tmp\aapt2-*.txt` |
| `zipalign -c -P 16 -v 4` APK; `zipalign -c -v 4` APK | exit 0; `Verification successful`; 16K `.so` checks OK | `_audit_tmp\zipalign-16k.txt`, `zipalign-check.txt` |
| `bundletool-all-1.18.3.jar validate` + `dump manifest` + `dump config` on AAB (jar SHA-256 verified vs GitHub release digest) | exit 0; values in §4 | `_audit_tmp\aab-manifest.xml`, `aab-config.txt`, `aab-validate.txt`, `bundletool-version.txt` |
| Live `update.json` fetch + SHA-256; GitHub release assets API digests; E2E evidence zip hash vs artifact digest | matches; see §2, §5 | `_audit_tmp\site-update.json`, `gh-update.json`, `live-endpoint.json`; GitHub API read-only |
| Read-only endpoint matrix (version_code 1–5, ios), HEAD on live parts/update.json | results in §6 | terminal/`_audit_tmp\live-endpoint.json` |

Baseline note: before edits, the four updater test files passed (43 tests), confirming the recovery bugs were not covered by the existing suite. No tests were run by me against Production; only public read-only GET/HEAD requests and local tools.

## 9. NOT TESTED / blockers / explicit limitations

1. **Rebuilt APK with permission removals and merged-manifest proof** — NOT TESTED. Delivered APK/AAB still declare READ_MEDIA_VIDEO/AUDIO/READ_EXTERNAL_STORAGE. No Android platform SDK (`platforms;android-36` / `android.jar`) is installed locally (only build-tools), so no Gradle build/manifest merge was run; the change is source-only and requires a new build + `aapt2 dump permissions` verification + release approval.
2. **New release pipeline in real GitHub Actions** — NOT TESTED end-to-end. No push/tag/dispatch/publish was done by design. The tag script was executed directly under Git Bash with simulated inputs; YAML was parsed; publish-script GLM logic was tested with in-memory mocks. After merge, trigger a dry-run (`workflow_dispatch`, empty tag, and a tag matching pubspec) before any real publish.
3. **Real GitHub asset reconciliation** — NOT TESTED against the live API (read-only mandate). Unit mock tests cover match/skip/replacement/legacy-no-digest/retry/final verification.
4. **Fresh emulator upgrade / arm64 physical device / Play AAB install** — NOT re-run by me. Existing run 52307344202 evidence inspected only (hash/evidence artifacts). No physical-arm64 device install of delivered APK; no AAB/Play delivery test beyond bundletool validate.
5. **Negative device install** (foreign-signed, unsigned, downgraded APK; manifest tamper live) — NOT TESTED on a device. Android Package Manager enforcement is relied upon and documented; the app's ZIP-magic precheck was only tested as code, and the release-pipeline signer guard was tested on real delivered artifacts + hermetic negative cases. An on-device negative test is recommended as follow-up.
6. **Network/storage failure modes on device** — insufficient storage, network cut mid-download on a real device, installer cancel/error, app killed mid-download, and HTTP Range with real WordPress/CDN are NOT TESTED end-to-end. Covered by unit/loopback tests only (`v3_update_test.dart`, `v3_update_large_test.dart` synthetic/local TLS, and the existing update test file).
7. **Redirect handling** (O-3) and **stalled connection cancellation** are not tested. No explicit HTTP read timeout exists in the updater.
8. **`v3_update_large_test.dart` real-APK mode** (`AZIN_UPDATE_TEST_APK`) NOT RUN; only synthetic payload anchored to 75,730,155 bytes passed (6m16s). Full Flutter suite and other agents' tests were not run by me; only the updater-related files + manifest guard. flutter-auditor reported 453/453 full-suite baseline in a message (not independently verified here).
9. **Backend parts/size/platform fixes** were made by the backend-audit workstream; I reviewed the diff and ran the shared PHP suite (385 PASS). I did not edit `class-azin-update.php` or `scripts/php-unit/run.php`; no separate concurrency load tests were run.
10. **v1.0.0 updater weaknesses** (no resume, dismissible mandatory, no ZIP/signature precheck) remain by design of the old client; server-side cannot fix them. v1 E2E ran uninterrupted (`interrupt_download=false`), so resume was not proven on v1 (it does not exist there).
11. **No secrets found/printed**: keystore absent from repo/untracked files; CI logs inspected contain masked env only; no tokens/keys included in this report or evidence logs.

## 10. Working-tree changes (all uncommitted; branch `audit/v3.0.0-final`)

Owned/modified by this workstream:

- `app/lib/core/services/update_service.dart` — U-1/U-2/U-3 fixes; removed two pre-existing unused imports; extra braces for `if` at the download guard.
- `app/android/app/src/main/AndroidManifest.xml` — A-1: `xmlns:tools` + `tools:node="remove"` for READ_MEDIA_VIDEO/AUDIO/READ_EXTERNAL_STORAGE, explanatory comment; keeps READ_MEDIA_IMAGES; `allowBackup=false`/`usesCleartextTraffic=false` unchanged.
- `app/test/v3_update_recovery_test.dart` **(new)** — four regression tests for U-1/U-2/U-3 (two U-3 scenarios).
- `app/test/v3_android_manifest_test.dart` **(new)** — static permission/hardening guard (2 tests).
- `scripts/lib/github_release_assets.mjs` **(new)** — digest-verified GitHub release asset reconciliation (R-2).
- `scripts/verify_release_signature.mjs` **(new)** — APK/AAB production-certificate guard (R-3).
- `scripts/resolve_release_tag.sh` **(new)** — workflow tag resolution (R-1).
- `scripts/publish-release.mjs` — calls signature guard and asset reconciliation; usage note for `--target`.
- `.github/workflows/release.yml` — job env cert pin, tag script call, signature verification step, `--target "$GITHUB_SHA"`; input description updated.
- `scripts/e2e/release_assets_test.mjs`, `scripts/e2e/release_signature_test.mjs`, `scripts/e2e/release_workflow_test.mjs` **(new)** — 28 pipeline regression tests total.
- `docs/final-audit/workstreams/updater_android.md` (this report) + `_*.log` evidence files.

Not owned / not touched by me:

- `app/test/v3_update_large_test.dart` — modified by `flutter-auditor` (constants/timeout fix; verified above).
- `backend/wordpress-plugin/includes/class-azin-update.php`, `scripts/php-unit/run.php` — modified concurrently by the backend-audit workstream (B-1; reviewed and tested).
- `class-azin-ai.php`, general app/backend features, other agents' docs, `docs/update/IN_APP_UPDATE.md`, `.release-manifest.json` (left for lead/next-version work).

No commit, push, tag, release, deploy, production/site/DB write, or release-asset mutation was performed. Published v3.0.0 artifacts remain as-is and do **not** include these fixes; a new build/release with the changes is required to benefit from A-1/U-1/U-2/U-3 and the pipeline guards.

## 11. Recommended next steps (in order)

1. **Decide and implement signed-manifest authenticity (S-1, High).** Public-key manifest signing + pinned key in the app + anti-rollback; keep APK signature checks; add negative device tests.
2. **Build a new APK/AAB** from this branch after approval, with the manifest permission removals; verify on the artifact: `aapt2 dump permissions` no longer lists VIDEO/AUDIO/READ_EXTERNAL_STORAGE, signer cert still `ee5ae5a9…`, versionCode bumped; run `scripts/verify_release_signature.mjs` and `apksigner`/`aapt2`/`bundletool` again.
3. **Dry-run the fixed Release workflow** (`workflow_dispatch`, empty tag → dry-run; then matching tag + dry_run=true), then a real publish only on approval; confirm the GitHub asset digests now match the site manifest and the release tag resolves to the built commit.
4. Correct `docs/update/IN_APP_UPDATE.md` stale numbers (D-1) and `.release-manifest.json` (R-4); consider optimization of the 6-minute large test.
5. Consider design hardening: v3 APK signing (O-1), device ABI in `check()` (O-2), redirect validation (O-3), release-key test-artifact hygiene (O-4), and an on-device negative install test before the next release.

## 12. Evidence index

- `D:\myproject\azin-deliverables\_audit_tmp\apksigner-verify.txt`, `apksigner-v1.txt`, `apksigner-aab.txt`, `jarsigner-aab-verify.txt`, `keytool-aab-cert.txt`
- `D:\myproject\azin-deliverables\_audit_tmp\aapt2-badging.txt`, `aapt2-permissions.txt`, `aapt2-manifest-xmltree.txt`, `zipalign-check.txt`, `zipalign-16k.txt`
- `D:\myproject\azin-deliverables\_audit_tmp\aab-manifest.xml`, `aab-config.txt`, `aab-validate.txt`, `bundletool-version.txt`, `bundletool-all.jar`
- `D:\myproject\azin-deliverables\_audit_tmp\site-update.json`, `gh-update.json`, `live-endpoint.json`, `reconstructed.apk`
- `docs/final-audit/workstreams/_updater_final_tests.log`, `_updater_large_test_after_fix.log`, `_updater_recovery_before_fix.log`, `_updater_baseline_tests.log`
- `docs/final-audit/workstreams/_release_pipeline_tests.log`, `_release_signature_real.log`, `_release_signature_negative.log`, `_php_unit_run.log`
- E2E evidence: `docs/testing/evidence/v3-upgrade-e2e-20261228/` (repo, 10 PNGs + reports) and full extracted bundle `D:\myproject\azin-deliverables\upgrade-e2e-success\evidence\` (screenshots, device snapshots, logs, manifest/verify JSON, apksigner outputs).
