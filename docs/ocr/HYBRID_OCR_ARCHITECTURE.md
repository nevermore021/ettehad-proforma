# Hybrid OCR Architecture — from image to verified draft (V2)

Requirement IDs: **HYB-1, OCR-1, OCR-2, AI-2, AI-3, OCRU-1, SEC-OCR-1, LAB-1/2**.
Status: **design**; no product code was modified by the OCR-lab task. Measurements behind every
"gate" are in [`OCR_ENGINE_BENCHMARK.md`](OCR_ENGINE_BENCHMARK.md) and
[`OCR_ERROR_ANALYSIS.md`](OCR_ERROR_ANALYSIS.md).
**Reality check first:** the measured Persian-digit amount accuracy is **0/12** for every tested
engine and 0/12 on real handwritten pages, so the auto-accept gate in §9 **fails today**. This
architecture is therefore built around *draft + evidence + mandatory human verification*, not
around automatic pricing. Nothing in this document claims the ≥95 % OCR-1 goal is met.

---

## 1. Principles

1. **Human-in-the-loop by default.** OCR and AI produce a draft with evidence; only a human
   confirmation turns a row into a price/quantity in a proforma. Uncertainty is never hidden.
2. **No invented numbers.** A `product_code`, `unit_price`, `total_price`, `quantity` is either
   grounded in the image/OCR text or `null` + `needs_review`. An AI suggestion cannot override
   evidence; a semantic catalog match is never "the same product".
3. **Local first, external only with opt-in.** OCR runs on the device by default; images and
   customer data leave the device only through the backend gateway after explicit configuration
   and owner approval. Keys live only on the server.
4. **Every field is traceable.** Each value carries `source_page`, `source_region`
   (box or char span), engine/model/setting, and `verification_status`.
5. **Measure before enabling.** Preprocessing/routing/model choices are enabled only after an A/B
   on labelled data (real, not only synthetic). Current measurements are stated per stage below.
6. **Layered engines, not one engine.** Deterministic parser, OCR, numeric checks, optional
   server-side second opinion and optional AI are independent and replaceable.
7. **Draft survives failure.** Offline, cancelled or failed OCR/AI never loses the image or the
   user's edits; drafts persist and resume.

---

## 2. End-to-end pipeline

```
capture / import
  → input-type + quality check
  → per-page preprocessing (recorded A/B, only measured winners enabled)
  → printed vs handwritten routing
  → OCR (text + word/line boxes)
  → structure / table reconstruction (row × column cells)
  → digit & unit normalisation (Persian/Arabic → ASCII, separators, currency)
  → field extraction (product_name, brand, product_code, quantity, unit, unit_price,
     total_price, currency …)
  → deterministic validation + catalog matching (exact → fuzzy → semantic suggestion)
  → confidence / uncertainty (per field + arithmetic cross-checks)
  → human verification (image ⇄ text ⇄ fields; accept / reject / edit per row)
  → persistence (draft → confirmed snapshot → proforma; audit trail)
```

### 2.1 Stage detail, gates and measured evidence

| # | Stage | Input → output | What to do | Measured evidence / gate |
|---|---|---|---|---|
| 0 | **Ingest** | camera/gallery/PDF → page images + metadata | EXIF-bake orientation; cap long side (app uses 2200 px, upscale small to 1500); keep original untouched; decode PDF: use text layer when present (`pdf_import_service.dart` / backend PDF), else rasterise at 300 dpi; hash image (dedupe); record `source_type` (camera/gallery/pdf) and `page`. | Not measured in this task. v1: native PDF text is preferred when selectable. |
| 1 | **Preprocess** | page → `ocrPath` (+ optional `aiPath`) | Stages: EXIF/orientation, resize, deskew (Hough; only if |angle|>0.5°), perspective correction (document-edge detection), denoise (bilateral/median), contrast/CLAHE, binarisation, numeric-region crop, text-region detection. **Record which stages ran** per page. | Measured on synthetic clean invoice (Tesseract best fas psm3): `app_gray` (gray, contrast 1.18, brightness 1.025) CER 0.4986→**0.4658**, checklist 13→14/17; `upscale2x` CER **0.2932** (best text gain), 2× time, +80 MB; `otsu` 0.4767, `autocontrast+unsharp` 0.4685 = no meaningful gain; **all amounts still 0/12**. Deskew/perspective/denoise/crop were **not** evaluated (no-op on the clean synthetic image) → do not enable by claim; A/B on real photos first. |
| 2 | **Route: printed vs handwritten** | page (+ OCR conf, stroke signals) → `printed` \| `handwritten` \| `unknown` | Heuristics: Tesseract confidence and word-height regularity, stroke-width variance, background/photo statistics, user hint ("دست‌نویس" toggle). **Conservative default:** if uncertain → handwritten path. Handwritten path = manual entry with image, OCR only as assistive hint. | Measured: real Persian handwriting (mr3z4) Tesseract CER **0.7241**, RapidOCR **0.7913**; Arabic khatt 0.6612; English GNHK 0.6524. **No engine is usable for handwriting → no auto-extraction.** No printed-vs-handwritten classifier was trained/validated here. |
| 3 | **OCR** | `ocrPath` → text + word/line boxes (`hOCR`/TSV) | On device: `TesseractOcrEngine` (`flutter_tesseract_ocr`, `tessdata_best fas`). **Do not auto-combine `fas+eng`** for Persian digits (measured: app-path `fas+eng` psm4 app_gray CER 0.2890, 6/17 vs `fas` CER 0.2288, 14/17). Choose PSM 4 for this invoice layout; PSM 6 as a retry on low quality. Use `extractHocr` when available to keep boxes for `source_region`. Server-side second opinion (optional, not on phone): RapidOCR + `arabic_PP-OCRv5_mobile_rec` ONNX + RTL `visual_to_logical` fix; measured CER 0.3877, 13/17, 15.5 s CPU, 97 MB — text-only cross-check, never the amount authority. | Table of all measured settings: benchmark §3. `eng` only is useless for Persian text (0/17); `fas` only misses Latin digits (0/12 on latin control). |
| 4 | **Structure / table** | word boxes → rows, columns, cells | Group words into lines by y; detect table ruling lines (morphology) if present; cluster x-centres into columns (header anchors: شرح کالا / تعداد / واحد / قیمت واحد / مبلغ کل); assign cells by box overlap; per-cell re-OCR for numeric columns with PSM 6/7 on a tight crop; reconstruct rows and totals; flag missing/ambiguous cells. Later: PP-Structure / table models if a measured need appears. | **Not directly measured**: checklist/line-order metrics are lenient. Observed failures: amount columns collapse to garbage (`را۱`, `رترد`) or truncated text (`2,650,00`) — this stage is required. Numeric-cell accuracy must be added to the metrics (future). |
| 5 | **Digit / unit normalisation** | cell/raw text → canonical tokens | Persian `۰-۹` and Arabic-Indic `٠-٩` → `0-9`; strip `٬`/`,`/`،` thousands; keep `.` decimal; reject tokens with multiple separators / impossible grouping; unify Arabic letter variants; parse dates (Persian `1405/02/22`), phone, codes as strings (preserve leading zeros); **currency** from document labels (ریال/تومان) — never convert silently; unit mapping (عدد، متر، کیلوگرم، بسته، شاخه …); keep `raw_token` next to `normalized`. | Measured: normalisation is applied in `metrics.py`; on the synthetic invoice the misread cores are digit substitutions/truncations (e.g. `2650` ⊆ `2650000`), so normalisation alone cannot fix them. Do not "repair" amounts by guessing digits. |
| 6 | **Field extraction** | rows/cells → structured draft | Deterministic first: `InvoiceTextParser` (parse rows, qty, unit, prices, totals, dates, customer) and `CatalogMatcher`. AI (if enabled) only proposes JSON: product_name, brand, product_code, quantity, unit, unit_price, total_price, currency, with evidence; strict schema; `null` when unclear; no price/code invention. Merge rule: deterministic evidence wins; AI may reorder/typo-correct text but a numeric value needs a grounded OCR token. | Measured extraction (Tesseract best psm4 app_gray): 4/4 item lines present, 4/4 `عدد`, 1/4 codes, **0/12 amounts**; all 3 non-GT numeric tokens are misread codes. AI layer not live-tested (no key). |
| 7 | **Catalog matching** | draft rows → suggestions | 1) exact `product_code` (case/space-normalised) in current price-list version; 2) exact normalised name/spec; 3) fuzzy (token/char similarity, e.g. rapidfuzz) with score + reason; 4) semantic (OpenEmbed/Yalda/embedding, optional) with score + reason — **suggestion only**. Never auto-link by numeric similarity; never treat semantic similarity as identical technical spec; unmatched → custom/needs_review. Versioned catalog snapshot; price always comes from the confirmed catalog row, never from OCR or AI. | OCR-2 requires exact → fuzzy → semantic with reasons. No matching benchmark yet; `CatalogMatcher` exists in `invoice_parser.dart`. `OpenEmbed` is an embedding family (not OCR); GPU needed; not evaluated. |
| 8 | **Confidence / uncertainty** | draft + checks → per-field confidence + status | Per-field confidence combines OCR confidence (word/line), normalisation validity, arithmetic checks (qty×unit≈total within rounding), row-sum vs total, VAT/discount consistency, cross-engine agreement, handwriting flag. Any failed check or missing evidence → `needs_review`. Use calibrated thresholds from the benchmark; **do not** use the v1 `OcrQuality` heuristic as the only gate. | Observed: good text (CER 0.2288, 14/17) with 0/12 amounts → a text-level confidence cannot gate money fields. `OcrQuality` may stay as a coarse "is this text usable" hint only. |
| 9 | **Human verification** | draft → accepted/rejected rows | UI: image (zoom, source-region highlight) beside OCR text beside editable fields; per-row accept/reject; edit price/unit/code; "مشابه" suggestions clearly marked; unresolved/uncertain flagged; final "تأیید" by user; rejected items kept. Offline draft saved and resumed. | OCRU-1. Not implemented in this task; currently `scan_processing_screen.dart` / `scan_sheet.dart` / `invoice_preview_screen.dart` are the places to extend. |
| 10 | **Persistence** | verified rows → draft → proforma | Draft tables (§5) then existing invoice snapshot: `wp_azin_invoices` (`items_json`, `currency`, `brand_id`, `price_list_version`, `source`, `meta_json`), immutable when issued (`Azin_Invoices` locked/issued logic), server recomputes totals. Persist source page/region, engine/model/sha, reviewer, timestamps, `verification_status`, uncertainty explanation. Do **not** write OCR/AI values into a catalog price table. | Existing invoice schema verified in `class-azin-db.php`, `class-azin-invoices.php`. `source` column currently `'manual'` etc. — extend allowed values with `ocr_verified` (needs migration). |

---

## 3. Structured output contract (HYB-1)

One row per accepted/reviewed product. All fields are required in the draft object; `null`
means "not clearly present", never a guess. (The schema names come from HYB-1 / SEC-OCR-1.)

```json
{
  "draft_id": "d_01J...",
  "document": {
    "source_type": "camera",
    "pages": [{"page": 1, "image_sha256": "…", "width": 1500, "height": 1800}],
    "language": "fa",
    "doc_type": "proforma_invoice"
  },
  "engine": {
    "ocr": "tesseract4android", "model": "tessdata_best/fas", "langs": ["fas"], "psm": 4,
    "preprocess": ["exif", "resize2200", "grayscale", "contrast1.18"],
    "handwritten": false,
    "ai_provider": null, "ai_model": null
  },
  "items": [
    {
      "row_index": 1,
      "product_name": "زانویی ۹۰ درجه ۶ اینچ درزدار",
      "brand": null,
      "product_code": null,
      "quantity": 4,
      "unit": "عدد",
      "unit_price": null,
      "total_price": null,
      "currency": "IRR",
      "source_page": 1,
      "source_region": {"x": 100, "y": 690, "w": 62, "h": 34},
      "raw_text": "۱ زانویی ۹۰ درجه ۶ اینچ درزدار ۴ عدد را۱",
      "raw_numeric_tokens": ["۱", "۹۰", "۶", "۴", "را۱"],
      "confidence": {"ocr": 0.71, "field": 0.20, "overall": 0.25},
      "verification_status": "needs_review",
      "evidence": {"amount_found": false, "notes": ["مبلغ با اطمینان خوانده نشد"]},
      "catalog_match": {"type": "none", "score": null, "reason": "کد/نام دقیق یافت نشد"},
      "similar_products": [],
      "warnings": ["unit_price_missing", "person_digit_confusion"]
    }
  ],
  "totals": {
    "subtotal": null, "discount": null, "tax": null, "payable": null, "currency": "IRR",
    "checks": [{"name": "sum_rows_equals_total", "status": "unknown"}]
  },
  "status": "draft",
  "needs_review": true
}
```

`verification_status` values: `needs_review` (default; blocked from proforma), `ai_suggested`
(AI proposed, no human yet), `user_confirmed` (human accepted after seeing evidence),
`rejected` (kept for audit, excluded from totals). Only `user_confirmed` rows may enter a
proforma. `source_region` is in **original image pixel coordinates** (or `{page, char_start,
char_end}` when only text is available); the UI maps it to the thumbnail.

---

## 4. Confidence & gating rules

- **Field-level gates (draft becomes confirmable):**
  - `amounts`: a value is confirmable only if it is a complete numeric token in the OCR text /
    cell crop and the human accepts it. Missing/truncated/substituted → `needs_review`.
  - `codes`: exact match to a token; if the code is absent or differs by 1–2 chars from another
    read (e.g. `0331` vs `0231`) → `needs_review`; never auto-correct a code.
  - `quantity`: integer > 0 from the quantity column; ambiguous → null.
  - `unit`: from the unit cell or document convention; do not silently default to `عدد` without
    showing it as an assumption.
  - `arithmetic`: if `unit_price` and `quantity` and row total exist, check within rounding;
    mismatch → `needs_review` (do not overwrite either value).
- **Document gate:** auto-confirm is allowed only when **all** rows pass and the measured amount
  exact rate on the held-out real test set is ≥ **95 %** (OCR-1 target) with no serious
  hallucination. **Current measured rate: 0/12 (synthetic) and 0/12 (real handwriting)** → every
  row and document stays `needs_review`.
- **Thresholds:** any numeric threshold (e.g. 95 % amounts, max CER for auto text, fuzzy match
  cut-off) is a product decision; mark `ASSUMPTION` until the owner confirms. The 95 % figure is
  from OCR-1; others are proposals.
- **Handwriting gate:** any `handwritten` / `unknown` page → no auto-extraction; only manual
  entry with optional OCR hint. This follows the measured 0.72–0.79 CER on real Persian HWR.
- **No guessing repair:** never "correct" a price by multiplication or by matching a catalog
  price. If `qty×price ≠ total`, flag; do not choose one.

---

## 5. Data model and persistence

Existing (verified):
- `wp_azin_invoices` — `id, user_id, number, status, currency('IRT'), brand_id, brand_name,
  price_list_version, customer_name, customer_phone, customer_address, items_json, subtotal,
  discount_*, shipping, tax_percent, tax_amount, total, notes, source('manual'), pdf_url,
  meta_json, revision, root_invoice_id, supersedes_id, is_current, issued_at, locked_at, …`.
  Totals are recomputed server-side; issued documents are immutable.
- `wp_azin_ocr_jobs` (via `Azin_OCR`, `/ocr/jobs`) — `user_id, source_type('camera'|'gallery'|
  'pdf'), engine, status('success'|'fallback'|'failed'), confidence, duration_ms, items_count,
  text_excerpt(600), error(2000), created_at`. Currently telemetry only, 60/hour, text excerpt
  bounded. **It is not a draft store.**
- `wp_azin_idempotency`, `wp_azin_price_versions` etc. exist.

Add (design; requires migration and tests):
- `wp_azin_ocr_drafts` — `id, user_id, status('draft'|'in_review'|'confirmed'|'discarded'),
  source_type, pages_json, engine_json, language, doc_type, totals_json, created_at,
  updated_at, confirmed_at`.
- `wp_azin_ocr_items` — `id, draft_id, row_index, product_name, brand, product_code, quantity,
  unit, unit_price, total_price, currency, source_page, source_region_json, raw_text,
  raw_numeric_json, confidence_json, verification_status, evidence_json, catalog_match_json,
  warnings_json, reviewer_id, reviewed_at`. (Only `user_confirmed` rows are copied into the
  invoice snapshot.)
- `wp_azin_ocr_review_events` — `id, draft_id, item_id, user_id, action('accept'|'reject'|
  'edit'|'recheck'), before_json, after_json, reason, created_at` (audit, LAB-2 feedback).
- `wp_azin_ai_calls` — `id, user_id, draft_id, provider, model, request_id, tokens_in,
  tokens_out, allowance_json, latency_ms, status, cost_micro_usd, created_at` (metadata only;
  no customer text; see `OPENCODE_GO_INTEGRATION.md` §4.5).
- Add `source` value `ocr_verified` to invoices (and `meta_json` keeps draft id, engine hash,
  reviewer, verification timestamps) — or keep `manual` and record `ocr_verified` in meta if
  avoiding an enum change.
- Keep `wp_azin_ocr_jobs` as aggregate telemetry (extend `engine` to include model/setting).

Privacy: drafts/images are per-user, access-controlled like invoices; no cross-user listing;
retention/cleanup policy; original uploads stored privately; logs never contain keys; text
excerpt ≤600 chars as today.

---

## 6. Integration map (files that exist today → what to change)

> Verified by reading the files. This task **did not modify** product code.

| File | Current role (verified) | Target change |
|---|---|---|
| `app/lib/core/services/ocr_service.dart` | `OcrEngine` seam, `TesseractOcrEngine` (flutter_tesseract_ocr, `tessdata_best`, `preserve_interword_spaces=1`, `user_defined_dpi=300`), `ImagePreprocessor` (EXIF, ≤2200/upscale 1500, grayscale+contrast 1.18/brightness 0.025, JPEG 91), `OcrService.recognizeImage` (language `fas+eng` if both installed; PSM 4 default; retry PSM 6 when `OcrQuality.low`; `OcrQuality` heuristic) | Expose `extractHocr`/word boxes; choose language by script detection (not always `fas+eng`); return per-word confidence + boxes; split numeric-cell crop/PSM 7/6 retry; add `handwritingLikely` flag; replace single quality gate with per-field numeric gate; return OCR engine/model/version/hash metadata in `OcrReading`. |
| `app/lib/core/services/scan_service.dart` | Orchestrator: `processImages` (OCR → AI → parser → review), `processPdf`, `_finish`, `_tryRemote`, `_tryLocal`; callbacks for progress; AI result → `ExtractionResult` | Add pipeline stages: route (printed/handwritten), structure/table, digit normalisation, evidence mapping (`source_page/region`), draft creation with `needs_review`; handwritten/unknown → manual path; pass page metadata to remote AI; never auto-accept; persist draft + offline resume. |
| `app/lib/core/services/invoice_parser.dart` | `InvoiceTextParser` deterministic parsing; `CatalogMatcher`; `ExtractionResult`; `aiSystemPrompt` (current prompt/schema); totals validation around line 1219 | Align to the V2 field schema (`product_name, brand, product_code, quantity, unit, unit_price, total_price, currency, source_page, source_region, confidence, verification_status`); add numeric grounding/evidence; add fuzzy + semantic matching hooks with reason/score; keep exact matching first; flag ambiguous matches. |
| `app/lib/core/services/ai_service.dart` | `RemoteAiService.extract` → `ai/extract`, timeout 100 s, ocr_text ≤12 000, optional image_base64 ≤7 MB, fallback on 503/`azin_ai_not_configured`; `LocalAiService` (Gemma 4 E2B) with JSON parse | Introduce `AiProviderInterface` + remote/local adapters + fallback chain (design in `OPENCODE_GO_INTEGRATION.md` §4.2); send page/region and structured request; receive per-field evidence + `uncertainty_explanation`; keep keys server-side. |
| `app/lib/core/services/pdf_import_service.dart`, `invoice_pdf_service.dart` | PDF import / invoice PDF generation | Use native PDF text layer when available; only rasterise/OCR scanned pages; carry page numbers into `source_page`. |
| `app/lib/core/services/model_manager.dart` | Model download/verify (per `docs/MODELS.md`) | If a new engine/model is introduced, verify size+SHA-256 and record hash in draft; keep `fas`/`eng` selectable. |
| `app/lib/features/scan/scan_sheet.dart`, `scan_processing_screen.dart` | Scan entry and processing UI/progress | Add source preview, route/handwriting hints, progress by stage, offline draft/resume, error states. |
| `app/lib/features/invoices/invoice_preview_screen.dart` | Proforma preview/confirm | Add review UI: image region ⇄ OCR text ⇄ editable fields; per-row accept/reject; show confidence + unresolved warnings; block confirm while `needs_review` rows remain; "similar products" suggestions labelled as suggestions. |
| `backend/wordpress-plugin/includes/class-azin-ai.php` | `POST /ai/extract` OpenAI-compatible gateway; auth; 20/h; 60 s upstream; strict JSON; normalises to current schema; 503 `azin_ai_not_configured` | Provider adapter + config (see OpenCode doc §4.3–4.6); retries/timeouts/circuit breaker; grounding of numeric fields; per-field evidence; `verification_status`; catalog-match step; cost/usage logging; `/ai/extract/v2` (keep v1). |
| `backend/wordpress-plugin/includes/class-azin-ocr.php` | `POST /ocr/jobs` telemetry (camera/gallery/pdf; success/fallback/failed; confidence; duration; items_count; text_excerpt 600; error 2000; 60/h) | Expand engine metadata (model/hash/psm/preprocess/route) and add draft-review telemetry; keep telemetry separate from drafts. |
| `backend/wordpress-plugin/includes/class-azin-db.php` | Table definitions (`invoices_table()`, OCR jobs, idempotency, price versions …) | Add draft/item/review/ai-call tables (§5) with migration + rollback; never store secrets. |
| `backend/wordpress-plugin/includes/class-azin-invoices.php` | Server-side total recalculation; immutable issued invoices; snapshot; `source`, `meta_json` | Accept only `user_confirmed` rows; recompute totals; store draft id/engine/verification audit in `meta_json`; add `ocr_verified` source (migration) or meta flag. |
| `backend/wordpress-plugin/includes/class-azin-catalog.php` (+ `class-azin-rest.php`) | Catalog search / routes | Add exact→fuzzy→semantic match endpoint returning score+reason; never auto-link; price from catalog version only. |
| `scripts/ocr-lab/*` (this task) | Reproducible benchmark: `metrics.py`, `run_tesseract*.mjs`, `run_rapidocr.py`, `run_easyocr.py`, `preprocess.py`, `prepare_gnhk.py`, `bench_*`, `error_analysis.py`, `build_evidence.py` | Feed LAB-1: rerun on new datasets/reports; store CER/WER/amount/code/unit checks, timings, hallucination classification per model version. |
| `docs/ocr/*` | This architecture + benchmark + error analysis + provider doc; ocr-data agent owns dataset catalog/GT docs | Keep measurements linked to evidence JSONs. |

---

## 7. Local / privacy options

- **Mode A (default, recommended): fully local.** On-device OCR (Tesseract) + on-device parsing
  + optional on-device Gemma (if the device supports it). No network. Images stay on the phone.
  This is currently the only mode that works without external approval.
- **Mode B: local OCR + server-side deterministic parsing** (no external AI). Text (no image) is
  sent to our own backend; server uses `InvoiceTextParser`, arithmetic, catalog matching; data
  stays with the company. Requires the app's own HTTPS API (already exists).
- **Mode C: local OCR + external AI (opt-in).** Only OCR text, after redaction (no customer phone/
  address/name where not needed); image only if the owner explicitly enables `AZIN_AI_ALLOW_IMAGE`.
  Provider chosen in the backend; keys server-side; data-region/retention/DPA reviewed; consent
  recorded. Disabled by default. OpenCode Go is not recommended (see its doc).
- **Redaction:** strip customer name/phone/address, or replace with placeholders, before external
  AI; never send raw images or full documents to an external provider without approval.
- **Logging:** no raw customer text in cost logs; existing OCR telemetry excerpt is capped at 600
  chars — review before enabling in production; error logs must not include keys or base64.
- **Retention:** drafts and images per-user, cleanup policy; external provider retention per
  contract (OpenCode Go table 0/30/55 days; self-hosted = none).
- **Offline:** OCR + parser + manual entry work offline; drafts saved locally and synced; AI
  optional and can fail without losing work (fallback chain local/parser/manual).

---

## 8. Measurement plan (LAB-1 / LAB-2)

- **Datasets:** keep synthetic separate from real; train/dev/test **by source page** (no leakage);
  real Persian invoices with prices are still missing → **BLOCKER**; handwritten research data
  (`mr3z4` CC-BY-NC-SA) must not be used for commercial training.
- **Metrics per model/version:** CER, WER, amount exact (and per-field: qty, unit, code, line
  order), hallucination classification (misread / truncated / unexplained), per-cell table
  accuracy, latency, peak RAM, cost. Current implementation: `scripts/ocr-lab/metrics.py` +
  `error_analysis.py`; extend with table-cell and per-field checks.
- **Failure capture:** rejected rows + corrected values + source image region feed a review
  set; only with permission (LAB-2). Never auto-train on user data.
- **Benchmark history:** store run metadata (engine, model hash, params, dataset revision) and
  compare versions (the `evidence/*.json` format is a start; move to DB for LAB-1).
- **Acceptance gate:** real test amount exact ≥95 % (OCR-1), no critical numeric hallucination,
  code/unit ≥ target (owner to set; ASSUMPTION), human-review time acceptable. Today: **0 %**
  amounts → gate fails; do not mark OCR-1 complete.

---

## 9. Rollout (gated)

| Phase | Content | Exit criterion |
|---|---|---|
| **P0 (now)** | Keep Tesseract `fas` psm4; stop auto-selecting `fas+eng`; mark every numeric field `needs_review`; ensure no OCR/AI value reaches a proforma without user confirmation; keep the existing manual entry path. | Human-confirm flow verified; no auto-accept path; tests for `needs_review`. |
| **P1** | Add word boxes (`hOCR`), numeric-cell crops, per-cell PSM 7/6, per-field evidence + arithmetic checks; review UI with region highlight. | Amount exact on a **real** Persian invoice test set measured; gate ≥95 % before auto-accept. |
| **P2** | Evaluate printed-Persian alternatives (Ketab OCR; PP-Structure; server-side RapidOCR second opinion); A/B on real invoices; only measured winners enabled. | Documented benchmark delta; no regression on codes/units. |
| **P3** | Handwriting: evaluate models on real Persian HWR (not mr3z4 for commercial); otherwise manual+assist only. | CER/amount target met on independent test; else stay manual. |
| **P4** | AI extraction with grounding/uncertainty; provider seam; cost caps; fallback; external AI only after owner approval. | Contract/redaction/fallback tests; zero ungrounded prices accepted. |

---

## 10. Open decisions / assumptions / blockers

- **ASSUMPTION:** auto-accept thresholds besides the OCR-1 95 % amount target (e.g. fuzzy-match
  cut-off, max CER) are not defined by the owner; default to no auto-accept.
- **BLOCKER:** no real Persian invoice with prices/Ground Truth yet; real HWR only research-
  licensed; Android device OCR not benchmarked; no Persian-specific PaddleOCR/Ketab/HWR
  measurement; AI providers not live-tested (no key/payment).
- **ASSUMPTION:** on-device Gemma remains optional and unverified; a server-side VLM/OCR may be
  needed for real gains (needs GPU/approval).
- **Known risk:** `OcrQuality` heuristic and overall OCR confidence do not predict amount
  correctness (measured: good text, 0/12 amounts). Do not use them as the only acceptance signal.
- **Known risk:** catalog fuzzy/semantic matches can look authoritative; enforce exact-code
  priority and "suggestion" labelling.
- **Known risk:** sending customer documents to any external provider may violate privacy/ToS;
  local mode is the default and OpenCode Go is not recommended.
