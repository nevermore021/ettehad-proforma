# V3 Report Center, OCR Lab, Privacy & Security Audit

**Date:** 2026-12-28 (Asia/Tehran) • **Auditor:** report-security-auditor (independent of the feature authors)
**Repo:** `D:\myproject\ettehad-proforma` • **Baseline:** `HEAD d311828` plus other agents' in-progress working-tree changes (see §9); the only production change made by this audit is the consent fix in `class-azin-reports.php` (H-4).
**Scope:** report center (`class-azin-reports.php`, report sheet), OCR lab (`class-azin-lab.php`), OCR/AI endpoints, auth/OTP/token + IDOR on report/lab/custom-size routes (ownership), privacy/consent, secrets, update server (`class-azin-update.php`) + its Dart client compatibility, docs (`SECURITY.md`, `API_CONTRACT.md`, prior `security-audit.md`, acceptance/test reports).
**Nature:** audit with one narrowly scoped privacy fix. **Only `class-azin-reports.php` (dataset-consent boolean validation, diff +20/−1) was changed; no other production file was touched, nothing was deployed, no live data was written, no credential was read or printed, and nothing was committed/pushed.** New files: this report, a standalone probe, and a standalone consent regression test (25 assertions).

---

## 1. Executive summary

**Findings: Critical 0 · High 6 (1 fixed during this audit: H-4) · Medium 10 · Low 6.** No cross-user data access, authentication bypass, SQL injection, CSRF or stored-XSS was found in the report/lab/update code that was reviewed and exercised. The backend's ownership checks, private-image storage, validation, and escaping are generally solid. The problems are mostly **acceptance gaps, privacy-consent integrity, and lab completeness**, not classic exploitable vulnerabilities.

| Gate | Verdict | Why (short) |
|---|---|---|
| **REP-1** — error reports from all app pages, admin sees image beside wrong OCR, history/status, access control | **NOT READY (PARTIAL)** | Report action is missing on the **scan**, home and auth screens (H-1); the app **never sends the wrong OCR output** or meaningful technical/device info (H-2); internal admin fields are returned to owners by the API (M-1). Backend submission/validation/triage/history/IDOR controls are implemented and PHP-unit + CI-E2E tested. |
| **LAB-1** — lab: uploads, ground truth, run models/versions, compare, metrics, review | **NOT READY (PARTIAL)** | The lab is a **manual measurement ledger on report imports**: no admin/user upload, no sample-image endpoint, no model execution, no automatic CER/WER computation, no aggregate comparison/version view, no ≥100-sample dataset wired (H-3). Ground-truth/split mechanics exist; split guard is valid but limited (M-5, M-6). |
| **LAB-2** — consented/resolved reports → lab, image + wrong OCR preserved | **PARTIAL** | Server gate (`consent_to_dataset` + `resolved`) and idempotent transfer are implemented and tested in CI E2E; consent parsing was tightened during this audit (H-4 fixed). The app never provides the wrong OCR output (H-2); lifecycle withdrawal/revalidation is still missing (M-4). |
| **LAB-3** — real connection app/backend/DB/panel + tests + docs | **NOT READY** | Code and admin UI exist; **production is not deployed** (H-5). Production `/health` reports plugin 1.2.0 / api_version 1 and the report/lab routes return `rest_no_route`; the live update manifest is still v1.0.0 build 2. CI runs are a Docker WordPress, not the live site. |
| **Auth / IDOR / SQLi / XSS / CSRF** | **PASS at code level** | Owner/admin checks on report, image, event, lab and custom-size endpoints; non-owner gets 404; admin endpoints require `manage_options`; prepared SQL + fixed column lists; output escaped; nonces on admin-post. OTP/token design is sound. Residual privacy/lifecycle issues below. |
| **Privacy / consent** | **NOT READY** | Non-boolean truthy values could be recorded as dataset consent — **fixed during this audit (H-4)**; internal admin notes still leak via API (M-1); OCR text telemetry is uploaded without being disclosed in the privacy section/docs (M-2); remote-AI upload is automatic (M-3); no consent withdrawal/revalidation (M-4). |
| **No fake AI claims / uncertainty flags** | **PARTIAL** | UI disclaimers and `needsReview` flags are real and tested; but a missing quantity silently becomes `1` and local-AI missing confidence becomes `0.78` (M-7). |
| **Update server** | **Logic PASS; trust anchor still open** | Strictly-newer version comparison, HTTPS-only URLs/parts, SHA-256 gating, mandatory/min-supported-build, and legacy v1 fields + v1 query params all verified. Manifest authenticity (prior F-01/F-03, High) is still unresolved (H-6); minor part/size validation gaps (L-1, L-2). |

**Bottom line for the lead:** do not close REP-1/LAB-1/LAB-2/LAB-3 or the privacy gate as fully verified. The backend work is real, but the app-side "all pages + wrong OCR output" half and the lab's upload/engine/comparison/dataset half are absent, and production does not run any of this V3 code. Minimum path to an honest closure: fix H-1/H-2 + M-1 (H-4 is already fixed here), add the missing lab capabilities or explicitly re-scope LAB-1, deploy to production (or state "CI-verified only") and rerun the live privacy/API checks against the deployed site.

---

## 2. High findings

### H-1 — Report entry point is missing on the scan screen, home screen and auth screen (REP-1 "from all pages" not met)

**Evidence**
- `app/lib/features/reports/report_issue_sheet.dart:25-67` — `ReportIssueAction` widget exists.
- Entry points are wired only in: `catalog_screen.dart:121`, `compare_screen.dart:130`, `invoices_screen.dart:152`, `invoice_editor_screen.dart:433`, `invoice_preview_screen.dart:478`, `lead_screen.dart:124`, `models_screen.dart:100`, `about_screen.dart:43`, `notifications_screen.dart:101`, `more_screen.dart:265-275` (menu tile).
- **No report action/reference** in `app/lib/features/scan/scan_processing_screen.dart` (AppBar at `:208-228` has only back/title; bottom bar at `:238-279` has Back/Open editor), `scan_sheet.dart` (only close icon at `:54`), `home_screen.dart` (header actions `:123-146` only notifications), or `auth_screen.dart`.
- Requirement: `docs/requirements/RECEIVED_DIRECTIVES.md:117` — "امکان گزارش خطا از تمام صفحات اپ".

**Flow / impact**
A user on the OCR result screen (the most likely place to notice a wrong extraction) has no way to report it. To file an OCR report they must navigate to Catalog/Editor/etc., which records the wrong `page` and loses the scan context. This is a direct failure of the main REP-1 acceptance sentence and makes real-user OCR feedback scarce and noisy.

**Recommended fix & tests**
- Add a report action to the scan result AppBar (and ideally the processing/error states), home header, scan sheet and auth screen; or add a single global app-bar action in the shell so no page is missed.
- On the scan screen pass `initialErrorType: 'ocr_wrong'` and the OCR payload (see H-2).
- Widget tests: assert the action/entry exists on ScanProcessingScreen, HomeScreen, ScanSheet and AuthScreen, and that tapping it opens the sheet. Existing `app/test/v2_report_center_test.dart` only covers More.

### H-2 — The app never sends the wrong OCR output (or useful technical/device data) with a report

**Evidence**
- `ReportIssueSheet` accepts `initialErrorType` and `ocrOutput` (`report_issue_sheet.dart:28-29,74,79`) and forwards `ocrOutput` to `AppController.submitReport` (`:176-192`). `AppController.submitReport` supports `technical` and `ocrOutput`, and sends `technical_json` / `ocr_output_json` (`app_controller.dart:1063-1129`).
- **No caller passes `ocrOutput` or a non-default `initialErrorType`.** All call sites pass only `page:` (see H-1 list); `more_screen.dart:270-274` passes only `page`/initial type default.
- The only technical data sent is `{'source':'app','page': <page>}` (`report_issue_sheet.dart:183-186`). `device_json` is accepted server-side (`class-azin-reports.php:373-378`) but never populated by the app; no app version/OS/engine/model/confidence is attached.
- Server support is complete: OCR output is validated/normalized (`class-azin-reports.php:267-302,380-385`), stored, and rendered **beside the original image** in the admin detail (`:1935-1964`; image streamed through nonce-protected admin-post `:1588-1604`). E2E only checks presence of the report/image, not OCR content (`scripts/e2e/api_panel_e2e.mjs:91-163`).

**Flow / impact**
Backend supports the owner requirement "نمایش خروجی اشتباه سیستم (به‌ویژه OCR) کنار تصویر اصلی", but in the real app flow `ocr_output_json` is always null. The admin sees the report + image with "خروجی OCR ثبت نشده است" (`class-azin-reports.php:1958-1962`). Reproducing the bug requires the user to manually paste OCR text, which the sheet does not even offer. LAB-2's "خروجی اشتباه OCR حفظ شود" is likewise not exercised from the app. Technical triage data is minimal.

**Recommended fix & tests**
- From `ScanProcessingScreen`, open the sheet with `ocrOutput: { 'raw_text': outcome.rawText, 'engine': ..., 'confidence': ..., 'items': [ ... bounded ... ], 'warnings': [...] }` (must stay under the server's 200,000-byte `MAX_OCR_BYTES`) and `initialErrorType: 'ocr_wrong'`. Prefer the raw OCR text + parsed items; avoid sending tokens/secrets.
- Add device/app metadata to `technical` (app version/build, Android API, device model, OCR engine/model, AI engine, image SHA) — never tokens/phone/emails.
- Test: widget/integration test asserts submitted `ocr_output_json` is non-null from the scan page; PHP test for `normalize_ocr_output` boundary (200KB) already partially covered; CI E2E should assert the admin detail HTML contains the OCR text on an OCR-focused report.

### H-3 — LAB-1 is largely unimplemented: no uploads, no engine execution, no automatic metrics/comparison, no wired dataset

**Evidence**
- Owner requirement (`docs/requirements/RECEIVED_DIRECTIVES.md:118`): single/batch image **and PDF upload** by admin/allowed users; ground truth; categories; run one sample on multiple OCR/AI models/versions; compare original/model output/correct answer; measure CER/WER, number/price/code/size/field accuracy; display errors, confidence, time, cost; manual correction and **reviewer approval**; independent train/validation/test without leakage; benchmark history and version comparison.
- Implemented lab surface is only: list samples, get sample, update ground-truth/split, add a **manually typed** benchmark run (`class-azin-lab.php:645-683` REST routes; `:540-569` `add_run`; admin UI `:842-1134`). There is **no upload endpoint/UI**, no PDF/image ingestion, no sample-image download endpoint, no model/engine invocation, no metric calculation from ground truth (metrics are free-form numbers keyed by admin, `:243-305`), no aggregate benchmark/version comparison view, and no model registry (`model_version` is a free-text sample field, `:171-179`; `engine_version` free text per run).
- The only sample-creation path is `create_from_report()` (`:439-486`), fed by the report consent gate. The class docblock and UI claim an "admin upload" path that does not exist (`:8-10`, `:892`: "یا بارگذاری مدیر"). That is an inaccurate claim.
- Schema blocks a naive fix: `lab_samples.report_id` is `NOT NULL DEFAULT 0` with `UNIQUE KEY report_id` (`class-azin-db.php:402-429`), so multiple samples with `report_id=0` (uploads) cannot exist; lab UI only shows an image link when `report_id > 0` (`class-azin-lab.php:993-995`).
- Dataset/benchmark assets exist only as research scripts/docs outside the plugin (`scripts/ocr-data/*`, `docs/ocr/*`, `TODO.md:105` T4.1a NOT_STARTED); nothing loads them into `lab_samples`/`lab_runs`. `TODO.md:108` itself records T4.2b as IN_PROGRESS ("موتورهای واقعی OCR هنوز به lab وصل نشده‌اند"); matrix rows LAB-1..3 are PARTIAL (`docs/project-management/REQUIREMENTS_MATRIX.md:106-108`).

**Impact**
LAB-1 cannot be accepted as delivered: an admin cannot upload a fresh sample, cannot run a model, cannot compute metrics, and cannot compare OCR/AI versions across the dataset. The existing pieces are a useful ledger for report triage, not an evaluation lab. LAB-3's "اتصال واقعی ... با تست عملی" is not met.

**Recommended fix & tests (scope decision required)**
- Either implement the missing LAB-1 pieces (admin-only multipart upload for images/PDF → private storage; nullable `report_id` with unique only for real reports; admin-only sample-image stream; an engine-runner hook/endpoint that invokes on-device or server scripts and writes computed metrics; GT-based CER/WER computation; aggregate benchmark/version comparison page; reviewer columns `reviewed_by/reviewed_at` + review history), **or** explicitly mark LAB-1 as partial/re-scoped in acceptance docs and remove the "admin upload" claim from code/UI.
- Tests: upload + authorization (non-admin 403), sample image privacy (owner/admin only; there is no owner for admin uploads), metric computation against a fixed GT fixture, split/leakage tests using near-duplicate documents, and version comparison response snapshot.

### H-4 — Consent gate accepted non-boolean truthy values as "opt-in" — FIXED in this audit

**Status: FIXED.** This is the only production change made by the audit: `backend/wordpress-plugin/includes/class-azin-reports.php:387-410` (+20/−1 lines in `validate_report_input()`). Original finding and verification follow.

**Evidence (before the fix)**
- `Azin_Reports::validate_report_input()` read `consent_to_dataset` and called `Azin_Util::to_bool()` (`class-azin-reports.php:387-391` in `d311828`); `Azin_Util::to_bool()` was a best-effort cast ending in `return (bool) $value;` (`class-azin-util.php:239-253`).
- Probe (ran before the fix): missing → consent 0; `false`/`"false"`/`"0"`/`0` → 0; `true`/`"1"`/`1` → 1; **`"maybe"` → 1; `["yes"]` → 1; `-1` → 1; `2` → 1**. Non-scalar (`array`) input was not rejected.
- The official app sends a real boolean (`app_controller.dart:1096`, multipart `'1'/'0'` at `:1109`), and consent defaults OFF (`report_issue_sheet.dart:89,358-382`; test `app/test/v2_report_center_test.dart:137-158`). Default-absent is 0.
- `transfer_gate()` only checks that the stored `consent_to_dataset` is non-empty plus `status === resolved` (`class-azin-reports.php:206-217`); `Azin_Lab::create_from_report()` re-checks the same gate (`class-azin-lab.php:444-447`). Admin update cannot set consent (not in `validate_admin_update`, `class-azin-reports.php:402-450`).

**Flow / impact (before the fix)**
A malformed third-party client, an old/buggy client, or a request with an object/array/arbitrary string recorded `consent_to_dataset=1` even though the user never gave an unambiguous opt-in. The official app was not affected and a user can only "consent" for their own report, so this was not cross-user privilege escalation; it was a failure of the privacy gate's integrity and of the "explicit opt-in only" claim (REP-1 / LAB-3), and it made the audit trail unreliable. This is why it was patched rather than left as a recommendation.

**Fix applied**
`validate_report_input()` now accepts only boolean `true/false`, integer `0/1`, explicit `null` (treated as not consented, preserving legacy behaviour) and the whitelisted string forms (`1/true/yes/on` and `0/false/no/off/''`, case-insensitive) validated with `filter_var(..., FILTER_VALIDATE_BOOLEAN, FILTER_NULL_ON_FAILURE)`. Anything else — `"maybe"`, `"yes please"`, `"2"`, `2`, `-1`, `1.5`, non-empty arrays/objects — returns `400 azin_invalid_input` with `field=consent_to_dataset`. The app's real boolean and `'1'`/`'0'` payloads and the existing PHP test (`consent_to_dataset => true`) are unchanged. `Azin_Util::to_bool()` was left intact for manifest/settings booleans (not part of this fix).

**Verification (after the fix)**
- `scripts/audits/v3_report_consent_regression_test.php`: **PASS 25 / FAIL 0** — missing→0; `true/1/'1'/'true'/'yes'/'on'`→1; `false/0/'0'/'false'/'no'/'off'/''/null`→0; `'maybe'`, `'yes please'`, `'2'`, `2`, `-1`, `1.5`, `array('yes')`, `array('consent'=>true)` → 400 with `field=consent_to_dataset`.
- Probe A after the fix: `"maybe"`, `["yes"]`, `-1`, `2` now print `WP_Error(azin_invalid_input, http=400)`; controls unchanged.
- Full PHP suite after the fix: **PASS 331 / FAIL 0** at the last run of this audit (the suite grew from the 198-test baseline as other agents added size-engine tests; see §8/§9; the consent change was present and all report/lab/update tests passed).

### H-5 — Production does not run the V3 report/lab/update code; "Live E2E ✅" is CI-Docker, not live

**Evidence (read-only, unauthenticated GETs on 2026-12-28, no credentials, no writes)**
- `GET https://mohsenfathiai.ir/wp-json/azin/v1/health` → `200 {"ok":true,"plugin_version":"1.2.0","api_version":1,...}` (V3 plugin is 2.0.0 / API 2; `config.php:15-23`, `azin-proforma-api.php:6`).
- `GET .../app/update?platform=android&version_code=4&abi=arm64-v8a` → `200`, `update_available=false`, latest **1.0.0 build 2**; no V3 `update_type`/`download_enabled` fields (old manifest, old plugin).
- `GET .../reports`, `.../admin/lab/samples`, `.../admin/reports/1/events` → **404 `rest_no_route`** (routes do not exist live).
- `docs/testing/V3_TEST_REPORT.md:25` records "Live E2E ... SUCCESS" but `:112-113` explicitly say live V3 backend deployment did not happen; the workflow (`.github/workflows/e2e-live.yml`) spins up WordPress+MySQL in Docker on the runner. `FINAL_ACCEPTANCE_REPORT.md:51` still marks "گزارش‌ها و آزمایشگاه ✅", inconsistent with the V3 report.

**Impact**
Any acceptance statement implying the report center/lab/update were verified on the real site is misleading. The real site still runs 1.2.0: users cannot submit reports, no lab exists, and v3 clients get no update (the old endpoint lacks the new manifest fields). This also means the privacy controls were verified only in a container, not on the live host's Apache/Nginx/upload storage configuration.

**Recommended fix**
Get explicit owner approval, deploy the V3 plugin + DB upgrade 2.3.0 + a V3 manifest to the site, then rerun the privacy E2E and live API/panel E2E against production (or a staging clone) and record the actual host's server/storage mode. Until then, label all REP/LAB/update results **"CI Docker WordPress only"**.

### H-6 — Update manifest integrity is still unauthenticated (pre-existing High F-01/F-03, not resolved by V3)

**Evidence**
- Prior independent audit: `docs/audits/security-audit.md:18-20,206-213,347-352` (F-01 High, F-03 Medium, update chain). The V3 work rewrote validation/versioning/client flow and added tests (`V3_TEST_REPORT.md:38`, `.github`), but did not add a manifest signature, host/pin allowlist, per-part hashes, size/part caps, freshness or persisted highest build.
- `Azin_Update::read_manifest()` just reads `wp-content/uploads/azin-proforma/update.json` (`class-azin-update.php:50-61`); `normalize_manifest()` (`:98-225`) validates shape/HTTPS/SHA/size only. The APK's SHA-256 comes from the **same unauthenticated manifest**; downloading URL and hash share one trust root.
- Android's release-signature continuity (same package, different key rejected) limits silent takeover of the installed app, and the client verifies SHA-256/size and ZIP magic (`app/lib/core/services/update_service.dart:142-166,288-320,322-356`); it does not verify package name/signer itself. A compromised site/manifest could force/DoS updates, replay an older genuine manifest, or point to a different-package APK that installs as a new app after user confirmation.

**Impact / recommendation**
V3's *server logic* is sound inside its trust model, but the acceptance claim "update integrity verified" must remain qualified by F-01/F-03. Recommended: signed manifest (Ed25519/PKCS#7, key outside CI/site), app-side verification + pinned release cert/package before install, per-part hashes, total/part size caps, allowed-host/path list, persisted highest seen build. Document this as an open High residual in V3 release notes/acceptance.

---

## 3. Medium findings

### M-1 — Internal admin-only fields are returned to report/custom-size owners by the API

**Evidence**
- `report_to_array()` always includes `admin_note`, `assignee_id`, `cause`, `corrective_action`, `fixed_in_version` (`class-azin-reports.php:681-715`, fields at `:695-698`); `rest_get()` returns the same detail array to the owner and admin (`:1281-1291`), and `rest_list()` returns those fields (minus technical/OCR) to owners too (`:1260-1262`). Probe B (ran): `detail.admin_note = "INTERNAL admin note"`, `detail.assignee_id = 3`, list also contains `admin_note`/`assignee_id`/cause/action.
- The admin UI calls `admin_note` "یادداشت مدیر (داخلی)" (`class-azin-reports.php:2033`) and the admin guide says history notes are internal; history events are correctly redacted for non-admins (`event_to_array(..., false)` `:587-599`; `events_for_api` `:665-670`; E2E `api_panel_e2e.mjs:147-149`; unit `run.php:1180-1202`, current run.php). The top-level fields were overlooked — the E2E only checks `history`, not `data.admin_note`.
- Same pattern in custom sizes: `custom_size_to_array()` returns `admin_note` and `reviewed_by` (`class-azin-custom-sizes.php:298-334`, fields `:321-324`) from `rest_get`/`rest_list` (`:350-394`); admin UI labels the field "یادداشت مدیر (داخلی)" (`:494`). The current app only creates custom sizes (`app_controller.dart:1159`) and its local model parses `reviewed_by`/`review_note` (`size_engine.dart:3536-3575`); it does not parse or display `admin_note`, so the exposure is to any owner using the API with their own token (a future app screen could surface the internal note).

**Impact**
Staff-only triage notes, admin user IDs, and (for custom sizes) the reviewing admin's ID are readable by the reporting customer / custom-size owner. It is not cross-user leakage, but violates the data-minimization/internal-label intent and could expose candid internal assessment, other customers' details quoted in notes, or staff identities.

**Recommended fix & tests**
- Make the serializer viewer-aware, or in `rest_get`/`rest_list` for non-admins `unset($data['admin_note'], $data['assignee_id'])` (custom sizes: `admin_note`, `reviewed_by`). Decide explicitly whether `cause`/`corrective_action`/`fixed_in_version`/`review_note` are intended for the owner and document it in the contract. Admin responses/tests must keep all fields.
- Add E2E/unit assertions on the owner response (not just history) that `admin_note`/`assignee_id` are absent, and that the admin response still has them.

### M-2 — OCR text telemetry is uploaded on every scan but is not disclosed in the privacy section/docs

**Evidence**
- `ScanProcessingScreen._logTelemetry()` sends `textExcerpt: outcome.rawText` after every scan (`scan_processing_screen.dart:139-159`); `AppController.logOcrJob()` truncates to 400 chars and POSTs it to `ocr/jobs` (`app_controller.dart:1205-1238`, text at `:1227-1230`). Server stores up to 600 chars in `wp_azin_ocr_jobs.text_excerpt`, visible to admins (`class-azin-ocr.php:17,120-136,147-162`; admin table `class-azin-admin.php:1220-1253`).
- In-app privacy section (`about_screen.dart:96-105`) does not mention OCR telemetry or text upload; the scan banner says "OCR کاملاً روی گوشی انجام می‌شود و تصویر به سرور ارسال نمی‌شود..." and refers only to online-AI image sending (`scan_processing_screen.dart:394-400`); `docs/SECURITY.md:25` likewise only discusses images and online AI. API contract documents the endpoint (`docs/API_CONTRACT.md:367-381`) but user-facing text does not.

**Impact**
Invoice text excerpts (customer names, product descriptions, amounts — potentially PII) leave the device on every scan, including scans where the user never opts into anything or never files a report. The current UI wording can reasonably lead users to believe only images are ever sent. Retention of `ocr_jobs` is unbounded (admin can delete one at a time; no cleanup/retention policy found).

**Recommended fix & tests**
- Disclose the telemetry in the privacy section, scan banner and `SECURITY.md`/USER_GUIDE; preferably make text excerpts opt-in or remove them by default (send only counts/timing/engine), or redact digits/names. Add a retention/delete policy for `ocr_jobs`.
- Test: widget test asserts the disclosure text; backend test if telemetry becomes opt-in.

### M-3 — Remote AI automatically uploads the prepared image + OCR text whenever the parser is unsure; no per-use opt-in

**Evidence**
- `ScanProcessingScreen` reads `config.models.remoteAi.enabled` and passes it to `ScanService` (`:69,87,97`); `ScanService._finish()` calls remote AI automatically when `result.needsAi` and `remoteAiEnabled` (`scan_service.dart:268-291`), sending each prepared AI image + full raw OCR text via `RemoteAiService.extract()` (`:370-405`; `ai_service.dart:83-97`). The server then forwards image/text to the configured upstream provider (`class-azin-ai.php:351-411`).
- Disclosure exists but is fragmented: processing banner (`scan_processing_screen.dart:397-400`), models screen (`models_screen.dart:295`), About (`about_screen.dart:90`), USER_GUIDE (`docs/USER_GUIDE.md:55`). The privacy section (`about_screen.dart:96-105`) does not state that images/text are uploaded to the site/third-party provider, and there is no user toggle/consent for online AI (only admin enables it; local AI auto-fallback is a setting).

**Impact**
Privacy-sensitive invoice images can leave the device without an explicit user action/consent. This is a policy/compliance gap rather than a code vulnerability; the in-app disclosures partially mitigate it, and online AI is off unless an admin configures it.

**Recommended fix & tests**
- Add an explicit user control ("اجازهٔ تحلیل ابری") or a clear one-time consent dialog before the first remote-AI request per document/session; make the privacy section state the upload and provider; keep local-only mode as the default-visible option. Test that declining prevents `/ai/extract` calls.

### M-4 — Dataset consent lifecycle: no withdrawal, no revalidation after transfer, no revocation

**Evidence**
- `consent_to_dataset` can only be set at report creation (`class-azin-reports.php:387-391,1202`); there is no user endpoint to change it and admin update whitelist excludes it (`:402-450`). Requirement in app wording: "می‌توانید ... لغو کنید" (that wording exists for leads, not dataset; the report sheet only says "without consent ... not entered").
- `transfer_gate()` is checked only when transferring; after a sample exists, changing report status (e.g. resolved → reviewing/rejected) is allowed and does not affect the lab sample (`admin_update_report` `:1388-1445`; `transfer_to_lab` `:1454-1481`; no hook). `lab_samples.consent_to_dataset` is written as 1 and never revalidated (`class-azin-lab.php:439-486`); no lab delete/unlink endpoint exists.
- Requirement `RECEIVED_DIRECTIVES.md:120` — reports/images must not enter the training dataset without permission; a revoked/rejected report should not remain eligible.

**Impact**
An owner who withdraws consent has no way to stop use; a report later un-resolved/rejected still has a lab sample marked consented. This weakens the "only opt-in resolved reports" guarantee after entry.

**Recommended fix & tests**
- Add owner `POST /reports/{id}/consent` (set 0/1 with audit event) and an admin revoke/unlink action; on report consent/status change, either quarantine/unassign the sample or mark it ineligible; dataset queries must require current report consent + resolved status (or a denormalized eligibility flag kept in sync). Document retention and deletion. Tests: withdraw consent → sample not usable for train; un-resolve → sample quarantined; audit events recorded.

### M-5 — Lab ground-truth/split integrity and reviewer accountability are weak

**Evidence**
- `validate_ground_truth_input()` validates each field independently (`class-azin-lab.php:122-196`); `update_sample_ground_truth()` only consults the split guard when `split` is present (`:496-530`). Probe C1/C2/C3 (ran): `split=train` accepted with no ground truth; `ground_truth_status=approved` accepted with no ground truth; clearing `ground_truth` while keeping `approved` is accepted (`ground_truth_json=null, status=approved`).
- No gating of `train`/`validation`/`test` on an approved (or even present) ground truth; no reset of `ground_truth_status` when `ground_truth_json` is edited or cleared; runs can be added to any sample regardless of GT (`add_run` `:540-569`).
- `lab_samples` has no `reviewed_by`/`reviewed_at` columns and no lab event history (`class-azin-db.php:402-429`); "reviewer approval" is a bare status string with no identity/time. Only runs carry `created_by`/`created_at`.

**Impact**
Training/validation/test rows can be unlabeled or only "pending", and an "approved" label can refer to an older or deleted ground truth. Benchmark/accuracy claims become untrustworthy; there is no audit trail for who approved what or when a split changed.

**Recommended fix & tests**
- Enforce cross-field invariants in `update_sample_ground_truth()` (against the existing row + effective update): reject non-`unassigned` splits unless GT is non-null and status is approved (or at least reviewed, per policy); reset `ground_truth_status` to `pending` whenever GT content changes/clears; optionally require approved GT before adding a run.
- Add reviewer columns or a `lab_events` table capturing GT/split/license changes, and show them in the admin UI. Tests: each invalid transition returns 409/400; valid approval→split→run flow passes.

### M-6 — Leakage guard only groups identical image bytes / report ID; near-duplicates and concurrency are not covered

**Evidence**
- `source_group` is `sha256(image)` or `report:<id>` when no image (`class-azin-lab.php:453-455`); `guard_split()` compares siblings only in that group (`:207-235`), called only on split update (`:506-518`). No DB constraint/index enforces "one split per source_group" (only a plain `KEY source_group`, `class-azin-db.php:424-428`); two concurrent admin updates can pass the check and commit different splits.
- Recompressed/rescaled screenshots, a second photo of the same invoice, PDF page renders, or different reports quoting the same document get different SHA-256 → different groups → may legitimately be split across train/test. Text/GT-level duplicates are not detected. `unassigned` siblings are ignored by the guard (allowed by design; probe C4-C6).
- A sample with an empty `source_group` would skip the guard entirely (`update_sample_ground_truth` only calls guard if `$group !== ''`); current creation paths always set a group, but future uploads could hit this (schema default is `''`).

**Impact**
The guard blocks the obvious byte-identical case (and is well unit-tested for that), but the no-leakage claim is stronger than the implementation. Same-document near-duplicates can leak across splits; a race can also violate it. This matters more once H-3's upload/real dataset exists.

**Recommended fix & tests**
- Document the limitation explicitly; add near-duplicate grouping (perceptual hash/crop-resistant hash, PDF text hash, or admin-selected document group); persist group→split assignment atomically (transaction + unique/indexed constraint, e.g. a `lab_groups` table) or lock during update; reject empty `source_group`; require explicit review of near-duplicates. Tests: near-duplicate images cannot be split apart; two concurrent split updates cannot diverge.

### M-7 — App-side AI uncertainty handling still invents quantity 1 and 78% confidence (server side partly improved by a concurrent uncommitted change)

**Evidence (baseline d311828)**
- Server prompt said "Never invent ... quantities" then "quantity must be a positive number (use 1 when unreadable)" (`class-azin-ai.php:59-62` baseline); `normalize_result()` mapped missing/invalid/<=0 quantity to `1` (`:135-138` baseline). App did the same: `final qty = math.max(1, toInt(map['quantity']) ?? 1);` (`invoice_parser.dart:1169` baseline); no `needsReview` was set just because quantity was absent/invalid.
- App local-AI confidence: `double.tryParse(...) ?? 0.78` (`invoice_parser.dart:1333-1335` baseline); if the local model omitted confidence, the UI showed 78% "اطمینان" (`scan_processing_screen.dart:502,584-592` baseline) as if measured.

**Concurrent working-tree update (not part of this audit; observed while finalising)**
- The uncommitted `class-azin-ai.php` (owned by another agent) now sets `$quantity_missing = ( null === $quantity || $quantity <= 0 )` and `needs_review = true` when quantity/unit/unit_price is missing (`class-azin-ai.php:143-163` current), and the prompt now says "Never invent prices, quantities, product codes..." (`:61` current). This addresses the **remote-AI server path**; I did not independently test this concurrent change. Remote-AI missing confidence is still returned as `0.0` (`:186-196` current), not as "unknown".

**Remaining app-side issue (current line refs)**
- `invoice_parser.dart:1176` (current) still has `final qty = math.max(1, toInt(map['quantity']) ?? 1);` and only honours `map['needs_review']`. The **local AI path bypasses `Azin_AI::normalize_result()`**, so a local model that omits/invalidates quantity yields 1 without a review flag unless another condition (unknown price, mismatch, etc.) already flags it.
- `double.tryParse(...) ?? 0.78` at `invoice_parser.dart:1343` (current) still invents 78% confidence when the local model omits confidence.
- AI `needs_review` is honoured and OCR quality warnings/flags are real (`invoice_parser.dart:1171-1251` baseline; `ocr_service.dart:357-375`; `scan_processing_screen.dart:711-764`) — those parts are good.

**Impact**
A local-AI result with a missing/unreadable quantity can be recorded as 1 and proceed without a review flag, producing a wrong line total; a local model with no confidence can present an invented 78% confidence. Remote AI improved concurrently (pending independent verification), but the app-side fallback still conflicts with "no fake AI claims" and "uncertain OCR outputs flagged for manual confirmation".

**Recommended fix & tests**
- Apply the same missing-quantity/unit/price review flags on-device (share one normalizer between server and `fromAiJson`) or have the local AI output conform to it; defaulting to 1 is acceptable only with `needsReview = true` and an explanatory note.
- Missing confidence → show "نامشخص" (or no percentage), not 0.78; only display model self-reported confidence with a label ("خودارزیابی مدل") and don't treat it as calibrated. Tests for missing/invalid quantity and missing confidence on both local and remote paths.

### M-8 — `API_CONTRACT.md` and acceptance docs are stale/misleading for V3 features

**Evidence**
- `docs/API_CONTRACT.md:104-120` still documents active password `POST /auth/register` (201, token) and `POST /auth/login`; code returns **410** (`class-azin-auth.php:160-178,988-1007`) and `SECURITY.md:10` says OTP only. `:74-100` documents the v1 update response/shape only (no `update_type`, `version_code`, `minimum_supported_version_code`, `release_notes`, `download_enabled`, `supported_platform`, `update_available` gating on download/HTTPS/SHA). The full report center and lab endpoints, payloads and admin-only rules are **not** in the contract; only a "Report status history" appendix exists (`:1164` in the current tree / `:993-1000` at baseline) — re-checked after the concurrent doc edits, still true.
- `FINAL_ACCEPTANCE_REPORT.md:51` marks "گزارش‌ها و آزمایشگاه ✅ کد/تست قبلی؛ E2E زنده V3 اجرا نشد" while V3's own report says live deployment is NOT done (`V3_TEST_REPORT.md:112`) and production is on 1.2.0 (H-5). `docs/SECURITY.md:25` omits OCR text telemetry and remote AI upload details (§M-2/M-3); `:29` still records the local secrets path (pre-existing F-14).
- `docs/project-management/REQUIREMENTS_MATRIX.md:105-108` already says PARTIAL for REP/LAB, but `FINAL_ACCEPTANCE_REPORT` contradicts it; `TODO.md:98-99` mark T3.4a/b COMPLETED and `:108` T4.2b IN_PROGRESS.

**Impact**
Reviewers/owners relying on these docs would over-trust password/login behavior, the update contract, and the report/lab readiness. This is an honesty/acceptance risk, not a runtime bug.

**Recommended fix**
Update `API_CONTRACT.md` for auth (OTP-only, 410 retired endpoints), update V3 fields and gating, report center endpoints/shapes/visibility, lab endpoints/limits, and privacy data flows; align FINAL_ACCEPTANCE_REPORT/TODO/matrix after the code fixes; remove the internal secrets path from docs if possible.

### M-9 — Custom sizes: ownership fix is real, but no rate limit and weak input typing; internal fields leak (see M-1)

**Evidence**
- Owner fix verified: `create_custom_size()` overwrites placeholder 0 with the authenticated user id (`class-azin-custom-sizes.php:180-196`; prior bug `user_id=0`), and a regression test exists (`run.php:1255-1263`, current run.php). Access checks are correct: non-admin list forces own `user_id` (`:350-383`), `rest_get` uses `can_view` and returns 404 (`:385-394`), admin update is `require_admin` + nonce handler (`:55-72,418-436`). E2E covers owner/other/admin and CI passed (`api_panel_e2e.mjs:217-248`).
- `rest_create` has **no rate limit** (`:336-348`), unlike reports (10/h) and AI (20/h); an authenticated customer (OTP account) can insert unlimited rows into `wp_azin_custom_sizes`.
- Input validation casts without scalar checks: `isset($params['original_input']) ? trim((string)$params['original_input']) : ''` etc. (`:91-116`); an array yields "Array" + a PHP warning (display suppressed). Length checks use byte `strlen` then `str_cut` in chars — mixed measurement (not a security issue).
- Admin note/reviewed_by exposure is covered in M-1; admin `admin_note` label is `:494`.

**Impact**
Storage spam / noisy admin queue from an authenticated user; malformed payloads silently stored; minor. No IDOR found after the fix.

**Recommended fix & tests**
- Add per-user rate limit (e.g. 20/hour) and reject non-scalar fields (400). Add tests for array input and rate-limit 429; add an E2E/unit test that owner response omits admin notes.

### M-10 — Security tests for report/lab REST handlers are not in the PHP unit suite; E2E is CI-only

**Evidence**
- The PHP harness bootstrap loads only pure classes (`scripts/php-unit/bootstrap.php:226-239`); it has no `Azin_Rest`, `Azin_Auth`, `Azin_Admin`, `Azin_OCR`, `Azin_AI` and no real WP user/capability layer. Report/lab tests are pure helpers, insert-payload spies and **source-string checks** (e.g. `'lab REST routes are admin-only'` only checks the file contains `require_admin`, `run.php:1323`; `'create_from_report calls the consent gate'` checks two substrings, `:1328`). Handler-level permission/IDOR behavior is exercised only by `scripts/e2e/api_panel_e2e.mjs` in Docker CI (and not against production).
- The suite prints `Warning: Undefined property: Azin_Test_WPDB::$insert_id` at `class-azin-custom-sizes.php:195` (test stub has no `insert_id`; the test still passes because it only spies on the insert call, `run.php:1255-1263`).

**Impact**
A regression in `rest_get`/`rest_image`/`rest_admin_update` permission callbacks or output redaction would not fail `scripts/php-unit/run.php`; only CI E2E (or a custom client) would catch it. The current audit relied on code review + CI script inspection for these.

**Recommended fix**
- Add a lightweight WP-integration test (or extend stubs with `current_user_can`/users/rest response) covering: owner vs other vs admin on report list/get/image/events/consent, lab routes non-admin 403, custom-size owner/admin; and assert owner responses omit internal fields. Fix the `insert_id` stub warning. Record that CI E2E is Docker-only (H-5).

---

## 4. Low findings / hardening

### L-1 — Update server accepts inconsistent or zero-size part lists when a top-level `apk_size` exists
**Evidence:** `class-azin-update.php:157-197` — `parts_sized` is only used when top-level `size <= 0`; `effective_size = $size > 0 ? $size : (...)`. Probe D6 (ran): parts 6000+6000 vs declared `apk_size=12345` → `download_enabled=true`, `update_available=true`, `size=12345`, sum=12000. Probe D7: parts 12345 + 0 → `download_enabled=true`. Probe D8: `supported_platform='not-android'` is offered to Android because matching is `strpos(..., 'android')` (`:258`). Probe D4: omitted `platform` → not offered (v1.0.0 and v3 clients always send `platform=android`; verified `git show v1.0.0:app/lib/core/services/update_service.dart`), so no legacy break.
**Impact:** The app's download code checks total size and SHA-256 and will reject/fail (`update_service.dart:182-300`), so this is an **availability/DoS-from-bad-manifest** issue and a validation gap, not code execution. (SHA-256 of the actual bytes still gates installation.) A zero-size part can also break resume offset logic (`:202-222`).
**Fix:** reject/drop the parts source unless all part sizes > 0 and their sum equals a declared size when both are present (or derive size only from parts and ignore a mismatching top-level size); match `supported_platform` as a token/exact `android` (or documented list).

### L-2 — Manifest metadata and admin endpoint schemes are loosely validated
- `release_url`, `version`, `release_notes`/`changelog` are not length-limited or scheme-checked in `normalize_manifest()` (`class-azin-update.php:117-155,203-224`); `release_url` is currently unused by the app (`update_sheet.dart` does not consume it), so risk is low. Limit lengths and require HTTPS for URLs.
- Admin settings accept `http://` for the remote-AI upstream and Telegram API base (`class-azin-admin.php:332-345,480-489`; `config.php:114-129`), which would send AI API keys/images or the bot token in plaintext if misconfigured. Enforce HTTPS (allow loopback only) or warn prominently.
- `Azin_AI` accepts any base64 bytes labelled as an allowed image MIME and forwards them upstream (`class-azin-ai.php:274-316`); no magic-byte check. Authenticated + 20/h/user, so low; validate magic bytes and cap dimensions.

### L-3 — Non-atomic limits/logging and a duplicate-transfer race
- Rate limits are read-then-write with transients (`Azin_Util::rate_limit_retry`/`rate_limit_hit`, `class-azin-util.php:296-323`); concurrent report/AI/OTP requests can overshoot the window slightly. Reports check before validation and hit only on accepted input (`class-azin-reports.php:1123-1145`) — sensible, but not atomic. Low.
- Report status update/DB event insert are not one transaction; `log_event` failure is ignored (`class-azin-reports.php:1421-1443,615-643`). A lab transfer racing on the `report_id` unique key can return 500 instead of the existing sample (`class-azin-lab.php:448-483`); `transfer_to_lab` lacks a retry-on-duplicate. Low.

### L-4 — Report/lab audit details
- `assignee_id` validation only checks the user exists (`class-azin-reports.php:1398-1402`), not that the user is an administrator (UI lists only admins). Display-only; validate capability or restrict to admin IDs.
- No "my reports/status" UI in the app; owner API supports `GET /reports` and history, but users cannot see resolution — only the snackbar says support will follow up. Low functional gap if the owner expects tracking.
- `Azin_Reports::private_reports_dir()` creates directories and can (re)write deny rules on read paths (`image_abs_path`/`stream_file` calls it, `:917-945,958-996`); harmless, but a `HEAD`/image GET can trigger filesystem writes. Low.

### L-5 — Privacy/ops details
- Lab access to a sample image is via the report's admin-image handler only when `report_id > 0` (`class-azin-lab.php:993-995`); a future admin-upload path needs its own admin-only stream and no owner route.
- The `.htaccess` fallback deny rules only protect Apache/LiteSpeed; Nginx needs the documented `location` block (`docs/NGINX_PRIVATE_UPLOADS.conf`); primary storage is outside the web root and E2E tests both servers (`scripts/e2e/report_privacy_e2e.sh:113-152`). Confirm the actual production server's fallback state before go-live (currently production isn't V3, H-5).
- `docs/SECURITY.md:29` still discloses a local secrets path; prior audit F-14. Remove docs paths where feasible.

### L-6 — Existing test-stub and doc hygiene
- PHP unit warning: `Undefined property: Azin_Test_WPDB::$insert_id` at `class-azin-custom-sizes.php:195` (stub issue only; see M-10). `Azin_Test_WPDB` also lacks `insert_id`, so `create_custom_size()` cannot be fully asserted headlessly.
- Local Flutter SDK is 3.47.7 / Dart 3.13.5 while `app/pubspec.yaml:7` requires `sdk: ^3.14.2`; the V3 report's Flutter 381/381 was not reproducible by this auditor locally (CI/another environment used 3.50.2). Mark Flutter results as **NOT RUN in this audit**.

---

## 5. Requirement-by-requirement verdict (owner requirements)

Source: `docs/requirements/RECEIVED_DIRECTIVES.md:115-120` (REP-1, LAB-1/2/3).

| Requirement bullet | Status | Evidence / finding |
|---|---|---|
| Report from **all** app pages | **FAIL** | H-1: no entry on scan/home/auth; 10 other screens wired. |
| Store user id, date, page, error type, description, technical info | **PARTIAL** | user/date server-stamped (`class-azin-reports.php:1180-1206`); page/type/desc/expected validated (`:312-394`); technical only `{source,page}` (H-2); `device_json` unused by app. |
| Optional user-selected image/file saved with report, view/download in admin | **PASS** | `validate_uploaded_image()` magic+MIME+size+pixels (`:458-496,1005-1049`); private storage outside web root + fallback deny rules (`:917-996`); owner/admin stream (`:1281-1312,1588-1604`); E2E/anonymity/IDOR checks (`report_privacy_e2e.sh`, CI matrix apache+nginx). |
| Admin sees wrong system output (OCR) beside original image | **BACKEND PASS / APP FAIL** | Admin detail side-by-side (`:1935-1964`); app never sends OCR output (H-2); no report action on scan page (H-1). |
| Admin panel: search/filter/categorize/assign/correct/close | **PASS** | `render_admin_section` filters/status/priority/assignee/cause/corrective/fixed/note (`:1735-2090`); validated updates (`:402-450,1388-1445`); admin-only (`require_admin`, capability, nonce). |
| Full history per user + handling status | **PASS (admin) / no owner UI** | Events table + admin detail history + user filter link (`:521-671,1916,2040-2069`); non-admin history redacted; owner has no status screen (L-4). |
| Cause / corrective action / fixed version | **PASS** | fields validated, shown, returned; resolved_at bookkeeping (`:1388-1445`). |
| Access control & private data protection | **MOSTLY PASS** | owner/admin only, 404 for others, private files, no SQLi/XSS/CSRF found; internal notes leak (M-1) and telemetry/remote-AI/lifecycle gaps (M-2..M-4); consent parsing fixed in this audit (H-4). |
| LAB-1 uploads (single/batch images + PDF), ground truth, categories, multi-model runs, compare original/model/answer, CER/WER etc., confidence/time/cost, correction+approval, independent splits, benchmark history/version compare | **PARTIAL (large gaps)** | Implemented: categories, GT JSON, sample/runs tables, per-sample run history, split guard, manual metrics, admin UI. Missing: uploads/sample images, engine execution, automatic metrics, aggregate comparison/versions, dataset, reviewer identity (H-3, M-5, M-6). |
| LAB-2 approved reports transferable with permission; preserve original + wrong OCR | **BACKEND PASS / END-TO-END PARTIAL** | `transfer_gate` + `create_from_report` gate/idempotent/unique report id (`class-azin-reports.php:206-217,1454-1481`; `class-azin-lab.php:439-486`); OCR copied to sample; app doesn't send OCR (H-2); consent parsing fixed (H-4); lifecycle (M-4). |
| LAB-3 real integration app/backend/DB/panel + practical test/docs/report; no unconsented data in training | **NOT READY** | No live deployment (H-5); no engines/dataset/real training; consent gate exists (H-4 fixed; M-4 open). |

---

## 6. Update server sanity check (no edits made)

**Tested via probe D (standalone script, real `Azin_Update::rest_update` with temp manifests) and by comparing the v1.0.0 updater source.**

| Check | Result |
|---|---|
| Missing/invalid manifest → no update, `update_type=none` | PASS (existing PHP tests; fail-closed). |
| Strictly newer `version_code` only; equal/older not offered | PASS — D2/D3; server `:260-261`; client `UpdateLogic.isNewer` `update_service.dart:35,43-47`. |
| Manifest `version_code`/`build_number` fallback | PASS for numeric values; non-numeric falls back to `build_number` (`:99-104`); negative clamped. |
| `platform=android` required; `supported_platform` matching | Mostly PASS; `strpos` substring accepts `not-android` (D8, L-1); missing platform returns none (D4; accepted because both v1/v3 send it). |
| HTTPS-only single URL and parts; any bad part drops all parts | PASS — D9, PHP tests; `:110-180`. |
| Invalid/missing SHA-256 disables download; missing size disables (unless parts all sized/top-level size) | PASS — D10; `:117-120,182-197`. |
| `download_enabled=false` honored; `download_enabled=true` cannot override failed safety checks | PASS (existing tests). |
| Mandatory + `min_supported_build` forcing | PASS — D11; equal/older not offered. |
| Legacy v1 fields and query params | **PASS** — server returns `version/build_number/published_at/changelog/mandatory/min_supported_build/size/sha256/apk_url/apk_parts/release_url` (`:201-224`); v1.0.0 client (git tag) sends `platform=android&version_code=<build>&abi=arm64-v8a` and reads exactly these fields; 75.7MB two-part test PASS (`V3_TEST_REPORT.md:38`; `run.php:849-870`). |
| Part sizes consistent with declared total / zero-size parts | **FAIL validation gap** — D6/D7, L-1; client fails closed on size/SHA (`update_service.dart:288-300,303-320`), so availability only. |
| Manifest authenticity/freshness/per-part hashes/size caps | **NOT IMPLEMENTED** — H-6 (prior F-01/F-03). |

**Conclusion:** V3 server update logic is a clear improvement and legacy-compatible; keep it. Do not describe the update chain as fully verified while F-01/F-03 remain open.

---

## 7. Positive controls verified (do not regress)

- **Auth/IDOR (code + CI E2E):** `Azin_Rest::require_auth`/`require_admin` (`class-azin-rest.php:110-138`), `Azin_Auth::authenticate` sets WP current user and compares hashed tokens with `hash_equals` (`class-azin-auth.php:256-323`); report owner/admin checks `can_view_report` (`class-azin-reports.php:192-197`) used in get/image; non-owner 404; list forced to own `user_id` for non-admins (`:1245-1248`); events/consent/lab/custom-size admin routes capability-gated. E2E: `api_panel_e2e.mjs:104-180` (IDOR, non-admin 403, lab list 403), `report_privacy_e2e.sh:154-173` (anonymous/other owner, bytes exact). No IDOR found.
- **Private images:** primary storage outside web root (`class-azin-reports.php:917-945`), traversal/realpath guard (`:958-996`), random 128-bit filename + extension from validated MIME (`:1161-1167`), `stream_file` sends no-store/noindex/nosniff and fixed MIME (`:1060-1086`); fallback files carry `.htaccess` deny + index (`class-azin-db.php:579-591`); E2E verifies direct URL, sibling URL, traversal and fallback canary on Apache+Nginx (CI).
- **Upload validation:** magic bytes + `getimagesizefromstring` + `finfo` + `is_uploaded_file` + 10MB + 40MP (`class-azin-reports.php:458-496,1005-1049`); JSON size caps (`:227-257,267-302`); array/scalar checks; unknown fields ignored (status/user_id/assignee are server-set; consent is the explicit exception, now strictly parsed; tests `run.php:1120-1140`, current run.php).
- **SQL/XSS/CSRF:** SQL uses `$wpdb->prepare` with fixed column names / whitelisted filter values (`class-azin-reports.php:803-880,654,730`; `class-azin-lab.php:610-634,586,601`; `class-azin-custom-sizes.php:204-222`); admin output is escaped (`esc_html`/`esc_attr`/`esc_textarea`, JSON in `<pre>` escaped) throughout reports/lab/custom sizes; admin-post handlers use `check_admin_referer` + capability; REST is bearer-token based (no cookie CSRF); code review found no obvious SQLi/XSS/CSRF. No dynamic SQL injection discovered.
- **Auth design:** OTP 6-digit, 10-min, 5 attempts, atomic claim, one-time; per-mobile 3/10min + per-IP 10/h for requests, 10/10min mobile + 60/10min IP for verify, atomic failed-attempt counter (`class-azin-auth.php:23-27,716-961`); tokens 64-hex, only SHA-256 stored, `hash_equals`, max 10, 60-day expiry, logout revokes current (`:366-440`); retired password endpoints 410. Residual (documented) 60-day TTL/no all-sessions revoke UI; OTP codes are plaintext in DB and shown in the admin relay panel by design.
- **Reports/lab honesty controls:** report history `created/updated/status_changed/transferred_to_lab` with actor/note/from/to; no-op updates don't create events (`log_event`, `changed_fields`, tests `run.php:1158-1202`, current run.php); transfer idempotent via unique `report_id` + existence check; lab metrics missing are stored null, never invented (`validate_run_input`, tests `run.php:1307-1316`, current run.php); lab runs are explicitly admin-entered and the UI says no model is trained there (`class-azin-lab.php:892`); OCR quality warnings + item-level `needsReview` flags + "extraction may be inaccurate" banner are real (`ocr_service.dart:357-375`; `invoice_parser.dart:841-940,1171-1251`; `scan_processing_screen.dart:503-511,860-869,968-972`; tests `parser_test`, `v3_size_labels_test`).
- **Secrets:** admin AI key is never re-populated (masked placeholder, `class-azin-admin.php:298-315`; page shows mask `:1313-1321`); OTP/Telegram/SMS secrets masked/empty inputs; lab/report classes contain no secrets; working-tree secret scan this round: **CRITICAL 0, HIGH 0, MEDIUM 6, LOW 0, INFO 109** (`node scripts/security/secret-scan.mjs . --no-history`, 15.5s, exit 0) — the 6 Medium are pre-existing doc/local-path-style items, not new credentials. Scoped `git grep` over the audited PHP/app files found no key/token patterns (only the known `docs/SECURITY.md:29` local-path note).
- **Update client hardening:** HTTPS check client-side (`models.dart:1489-1492`), SHA-256 + size verification, `.part` resume with Range/206 handling and 200-restart, clean restart on range mismatch, ZIP magic check before install (`update_service.dart:136-356`); tests `v3_update_test.dart`, `v3_update_large_test.dart`, `v3_update_sheet_test.dart` (per V3 report). Android signature continuity is the main protection against same-package takeover.

---

## 8. Commands actually run (exact, reproducible)

Toolchain: `D:\myproject\wpcc\tools\php83\php.exe` (PHP 8.3.14 ZTS), Node v24.16.0, git. **No credentials read, no WPCC used, no write to live data.**

```powershell
# Working dir for all: D:\myproject\ettehad-proforma
& 'D:\myproject\wpcc\tools\php83\php.exe' -d extension_dir=D:\myproject\wpcc\tools\php83\ext -d extension=zip scripts/php-unit/run.php
# => baseline at audit start: "PASS: 198  FAIL: 0"
# => runs after the consent fix + other agents' test additions: "PASS: 310  FAIL: 0" then "PASS: 331  FAIL: 0" (last run at end of audit), exit 0
#    Only warning (present throughout):
#    Warning: Undefined property: Azin_Test_WPDB::$insert_id in ...class-azin-custom-sizes.php on line 195

# Lint every audited PHP file
$php -l <file>   # 9 files: class-azin-{reports,lab,update,ocr,ai,auth,custom-sizes,rest,admin}.php
# => No syntax errors detected (lint_ok=9 lint_fail=0)
# (class-azin-reports.php re-linted after the consent patch: no syntax errors)

# New standalone consent regression test (added by this audit)
$php -d extension_dir=D:\myproject\wpcc\tools\php83\ext -d extension=zip scripts/audits/v3_report_consent_regression_test.php
# => "PASS: 25  FAIL: 0", exit 0

# New standalone probe (45 observations; temp manifest only, cleaned up)
$php -d extension_dir=D:\myproject\wpcc\tools\php83\ext -d extension=zip scripts/audits/v3_report_lab_security_probe.php
# => exit 0, "probes=45"; sha256 of script: 407EBA4D...C5F581

# Working-tree secret scan (history not re-scanned)
node scripts/security/secret-scan.mjs . --no-history
# => 0 history blobs, 472 tracked, 1 untracked; CRITICAL=0 HIGH=0 MEDIUM=6 LOW=0 INFO=109; exit 0

# Scoped grep over audited code (key/token/private-path patterns)
git grep -n -I -E 'wpcc_[A-Za-z0-9]{8,}|ghp_[A-Za-z0-9]{20,}|github_pat_|sk-[A-Za-z0-9]{20,}|BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY|[0-9]{8,10}:[A-Za-z0-9_-]{30,}|important_mohsen|CREDENTIALS\.env|store-secrets' -- <audited files>
# => only docs/SECURITY.md:29 (documentation of the local secrets path); no real secrets

# v1 compatibility read (no tag checkout)
git show v1.0.0:app/lib/core/services/update_service.dart   # query sends platform=android&version_code=<build>&abi=arm64-v8a
git show v1.0.0:app/lib/core/models/models.dart             # reads version/build_number/apk_url/apk_parts/sha256/size/changelog/mandatory/min_supported_build/published_at/release_url

# Local Flutter/Dart availability
flutter --version   # 3.47.7 / Dart 3.13.5  vs app/pubspec.yaml: sdk ^3.14.2 -> Flutter tests NOT RUN locally
git status --short  # own change to class-azin-reports.php + scripts/audits/ + other agents' uncommitted files
```

**Live read-only probes (unauthenticated GETs, 2026-12-28):**

```text
GET https://mohsenfathiai.ir/wp-json/azin/v1/health
 -> 200 {"ok":true,"plugin_version":"1.2.0","api_version":1,"time":"2026-12-28T11:20:31+00:00"}
GET https://mohsenfathiai.ir/wp-json/azin/v1/app/update?platform=android&version_code=4&abi=arm64-v8a
 -> 200 update_available=False, latest 1.0.0 build 2, 2 parts (old manifest; no V3 fields)
GET https://mohsenfathiai.ir/wp-json/azin/v1/reports                      -> 404 rest_no_route
GET https://mohsenfathiai.ir/wp-json/azin/v1/admin/lab/samples            -> 404 rest_no_route
GET https://mohsenfathiai.ir/wp-json/azin/v1/admin/reports/1/events       -> 404 rest_no_route
```

**Probe highlights (full output reproducible by the script):**

```text
A | consent input=string false | consent=0
A | consent input=true         | consent=1
A | consent input=string maybe | WP_Error(azin_invalid_input, http=400)   [was consent=1 before fix — H-4 fixed]
A | consent input=array [yes]  | WP_Error(azin_invalid_input, http=400)   [was consent=1 before fix]
A | consent input=int -1       | WP_Error(azin_invalid_input, http=400)   [was consent=1 before fix]
B1| detail.admin_note          | INTERNAL admin note   <-- M-1
B2| list.admin_note            | INTERNAL admin note   <-- M-1
C1| split=train without any ground truth        | array[split]   <-- M-5
C2| ground_truth_status=approved without GT     | array[ground_truth_status] <-- M-5
C3| clear ground_truth + keep status approved   | accepted; ground_truth_json=NULL; status=approved <-- M-5
C7| run with no metrics -> metrics=[], metrics_json=NULL, latency=NULL (not invented)  [positive]
D2| client build == manifest -> available=false
D3| client build newer       -> available=false
D6| parts sum 12000 vs apk_size 12345 -> download_enabled=true, available=true  <-- L-1
D7| parts 12345 + 0 part     -> download_enabled=true  <-- L-1
D8| supported_platform='not-android' -> offered to android  <-- L-1
D9| one non-HTTPS part       -> download_enabled=false, available=false [positive]
D10| invalid SHA-256         -> download_enabled=false, available=false [positive]
D11| build 3 below min_supported_build 4 -> update_type=mandatory [positive]
```

---

## 9. Working-tree note and audit artifacts

- `HEAD = d311828` at audit start. While this audit ran, other agents added uncommitted changes to roughly 20 files, including: `app/android/app/build.gradle.kts`; `app/lib/core/models/models.dart`; `app/lib/core/services/{invoice_parser,invoice_pdf_service}.dart`; `app/lib/features/{invoices/invoice_editor_screen,invoices/invoice_preview_screen,scan/scan_processing_screen}.dart`; `backend/wordpress-plugin/azin-proforma-api.php`; `backend/wordpress-plugin/includes/{class-azin-admin,class-azin-ai,class-azin-invoices,class-azin-price-versions,class-azin-rest,config}.php`; `scripts/php-unit/run.php` (new size-engine tests, +550 lines); new `class-azin-size.php`, `data/size_reference.json`, `docs/ocr/evidence/v3-benchmark/`; several `scripts/e2e/v3_upgrade_*` + `v1.0.0-test-abi.patch`; `docs/{API_CONTRACT,CHANGELOG}.md`, `docs/project-management/REQUIREMENTS_MATRIX.md`, `docs/testing/V3_TEST_REPORT.md`. **None of these were in my write scope or are covered by this audit**, except that I ran the shared PHP suite (which includes size-engine-dev's new tests). During that run a new `Azin_Size` assertion failed (`NPS 1 matches nominal-inch 1" row`); its owner fixed it. The suite was PASS 310 at that point and PASS 331 / FAIL 0 at my last run at the end of the audit (the count was still rising as the owner added tests). My consent change was present in both green runs (confirmed by its owner and by my reruns).
- **Line-reference convention:** line numbers refer to baseline `d311828` (plus my consent fix in `class-azin-reports.php`), except where marked "current". Concurrent uncommitted edits shifted lines in `class-azin-ai.php` (+401 lines; now 708), `class-azin-admin.php` (+108), `config.php` (+48), `invoice_parser.dart` (+32), `models.dart` (+6), `scan_processing_screen.dart` (+2), `docs/API_CONTRACT.md` (+187), `V3_TEST_REPORT.md` (+19), `REQUIREMENTS_MATRIX.md` (+6), `CHANGELOG.md` (+3) and `run.php` (+550). The one behaviour-changing concurrent edit relevant to my findings is noted in M-7 (server-side AI missing-quantity review flag); it was not independently tested by me. Everything else in the concurrent diff is outside this audit.
- **Production change by me:** `backend/wordpress-plugin/includes/class-azin-reports.php:387-410` (strict parsing of `consent_to_dataset`; diff +20/−1, H-4). This is the only production change I made. All other audited files (`class-azin-lab.php`, `class-azin-update.php`, `class-azin-ocr.php`, `class-azin-ai.php`, `class-azin-auth.php`, `class-azin-admin.php`, `class-azin-rest.php`, `class-azin-custom-sizes.php`, app report/scan/update/auth files, docs) were not modified by me.
- Files added by me: `docs/audits/v3-report-lab-security-audit.md` (this report), `scripts/audits/v3_report_lab_security_probe.php` (standalone probe; no credentials; cleans its temp manifest), and `scripts/audits/v3_report_consent_regression_test.php` (25-assertion regression test for the consent fix). No commits/pushes.

---

## 10. NOT TESTED / limitations (explicit)

- **No V3 backend on the live site**; no live authenticated/API/DB/WPCC calls, no live admin panel, no live data read or write. Production evidence is limited to the unauthenticated `health`/`update` GETs above. The report/lab code was not exercised against a real WordPress in this audit (no WP install was started).
- **No Flutter tests run**: local Flutter 3.47.7/Dart 3.13.5 below `pubspec.yaml`'s `^3.14.2`; V3's 381/381 result was not reproduced here. App findings are from code reading and the checked-in tests (not executed).
- **No UI/device/E2E execution** of report submission, image picker, admin triage screen, lab UI, or the Android updater; no emulator/device. No screenshots.
- **No exploit/fuzz testing** against live or local WordPress (no IDOR/SQLi/XSS probes beyond reading the CI E2E scripts); no decompression-bomb/polyglot image fuzzing; no load/concurrency tests (race findings are from code).
- **No full-history secret scan this round** (working tree only, `--no-history`); the prior full-history scan (`docs/audits/secret-scan-2026-12-25.md`) remains the reference. No GitHub Actions logs/artifacts or repository settings were re-fetched; the prior audit's F-01/F-02/F-03 statuses were taken from that document (F-01/F-03 are still open by code inspection).
- **No independent verification of CI runs** (`52019271906` etc.) — only the checked-in workflows/scripts/reports were inspected, plus the live production probes. The "CI E2E SUCCESS" statements are attributed to `docs/testing/V3_TEST_REPORT.md`, not reproduced.
- **No DB upgrade 1.1.0→2.3.0 / backup-restore rerun** (`scripts/e2e/db_upgrade_restore.sh` inspected only). No Apache/Nginx privacy E2E rerun; script and CI matrix inspected only.
- **No real OCR/AI engine benchmarks**; no dataset ≥100; no model training. Lab metrics/engine execution were not tested because they are not wired.
- **No real WP admin page rendering** in this audit; XSS/escaping conclusions are from template/code review plus existing CI panel checks, not a fresh browser session.
- **Update APK install/upgrade on device** not tested (V3 report itself marks v1→v3 upgrade BLOCKED/B-004). Update server tests used temp manifests and the real class; legacy v1 compatibility was checked against the v1.0.0 tag source, not by installing v1.
- **Custom-size `create_custom_size()`/`_insert_id`** was not exercised against a real DB; only the probe/test-stub (which prints the missing `insert_id` warning) and the CI report.
- **PHP suite composition:** the baseline run (198/198) was against a clean `run.php`; the last run (331/331, count still rising) includes another agent's in-progress size-engine tests, which are outside this audit's scope. The consent fix was verified separately by the 25-assertion standalone test and by probe A after the fix; no report/lab/update assertions regressed. The suite still prints the known `Azin_Test_WPDB::$insert_id` warning.

---

## 11. Recommended fix order (for the lead)

1. **Privacy/consent follow-ups:** H-4 strict consent parsing is **already fixed in this audit** (regression test `scripts/audits/v3_report_consent_regression_test.php`, 25/25). Move those assertions into the owned PHP suite if desired. Still open: M-1 owner-safe output in reports (and custom sizes), plus M-2..M-4.
2. **App acceptance blockers (UI owner):** H-1 entry points on scan/home/auth; H-2 pass real OCR output + technical metadata from the scan page. Add widget/integration tests.
3. **Honest scoping of LAB-1/LAB-3:** either implement H-3's upload/engine/metrics/compare/dataset pieces (with DB `report_id` change and reviewer audit), or explicitly downgrade LAB-1/LAB-3 in `FINAL_ACCEPTANCE_REPORT`/matrix and remove "admin upload" claims. Add M-5/M-6 invariants before any real training use.
4. **Privacy docs & lifecycle:** M-2 telemetry disclosure/removal, M-3 explicit remote-AI opt-in, M-4 consent withdrawal/revalidation; update `SECURITY.md`, `API_CONTRACT.md`, FINAL acceptance (M-8).
5. **Deploy & verify on the real site** (H-5) after owner approval; rerun live privacy/API/panel checks against production, and record the host's server/storage configuration.
6. **Update integrity (H-6):** signed manifest + app pinning/signature/package checks + part hashes/caps/freshness; fix L-1 part/platform validation. Until then keep F-01/F-03 open in release notes.

---

## 12. Evidence index

- Requirements: `docs/requirements/RECEIVED_DIRECTIVES.md:115-120`.
- Report center: `backend/wordpress-plugin/includes/class-azin-reports.php` (all line refs above); `app/lib/features/reports/report_issue_sheet.dart`; `app/lib/core/state/app_controller.dart:1057-1139,1205-1238`.
- Lab: `backend/wordpress-plugin/includes/class-azin-lab.php`; schema `class-azin-db.php:402-448`; app/admin entry `class-azin-admin.php:997-998`; TODO `TODO.md:105-108`.
- Auth/OTP: `class-azin-auth.php`; `class-azin-rest.php:110-138`.
- OCR/AI/privacy: `class-azin-ocr.php`; `class-azin-ai.php`; `app/lib/core/services/{ocr_service,scan_service,ai_service,invoice_parser}.dart`; `app/lib/features/scan/scan_processing_screen.dart`; `app/lib/features/more/about_screen.dart:83-105`.
- Update: `class-azin-update.php`; `app/lib/core/services/update_service.dart`; `app/lib/core/models/models.dart:1432-1538`; prior audit `docs/audits/security-audit.md:18-20,206-213,347-352`; v1 tag sources (git show).
- Tests/commands: `scripts/php-unit/run.php` — sections "User reports (REP-1)" (starts at `:1118` in the run referenced here; line numbers shift while the suite owner adds tests), "Update manifest contract (V3 in-app update)" (`:1331`), "Result" (`:1481`); `scripts/php-unit/bootstrap.php:226-239`; `scripts/e2e/api_panel_e2e.mjs:91-180,217-248,275-286`; `scripts/e2e/report_privacy_e2e.sh`; `.github/workflows/e2e-live.yml`; `app/test/v2_report_center_test.dart`; `app/test/update_service_test.dart`.
- Live probes: health/update/routes as quoted in §8 (2026-12-28).
- New probe: `scripts/audits/v3_report_lab_security_probe.php` (45 observations; no credentials; temp-only fixture) and `scripts/audits/v3_report_consent_regression_test.php` (25 assertions).
- Own production patch: `backend/wordpress-plugin/includes/class-azin-reports.php:387-410` (H-4 consent parsing; shown with `git diff -- backend/wordpress-plugin/includes/class-azin-reports.php`).
