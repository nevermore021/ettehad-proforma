# V4 Multi-Model AI Gateway — backend implementation notes

Status: **implemented on branch `feature/v4-scan-reconstruction` (working tree on top of `9e081cc`)**.
Scope: `POST /ai/extract`, `GET /app/config` remote-AI block, settings/admin, schema/normalization, deterministic verifier, PHP tests.
Production is untouched; no live/OpenCode call was made in this workstream (the lead owns the live probe; see §10).
Contract: [`ARCHITECTURE_V4.md`](ARCHITECTURE_V4.md) §3 and §5, with the lead's routing correction dated 2026-12-28:
**primary `deepseek-v4.1-flash`; fallbacks `glm-5.4,gemini-4-argon`; verifier `gemini-4-argon`** (GLM-5.4 is no longer the verifier; Qwen is not used synchronously).

## 1. Files changed

- `backend/wordpress-plugin/includes/class-azin-ai.php` — gateway, validation, failover, length retry, budget/rate-limit handling, verifier + comparison, new schema normalization, prompt update, injectable HTTP seam.
- `backend/wordpress-plugin/includes/config.php` — v4 settings/defaults, provider-scoped defaults, sanitizers, public config helper.
- `backend/wordpress-plugin/includes/class-azin-admin.php` — five new AI settings fields, sanitization, HTTPS-only URL validation (loopback exception), no secret echo.
- `backend/wordpress-plugin/includes/class-azin-rest.php` — `/app/config` uses `Azin_Config::remote_ai_public_info()`; old `enabled/provider/model` fields unchanged.
- `scripts/php-unit/run.php` — 62 new gateway/config/verifier/schema/payload assertions appended (suite **447 PASS / 0 FAIL**).
- `scripts/php-unit/bootstrap.php` — test-only stubs for `esc_url_raw()` and `add_settings_error()` (used by the admin sanitation tests).
- `docs/final-audit/workstreams/ai_ocr.md` — the preceding independent audit report (written earlier on this branch).
- `docs/reconstruction/GATEWAY_IMPLEMENTATION.md` — this file.

Not touched: `app/**` (Flutter owner), other backend classes, CI, `docs/ocr/V4_MODEL_COMPARISON.md`, benchmark evidence, production.

## 2. Settings and defaults

New `azin_settings` keys (all sanitized in `Azin_Config::get_settings()` and in `Azin_Admin::sanitize_settings()`):

| Key | Type | Default (OpenCode host only) | Default (other provider) | Rules |
|---|---|---|---|---|
| `remote_ai_fallback_models` | CSV | `glm-5.4,gemini-4-argon` | empty | ≤20 ids, `[A-Za-z0-9._:/-]`, ≤120 chars each, de-duplicated, order kept |
| `remote_ai_verifier_model` | id | `gemini-4-argon` | empty | same id rules; empty disables verification |
| `remote_ai_available_models` | CSV | `deepseek-v4.1-flash,gemini-4-argon,glm-5.4,glm-5.3-flash,kimi-k3.2-flash,qwen3.8-max,minimax-m3` | empty | picker/allowlist; primary/fallbacks/verifier are added implicitly |
| `remote_ai_verify_threshold` | float | `0.85` | `0.85` | clamped 0..1; auto-verification threshold on overall confidence |
| `remote_ai_max_attempts` | int | `4` | `4` | 1..6; counts primary/fallback **candidates** (length retry and one verifier call are separate) |

Provider gating: provider defaults are resolved only when `remote_ai_is_opencode()` is true (host is `opencode.ai` or `*.opencode.ai`). An explicitly stored value — including an empty string — always wins, so an OpenCode admin can disable fallback/verifier. Custom OpenAI-compatible providers get empty fallback/verifier/allowlist unless configured and never receive hard-coded OpenCode model ids (their allowlist is the configured primary + any configured lists).

The existing HTTPS rule remains: non-loopback `http://` is rejected in `remote_ai_configured()` and now also in the admin URL sanitizer; `http://localhost|127.0.0.1|::1` is allowed for local/dev. `x-opencode-session` and `thinking` are only sent to genuine OpenCode hosts; other providers get a plain OpenAI-compatible payload (no `thinking`, no `response_format`).

Admin: the existing AI section gained fields for the five settings (`field_remote_ai_*`), with Persian help text; the API key stays masked and is never re-populated/echoed.

## 3. Public `GET /app/config` (`models.remote_ai`)

Uses `Azin_Config::remote_ai_public_info($settings)`:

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

- When remote AI is disabled only `{"enabled": false}` is returned (no model list, URL, key or session).
- The key, session and upstream URL are never included. Old clients keep reading `enabled`, `provider`, `model`.
- Roles: `primary` (configured `remote_ai_model`), `fallback` (in fallback list), `verifier` (verifier not already primary/fallback), otherwise `optional`. If the verifier id is also a fallback (not the case in the final defaults) the fallback label wins.

## 4. `POST /ai/extract` request and validation

Accepted JSON: `image_base64` (plain base64 or `data:` URI), `ocr_text`, `hint`, `model`, `page`, `total_pages`, `verify`.
Validation is centralized in `Azin_AI::validate_extract_params()`:

- Image: base64 strict decode, ≤8 MB decoded / ≤12 MB base64; MIME is **magic-byte sniffed** (JPEG/PNG/WebP/GIF only); client-declared `mime` is ignored.
- OCR text ≤100 000 chars, hint ≤500 chars, at least one of image/OCR required. Persian/Arabic digits are normalized in OCR text (existing behavior).
- `model`: optional string (≤120 chars); must be in `remote_ai_allowed_models` (= primary + fallbacks + verifier + available list). Otherwise **400 `azin_ai_model_not_allowed`** with `extra.allowed_models`; no upstream call and no rate-limit hit.
- `page` / `total_pages`: optional integer or digit string, 1..100; `total_pages` defaults to `page`; `page` defaults to 1; `page > total_pages` → 400 `azin_invalid_input` (`field=page`).
- `verify`: `true|false|null` (also accepts `1/0`, `"true"/"false"/"1"/"0"`); anything else → 400 `azin_invalid_input` (`field=verify`).
- Rate limit: 20 requests/hour/user; **one hit per extraction request** after validation/allowlist and before any upstream call (not per candidate or verifier call). 429 → `azin_rate_limited` with `extra.retry_after`.

## 5. Gateway flow (`Azin_AI::gateway_extract()`)

`rest_extract()` is a thin wrapper: `gateway_extract(Azin_Util::json_params($request))` → `WP_REST_Response` or `Azin_Rest::error(...)` with the same safe codes/messages. `set_time_limit(160)`; total upstream wall-clock budget **120 s** (`GATEWAY_BUDGET`), per-call timeout = `min(90, floor(remaining))`; verifier needs ≥ `VERIFIER_MIN_BUDGET` (8 s) remaining or is `unavailable` (`error: budget`).

Candidate order (`gateway_candidates()`): requested model if given → configured primary if different → fallbacks in configured order → de-duplicated, capped by `remote_ai_max_attempts`. Examples with final defaults:

| Request | Candidate order |
|---|---|
| no model | `deepseek-v4.1-flash` → `glm-5.4` → `gemini-4-argon` |
| `gemini-4-argon` | `gemini-4-argon` → `deepseek-v4.1-flash` → `glm-5.4` |
| `glm-5.4` | `glm-5.4` → `deepseek-v4.1-flash` → `gemini-4-argon` |

Per candidate: call chat-completions (same `build_payload`: model, `max_tokens` clamped 1024..32000, system prompt + user text/image content; no `response_format`). **OpenCode payloads are model-aware** (live fix, see §6.1): `temperature: 0.1` is omitted for families whose `/models` metadata declares temperature unsupported (`claude-*`, `gemini-*`, `kimi-*`); the provider-specific `thinking: {type: "disabled"}` is sent only to GLM/DeepSeek families (and only when `remote_ai_thinking=disabled`). Qwen/MiniMax and unknown families get `temperature` but no `thinking`; non-OpenCode providers keep the pre-v4 shape (`temperature: 0.1`, never `thinking`).

Attempt classification (`gateway.attempts[]`, sanitized — no upstream bodies, keys or headers):

- `ok` — HTTP 2xx, non-empty content, parseable object; `error: null`.
- `http_error` — non-2xx; `error: "http_<status>"`; fail over immediately (**no same-model retry on 500/429/403**).
- `timeout` / `network` — transport failure (`timeout`, `timed out`, `cURL error 28` → timeout; other → network).
- `empty` — empty assistant content; `error: "empty_content"`.
- `invalid_json` — object parse failed (arrays rejected); `error: "invalid_json"`.
- `truncated` — `finish_reason == "length"`; `error: "length"`.
- **Length retry:** the first `length` response from a candidate triggers one same-model retry with `max_tokens = min(32000, max(cur + 6000, cur * 2))` if budget allows; the retry entry has `length_retry: true` (the first has `false`). Retry still `length` or other failure → next candidate. The retry does not count against `max_attempts` (which caps candidates), so worst-case calls = candidates + one retry each + verifier, bounded by the 120 s budget.
- Attempt fields: `model, status, http_status|null, latency_ms, error|null, length_retry`.

All candidates failing → 502 with existing mapping from the **last** failure: `azin_ai_auth_failed` (401/403), `azin_ai_rate_limited` (429), `azin_ai_upstream_error` (others/timeout/content) and `extra.gateway.attempts` (requested/used/fallback/attempts/verification). No keys/session/raw upstream error text/body are exposed.

Success payload (200) — exact keys:

```json
{
  "engine": "remote",
  "provider": "opencode_go",
  "model": "<used model>",
  "requested_model": "<explicit request model or configured primary>",
  "latency_ms": 1234,
  "usage": {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0},
  "raw_output": "<assistant JSON text, max 32000 chars>",
  "raw_output_truncated": false,
  "gateway": {
    "requested_model": "...",
    "used_model": "...",
    "fallback_used": false,
    "attempts": [
      {"model": "...", "status": "ok", "http_status": 200, "latency_ms": 120,
       "error": null, "length_retry": false}
    ],
    "verification": {
      "status": "not_needed|agreed|agreed_empty|disagreed|unavailable|disabled|skipped_same_model",
      "model": "gemini-4-argon|null",
      "latency_ms": 0,
      "mismatches": []
    }
  },
  "result": { "...": "normalized result, see §7" }
}
```

`fallback_used = (used_model !== requested_model)`. A fallback success adds the warning `مدل اصلی پاسخ معتبری نداد؛ از مدل جایگزین <model> استفاده شد.`; an explicit model pick that succeeds is **not** `fallback_used`. The verifier is not in `attempts`; its outcome is under `gateway.verification` (and `result.verification` without latency). On `unavailable`/`disabled` triggered verification, `gateway.verification.error` carries a safe code (`budget`, `verifier_failed`).

## 6. Deterministic verifier

- **Trigger (`verify` default null = auto):** `verify=true` always; `verify=false` skips (`status=disabled`); auto runs only when `fallback_used` **or** `compute_needs_review(result, settings)` is true — i.e. any item needs_review/zero-missing price, empty items, any warning (model or server), IRR, or overall confidence below `remote_ai_verify_threshold`. **Merely selecting a non-primary model is not a trigger** (lead correction 2026-12-28): clean user-selected Gemini/GLM returns `not_needed` with no review flags and no verifier call.
- **Verifier model:** `remote_ai_verifier_model` (default `gemini-4-argon`). Same payload/system prompt/schema/user content, only `model` differs; bounded single call with remaining budget; separate from `max_attempts`.
- **Same model:** if verification is required and the verifier equals the used model → `skipped_same_model`; all items + top-level `needs_review=true`; Persian warning (e.g. user selects suspicious Gemini, or `verify=true` with Gemini).
- **No verifier configured** while verification required → `disabled` + flag + warning. If not required and `verify=false` → `disabled` without forcing review (result's own flags still apply).
- **Verifier failure** (transport, non-2xx, empty, `finish_reason=length`, invalid JSON) → `unavailable` + `error` code; primary output retained; all items + top-level flagged; warning.
- **Comparison (`Azin_AI::compare_verification()`)** on normalized values only: `seller_name`, `customer_name`, `customer_phone`, `currency`, `invoice_number`, `date`, `total`, `payable`, `subtotal`; `items.count`; and for aligned rows (index-aligned, 1-based field names): `items[N].product_code`, `items[N].description`, `items[N].quantity`, `items[N].unit_price`, `items[N].total`. Normalization: `seller_name`/`customer_name`/`date` are text-normalized (Latin digits, Arabic yeh/kaf variants, whitespace collapsed); **`invoice_number` is compared via `invoice_number_compare_key()`** — digits/letters normalized, split on punctuation/whitespace, groups sorted — so equivalent RTL visual-order forms (`0231-1405` vs `1405-0231`) match while a differing group (`0331-1405` vs `1405-0231`) still mismatches; `customer_phone` is compared by **digits only** so separators/formatting do not false-mismatch while a wrong digit is always caught; `currency` is upper-cased; money/quantity are int/null strict; `product_code` is case/space/punctuation-insensitive; `description` uses text normalization. Mismatch entry: `{"field":"items[1].unit_price","primary":2650000,"verifier":999999}`; header examples: `customer_phone`, `invoice_number`, `seller_name`, `customer_name` (mismatch values are the display-normalized values, e.g. `primary:"0331-1405"`, `verifier:"1405-0231"`). (The header identity fields were added after the lead-run probe showed DeepSeek can misread invoice number/phone while all rows/totals are exact.)
- **Outcomes:** mismatch → `disagreed` + all rows/top-level review + Persian warning naming mismatched fields; primary values are never replaced. Equal critical fields → `agreed` (no extra review flag). Both empty (and no mismatches) → `agreed_empty` + review + warning. `result.verification = {status, model, mismatches}`; `gateway.verification` adds `latency_ms` and optional `error`.

### 6.1 Live probe findings that changed this code (lead-run, 2026-12-28)

The lead ran `scripts/ocr-lab/v4_gateway_live_probe.php` (real cURL, synthetic inputs, external credentials at runtime) against OpenCode Go with these defaults. Findings and resulting fixes:

1. **DeepSeek primary worked end-to-end.** `synthetic-invoice.png` returned HTTP 200, 4/4 items, totals 28,600,000 IRR correct, per-item `confidence` 0.97 and `bbox` present. The new schema parsed correctly: `raw_name`, `size`, `spec`, `confidence`, `bbox`, `page`, `row` all populated. Auto-verification correctly triggered (IRR + warnings).
2. **Gemini verifier failed with HTTP 400 (masked as `verifier_failed`, 4.2 s).** A direct `model=gemini-4-argon` request also returned HTTP 400 from OpenCode; the gateway correctly failed over to DeepSeek. Root cause: `build_payload()` sent `temperature: 0.1` and `thinking: {type: "disabled"}` to every OpenCode model, but `/models` metadata (`opencode-models.json`, V4 benchmark) declares **temperature unsupported for `claude-*`, `gemini-*`, `kimi-*`**, and the provider-specific `thinking` flag was only verified for GLM/DeepSeek families (the V4 benchmark omitted it for Gemini/Kimi/Qwen/MiniMax). **Fixed:** `build_payload()` is now model-aware for OpenCode via `opencode_model_supports_temperature()` / `opencode_model_supports_thinking()`; non-OpenCode behavior is unchanged. Regression tests assert the full payload matrix (GLM/DeepSeek keep temperature + thinking; Gemini/Kimi/Claude omit both; Qwen/MiniMax/unknown keep temperature only; non-OpenCode gemini-named model keeps temperature, no thinking) and gateway-level verifier/Gemini-fallback payloads.
3. **Header misreads needed verifier coverage.** The same DeepSeek output had all rows/totals exact but misread `invoice_number` as `0331-1405` (GT `0231-1405`) and `customer_phone` as `02188776455` (GT `02188776655`), with confidence 0.96 and no warning. **Fixed:** `compare_verification()` now also compares `seller_name`, `customer_name` and `customer_phone` (digits-only) in addition to `invoice_number`/`date`/currency/totals/rows; mismatch lists use the clear field names above and still never replace primary values. Tests cover invoice-number/phone/seller/customer disagreement (all rows flagged + warning names fields) and normalized equivalence for phone separators and Arabic/Persian yeh variants.
4. **Lead retest after the payload fix PASSED.** Clean synthetic invoice → DeepSeek primary (4 items, correct totals) auto-triggered the Gemini verifier; **Gemini returned HTTP 200 in 29.8 s** and comparison returned exactly 2 mismatches: `customer_phone` primary `02188776455` vs verifier `02188776655` (GT = verifier) and `invoice_number` primary `0331-1405` vs verifier `1405-0231` (GT allows `0231-1405` and `1405-0231`). All items were flagged + warning produced, as designed.
5. **Invoice-number RTL refinement (follow-up to retest).** Because the verifier read the printed number in RTL visual order (`1405-0231`) while the primary read it LTR (`0231-1405`), the correct variant would otherwise false-mismatch. **Fixed:** `compare_verification()` now compares invoice numbers by `invoice_number_compare_key()` (text-normalize, split on punctuation/whitespace, sort groups): `0231-1405` == `1405-0231`, while `0331-1405` != `1405-0231`. Phone comparison remains strict digits-only. Tests cover key equality/inequality, direct comparison, and a gateway `agreed` run for the reversed variants; the live-evidence mismatch test now uses `0331-1405` vs `1405-0231`.

Lead follow-up after this workstream: Gemini direct 200 and Gemini verifier 200
were reproduced after the payload fix (29.8 s direct; 36.7 s total clean run
with verifier; 22.4 s degraded run with verifier). See
`docs/reconstruction/LIVE_PROBE_REPORT.md` and
`docs/ocr/evidence/v4-live-gateway/`. No live call was made by this workstream
after the fix.

## 7. Normalized result schema (additive, backward compatible)

All v3 fields remain (`seller_*`/`customer_*`, `brand`, `invoice_number`, `date`, `currency`, `items[...]` existing keys, `subtotal`, `discount`, `discount_type`, `shipping`, `tax_percent`, `total`, `payable`, `valid_until`, `notes`, `warnings`, `confidence`). Added fields:

- Top-level: `seller_name`, `seller_phone`, `seller_address` (nullable), `page`, `total_pages` (server-assigned from the request; defaults 1/1), `needs_review` (bool), `verification {status, model, mismatches}`.
- Item: `raw_name` (exact printed name; nullable), `description` (required; falls back to `raw_name`; rows with neither are dropped), `brand`, `confidence` (0..1 or null; `85` → 0.85; Arabic decimal `۰٫۸` → 0.8), `page`, `row` (server-assigned: page from request, row = 1-based index within that page), `bbox` (`{x,y,w,h}` numbers 0..1, `w,h>0`, `x+w<=1`, `y+h<=1`, rounded 4dp; invalid/missing → `null`, never fabricated), `discount`, `tax` (row-level Toman; preserved; non-null flags the row). All existing item keys (`product_code`, `size`, `spec`, `quantity`, `unit`, `unit_price`, `total`, `needs_review`) unchanged.
- `needs_review` aggregate: any item flagged or zero/missing price, empty items, any warning, IRR, or overall confidence below the configured verify threshold. `apply_schema_review()` adds the v4 rule: **missing item confidence → row flagged + warning listing the rows**; it runs in the gateway pipeline only, so direct `normalize_result()`/`apply_grounding()` callers keep v3 semantics.
- Existing validation preserved and extended in the gateway pipeline: `normalize_result → apply_consistency → extended apply_grounding (when OCR text is present) → apply_schema_review`.
  - `apply_consistency`: row `total = qty × unit_price`; subtotal vs rows; percent discount semantics (>100 invalid); totals with discount/shipping/VAT half-up; total vs payable; duplicate rows; same code/different prices; row discount/tax flag.
  - **Vision-first grounding note:** when the request has an image and **no OCR text**, the gateway skips `apply_grounding()` (the image is primary evidence; V4 must not require local OCR, and blanket image-only review would auto-trigger the expensive verifier on every clean scan). Per-row confidence, missing-confidence review, arithmetic checks and the optional verifier drive review. `apply_grounding()` itself is unchanged for callers that pass an empty OCR string (legacy all-review behavior intact). When OCR text **is** present, extended grounding checks prices, codes, quantities, row totals, subtotal/discount/shipping/tax/total/payable and invoice number/phone/date against OCR digits.
- Prompt (`Azin_AI::system_prompt()`): requests the new schema (seller fields, raw_name/description, per-item confidence always, optional bbox never guessed, row discount/tax only when printed, server-assigned page/row) and keeps the injection-hardening block, percent-discount clarification and duplicate-row rule. Prompt length grows (~3.9k → ~5k chars); see §10 for parity caveat.

## 8. Testing

Command (from repo root):

```powershell
D:\myproject\wpcc\tools\php83\php.exe -d extension_dir=D:\myproject\wpcc\tools\php83\ext -d extension=zip scripts\php-unit\run.php
# -> PASS: 447  FAIL: 0   (385 pre-existing + 62 new v4 assertions)
D:\myproject\wpcc\tools\php83\php.exe scripts\ocr-lab\ai_audit_php_test.php
# -> PASS: 52  FAIL: 0   (previous AI audit regressions still green)
```

Tests use a mock upstream through `Azin_AI::$http_transport = callable($endpoint,$payload,$headers,$timeout)` returning `{ok,status,body,error}`; they assert the exact request (endpoint, model, temperature, max_tokens, thinking, session header, system/user content), call sequence and response. `Azin_AI::$http_transport` is `null` (real `wp_remote_post`/cURL path) in production; the live probe can set a real cURL callable (lead-owned).

Coverage added (all in `scripts/php-unit/run.php`, section "V4 gateway…"):

- Config: OpenCode defaults (fallback `glm-5.4,gemini-4-argon`, verifier `gemini-4-argon`, 7-model allowlist, threshold .85, attempts 4), explicit-empty honored, custom-provider empty defaults + loopback HTTP allowed/remote HTTP rejected, model-id/list sanitization + 20 cap, `/app/config` enabled payload/roles/no key-session-URL, disabled `{enabled:false}` only, admin sanitize normalize + invalid URL/verifier/threshold/attempts rejected with old values kept + key untouched.
- Allowlist: disallowed model → 400, no call, allowed list in extra; invalid verify/page/non-image/bad base64/empty input → 400.
- Failover: 500, 429, 403, timeout, cURL-28 timeout, network DNS, empty content, invalid JSON → `glm-5.4`; attempt status/error/order; `verify=false` 2 calls.
- Length: first `length` → same-model retry with 24 000 tokens and `length_retry=true`; second `length` → failover.
- Budget: zero budget → no call + 502 attempts empty; remaining < verifier minimum → verifier `unavailable` (`budget`).
- All fail: 500×3 → 502 `azin_ai_upstream_error` + 3 attempts; 401/403 → auth; 429 → rate limited; empty/invalid/timeout mapping; no key/session in payloads.
- Verifier: forced agree (same prompt/content, distinct model), disagree (mismatch list, all rows flag, primary values kept, Persian warning), verifier 500/invalid → unavailable + flags, empty+empty → agreed_empty, auto-on-warning, auto fallback → gemini agreed, user-selected clean Gemini/GLM → not_needed/no flag/no verifier, user-selected suspicious Gemini → skipped_same_model + flags, verify=true Gemini → skipped, user-selected suspicious GLM → gemini verifier runs.
- Schema: raw_name fallback, seller fields, confidence formats, bbox valid/invalid, row discount/tax flag, missing item confidence warning+flag, page/row server assignment, missing-confidence auto-verify.
- Payload/verifier (live fixes): model-aware temperature/thinking matrix, non-OpenCode unchanged, gateway verifier/fallback payloads, header-field disagreement (`invoice_number`, `customer_phone`, `seller_name`, `customer_name`), invoice-number RTL visual-order equivalence (sorted groups) with differing-group mismatch, phone-separator/Arabic-yeh normalization equivalence.
- Rate limit: 20 successes then 429 on 21st with no upstream call; fallback+verifier request = 3 upstream calls but exactly 1 rate-limit hit.
- Secrets: no key/session in any captured response including errors.

## 9. Honest notes / deviations

- **Vision-first grounding:** the gateway intentionally does not blanket-flag image-only results (see §7). This is required for the V4 vision-first flow and to keep the verifier for suspicious/forced cases; the audit's image-only rule remains in `apply_grounding()` for direct callers. If the lead wants image-only results flagged again, it is a one-line change in `gateway_extract()` but it would make auto-verification fire for every image scan.
- **Verifier is flag-only by design:** Gemini can disagree with a correct primary (or vice versa). A `disagreed` result never replaces primary values; it forces manual review. Because Gemini defaults only to suspicious/forced docs, the cost/latency hit is bounded.
- **`verify` auto trigger** is exactly `fallback_used || compute_needs_review`. A clean non-primary pick is not verified (lead correction); a suspicious non-primary pick is verified unless it is the verifier itself (then `skipped_same_model`).
- **Length retries** do not consume `max_attempts` (which counts candidates); one retry per candidate, bounded by the 120 s budget. Documented above; adjust if the lead wants retries counted.
- **`remote_ai_max_tokens`** is the base budget for primary/fallback and verifier; only the truncated candidate gets the larger retry budget.
- **Top-level confidence missing** becomes `0.0` → below threshold → auto verifier runs and top-level `needs_review=true`; there is no separate "confidence missing" warning except per-row missing confidence.
- **bbox** is only schema/range validated, not image-verified or used for matching; row text is never rewritten from bbox; client must treat it as a hint.
- **Rate limit** is fixed-window 20/user/hour (existing `Azin_Util` implementation), one hit per request including requests that later fail upstream.
- **`/app/config`** is public and exposes model ids/roles only when remote AI is enabled; no URL/key/session.

## 10. Not done here / handoff

- **Live OpenCode verification:** the lead ran the real probe (see §6.1 and `docs/reconstruction/LIVE_PROBE_REPORT.md`): DeepSeek primary succeeded and parsed the v4 schema; Gemini verifier and direct Gemini requests initially failed with HTTP 400 because of the unsupported `temperature`/`thinking` fields, now fixed in `build_payload()` and covered by tests. The lead's retest confirmed Gemini direct 200 (29.8 s) and Gemini verifier 200 in clean and degraded runs; the live probe also found and drove the header-comparison and RTL invoice-number fixes. This workstream made **no** live calls. **Prompt-parity caveat:** the V4 benchmark scores (`docs/ocr/V4_MODEL_COMPARISON.md`) were measured with the benchmark prompt, not this production prompt/schema; do not present them as production-prompt accuracy. Live production-prompt results are in `LIVE_PROBE_REPORT.md`.
- **Hebrew/Arabic/Persian OCR** quality, handwriting, real photos, and multi-page PDFs are app-side/benchmark-side; this workstream only validates gateway behavior with mocked/synthetic payloads.
- **`docs/final-audit/workstreams/ai_ocr.md`** (independent audit) was written on this branch before task-12; see it for the 12 real V3 calls, injection outcome (not obeyed) and limitations.
- Lead should review the full diff, then run the live probe and the Flutter suite in a low-concurrency window (a prior full Flutter run aborted with a Dart VM out-of-memory while multiple agents were testing; targeted AI suites passed 68/68).
