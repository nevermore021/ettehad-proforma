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
If configured, call an OpenAI-compatible chat-completions endpoint with the
admin-configured model, image data URL and/or OCR text, system prompt asking for
strict JSON matching the invoice extraction schema, temperature ~0.1, timeout
60s. Return:
```json
{"engine":"remote","model":"...","result":{"customer_name":null,"customer_phone":null,"customer_address":null,"invoice_number":null,"date":null,"items":[{"description":"...","size":null,"spec":null,"quantity":1,"unit":"عدد","unit_price":null,"total":null}],"discount":null,"total":null,"notes":null,"confidence":0.0}}
```
Strip markdown fences before parsing. On provider error return
`502 azin_ai_upstream_error` with a Persian message. This endpoint must never
leak the API key.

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
  `remote_ai_model`, `models_json` (optional override for model URLs/sizes/sha).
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
