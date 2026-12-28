# OpenCode Go — reality check and AI-provider integration design

## V3 production update (2026-12-28) — LIVE

> The research below (2026-12-24) is kept as historical context. The V3 app now uses the
> **existing OpenCode Go gateway** for real image extraction and the production WordPress
> plugin is deployed with that configuration.

- **Live configuration:** base URL `https://opencode.ai/zen/go/v1`, default vision model
  **`deepseek-v4.1-flash`**, `thinking: {"type":"disabled"}`, `max_tokens=12000`,
  `temperature=0.1`, `x-opencode-session` header. Settings live in WordPress option
  `azin_settings` (admin: «پیش‌فاکتور آذرین → سرویس هوش مصنوعی آنلاین»); the API key is never
  returned by REST, logged, committed, or placed in the APK. The V3 plugin was deployed to
  `https://mohsenfathiai.ir` on 2026-12-28 (plugin 2.0.0 / API 2 / DB 2.3.0). A real live call
  `POST /wp-json/azin/v1/ai/extract` with the rendered invoice returned HTTP 200,
  provider `opencode_go`, model `deepseek-v4.1-flash`, in ~6.3 s (full API round trip).
- **App path:** `ScanService` prepares a bounded JPEG and sends it plus optional OCR text to
  `/ai/extract` through `RemoteAiService`. When remote AI is enabled it is attempted even if
  local OCR produced text, and it works **without the local Tesseract model** (vision-only
  mode). The returned items/prices/codes are reviewable drafts in the existing editor; no key
  enters the app. On failure the app falls back to local OCR/Gemma/manual review. New fields:
  `product_code`, `brand`, `needs_review`, `warnings`, `subtotal`, `tax_percent`, `payable`,
  `currency`, token/latency metadata; Persian/Arabic digits are normalized server-side.
- **Safety:** the image-only path flags every row `needs_review=true` (no OCR evidence to
  cross-check). With OCR text, server grounding flags prices/codes not found in OCR, and IRR
  documents are flagged because the app numerically treats amounts as Tomans. Nothing is
  auto-issued; the user confirms in the editor.
- **Model comparison (same images, same prompt/params):** see
  [`V3_VISION_BENCHMARK.md`](V3_VISION_BENCHMARK.md) and
  [`evidence/v3-benchmark/results.json`](evidence/v3-benchmark/results.json).
  `deepseek-v4.1-flash` scored **94.7%** (mean; 92.0% invoice / 97.3% price list), ~6.1 s mean,
  and the lowest reported cost/allowance. `glm-5.4` scored 83.1% (~9.6 s, ~12× list cost);
  `glm-5.3-flash` scored 65.2% and inflated invoice amounts, so it is **not** recommended for
  money-bearing invoices. `glm-5.3` and `deepseek-v4-pro` are **text-only** (image request
  rejected with HTTP 400); the correct GLM-5.3 vision ID is `glm-5.3-flash`.
- **Limits that remain:** synthetic clean test images, one run per model/image, no real
  customer photos; OpenCode Go is a coding-agent service used here off-label, and the owner
  must keep its terms, region, retention and allowance under review. Do not treat the model as
  a calibrated OCR engine; keep human confirmation for money/code fields.

---

Status: **research completed, no live API call made** (no key, no payment, owner approval required).
Date of research: **2026-12-24** (Asia/Tehran). Sources: official `opencode.ai/docs` pages fetched
with `web_fetch`; URLs are listed at the end. `web_search` was unavailable in this session
(provider returned HTTP 402), so searches were done through Brave/Bing HTML pages and vendor docs;
only the official OpenCode pages are treated as authoritative for the claims below.

Related files: [`OCR_ENGINE_BENCHMARK.md`](OCR_ENGINE_BENCHMARK.md),
[`HYBRID_OCR_ARCHITECTURE.md`](HYBRID_OCR_ARCHITECTURE.md),
[`OCR_ERROR_ANALYSIS.md`](OCR_ERROR_ANALYSIS.md),
[`evidence/opencode-go-research.json`](evidence/opencode-go-research.json).
Implementation evidence of what exists today: `backend/wordpress-plugin/includes/class-azin-ai.php`,
`app/lib/core/services/ai_service.dart`, `app/lib/core/services/invoice_parser.dart`.

---

## 1. What OpenCode and OpenCode Go actually are

| Question | Answer (per official docs, 2026-12-24) |
|---|---|
| What is OpenCode? | "OpenCode is an open source coding agent" — terminal (CLI), desktop and web app; repo `github.com/anomalyco/opencode`. It connects to many LLM providers. |
| What is OpenCode Go? | A **paid subscription plan** ($10/month) for access to a curated list of coding models through OpenCode and the OpenCode Console. Plans: **Go $10/mo**, **Go Plus $40/mo**, **Go Teams $20/member/mo** (monthly only); 3/6/12-month terms for Go/Go Plus are 5–10% cheaper. |
| Is it only a developer CLI/agent? | **No — it is also an API.** Docs: "You can also access Go models through the API at `https://opencode.ai/inference/go`." Every paid and Go text model is served via OpenAI Responses, OpenAI Chat Completions, Anthropic Messages and Gemini-compatible paths. |
| Is it an OCR product? | **No.** Go is marketed as "reliable access to the best open coding models" for OpenCode and other **coding agents**; "traffic is monitored for abuse". No OCR/document-extraction endpoint, schema, SLA or per-page pricing is documented. |
| Is it usable as a commercial backend? | Technically callable as an LLM text/vision backend through the API; **not recommended** for production invoice extraction: it is a coding-agent subscription, off-label use is an abuse-policy risk, the model list/limits change, a paid subscription is required, and region eligibility (Iran) is not established. |

**Verdict:** do **not** present OpenCode Go as an OCR engine and do **not** make it the default
AI extraction backend. It may be evaluated only later as an optional "OpenAI-compatible coding
model" provider, after the owner accepts the subscription cost, the ToS/region question, and the
fact that invoice data would leave the company. The recommended production path is the
provider-agnostic gateway described in §4 with a self-hosted OpenAI-compatible model or an
explicitly approved commercial API (DeepSeek / GLM / OpenRouter), plus the current local OCR and
mandatory human review.

---

## 2. API contract (what to implement *if* Go is ever enabled)

### 2.1 Endpoints

| Purpose | URL |
|---|---|
| Go base URL | `https://opencode.ai/inference/go` |
| Pay-as-you-go base URL (separate plan) | `https://opencode.ai/inference` |
| OpenAI Chat Completions | `POST https://opencode.ai/inference/go/openai/v1/chat/completions` |
| OpenAI Responses | `POST https://opencode.ai/inference/go/openai/v1/responses` |
| Anthropic Messages | `POST https://opencode.ai/inference/go/anthropic/v1/messages` |
| Model list | `GET https://opencode.ai/inference/go/v1/models` |
| Usage / remaining allowance | `GET https://opencode.ai/inference/go/v1/usage` |

### 2.2 Authentication and required headers

```http
Authorization: Bearer oc_sk_...            # personal key or service-account key
Content-Type: application/json
User-Agent: azin-proforma-backend/1.0      # identify the client; do not use a generic SDK UA
x-opencode-session: ses_<stable id>        # Go requires a stable session id per conversation
```

- Keys are created in the OpenCode Console; the full key is shown once. Personal keys act as the
  member; service-account keys are for CI/automation. Choose **Models only** permission.
- Invalid/missing key → **HTTP 401**. A key not covered by an active Go subscription → **HTTP 403**
  with `EntitlementError` / "OpenCode Go subscription required."
- Go **requires** `x-opencode-session`; the documented purpose is routing and prompt-cache reuse.
- Free-tier chat models are available **only from inside OpenCode**; other harnesses get HTTP 403
  even with a Console API key. A paid Go subscription (or pay-as-you-go balance) is required for
  backend calls.

### 2.3 Limits, billing and cost telemetry

- One shared monthly allowance across the paid models on Go; Go Teams gives each member their own.
- **5-hour limit = 20%** of the monthly allowance; **weekly limit = 50%** (resets Monday 00:00 UTC);
  monthly allowance resets with the billing cycle. Switching models draws from the same allowance.
- After a limit is hit: use a free model (inside OpenCode) or enable **Use balance** for
  pay-as-you-go fallback. Model list and per-model monthly limits are shown in the Console and
  returned by `/v1/models`; prices are per 1M tokens and are documented as the same for Go, Go Plus
  and Go Teams. Do **not** hard-code prices — read them from `/v1/models`/Console and cache with a
  timestamp.
- Responses report how much a request counted in `opencode.allowance` (per API docs). Log it for
  cost monitoring. Track `GET /v1/usage` (`rolling`, `weekly`, `monthly` with `status`, `percent`,
  `resetsAt`); unknown/expired keys: 401, uncovered key: 403.
- At the time of research the docs' privacy table listed models such as GLM-5.3/5.4, Kimi K3,
  DeepSeek V4.1 Flash/V4 Pro, Qwen3.8/4 Max, MiniMax M3/M4, Claude Haiku 5.5, GPT 6 Luna, Gemini 4
  Argon, etc. **That list changes**; treat `/v1/models` as the source of truth.

### 2.4 Privacy / region / legal caveats (must be read before any use)

- Per-model data retention is **not uniform**: the Go privacy table shows 0-day retention for
  GLM/Kimi/Qwen/MiniMax/DeepSeek lines, 30 days for Grok/GPT/Claude/Muse/SubQ lines, 55 days for
  Gemini 4 Argon. "Paid endpoints that train on request data are blocked" by default; DeepSeek ZDR
  agreement is renewed monthly (valid through 2026-12-31 at research time).
- Workspace privacy defaults allow regions **Europe & United States**; workspaces without saved
  privacy settings also allow **Global for requests from China**. Some models require explicitly
  enabling Global or "paid endpoints that train on request data". **Beam Contributor is explicitly
  not available in Iran** (among other countries).
- Docs say Go "is designed primarily for international users"; there is **no affirmative statement
  that Iran-based businesses/card payments are supported**. Treat availability, payment and ToS
  compliance for an Iranian company as **unverified**; do not register/pay without owner approval
  and legal review.
- Invoice fields can contain customer name, phone, address and prices. Sending them to any external
  provider requires explicit owner approval and a privacy notice; default to **local processing**
  and redaction. Never send API keys or raw customer documents in logs.

---

## 3. Lawful, practical alternatives

Recommendation order for this project (owner approval still required before any paid use):

| Option | Endpoint / auth contract | Pros | Caveats |
|---|---|---|---|
| **Self-hosted OpenAI-compatible VLM** (vLLM / Ollama / llama.cpp / LiteLLM gateway) running a Qwen-VL / GLM-V / Gemma-class model | `AZIN_AI_BASE_URL=http://127.0.0.1:8000/v1`, `AZIN_AI_API_KEY` optional local, `AZIN_AI_MODEL=<served name>`; `/chat/completions` | No customer data leaves the box; no per-token cost; offline; can use the existing gateway unchanged | Needs a GPU (VRAM depends on model; 7B-class VLM in bf16 needs ~16–24 GB; quantised 4-bit ~6–10 GB); ops burden; quality must be measured on our data |
| **DeepSeek API** (official) | OpenAI-compatible `https://api.deepseek.com` + `Authorization: Bearer <key>`; model from provider docs | Cheap, strong Persian/English text, already known to the team; text-only is enough for OCR correction if local OCR provides text | External processing; key only server-side; check provider ToS/availability/payment for Iran; retention/training settings; **do not send images/customer data without approval** |
| **GLM (Z.ai API or self-hosted open weights)** | OpenAI-compatible endpoint per provider; self-host via vLLM/Ollama for GLM-V | Open weights allow self-hosting; text + vision variants | Same ToS/region/payment checks for hosted API |
| **OpenRouter** | `https://openrouter.ai/api/v1` + Bearer; model slug e.g. `provider/model`; optional `HTTP-Referer`/`X-Title` | One key, many models, easy fallback | Aggregator = another processor; per-model data policy/region/price must be reviewed; model availability changes |
| **On-device Gemma 4 E2B** (already in app) | `LocalAiService` (LiteRT-LM), no network | Best privacy; offline | Unverified on real device; ~2.48 GB model; Android 11+/arm64 only; slow |
| OpenCode Go | `https://opencode.ai/inference/go` + `oc_sk_...` + `x-opencode-session` | Coding models cheap for coding agents | **Not an OCR product**, off-label for invoice extraction, subscription, region/ToS unclear → not recommended |

All external options go through the **same backend contract**, so switching provider is a config
change, not an app release. Keys live only in WordPress options / environment on the server
(`azin_remote_ai_url`, `azin_remote_ai_model`, `azin_remote_ai_key` today); the Flutter app never
sees them.

---

## 4. Provider interface and what to extend in the current code

### 4.1 What exists today (verified by reading the code)

- **Backend** `POST /ai/extract` (`backend/wordpress-plugin/includes/class-azin-ai.php`):
  - requires an authenticated app user (`Azin_Rest::require_auth`); rate limit 20 requests/hour;
    max image 8 MB decoded / OCR text 100 000 chars / hint 500 chars; upstream timeout 60 s;
  - calls an admin-configured **OpenAI-compatible chat-completions** endpoint with
    `Authorization: Bearer <remote_ai_key>`, `temperature: 0.1`, a strict-JSON system prompt
    (schema: `customer_name, customer_phone, customer_address, invoice_number, date, items[],
    discount, total, notes, confidence`), then normalises the reply (`normalize_result`);
  - settings: `azin_remote_ai_url`, `azin_remote_ai_key`, `azin_remote_ai_model`; if missing →
    HTTP 503 `azin_ai_not_configured`; upstream failures → `azin_ai_upstream_error` (502).
  - It is **single-provider**, has no retry/backoff, no token/cost accounting, no per-field
    evidence/uncertainty, no catalog matching, and the prompt/schema use old field names
    (`description`, `total`) rather than the V2 contract.
- **App** `RemoteAiService.extract` (`app/lib/core/services/ai_service.dart`): posts to `ai/extract`
  with the user token, timeout 100 s, sends `ocr_text` (truncated to 12 000 chars), optional
  `hint`, optional JPEG `image_base64` (≤7 MB); maps 503/`azin_ai_not_configured` to
  `AiException(unavailable: true)`; on failure `ScanService` falls back to `LocalAiService`
  (Gemma) and then to the parser / manual review. **No key ever enters the app.**
- **App OCR** `OcrService`/`TesseractOcrEngine` (`app/lib/core/services/ocr_service.dart`):
  tesseract.js equivalent on Android via `flutter_tesseract_ocr` + `tessdata_best fas/eng`,
  preprocess to ≤2200 px grayscale/contrast, PSM default 4, retry PSM 6 if quality low;
  `OcrQuality` is a heuristic score (letters/prices/keywords), not a calibrated confidence.
  `ScanService` is the orchestrator (OCR → AI → parser → review); `InvoiceTextParser` holds
  deterministic parsing and `CatalogMatcher`.

### 4.2 Target interface (design only; product code not modified in this task)

Use one backend-facing contract and one Dart-side seam, so provider choice is invisible to the app.

```dart
// app/lib/core/services/ai_provider.dart  (proposed; do not put keys here)
abstract class AiProviderInterface {
  String get providerId;             // deepseek | glm | openrouter | selfhosted | opencode_go | local
  String get modelId;
  bool get supportsImages;
  Future<AiHealth> health();

  /// Correct OCR text; keep every number unchanged unless evidence supports it.
  Future<AiTextResult> analyzeOcrText({
    required String ocrText,
    String? hint,
    List<SourcePage> pages = const [],
  });

  /// Full structured extraction. Returns per-field evidence + uncertainty;
  /// `null` means "not clearly present" — never a guessed price or code.
  Future<AiExtractionResult> extractFields({
    required String ocrText,
    List<String> imagePaths = const [],
    String? hint,
      List<CatalogCandidate> catalogCandidates = const [],
  });

  Future<List<CatalogMatchSuggestion>> matchCatalog(AiExtractionResult draft);
  Future<List<SimilarProductSuggestion>> suggestSimilar(AiExtractionResult draft);
  Future<UncertaintyExplanation> explainUncertainty(AiExtractionResult draft);
}
```

`RemoteAiProvider` (one class, no per-vendor code) is configured by the backend's `/ai/extract`
(or a new `/ai/extract/v2`); `LocalAiProvider` wraps `LocalAiService`; a `FallbackAiProvider`
chains `[remote, local, none]`. **Provider switching = backend config + redeploy/option change, no
app release.**

### 4.3 Backend provider config (env / WP options; keys never in the app or git)

```dotenv
# Existing names stay; add a provider seam with a clean env contract:
AZIN_AI_PROVIDER=selfhosted            # selfhosted | deepseek | glm | openrouter | opencode_go | none
AZIN_AI_BASE_URL=http://127.0.0.1:8000/v1
AZIN_AI_API_KEY=                        # only in server env / WP options; never logged, never returned
AZIN_AI_MODEL=qwen2.5-vl-7b-instruct
AZIN_AI_TIMEOUT_MS=30000                # connect ~5s; upstream currently 60s
AZIN_AI_MAX_RETRIES=2                   # only on 429/5xx/timeouts; exponential backoff + jitter, honour Retry-After
AZIN_AI_RATE_LIMIT_RPM=20               # per user; keep 20/hour burst limits today
AZIN_AI_PRICE_INPUT_PER_MTOK=0          # set from provider price sheet; 0 for self-hosted
AZIN_AI_PRICE_OUTPUT_PER_MTOK=0
AZIN_AI_MAX_COST_PER_REQUEST=0.02       # hard ceiling; reject/fallback above it
AZIN_AI_ALLOW_IMAGE=false               # default false: send text only unless owner enables
AZIN_AI_DATA_REGION=local               # local | approved-provider
AZIN_AI_EXTRA_HEADERS=                  # JSON object, e.g. {"x-opencode-session":"ses_..."} — Go only
AZIN_AI_USE_BALANCE=false               # Go "Use balance" fallback — off unless approved
```

Mapping for the existing WordPress options:
`remote_ai_url → AZIN_AI_BASE_URL`, `remote_ai_key → AZIN_AI_API_KEY`,
`remote_ai_model → AZIN_AI_MODEL`. Keep backward compatibility with the current three options.

### 4.4 Capabilities and output contract (AI-3)

Every item must be returned as a **draft with evidence**, never as an accepted catalog row:

| Field | Type | Rule |
|---|---|---|
| `product_name` | string | normalised description; must be grounded in OCR text or image |
| `brand` | string? | only if visible (e.g. ایران اتصال / آذرین / نیو پایپ) |
| `product_code` | string? | exact code only; **never invented**; must be traceable to an OCR span |
| `quantity` | number? | integer > 0; null if ambiguous |
| `unit` | string? | e.g. عدد، متر، کیلوگرم، بسته — from document; do not silently default unless confirmed |
| `unit_price` | integer? (ریال/تومان per document currency) | null if ambiguous; no guessing; bounds + cross-check `quantity × unit_price ≈ total_price` |
| `total_price` | integer? | as printed; must reconcile with qty×unit or row total |
| `currency` | "IRR" \| "IRT" \| null | from document header/labels; do not convert silently |
| `source_page` | int | 1-based page index of the evidence |
| `source_region` | {x,y,w,h} or text span | coordinates on the original image or `page + char_start/char_end` |
| `confidence` | 0..1 | calibrated-ish, shown as "اطمینان" not a guarantee |
| `verification_status` | `needs_review` \| `ai_suggested` \| `user_confirmed` \| `rejected` | **initially `needs_review`; never auto-accept** |

Additional required outputs: `warnings[]` (e.g. "amount not found in OCR text",
"digit glyph ambiguous"), `uncertainty_explanation` (plain Persian), `catalog_match`
(`exact` / `fuzzy` / `semantic` / `none`, score + reason), `similar_products[]` with reason and
score, `needs_review: true` whenever any numeric field is null or unverified.

**No invented price/code (SEC-OCR-1):** after the model responds, the backend must verify each
`unit_price`/`total_price`/`product_code` against the OCR text (digit-normalised, separators
stripped) or against the image evidence. If a value is not grounded, it is set to `null` and the
item becomes `needs_review`; the raw model output is logged only as a rejected draft (never shown
as a price). Catalog matches are suggestions: **semantic similarity ≠ identical technical specs**;
only code/name/spec exact (or user-confirmed) matches may be marked as the same product.

### 4.5 Reliability, cost and privacy behaviour

- **Timeouts/retries:** connect ≤5 s, total ≤30 s backend (existing 60 s upstream; app 100 s stays).
  Retry only 429/5xx/timeouts, max 2, exponential backoff + jitter, honour `Retry-After`; never
  retry on 400/401/403 or invalid JSON. Include a request id and idempotency key to avoid double
  billing on retry. Circuit-break after N consecutive failures and fall back to local OCR/manual.
- **Rate limit:** per-user and global token buckets; current endpoint is 20/hour. Return 429 with
  `Retry-After`; queue offline scans on the device; never drop a draft silently.
- **Cost logging:** per call log `request_id`, `user_id`, `provider`, `model`, input/output tokens,
  `allowance` (Go), latency, HTTP status, estimated `cost_usd` from configured prices, and
  `needs_review`. Store metadata in a dedicated table (e.g. `wp_azin_ai_calls`), **not** customer
  text; redact phones/emails; no secrets. Add a daily cap and alert when exceeded.
- **Privacy:** default `AZIN_AI_DATA_REGION=local` and `AZIN_AI_ALLOW_IMAGE=false`; only OCR text
  leaves the device after local preprocessing/redaction; sending an image or customer data
  requires explicit opt-in. Never send documents for training. Self-hosted option is the default
  recommendation for confidential customer invoices; external providers only with owner approval
  and DPA/ToS review.
- **Fallback:** remote → `LocalAiService` (Gemma) → deterministic `InvoiceTextParser` →
  manual entry. On 503/`azin_ai_not_configured` the app already falls back; keep that behaviour.
  A failed AI call must never produce a "confident" price; it produces `needs_review`.

### 4.6 Concrete changes to the existing code (when implementation is approved)

1. `backend/.../class-azin-ai.php`: extract `AiProvider` adapter (OpenAI-compatible default; Go
   adds `x-opencode-session` and `/inference/go` base via `AZIN_AI_EXTRA_HEADERS`); add
   retry/timeout/circuit breaker, token usage + cost logging, JSON-schema validation, grounding
   check for numeric fields, per-field evidence/confidence, `verification_status`, and a
   catalog-match step; keep `/ai/extract` response backward compatible or add `/ai/extract/v2`.
2. `backend/.../class-azin-rest.php` + admin settings: expose provider config, daily cost cap,
   privacy switch and usage summary; do not expose the key.
3. `app/lib/core/services/ai_service.dart`: add `AiProviderInterface` + remote/local adapters and
   a fallback chain; send page/region metadata, receive per-field evidence; keep the 100 s timeout.
4. `app/lib/core/services/scan_service.dart`: pass per-page source info; never auto-insert draft
   rows into a proforma; persist `verification_status`; show warnings/uncertainty.
5. `app/lib/core/services/invoice_parser.dart`: keep deterministic parsing/matcher as the
   no-AI baseline and the post-AI validation oracle; unify field names with the V2 contract.
6. Tests: provider contract tests with a mock OpenAI-compatible server (no real key), timeout/429/
   invalid-JSON/grounding-failure cases, fallback tests, cost-log redaction tests, offline tests.

---

## 5. Bottom line

- OpenCode Go is **a real, documented API-backed coding subscription** — not only a CLI. That
  part of the prior assumption was wrong.
- It is **not** an OCR/document AI product and **not** a recommended backend for this app. The
  practical, lawful path is an OpenAI-compatible provider seam (self-hosted first; DeepSeek/GLM/
  OpenRouter only with owner approval), the same seam the existing `/ai/extract` already nearly
  implements, plus local OCR fallback and mandatory human verification.
- No OpenCode Go request was made; the `oc_sk_...` key format, limits and endpoints above are
  from official docs only. Any commercial use requires the owner's explicit approval.

## 6. Sources (fetched 2026-12-24)

- OpenCode intro: <https://opencode.ai/docs/> ("OpenCode is an open source coding agent"; Go is a
  $10/month subscription plan; "You can also try OpenCode Go").
- OpenCode Go: <https://opencode.ai/docs/console/go> (plans, endpoints, models, limits, `x-opencode-session`,
  usage endpoint, privacy/regions, 401/403 behaviour, `opencode.allowance`).
- Console API overview: <https://opencode.ai/docs/console/api/> (keys `oc_sk_...`, personal vs
  service-account keys, permissions, expiry, revocation).
- Harnesses / base URLs and sessions: <https://opencode.ai/docs/console/harnesses/> (Go base URL,
  OpenAI Chat Completions path, `x-opencode-session` requirement).
- Console intro: <https://opencode.ai/docs/console/> (what the Console is; Go/Go Plus/Go Teams).
