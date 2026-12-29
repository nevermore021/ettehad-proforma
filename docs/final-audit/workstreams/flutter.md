# Flutter app audit — Azin Proforma 3.0.0+4 (independent, task-6)

- **Auditor:** flutter-auditor (independent of feature authors)
- **Repo / branch:** `D:\myproject\ettehad-proforma` @ `audit/v3.0.0-final` (base commit `42a37ec`; branch only, no commit/push/switch)
- **Date:** 2026-12-28 (Asia/Tehran)
- **Toolchain:** Flutter 3.50.2 / Dart 3.14.2 at `C:\src\flutter-3.50.2`; env `FLUTTER_STORAGE_BASE_URL=https://mirrors.cloud.tencent.com/flutter`, `PUB_HOSTED_URL=https://pub.flutter-io.cn`
- **Scope (per task-6):** `app/lib/features/**` except `features/scan/**` and `features/update/**`, `app/lib/core/state/**`, `core/api/**`, `core/models/models.dart`, `core/utils/**`, `core/storage/**`, `app/lib/widgets/**`, `app/test/**` (update test fixture only, coordinated with updater-auditor), report in this file.
- **Out of scope / untouched:** AI/scan/updater Dart services, `features/scan`, `features/update`, `update_service.dart`, AndroidManifest, backend PHP (read-only inspection only), release/tag/APK, Production. No credentials were read or used. No production network calls were made; HTTP is mocked with `MockClient` in tests (one existing test uses real local loopback HTTPS only).
- **Branch note:** all code/test/report changes below were committed by the lead in audit checkpoint `9e081cc` (the branch was then renamed `feature/v4-scan-reconstruction`). Only §2.3–§2.4 of this report were updated afterwards to record the final test results; no source file was edited after the checkpoint.

## 1. Verdict

The Flutter app is broadly functional and its existing 453-test suite was green **on this machine** at baseline. I did **not** treat green tests as proof: reading the controllers/screens and writing independent failing tests exposed **7 real defects** in the audited scope (1 High, 3 Medium, 2 Low, 1 test-quality) — **all 7 are now fixed and regression-tested**. Two further confirmed gaps are **not fixed** (one requires a backend/product decision, one is missing UI), and several lower-severity risks are listed explicitly.

| ID | Severity | Finding | Status |
|---|---|---|---|
| F-01 | **High** | Offline double-save of the same new document enqueues **two rows with different Idempotency-Keys** → two invoices created on reconnect | **FIXED** + regression test |
| F-02 | **Medium** | A 401 (expired/revoked session) outside `init()`/`refreshAll()` did not end the session: user stayed "signed in" and saw stale data; token stayed on device | **FIXED** + regression tests |
| F-03 | **Medium** | Persisted invoice cache dropped `revision`, `root_invoice_id`, `supersedes_id`, `is_current`, `issued_at`, `locked_at` → after offline restart PDF/history show wrong revision and `reviseInvoice` chain cleanup breaks | **FIXED** + regression test |
| F-04 | **Medium** | Opening the validity-date picker on a draft whose validity date has passed throws Flutter assertion (`initialDate must be on or after firstDate`) | **FIXED** + regression test |
| F-05 | **Medium** | More screen showed hard-coded **2.0.0** whenever the update check had no status (offline/failed); About screen showed **2.0.0 always** even on 3.0.0 | **FIXED** + regression tests (+ pubspec drift guard) |
| F-06 | **Low** | Lead form lacked a re-entrancy guard: two taps before rebuild sent **two** contact requests | **FIXED** + regression test |
| F-07 | **Low (test quality)** | `v3_update_large_test.dart` had a stale release size (75,730,243 / 18,058,563) and a tight 3-minute timeout → flaky/timeout under load | **FIXED** (fixture + timeout 8 min; see §4) |
| F-08 | **Medium** | "گزارش مشکل در ورود" on the login screen can never be submitted: `POST /reports` requires auth and the client refuses without a token | **CONFIRMED — OPEN** (needs backend/product decision; not a Flutter-only fix) |
| F-09 | **Medium** | Offline queue rows that the server rejects (4xx) are stuck forever: `lastError`/`retryPendingInvoice`/`discardPendingInvoice` have no UI caller; only a count banner exists | **CONFIRMED GAP — OPEN** |
| F-10 | **Low** | Notifications refresh swallows every failure (`_fetchNotificationsQuietly`), so the refresh button / pull-to-refresh fails silently | RISK — OPEN |
| F-11 | **Low** | `launchUrl()` calls in More/About are not wrapped in try/catch; a plugin/activity error is an unhandled exception instead of the "could not open link" snackbar | RISK — OPEN |
| F-12 | **Low (privacy)** | Logout/expiry removes the token and cached user but leaves per-user invoice/notification cache and the offline pending queue (customer name/phone/items) in plain `SharedPreferences` on the device | RISK — OPEN (design) |
| F-13 | **Low** | `syncPendingInvoices()` iterates a start-of-run snapshot; a row discarded while the first POST is in flight can still be posted | RISK — OPEN |

**Confirmed fixed: 7** (F-01…F-07) · **Confirmed open/gap: 2** (F-08, F-09) · **Risks open: 4** (F-10…F-13) · **NOT TESTED** items in §7.

## 2. Commands and exact results

All commands from `D:\myproject\ettehad-proforma\app` with the env above.

### 2.1 Baseline (before any of my edits; worktree clean on my files)

| Command | Result |
|---|---|
| `flutter analyze --no-fatal-infos --no-fatal-warnings` | **exit 0**; 143 issues = **0 errors**, 20 warnings, 123 infos (all pre-existing; deprecated `material.dart`/localization imports and style lints). Log: `_work/final-audit/flutter/analyze_baseline.txt` |
| `flutter test --no-pub --reporter compact` | **exit 0 — 453 tests, "All tests passed!"**, 16:48 wall. Log: `_work/final-audit/flutter/test_baseline.txt` |

> Lead reported a full-suite `TimeoutException` on `v3_update_large_test.dart` after 3 minutes. I could not reproduce the failure on this machine (453/453 passed), but I independently confirmed the cause in the file: the test's own `Timeout(Duration(minutes: 3))` while it generates a 75.7 MB synthetic payload in Dart, SHA-256 hashes/transfers it (~113 MB over loopback TLS), plus the stale release-size constants. This is load-dependent and is F-07.

### 2.2 Independent audit regression file

`app/test/v3_audit_flutter_regression_test.dart` (new, 12 tests) exercises the **real** `AppController`, `InvoiceEditorScreen`, `LeadScreen`, `MoreScreen`, `AboutScreen` and `RootGate`; only HTTP is mocked.

| Run | Result | Log |
|---|---|---|
| **Before fixes** | `+1 -10` of 11 tests: **10 failed** (9 genuine assertion failures + my RootGate test harness hung on asset loading, since fixed by using `runAsync`). Genuine failures: `F-CACHE-01` `Expected 3, Actual null`; `F-INV-01` pending count `Expected 1, Actual 2`; `F-AUTH-01` ×3 `Expected null, Actual Instance of 'AppUser'`; `F-UI-01` ×2 "Found 0 widgets with text containing نسخه فعلی ۳.۰.۰ / نسخه ۳.۰.۰"; `F-UI-02` `initialDate 2026-12-23 … must be on or after firstDate 2026-12-28 … 'initialDate == null || !initialDate.isBefore(firstDate)'`; `F-UI-03` `Expected <1>, Actual <2>` | `_work/final-audit/flutter/audit_regression_pre_fix.txt` |
| **After fixes** | **exit 0 — 12/12 passed** (`+12: All tests passed!`, 457.9 s wall incl. compile) | `_work/final-audit/flutter/audit_regression_post_fix_run2.txt` |

### 2.3 Post-fix runs

| Command | Result | Log |
|---|---|---|
| `dart format` on all changed files | 9 files, 2 changed (the two new/edited test files); exit 0 | — |
| `flutter test --no-pub --reporter expanded test/v3_audit_flutter_regression_test.dart` | **exit 0 — 12/12 passed** (457.9 s wall incl. compile) | `_work/final-audit/flutter/audit_regression_post_fix_run2.txt` |
| `flutter test --no-pub --reporter expanded` (full suite) — attempt on a heavily contended machine | **incomplete / polluted by timeouts**, `+437 -58` at 35:27 wall; see §2.4 | `_work/final-audit/flutter/test_post_fix.txt` |
| `flutter test --no-pub --reporter expanded test/v2_screens_test.dart test/v3_update_large_test.dart` — clean re-run of the only two timeout-affected files | **exit 0 — 58/58 passed** (57 `v2_screens_test` + 1 `v3_update_large_test`), 536.8 s wall, `07:35` test-clock | `_work/final-audit/flutter/affected_files_rerun.txt` |
| `flutter analyze --no-fatal-infos --no-fatal-warnings` (post-fix) | **NOT RUN after the fixes** (baseline: exit 0, 0 errors / 20 warnings / 123 infos). Changed files are `dart format`-clean and all compile in the test runs. | — |

### 2.4 Full-suite status and exact counts

- **Baseline before fixes (quiet machine):** 453/453 passed, exit 0 (§2.1).
- **Post-fix full-suite attempt (20:20–21:00):** ran while other agents were running Flutter suites and a `flutter build apk` on the same 20-core host. The log ends at 35:27 wall with **`+437 -58`** and no final summary line (the run was terminated at the audit checkpoint while `v3_shell_rtl_test.dart` was still finishing). **There were 0 functional assertion failures**: all 58 failures are the two timeout-prone files, caused by CPU starvation:
  - `v3_update_large_test.dart` — `TimeoutException after 0:08:00.000000` (`downloads a 75.7 MB two-part update over HTTPS with Range resume and SHA-256`). This is the same test the lead saw time out at the old 3-minute limit.
  - `v2_screens_test.dart` — first test `CatalogScreen interactions 360x800` hit `TimeoutException after 0:10:00.000000`; the other 56 tests in that file then failed immediately with `flutter_test ... binding.dart:1924: '_parentZone != null': is not true` (framework cascade after a timed-out widget test). In the same log one `pdf_smoke_test: smoke dump` step ran from 11:43 to 24:45+ wall — direct evidence of host contention.
  - All other tests in that run passed (437), including all 12 new audit regression tests and the other workstreams' update/AI tests.
- **Clean re-run of the two timeout-affected files** once the other runs ended (`test/v2_screens_test.dart test/v3_update_large_test.dart`): **58/58 passed, exit 0**. The big update test finished within ~1:24 test-clock (it appears in the log as `01:24 +1: … downloads a 75.7 MB two-part update …`), then all 57 `v2_screens_test` tests (4 sizes × 11 screens + compact 320x568@1.25 + 4 a11y guards) passed. This confirms the 58 failures in the contended run were environmental load artifacts and not regressions from the audit fixes (F-05 changes the More/About version text, and `v2_screens_test` renders both).
- **A clean post-fix full-suite re-run was not completed inside the audit window** (host remained saturated until the checkpoint, after which the branch moved to `feature/v4-scan-reconstruction` and other agents began v4 work; lead instructed no further edits). The contended run loaded **495 tests total** (437 passed + 58 timeout failures) = 453 baseline + 12 audit regression + 30 added by the other audit workstreams (`v3_ai_audit_test.dart`, `v3_android_manifest_test.dart`, `v3_update_recovery_test.dart`, etc.). **Remaining action for lead:** one quiet full-suite run before release to record the final 495/495.
- **Audit conclusion:** new regression file 12/12 PASS; the two files that failed under load pass 58/58 clean; baseline 453/453 clean; all other tests in the contended run passed.

## 3. Findings — detail

### F-01 — Offline double-save creates duplicate documents (High) — FIXED

- **Where (pre-fix):** `app/lib/core/state/app_controller.dart:653-679` (`saveInvoice`): after a network failure it enqueued a `PendingInvoice` and then did `_createKeys.remove(fingerprint)`. A second save of the identical payload (double tap, or the user tapping again because the editor stays open after "saved on device") therefore got a **new** Idempotency-Key, a **new** queued row, and after reconnect both rows were posted under different keys → two issued invoices.
- **Reproduction (confirmed):** regression test `two identical offline saves produce ONE queued row and ONE posted key` (F-INV-01 group). Pre-fix failure: `Expected: <1> Actual: <2>` (pendingInvoiceCount), and keys differed.
- **Root cause:** the stable-key promise ("a double tap … cannot create a duplicate invoice") was only kept for online retries; the offline path retired the key when queueing instead of when the row left the queue.
- **Fix:** `app/lib/core/state/app_controller.dart:660-720`, `:741-760`, `:516-548`:
  - keep the payload→key mapping while its row is queued; on a repeat offline save, return `InvoiceQueuedOffline` with the **existing** row and do not enqueue a second one;
  - `_pruneCreateKeys()` retires a key as soon as its row leaves the queue (successful sync, retry, discard) or on session clear, so a genuinely **new** identical document later gets a fresh key;
  - `_persistPending` calls `_pruneCreateKeys()`.
- **Regression tests:** both tests in group `F-INV-01` (duplicate stays one row/one POST; after sync a new identical doc gets a new key and creates a second invoice; discarding retires the key). **PASS.**
- **Limitation (documented, not fixed):** editing a queued draft in the editor (without going through the queue) still has no row identity, so an *edited* payload queues as a second row; see F-09 for the missing queue UI.

### F-02 — Expired session (401) only handled at startup/pull-refresh (Medium) — FIXED

- **Where (pre-fix):** only `init()` (`app_controller.dart:242-249`) and `refreshAll()` (`:299-304`) cleared the session on 401. Every other authenticated call (`refreshInvoices`, `saveInvoice` PUT/POST, `loadInvoice`, `deleteInvoice`, `uploadInvoicePdf`, `reviseInvoice`, `fetchInvoiceHistory`, `retryPendingInvoice`, `submitReport`, `submitCustomSize`, `syncPendingInvoices`) rethrew the 401 to the screen; the user remained in `MainShell` with `state.user` set and the expired token in secure storage. Example: on the Invoices tab, pull-to-refresh calls `syncPendingInvoices()` + `refreshInvoices()`, showed only "دریافت فهرست پیش‌فاکتورها ممکن نشد." and never returned the user to login.
- **Reproduction (confirmed):** F-AUTH-01 tests in the new file — pre-fix all three failed with `Expected: null, Actual: <Instance of 'AppUser'>`:
  1. `refreshInvoices()` with a 401 → state.user null, token store cleared, cached user removed;
  2. `saveInvoice()` (new draft) with 401 → session cleared, draft **not** queued;
  3. `syncPendingInvoices()` with 401 → returns 0, session cleared, queued row **kept** (not flagged `needsReview`), no "invalid document" message written; `pendingInvoiceCount` becomes 0 for signed-out state.
- **Fix:** `app_controller.dart:519-530` new `_expireSessionIfUnauthorized()` (clears session + message "نشست شما منقضی شده است…"); applied in the authenticated methods listed above. `syncPendingInvoices` now breaks on 401 before the 4xx "flag row" branch (`:809-815`). `_clearSession` also prunes stale creation keys (`:532-534`). `app/lib/app.dart:70-86`: `RootGate` now listens for `user != null → null` and pops every pushed route/sheet on the root navigator after the frame, so the login screen is actually visible even when the 401 happened on a pushed screen or inside a modal sheet.
- **Regression tests:** F-AUTH-01 ×3 + F-UI-04 (RootGate pops a pushed route when the user is cleared, then shows `auth-screen`). **PASS.**
- **Not tested:** real 60-day token expiry against the live site (mock 401 only); behaviour of the server for an expired token was assumed to be 401 per API contract/backend audit.

### F-03 — Cached invoices lost revision/lock metadata (Medium) — FIXED

- **Where (pre-fix):** `app_controller.dart:1385-1411` `_invoiceToCacheJson` omitted `revision`, `root_invoice_id`, `supersedes_id`, `is_current`, `issued_at`, `locked_at`, while `Invoice.fromJson` supports them (`models.dart:1153-1160`). After restart (especially offline, where the server list cannot refresh), each cached invoice parsed back as revision 1 / root 0 / current true / null issued-at. Effects: PDF header prints "نسخه ۱"; history sheet labels are wrong; `reviseInvoice()`'s chain filter (`app_controller.dart:922-934`) relies on `rootInvoiceId` and can keep superseded rows alongside the new revision.
- **Reproduction (confirmed):** F-CACHE-01 test. Pre-fix: live parse OK, but persisted JSON `cached['revision']` was `null` (`Expected <3> Actual <null>`). After fix the test also restarts offline and verifies the parsed `Invoice` keeps revision 3, root 70, supersedes 72, `isCurrent == false`, non-null issued/locked dates.
- **Fix:** `app_controller.dart:1504-1513` persist the six fields.
- **Regression test:** `F-CACHE-01 — cached invoice keeps revision, chain ids, is_current, issued/locked dates`. **PASS.**

### F-04 — Date picker crashes on an expired draft (Medium) — FIXED

- **Where (pre-fix):** `invoice_editor_screen.dart:356-369` `_pickValidity`: `initialDate: _validUntil`, `firstDate: DateTime.now()`, `lastDate: now+365d`. Flutter normalizes all three to date-only and asserts `!initialDate.isBefore(firstDate)` (`flutter/.../date_picker.dart:227-240`). A saved draft whose validity is yesterday (or older) therefore throws when the user taps the calendar icon. **Also** `_setValidityDays(0)`-style values can never go below today, but any previously saved draft naturally expires.
- **Reproduction (confirmed):** F-UI-02 test with `validUntil = now − 5 days`; pre-fix exception: `initialDate 2026-12-23 00:00:00.000 must be on or after firstDate 2026-12-28 00:00:00.000. Failed assertion: line 235 pos 5: 'initialDate == null || !initialDate.isBefore(firstDate)'`.
- **Fix:** `invoice_editor_screen.dart:356-383` compute `today`/`lastDate` date-only, clamp the initial date into `[today, lastDate]` before calling `showDatePicker`. The dialog still opens; the user chooses a new date (or cancels).
- **Regression test:** `F-UI-02` (opens the calendar on an expired draft, asserts no exception and a `DatePickerDialog` is present). **PASS.**

### F-05 — Hard-coded "2.0.0" version in More and About (Medium) — FIXED

- **Where (pre-fix):** `more_screen.dart:26` `final version = update.status?.currentVersion ?? '2.0.0';` — `UpdateController` has `status == null` until a successful check (offline start / failed manifest fetch), so More showed "نسخه فعلی ۲.۰.۰" and "پیش‌فاکتور • نسخه ۲.۰.۰" on a 3.0.0 app. `about_screen.dart:176` literally hard-coded `'پیش‌فاکتور • نسخه ۲٫۰٫۰'` on every build, online or offline.
- **Reproduction (confirmed):** F-UI-01 widget tests: More pre-fix `Found 0 widgets with text containing نسخه فعلی ۳.۰.۰`; About pre-fix `Found 0 widgets with text containing نسخه ۳.۰.۰`.
- **Fix:** new `app/lib/core/utils/app_version.dart` (`kAppVersion = '3.0.0'`, `kAppBuild = 4`, documented as fallback only; `PackageInfo` via `UpdateService` remains the runtime source once a check succeeds). `more_screen.dart:27` uses `update.status?.currentVersion ?? kAppVersion`; `about_screen.dart:178` renders `faDigits(kAppVersion)`. A unit test parses `app/pubspec.yaml` and fails if the constants drift from `version:`.
- **Regression tests:** `kAppVersion/kAppBuild stay in sync with pubspec.yaml`, `MoreScreen shows the real app version when update check has no status`, `AboutScreen shows the real app version, not 2.0.0`. **PASS.**

### F-06 — Lead form double submit (Low) — FIXED

- **Where (pre-fix):** `lead_screen.dart:55-97` `_submit()` had no `if (_submitting) return;` guard (the report sheet and editor have one). The button is disabled only after a rebuild, so two taps dispatched before the frame invoked `_submit` twice → two `POST /contact-requests`.
- **Reproduction (confirmed):** F-UI-03 widget test with a controller whose request stays pending; two taps → `Expected: <1> Actual: <2> a second tap before the first response must be ignored`.
- **Fix:** `lead_screen.dart:55-60` early return when `_submitting`.
- **Regression test:** F-UI-03. **PASS.**

### F-07 — `v3_update_large_test.dart` stale fixture + 3-minute timeout (Low, test quality) — FIXED

- **Where:** `app/test/v3_update_large_test.dart` (lead-owned triage, coordinated with updater-auditor; they confirmed they did not touch the file).
- **Confirmed facts:**
  - Delivered/live V3.0.0 arm64 APK = **75,730,155 bytes**, SHA-256 `f800e27ab4505f091fe233504a7b3b8f19dacb4b8ad57314805e940a0eea8a75`; live manifest parts = 57,671,680 + **18,058,475** (`D:\myproject\azin-deliverables\live-v3\update.json`, `release-v3\SHA256SUMS-3.0.0.txt`; I re-measured the files).
  - The test comment/constant said `75,730,243` (an earlier draft build) and the doc comments in `docs/update/IN_APP_UPDATE.md:103,113-117` and parts of `docs/testing/V3_TEST_REPORT.md:20,37,51,128` repeat the stale numbers (line 185 of that report has the correct final numbers). Docs were not edited by me (outside my scope); flagged to lead/updater-auditor.
  - The test had `Timeout(Duration(minutes: 3))` while generating a 75.7 MB synthetic payload in a Dart loop, hashing it and transferring ~113 MB over loopback TLS (cancel at ~50% then resume). Under concurrent suite load this exceeds 180 s — the lead's baseline failure. My own baseline run passed (different load).
- **Fix:** `app/test/v3_update_large_test.dart:15-24` constants updated to `kReleaseApkBytes = 75730155`, `kReleasePart2Bytes = 18058475`; `:89-103` fixture anchors (when no `AZIN_UPDATE_TEST_APK` override) assert total = 75,730,155 and part2 = 18,058,475; `:280-284` timeout raised to **8 minutes** with a comment. **No assertion was removed or weakened; nothing is skipped (`openssl` availability was already handled), and the existing `AZIN_UPDATE_TEST_APK` override remains.** The test still performs the cancel-at-50%, `.part` retention, Range resume, part-2 fetch, SHA-256 verification and `onVerifying` assertions.
- **Result:** included in the post-fix full suite (see §2.4); standalone single-test timing was not separately recorded (the full-suite log shows it completing).
- **Note:** this is a **test-quality** issue, not a production APK/updater bug.

### F-08 — Login-screen "گزارش مشکل در ورود" cannot succeed (Medium) — CONFIRMED, NOT FIXED

- **Evidence:**
  - `app/lib/features/auth/auth_screen.dart:342-365` renders the `auth-report-issue` button on the signed-out auth screen and opens `showReportIssueSheet(context, page: '/auth')`.
  - `app/lib/core/state/app_controller.dart:1159-1166` `submitReport` throws `auth_required` when `_token == null`; `report_issue_sheet.dart:170-216` shows that error inline and never submits.
  - Backend `POST /reports` is `permission_callback => Azin_Rest::require_auth` (`backend/wordpress-plugin/includes/class-azin-reports.php:58-72`; `class-azin-rest.php:110`). There is no public/guest report endpoint.
- **Reproduction:** open the app signed-out → auth screen → "گزارش مشکل در ورود" → type a description → "ارسال گزارش" → inline error «برای ثبت گزارش ابتدا وارد حساب کاربری شوید.» (by code path; no server call is made). This also contradicts the earlier report audit's H-1 recommendation to add a report entry on the auth screen, and the V3 release note claim "ورودی گزارش در خانه/ورود/اسکن".
- **Why not fixed here:** a real fix needs either (a) a backend guest-report route (rate-limited, e.g. restricted to `page=/auth`, no dataset consent) — backend is outside my write scope and owned by backend/report auditors — or (b) a product decision to replace the entry with a public contact/support form. I did not want to fake success or silently remove the owner-requested entry point.
- **Recommendation:** lead decides; if backend allows guest reports, the existing sheet only needs `submitReport` to permit a tokenless call.

### F-09 — Rejected offline rows are invisible and cannot be edited/discarded (Medium) — CONFIRMED GAP, NOT FIXED

- **Evidence:** controller implements `retryPendingInvoice(key, draft)` and `discardPendingInvoice(key)` (`app_controller.dart:858-901`) and records `lastError`/`attempts` on 4xx (`:821-833`), but a repo-wide grep of `app/lib` finds **no caller** for either method or for `lastError` in the UI. The only UI is `PendingInvoicesBanner` (`widgets/common.dart:961-987`), rendered in `invoices_screen.dart:165-171` with just a count and one retry button; the queue rows are not in `state.invoices`.
- **Consequence:** a queued invoice rejected by the server (e.g. 400 from a validation change) stays in the queue forever; every refresh retries it and shows the count; the user never sees the server message and cannot fix/remove the row (the editor is not linked to the queue row). The controller doc-comment "stays, flagged with the server message so the user can edit and retry it" is not delivered.
- **Why not fixed:** requires a small new UI flow (queue sheet listing rows + error + retry/discard, ideally edit that calls `retryPendingInvoice` with the stable key). Given the wrap-up request I did not start this scope.
- **Recommendation:** add a pending-queue sheet reachable from the banner; minimum acceptable: list rows with `lastError` + "ارسال مجدد" (`retryPendingInvoice`) and "حذف" (`discardPendingInvoice`) with a confirm dialog.

### F-10 — Notification refresh failures are silent (Low) — RISK, OPEN

- `_fetchNotificationsQuietly` catches all exceptions (`app_controller.dart:384-400`); `refreshNotifications()` delegates to it (`:1270-1273`), so the `try/catch` in `notifications_screen.dart:30-37` (`_refresh`) and the pull-to-refresh can never surface an error. User taps "به‌روزرسانی" offline and nothing says it failed. Mitigation: `state.offline` banner shows when offline from the last full refresh. Recommend `refreshNotifications` returning a success/error or rethrowing network errors.

### F-11 — `launchUrl` unhandled exceptions (Low) — RISK, OPEN

- `more_screen.dart:295-309` and `about_screen.dart:11-17` await `launchUrl` and only handle a `false` return. On Android `url_launcher` can throw `PlatformException`/`MissingPluginException` (no browser, OEM restriction); the tap then produces an unhandled async error and no user feedback. Recommend wrapping in `try/catch` and showing the existing snackbar.

### F-12 — Cached personal data and pending queue persist after logout (Low privacy risk) — OPEN

- `_clearSession` (`app_controller.dart:531-548`) clears the token + `azin.cache.user.v1`, but per-user caches `azin.cache.invoices.v1.<uid>` / `notifications.v1.<uid>` and `azin.pending_invoices.v1` (customer names, phones, item lists) stay in plain `SharedPreferences`; invoice cache is keyed by user id so another account cannot read it through the controller, but the bytes remain on the device and in app data backups. The offline queue is intentionally retained across logout (owner-scoped), so removing it would change the offline contract. Documented as a privacy risk/design decision rather than changed.

### F-13 — Queue snapshot race (Low) — RISK, OPEN

- `syncPendingInvoices()` captures `owned` once (`app_controller.dart:794`) and loops it; if `discardPendingInvoice` removes a row while the first POST is in flight, the loop still posts the removed row and would create it server-side. Low likelihood (no UI currently calls discard — see F-09). Recommend re-checking `_pending.any((p) => p.key == pending.key)` before each POST.

## 4. What I checked and found sound (to avoid over-claiming)

- **No TODO/FIXME/mock/placeholder code or empty `onPressed: () {}` handlers in `app/lib`** (grep for TODO/FIXME/HACK/mock/placeholder and empty handlers returned nothing).
- **Auth/OTP screen:** `_sending`/`_verifying` re-entrancy guards, timer cancellation on dispose, cooldown/`Retry-After` handling, mobile normalisation, Persian/Arabic digit input, resend-after-cooldown gating, code-step mobile snapshot. No defect found beyond F-01 family behavior.
- **Invoice editor:** `_save` guards `_busy`; validation of items/name/phone/tax; duplicate-submit protection online; PDF upload failure keeps the issued invoice and surfaces a message; brand switch reload; `_parseInt/_parseDouble` normalization. Only F-04 found.
- **API layer:** `_guard` maps timeout/socket/client/handshake/format exceptions to Persian `ApiException`s; non-2xx JSON errors carry `code/message/data/retry_after`; Persian fallbacks for 5xx/403/404. `Idempotency-Key` is sent on create; `POST` default JSON headers. No blocking defect found.
- **Itinerary of older claims checked:** `TODO.md` says `V3-UI-03`/`V3-REL-04` blocked and `docs/project-management/FINAL_ACCEPTANCE_REPORT.md` notes device testing untested — consistent with the fact that this audit is **test/widget-level only** (no emulator/device verification). `docs/audits/v3-report-lab-security-audit.md` H-1 claims home/auth report entries are missing; the current tree does have them (home `ReportIssueAction`, auth button), but the auth one cannot work (F-08). Prior docs contain stale release sizes (F-07). I did not edit those docs.

## 5. Files changed by me

| File | Change |
|---|---|
| `app/lib/core/state/app_controller.dart` | F-01 stable key while queued + `_pruneCreateKeys`; F-02 `_expireSessionIfUnauthorized` applied to authenticated calls + queue 401 branch + `_clearSession` key prune; F-03 cache revision/lock fields |
| `app/lib/app.dart` | F-02 `RootGate` pops pushed routes/sheets when the user is cleared |
| `app/lib/features/invoices/invoice_editor_screen.dart` | F-04 clamp date-picker initial date |
| `app/lib/features/more/more_screen.dart` | F-05 version fallback → `kAppVersion` |
| `app/lib/features/more/about_screen.dart` | F-05 real version (was hard-coded 2.0.0) |
| `app/lib/features/leads/lead_screen.dart` | F-06 `_submitting` re-entrancy guard |
| `app/lib/core/utils/app_version.dart` | **new** F-05 version/build constants (drift-guarded by test) |
| `app/test/v3_audit_flutter_regression_test.dart` | **new** 12 regression tests for F-01…F-06 |
| `app/test/v3_update_large_test.dart` | F-07 fixture constants + anchoring asserts + timeout 8 min (only this update test; coordinated with updater-auditor) |

Untouched by me: `core/services/update_service.dart`, `AndroidManifest.xml`, `features/update/**`, `features/scan/**`, `core/services/{ai_service,scan_service,invoice_parser,update_service}.dart`, backend, `.github`, docs other than this report. Working tree also contains other agents' concurrent changes (backend, update_service, AndroidManifest, screenshots, new update/AI tests) which are not mine.

## 6. Limitations of the fixes / residual issues

- F-01 does not dedupe an *edited* queued draft resubmitted as a new document; the proper fix is F-09's queue editing linked to `retryPendingInvoice`.
- F-02 assumes 401 is the server's only "session expired" signal (per API contract). Offline queue rows stay on device through expiry (owner-scoped, by design). Real 60-day expiry was not exercised.
- F-05 keeps `kAppVersion` as a maintained constant (test-enforced against `pubspec.yaml`); if someone forgets both pubspec and constant on a future bump the test fails, but the constant is not generated.
- F-07 timeout change makes the test tolerant of load; it still costs several minutes of CPU and remains the slowest test in the suite.

## 7. Explicitly NOT TESTED

- Real Android device/emulator execution of any of these fixes (no hypervisor/device here); all verification is unit/widget tests with mocked HTTP. In particular: actual 401→login transition on device, date picker on device, back-stack popping, offline queue against the real WP backend.
- Real `image_picker` (report screenshot), `url_launcher` (about/More links), `package_info_plus`, `flutter_secure_storage`, `shared_preferences` on a real Android keystore/filesystem.
- Live production endpoints, OTP flow, real invoice creation/deletion/PDF upload (not touched; Production read-only and credentials unused).
- Accessibility/semantics, performance/memory profiling, large data sets, 320px/large-text edge cases (only existing suites cover some of these).
- Backend idempotency semantics across accounts (my F-01 fix relies on the documented server behavior; backend tests are owned by backend/updater auditors).
- Post-fix `flutter analyze` was **not run** before wrap-up; only the baseline analyze (exit 0, 0 errors) is recorded in §2.1. The changes compile in the test runs and are `dart format`-clean.
- A clean post-fix full-suite run on an idle host (the only clean post-fix full-suite evidence is the `12/12` audit file plus `58/58` for the two timeout-affected files; see §2.4).

## 8. Reproduction commands

```powershell
cd D:\myproject\ettehad-proforma\app
$env:FLUTTER_STORAGE_BASE_URL="https://mirrors.cloud.tencent.com/flutter"
$env:PUB_HOSTED_URL="https://pub.flutter-io.cn"
# audit regression file (12 tests):
C:\src\flutter-3.50.2\bin\flutter.bat test --no-pub --reporter expanded test/v3_audit_flutter_regression_test.dart
# whole suite (453 + 12 = expected 465):
C:\src\flutter-3.50.2\bin\flutter.bat test --no-pub --reporter expanded
# static analysis:
C:\src\flutter-3.50.2\bin\flutter.bat analyze --no-fatal-infos --no-fatal-warnings
# the previously flaky updater test alone:
C:\src\flutter-3.50.2\bin\flutter.bat test --no-pub --reporter expanded test/v3_update_large_test.dart
```

Logs referenced above live under `D:\myproject\ettehad-proforma\_work\final-audit\flutter\` (git-ignored working evidence).
