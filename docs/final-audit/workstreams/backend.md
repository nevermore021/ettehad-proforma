# Backend, REST, DB & Security Audit — Azin Proforma 3.0.0

- **Date:** 2026-12-28 (Asia/Tehran), independent backend audit (`backend-auditor`).
- **Repo / branch:** `D:\myproject\ettehad-proforma`, branch `audit/v3.0.0-final`, base `42a37ec` plus the working tree. **No commit, push, deploy or branch switch was made.**
- **Scope:** `backend/wordpress-plugin/` — plugin **2.0.0**, API version 2, DB schema **2.3.0**; `scripts/php-unit`; relevant existing audit/CI scripts and docs read as evidence.
- **Constraint compliance:** production was **not** contacted, no OTP was requested, no DB/option/file on production was written, and no secret value was read into this report. All tests are local/stubbed. Only the local branch working tree was modified.
- **Workstream-owned changes:** `class-azin-invoices.php`, `class-azin-lab.php`, `class-azin-custom-sizes.php`, `class-azin-update.php`, `scripts/php-unit/bootstrap.php`, `scripts/php-unit/run.php`, and this report. **`class-azin-ai.php` and `app/lib` were not edited** (other owners were editing them concurrently); see handoff note in §6.

## 1. Executive summary

| Gate | Verdict | Evidence |
|---|---|---|
| PHP unit/regression suite | **PASS** | **385 PASS / 0 FAIL**, exit 0; baseline before this audit was 349 PASS / 0 FAIL; 36 new regression assertions |
| PHP lint | **PASS** | 24 files (22 plugin + 2 harness) — 0 syntax errors |
| Consent regression script | **PASS** | 25 / 25 (`scripts/audits/v3_report_consent_regression_test.php`) |
| Endpoint/authorization review | **PASS with owner scoping** | 57 REST method handlers / 48 paths and 13 `admin-post` handlers reviewed; no authentication bypass, cross-user IDOR, SQLi or stored-XSS found in the reviewed backend |
| Real WordPress/MySQL E2E / live probing | **NOT RUN** | Docker daemon was unavailable (`dockerDesktopLinuxEngine` not running); no live integration test was executed |
| Issued-invoice integrity | **PASS for the reviewed mutation paths after fixes** | Update/delete/PDF upload now carry conditional guards; draft-revision deletion restores the predecessor. A real MySQL concurrency test was not possible |
| Update manifest validation | **PASS server-side validation; signature still open** | Parts sum/zero-size/platform-token gaps fixed; unsigned-manifest/trust-anchor issue remains (BE-R2) |
| Lab data integrity | **PASS for ground-truth/split invariants after fix** | Contradictory GT/status/split states are rejected or reset; existing leakage guard retained |
| Custom-size input/quota | **PASS after fix** | Scalar/boolean/index/candidate-size validation, 20/hour/user quota, full-count pagination |
| Residual critical/high | **Open (outside this workstream's safe patch scope)** | Public invoice PDFs (BE-R1), unsigned update manifest (BE-R2), synchronous OTP delivery fan-out (BE-R3). These are pre-existing and explicitly listed below |

**Result:** 5 findings were reproduced and fixed locally with regression tests (1 High, 3 Medium, 1 Low). No new Critical finding was identified in the reviewed backend. Three pre-existing High residual risks remain open and should not be reported as resolved by this audit: public PDF storage, update-manifest authentication, and synchronous OTP delivery.

## 2. REST endpoint matrix (`/wp-json/azin/v1`)

Counts: **57 method handlers across 48 distinct path patterns** (49 `register_rest_route()` calls; `/admin/custom-sizes/{id}` is registered separately for POST and PATCH). Access: **9 public**, **27 app-Bearer**, **21 admin** (`manage_options`, via app token of an admin or a WPCC-authenticated admin session). All handlers additionally enforce ownership/role checks listed below.

| # | Method(s) & path | Access | Handler / checks (plugin `includes/`) |
|---|---|---|---|
| 1 | `GET /health` | public | `Azin_Rest::health` — `class-azin-rest.php:21` |
| 2 | `GET /app/config` | public | `app_config` — no secrets, only `remote_ai.enabled/provider/model` (`class-azin-rest.php:30`) |
| 3 | `GET /catalog` | Bearer | `catalog` — slug sanitize, unknown 404 (`class-azin-rest.php:39`) |
| 4 | `GET /brands` | Bearer | `Azin_Catalog::rest_brands` (`class-azin-rest.php:48`) |
| 5 | `POST /auth/request-code` | public | rate limit 3/mobile/10m + 10/IP/h; OTP row insert; delivery (`class-azin-auth.php:124,716`) |
| 6 | `POST /auth/verify-code` | public | rate limit 10/mobile/10m + 60/IP/10m; 5/code atomic attempts; single-use claim (`:133,804`) |
| 7 | `GET /auth/me` | Bearer | own user payload (`:142,968`) |
| 8 | `POST /auth/logout` | Bearer | revokes presented token only (`:151,978`) |
| 9 | `POST /auth/register` | public | intentionally `410` (`:161,988`) |
| 10 | `POST /auth/login` | public | intentionally `410` (`:170,1001`) |
| 11 | `GET /invoices` | Bearer | own list unless admin; status/pagination validated (`class-azin-invoices.php:31,785`) |
| 12 | `POST /invoices` | Bearer | owner = current user; server totals/number; optional `Idempotency-Key` (`:31,996`) |
| 13 | `GET /invoices/{id}` | Bearer | owner or admin, else 404 (`:47,1107`) |
| 14 | `PUT /invoices/{id}` | Bearer | owner/admin; draft/current only; **conditional draft/current/unlocked UPDATE** (`:47,1121`) |
| 15 | `PATCH /invoices/{id}` | Bearer | same handler (`:57`) |
| 16 | `DELETE /invoices/{id}` | Bearer | owner/admin; draft/current only; **transactional guarded delete + predecessor restore** (`:61,1213`) |
| 17 | `POST /invoices/{id}/pdf` | Bearer | **owner only**; current revision; magic+MIME+size validation; public upload URL; conditional current UPDATE (`:68,1468`) |
| 18 | `POST /invoices/{id}/revise` | Bearer | owner/admin; current source; server number/revision; atomic current-pointer move (`:77,1294`) |
| 19 | `GET /invoices/{id}/history` | Bearer | owner/admin; returns all revisions of root chain (`:86,1423`) |
| 20 | `POST /invoices/{id}/order` | Bearer | owner/admin; current issued only; idempotent per revision; `UNIQUE(invoice_id)` (`class-azin-orders.php:96,346`) |
| 21 | `GET /orders` | Bearer | own unless admin (`:105,468`) |
| 22 | `GET /orders/{id}` | Bearer | owner/admin; includes history (`:114,536`) |
| 23 | `POST /admin/orders/{id}/status` | admin | transition matrix; optimistic `WHERE status=<from>` + history in transaction (`:123,553`) |
| 24 | `GET /verify/invoice/{id}?token=` | public | HMAC token; uniform 404 for bad/unknown/draft; 120/IP/10m; minimal fields (`:132,645`) |
| 25 | `POST /admin/price-versions/preview` | admin | dry-run parse/plan; no writes (`class-azin-price-versions.php:54,2544`) |
| 26 | `GET /admin/price-versions` | admin | version metadata (`:63,2580`) |
| 27 | `POST /admin/price-versions` | admin | create draft/optional publish; unique `(brand,version)` (`:73,2611`) |
| 28 | `POST /admin/price-versions/{id}/publish` | admin | row locks + transaction; archives prior published (`:79,2634`) |
| 29 | `POST /admin/price-versions/{id}/rollback` | admin | conditional published→archived; fallback to bundled (`:88,2655`) |
| 30 | `DELETE /admin/price-versions/{id}` | admin | draft/archived only; conditional delete (`:97,2669`) |
| 31 | `GET /reports` | Bearer | non-admin forced to own `user_id`; internal fields stripped (`class-azin-reports.php:58,1253`) |
| 32 | `POST /reports` | Bearer | 10/hour/user; multipart image; strict consent; server sets user/status (`:68,1136`) |
| 33 | `GET /reports/image/{id}` | Bearer | owner/admin; private storage; traversal-safe; streamed (`:74,1326`) |
| 34 | `GET /reports/{id}` | Bearer | owner/admin else 404; history redacted for non-admin (`:83,1305`) |
| 35 | `POST /admin/reports/{id}` | admin | whitelist validation; audit event (`:92,1347`) |
| 36 | `PATCH /admin/reports/{id}` | admin | same handler (`:101`) |
| 37 | `GET /admin/reports/{id}/events` | admin | full audit history (`:108,1365`) |
| 38 | `POST /admin/reports/{id}/consent-dataset` | admin | transfer gate: consent + resolved; idempotent sample (`:117,1387`) |
| 39 | `GET /admin/lab/samples` | admin | list/filter/paginate (`class-azin-lab.php:739,783`) |
| 40 | `GET /admin/lab/samples/{id}` | admin | sample + runs (`:748,812`) |
| 41 | `POST /admin/lab/samples/{id}/ground-truth` | admin | validation + **GT/status/split invariants** + split guard (`:757,827`, helper `:213`) |
| 42 | `POST /admin/lab/samples/{id}/runs` | admin | validated manual benchmark run (`:766,844`) |
| 43 | `GET /custom-sizes` | Bearer | own unless admin; optional `user_id`/`status`; accurate `total` (`class-azin-custom-sizes.php:32,430`) |
| 44 | `POST /custom-sizes` | Bearer | 20/hour/user; strict scalar/boolean/index/candidate checks; owner forced; status pending (`:40,406`) |
| 45 | `GET /custom-sizes/{id}` | Bearer | owner/admin else 404; internal fields stripped for owner (`:48,470`) |
| 46 | `POST /admin/custom-sizes/{id}` | admin | status/review note/admin note; reviewer fields server-owned (`:57,485`) |
| 47 | `PATCH /admin/custom-sizes/{id}` | admin | same handler (`:66`) |
| 48 | `POST /contact-requests` | public | mobile/channel/consent validation; optional valid Bearer links user; 3/mobile/10m + 10/IP/h (`class-azin-leads.php:33,100`) |
| 49 | `DELETE /admin/contact-requests/{id}` | admin | delete only (`class-azin-leads.php:42,227`) |
| 50 | `GET /notifications` | Bearer | own + global, latest 30 (`class-azin-notifications.php:37,148`) |
| 51 | `POST /notifications/{id}/read` | Bearer | own or global only; others 404 (`:46,186`) |
| 52 | `POST /admin/notifications` | admin | create global (`:56,317`) |
| 53 | `DELETE /admin/notifications/{id}` | admin | delete global/user row (`:65,337`) |
| 54 | `POST /ocr/jobs` | Bearer | enum/range validation; 60/hour/user; user forced (`class-azin-ocr.php:29,64`) |
| 55 | `DELETE /admin/ocr-jobs/{id}` | admin | delete only (`:38,181`) |
| 56 | `POST /ai/extract` | Bearer | 20/hour/user; image/OCR/hint validation; upstream config admin-only (`class-azin-ai.php:34,843`) — **not edited by this workstream** |
| 57 | `GET /app/update` | public | read-only manifest; HTTPS/size/SHA/parts/platform validation (`class-azin-update.php:25,240`) |

### Admin-post handlers (13) — all require `manage_options` + nonce

| Hook | Capability / nonce evidence |
|---|---|
| `azin_otp_mark_relayed` | `class-azin-admin.php:695-703` (`azin_otp_mark_relayed_{id}`) |
| `azin_lead_update` | `class-azin-admin.php:710-720` (`azin_lead_update_{id}`) |
| `azin_lead_csv` | `class-azin-admin.php:727-765` (`azin_lead_csv`) |
| `azin_notification_create` | `class-azin-admin.php:772-782` (`azin_notification_create`) |
| `azin_price_version_form` | `class-azin-price-versions.php:3012-3070` (`azin_price_version_form`) |
| `azin_price_version_action` | `class-azin-price-versions.php:3077-3109` (`azin_price_version_action_{id}_{op}`) |
| `azin_price_version_csv` | `class-azin-price-versions.php:2926-2951` (`azin_price_version_csv_{id}`) |
| `azin_lab_sample_update` | `class-azin-lab.php:896-908` (`azin_lab_sample_update_{id}`) |
| `azin_lab_run_create` | `class-azin-lab.php:915-927` (`azin_lab_run_create_{id}`) |
| `azin_report_update` | `class-azin-reports.php:1565-1582` (`azin_report_update_{id}`) |
| `azin_report_consent_dataset` | `class-azin-reports.php:1589-1608` (`azin_report_consent_dataset_{id}`) |
| `azin_report_image` | `class-azin-reports.php:1615-1631` (`azin_report_image_{id}`, GET) |
| `azin_custom_size_update` | `class-azin-custom-sizes.php:507-527` (`azin_custom_size_update_{id}`) |

### Authorization / access-control notes

- Bearer tokens are 64-hex, stored only as SHA-256 in usermeta, constant-time matched, 60-day TTL, max 10; logout revokes the presented token. Admin APIs use `current_user_can('manage_options')` either from an app token's resolved user or a WPCC admin session. `Azin_Rest::require_admin` does not allow an unauthenticated request.
- Invoice access is owner-or-admin with 404 for others; PDF upload is owner-only (admin gets 404); list scope is forced to `user_id` for non-admins. Orders are owner-or-admin. Reports/private images are owner-or-admin with 404 for others and explicit redaction of `admin_note`/`assignee_id`/`reviewer id` from owner responses. Lab/price-version/admin helper routes are admin-only.
- Custom-size create, report create, OTP request/verify, lead create, OCR and AI limits are present; see §4 for the fixed custom-size quota and remaining non-atomic rate-limit limitation.
- `GET /verify/invoice/{id}` uses an HMAC over `id|number`, returns only minimal issued-document fields, and gives a uniform 404 for bad token/unknown/draft. Old issued revisions remain verifiable by design.

## 3. DB, migrations, uploads, logging and update server

- **Schema:** 14 plugin tables (`invoices`, `otp_requests`, `idempotency`, `contact_requests`, `notifications`, `ocr_jobs`, `price_versions`, `orders`, `order_status_history`, `user_reports`, `lab_samples`, `lab_runs`, `report_events`, `custom_sizes`), all created/updated by `dbDelta` in `Azin_DB::create_tables()` (`class-azin-db.php:156-510`). Unique constraints cover idempotency `(user_id, scope, idem_key)`, price version `(brand_slug, version)`, order invoice and order number, lab sample report id. Invoice numbers are server-generated; no unique DB index exists on invoice `number`, but create/revise assign deterministic values under ID/revision control.
- **Migrations:** `maybe_upgrade()` compares `azin_db_version` and runs `activate()`; `dbDelta` is idempotent by WP convention. A CI script (`scripts/e2e/db_upgrade_restore.sh`) exists and covers 1.1.0→2.3.0 + backup/restore, but **was not run in this audit** (Docker unavailable; no live DB touched).
- **Transactions/locks:** invoice revise, order create/status, and price-version publish use transactions/conditional updates. Invoice update/delete/PDF guards were hardened in this workstream (BE-01/BE-02). Remaining check-then-insert race on order creation noted in BE-R7.
- **Files:** report screenshots are stored outside webroot (`private_reports_dir()` before uploads fallback; `.htaccess` + index fallback; path traversal/realpath checks). Invoice PDFs remain in `wp-content/uploads/azin-proforma/pdfs/` and are returned as public URLs (BE-R1). PDF upload checks magic `%PDF-`, finfo allowlist and 15 MB cap; only header/MIME validation, no structural scan (BE-R8). Price-version CSV/XLSX uploads: 5 MB, 5000 rows, 80 columns, per-entry ZIP caps, DTD/ENTITY rejection, `LIBXML_NONET`, cached formula values only, temp files cleaned. No webshell execution path was found for XLSX (not extracted) or report images (random names, private storage).
- **Logging/audit:** order status history and report events are append-only tables; invoice revisions keep immutable history. No general request/auth/OTP/admin audit log or structured error log was found; prior established gap, not expanded here.
- **Backup/restore:** plugin exposes no backup/restore endpoint; operational doc is manual (`docs/BACKUP_RESTORE.md`). The doc is stale (still says plugin 1.1.0 and lists only the older tables; omits price versions/orders/reports/lab/custom-size tables) — see BE-R9.
- **Update server:** `Azin_Update::normalize_manifest()` only exposes known fields, drops non-HTTPS URLs, requires valid SHA-256 and positive size, and (after BE-05) rejects malformed/inconsistent parts and exact-matches platform tokens. The manifest itself is still unauthenticated (BE-R2).

## 4. Fixed findings (reproduced and regression-tested)

All new tests are in `scripts/php-unit/run.php` in the section **“Backend security regression: invoice race guards, lab invariants, custom sizes, update manifest”**. Total new assertions: **36** (8 invoice, 10 lab, 13 custom-size, 5 manifest).

### BE-01 — Invoice mutation read-then-write TOCTOU could overwrite/delete an issued invoice (High, Fixed)

- **Files/lines:** `backend/wordpress-plugin/includes/class-azin-invoices.php:1179-1212` (PATCH/PUT), `:1227-1292` (DELETE), `:1581-1598` (PDF upload conditional guard).
- **Reproduction (pre-fix):** read an editable draft via `find_row()`, let a concurrent request issue/revise it, then continue the original request. The old `$wpdb->update(..., array('id'=>$id))` and `$wpdb->delete(..., array('id'=>$id))` had no status/current/lock predicate, so the write still affected the now-issued/locked row (or its replacement) and returned 200.
- **Root cause:** policy check (`is_locked`/`is_current_row`) was performed only on the cached read; the actual write was keyed by ID alone.
- **Fix:** PATCH/PUT uses `WHERE id=%d AND status='draft' AND is_current=1 AND locked_at IS NULL`, checks affected rows, re-reads and returns `409 azin_invoice_locked`/`azin_invoice_superseded` if the guard lost (no-op same-value updates still return 200). DELETE uses the same guarded predicate inside a transaction and rolls back/returns 409 on a lost race. PDF upload writes only if `is_current=1`, deletes the newly uploaded file and returns 409/404 if not. Remaining limitation: not tested against a real concurrent MySQL session.
- **Regression tests (4):** `invoice PATCH lost to concurrent issue returns 409 locked`; `invoice PATCH UPDATE is guarded by status=draft, is_current=1, locked_at IS NULL`; `invoice DELETE lost to concurrent issue returns 409 locked`; `invoice DELETE is guarded by draft/current/unlocked and rolls back the transaction`.
- **Note:** PDF-upload guard is covered by code review; no handler-level upload test was added because the pure harness has no `wp_upload_dir()` / upload stack.

### BE-02 — Deleting a draft revision orphaned the document chain (Medium, Fixed)

- **Files/lines:** `backend/wordpress-plugin/includes/class-azin-invoices.php:1213-1292` (delete, restore at `:1255-1289`).
- **Reproduction (pre-fix):** issue invoice A → `POST /invoices/{A}/revise {status:"draft"}` (the app's normal correction workflow) → delete the resulting current draft revision. The old delete removed the draft and left the old issued revision with `is_current=0`, so `GET /invoices` no longer listed the document and `GET /invoices/{A}/history` returned `current_id: 0`.
- **Root cause:** hard delete of a current revision did not restore its `supersedes_id` predecessor.
- **Fix:** deletion is transactional. After a guarded delete of the current draft, if it has `supersedes_id > 0`, the immediate predecessor in the same root chain is restored (`is_current=1`, conditional on same `root_invoice_id` and `is_current=0`). If restoration fails, the transaction rolls back and returns 500. PDF deletion happens only after commit.
- **Regression tests (4):** `deleting a draft revision succeeds and commits`; `deleting a draft revision restores its predecessor as current (same root chain)`; `draft revision delete uses the same guarded draft/current/unlocked condition`; `failed predecessor restore rolls back and returns 500`.
- **Scope note:** this deliberately preserves the app's designed workflow (issued → new draft revision → edit → issue); it does not make issued rows mutable.

### BE-03 — Lab ground truth/status/split invariants were not enforced (Medium, Fixed)

- **Files/lines:** `backend/wordpress-plugin/includes/class-azin-lab.php:213-296` (new `enforce_ground_truth_invariants()`), called at `:594-597` inside `update_sample_ground_truth()`.
- **Reproduction (pre-fix):** probe C in `scripts/audits/v3_report_lab_security_probe.php` showed `split=train` accepted without any ground truth, `ground_truth_status=approved` accepted with no ground truth, and clearing ground truth while keeping `approved` accepted. A sample could be train/test with no approved GT, or keep an approval label after its GT was edited/deleted.
- **Root cause:** `validate_ground_truth_input()` validated fields independently; `update_sample_ground_truth()` had no cross-field transition rules.
- **Fix:** new invariant helper enforces: non-`unassigned` splits require non-empty ground truth and review status `reviewed` or `approved`; non-pending review status requires non-empty ground truth; clearing GT resets status to `pending` and split to `unassigned` unless the caller explicitly requests an invalid state (then 409); editing GT without an explicit new review status resets status to `pending` (and unassigns an existing split unless explicitly re-certified in the same request); explicit GT + review status + split in one request is allowed; unrelated metadata updates are passed through unchanged for legacy rows. Error codes: `azin_lab_ground_truth_required` / `azin_lab_ground_truth_review_required` (409). Existing split leakage guard remains.
- **Regression tests (10):** no-GT split rejection; no-GT approved rejection; clear+approved rejection; auto reset on clear; auto reset on edit; reject train+pending; allow GT edit+approval+split; unrelated metadata passthrough; new GT+reviewed+split; handler-level service rejects before write.
- **Note:** `scripts/audits/v3_report_lab_security_probe.php` directly calls only the old field validator, so its C1–C3 lines still print `array[...]`/accepted; the production service path now runs the invariant helper. The unit suite is the authoritative regression evidence.

### BE-04 — Custom-size endpoint accepted malformed payloads, had no quota, and reported page length as total (Medium, Fixed)

- **Files/lines:** `backend/wordpress-plugin/includes/class-azin-custom-sizes.php:17-19` (20/hour constants), `:89-217` (strict validation), `:283-300` (count), `:406-428` (quota), `:430-468` (list total).
- **Reproduction (pre-fix):** `validate_custom_size_input()` cast array fields with `(string)$params[...]` (array → `"Array"`; PHP warning on non-scalar), `ambiguous` used `!empty()` (string `"false"` became true), selected index accepted fractional numeric values, candidate list had no count/size cap, `POST /custom-sizes` had no rate limit, and `GET /custom-sizes` returned `total = count(current page)` instead of the filtered count.
- **Fix:** require scalar for all text fields; strict boolean parsing for `ambiguous` (bool, 0/1, recognized boolean strings only); non-negative integer selected index via `to_nonneg_int`; candidates max 50 items and 65,536 encoded bytes with encoding failure handling; 20/user/hour quota after successful create; added `count_custom_sizes()` sharing the filtered WHERE and used it for `total`.
- **Regression tests (13):** array `original_input` rejected; array metadata rejected; non-boolean ambiguous rejected; `"false"` parsed false; fractional index rejected; >50 candidates rejected; oversized candidates rejected; endpoint 400 with no insert/quota; endpoint creates pending row for owner; owner response strips internal fields; quota increments; 429 at limit with no insert; list total uses filtered full count.
- **Existing tests:** owner association (`user_id` overwrite) and off-catalog invariants remain green.

### BE-05 — Update manifest accepted inconsistent/zero-size parts and substring-matched platform (Low/Medium, Fixed)

- **Files/lines:** `backend/wordpress-plugin/includes/class-azin-update.php:182-205` (part consistency), `:266-270` (platform tokens).
- **Reproduction (pre-fix):** probes D6/D7/D8 in `scripts/audits/v3_report_lab_security_probe.php`: parts 6000+6000 vs declared `apk_size=12345` still enabled download; parts 12345+0 with positive top-level size enabled download; `supported_platform="not-android"` was offered to Android because matching used `strpos(..., "android")`.
- **Root cause:** parts sum was only used when top-level `size <= 0`; zero-size check only set `parts_sized=false` which was ignored when a positive top-level size existed; substring platform match.
- **Fix:** all parts must have positive sizes; when a positive declared size exists and parts are present, their sum must equal it or all parts are dropped and download is disabled (fail closed). Platform support tokenizes on whitespace/comma/pipe/slash and requires an exact `android` token.
- **Regression tests (5):** mismatch disables download; zero-size part disables; matching sum stays enabled; `not-android` not offered; `android, ios` offered.
- **Probe after fix:** D6/D7 now show `download_enabled:false` / `update_available:false`; D8 `update_available:false`.

## 5. Open residual findings (not introduced by this audit)

| ID | Severity | Status | Evidence / root cause | Recommended fix / why not changed here |
|---|---|---|---|---|
| BE-R1 | **High** | Open | Invoice PDFs are stored under public `uploads/azin-proforma/pdfs/` and returned as `pdf_url` (`class-azin-invoices.php:1568-1604`, field `:693`); no authenticated download endpoint; old PDF is deleted on replacement, not per-revision. Prior FILE-01. | Serve PDFs through an owner/admin-authenticated download route or short-lived signed URL, store outside webroot, bind to revision. Wider contract/app change; not done in this bounded audit. |
| BE-R2 | **High** | Open | Update manifest (`class-azin-update.php:98-279`) is unsigned; TLS + SHA-256 from the same manifest is not an authenticity anchor; no client-side manifest signature/pinned release key, per-part hashes, size cap/freshness binding. Prior H-6/F-01/F-03. Server-side shape/parts validation improved. | Sign manifest (detached PKCS#7/Ed25519), pin key in app, verify package/signer/versionCode before install; out of server-only scope and `app/` owned by another agent. |
| BE-R3 | **High** | Open | Public OTP request synchronously fans out to Telegram (up to 5 chats × 10 s) and SMTP (8 s) inside the request (`class-azin-otp-delivery.php:105-118,130-219,231-367`, called from `class-azin-auth.php:777`); unauthenticated callers can trigger blocking work. Prior A-01. | Move delivery to an async queue/worker with hard total budget and per-recipient/channel throttling; keep panel fallback. Architectural change not attempted. |
| BE-R4 | Medium | Open | OTP/SMTP/Telegram/SMS/AI secrets are stored plaintext in the autoloaded `azin_settings` option (defaults `config.php:47,70,72,81`; `Azin_DB::seed_settings()`/`update_option` `class-azin-db.php:537-548`; admin sanitization keeps/accepts new secret values). OTP codes are stored plaintext in `wp_azin_otp_requests.code` (`class-azin-db.php:218-236`, insert `class-azin-auth.php:751-766`). Prior A-03/OTP-03. Admin HTML is masked; no secret literal was found in plugin source. | Separate non-autoloaded secret option/encryption at rest or env constants; hash OTP codes where relay display is not required; protect backups. Kept open to avoid breaking configured production delivery. |
| BE-R5 | Medium | Open | Dataset consent has no withdrawal path; only create reads `consent_to_dataset` (`class-azin-reports.php:392-410`), admin update whitelist excludes it (`:421-469`), and changing a resolved report to rejected/reviewing does not quarantine an existing lab sample (`transfer_to_lab` `:1481-1508`; `Azin_Lab::create_from_report()` `class-azin-lab.php:527-570`). Prior M-4. | Add user consent-withdraw endpoint/event and make sample eligibility re-check current report consent+resolved, or quarantine on status change. Requires contract/feature work. |
| BE-R6 | Low | Open | Fixed-window rate limits use read-modify-write transients (`Azin_Util::rate_limit_state/retry/hit`, `class-azin-util.php:278-323`); concurrent requests can overshoot quotas. Per-code OTP attempts/claim are atomic. | Use atomic object-cache/DB counters. Wider change; `wp_cache_incr` not guaranteed persistent across hosts. |
| BE-R7 | Low | Open | `Azin_Orders::rest_create_order()` checks invoice current/issued before opening a transaction (`class-azin-orders.php:346-369`); a concurrent `revise` can make the invoice superseded before the INSERT at `:383-419`, leaving an order bound to a non-current revision. | Lock/re-read invoice row inside the order transaction. Low likelihood; not covered by current stub tests. |
| BE-R8 | Low | Open | PDF upload validation is only `%PDF-` header + finfo MIME + 15 MB (`class-azin-invoices.php:1513-1537`); no structural/active-content scan/malware scan. Prior UPL-01. | Add structural PDF validation/sanitizer or scanner. Public-storage issue BE-R1 is higher priority. |
| BE-R9 | Low (Ops/docs) | Open | `docs/BACKUP_RESTORE.md:5,68` is stale: says plugin `1.1.0` and lists only older tables, omitting price versions/orders/reports/lab/custom-size tables. CI has a DB upgrade/restore job, not executed here. | Update backup/restore doc to DB 2.3.0/plugin 2.0.0 and all 14 tables; run the restore drill in staging. Doc path outside this workstream's write scope. |
| BE-R10 | Low (Ops) | Open | `Azin_DB::activate()` calls `update_option(azin_db_version, 2.3.0)` unconditionally after `dbDelta` (`class-azin-db.php:132-149`); dbDelta return values are ignored, so partial migration could be stamped as current. | Verify required tables/columns exist before updating the option; surface admin error/retry. Not changed because live DB migration could not be exercised here. |

## 6. Verification detail, non-findings and NOT TESTED

### 6.1 Positive controls checked

- **Prepared SQL:** every reviewed query involving request data uses `$wpdb->prepare`, `$wpdb` insert/update/delete with format arrays, WP APIs, or fixed whitelisted columns; no SQL injection found. (`init`/admin SELECT count statements use fixed table names/constants.)
- **Auth/CSRF:** all 13 admin-post handlers check `manage_options` and a nonce; all 21 admin REST handlers use `Azin_Rest::require_admin`; bearer token checks and owner scoping are present. No CSRF or vertical/horizontal bypass found in reviewed code. No handler-level integration test against real WP/auth stack was run.
- **Input/sanitization:** report payload validation (including strict dataset consent), lab run validation, price-version import caps, lead/OCR/notification validation, media magic/finfo/dimension checks, and XSS escaping in admin output reviewed. `scripts/audits/v3_report_consent_regression_test.php` passes 25/25.
- **Path traversal/private files:** report `image_abs_path()` rejects NUL/`..` and enforces realpath containment; filenames randomized; private streaming checks ownership. Price-version XLSX entries are read by name/contents, never extracted to disk.
- **Secrets:** plugin PHP scanned for common credential formats (`wpcc_*`, `ghp_*`, `github_pat_*`, bot-token format, PEM private key) — 0 matches; Telegram admin placeholder is the public sample `123456789` per suite. No credential value was read or printed.
- **Output hygiene:** heuristic scan of plugin PHP `echo` statements found only escaped/constant branches and guarded CSV attachments (CSV formula-injection guards present for lead export and price-version export). JSON responses are raw by design; client rendering is out of scope.
- **Update server:** non-HTTPS direct URLs/parts dropped, invalid SHA disables download, missing manifest returns no update, equal/older version not offered, min-supported/mandatory honored; and the BE-05 fixes pass.
- **No-op/inert checks:** dataset consent gate requires resolved + consent; order transitions use an explicit matrix and optimistic `WHERE status=<from>`; report history notes are redacted for non-admin responses; custom-size owner/read checks and off-catalog flags are covered by tests.

### 6.2 Out-of-scope handoff — `class-azin-ai.php` (not edited)

`class-azin-ai.php` and `config.php` were being modified concurrently by the AI owner while this audit ran; line numbers shifted during the audit. The final read after those edits showed:

- `Azin_AI::build_user_text()` (`class-azin-ai.php:94`) frames OCR text/hint as untrusted document data, and `rest_extract()` now uses it for the user content (`:926`); the system prompt also contains explicit untrusted-content instructions.
- `Azin_AI::detect_image_mime()` (`:117`) is now called on decoded image bytes (`:884-887`); invalid/non-image bytes are rejected and the client-supplied `mime`/data-URL type no longer chooses the forwarded content type.
- `Azin_Config` was tightened concurrently for HTTPS/loopback-only remote AI URLs and exact/subdomain OpenCode host matching.
- Remaining low robustness note: the upstream response body is still read without an explicit size cap in `post_upstream()`, and the upstream timeout is 90 s. These are availability considerations, not authorization bypasses.
- Per instruction, no edits were made to `class-azin-ai.php` or `app/lib`; those concurrent changes are owned elsewhere and were not independently load/stress-tested by this workstream. This handoff reflects the file state at the end of this audit, not a guarantee against further concurrent edits.

### 6.3 Explicit NOT TESTED

- **Production:** no live HTTP calls, no live read-only probes, no OTP requests, no DB/options changes, no deployment, no backup/restore drill against production.
- **Real WordPress/MySQL integration:** Docker daemon was unavailable on this host (`npipe:////./pipe/dockerDesktopLinuxEngine` not running), so `scripts/e2e/api_panel_e2e.mjs`, `scripts/e2e/db_upgrade_restore.sh`, `scripts/e2e/report_privacy_e2e.sh`, and WordPress REST dispatch/auth/capability behavior were **not executed here**. CI results cited in repo docs were not independently re-run.
- **Concurrency:** race reproductions use in-memory `$wpdb` stubs simulating interleavings; no real parallel HTTP/DB sessions or deadlock/isolation testing.
- **File/upload handlers:** no end-to-end multipart upload tests for PDF, report images, CSV or XLSX; no malware/polyglot/PDF-active-content scan; no real Excel-generated XLSX (only harness XLSX fixtures).
- **Admin UI/browser:** no browser rendering, CSRF flow or admin-post redirect tests; escaping was reviewed statically and heuristic scans only.
- **Size engine:** `class-azin-size.php` was not re-read line-by-line in this audit; its existing 137 assertions remain green.
- **Operational:** no SMTP/Telegram/SMS delivery, no Redis/object-cache/atomicity test, no load/performance test, no PHPStan/PHPCS/security scanner beyond the checks above, no full-repo secret history scan (only plugin source regex + suite placeholder check).
- **App/contract:** no audit of Flutter rendering, token storage, update-signature verification, or the concurrent app changes; no guarantee that old clients handle new validation error codes beyond the documented backward-compatible success paths.
- **Live data:** DB schema/row contents, migration state, uploads directory protection on the real web server (`.htaccess` vs Nginx), reverse proxy/CDN `REMOTE_ADDR`, and actual manifest content were not independently inspected.

## 7. Commands / test evidence

```text
# PHP 8.3.14 (D:\myproject\wpcc\tools\php83\php.exe), ZipArchive enabled

# Baseline before any edits:
php -d extension_dir=... -d extension=zip scripts/php-unit/run.php
PASS: 349  FAIL: 0

# Final after fixes + regression tests:
php -d extension_dir=... -d extension=zip scripts/php-unit/run.php
PASS: 385  FAIL: 0          (exit 0; no PHP warnings/fatals)

# Consent regression (unchanged behavior):
php -d extension_dir=... -d extension=zip scripts/audits/v3_report_consent_regression_test.php
PASS: 25  FAIL: 0

# Lint: 24 PHP files (22 plugin + scripts/php-unit/{bootstrap,run}.php)
php -l <file>   -> No syntax errors detected in all 24

# Existing probe (read-only, temp manifest only):
php -d extension_dir=... -d extension=zip scripts/audits/v3_report_lab_security_probe.php
probes=45 (D6/D7 now download_enabled:false; D8 update_available:false;
C1-C3 hit the legacy field validator only — see BE-03 note)

# Whitespace:
git diff --check -- backend/wordpress-plugin scripts/php-unit   -> no output
```

Modified production-code files (working tree only; **no commit/push**):
- `backend/wordpress-plugin/includes/class-azin-invoices.php`
- `backend/wordpress-plugin/includes/class-azin-lab.php`
- `backend/wordpress-plugin/includes/class-azin-custom-sizes.php`
- `backend/wordpress-plugin/includes/class-azin-update.php`

Modified test files:
- `scripts/php-unit/bootstrap.php` (test-only stubs: request/header/query support, test user/caps, in-memory transients, spy-able `$wpdb` update/delete/query/get_var, `absint`, loaded `Azin_Rest`)
- `scripts/php-unit/run.php` (+384 lines, +36 assertions)

**Recommendation to lead:** report BE-01..BE-05 as fixed with the counts above; keep BE-R1/BE-R2/BE-R3 visible as High residuals in the final acceptance summary. The AI owner's concurrent `detect_image_mime()`/`build_user_text()` wiring was observed at the final read (§6.2), but is outside this workstream's test ownership; include its AI-owner tests/evidence in the final verdict.
