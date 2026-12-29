# V4 Scan Emulator E2E (real app + real local WP gateway + deterministic mock upstream)

Companion to [`ARCHITECTURE_V4.md`](ARCHITECTURE_V4.md) §5 (Testing and evidence).
Branch: `feature/v4-scan-reconstruction`. Task: `task-16`.

## 1. What this proves — and what it does NOT prove

**Real in this E2E**

* Flutter app: real `AppController`, `RemoteAiService`, `ScanService`,
  `InvoiceTextParser.fromAiJson`, `ScanHistoryStore`, `InvoiceEditorScreen`,
  `InvoicePdfService` (PDF generation), `InvoicePreviewScreen`, scan
  processing/review/history UI — no test doubles inside the app.
* WordPress + MySQL + the **real `azin-proforma-api` V4 plugin**:
  `/app/config`, `/auth/*` OTP login, `/ai/extract` gateway candidate order,
  HTTP 500 failover, deterministic validation (`apply_consistency`,
  `apply_schema_review`, grounding rules), auto-verifier trigger policy,
  verifier comparison, rate limiting, `/invoices` persistence and
  `/invoices/{id}/pdf` upload.
* Emulator → local WP over `adb reverse tcp:8080 tcp:8080`.
* Real bundled-image bytes flowing through the app preprocessor → app HTTP
  client → gateway → upstream request body. The mock log records the actual
  image MIME, byte length and SHA-256 prefix it received.

**Mocked (only this)**

* The remote model responses. `scripts/e2e/azin-e2e-mock-ai.php` is a
  deterministic, loopback OpenAI-compatible PHP server started on
  `127.0.0.1:9999` **inside the `wp` container**. The gateway is configured
  with `remote_ai_url=http://127.0.0.1:9999/v1` and a dummy bearer key, so its
  provider mode is `openai_compatible` (no OpenCode session header, no
  `thinking` field). The mock returns fixed invoice JSON — it does not look at
  the image.

Therefore this workflow is **plumbing/UI/gateway-policy evidence**. It is
**not** model-accuracy evidence and does not replace the real OpenCode Go
calls, which are covered separately by live probes and model benchmarks
(`docs/ocr/evidence/v4-benchmark/REPORT.md`,
`docs/ocr/V4_MODEL_COMPARISON.md`). The synthetic invoice is not real
handwriting.

Production (`mohsenfathiai.ir`) is never contacted; no real keys are used; no
release is built, published or deployed.

## 2. Files

| File | Purpose |
|---|---|
| `.github/workflows/v4-scan-e2e.yml` | Feature-branch push + manual-dispatch workflow: validates syntax, boots local WP/MySQL, installs the real plugin + CI-only OTP mu-plugin + mock, configures `azin_settings` for the loopback mock, runs the emulator E2E via `reactivecircus/android-emulator-runner@v2`, collects mock/WP logs, uploads evidence. |
| `scripts/e2e/android_scan_e2e.sh` | Runs inside the emulator-runner: `adb reverse`, preflight health checks, background `adb screencap` evidence loop, `flutter pub get`, `flutter test integration_test/scan_e2e_test.dart -d emulator-5554` with dart-defines, logcat/package/mock-log collection, and the mock-sequence assertion. |
| `scripts/e2e/azin-e2e-mock-ai.php` | Deterministic mock OpenAI-compatible upstream (PHP built-in-server router). Scripts primary 500 → fallback → verifier-agreed, clean primary (no verifier), and alternate-model (verifier) paths. Writes `/tmp/azin-e2e-mock-requests.log` (JSONL) and state. |
| `scripts/e2e/v4-check-mock-sequence.py` | Host-side assertion of the real gateway's upstream call sequence from the mock JSONL log (models/statuses/roles, image forwarded, no OCR text, no OpenCode headers, token budget, content hashes). |
| `app/integration_test/scan_e2e_test.dart` | Real-UI integration test (login → scan → review → history → rescan → alternate model → editor → issue/PDF upload → backend verification → history checks). |
| `app/integration_test/scan_e2e_fixture.dart` | Bundled synthetic invoice PNG (base64) + expected ground-truth constants + SHA-256. Generated from the HTML below; do not hand-edit. |
| `scripts/e2e/v4-scan-e2e-invoice.html` / `.png` | Source/rendered synthetic Toman invoice (1500×1800 PNG, 111,810 bytes, sha256 `5977bc4bad1465f33bf37be1f24865d0d29bec3b69703e0fcf2f3988dfaf66b4`). The image itself says it is a synthetic test document with no real customer data. |
| `docs/reconstruction/EMULATOR_SCAN_E2E.md` | This document. |

No `app/lib/**`, `backend/**`, UI-key files, existing workflows or existing
integration tests were modified by task-16.

## 3. Scripted scenarios (deterministic)

Configured on the ephemeral stack (`azin_settings`):

| Setting | Value |
|---|---|
| `remote_ai_url` | `http://127.0.0.1:9999/v1` |
| `remote_ai_key` | `dummy-e2e-key` (not a secret) |
| `remote_ai_model` | `deepseek-v4.1-flash` |
| `remote_ai_fallback_models` | `glm-5.4,gemini-4-argon` |
| `remote_ai_verifier_model` | `gemini-4-argon` |
| `remote_ai_available_models` | `deepseek-v4.1-flash,glm-5.4,gemini-4-argon,glm-5.3-flash` |
| `remote_ai_verify_threshold` | `0.85` |
| `remote_ai_max_attempts` | `4` |
| `remote_ai_max_tokens` | `12000` |
| `remote_ai_thinking` | `disabled` (not sent for a loopback/non-OpenCode host) |

The app test navigates directly to
`ScanProcessingScreen(paths: [imageFile], source: 'gallery', model: 'deepseek-v4.1-flash')`
after writing the bundled PNG to the app temp directory. The OS camera/gallery
picker is **not** driven (see limitations).

| # | Trigger in app | Upstream request(s) | Real gateway behaviour asserted |
|---|---|---|---|
| 1 | First scan, primary selected | `deepseek-v4.1-flash` → **HTTP 500** | Attempt recorded as `http_error`, fails over to `glm-5.4` |
| 2 | (same scan) | `glm-5.4` → 200, degraded invoice JSON (confidence `0.71`, two warnings, row 2 `needs_review`, 4 items, reconciled totals) | `fallback_used=true`; fallback warning added; auto-verifier triggered |
| 3 | (same scan) | `gemini-4-argon` (verifier) → 200, mirrors the degraded JSON | `verification.status=agreed`; primary values retained |
| 4 | `scan-rescan` (primary again) | `deepseek-v4.1-flash` → 200, clean JSON (confidence `0.96`, no warnings, per-row confidence) | **No verifier call**; `verification.status=not_needed`; no fallback; compare card shown |
| 5 | `scan-try-another-model` → `glm-5.3-flash` (optional, default on) | `glm-5.3-flash` → 200, clean JSON | used model ≠ configured primary → auto-verify |
| 6 | (same scan) | `gemini-4-argon` (verifier) → 200, mirrors clean JSON | `verification.status=agreed`; no fallback badge |
| 7 | `scan-open-editor` → `editor-issue-pdf` | — | real invoice save + local PDF generation + `POST /invoices/{id}/pdf` |

The mock log is asserted by `v4-check-mock-sequence.py` on the host after the
test: exact `(model, HTTP status)` order, 1 primary failure + 1 clean primary,
1 fallback, 2 verifier calls (positions 3 and 6), image present on every
upstream call, no OCR text, no OpenCode session/thinking fields, real gateway
system prompt length (`>= 500` chars) and `max_tokens >= 1000`, degraded
content differs from clean content while verifier content is byte-identical to
the primary it checks.

> Note on `max_attempts`: the configured cap is 4 candidates, but this
> scenario only needs 2 candidates for scan A and 1 for scans B/C, because the
> mock scripts success after the fallback.

## 4. What the integration test asserts

1. `/app/config` (public) advertises `remote_ai.enabled=true` with the
   allowlisted models (fails early with a clear message if the workflow
   misconfigured WP).
2. Real OTP login through the app UI (`auth-mobile-field` →
   `auth-request-button` → OTP read from the CI-only mu-plugin →
   `auth-verify-button` → `nav-catalog`).
3. Bundled PNG fixture decoded, SHA-256 verified, written to the app temp dir.
4. First scan (fallback path):
   * `scan-fallback-badge` and text `استفاده از مدل جایگزین`;
   * `scan-model-requested` contains `deepseek-v4.1-flash`;
   * `scan-model-used` contains `glm-5.4`;
   * verification badge/summary text `تأییدشده توسط مدل بازبین`;
   * warnings card includes the real gateway fallback warning
     (`از مدل جایگزین glm-5.4 استفاده شد`);
   * item rows, Persian price text (`۱٬۷۵۰٬۰۰۰`), row 2 review badge;
   * tapping row 1 opens the bbox sheet with `scan-bbox-overlay`; row 2
     (no bbox) shows `scan-bbox-missing` and no overlay.
5. History (entry 1): fallback model, `استفاده از مدل جایگزین`,
   verification agreed, and raw-output toggle are recorded.
6. Rescan (clean primary): no fallback badge, used model
   `deepseek-v4.1-flash`, verification summary `بررسی مجدد لازم نبود`,
   compare card present, row has `بدون علامت بازبینی`, no warnings card.
7. Optional alternate model: used model `glm-5.3-flash`, no fallback badge,
   verification agreed, compare card present.
8. Editor: `editor-customer-name`, `editor-customer-phone` and `editor-number`
   are prefilled from the extracted invoice (`شرکت تأسیسات مکانیکی پارس`,
   `09121234567`, `1405-0542`).
   (The backend assigns its own public invoice number `AZ-YYYYMMDD-NNNN`; the
   extracted number is only prefilled in the editor and is not used as the
   persisted key.)
9. Issue: taps `editor-issue-pdf`; if the review-confirmation gate
   (`editor-issue-gate-dialog`) appears it is confirmed via
   `editor-issue-gate-confirm` (for the clean scans it is not expected; the
   test records whether it appeared). Reaches the preview screen
   (`preview-share`).
10. Real backend verification (HTTP with the app session token):
    * `GET /invoices` contains exactly one invoice for the synthetic customer;
      status `issued`, server-generated number present, 4 items with expected
      descriptions/quantities/unit prices/row totals, subtotal `9,490,000`,
      discount `490,000`, total `9,900,000`;
    * `GET /invoices/{id}` has non-empty `pdf_url`;
    * downloading `pdf_url` returns HTTP 200, bytes > 5 KB starting with
      `%PDF-`.
11. History after issue:
    * 3 entries (or 2 with `include_alternate_model=false`), and the
      rescan/alternate attempts did **not** erase earlier entries;
    * newest entry: used model, verification agreed, and
      `history-user-edit-0` (user-edit snapshot appended when the editor saved
      the issued invoice);
    * oldest entry: still shows fallback model `glm-5.4`,
      `استفاده از مدل جایگزین` and verification agreed.

## 5. Trigger (feature-branch push or dispatch)

GitHub only allows `workflow_dispatch` for a workflow that also exists on the
default branch. This workflow is intentionally not on `main`, so it has a
**scoped push trigger** limited to `feature/v4-scan-reconstruction` and the
relevant app/backend/e2e/workflow paths; it also has `workflow_dispatch` for
manual runs once it exists on the default branch in a future approved PR.

```bash
gh workflow run "V4 Scan E2E" --ref feature/v4-scan-reconstruction
# without the optional alternate-model step:
gh workflow run "V4 Scan E2E" --ref feature/v4-scan-reconstruction -f include_alternate_model=false
# check / watch:
gh run list --workflow "V4 Scan E2E" --branch feature/v4-scan-reconstruction
gh run watch <run-id>
```

or Actions → **V4 Scan E2E** → *Run workflow* → select the branch.

Expected runtime: ~10–20 minutes (debug APK build + emulator boot + test).
Artifacts (14 days): `v4-scan-e2e-evidence` containing
`logs/flutter-scan-e2e.log`, `logs/mock-ai-requests.jsonl`,
`logs/mock-sequence-check.txt`, `logs/wp-app-config.json`,
`logs/wp-settings-effective.json`, `logs/php-lint.txt`,
`logs/logcat-*.txt`, `logs/docker-compose.log`, `screenshots/*.png` (periodic
`adb screencap` frames + `final-screen.png`).

No repository secrets are required: the upstream key is the literal
`dummy-e2e-key` pointing at loopback; the OTP helper key is the CI-only
`e2e-ci-only-key` used by the existing emulator workflow.

## 6. Local validation performed while authoring

Local environment: Windows host without a running Docker daemon or Android
emulator, so no local emulator run and no local WordPress stack run. PHP 8.3
CLI (`D:\myproject\wpcc\tools\php83\php.exe`) and Flutter 3.50.2 were used for
static/unit-level checks only.

| Check | Command | Result |
|---|---|---|
| Workflow YAML | `python -c "import yaml; ..."` on `.github/workflows/v4-scan-e2e.yml` | Parsed; single job `scan-e2e`; triggers: scoped feature-branch push + `workflow_dispatch`; input `include_alternate_model` |
| Shell syntax | `bash -n scripts/e2e/android_scan_e2e.sh` (Git Bash) | exit 0 |
| Python syntax | `python -m py_compile scripts/e2e/v4-check-mock-sequence.py` | exit 0 |
| PHP lint | `php.exe -l scripts/e2e/azin-e2e-mock-ai.php` and the five gateway/auth/invoice/config PHP files | all `No syntax errors detected` |
| Mock scenario behaviour | Local `php -S 127.0.0.1:9999` mock + `validate_mock.py` (6 simulated gateway calls with the bundled PNG) | 16/16 checks passed: 500→glm degraded→gemini mirror; deepseek clean; glm-5.3 clean; gemini mirror; log order/counts; image attached; no OCR/OpenCode fields |
| Sequence checker | `v4-check-mock-sequence.py <local log> --alternate --min-system-chars 10` | 49/49 checks passed against the local mock log (lower threshold because the simulated requests used a short prompt; the CI E2E uses the real gateway's long prompt and the default `>= 500` check) |
| Real app parser, clean payload | `dart run` script calling `InvoiceTextParser.fromAiJson` with the mock's clean payload + real bundled catalogs (`iran-ettehad`, `azin`, `newpipe`) | `needsReview=false`, `needsAi=false`, warnings=0, 4/4 items matched to catalog with exact prices; items `elbow90-4`, `tee-mm-4-4`, `nipple-4`, `cap-4`; no review notes |
| Real app parser, degraded payload | same with the mock's degraded payload | `needsReview=true`, 2 warnings, item 2 `needsReview=true` | 
| Workflow run blocks | Extracted all 7 `run:` blocks from the YAML and ran `bash -n` on each; extracted both `wpcli eval` PHP snippets and ran `php -l` | all 7 shell blocks exit 0; both PHP snippets `No syntax errors detected` |
| Fixture integrity | Decoded the base64 constant from `scan_e2e_fixture.dart` and compared SHA-256 with the PNG/constant | 111,810 bytes, SHA-256 match; descriptions/quantities/prices/totals match the synthetic invoice and the mock payloads |
| UI key/string cross-check | All keys used by the test were confirmed present in the landed scan/history/editor UI sources; Persian assertion strings compared against the UI source labels and gateway warning text; the real app parser was run on both mock payloads (§ above) | every key and string matched |
| Static analysis of the new integration test (`dart analyze` / `dart format`) | Attempted `dart analyze integration_test/scan_e2e_test.dart integration_test/scan_e2e_fixture.dart` and a bounded `dart format --output=none` | **not completed locally**: both hung under host load (analyzer >20 min; bounded format killed after 120 s). Skipped per lead instruction. Type/compile verification therefore happens when CI compiles the test; see §8. |

Temporary local validation files (`app/.v4_e2e_tmp/`,
`D:\myproject\wpcc\.v4-scan-mock-tmp`, local mock state/logs) were removed
after the checks; nothing outside the task-16 file list was left in the repo.

## 7. Limitations and honest notes

* **Mock upstream**: model responses are scripted stubs; no vision inference,
  no OpenCode Go, no latency/cost/accuracy claim. Only the gateway→upstream
  contract (payload shape, failover, verifier trigger/compare) is exercised.
* **No OS image picker / camera**: the test enters at
  `ScanProcessingScreen` with a pre-existing temp file and `source: 'gallery'`.
  The scan sheet/picker UI is not exercised by this E2E (covered by widget
  tests). This is a labelled shortcut, not a claim of camera/gallery coverage.
* **Single-image image path only**: PDF import/rasterization on device is not
  driven here (covered by unit/widget tests and other evidence).
* **Debug build**: `flutter test integration_test/...` builds and installs a
  debug app on a fresh API 30 `google_apis` x86_64 emulator; release signing,
  release ABI and upgrade paths are out of scope (see `e2e-live.yml` /
  `v3-upgrade-e2e.yml`).
* **No local run**: this environment has no Docker daemon and no emulator, so
  the workflow has not been executed here. Only the static/local checks in §6
  were run. CI run IDs/logs must be added after the lead dispatches it; see §8.
* **Sequence checker threshold**: the default `system_prompt_chars >= 500`
  check is meant for the real gateway prompt; local mock validation used a
  shorter simulated prompt (`--min-system-chars 10`). If the gateway prompt
  ever shrinks below 500 chars, update the checker consciously rather than
  silently.
* **Invoice number**: the backend always assigns `AZ-YYYYMMDD-NNNN`; the
  synthetic extracted number `1405-0542` is only prefilled in the editor and
  asserted there. The API verification looks the invoice up by customer +
  items, not by the extracted number.
* **Gate dialog**: the clean mock payload is designed to produce zero
  review flags (`needsReview=false`) so issuance should not show the
  confirmation gate. The test still handles the gate defensively (taps
  `editor-issue-gate-confirm` and logs a NOTE) so a UI-side review flag does
  not dead-end the run; a NOTE in the log means the clean-path assumption
  should be investigated.
* **OTP rate limits**: the test does one UI OTP request. If the test cannot
  read the app's secure-storage token, it performs one additional HTTP OTP
  login for API checks (limits: 3 OTP requests / 10 min per mobile). Fresh
  emulator and fresh DB per run avoid accumulated limits.
* **WordPress loopback HTTP**: the plugin accepts plain HTTP only for
  `localhost`/`127.0.0.1`/`::1`; the mock is bound to `127.0.0.1:9999` inside
  the `wp` container, so it is not exposed on the host or network.
* **Evidence screenshots**: periodic `adb screencap` frames may include
  transitions; they are supporting evidence, while the authoritative assertions
  are in the test log + mock request JSONL + backend API checks.

## 8. Run evidence

### 8.1 Validated V4.0.0+5 baseline

* Workflow run: [`52492307307`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52492307307)
  (push, commit `bbf1be6`, branch `feature/v4-scan-reconstruction`).
* Result: **success** — **15/15 assertion groups** (`E2E_V4_SCAN: [1]…[15]`)
  and **34/34 mock-sequence checks** (`alternate=no`).
* Artifact: `v4-scan-e2e-evidence`, id `18131114902`, downloaded and extracted
  to `_helpers/v4-e2e-final` (85 files, 38.5 MB).
* `logs/mock-sequence-check.txt`: `mock sequence check: 34/34 passed (alternate=no)`.
  Upstream sequence: #1 DeepSeek HTTP 500 → #2 GLM fallback HTTP 200
  (degraded) → #3 Gemini verifier HTTP 200 (agrees) → #4 DeepSeek clean
  primary HTTP 200; real JPEG data URI sent, vision-first with no OCR text.
* `logs/flutter-scan-e2e.log` key lines: `[8] rescan B is clean: no fallback,
  verifier not needed, compare card shown`; `[12] real backend persisted
  issued invoice + uploaded PDF`; `[13] history contains 2 entries (no rescan
  erased earlier ones)`; `[15] oldest history entry preserves fallback +
  verification agreed metadata`.
* Environment: local WordPress/MySQL + real plugin **2.1.0** + deterministic
  loopback mock upstream; emulator x86_64 debug build. The workflow is
  plumbing/UI evidence, **not model-accuracy evidence** and not production.
* Failures found + follow-ups: earlier E2E runs exposed the editor draft id
  bug (`PUT /invoices/0`) and verifier-count timing expectations; both were
  fixed before `bbf1be6` and the run above passed.
* Static analysis/compile: integration test compiled and ran in CI; the
  earlier authoring-time "not analyzed" concern is closed for this run.

### 8.2 V5 candidate 4.1.0+6

Push-triggered run [`52519460142`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52519460142)
on commit `3c9b411` (extraction `payment_terms`, TIFF input, backend 2.2.0
admin connectivity/health): **success**.

* **15/15 assertion groups PASS**, **34/34 mock sequence checks PASS**
  (`alternate=no`); `plugin_version=2.2.0`; mock host checks passed.
* Artifact `v4-scan-e2e-evidence`, id `18144218861` (24,676,646 bytes),
  downloaded/extracted to `_helpers/v5-e2e`.
* Upstream sequence: #1 DeepSeek HTTP 500 → #2 GLM fallback 200 (degraded) →
  #3 Gemini verifier 200 (agrees) → #4 DeepSeek clean primary 200. Vision
  request JPEG 74,637 bytes; system prompt 5,660 chars (now includes
  `payment_terms`).
* Real invoice + PDF persisted; uploaded/downloaded PDF **588,113 bytes** with
  `%PDF-` magic; 2 history entries (fallback/verifier and clean scan).
* Failures: none in this run. Note this is still plumbing/UI evidence with a
  mocked upstream and emulator x86_64 debug build — not real-model accuracy,
  not a physical arm64 device and not production.
* Details and signed artifact hashes: `RELEASE_APPROVAL_V5.md`.

### 8.3 V6 candidate 4.2.0+7 (mandatory update gate / signed manifest)

Push-triggered run [`52525758826`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52525758826)
on commit `7b5662d` (app 4.2.0+7, plugin 2.2.1): **success**.

* **15/15 assertion groups PASS**, **34/34 mock checks PASS**
  (`alternate=no`); `plugin_version=2.2.1`; PDF **588,135 bytes** with
  `%PDF-` magic; 2 history entries.
* Artifact `v4-scan-e2e-evidence`, id `18147855245` (27,737,345 bytes),
  extracted to `_helpers/v6-e2e`.
* The new `UpdateGate` ran before MainShell in this debug build and did not
  disturb the scan flow; the mock manifest remains unsigned and debug-mode
  legacy acceptance keeps this E2E working. **This is not a mandatory-update
  E2E**: no signed forced manifest/download/install was exercised on the
  emulator. That remains open in `RELEASE_APPROVAL_V6.md`.

### 8.4 V7 candidate 4.3.0+8 (offline signed-manifest cache)

Run [`52532578617`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52532578617)
on commit `4db90aa`: **success**; 15/15 assertion groups, 34/34 mock checks,
plugin 2.2.1, PDF 588,100 bytes; artifact `18150516025`. Still debug/mocked
upstream; not a mandatory-update E2E. See `RELEASE_APPROVAL_V7.md`.
