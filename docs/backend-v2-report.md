# Backend V2 report — price versions, orders/verify, SMS provider

- **Date:** 2026-12-24 (Asia/Tehran) · **Role:** backend-v2 (subagent) · **Plugin:** `azin-proforma-api` **2.0.0** (DB 2.0.0, `api_version` 2, namespace `azin/v1`).
- **Working tree:** `C:\important_mohsen\ettehad-proforma`. **No deploy, no live HTTP call, no live-site mutation, no commit/push, no secrets printed.** Live site remains 1.2.0 at the time of writing.
- **Companion docs:** `docs/API_CONTRACT.md` (new “API v2” section), `docs/MIGRATION_V2.md`, `scripts/php-unit/README.md`.

## 1. Implemented

### 1.1 Price versions / list import (P1-3)
- `includes/class-azin-price-versions.php` (new): admin-only REST + admin-post service; CSV/text, XLSX (ZipArchive + DOMDocument, shared/inline strings, cached formula values, sparse cells, caps, DOCTYPE/ENTITY rejection) and pasted-CSV input. Direct PDF binary → explicit `400 azin_pdf_import_unsupported`; pasted text allowed.
- Dry-run preview: header aliases (EN/FA), Persian/Arabic digits + grouped thousands separators, non-negative integer Toman validation, duplicate/negative/decimal/invalid size/unit detection, wide and long (`price_key`+`price`) formats, diff vs active catalog (`summary.{rows,categories,variants,changed,added,removed,changed_prices}`, `changed_prices[]`, `first_rows[]`, `warnings[]`, `errors[]`, `detected`).
- Create draft / publish / rollback / list / delete-draft-or-archived; unique `(brand_slug, version)`; one published per brand enforced inside a transaction with `SELECT … FOR UPDATE` on the brand's version rows; publish archives the previous row; rollback archives the active row and falls back to bundled. `parent_version`, `source_sha256` (raw source bytes/text), `created_by`, `published_at`, effective dates, provenance.
- Catalog serving: `/catalog?brand=` and `/brands` prefer the published DB catalog, else bundled; additive `price_version_id`, `active_source` (`db|bundled`), `effective_from`, `price_valid_until`, `published_at` on catalog + brand summaries (and `/app/config.catalog`). Bundled JSON is never written. Brands that exist only in a published DB version are appended to `/brands`; after rollback an unknown test brand returns 404 again.
- Admin UI section «نسخه‌های لیست قیمت» in `class-azin-admin.php` (rendered by `Azin_Price_Versions::render_admin_section()`): upload/paste form, dry-run preview result (errors/warnings/summary/changed prices/first rows, kept in a 15-minute per-user transient), versions list, publish/rollback/delete buttons. Admin-post handlers check `manage_options` + nonces; output escaped.

### 1.2 Orders, status history, public verify / QR (P2-3)
- `includes/class-azin-orders.php` (new): `POST /invoices/{id}/order` (owner/admin; only current issued; 201 created / 200 `created:false` replay; `UNIQUE(invoice_id)`), `GET /orders` (own; admin all; page/per_page/status), `GET /orders/{id}` (owner/admin, includes history), `POST /admin/orders/{id}/status` (admin-only, transition matrix, optimistic conditional update + append-only history in one transaction), `GET /verify/invoice/{id}?token=` (public, 120/IP/10 min, minimal fields, uniform 404 on bad token/unknown/draft).
- Statuses: `pending → confirmed|cancelled`, `confirmed → processing|cancelled`, `processing → shipped|cancelled`, `shipped → delivered`, `delivered → completed`; `completed`/`cancelled` terminal. Invalid transition → `409 azin_order_invalid_transition` (+`allowed[]`). History rows expose `{from,to,actor_type,actor_id,note,created_at}`.
- Verify tokens: `HMAC-SHA256("<id>|<number>", get_option('azin_verify_secret'))`, secret auto-generated (32 random bytes hex, `autoload=no`) and never exposed; `meta.verify_token` + `meta.verify_url` added **only to reads of issued, current** invoices; stripped from client `meta` before persistence; never stored in `meta_json`. Old issued revisions keep their own valid token and verify with `is_current:false`. Public response: id, number, revision, is_current, issued_at, total, currency, status, brand_name, order_status (`null` when no order) — never customer data/items/notes/user id/meta.
- `class-azin-invoices.php` edits: `find_row()`/`can_access()` made public for the orders service; `revise` now preserves the original `user_id` when an admin revises someone's invoice; verify fields attached in `format_invoice()`; `verify_*` stripped from `meta` in `prepare_invoice()`; integer rounding helpers (`round_percent_of_amount`, `round_bps_of_amount`, overflow-safe, half-up) used by the existing money code.
- **Price-list snapshot in invoice `meta`** (added after the pdf-v2 request, in lead commit `bbb3c52` + this refinement): at issuance/revise, `prepare_invoice()` resolves `brand_id` + top-level `price_list_version` (version or list_no) to the list the client says it used — a matching DB price version (any status), else a matching bundled list, else the active catalog — and freezes `price_list_no`, `price_list_date`, `active_source`, `seller_name`, plus optional `price_list_version`, `source_sha256`, `price_version_id`, `price_valid_until` into persisted `meta`. Drafts keep client meta only; on issue/revise previous snapshot keys are replaced (stale list cannot stick) while other meta keys are kept; unknown brands get no fabricated snapshot. `seller_name` is the issuing company (`Azin_Config::seller_name()`, filter `azin_seller_name`, default «آذین نیو پایپ ایران»), not the price-list brand. Top-level `price_list_version` is filled from the snapshot only when the client left it empty. `Azin_Catalog::invoice_snapshot_meta()` + `bundled_catalog_for_slug()`; `Azin_Price_Versions::version_by_label()`. `POST /invoices` (issued) and `POST /invoices/{id}/revise` responses include computed `meta.verify_url`/`verify_token` via `format_invoice()` exactly like GET; draft responses do not.
- DB (`class-azin-db.php`): `azin_orders`, `azin_order_status_history`, `azin_price_versions` + helper methods; DB version kept **2.0.0** (not deployed yet; dbDelta adds tables on next activate/maybe_upgrade).

### 1.3 Pluggable SMS provider (P1-7)
- `includes/class-azin-sms.php` (new): `azin_sms_provider` filter → object with `send($mobile,$text,$context)` returning `{ok:bool,detail:string}` or `WP_Error`; no vendor HTTP built in. `sent|failed|disabled`; enabled-without-provider = `disabled`; provider exception/WP_Error/`ok:false` → `failed`; detail sanitized/truncated with API key redacted; a failure never blocks email/Telegram/admin panel.
- Settings: `otp_sms_enabled` (default false), `otp_sms_provider`, `otp_sms_sender`, `otp_sms_api_key` in `config.php` defaults + admin sanitize/fields (masked key, empty keeps stored, clear checkbox, provider-attached status shown, no provider calls).
- `class-azin-otp-delivery.php`: `deliver()` adds `sms`; `summary_for_api()` always includes `sms` (defaults `disabled`); `public_message()` mentions «پیامک» when sent. Delivery shape: `{email, telegram, sms, admin_panel}` (additive; old clients keep working). Admin OTP table shows a SMS line. OTP row `delivery_status` stores full result.
- API key is not placed in provider `$context`; provider reads it via `Azin_Config::get_settings()['otp_sms_api_key']`.

### 1.4 Wiring
- `azin-proforma-api.php`: requires `class-azin-sms.php`, `class-azin-orders.php`, `class-azin-price-versions.php`.
- `class-azin-rest.php`: registers Orders + Price Versions routes; `/app/config.endpoints` adds `orders: "/orders"`, `verify_invoice: "/verify/invoice/{id}"`.
- `class-azin-catalog.php`: DB-first catalog + additive source fields + DB-only brand objects.
- `class-azin-admin.php`: new admin-post hooks, SMS settings fields/sanitize, SMS row in OTP delivery column, notices, nav link, price versions section call.
- `config.php`: SMS defaults.

## 2. Files

**Added**
- `backend/wordpress-plugin/includes/class-azin-price-versions.php`
- `backend/wordpress-plugin/includes/class-azin-orders.php`
- `backend/wordpress-plugin/includes/class-azin-sms.php`
- `scripts/backend-test-v2.mjs`
- `scripts/php-unit/bootstrap.php`, `scripts/php-unit/run.php`, `scripts/php-unit/README.md`
- `docs/MIGRATION_V2.md`, `docs/backend-v2-report.md`

**Modified**
- `backend/wordpress-plugin/azin-proforma-api.php`
- `backend/wordpress-plugin/includes/class-azin-db.php`
- `backend/wordpress-plugin/includes/class-azin-catalog.php`
- `backend/wordpress-plugin/includes/class-azin-rest.php`
- `backend/wordpress-plugin/includes/class-azin-admin.php`
- `backend/wordpress-plugin/includes/class-azin-otp-delivery.php`
- `backend/wordpress-plugin/includes/class-azin-invoices.php`
- `backend/wordpress-plugin/includes/config.php`
- `scripts/backend-test.mjs` (only health version + OTP `delivery` object assertions refreshed; stale-v1 warning in header)
- `docs/API_CONTRACT.md` (appended “API v2 …” section)

## 3. New routes (all under `/wp-json/azin/v1`)

| Method | Route | Access |
|---|---|---|
| POST | `/admin/price-versions/preview` | admin |
| GET, POST | `/admin/price-versions` | admin |
| POST | `/admin/price-versions/{id}/publish` | admin |
| POST | `/admin/price-versions/{id}/rollback` | admin |
| DELETE | `/admin/price-versions/{id}` | admin |
| POST | `/invoices/{id}/order` | owner/admin (app auth) |
| GET | `/orders` | own; admin all |
| GET | `/orders/{id}` | owner/admin |
| POST | `/admin/orders/{id}/status` | admin |
| GET | `/verify/invoice/{id}?token=` | public, IP rate-limited |

Additive (already in 2.0.0 tree, documented in the new section): `POST /invoices/{id}/revise`, `GET /invoices/{id}/history`, `Idempotency-Key` on `POST /invoices`, OTP verify per-mobile/IP rate limits, `delivery.sms`.

## 4. Tests actually run (local only)

| Command | Result |
|---|---|
| `C:\dev\tools\php81\php.exe -l` on every `backend/wordpress-plugin/**/*.php` (18 files) | **18/18 no syntax errors** |
| `C:\dev\tools\php81\php.exe scripts/php-unit/run.php` | **PASS 110, FAIL 0** (exit 0) |
| `node --check scripts/backend-test-v2.mjs` (Node 22.11.0 at `C:\dev\tools\node\node-v22.11.0-win-x64\node.exe`) | syntax OK (exit 0) |
| `node --check scripts/backend-test.mjs` | syntax OK (exit 0) |
| `git status` / diff review | backend v2 files present; see lead’s integration commits |

**Not run (no claim):** live deployment, any HTTP call to the live site, WordPress bootstrap/DB runtime, actual `dbDelta`, admin page rendering/click-through, real OTP/SMS sending, XLSX generated by Excel (unit test uses a hand-built minimal XLSX), concurrency under load.

### Unit harness coverage (`scripts/php-unit/`)
- invoice rounding helpers: half-up cases, 2000 independent vectors, big-number overflow safety;
- `normalize_price`: Persian/Arabic digits, grouped `,`/`٬`, `.0`, Excel `4.7E+4`, zero, rejects negatives/fractions/decimal comma/malformed grouping/currency words/too large;
- size/unit normalization + length validation; ID/price-key normalization;
- header aliases (FA/EN), price-column resolution incl. base label→key mapping, generic `price` single/multi column, duplicate header/price key errors;
- CSV parsing (quotes, BOM, `;` delimiter), XLSX parsing (shared/inline/numeric, sparse row, sheet rels) + unsafe XML/corrupt ZIP rejection;
- import plan: valid wide plan + diff counts + catalog metadata/variant merge + changed prices; generic-price replacement case; invalid rows error codes; missing required columns; new-category defaults/warnings; PDF pasted/uploaded rejection; long format merge/labels/duplicate; XLSX plan;
- SMS bridge: disabled default, enabled-without-provider=disabled, provider ok/WP_Error/exception/`ok:false`, API key absent from context + redacted, summary keys + message;
- verify: HMAC formula, issued-current meta fields, draft/non-current omission, no input mutation, secret auto-generation/stability/autoload=no.
- price-list snapshot meta: bundled iran-ettehad/azin fields, client-version match, unknown brand → null, unmatched version → active fallback, archived DB version snapshot (sha/version id/validity), filterable `seller_name`.

### Live-ready test (`scripts/backend-test-v2.mjs`) — written, **NOT run**
Covers health/schema, health version, new tables/columns, catalog source fields, OTP delivery shape + `sms=disabled`, OTP verify per-mobile rate limit (429 on 10th hit), admin-only route rejection, price preview valid/invalid/PDF rejection/no writes, create draft, duplicate 409, publish, DB catalog + `/brands`, `DELETE published` 409, create+publish second version (archive previous, price switch), rollback, rollback-again 409, delete, cleanup; then issued invoice immutability, revise/history, superseded 409, Idempotency replay/conflict, verify meta not in `meta_json`, meta stripping, order create/replay, status transitions/history/admin-only, public verify (minimal fields, bad/missing token 404, old revision `is_current:false`), and user-B/A IDOR matrix. See header for cleanup semantics.

**Cleanup caveat (needs lead decision):** issued invoices/orders cannot be deleted via API by design (immutability), and WPCC `db/query` is used read-only elsewhere in this repo. The script probes a harmless no-op `DELETE … WHERE id = 0`:
- if WPCC accepts writes → it deletes only the tracked test users’ invoices/orders/history/OTP + test-brand versions via SQL and verifies zero leftovers;
- if WPCC is read-only → it **skips** the issued-invoice/order/verify/IDOR-on-issued group and exits **2** (so nothing unremovable is created); price/OTP/SMS/admin tests still run and clean up via API/user deletion;
- `AZIN_V2_ALLOW_ISSUED_LEFTOVERS=1` forces the issued group; the script then reports leftover user/invoice IDs and must not be used on production without a manual cleanup channel.
This conflict (immutable documents vs. API-only cleanup) is an open question for the lead; a disposable staging DB is the cleanest way to run the full suite.

## 5. Changes to existing scripts / tests

- `scripts/backend-test.mjs` stays the legacy v1 script. Only line 292 (`plugin_version` 2.0.0 / api_version 2) and the OTP `delivery` assertion (object with email/telegram/sms/admin_panel) were refreshed; a header warning lists known stale v1 expectations (mutable issued invoices, client numbers, PDF public delete, etc.). **Do not count it as v2 evidence.**
- `scripts/backend-test-v2.mjs` is the v2 live script; **neither script was run** (no live calls).
- `docs/API_CONTRACT.md`: appended extensive “API v2” section (compat, invoice integrity/idempotency, orders, verify, import formats with aliases/limits/error codes, SMS hook, examples, test status).
- `docs/MIGRATION_V2.md`: additive schema, no backfill, backup/deploy checklist, rollback of code and (destructive, approval-only) table drops, verify secret rotation, risks.

## 6. Open questions / limitations for the lead

1. **Live test cleanup vs immutable invoices** (above): decide between staging DB, a DB cleanup channel, or accepting leftovers with `AZIN_V2_ALLOW_ISSUED_LEFTOVERS=1`. The script’s default is safe (skip + exit 2).
2. **No live/WordPress runtime tests were possible in this session** (lead does not want live calls before approval). In particular unverified at runtime: dbDelta on the live MySQL, WPCC auth on the new admin routes, actual admin HTML rendering/forms/transients, `wp_date`/`wp_timezone`, `ZipArchive` availability on the host, token generation through the real REST stack. PHP lint + pure unit tests are the only evidence.
3. **PDF tables are not extracted server-side**: direct PDF fails explicitly; `text_payload` (pasted CSV) is the documented substitute. If real PDF import is required, it needs a separate extraction component/evaluation (out of scope here).
4. **Price import semantics** (documented in the contract): the uploaded file is treated as the complete variant set for the categories it contains → variants absent become `removed`; existing category/variant metadata not supplied is kept for matching ids; generic `price` replaces the price map with `unit_price` unless the base category has exactly one column; Persian price-column labels reuse base column keys when labels match (`سبک`→`light`), otherwise generated keys `p1…`. These assumptions should be checked against a real PL1405-08 sample before publishing real data. Always preview first.
5. **XLSX limitations**: first worksheet only, cached values only (no formula evaluation, no dates/macros), caps 5 MB/5000 rows/80 cols/500 categories; if the host lacks ZipArchive/DOMDocument, use CSV.
6. **Verify secret model**: one site-wide option; rotate by deleting it (all old QR links then 404 until the app re-reads invoices); token is in the URL path query (treat QR/link as bearer secret). Public verify is IP-rate-limited using transients (non-atomic; WAF/CDN advised). Tokens persist for current and old issued revisions; drafts get none.
7. **SMS**: only the interface/bridge/settings ship. No provider is bundled; with the default settings `sms` is `disabled` and email/Telegram/panel keep working. Enabling without a provider still reports `disabled`. Provider calls are synchronous inside request-code (provider owns timeouts/retries); provider must not log the key; API key remains plaintext in `azin_settings` like the other channel secrets (existing A-03 risk; limited DB access / backup protection required). The sample mu-plugin in the contract is illustrative, not executed.
8. **Invoice revision ownership fix**: `revise` now preserves the source invoice’s `user_id` when an admin revises (previously it became the admin’s id). This is a behaviour change beyond the strict feature list; flag if any workflow relied on ownership transfer.
9. **One-published-per-brand** is enforced transactionally in PHP (MySQL has no partial unique index); tests under true concurrency were not run. All publish/rollback/order-status writes use transactions; if the DB engine is not InnoDB or auto-commit behaviour differs, re-check.
10. **Requirements matrix / TODO** were not edited (lead owns status integration). Suggested wording: P1-3/P2-3 → implemented, awaiting live test; P1-7 → interface+settings implemented, no vendor adapter (by design), awaiting live test. This task does not mark anything VERIFIED; DONE-1/QUAL-1 evidence still needs lead-run live tests and UI verification.
11. **Old `scripts/backend-test.mjs`** remains stale for v2; either retire it or rewrite its invoice/PDF/OTP sections against the new contract later.
12. **Docs claim vs evidence**: the admin UI section and all routes are code + lint only; no screenshots or live responses were produced in this session. No commit/push was made by this agent; the lead’s integration commits contain the files (check `git log` / `git status` for current state).
