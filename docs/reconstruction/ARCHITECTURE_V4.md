# Azin Proforma V4 — Scan & AI Gateway architecture contract

Status: **implementation contract** (branch `feature/v4-scan-reconstruction`).
This document is the single source of truth for the next-version scan rebuild.
Production (`mohsenfathiai.ir`) and the published `v3.0.0` release are not
modified by this work.

## 1. Goals and non-goals

The primary success criterion is correct extraction of real proforma invoices
(handwritten or printed): item names, quantities, units, unit prices, row
totals, product codes/sizes and document totals, with every uncertain or
disagreed value visibly marked for human review. Internal Tesseract OCR is
optional and must never be a prerequisite for scanning when the remote vision
gateway is enabled.

Non-goals for this branch: publishing a release, changing production settings,
claiming a 1000-sample handwritten benchmark without a suitable labelled
dataset, or silently correcting model output. Financial values are validated
and flagged, not guessed.

## 2. Pipeline

### Images (camera / gallery)
1. Validate/read the picked file(s).
2. For every input image: decode + EXIF orientation + prepare a bounded JPEG
   for vision (preserve the untouched original for review/history).
3. When `remoteAi.enabled`: call the server gateway per page/image directly.
   Do **not** run Tesseract first and do **not** require a local OCR model.
4. After each page, validate/normalize the returned JSON with the existing
   deterministic `InvoiceTextParser.fromAiJson` (catalog matching, arithmetic,
   RTL/digit normalization, review flags).
5. Merge pages: items keep page/row context, header fields use first non-empty.
6. Review screen: original + processed image, model used, gateway/verification
   warnings, editable rows, rescan/retry with another model, history/compare.
7. "Open editor" creates the draft exactly once and saves via the existing
   offline-safe controller.

When remote AI is disabled (or after a remote failure): optional local AI and
finally optional Tesseract OCR may run. A missing local OCR model must never
be an error while remote vision is available.

### PDF (multi-page, typed or scanned)
1. Validate `%PDF-`, parse with Syncfusion; corrupt/password-protected PDFs
   produce plain-language Persian errors.
2. Rasterize **every** page (default max 15, configurable) to a bounded image;
   extract any text layer as optional OCR hint (typed PDFs), never as a hard
   requirement.
3. When remote AI is enabled: send every rendered page (up to the limit) to
   the gateway in order; an empty text layer is not an error. If a page image
   cannot be rendered, record the page warning; do not silently drop it.
4. When remote AI is disabled: existing local OCR path remains available; if
   no OCR model is installed the error must explain what to install.
5. Merge pages with the same rules as images. The old limit of 3 AI pages is
   removed for remote vision (new limit `maxAiPages`, default 15).

The model is chosen before the run and can be changed in the scan sheet/review
screen; "try another model" reruns the same input with the new model and keeps
the prior result in history/session for comparison. A rescan never erases a
previous history entry without explicit user action.

## 3. Server AI Gateway (`POST /ai/extract`)

### Request (JSON, authenticated, per-user rate limit preserved)
```
{
  "image_base64": "..." | null,
  "ocr_text": "..." | null,
  "hint": "..." | null,
  "model": "deepseek-v4.1-flash" | null,   // optional, allowlisted only
  "page": 1 | null,                        // 1-based page number
  "total_pages": 3 | null,
  "verify": true | false | null            // force/skip auto verification
}
```
Image bytes are magic-byte sniffed; still JPEG/PNG/WebP/GIF only, max 8 MB
decoded. API keys stay server-side and are never returned or logged.

### Model roles and defaults (OpenCode Go only; admin-configurable)
| Role | Default model | Reason |
|---|---|---|
| Primary | `deepseek-v4.1-flash` | 92% invoice / 97.33% price list (94.67% mean), 6.1 s mean, grounding-safe, low cost |
| Fallback(s) | `glm-5.4`, then `gemini-4-argon` | fast second attempt (9.7 s invoice; 83.09% two-image mean) before the stronger/slower/costlier Gemini (100% invoice, 32.4 s, grounding-safe); if GLM succeeds it is still independently verified by Gemini because `fallback_used` triggers verification |
| Verifier | `gemini-4-argon` | strongest measured accuracy (100% invoice, 4/4 rows exact, 0 ungrounded), different provider from primary; 32.4 s and high cost, so only for suspicious/forced results; never auto-replaces output |
| Optional picker | `glm-5.4`, `glm-5.3-flash`, `kimi-k3.2-flash`, `qwen3.8-max`, `minimax-m3` | benchmarked vision models; not chosen by name alone |

`gpt-6-luna`, `grok-4.7` (HTTP 403 region) and `claude-haiku-5-5` (HTTP 503
endpoint unavailable) are excluded from defaults. `deepseek-v4-pro` and
`glm-5.3` are text-only and must never be used for image extraction; they may
only support text-side checks in the future.

The benchmarker's own shortlist suggested `qwen3.8-max` as an advisory
verifier, but measured latency was 130.9 s on its successful retry (plus a
180 s timeout first) and it produced one ungrounded subtotal, which is not
compatible with a synchronous mobile request. `glm-5.4` was rejected as the
verifier because it produced two ungrounded money fields; it is used only as
the fast fallback and is always followed by the Gemini verifier. The verifier
is flag-only, so an optimistic agreement by a weaker model can never silently
replace primary values.

Benchmark evidence: `docs/ocr/evidence/v4-benchmark/REPORT.md` and
`docs/ocr/V4_MODEL_COMPARISON.md`. These are clean synthetic images, not real
handwriting. The benchmark prompt was the v4 benchmark prompt, not the
production Azin prompt; live gateway tests with the production prompt must be
run separately and reported honestly.

Settings (all in `azin_settings`, admin UI, sanitized):
- `remote_ai_fallback_models` — CSV of model ids, default `glm-5.4,gemini-4-argon` for OpenCode Go.
- `remote_ai_verifier_model` — default `gemini-4-argon` for OpenCode Go.
- `remote_ai_available_models` — CSV allowlist for the app picker; OpenCode
  default has the 7 benchmarked usable vision models.
- `remote_ai_verify_threshold` — 0..1, default 0.85.
- `remote_ai_max_attempts` — 1..6, default 4 (total primary/fallback attempts,
  excluding one optional verifier call).
For non-OpenCode providers, fallback/verifier defaults are empty unless the
admin configures them; no hardcoded OpenCode model ids are sent elsewhere.

### Gateway behaviour
- Candidate order: requested model (or configured primary), then configured
  primary if different, then fallback models, de-duplicated and capped by
  `max_attempts`.
- Fail over on network error, timeout, non-2xx, empty content, invalid JSON,
  or truncated/unparseable output (one same-model retry with a larger token
  budget when `finish_reason == "length"` and budget allows).
- Total wall-clock budget is bounded (~120 s) and each upstream call gets the
  remaining budget; a verifier is skipped with `unavailable` if too little
  time remains rather than hanging the mobile request.
- Each attempt records model, HTTP status, latency, safe status/error code and
  whether it was a length retry. Never expose keys or raw upstream errors.
- If the primary succeeds and verification is disabled/unavailable, output is
  still returned; if verification is required by policy but unavailable, the
  result is flagged for review with a warning.
- `verify` default = auto: run the verifier when the result has any
  `needs_review` item, any warning, confidence < threshold, empty items, or a
  fallback was used. `verify=true` always attempts it; `verify=false` skips.

### Deterministic validation (server + app)
- Preserve the audit fixes: prompt-injection framing, magic-byte MIME check,
  grounding checks, row-total/subtotal/declared-total consistency, discount
  type/value validation, duplicate rows and same-code-conflicting-price flags.
- Money is integer Toman in the API/app; decimal parsing is only a transport
  normalization. Rial (`IRR`) is preserved as printed and never silently
  converted; it forces review. Financial arithmetic in the app uses integer
  Toman (`InvoiceTotals.calculate`) and server checks must never rewrite money.
- Missing/unreadable quantity/unit/price is flagged and must not become a
  confident final row. Persian/Arabic digits are normalized to Latin.

### Verification comparison (critical fields only)
Compared: currency; seller/customer name, invoice number, date and customer
phone (normalized text/digits); total, payable, subtotal; item count; for each
aligned row: product code (case/space/punctuation normalized), normalized
description, quantity, unit price, row total. Header identity fields are
compared because the live production-prompt probe showed DeepSeek reading all
rows/totals correctly while misreading the invoice number and one phone digit.
Anything different is listed as `{field, primary, verifier}`. On any mismatch:
all items get `needs_review=true`, top-level `needs_review=true`, a Persian
warning names the differing fields, and the primary result is retained (never
silently replaced by the verifier). Equal critical fields => `agreed`; both
empty => `agreed_empty` with review flag. Verifier failure => `unavailable`,
output retained with review flag and warning.

### Response 200
```
{
  "engine": "remote",
  "provider": "opencode_go|openai_compatible",
  "model": "<used model id>",
  "requested_model": "...",
  "latency_ms": 1234,
  "usage": {"prompt_tokens": 0, "completion_tokens": 0, "total_tokens": 0},
  "raw_output": "<model assistant JSON text, bounded>",
  "raw_output_truncated": false,
  "gateway": {
    "requested_model": "...",
    "used_model": "...",
    "fallback_used": false,
    "attempts": [
      {"model":"...", "status":"ok|http_error|timeout|network|invalid_json|empty|truncated",
       "http_status":200, "latency_ms":123, "error":"safe_code|null", "length_retry":false}
    ],
    "verification": {
      "status":"not_needed|agreed|agreed_empty|disagreed|unavailable|disabled|skipped_same_model",
      "model":"glm-5.4|null", "latency_ms":0, "mismatches":[]
    }
  },
  "result": {
    "seller_name": null, "seller_phone": null, "seller_address": null,
    "customer_name": null, "customer_phone": null, "customer_address": null,
    "brand": null, "invoice_number": null, "date": null,
    "currency": "IRT|IRR|null", "page": 1, "total_pages": 1,
    "items": [{
      "raw_name": null, "description": "…", "product_code": null,
      "brand": null, "size": null, "spec": null,
      "quantity": 1, "unit": "عدد", "unit_price": null, "total": null,
      "discount": null, "tax": null, "confidence": null,
      "needs_review": true, "page": 1, "row": 1,
      "bbox": {"x":0.1,"y":0.2,"w":0.8,"h":0.1} | null
    }],
    "subtotal": null, "discount": null, "discount_type": null,
    "shipping": null, "tax_percent": null, "total": null, "payable": null,
    "valid_until": null, "notes": null, "warnings": [],
    "confidence": 0.0, "needs_review": true,
    "verification": { "status": "...", "model": "...", "mismatches": [] }
  }
}
```
Backward-compatible fields are retained (`customer_*`, `customer_*` are the
buyer fields; `description`, `product_code`, `brand`, `size`, `spec`,
`quantity`, `unit`, `unit_price`, `total`, discount/shipping/tax/totals).
`page`/`row` are assigned server-side (1-based row order within the page), not
invented printed row numbers. `bbox` is optional normalized `[x,y,w,h]` in
0..1; invalid/missing bbox is `null` and must never be fabricated. If the
model returns row discount/tax values, they are preserved but the row is
flagged for review because the current finance engine does not apply
per-row discount/tax into totals.

`discount` inside an item is a row-level Toman discount; top-level
`discount`/`discount_type` remain document-level and unchanged.

### Error responses
Existing 400/429/502/503 codes remain. If every candidate fails, return the
existing safe `azin_ai_upstream_error`/auth/rate-limit mapping with 502 and
`extra.gateway.attempts` where possible; never leak upstream bodies, keys or
raw prompts. The app maps errors to plain Persian and keeps any previous
result/history.

## 4. Flutter data and persistence contract

### Models (`app/lib/core/models/models.dart`)
- `RemoteAiInfo` adds `models: List<RemoteAiModelInfo>`, `fallbackModels`,
  `verifierModel`, `verifyThreshold`, `maxAttempts`; existing
  `enabled/provider/model` remain. Unknown/missing fields keep v3 defaults.
- `InvoiceItem` adds optional/defaulted fields: `rawName`, `confidence`
  (`double?`), `page`, `row`, `bbox` (`ItemBBox?`), `discount`, `tax`.
  Existing constructors/JSON remain compatible; `toJson` emits the new fields
  when set.
- `ExtractionResult` adds optional `sellerName/Phone/Address`, `page`,
  `totalPages`, `needsReview`, `verification` metadata; serialization for
  history plus `copyWith` must preserve all fields.

### Services
- `RemoteAiService.extract` gains `model`, `page`, `totalPages`, `verify`;
  returns a result map carrying `_model`, `_requested_model`, `_provider`,
  `_latency_ms`, `_gateway`, `_raw_output`, `_verification` for history. It
  must not put keys into requests/logs and keeps timeout aligned with the
  server budget.
- `PdfImportService` gains a vision-first path that rasterizes all pages
  (default 15) without requiring local OCR; the existing `extract` OCR path
  stays for offline/no-AI mode and existing tests.
- `ScanService.processImages`/`processPdf` accept an optional model id
  (through `RemoteAiService`) and optional cancel token; progress messages are
  real page/stage updates. When remote AI is enabled, local OCR is skipped as
  the primary path. Remote failures fall back to local AI/OCR only when
  available and always return an actionable warning; no silent success with
  empty items.
- Catalog matching stays in `InvoiceTextParser.fromAiJson` (preferred brand +
  normalized name/code/size); raw model names are never overwritten without a
  review flag.
- New `ScanHistoryStore` persists one JSON entry per scan under the app
  support directory, copying input/processed images so history survives
  cache cleanup. Fields: id, user id, timestamps, source, status, paths,
  page count, requested/used model, gateway/verification attempts, raw text,
  raw model output, normalized result JSON, warnings, error, duration,
  user-edited draft snapshots. Keep entries until explicit delete; cap raw
  output per entry (documented). History is scoped by authenticated user.

### UI (`features/scan/**`, review, history)
- Scan sheet: model picker (only server allowlisted models, role badges,
  default selected), accurate copy that remote vision is the primary engine
  and local OCR is optional; keep 5+ image selection and PDF support.
- Processing screen: real per-stage/per-page progress, cancel button, plain
  Persian error states, retry; no fake percentages.
- Review screen: original + processed image previews side-by-side/toggle,
  item rows with edit action, low-confidence/needs-review warnings, row tap
  highlights its bbox (or clearly says no region was returned — no fake box),
  model badge/verification summary, "rescan" and "try another model" actions,
  history entry button, compare-with-previous when a prior attempt exists.
- History screen: list/detail for the current user, entry metadata, raw/normalized
  outputs, errors, images, delete with confirmation, reopen/rescan. Rescan
  reuses stored input paths and never deletes prior entries automatically.
- Editor: preserve added item fields when saving/editing; saving an edited
  draft records a user-edit snapshot on the originating history entry when
  available. Existing editor/offline save behavior must stay intact.

### Cancel/retry
Cancel is cooperative between pages/requests: no further pages are sent after
cancel; the current HTTP request may finish, and its result is discarded with
an explicit "cancelled" state. Partial pages are not silently presented as a
complete document. Pause/resume of an in-flight HTTP request is not claimed;
history allows starting a new scan with the same inputs. Any resume/partial
behavior implemented must be tested and documented; otherwise record it as a
known limitation.

## 5. Testing and evidence
- PHP: full existing suite plus gateway unit tests with a mockable upstream
  (primary success, HTTP 500/429/403, timeout, empty, invalid JSON, length
  retry, fallback success, all fail, allowlist rejection, verifier agree /
  disagree / unavailable / skip, rate limit, settings sanitization, no secret
  leakage, page/row/bbox normalization).
- Flutter: existing full suite plus vision-first image path without OCR model,
  scanned/multi-page PDF without OCR, typed PDF with text hint, remote
  failure fallback, model selection, cancel, parser new fields, history
  persist/reload/delete, review/edit/rescan widgets, compare diff.
- Real OpenCode Go: bounded calls with the final production prompt/schema for
  primary/fallback/verifier and a degraded/rotated image; record exact calls,
  scores, latency, cost, failures. Explicitly labelled synthetic, not
  handwritten.
- PDF: ≥50 generation scenarios (pagination, long content, discounts/tax,
  RTL/font embedding, snapshot, page numbers, edge inputs) plus PDF import
  tests. No failed test hidden.
- Emulator/API/security/performance evidence via branch CI and local probes;
  release artifacts built only on this branch, never deployed/published
  without owner approval.

## 6. Ownership during implementation
- `gateway-dev`: backend AI/config/admin/rest + PHP tests/docs for gateway.
- `scan-core-dev`: Flutter models/services (RemoteAi/PDF/Scan/History/
  InvoiceItem/ExtractionResult/providers/app_controller wiring) + core tests.
- `scan-ui-dev`: features/scan screens, history UI, editor hook + widget tests.
- `pdf-qa`: ≥50 PDF generation scenarios + report (test-only).
- Lead: contract, integration, full suites, real live probes, CI, build,
  final docs/release approval package.
No agent commits/pushes or touches production. Shared files are modified only
by their owner; any cross-owner change goes through the lead.

## 7. Honest limitations carried forward
- No owner-supplied invoice ZIP/images were found in the workspace/host
  search; the ≥1000 real handwritten invoice benchmark is BLOCKED pending
  lawful labelled data (see `DATASET_AND_SAMPLES_AUDIT.md`). Synthetic
  benchmark numbers are not real handwriting accuracy.
- Tesseract remains an optional offline fallback, not a primary engine.
- Manifest cryptographic signing remains an upstream release risk from the
  audit; this branch does not claim it is solved.
- Production configuration/deployment is untouched until explicit owner
  approval; admin defaults above are applied only when the new backend is
  actually installed and configured.
