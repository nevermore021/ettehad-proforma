# Azin Proforma API — Contract v1

This contract is shared by the Flutter app (`app/`) and the WordPress plugin
(`backend/wordpress-plugin/`). The plugin is installed on
`https://mohsenfathiai.ir` and exposes the namespace **`azin/v1`**:

```
Base URL: https://mohsenfathiai.ir/wp-json/azin/v1
```

All request/response bodies are JSON UTF-8 unless stated otherwise. The
WordPress database is the source of truth for users, sessions and invoices.

## Conventions

- **App authentication** (not WPCC): `Authorization: Bearer <token>` where
  `<token>` is the opaque 64-hex token returned by register/login. Tokens are
  stored hashed (SHA-256) in WordPress usermeta and expire after 60 days.
- **Errors** follow the WordPress REST shape:
  `{"code":"azin_...","message":"پیام فارسی قابل نمایش","data":{"status":400}}`.
  The app shows `message`; it never shows raw stack traces.
- **Success codes:** `200` for reads/updates, `201` for registration and invoice
  creation, `204` not used (always JSON).
- **Currency:** `IRT` (تومان). All money values are integer Tomans.
- **Dates:** ISO-8601 UTC strings in API responses. The UI formats Jalali dates.
- **Privacy:** invoice and catalog endpoints require a valid app token and only
  expose the authenticated user's own invoices. Admin users (`manage_options`)
  may read any invoice through the API.
- **Validation:** mobile is normalized to `09xxxxxxxxx`; password min 6 chars;
  prices/totals are validated and **recomputed server-side** on invoice writes.

## Public endpoints

### `GET /health`
`200 {"ok":true,"plugin_version":"1.0.0","api_version":1,"time":"2026-12-24T10:00:00+00:00"}`

### `GET /app/config`
Used before login and for model/update discovery. Must never contain secrets.
```json
{
  "app": {
    "name": "پیش‌فاکتور آذین",
    "brand": "آذین نیو پایپ ایران",
    "min_android_api": 24,
    "server_time": "2026-12-24T10:00:00+00:00"
  },
  "catalog": {
    "version": "1405.02.22",
    "list_no": "PL1405-02",
    "source_date": "1405/02/22",
    "currency": "IRT",
    "variant_count": 167,
    "url": "https://mohsenfathiai.ir/wp-json/azin/v1/catalog"
  },
  "models": {
    "ocr": [
      {"id":"fas","label":"مدل OCR فارسی","file":"fas.traineddata","url":"https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/models/fas.traineddata","size":123,"sha256":"...","required":true}
    ],
    "local_ai": [
      {"id":"gemma-4-e2b","label":"Gemma 4 E2B (محلی)","url":"https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm","size":2481831936,"sha256":"...","min_android_api":30,"abi":"arm64-v8a","license":"Apache-2.0","note":"..."}
    ],
    "remote_ai": {"enabled": false}
  },
  "endpoints": {
    "register": "/auth/register", "login": "/auth/login", "me": "/auth/me",
    "logout": "/auth/logout", "catalog": "/catalog", "invoices": "/invoices",
    "ai_extract": "/ai/extract", "update": "/app/update"
  }
}
```
`remote_ai.enabled` is `true` only when the WP admin configured an
OpenAI-compatible endpoint + API key + model.

### `GET /app/update?platform=android&version_code=1&abi=arm64-v8a`
Reads the manifest written by CI at
`wp-content/uploads/azin-proforma/update.json`. If the manifest is absent,
return `200 {"update_available":false,"current_version_code":1,"latest":null}`.
Otherwise:
```json
{
  "update_available": true,
  "current_version_code": 1,
  "latest": {
    "version": "1.0.1", "build_number": 2,
    "published_at": "2026-12-24T12:00:00Z",
    "changelog": ["رفع خطای ...", "بهبود ..."],
    "mandatory": false, "min_supported_build": 1,
    "size": 58234112, "sha256": "64-hex",
    "apk_url": "https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/apk/azin-proforma-1.0.1+2.apk",
    "apk_parts": [],
    "release_url": "https://github.com/nevermore021/ettehad-proforma/releases/tag/v1.0.1"
  }
}
```
`update_available` is true iff `platform=android`, `latest.build_number >
version_code`. `apk_parts` (may be empty) is an ordered list of
`{"url":"...","size":123}`. When `apk_url` is empty, the app downloads all
parts and concatenates them, then verifies `sha256`. `mandatory` means the app
must install before continuing; `min_supported_build` forces update when local
build is below it.

## Authentication

### `POST /auth/register`
Body:
```json
{"name":"علی رضایی","mobile":"09121234567","password":"secret123","email":"ali@example.com","company":"فروشگاه نمونه"}
```
`email` and `company` optional. Creates a WordPress user with role
`azin_customer` (never administrator), stores `azin_mobile`, `azin_company`,
`azin_registered_via=app`, and issues a token.
`201 {"token":"64-hex","expires_at":"...","user":{...}}`
Errors: `400 azin_invalid_input` (with Persian message), `409 azin_mobile_exists`,
`409 azin_email_exists`, `429 azin_rate_limited`.

### `POST /auth/login`
Body `{"identifier":"09121234567","password":"secret123"}`. `identifier` may be
mobile, email or username. `200` same shape as register. Wrong credentials:
`401 azin_invalid_credentials` with a generic Persian message. Rate-limited:
`429`.

### `GET /auth/me`
Auth required. `200 {"user":{...}}`.

### `POST /auth/logout`
Auth required; revokes the current token. `200 {"success":true}`.

User object:
```json
{"id":42,"name":"علی رضایی","mobile":"09121234567","email":"ali@example.com","company":"فروشگاه نمونه","role":"azin_customer","created_at":"2026-12-24T10:00:00+00:00"}
```

## Catalog

### `GET /catalog`
Auth required. Returns the catalog JSON whose canonical copy lives in
`backend/wordpress-plugin/data/catalog.json` (the app also bundles it as an
offline fallback). Response is the catalog object, optionally with
`"server_time"`. `200`.

## Invoices

Invoice create/update body:
```json
{
  "number": "AZ-20261224-0001",
  "status": "issued",
  "customer": {"name":"علی رضایی","phone":"09121234567","address":"تهران، ..."},
  "items": [
    {"description":"زانویی ۹۰ درجه","size":"2\"","spec":"مانیسمان رده ۸۰ (SCH40)","quantity":2,"unit":"عدد","unit_price":420000,"catalog_id":"elbow-90:2\":sch40","note":""}
  ],
  "discount": 0,
  "discount_type": "amount",
  "tax_percent": 0,
  "notes": "",
  "valid_until": "2026-12-31",
  "source": "camera",
  "meta": {}
}
```
- `status`: `draft` or `issued`; default `issued`.
- `discount_type`: `amount` (default) or `percent`; `discount` value; for
  percent clamp 0..100.
- `tax_percent`: 0..100, default 0.
- `source`: `camera|gallery|pdf|manual|catalog`.
- Server computes and persists: `subtotal`, `discount_amount`, `tax_amount`,
  `total`, each item's `total = quantity * unit_price` (integer Tomans).
- `number`: optional; if empty, after insert server sets
  `AZ-<YYYYMMDD>-<zero-padded id>`.
- `customer.name` required; at least one item with non-empty description is
  required. `quantity > 0`, `unit_price >= 0`.
- Unknown/extra fields are ignored. `meta` stored as JSON.

Invoice response object:
```json
{
  "id": 12, "number": "AZ-20261224-0012", "user_id": 42, "status": "issued",
  "currency": "IRT",
  "customer": {"name":"...","phone":"...","address":"..."},
  "items": [{"description":"...","size":"...","spec":"...","quantity":2,"unit":"عدد","unit_price":420000,"total":840000,"catalog_id":"...","note":""}],
  "subtotal": 840000, "discount": 0, "discount_type": "amount", "discount_amount": 0,
  "tax_percent": 0, "tax_amount": 0, "total": 840000,
  "notes": "", "valid_until": "2026-12-31", "source": "camera",
  "pdf_url": "https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/pdfs/azin-invoice-12-xxxx.pdf",
  "meta": {},
  "created_at": "2026-12-24T10:00:00+00:00", "updated_at": "2026-12-24T10:00:00+00:00"
}
```

### `GET /invoices?page=1&per_page=20&status=`
Auth required. Own invoices only (admin sees all), newest first.
`200 {"items":[<invoice objects>],"total":3,"page":1,"per_page":20}`.

### `POST /invoices`
Auth required. Creates; `201 <invoice object>`.

### `GET /invoices/{id}`
Auth required. Owner or admin; else `404 azin_invoice_not_found` (do not reveal
existence). `200 <invoice object>`.

### `PUT /invoices/{id}` and `PATCH /invoices/{id}`
Auth required. `PUT` accepts the full create body (missing fields reset to
defaults); `PATCH` updates only supplied fields (partial customer/items accepted
in full). Recomputes totals. `200 <invoice object>`.

### `DELETE /invoices/{id}`
Auth required. Owner or admin. Deletes the row; `200 {"success":true}`.

### `POST /invoices/{id}/pdf`
Auth required, owner only. `multipart/form-data` with field `file` (PDF,
max 15 MB, MIME `application/pdf`, magic bytes `%PDF`). Saves under
`wp-content/uploads/azin-proforma/pdfs/` with a random suffix, updates
`pdf_url`, returns `200 {"pdf_url":"...","invoice":{...}}`.

## AI fallback proxy

### `POST /ai/extract`
Auth required. Body:
```json
{"image_base64":"...","mime":"image/jpeg","ocr_text":"...","hint":"..."}
```
`image_base64` and `ocr_text` optional (at least one required; image max ~8 MB
decoded). If no remote provider is configured, return
`503 {"code":"azin_ai_not_configured","message":"سرویس هوش مصنوعی آنلاین روی سایت فعال نیست.","data":{"status":503}}`.

**V3 live provider (OpenCode Go).** If configured, the server calls the
admin-configured OpenAI-compatible chat-completions endpoint (production:
`https://opencode.ai/zen/go/v1`, model `deepseek-v4.1-flash`, `thinking:
{"type":"disabled"}`, `temperature=0.1`, `max_tokens=12000`, timeout 90s; the
`x-opencode-session` header is sent only to `opencode.ai` hosts). The API key
is stored only in WordPress option `azin_settings` and is never echoed. The
request sends the image as a data URL and/or OCR text; the response is strict
JSON. If reasoning truncates the first answer (`finish_reason=length`), the
server retries once with a larger token budget. It returns:
```json
{"engine":"remote","provider":"opencode_go","model":"deepseek-v4.1-flash","latency_ms":4684,"usage":{"prompt_tokens":1761,"completion_tokens":484,"total_tokens":2245},"result":{"brand":"...","customer_name":null,"customer_phone":null,"customer_address":null,"invoice_number":"0231-1405","date":"1405/02/22","currency":"IRR","items":[{"description":"...","product_code":null,"brand":null,"size":"6 اینچ","spec":null,"quantity":4,"unit":"عدد","unit_price":2650000,"total":10600000,"needs_review":true}],"subtotal":27130000,"discount":1130000,"discount_type":"amount","shipping":null,"tax_percent":10,"total":28600000,"payable":28600000,"valid_until":null,"notes":null,"warnings":["..."],"confidence":0.97}}
```
Persian/Arabic digits in numeric text fields (invoice number, date, phone, size,
product code) are converted to Latin digits. Missing prices/quantities/units
are marked `needs_review=true`. With OCR text, prices/codes not found in the OCR
digits are flagged for review; with **no OCR text** (image-only vision mode)
every row is `needs_review=true`. An `IRR` document is also flagged for
currency review because the app treats amounts as Tomans. Other upstream
errors return a Persian `502` (`azin_ai_auth_failed`, `azin_ai_rate_limited`,
or `azin_ai_upstream_error`). Keys are never logged or exposed.

## WordPress implementation requirements

- Plugin directory/name: `azin-proforma-api/azin-proforma-api.php`, header
  `Version: 1.0.0`, `Requires PHP: 8.1`, `Requires at least: 6.5`.
- Activation: create table `{$wpdb->prefix}azin_invoices` via `dbDelta`; add
  role `azin_customer` with only `read` capability; seed default options; flush
  rewrite rules only if needed (REST routes do not need it).
- Tables: InnoDB/utf8mb4; `azin_invoices` columns:
  `id BIGINT UNSIGNED AUTO_INCREMENT PRIMARY KEY`, `user_id BIGINT UNSIGNED NOT NULL`,
  `number VARCHAR(64) NOT NULL DEFAULT ''`, `status VARCHAR(20) NOT NULL DEFAULT 'issued'`,
  `currency VARCHAR(8) NOT NULL DEFAULT 'IRT'`, `customer_name VARCHAR(190) NOT NULL`,
  `customer_phone VARCHAR(40) NOT NULL DEFAULT ''`, `customer_address TEXT NULL`,
  `items_json LONGTEXT NOT NULL`, `subtotal BIGINT NOT NULL DEFAULT 0`,
  `discount_value BIGINT NOT NULL DEFAULT 0`, `discount_type VARCHAR(10) NOT NULL DEFAULT 'amount'`,
  `discount_amount BIGINT NOT NULL DEFAULT 0`, `tax_percent DECIMAL(5,2) NOT NULL DEFAULT 0`,
  `tax_amount BIGINT NOT NULL DEFAULT 0`, `total BIGINT NOT NULL DEFAULT 0`,
  `notes TEXT NULL`, `valid_until DATE NULL`, `source VARCHAR(20) NOT NULL DEFAULT 'manual'`,
  `pdf_url VARCHAR(500) NOT NULL DEFAULT ''`, `meta_json LONGTEXT NULL`,
  `created_at DATETIME NOT NULL`, `updated_at DATETIME NOT NULL`,
  indexes on `user_id`, `created_at`, `status`.
- Options: `azin_settings` (array) with keys `remote_ai_url`, `remote_ai_key`,
  `remote_ai_model`, `remote_ai_session`, `remote_ai_thinking`,
  `remote_ai_max_tokens`, `models_json` (optional override for model
  URLs/sizes/sha).
  Store defaults in `includes/config.php`. API key must never be returned by
  `/app/config` or any public endpoint; admin page shows masked value.
- Admin page: **Settings → پیش‌فاکتور آذین** (`options-general.php?page=azin-proforma`):
  fields for remote AI URL/key/model, save with `register_setting` + nonce +
  `manage_options`; show counts of users with role `azin_customer`, invoices,
  and current update manifest summary. Keep it simple and secure.
- Token storage: usermeta `azin_auth_tokens` = array of
  `{"hash":"sha256hex","expires":unix,"created":unix,"device":"..."}`; max 10
  newest; validate with `hash_equals`; prune expired. Logout removes only the
  presented token hash.
- Rate limiting (transients, IP from `$_SERVER['REMOTE_ADDR']`): register max 5
  per hour per IP, login max 12 failures per 15 min per IP+identifier, AI max
  20 per hour per user. Return 429 + `Retry-After`.
- Use `$wpdb->prepare`, `sanitize_text_field`, `sanitize_textarea_field`,
  `wp_unslash`, `esc_url_raw`, `wp_kses_post` as appropriate. Never trust
  client totals.
- REST permission callbacks: public for `/health`, `/app/config`, `/app/update`;
  `is_user_logged_in()` + valid app token for protected routes.
- PHP 8.1 compatible; no external composer dependencies; prefix functions/classes
  with `Azin_` / `azin_`.
- Deployment is handled by the lead via WPCC API (`plugins/install` ZIP +
  `plugins/action activate`). Do not touch other plugins/themes/options.

## Deployment / test notes

- Credentials live in `C:/important_mohsen/.secrets/secrets.json` (WPCC key,
  GitHub token, WP user). Never copy them into the repo or logs.
- WPCC auth: `Authorization: Bearer <wpcc_key>`; upload ZIP with multipart
  `file` to `/wp-json/wpcc/v1/plugins/install`, then
  `POST /wp-json/wpcc/v1/plugins/action {"file":"azin-proforma-api/azin-proforma-api.php","action":"activate"}`.
- A local PHP CLI exists under `C:/dev/php/bin` (check exact path) for `php -l`.
- Tests should create a throwaway app user, exercise register/login/me/catalog/
  invoice CRUD/PDF upload/update, then clean up the throwaway user and invoices.

---

# Extension v1.1 — multi-brand, leads, notifications, OCR telemetry

This section is additive; the OTP auth and invoice contract above remains.

## Catalog data files

- `data/brands.json`: array of brand objects. Canonical brand slugs:
  `iran-ettehad`, `azin`, `newpipe`.
- `data/catalog.iran-ettehad.json` (same as `data/catalog.json` for now),
  `data/catalog.azin.json`, `data/catalog.newpipe.json`. Brands without a
  verified official list keep an empty `categories: []` and a
  `verification_status` such as `pending_official_price_list`; never fabricate
  products or prices.
- Brand object (API): `{id, slug, name, name_en, tagline, description,
  website, color, verification_status, logo_url, catalog:{version, list_no,
  source_date, currency, variant_count, category_count, status, title}}`.

### `GET /brands` (auth)
`200 {"items":[<brand objects>]}`. If `brands.json` is absent, fall back to the
three known brands (only Iran Ettehad has a verified list: 167 variants,
PL1405-02, 1405/02/22). Counts must be computed from the actual catalog files.

### `GET /catalog?brand=<slug>` (auth)
Default `iran-ettehad` (backward compatible). Returns the catalog JSON for that
brand, with `brand_id` populated. Unknown slug -> `404 azin_brand_not_found`.
Known brand without a list returns a valid empty catalog.

## Invoice additive fields

- Request accepts optional `brand_id`, `brand_name`, `price_list_version`
  strings, stored and echoed in the invoice object. Existing fields unchanged.
- `shipping` is already supported by the plugin's v1.0 schema.
- `meta` must be stored as a JSON object and echoed.
- Snapshot fields on items (including `catalog_id`, `brand_id`, `brand_name`,
  `needs_review`, `note`) are stored as sent; totals are recomputed server side.

## Leads — «دریافت لیست قیمت و مشاوره»

Table `{$wpdb->prefix}azin_contact_requests`:
`id BIGINT UNSIGNED PK AI`, `user_id BIGINT UNSIGNED NULL`, `mobile VARCHAR(20)`,
`name VARCHAR(190) DEFAULT ''`, `brand VARCHAR(40) DEFAULT ''`,
`brand_name VARCHAR(190) DEFAULT ''`, `channel VARCHAR(20)` (`sms|whatsapp|bale`),
`note TEXT NULL`, `consent TINYINT(1) DEFAULT 0`, `status VARCHAR(20) DEFAULT
'pending'` (`pending|contacted|sent|failed|cancelled`), `ip_hash VARCHAR(64)`,
`created_at DATETIME`, `updated_at DATETIME`; indexes mobile/status/created_at.

### `POST /contact-requests` (public, rate-limited per IP/mobile)
Body: `{mobile, name?, brand?, brand_name?, channel:"sms"|"whatsapp"|"bale",
note?, consent:bool}`. Validate mobile (Iranian `09xxxxxxxxx`), channel,
consent boolean, lengths. `user_id` = current app user if a valid token is
present, else null. Insert with `status='pending'`. NEVER claim a message was
sent; no outbound SMS/WhatsApp/Bale is sent in v1.1. Return
`201 {"id":123,"status":"pending","message":"درخواست شما ثبت شد؛ کارشناسان ما پس از بررسی با شما ارتباط می‌گیرند."}`.
Admin page lists/searches/filters by brand/channel/status, updates status/note,
and exports CSV (Excel-compatible UTF-8 BOM) with all lead columns.

## Notifications

Table `azin_notifications`: `id`, `user_id BIGINT UNSIGNED DEFAULT 0` (0 =
global), `title VARCHAR(190)`, `body TEXT`, `type VARCHAR(20) DEFAULT 'info'`,
`read_at DATETIME NULL`, `created_at DATETIME`.
For global notifications read state is stored in usermeta
`azin_read_notifications` (array of ids); for user-specific rows `read_at` is
set. (Simpler alternative: usermeta for all read ids is acceptable.)

### `GET /notifications` (auth)
Latest 30 visible to the user (own + global), newest first:
`200 {"items":[{"id","title","body","type","read_at":null|iso,"created_at":iso}], "unread":n}`.

### `POST /notifications/{id}/read` (auth)
Marks that notification read; `200 {"success":true}`. Admin page can create a
global notification (title/body/type) and list recent notifications.

## OCR/AI telemetry

Table `azin_ocr_jobs`: `id`, `user_id BIGINT UNSIGNED`, `source_type
VARCHAR(20)` (`camera|gallery|pdf`), `engine VARCHAR(60)` (e.g. `tesseract`,
`remote-ai`, `local-gemma-4-e2b`), `status VARCHAR(20)` (`success|fallback|
failed`), `confidence DECIMAL(5,2) DEFAULT 0` (0..1), `duration_ms INT UNSIGNED`,
`items_count INT UNSIGNED`, `text_excerpt TEXT NULL`, `error TEXT NULL`,
`created_at DATETIME`; indexes user_id/created_at.

### `POST /ocr/jobs` (auth, rate-limited)
Body: `{source_type, engine, status, confidence?, duration_ms?, items_count?,
text_excerpt?, error?}`. Sanitize/limit lengths (excerpt <= 600 chars). Insert
and return `201 {"id":123,"success":true}`. Admin page shows recent jobs and
success/fallback/failed counts.

## Admin page additions

Keep existing «پیش‌فاکتور آذین» page. Add functional sections/tabs:
- «برندها و کاتالوگ»: read-only summary of brands, verification status,
  variant counts, list no/source date, missing-price count.
- «درخواست‌های دریافت لیست»: lead table, status update, filter/search,
  CSV export (admin-post.php with nonce).
- «اعلان‌ها»: create global notification + list.
- «گزارش OCR/AI»: recent ocr jobs + counts.

No API keys may be printed unmasked. No outbound messaging is claimed without
configured provider credentials.

---

# API v2 — price versions, orders, public verification, SMS provider

**Plugin/DB version:** `2.0.0`; **`api_version`:** `2`; **namespace unchanged:** `azin/v1`.
**Status:** implemented in `backend/wordpress-plugin` working tree on 2026-12-24;
**not deployed and not live-tested** at the time of writing. Additive to v1
except for the v2 invoice-integrity changes listed in §2 (already part of this
plugin version). `docs/backend-v2-report.md` records what was/was not run.

## 1. Conventions, auth and rate limits

- **App auth:** `Authorization: Bearer <64-hex app token>` (unchanged).
- **Admin routes:** `manage_options` (a WPCC key acting as administrator, or an
  app token whose user has `manage_options`). Anonymous/customer callers get
  `403 azin_forbidden`; missing/invalid app token on non-admin routes gets
  `401 azin_unauthorized`. Admin routes under `/admin/...` are **never**
  accessible with a customer token.
- **Errors:** WordPress REST error shape
  `{"code":"azin_...","message":"...","data":{"status":409, ...}}`.
- **Money:** integer Tomans (`IRT`), no floats. Half-up rounding:
  `discount_amount = half_up(subtotal * discount_percent / 100)`,
  `tax_amount = half_up(taxable * tax_bps / 10000)` (integer-only, overflow-safe).
  Vectors are covered by `scripts/php-unit/run.php`.
- **Dates:** API timestamps are ISO-8601 UTC (`+00:00`). `effective_from` and
  `price_valid_until` are calendar dates `YYYY-MM-DD` (Gregorian, as stored in
  MySQL `DATE`); `source_date` is a free-form label (e.g. Jalali `1405/08/10`).
- **Rate limits** (transient/fixed-window, IP from `REMOTE_ADDR`; `429`
  `azin_rate_limited` + `Retry-After`): OTP request 3/mobile/10 min +
  10/IP/hour; OTP verify 10/mobile/10 min + 60/IP/10 min (v2);
  public verify `GET /verify/invoice/{id}` 120/IP/10 min (v2); other limits unchanged.
- **Compatibility:** existing response fields are kept. New fields are additive
  (e.g. `delivery.sms`, `meta.verify_*`, catalog source fields). OTP `delivery`
  is an object since 1.2.0 (`email`, `telegram`, `admin_panel`; v2 adds `sms`).

## 2. Invoice integrity, revisions and idempotency (v2)

These changes are already implemented in `class-azin-invoices.php` and are
documented here so the contract is complete.

### Status model

- `draft`: editable/deletable by the owner (or admin) via `PUT`/`PATCH`/`DELETE`.
- `issued`: **immutable**. Rows have `issued_at`, `locked_at`, `revision`,
  `root_invoice_id`, `supersedes_id`, `is_current`.
- `PUT`/`PATCH`/`DELETE` on an issued revision → `409 azin_invoice_locked`.
- `PUT`/`PATCH`/`DELETE` on a superseded revision → `409 azin_invoice_superseded`.
- `number` is **server-owned** on create/revise: `AZ-YYYYMMDD-<zero-padded id>`
  (revisions: `<root number>-R<revision>`). A client-supplied `number` is ignored.
- `GET /invoices` lists current revisions only unless `include_history=1`.
  Filters: `page`, `per_page` (≤100), `status=draft|issued`.

### `POST /invoices/{id}/revise` (auth, owner or admin)

Creates a new immutable revision from the current revision; omitted body fields
are copied from the source. `number`, `revision`, `root_invoice_id`,
`supersedes_id`, `is_current`, `issued_at`, `locked_at` are server-owned and
ignored if sent. The source row is not edited (except `is_current` moving to the
new row). The invoice owner (`user_id`) is preserved, including when an admin
revises. `201 <invoice object>` with `Location` header.
Errors: `404 azin_invoice_not_found` (also for other users),
`409 azin_invoice_superseded` (source is not current),
`400 azin_invalid_input` (validation), `500 azin_server_error`.

### `GET /invoices/{id}/history` (auth, owner or admin)

```json
{"root_invoice_id":12,"current_id":14,
 "items":[<revision 1 invoice>,<revision 2 invoice>]}
```

Items are ordered by `revision ASC`. New invoice fields are additive:
`revision`, `root_invoice_id`, `supersedes_id`, `is_current` (bool), `issued_at`,
`locked_at`. Issued current invoices also carry computed `meta.verify_url` /
`meta.verify_token` (§4).

### `Idempotency-Key` on `POST /invoices`

- Optional header, 1–128 chars `[A-Za-z0-9_.:-]`. Scoped per user.
- First request: normal `201`.
- Replay with the **same body**: same invoice, `201` with header
  `Idempotency-Replayed: true`.
- Same key + **different body**: `409 azin_idempotency_conflict`.
- Same key while the first request is still in flight: `409 azin_idempotency_in_progress`.
- Invalid key: `400 azin_invalid_idempotency_key`.
- Revisions are currently not idempotent (no key support); retrying `revise`
  creates another revision only if the source is still current, otherwise
  `409 azin_invoice_superseded`.

### Price-list snapshot frozen into `meta` at issuance/revise

So PDFs and later reads never need the live catalog, the server freezes the
price-list identity into the persisted `meta` object whenever a document is
written as **issued** (`POST /invoices` with `status:"issued"`, draft → issued
`PUT`/`PATCH`, or `POST /invoices/{id}/revise`). Drafts are left untouched until
they are issued. The list is resolved from the invoice's `brand_id` and the
client's top-level `price_list_version` (which the app sets to the catalog
`version`):

1. a DB price version for that brand whose `version` **or** `list_no` matches
   `price_list_version` (any status, so a client still holding an archived list
   gets that exact list);
2. else the bundled `data/*.json` when its `version`/`list_no` matches;
3. else the currently active catalog (published DB version, or bundled).

Unknown brands (no catalog) produce **no snapshot**; nothing is fabricated and
client-supplied meta is kept. When a snapshot is resolved, previous snapshot
keys in the meta are replaced by the resolved values (e.g. on `revise`, so a
stale list can never stick), while all other `meta` keys are preserved. Keys
added to the persisted `meta`:

| Key | Value |
|---|---|
| `active_source` | `"db"` or `"bundled"` (always present) |
| `price_list_no` | Catalog `list_no` (only if non-empty; e.g. `PL1405-02`) |
| `price_list_date` | `source_date` (Jalali e.g. `1405/02/22`); fallback `source_date_gregorian` → `effective_from` → published date (ISO) |
| `price_list_version` | Resolved catalog `version` (e.g. `1405.02.22`); only if non-empty |
| `seller_name` | Issuing company, default `آذین نیو پایپ ایران`, filterable via `azin_seller_name` (only if non-empty) |
| `source_sha256` | SHA-256 of the source: DB version `source_sha256` (imported file) or bundled `source.sha256` (source PDF), only if available |
| `price_version_id` | DB version id (only for DB versions) |
| `price_valid_until` | DB version / catalog validity end date, only if available |

If the client left top-level `price_list_version` empty, it is filled from the
resolved snapshot's `price_list_version`; a client-supplied top-level value is
kept as sent. The snapshot keys are **persisted** (unlike `verify_*`, which are
computed only on read). PDF/read clients should use `meta.price_list_no` /
`meta.price_list_date` / `meta.active_source` / `meta.seller_name` first and
only fall back to top-level `price_list_version` / `brand_name`; they must never
consult the live catalog. Documents issued before this feature (e.g. old v1
invoices) have no snapshot keys; the fallback still applies. `seller_name` is
the company issuing the proforma, not the price-list brand (`meta.brand_name`
is not added; top-level `brand_name` remains the brand).

`POST /invoices` (when it returns an **issued** invoice) and
`POST /invoices/{id}/revise` responses include computed
`meta.verify_url` / `meta.verify_token` exactly like `GET /invoices/{id}`,
because all responses go through the same `format_invoice()` path. Draft
create/read responses do not include `verify_*`.

## 3. Orders and status history

### Data

`{$prefix}azin_orders`: `id`, `order_no` (unique, `ORD-YYYYMMDD-NNNN`, server-owned),
`invoice_id` (**unique**), `invoice_number`, `invoice_revision`,
`root_invoice_id`, `user_id` (invoice owner), `brand_id`, `brand_name`, `status`,
`total`, `currency`, `order_note`, `created_by`, `created_at`, `updated_at`.
`{$prefix}azin_order_status_history`: `id`, `order_id`, `from_status`,
`to_status`, `actor_type` (`user|admin|system`), `actor_id`, `note`, `created_at`
(append-only; no update/delete API).

One order exists per **invoice revision** (`invoice_id` unique), so ordering the
same revision twice is idempotent. A new revision can get its own order.

**Order object:**
```json
{
  "id": 31, "order_no": "ORD-20261224-0031",
  "invoice_id": 12, "invoice_number": "AZ-20261224-0012", "invoice_revision": 1,
  "root_invoice_id": 12, "user_id": 42,
  "brand_id": "iran-ettehad", "brand_name": "ایران اتصال",
  "status": "pending", "total": 840000, "currency": "IRT", "note": "",
  "created_by": 42,
  "created_at": "2026-12-24T10:00:00+00:00", "updated_at": "2026-12-24T10:00:00+00:00",
  "history": [
    {"id":1,"from":"","to":"pending","actor_type":"user","actor_id":42,"note":"","created_at":"2026-12-24T10:00:00+00:00"}
  ]
}
```
`history` is included by `GET /orders/{id}`, `POST /invoices/{id}/order` and
`POST /admin/orders/{id}/status`; it is omitted from list items in `GET /orders`.

### Statuses and allowed transitions

`pending → confirmed | cancelled` · `confirmed → processing | cancelled` ·
`processing → shipped | cancelled` · `shipped → delivered` ·
`delivered → completed` · `completed` and `cancelled` are terminal.
Any other change (including same → same) → `409 azin_order_invalid_transition`
with `data: {from, to, allowed[]}`.

### Routes

**`POST /invoices/{id}/order`** — auth; owner or admin.
Body (optional): `{"note":"..."}` (≤1000 chars, stored on the order and the
initial history row). Only a **current, issued** invoice can be ordered.
- First call: `201 {"created":true,"order":<order>}` + `Location`.
- Existing order for that invoice revision: `200 {"created":false,"order":<order>}`.
- Other user's invoice / missing: `404 azin_invoice_not_found`.
- Draft invoice: `409 azin_order_invoice_not_issued`.
- Superseded revision (no existing order): `409 azin_invoice_superseded`.
- Concurrent duplicate: `UNIQUE(invoice_id)` picks one winner; the loser returns
  the existing order with `created:false`.

**`GET /orders?page=&per_page=&status=`** — auth. Customers see only their own
orders; admins see all. `200 {"items":[<order without history>],"total":n,"page":1,"per_page":20}`.
Invalid `status` → `400 azin_invalid_input`.

**`GET /orders/{id}`** — auth; owner or admin; includes `history`. Other users get
`404 azin_order_not_found`.

**`POST /admin/orders/{id}/status`** — admin only (`403` for customers/anonymous).
Body: `{"status":"confirmed","note":"..."}` (`note` optional, ≤1000 chars).
- `200 <order with history>`: transition validated, row updated with
  `WHERE id=? AND status=<from>` (optimistic), history row appended in the same
  transaction; `actor_type=admin`, `actor_id=current user id`.
- `400 azin_invalid_input` (unknown status), `404 azin_order_not_found`,
  `409 azin_order_invalid_transition` (not allowed), `409 azin_order_status_conflict`
  (concurrent change; re-read and retry), `500 azin_server_error`.

## 4. Public verification / QR target

### Computed read fields (never persisted)

Read responses (`GET /invoices`, `GET /invoices/{id}`, `PUT`/`PATCH`/`revise`
responses, history items) add to `meta` **only when the invoice is `issued` and
`is_current`**:

```json
"meta": {
  "your_existing_meta": "unchanged",
  "verify_url": "https://<site>/wp-json/azin/v1/verify/invoice/12?token=<64-hex>",
  "verify_token": "<64-hex>"
}
```

- `verify_token = hex(HMAC-SHA256(key = get_option('azin_verify_secret'),
  message = "<invoice id>|<invoice number>"))` (lowercase hex).
  The same `azin_verify_secret` is used for every invoice; a revision has its
  own `id` and `number` (`...-R2`), so it gets a different token.
- `verify_url` is the public endpoint URL with `?token=<verify_token>`; the app
  can render a QR code from it client-side (no server QR image endpoint).
- The secret is auto-generated lazily on first token use with
  `bin2hex(random_bytes(32))` into option `azin_verify_secret` (autoload `no`).
  It is never returned by any endpoint. Rotating it (delete the option) makes
  every old QR/token invalid until the app re-reads invoices.
- `verify_url`/`verify_token` are **not** written to `meta_json`: values sent
  back by a client inside `meta` are stripped on create/update/revise. Only
  computed on read.
- Drafts and superseded revisions get no verify fields. An issued **old
  revision** still verifies with its own previously issued token and reports
  `is_current:false`.

### `GET /verify/invoice/{id}?token=<token>` — **public**, IP rate-limited

No auth header. Limit 120 requests / 10 min per `REMOTE_ADDR` → `429
azin_rate_limited` + `Retry-After`.

`200` (minimal document data only):
```json
{
  "ok": true, "id": 12, "number": "AZ-20261224-0012", "revision": 1,
  "is_current": true, "issued_at": "2026-12-24T10:00:00+00:00",
  "total": 840000, "currency": "IRT", "status": "issued",
  "brand_name": "ایران اتصال", "order_status": "pending"
}
```
`order_status` is the status of the latest order for that invoice revision
(`null` when none). **Never returned:** customer name/phone/address, items,
notes, user id, meta, PDF URL, tokens. Unknown invoice, draft, missing/invalid
token and token-for-another-invoice all return the same
`404 azin_verify_not_found` (no existence oracle). Tokens are compared with
`hash_equals`.

## 5. Versioned price lists (admin import, preview, publish, rollback)

### Precedence and additive catalog fields

`GET /catalog?brand=<slug>` serves the brand's **published DB version** when one
exists, otherwise the bundled `data/catalog.<brand>.json` (or `empty_catalog`
for a known brand without a file). Bundled files are **never written** by
imports. `GET /brands` and `/app/config` compute summaries from the same active
catalog. After rollback, the brand falls back to the bundled file (or `404` for a
brand that exists only in the DB).

Additive fields on `/catalog` and on each `/brands` item's `catalog` summary
(and `/app/config.catalog`):
`price_version_id` (`int|null`), `active_source` (`"db"|"bundled"`),
`effective_from` (`"YYYY-MM-DD"|null`), `price_valid_until`,
`published_at` (`ISO|null`). Existing fields/shape are unchanged.
All existing brand/catalog tests still pass (verified by unit harness for
helpers; live tests not run).

### Table `{$prefix}azin_price_versions`

`id`, `brand_slug`, `version`, `list_no`, `source_date`, `effective_from DATE
NULL`, `price_valid_until DATE NULL`, `status draft|published|archived`,
`payload LONGTEXT` (JSON: `rows`, `catalog`, `detected`, `warnings`, `summary`,
`context`, and (since V3-15) `size_review`; every `rows[]` entry also carries
`size_info`), `source_name`, `source_sha256` (SHA-256 of the raw source bytes or
text), `parent_version` (published version at creation time, or `""`),
`created_by`, `created_at`, `published_at`; `UNIQUE(brand_slug, version)`,
indexes `(brand_slug,status)`, `created_at`. A version's content is immutable
after creation; a new upload creates a new version. Delete drafts/archived only.

### Version object (`GET /admin/price-versions`, create/publish/rollback responses)
```json
{
  "id": 5, "brand_slug": "iran-ettehad", "version": "PL1405-08",
  "list_no": "PL1405-08", "source_date": "1405/08/10",
  "effective_from": "2026-12-24", "price_valid_until": "2027-01-24",
  "status": "draft", "is_active": false,
  "source_name": "list.xlsx", "source_sha256": "<64-hex>",
  "parent_version": "PL1405-02",
  "created_by": 1, "created_at": "2026-12-24T10:00:00+00:00", "published_at": null,
  "summary": {"rows": 167, "categories": 11, "variants": 167, "changed": 0, "added": 0, "removed": 0, "size_needs_review": 0, "size_auto_mapped": 0}
}
```
The list payload is not returned; use `/catalog?brand=` for the active catalog.
`size_needs_review` / `size_auto_mapped` are additive (0 for legacy versions).

### Routes (all admin-only: `403 azin_forbidden` for customers/anonymous)

| Route | Purpose |
|---|---|
| `POST /admin/price-versions/preview` | Dry-run. JSON body or multipart. Returns `200 {ok, brand, errors[], warnings[], detected, summary, changed_prices[], first_rows[], size_review}`. Never writes. |
| `POST /admin/price-versions` | Create draft (or `publish:true`). JSON or multipart. `201 {ok, version, published}`. |
| `GET /admin/price-versions?brand=` | List newest first: `{items:[<version>], total, brand, active:<version>|null}` (≤100). |
| `POST /admin/price-versions/{id}/publish` | Archive previous published version of the brand and publish this one. `200 {ok, version, archived_version_id}` (idempotent if already published). |
| `POST /admin/price-versions/{id}/rollback` | Only a published version; archives it → brand falls back to bundled. `200 {ok, version, published_version:null, active_source:"bundled"}`. Not published → `409 azin_price_version_not_published`. |
| `DELETE /admin/price-versions/{id}` | Draft/archived only → `200 {success:true}`. Published → `409 azin_price_version_active`. |
| `GET admin-post.php?action=azin_price_version_csv&version_id=<id>&_wpnonce=<nonce>` | Admin-only CSV download of a stored version (raw + normalised size + review flags; long format). Nonce action `azin_price_version_csv_<id>`; see «Size normalisation» below. Not a REST route. |

Create body (JSON) / multipart fields: `brand` (required; `[a-z0-9_-]{1,40}`
after sanitising; unknown slugs are allowed, e.g. test brand `zz-test`),
`version` (required for create, ≤64, unique per brand), `list_no`, `source_date`,
`effective_from`, `price_valid_until` (`YYYY-MM-DD`, both optional; start must
not be after end), `title` (optional catalog title for a new brand), `brand_name`,
`source_name` (provenance label; defaults to the file name or `pasted-text.csv`),
`publish` (bool), `text_payload` (CSV text; wins over a file), and/or a file in
multipart field `file` or `price_file` (max **5 MB**, max **5000** data rows,
**80** columns, **500** categories). `source_sha256` is always computed
server-side from the raw bytes/text.

Errors: `400 azin_invalid_input` (missing brand/version, bad dates),
`400 azin_import_empty|azin_import_missing|azin_import_too_large|
azin_import_too_many_rows|azin_import_too_many_columns|azin_import_file_unsupported|
azin_xlsx_invalid|azin_xlsx_unsupported|azin_import_parse_failed`,
`400 azin_pdf_import_unsupported` (raw PDF binary; see below),
`400 azin_price_version_invalid` with `data.errors[]`,
`409 azin_price_version_exists`, `404 azin_price_version_not_found`,
`409 azin_price_version_active|azin_price_version_not_published`,
`500 azin_server_error`.

**Preview response example:**
```json
{
  "ok": true, "brand": "iran-ettehad",
  "errors": [], "warnings": [],
  "detected": {"format":"xlsx","source_name":"list.xlsx","bytes":20431,
    "sheet":"Sheet1","mode":"wide","row_count":167,
    "headers":["category_id","..."],"columns":{"category_id":0,"variant_id":1,"size":2,"price":3,"price_light":4},
    "price_columns":[{"header":"price_light","label":"light","generic":false}],
    "unknown_columns":[]},
  "summary": {"rows":167,"categories":11,"variants":167,"changed":4,"added":0,"removed":0,"changed_prices":6,
    "size_needs_review":1,"size_auto_mapped":166,"size_ambiguous":0,"size_out_of_catalog":1,"size_needs_confirmation":0},
  "size_review": {
    "reference": {"engine":"php-size-1","available":true,"schema":"azin.size_reference.v1","generated_at":"2026-12-24","variants":987,"source":"data/size_reference.json"},
    "summary": {"rows":167,"matched":166,"matched_needs_review":0,"needs_confirmation":0,"ambiguous":0,"out_of_catalog":1,"non_dimensional":0,"unparsed":0,"needs_review":1,"auto_mapped":166,"hybrid":0},
    "flagged": [{"row":9,"category_id":"cap","variant_id":"cap-x","size":"99 mm","size_key":"mm:99","size_kind":"millimetre","review_status":"out_of_catalog","needs_confirmation":false,"auto_mapped":false,"custom":true,"match_type":"","reference_variant_id":"","reference_raw_size":"","flags":["out_of_catalog"]}],
    "flagged_total": 1, "flagged_truncated": false, "warnings_total": 1, "warnings_listed": 1
  },
  "changed_prices": [
    {"category_id":"cap","variant_id":"cap-2","size":"2","price_key":"light","old":45000,"new":47000}
  ],
  "first_rows": [
    {"row":2,"category_id":"cap","variant_id":"cap-2","title":"","size":"2","spec":"","description":"","unit":"عدد","bag_count":1500,"prices":{"light":47000,"heavy":120000}}
  ]
}
```
- `summary.rows` = accepted/normalized source rows; `categories`, `variants` =
  resulting catalog; `changed` = existing variants whose price map changed;
  `added`/`removed` = variants vs the diff base (active DB catalog, else bundled);
  `changed_prices` = price-level diff count (list is capped at 500 entries; includes
  `old:null` for added prices and `new:null` for removed prices/variants).
  Additive size counts: `size_needs_review`, `size_auto_mapped`,
  `size_ambiguous`, `size_out_of_catalog`, `size_needs_confirmation`.
- `warnings`: `{row,column,code,message}` (`unknown_column`,
  `category_title_defaulted`, `unit_defaulted`, plus the size warnings described
  in «Size normalisation»); `errors`: same shape with codes listed below. A
  preview with errors is still HTTP 200 with `ok:false`;
  `POST /admin/price-versions` with errors is `400 azin_price_version_invalid`.
- Each `first_rows[]` entry and every persisted `rows[]` entry additionally
  carries `size_info` (schema in «Size normalisation»); this is additive, the
  existing row keys are unchanged. `size` stays the raw text.

### Accepted import format

**CSV/text:** UTF-8 (BOM stripped), UTF-16 BOM converted, Windows-1256 fallback;
delimiter auto-detected among `,` `;` Tab `|`; quoted fields and embedded
newlines supported; first non-empty record is the header. **XLSX:** first
worksheet of the workbook (shared strings, inline strings, cached formula
values, sparse cells); no macros/formulas are evaluated; ZIP/XML sizes, rows,
columns and shared-string count are capped; XML with DOCTYPE/ENTITY is rejected.
Only text/integers are read; dates are not interpreted. **PDF:** raw PDF binary
upload is rejected with `400 azin_pdf_import_unsupported`; copy the PDF table
and paste it as CSV text into `text_payload` (or save as CSV/XLSX). There is no
PDF table extraction server-side.

**Wide format (one row = one variant, price columns inline):**
```csv
category_id,category_title,variant_id,title,size,spec,description,unit,bag_count,price_light,price_heavy
cap,کپ (CAP),cap-2,کپ ۲ اینچ,2,SCH40,توضیح,عدد,1500,"۴۷٬۰۰۰",120000
```
**Long format (one row = one variant+price; columns `price_key`, optional
`price_label`, `price`):**
```csv
category_id,variant_id,size,price_key,price_label,price
cap,cap-2,2,light,سبک,47000
cap,cap-2,2,heavy,سنگین,120000
```
Do not mix `price_key` with `price_*` columns (`mixed_price_format`).

| Canonical | Required | Accepted header aliases (case/ZWNJ/punctuation-insensitive) |
|---|---|---|
| `category_id` | yes | `category_id`, `category`, `cat_id`, `کد دسته`, `شناسه دسته`, `کد گروه`, `گروه`, `دسته بندی` |
| `category_title` | no | `category_title`, `category_name`, `نام دسته`, `عنوان دسته`, `نام گروه` |
| `variant_id` | yes | `variant_id`, `variant`, `product_code`, `sku`, `code`, `id`, `کد کالا`, `کد محصول`, `کد واریانت`, `کد` |
| `size` | yes | `size`, `اندازه`, `سایز`, `قطر`, `قطر اسمی` |
| `title` | no | `title`, `product_name`, `name`, `نام کالا`, `نام محصول`, `عنوان کالا` |
| `spec` | no | `spec`, `specification`, `مشخصات`, `مشخصات فنی`, `استاندارد`, `رده`, `نوع` |
| `description` | no | `description`, `توضیحات`, `توضیح`, `شرح`, `شرح کالا` |
| `unit` | no | `unit`, `واحد`, `واحد فروش` (defaults to `عدد`, or the base category unit) |
| `bag_count` | no | `bag_count`, `تعداد در بسته`, `تعداد بسته`, `تعداد در کارتن` |
| `price` | price* | `price`, `unit_price`, `قیمت`, `قیمت واحد`, `قیمت فروش`, `مبلغ` |
| `price_key`/`price_label` | long only | `price_key`, `کلید قیمت`, `ستون قیمت` / `price_label`, `عنوان قیمت` |
| price columns | price* | `price_<key>` (`price_light` → key `light`), or `قیمت <label>` (`قیمت سبک` → label `سبک`) |

Header matching lowercases ASCII, converts Arabic ي/ك/ة, removes ZWNJ/diacritics/
punctuation and collapses whitespace. Duplicate canonical headers →
`duplicate_header`. Unknown headers are ignored with an `unknown_column` warning.

**Price-column key resolution** (for a category):
- `price_light`/`price heavy` with an ASCII suffix: use an existing base column
  key/hint if present, otherwise the suffix itself.
- `قیمت سبک`: if the base category has a column with that label (`سبک`), reuse its
  key (`light`); otherwise a generated key (`p1`, `p2`, ... in column order).
- generic `price`/`قیمت`: if the base category has exactly one column and no
  specific price columns were supplied, reuse that key (e.g. `unit_price`);
  otherwise use `unit_price`. It replaces the variant's price map; old price
  keys absent from the new map show as removed prices in the diff.
- long format: `price_key` must match `[a-z][a-z0-9_]{0,39}`; labels come from
  `price_label`, else the base column label, else the key.

**Row rules / validation:**
- `category_id`/`variant_id`: lowercased ASCII `[a-z0-9][a-z0-9._-]*` (≤64 chars
  each; anything else is an error, not silently stripped).
- `size` required, non-empty, ≤100 chars; kept verbatim (`2/5`, `2"`, `25 mm`).
  The PHP size engine only adds `size_info` metadata (canonical key/kind/review
  flags); it never rewrites `size` or blocks the row (see «Size normalisation»).
  `unit` optional, ≤50 chars; defaults to `عدد`; must be consistent within a
  category (`inconsistent_unit`).
- `title` ≤190, `spec` ≤500, `description` ≤1000, `category_title` ≤190,
  `price_label` ≤100 (`field_too_long`). `bag_count` must be a non-negative
  integer (`invalid_bag_count`).
- **Prices must be plain non-negative integers in Tomans**: Persian/Arabic digits
  and correctly grouped thousands separators (`,` or `٬`) are accepted; `47000.0`
  and Excel `4.7E+4` are accepted; negatives, fractions, decimal commas
  (`47000,5`), currency words, empty cells and values > 9,000,000,000,000,000
  are rejected. Row errors: `invalid_price`, `missing_price`.
- Wide duplicate `(category_id, variant_id)` → `duplicate_variant`
  (row points at the second occurrence). Long duplicate `(variant, price_key)` →
  `duplicate_price`; long rows for one variant must agree on size/title
  (`inconsistent_variant`).
- Category title: first non-empty `category_title`; else base category title;
  else `category_id` (+ `category_title_defaulted` warning). Existing base
  category metadata (`title_en`, `group`, `description`, `pack_unit`), existing
  variant attributes not supplied (e.g. `code`, `length`, `bag_count`) and base
  columns are preserved for matching ids. A variant absent from the import is
  **removed** from the resulting catalog (the import is a complete list for the
  brand/category rows it contains).
- Row-level errors do not abort parsing; they are all returned. If any exist the
  resulting catalog is discarded (preview `ok:false`; create rejected).

### Size normalisation (PHP size engine) — V3-15 / T2.3d

CSV, XLSX and pasted-CSV imports pass every accepted row through the PHP size
engine (`includes/class-azin-size.php`). It is a port of the Dart parser and
matcher semantics, backed by the shared reference
`docs/catalog/size_reference.json` embedded byte-identically at plugin
`data/size_reference.json` (`schema=azin.size_reference.v1`, `generated_at=2026-12-24`,
987 variants, 3 brands, 306 globally distinct raw sizes, 978
category-size groups). The raw `size` cell is still stored verbatim in
`rows[].size` and in the catalog variant `size`; normalisation is additive
metadata only.

Evidence in the pure harness (`scripts/php-unit/run.php`): the PHP parser
reproduces all 987 reference rows' `normalized_key`, `kind`,
`measurement_type`, `confidence`/`confidence_label`,
`status`/`flags` and `parts`/`range_to_parts` with **0 mismatches**, and the
embedded file's SHA-256 equals the docs snapshot. Live WordPress runtime is
not covered by that harness (see the end of this section).

**`size_info` (on every accepted `rows[]` and on `first_rows[]`):**

| Field | Meaning |
|---|---|
| `raw` | Cleaned raw size cell (same string as `size`). Never rewritten. |
| `normalized` | Light-normalised text used for parsing (e.g. `۲۵ میلی‌متر` → `25 میلی متر`). |
| `key` | Canonical key. mm-canonical for dimensions (`mm:25.4` for `1"`), `dn:25` for explicit DN, `branch:2`, `thread:m10`, `model:*`, `text:*`, `range[..]`, or `unknown:*`. |
| `kind` | `nominal_inch`, `millimetre`, `centimetre`, `fraction`, `combo`, `range`, `thread`, `branch_count`, `model_or_text`, `unknown`; PHP extension `nominal_dn` for explicit `DN25`; `ambiguous` when there are multiple readings. |
| `unit`, `value`, `value_mm` | Primary part's unit/value. `value_mm` is **mathematical only** (inch×25.4, cm×10); `null` when not applicable (DN, threads, non-dimensional). |
| `hybrid` | `true` when the preferred reading mixes non-thread units (`mixed_unit_combo`), e.g. `20*1/2"` = 20 mm × 1/2 in. |
| `measurement_type` | `nominal_size_as_printed`, `length_or_dimension`, `thread_size`, `branch_count`, `range_envelope`, `model_or_non_dimensional`, `unknown`. |
| `confidence`, `confidence_label` | Parser confidence only (0–1; high≥0.8, medium≥0.6, low otherwise) — not a commercial/standard confidence. |
| `ambiguous`, `ambiguity_note`, `candidates[]`, `candidates_truncated` | Multiple plausible readings (up to 8 shown; each `{key,kind,unit,value,value_mm,confidence,reason}`). Ambiguous input is never resolved or mapped automatically. |
| `parts[]`, `range_to_parts[]`, `qualifiers[]` | Parsed parts (`text,value,unit,value_mm,explicit_unit,source_kind`, optional `orientation,is_thread,thread,kind_hint`), range endpoints, and parenthetical qualifiers (`branchCount`, `length` with mm value, `series`). |
| `match` | `null` or `{type,score,auto_mapped,needs_confirmation,reason,match_count,reference,variant_mismatch?}`. `reference` is the compact shared-reference row (`brand_id,category_id,category_title,variant_id,variant_code,raw_size,normalized_key,kind,measurement_type,status,confidence,confidence_label,flags,dn,nps,od,standard_reference,source_ref`). |
| `review_status` | `matched`, `matched_needs_review`, `needs_confirmation`, `ambiguous`, `out_of_catalog`, `non_dimensional`, `unparsed`. |
| `needs_review`, `needs_confirmation`, `auto_mapped`, `custom` | `needs_review = review_status !== matched`; `custom = review_status === out_of_catalog`; `auto_mapped` is true only for `exact_raw`/`exact_normalized`; `needs_confirmation` is true only for `needs_confirmation` rows. |
| `flags[]` | Sorted review tags: parse/reference flags plus import tags such as `out_of_catalog`, `unit_conversion_math_only`, `near_nominal_heuristic`, `range_cover_confirmation`, `reference_row_needs_review`, `variant_reference_raw_size_mismatch`, `brand_not_in_reference`, `category_not_in_reference`, `dn_designation`, `nps_designation`. |
| `reference_available` | Whether the row's brand+category exists in the shared reference. |
| `standard` | `{dn,nps,od,reference,equivalence_claim}`. `equivalence_claim` is always `"none"`. Reference rows keep `dn/nps/od="unknown"` and `reference="not stated in the extracted catalog; DN/NPS/OD need source-PDF confirmation"`. |

**Match tiers (import safety; stricter than the Dart search query):**

- `exact_raw` — same raw string after light normalisation in the same
  brand+category → `matched` (`matched_needs_review` when the reference row
  itself is flagged, e.g. range/thread/length); `auto_mapped=true`.
- `exact_normalized` — same canonical key and same units (e.g. `25 mm` vs raw
  `25`, `NPS 1` vs `1"`, `2.5"` vs `2/5` in Iran Ettehad); symmetric
  qualifier/orientation compatibility; `auto_mapped=true`.
- `unit_conversion` — same mathematical mm value with different units
  (`25.4 mm` vs `1"`, `2.54cm` vs `1"`); `needs_confirmation=true`,
  `auto_mapped=false`, flag `unit_conversion_math_only`, reason explicitly
  says conversion only, not a commercial/standard equivalence.
- `near_nominal` — mm/cm query vs an inch reference row within 0.5 mm per part
  (e.g. `25 mm` → `1"`); `needs_confirmation=true`, `auto_mapped=false`, flag
  `near_nominal_heuristic`.
- `range_cover` — an unlisted point inside a listed range row (e.g. `5"*2"`
  inside `5"*1" تا 5"*4"`); `needs_confirmation=true`, `auto_mapped=false`.
- No other tier: no fuzzy matching, no numeric-similarity match, no
  cross-brand/cross-category substitution. Branch counts (`2b`) match only an
  exact raw row, never another row's `(Nb)` qualifier. For non-`exact_raw`
  tiers, qualifiers and orientations must match symmetrically, so plain `1/2"`
  is **not** auto-mapped to `1/2" (طول توپیچ 25mm)` and an unqualified oriented
  combo is **not** mapped to a `(طرح B)` row. Combo order is significant.
- Ambiguous input → `review_status=ambiguous`, `match=null`. No reference for
  the brand/category → `out_of_catalog` plus `brand_not_in_reference` /
  `category_not_in_reference`. If the row's `variant_id` exists in the
  reference group but its reference size differs (different key/qualifier/
  orientation), `variant_reference_raw_size_mismatch` is added.

**PHP-only DN / NPS handling:** an explicit printed `DN25` / `DN 25` / `dn-25`
parses as `kind=nominal_dn`, `key=dn:25`, `value=25`, `value_mm=null`,
`standard.dn="DN25"`, flag `dn_designation`; it is never converted to
`mm:25`/`mm:25.4` or an inch/NPS size and, since the reference has no DN rows,
it is flagged `out_of_catalog` (review). `NPS 1` is read as nominal inch 1
(`mm:25.4` mathematically), `standard.nps="NPS 1"`, flag `nps_designation`; it
never asserts a DN equivalence. OD is always `unknown`. Only an explicit
printed DN/NPS designation is echoed; all reference matches keep
`dn/nps/od="unknown"` and `equivalence_claim="none"`.

**Preview/create additions (all additive):**

- `summary` gains `size_needs_review`, `size_auto_mapped`, `size_ambiguous`,
  `size_out_of_catalog`, `size_needs_confirmation` (also stored in the payload;
  version-object `summary` exposes `size_needs_review` and `size_auto_mapped`,
  defaulting to 0 for legacy versions).
- Top-level `size_review`:
  `{reference:{engine,available,schema,generated_at,variants,counts,brands,source,notice,source_of_truth},
  summary:{rows,matched,matched_needs_review,needs_confirmation,ambiguous,out_of_catalog,non_dimensional,unparsed,needs_review,auto_mapped,hybrid},
  flagged:[{row,category_id,variant_id,size,size_key,size_kind,review_status,needs_confirmation,auto_mapped,custom,match_type,reference_variant_id,reference_raw_size,flags}],
  flagged_total,flagged_truncated,warnings_total,warnings_listed}`.
  `flagged` lists up to 100 rows; counts cover all accepted rows. Counts are
  per accepted input row (long-format rows repeat per price key).
- Size warnings are appended to `warnings[]` as `{row,column:"size",code,message}`
  (at most 200 listed; `warnings_total`/`warnings_listed` give the exact
  numbers): `size_ambiguous`, `size_needs_confirmation`, `size_out_of_catalog`,
  `size_needs_review`, `size_non_dimensional`, `size_unparsed`; plus one
  `size_reference_unavailable` (row 0) when the embedded reference cannot be
  loaded. **Size warnings never block an import**: `ok:true`, raw sizes are
  kept, and rows still become catalog variants. Existing warnings/errors are
  unchanged.
- The version payload (create) persists `rows[].size_info`, `size_review` and
  the extended `summary`. **No DB/schema migration is required**
  (`payload` is JSON; DB version stays `2.3.0`, plugin header stays `2.0.0`).
  `/catalog` is unchanged: catalog variants do **not** carry `size_info`, and
  `size` stays raw. Legacy payloads (no `size_info`/`size_review`) still
  preview/list; export recomputes their metadata on the fly.
  Measured footprint in the pure harness (PHP 8.3.14): a 5000-row,
  2-price-column import yields an **8.42 MB** payload JSON, about **72 MB**
  peak PHP memory and **~3.1 s** plan time (WordPress/admin overhead is
  additional; lower `memory_limit` hosts may need to split very large lists).

**CSV export (admin-only, long format):**
`GET admin-post.php?action=azin_price_version_csv&version_id=<id>&_wpnonce=<nonce>`
— nonce action `azin_price_version_csv_<id>`, `manage_options`, no-store.
Response: UTF-8 CSV attachment with BOM, ASCII filename
`azin-price-version-<brand>-<version>-<id>.csv`. One row per variant × price
key (long format) so exports can be re-imported. Header (32 columns):

```
category_id,category_title,variant_id,title,size,size_normalized_text,size_key,size_kind,size_unit,size_value_mm,size_measurement_type,size_hybrid,size_match_type,size_review_status,size_needs_review,size_needs_confirmation,size_auto_mapped,size_custom,size_flags,size_reference_variant_id,size_reference_raw,size_dn,size_nps,size_od,size_standard_reference,unit,bag_count,spec,description,price_key,price_label,price
```

- `size` is raw; `size_normalized_text`/`size_key`/`size_kind`/… describe the
  normalisation; `size_flags` is `|`-joined; booleans are `1`/`0`; null prices
  are `*`; `size_value_mm` is the mathematical value only; `size_dn/nps/od` are
  `unknown` unless explicitly printed (`DN25`, `NPS 1`).
- The `size_*` headers are recognised by the importer and ignored (`size` is
  always recomputed), so re-importing an export yields the same catalog
  (tested: CSV- and XLSX-derived exports are byte-identical; round-trip
  categories equal, `*` null prices preserved, no `unknown_column` warnings).
- Formula-like text cells (`=`, `+`, `-`, `@`, tab, CR at the start) are
  prefixed with `'` (spreadsheet-injection guard), so such text is
  intentionally not round-tripped verbatim.
- Legacy payloads without `rows[].size_info` are analysed on the fly; the
  export is byte-identical to a freshly normalised payload. Row count is
  sum(price keys per variant); re-import still obeys the 5000-row cap.
- The export builder (`Azin_Price_Versions::build_export_csv`) and headers are
  pure and unit-tested. **Not covered by the pure harness:** admin-post
  dispatch/nonce, download headers, admin UI rendering and live WordPress E2E.
  The admin table links to the export via `Azin_Price_Versions::export_url()`;
  the hook is registered in `Azin_Admin::init()` as
  `admin_post_azin_price_version_csv`.

### Publish / rollback semantics

- `publish`: inside a transaction, locks all version rows for the brand
  (`SELECT ... FOR UPDATE`), archives the previous `published` row, sets the
  target `published` and `published_at = now`. Guarantees at most one published
  row per brand even under concurrent publishes. Publishing a draft/archived
  version is allowed; re-publishing an already published version is a no-op
  `200`.
- **`rollback` means "deactivate this published version and fall back to the
  bundled catalog"** — it does *not* automatically restore an older DB version.
  (To roll back to an older DB list, publish that archived version again.)
  The row becomes `archived` and may then be deleted.
- For a brand that exists only in the DB (e.g. test brand `zz-test-...`),
  rollback makes `/catalog?brand=` return `404 azin_brand_not_found` and removes
  it from `/brands`; for bundled brands the bundled JSON is served again.
- Deleting a published row is refused; rollback first.
- Parent chain: `parent_version` = published version string at creation time
  (informational; no data mutation).

### Admin UI (Settings → پیش‌فاکتور آذین → «نسخه‌های لیست قیمت»)

The section (rendered by `Azin_Price_Versions::render_admin_section()`, called
from `class-azin-admin.php`) has: brand (datalist of known + DB brands), version,
list no, source date, effective dates, title/brand name, CSV/XLSX upload,
CSV paste textarea, `publish` checkbox, **پیش‌نمایش (dry-run)** and **ایجاد نسخه**
buttons. Preview/validation results are kept in a per-user transient for 15
minutes and shown on the page (errors with row/column, warnings, summary,
changed prices, first normalized rows), so a preview is not persisted. The
versions table shows status, source/SHA-256 prefix, parent, counts, timestamps
and per-row **انتشار / بازگشت (rollback) / حذف** buttons. All admin-post actions
check `manage_options` + per-form/per-row-action nonces; all output is escaped;
secrets are never printed. REST and admin UI share the same service methods.
The section's HTML was not rendered in a live WordPress instance in this
working session (no live calls); PHP lint + pure unit tests only.

**Example (curl, placeholder host/key):**
```bash
curl -sS -X POST "https://<site>/wp-json/azin/v1/admin/price-versions/preview" \
  -H "Authorization: Bearer $WPCC_KEY" -H "Content-Type: application/json" \
  -d '{"brand":"iran-ettehad","version":"PL1405-08","text_payload":"category_id,variant_id,size,price\ncap,cap-2,2,47000"}'
```
```bash
curl -sS -X POST "https://<site>/wp-json/azin/v1/admin/price-versions" \
  -H "Authorization: Bearer $WPCC_KEY" -H "Content-Type: application/json" \
  -d '{"brand":"iran-ettehad","version":"PL1405-08","list_no":"PL1405-08","source_date":"1405/08/10","text_payload":"..."}'
curl -sS -X POST "https://<site>/wp-json/azin/v1/admin/price-versions/5/publish" \
  -H "Authorization: Bearer $WPCC_KEY"
curl -sS -X POST "https://<site>/wp-json/azin/v1/admin/price-versions/5/rollback" \
  -H "Authorization: Bearer $WPCC_KEY"
```

## 6. Pluggable SMS provider

No vendor HTTP call is built into the plugin. Settings (option `azin_settings`,
defaults in `config.php`, admin under «کانال‌های ارسال کد»):

| Key | Default | Notes |
|---|---|---|
| `otp_sms_enabled` | `false` | Opt-in. If false → `sms:"disabled"` and provider is not called. |
| `otp_sms_provider` | `""` | Free label (sanitized slug ≤40) passed in context; not used for routing. |
| `otp_sms_sender` | `""` | Line/number label (≤50) passed in context. |
| `otp_sms_api_key` | `""` | Stored server-side; masked in admin (`mask_secret`), empty password input keeps existing value, `otp_sms_api_key_clear` removes it; never returned by API and redacted from stored provider errors. |

**Attach a provider** via filter `azin_sms_provider` returning an object with
`send($mobile, $text, $context)`:

```php
add_filter( 'azin_sms_provider', function ( $provider ) {
    return new My_SMS_Provider(); // implements send( string $mobile, string $text, array $context )
} );

class My_SMS_Provider {
    public function send( $mobile, $text, $context ) {
        $settings = Azin_Config::get_settings();
        // ... call your vendor with $settings['otp_sms_api_key'], $settings['otp_sms_sender'] ...
        return array( 'ok' => true, 'detail' => 'message id 42' ); // or array('ok'=>false,'detail'=>'...') / WP_Error
    }
}
```
- `send()` must return `array{ok:bool, detail:string}` or `WP_Error`. It is
  called synchronously inside the OTP request; the provider is responsible for
  its own HTTP timeouts/retries and must not print or log the API key.
- `$context = ['type'=>'otp','code'=>$code,'name'=>$name,'expires_at'=>UTC MySQL,
  'sender'=>$sender,'provider'=>$provider_label]`. The API key is **not** in
  `$context`; read it from `Azin_Config::get_settings()['otp_sms_api_key']`.
  The provider receives the OTP code (required to send it) — keep logs clean.
- Statuses: `sent` (provider returned `ok:true`), `failed` (WP_Error, exception
  caught, `ok:false`, invalid return), `disabled` (`otp_sms_enabled` false **or**
  no provider object attached — enabled-without-provider is reported as
  `disabled`, not `failed`). A failure never blocks email/Telegram/admin panel.
- `POST /auth/request-code` `delivery` object now has four keys:
  `{"email":"sent|failed|disabled","telegram":"...","sms":"sent|failed|disabled","admin_panel":"available"}`.
  `message` includes «پیامک» when the SMS channel was sent. Old clients that
  ignore the extra `sms` key keep working.
- `delivery_status` on the OTP row stores the full per-channel result including
  SMS (detail is control-char-stripped, truncated, key-redacted); admin OTP
  table shows an «پیامک» line. `/auth/request-code` never returns the code,
  provider errors, recipient lists or the key.
- Admin shows whether a provider object is currently attached. Nothing is sent
  to any vendor by this repository.
- Example test double: `scripts/php-unit/run.php` (`Azin_Test_SMS_Provider`).

## 7. Migration / rollback

Schema additions use `dbDelta` on activation/maybe_upgrade; DB version stays
`2.0.0` (not deployed yet). No existing rows need backfilling. See
`docs/MIGRATION_V2.md` for the ordered deploy/verification/rollback checklist
and `docs/backend-v2-report.md` for the evidence/limitations of this change.

## 8. Test scripts (status)

- `scripts/php-unit/run.php` — pure-PHP harness (no WordPress) run locally:
  **335 assertions pass, 0 fail** with PHP 8.3.14
  (`php -d extension_dir=<ext> -d extension=zip scripts/php-unit/run.php`) —
  rounding, price normalisation, size/unit validation, header aliases,
  CSV/XLSX parsing, plan/diff/catalog, PDF rejection, long format, no-price
  `*`, SMS provider states, verify tokens/meta, price-list snapshot meta from
  bundled + DB versions, reports/lab, V3 update manifest, and (V3-15) 137
  assertions for the PHP size engine: 987-row shared-reference parity and
  987-row self-analysis (846 `matched`, 140 `matched_needs_review`, 1
  `ambiguous`; 986 rows auto-map to their own variant), parser
  grammar (metric, inch, cm, fractions/mixed, Persian words/digits, ranges,
  hybrid combos, threads, branch counts, qualifiers/orientations, DN/NPS),
  no-false-equivalence analysis (exact/convert/near/range/ambiguous/custom),
  CSV↔XLSX metadata parity, import-plan `size_info`/`size_review`/warnings,
  legacy-import compatibility and CSV export/round-trip. The pre-existing
  `Azin_Test_WPDB::$insert_id` undefined-property notice in the harness stub is
  unrelated to this work. See report for exact command.
- `scripts/backend-test-v2.mjs` — live black-box test, **written but NOT run**
  (requires deployed 2.0.0 and lead approval). It uses two throwaway OTP users,
  one throwaway brand `zz-test-<runId>`, and cleans up via admin API + WPCC SQL
  (if WPCC `db/query` accepts writes). Because issued invoices cannot be deleted
  through the API, the issued-invoice group is skipped (exit code 2) when WPCC
  is read-only; set `AZIN_V2_ALLOW_ISSUED_LEFTOVERS=1` to force it (leftovers
  then reported). It does not modify settings or touch real catalogs.
- `scripts/backend-test.mjs` — legacy v1 script; only the health version and
  OTP `delivery` object assertions were refreshed. It still contains stale
  pre-v2 expectations (mutable issued invoices, client numbers, PDF deletion,
  etc.) and must not be treated as v2 evidence.


## Custom sizes (off-catalog)

- `POST /custom-sizes` (کاربر): ثبت سایز سفارشی از روی `CustomSize.toJson()`؛ وضعیت همیشه `pending_review` ذخیره می‌شود؛ `is_official_catalog_product=false` و `catalog_variant_id=null` همیشه.
- `GET /custom-sizes` (کاربر: فقط خودش؛ مدیر: همه، با فیلتر `user_id`/`status`/`per_page`/`offset`) و `GET /custom-sizes/{id}` (مالک یا مدیر؛ غیرمالک 404).
- `POST|PATCH /admin/custom-sizes/{id}` (فقط مدیر): تغییر `status` (`pending_review`/`approved`/`rejected`)، `review_note`، `admin_note`؛ در تأیید/رد، `reviewed_by` و `reviewed_at` توسط سرور ثبت می‌شود.
- هر ورودی نیازمند `original_input` و `note` است؛ ورودی ابهام‌دار بدون `selected_candidate_index` رد می‌شود (بدون حدس خودکار). مقادیر عددی باید مثبت باشند.

## Custom sizes (off-catalog)

- `POST /custom-sizes` (کاربر): ثبت سایز سفارشی از روی `CustomSize.toJson()`؛ وضعیت همیشه `pending_review` ذخیره می‌شود؛ `is_official_catalog_product=false` و `catalog_variant_id=null` همیشه.
- `GET /custom-sizes` (کاربر: فقط خودش؛ مدیر: همه، با فیلتر `user_id`/`status`/`per_page`/`offset`) و `GET /custom-sizes/{id}` (مالک یا مدیر؛ غیرمالک 404).
- `POST|PATCH /admin/custom-sizes/{id}` (فقط مدیر): تغییر `status` (`pending_review`/`approved`/`rejected`)، `review_note`، `admin_note`؛ در تأیید/رد، `reviewed_by` و `reviewed_at` توسط سرور ثبت می‌شود.
- هر ورودی نیازمند `original_input` و `note` است؛ ورودی ابهام‌دار بدون `selected_candidate_index` رد می‌شود (بدون حدس خودکار). مقادیر عددی باید مثبت باشند.

## Report status history (audit events)

- هر گزارش کاربر رویدادهای تغییر وضعیت/ویرایش/انتقال به آزمایشگاه را در جدول `wp_azin_report_events` نگه می‌دارد (DB schema `2.2.0`).
- `POST /reports` (کاربر): رکورد `created` با `actor_type=user`، `from_status=""`، `to_status="new"` ثبت می‌کند.
- `POST|PATCH /admin/reports/{id}` (مدیر): اگر فیلدی تغییر کند، رویداد `status_changed` (در تغییر وضعیت) یا `updated` با `from_status`/`to_status`، `note` (یادداشت مدیر) و `meta.changed` (فهرست فیلدهای عوض‌شده) ثبت می‌شود. درخواست بدون تغییر، رویداد نمی‌سازد.
- `POST /admin/reports/{id}/consent-dataset` (مدیر): فقط بار اول که نمونه ساخته می‌شود رویداد `transferred_to_lab` با `meta.sample_id` ثبت می‌شود؛ فراخوانی تکراری رویداد جدید نمی‌سازد.
- `GET /reports/{id}` (مالک یا مدیر): پاسخ شامل `history` است. برای غیرمدیر، `note`، `actor_id` و `meta` حذف/صفر می‌شوند.
- `GET /admin/reports/{id}/events` (فقط مدیر؛ غیرمدیر 403): `{ report_id, items: [ { id, report_id, actor_id, actor_type, action, from_status, to_status, note, meta, created_at } ] }` به ترتیب زمانی. اقدام‌ها: `created`, `updated`, `status_changed`, `transferred_to_lab`.
- پنل مدیر در صفحهٔ جزئیات گزارش جدول `#azin-report-history` را نمایش می‌دهد.

---

# API v4 — multi-model AI gateway (plugin 2.1.0, app 4.0.0)

This section supersedes the v1 description of `POST /ai/extract` and the
remote-AI block of `GET /app/config` where they differ. All old request and
response fields remain valid. Implementation details and live-probe findings:
[`docs/reconstruction/GATEWAY_IMPLEMENTATION.md`](reconstruction/GATEWAY_IMPLEMENTATION.md);
architecture: [`docs/reconstruction/ARCHITECTURE_V4.md`](reconstruction/ARCHITECTURE_V4.md).

## `GET /app/config` — `models.remote_ai` (public)

When disabled only `{"enabled": false}` is returned. When enabled:
```json
{
  "enabled": true,
  "provider": "opencode_go",
  "model": "deepseek-v4.1-flash",
  "fallback_models": ["glm-5.4", "gemini-4-argon"],
  "verifier_model": "gemini-4-argon",
  "verify_threshold": 0.85,
  "max_attempts": 4,
  "models": [
    {"id": "deepseek-v4.1-flash", "label": "DeepSeek V4.1 Flash", "role": "primary", "provider": "opencode_go"},
    {"id": "glm-5.4", "label": "GLM-5.4", "role": "fallback", "provider": "opencode_go"},
    {"id": "gemini-4-argon", "label": "Gemini 4 Argon", "role": "fallback", "provider": "opencode_go"},
    {"id": "glm-5.3-flash", "label": "GLM-5.3 Flash", "role": "optional", "provider": "opencode_go"},
    {"id": "kimi-k3.2-flash", "label": "Kimi K3.2 Flash", "role": "optional", "provider": "opencode_go"},
    {"id": "qwen3.8-max", "label": "Qwen3.8 Max", "role": "optional", "provider": "opencode_go"},
    {"id": "minimax-m3", "label": "MiniMax M3", "role": "optional", "provider": "opencode_go"}
  ]
}
```
The key, session id and upstream URL are never present. Roles: `primary`,
`fallback`, `verifier`, or `optional`. Custom OpenAI-compatible providers get
empty fallback/verifier/allowlist defaults unless configured by the admin.

## `POST /ai/extract` (auth, 20 requests/hour/user)

Request JSON:
```json
{
  "image_base64": "<plain base64 or data: URI>",
  "ocr_text": "<optional; 100k chars max>",
  "hint": "<optional; 500 chars max>",
  "model": "gemini-4-argon",
  "page": 1,
  "total_pages": 3,
  "verify": null
}
```
- `image_base64`: JPEG/PNG/WebP/GIF, magic-byte sniffed; max 8 MB decoded.
- `model`: optional; must be in the server allowlist, otherwise
  `400 azin_ai_model_not_allowed` (`extra.allowed_models`). When omitted the
  configured primary is used. Model selection is per request; no key or URL is
  accepted from the client.
- `page` / `total_pages`: optional integers 1..100; defaults 1/1. Server assigns
  `page` to rows and 1-based `row` order within that page; models are told not
  to invent them.
- `verify`: `null` = auto (run verifier when fallback used or the result is
  suspicious: any row review, warning, IRR, empty items, or confidence below the
  threshold); `true` = force; `false` = skip. Invalid → `400 azin_invalid_input`.
- One rate-limit hit per extraction request, not per upstream model call. The
  request is rejected before any upstream call when over limit.

### Routing and failover
Candidates: requested model (or configured primary) → configured primary if
different → configured fallbacks in order, de-duplicated, capped by
`max_attempts` (default 4). Default chains:
`deepseek-v4.1-flash → glm-5.4 → gemini-4-argon`;
requested Gemini: `gemini-4-argon → deepseek-v4.1-flash → glm-5.4`.
Failover occurs on transport error/timeout, non-2xx, empty content, invalid
JSON, or truncation. One same-model retry with a larger token budget is allowed
when `finish_reason=="length"` and budget permits; it is flagged with
`length_retry:true` in `attempts`. Total upstream budget is ~120 s. Requests
have `set_time_limit(160)` on the WordPress endpoint.

OpenCode payloads are model-aware: `temperature` is omitted for `gemini-*`,
`kimi-*` and `claude-*` (metadata says unsupported); `thinking:{type:"disabled"}`
is sent only to verified GLM/DeepSeek families. Other providers keep the v3
payload shape. This was fixed after a live probe showed Gemini HTTP 400.

### Success response (200)
```json
{
  "engine": "remote",
  "provider": "opencode_go",
  "model": "deepseek-v4.1-flash",
  "requested_model": "deepseek-v4.1-flash",
  "latency_ms": 36709,
  "usage": {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0},
  "raw_output": "<assistant message content, truncated to 32000 chars if needed>",
  "raw_output_truncated": false,
  "gateway": {
    "requested_model": "deepseek-v4.1-flash",
    "used_model": "deepseek-v4.1-flash",
    "fallback_used": false,
    "attempts": [
      {"model": "deepseek-v4.1-flash", "status": "ok", "http_status": 200,
       "latency_ms": 10882, "error": null, "length_retry": false}
    ],
    "verification": {
      "status": "disagreed",
      "model": "gemini-4-argon",
      "latency_ms": 25900,
      "mismatches": [
        {"field": "customer_phone", "primary": "02188776455", "verifier": "02188776655"},
        {"field": "invoice_number", "primary": "0331-1405", "verifier": "1405-0231"}
      ]
    }
  },
  "result": { "...": "see schema below" }
}
```
Attempt statuses: `ok`, `http_error` (`error:"http_<code>"`), `timeout`,
`network`, `empty` (`empty_content`), `invalid_json`, `truncated` (`length`).
Verification statuses: `not_needed`, `agreed`, `agreed_empty`, `disagreed`,
`unavailable` (optional `error: budget|verifier_failed`), `disabled`,
`skipped_same_model`. When verification was required but unavailable/same-model/
disabled, or when it disagrees, all rows and top-level `needs_review` are set to
true and a Persian warning names the mismatched fields. Primary values are
never silently replaced by verifier values. If neither model found rows:
`agreed_empty` + review.

Verification compares normalized: seller/customer name, customer phone
(digits), invoice number (group-order tolerant: `0231-1405` ≡ `1405-0231`),
date, currency, totals (subtotal, discount, tax_percent-derived tax, total,
payable), item count, and per-row code/description/quantity/unit_price/total.

### `result` schema (additive over v3)
```json
{
  "seller_name": null, "seller_phone": null, "seller_address": null,
  "customer_name": null, "customer_phone": null, "customer_address": null,
  "brand": null, "invoice_number": null, "date": null,
  "currency": "IRT|IRR|null", "page": 1, "total_pages": 1,
  "items": [{
    "raw_name": "نام اصلی چاپ‌شده",
    "description": "نام استاندارد/نمایشی",
    "product_code": null, "brand": null, "size": null, "spec": null,
    "quantity": 1, "unit": "عدد", "unit_price": 0, "total": 0,
    "discount": null, "tax": null, "confidence": 0.97,
    "needs_review": false, "page": 1, "row": 1,
    "bbox": {"x": 0.05, "y": 0.29, "w": 0.9, "h": 0.04}
  }],
  "subtotal": null, "discount": null, "discount_type": "amount|percent|null",
  "shipping": null, "tax_percent": null, "total": null, "payable": null,
  "valid_until": null, "notes": null, "warnings": [],
  "confidence": 0.96, "needs_review": true,
  "verification": {"status": "disagreed", "model": "gemini-4-argon", "mismatches": []}
}
```
- `customer_*` are the buyer fields; `seller_*` are the issuer. `brand` is the
  product/header brand as before.
- `raw_name` preserves printed text; `description` is lightly normalized and
  is required (falls back to `raw_name`). Rows with neither are dropped.
- Row `confidence` is 0..1 or null. Missing row confidence forces that row
  into review automatically (with a warning).
- `bbox` is optional normalized `{x,y,w,h}` 0..1 with positive width/height and
  `x+w<=1`, `y+h<=1`; invalid/missing becomes null. The UI must not draw a
  fabricated box.
- Row `discount`/`tax` are Toman amounts only when printed on the row; when
  non-null the row is flagged because the finance engine applies document-level
  discount/tax only.
- Money/quantity validation, IRR preservation, duplicate-row and same-code-
  conflicting-price flags, catalog matching and arithmetic checks remain as in
  v3. Image-only requests (no OCR text) skip OCR-digit grounding; the image is
  primary evidence and per-row confidence/arithmetic/verifier drive review.

### Errors
`400 azin_invalid_input` (bad image/base64/type/size/page/verify),
`400 azin_ai_model_not_allowed` (with `allowed_models`),
`429 azin_rate_limited` (with `retry_after`),
`502 azin_ai_auth_failed` / `azin_ai_rate_limited` / `azin_ai_upstream_error`
(mapped from the last upstream failure; `extra.gateway.attempts` included),
`502` for invalid/empty/truncated model output, `503 azin_ai_not_configured`.
Upstream bodies, keys, session ids and headers are never returned or logged.

## Server settings added (WordPress admin → AI settings)
`remote_ai_fallback_models`, `remote_ai_verifier_model`,
`remote_ai_available_models`, `remote_ai_verify_threshold`,
`remote_ai_max_attempts`. OpenCode defaults are applied only for
`opencode.ai`/`*.opencode.ai`; an explicit stored value (including empty)
wins. `remote_ai_url` must be HTTPS except loopback dev URLs.

## App v4 client behavior (summary)
The Flutter app sends the user-selected allowlisted model (or omits it for the
primary), page/total_pages per image/PDF page, and shows the used/requested
model, fallback warning, verification status and warnings. Each scan can be
resent with another model; previous results/history are retained. Raw output,
normalized output, attempts, images, errors and user edits are saved locally
per user. Image/PDF scanning works without Tesseract when remote AI is enabled.
Per-row raw images are preserved; optional bbox highlights appear only when
the model returned a valid box. Non-scan screens remain the audited v3 UI.
