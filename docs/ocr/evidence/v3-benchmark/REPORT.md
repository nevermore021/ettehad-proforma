# V3 vision benchmark — OpenCode Go (evidence report)

Generated: 2026-12-28 12:03:38Z · runner v1.0.0 · scoring v1.0.0 · schema `v3-vision-benchmark-results/1`

## Summary

- **Top weighted score:** `deepseek-v4.1-flash` at **94.7%** (mean of 2 image scores); mean latency 6.12 s; provider-reported list cost $0.001153.
- Required calls: 6 attempt(s) for 6 model×image cases; 6/6 cases returned valid JSON. Extra text-only probe(s): glm-5.3 HTTP 400.
- Models: `glm-5.4`, `glm-5.3-flash`, `deepseek-v4.1-flash`; images: `synthetic-invoice` (1500×1800), `price-list-codes` (1500×1230).
- Raw responses are kept outside the repo at `../_work/v3-vision-raw/benchmark-20261228T120245Z` (sanitised); evidence JSON holds sanitised content, usage and scores.

## Methodology

- **Images:** synthetic Persian proforma invoice (`synthetic-invoice.png`, 1500×1800, 4 rows) and synthetic price list (`price-list-codes.png`, 1500×1230, 6 coded rows), rendered from repo HTML. Both image SHA-256 values match the structured GT in `scripts/ocr-lab/gt/v3/`; source HTML hashes were also verified. No real customer data.
- **GT:** transcribed from the HTML sources, never from model output. Scores come from the deterministic `v3_vision_scoring.mjs` (v1.0.0); self-test: passed (95 assertions).
- **Call shape:** `POST https://opencode.ai/zen/go/v1/chat/completions` (OpenAI-compatible); one user message with the same text prompt followed by `image_url` data PNG; headers `Authorization: Bearer <redacted>`, `Content-Type: application/json`, `x-opencode-session: <redacted>`, `User-Agent: azin-proforma/3.0`; `max_tokens=12000`, `temperature=0.1`, `thinking={"type":"disabled"}`; timeout 180000 ms; up to 1 retry attempt(s).
- **Comparability:** identical prompt, image payload, sampling and thinking settings for every model and image. The exact prompt and weights are stored in `results.json` (`run.prompt`, `run.scoring`).
- **Scoring:** per-image weighted composite (weights sum to 1); overall score = mean of the two per-image composites. Row matching is 1:1 by description similarity (≥0.5, row-number bonus); absent fields must be `null` (null discipline is rewarded); values not printed on the document are counted as ungrounded. Character similarity = 1 − Levenshtein edit rate over brand/customer/item-description text after light normalisation.
- **Retries:** one extra attempt for network/HTTP 408/429/5xx, empty content, non-JSON response body, or `finish_reason=length` (larger token budget); model formatting errors (invalid JSON with `finish_reason=stop`) are not retried and score zero.
- **Secrets:** key/session loaded only at runtime from env or the external config; redacted before any evidence write and asserted absent; never committed.

## Model availability

| Model ID | `/models` input modalities | Image input | Benchmarked | Evidence |
|---|---|---|---|---|
| `glm-5.4` | text, image/jpeg, image/png, application/pdf | yes | 2/2 JSON-valid | /models snapshot input modalities: [text, image/jpeg, image/png, application/pdf]; lead: Lead verified vision input; benchmark: 2/2 JSON-valid cases, 2/2 HTTP 200 |
| `glm-5.3-flash` | text, image/jpeg, image/png, video/mp4, video/x-matroska, video/quicktime | yes | 2/2 JSON-valid | /models snapshot input modalities: [text, image/jpeg, image/png, video/mp4, video/x-matroska, video/quicktime]; lead: Lead verified vision input; benchmark: 2/2 JSON-valid cases, 2/2 HTTP 200 |
| `deepseek-v4.1-flash` | text, image/jpeg, image/png, image/gif, image/webp | yes | 2/2 JSON-valid | /models snapshot input modalities: [text, image/jpeg, image/png, image/gif, image/webp]; lead: Lead verified vision input with thinking disabled (~5 s); benchmark: 2/2 JSON-valid cases, 2/2 HTTP 200 |
| `glm-5.3` | text | no (live probe HTTP 400) | no (text-only probe only) | /models snapshot input modalities: [text]; lead: Lead probe: image request rejected with HTTP 400; this run live image probe: HTTP 400 (image rejected/failed) |
| `deepseek-v4-pro` | text | no | no | /models snapshot input modalities: [text]; lead: Lead probe: image request rejected with HTTP 400; not re-called in this run; not benchmarked in this run |
| `glm-5.3-fast` | text | no | no | /models snapshot input modalities: [text]; lead: /models lists text input only; not live-probed in this run; not benchmarked in this run |
| `deepseek-v4.1-flash-fast` | text, image/jpeg, image/png, image/gif, image/webp | yes | no | /models snapshot input modalities: [text, image/jpeg, image/png, image/gif, image/webp]; lead: /models lists image input; not benchmarked in this run; not benchmarked in this run |

*Text-only rows are not part of the six-call vision comparison. `glm-5.3` was additionally probed with one image request in this run; `deepseek-v4-pro` was not re-called (lead instruction) and cites the lead probe + `/models`; `glm-5.3-fast` and `deepseek-v4.1-flash-fast` were not requested for benchmarking.*

## Per-model scores (per image)

Weighted score is the composite for that image (%). Field columns are exact-match rates over GT rows; `Payable`, `Brand` and `Invoice no` are scalar checks (`✓` also means correctly `null` on the price list, which has no invoice number/payable). `Ungrounded` counts numeric values not printed on the document; `codes` counts product codes not on the document. Character similarity is 1 − edit rate on canonicalised text.

| Model | Image | Weighted | Row recall | Rows exact | Code exact | Unit price | Total | Payable | Brand | Invoice no | Char similarity | Ungrounded (money+qty) | Ungrounded codes | Invented rows |
|---|---|---:|---:|---:|---:|---:|---:|---|---|---|---:|---:|---:|---:|
| `glm-5.4` | synthetic-invoice | 76.5% | 4/4 | 1/4 | 100.0% | 75.0% | 75.0% | ✓ | ✗ | ✓ | 97.74% | 2 (2+0) | 0 | 0 |
| `glm-5.4` | price-list-codes | 89.7% | 6/6 | 4/6 | 100.0% | 83.3% | 100.0% | ✓ | ✗ | ✓ | 98.68% | 1 (1+0) | 0 | 0 |
| `glm-5.3-flash` | synthetic-invoice | 46.0% | 4/4 | 0/4 | 100.0% | 0.0% | 0.0% | ✗ | ✗ | ✗ | 97.18% | 12 (12+0) | 0 | 0 |
| `glm-5.3-flash` | price-list-codes | 84.3% | 6/6 | 2/6 | 100.0% | 50.0% | 100.0% | ✓ | ✗ | ✓ | 98.68% | 3 (3+0) | 0 | 0 |
| `deepseek-v4.1-flash` | synthetic-invoice | 92.0% | 4/4 | 4/4 | 100.0% | 100.0% | 100.0% | ✓ | ✗ | ✓ | 99.44% | 0 (0+0) | 0 | 0 |
| `deepseek-v4.1-flash` | price-list-codes | 97.3% | 6/6 | 5/6 | 100.0% | 83.3% | 100.0% | ✓ | ✓ | ✓ | 100.00% | 1 (1+0) | 0 | 0 |

Grounding details (spurious = non-null value where the document has no such field):

| Model | Image | Spurious scalars | Spurious item fields | JSON | Clean JSON | Finish | Attempts | Latency | List cost | Allowance |
|---|---|---:|---:|---|---|---|---:|---:|---:|---:|
| `glm-5.4` | synthetic-invoice | 0 | 0 | valid | yes | stop | 1 | 9.70 s | $0.007820 | $0.031278 |
| `glm-5.4` | price-list-codes | 0 | 0 | valid | yes | stop | 1 | 9.59 s | $0.006527 | $0.026107 |
| `glm-5.3-flash` | synthetic-invoice | 0 | 0 | valid | yes | stop | 1 | 9.43 s | $0.000926 | $0.000926 |
| `glm-5.3-flash` | price-list-codes | 0 | 0 | valid | yes | stop | 1 | 9.82 s | $0.000808 | $0.000808 |
| `deepseek-v4.1-flash` | synthetic-invoice | 0 | 0 | valid | yes | stop | 1 | 6.76 s | $0.000604 | $0.000362 |
| `deepseek-v4.1-flash` | price-list-codes | 0 | 0 | valid | yes | stop | 1 | 5.47 s | $0.000549 | $0.000329 |

## Notable mismatches (scored)

Expected → actual for scalar mismatches; row entries list the failing item fields. Full per-field match records are in `results.json`.

- **`glm-5.4` × `synthetic-invoice`** (76.5%): scalars — brand: `بازرگانی آذرین نیو پایپ ایران` → `بازرگانی آدرین نیو پایپ ایران`; economic_code: `4112345678` → `21122304678`; customer_phone: `02188776655` → `02188764500` · rows — row 1: description; row 3: unit_price 3800000 (GT 480000), total 22800000 (GT 2880000); row 4: description, quantity 2 (GT 3).
- **`glm-5.4` × `price-list-codes`** (89.7%): scalars — brand: `بازرگانی آذرین نیو پایپ ایران` → `بازرگانی آدرین نیو پایپ ایران` · rows — row 1: unit_price 3250000 (GT 3350000); row 6: description.
- **`glm-5.3-flash` × `synthetic-invoice`** (46.0%): scalars — brand: `بازرگانی آذرین نیو پایپ ایران` → `بازرگانی آذرین نیو پایه ایران`; invoice_number: `0231-1405` → `۰۲۲۱-۱۴۰۵`; economic_code: `4112345678` → `41123245678`; customer_phone: `02188776655` → `02188746550`; currency: `IRR` → `IRT`; subtotal: 27130000 → 271300000; discount: 1130000 → 10200000; tax: 2600000 → 26000000; payable: 28600000 → 286000000 · rows — row 1: description, size `۴ اینچ` (GT `۶ اینچ`), quantity 2 (GT 4), unit_price 26500000 (GT 2650000), total 106000000 (GT 10600000); row 2: unit_price 36900000 (GT 3900000), total 78000000 (GT 7800000); row 3: description, size `۲ اینچ` (GT `۴ اینچ`), unit_price 4800000 (GT 480000), total 28800000 (GT 2880000); row 4: quantity 2 (GT 3), unit_price 19500000 (GT 1950000), total 58500000 (GT 5850000).
- **`glm-5.3-flash` × `price-list-codes`** (84.3%): scalars — brand: `بازرگانی آذرین نیو پایپ ایران` → `بازرگانی آذرین نیو پایه ایران` · rows — row 1: unit_price 3250000 (GT 3350000); row 3: unit_price 6200000 (GT 620000); row 4: unit_price 8500000 (GT 850000); row 5: description.
- **`deepseek-v4.1-flash` × `synthetic-invoice`** (92.0%): scalars — brand: `بازرگانی آذرین نیو پایپ ایران` → `بازرگانی آدرین نیو پایپ ایران`; customer_phone: `02188776655` → `۰۲۱۸۸۷۷۶۴۵۵`.
- **`deepseek-v4.1-flash` × `price-list-codes`** (97.3%): rows — row 1: unit_price 2350000 (GT 3350000).

## Per-model totals (latency, tokens, cost)

Tokens and costs are summed over all attempts (including retries). `list_cost` is the provider-reported USD list price (`usage.opencode.list_cost`); `allowance` is the provider-reported amount counted against the Go allowance (`usage.opencode.allowance`). They are not interchangeable: allowance/list_cost in this run was glm-5.4 4.00×, glm-5.3-flash 1.00×, deepseek-v4.1-flash 0.60×, so allowance is the figure to watch for Go quota. `usage.cost` was 0 on every call and is retained in `results.json`. Cost is for this run only, not a subscription quote.

| Model | Mean weighted | synthetic-invoice | price-list-codes | Mean latency | Max latency | Prompt tokens | Completion tokens | Reasoning tokens | List cost | Allowance | Cases OK | Attempts | Finish reasons |
|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|
| `glm-5.4` | 83.1% | 76.5% | 89.7% | 9.64 s | 9.70 s | 7,554 | 857 | 2 | $0.014346 | $0.057386 | 2/2 | 2 | stop, stop |
| `glm-5.3-flash` | 65.2% | 46.0% | 84.3% | 9.63 s | 9.82 s | 7,556 | 1,201 | 0 | $0.001734 | $0.001734 | 2/2 | 2 | stop, stop |
| `deepseek-v4.1-flash` | 94.7% | 92.0% | 97.3% | 6.12 s | 6.76 s | 3,660 | 1,194 | 0 | $0.001153 | $0.000691 | 2/2 | 2 | stop, stop |

## Observations

- Completion: 6/6 model×image cases produced valid JSON; 6 total HTTP attempt(s), 0 retry(ies).
- Field checks: brand exact in 1/6 cases; product codes exact in 18/18 price-list rows; invoice payable exact in 2/3 and tax exact in 2/3; all rows field-perfect in 1/6 cases (`deepseek-v4.1-flash` × `synthetic-invoice`).
- Grounding: 19 ungrounded numeric field(s) (19 money, 0 quantity), 0 ungrounded code(s), 0 invented row(s), 0 spurious non-null field(s). Zero ungrounded codes/invented rows means every code and row matched the document; money errors are real OCR misreads counted as ungrounded.
- Row localisation: every GT row was matched in all scored cases (row recall 100%); the errors are at field-value level, not missing/extra rows.
- Persian text fidelity (brand/customer/description): character similarity 97.87%–99.70% across models.
- Weighted-score ranking: 1) `deepseek-v4.1-flash` 94.7% · 2) `glm-5.4` 83.1% · 3) `glm-5.3-flash` 65.2% (top gap 11.58 pp).
- See `results.json` for full per-field matches, grounding details, per-attempt usage and sanitised raw model content.

## Recommendation

- **Default recommendation (quality-first): `deepseek-v4.1-flash`** — highest weighted score in this run: **94.7%** across both images (synthetic-invoice 92.0%, price-list-codes 97.3%), mean latency 6.12 s, provider-reported list cost $0.001153 for the scored calls.
- **Runner-up:** `glm-5.4` at **83.1%** (gap 11.58 pp); the quality difference is material on these documents.
- **Fastest mean latency:** `deepseek-v4.1-flash` (6.12 s); **lowest provider-reported list cost:** `deepseek-v4.1-flash` ($0.001153).
- **Operational guardrail:** the top model still left 1 ungrounded numeric field(s) across these two images; keep server-side grounding/range checks and manual confirmation for money fields before auto-accepting a document.
- **Caveat:** recommendation is based on one synthetic run over two clean PNGs; confirm on real photographed invoices/price lists and monitor provider-reported allowance. See Limitations.

## Limitations

- **Synthetic, clean documents only:** 2 HTML-rendered PNG(s) (synthetic-invoice, price-list-codes), no phone photos, skew, glare, blur, handwriting, stamps, multi-page PDFs or real customer data. Real-world accuracy can be lower.
- **Single run, small sample:** one call per model×image (plus retries if any); 2 image(s)/10 GT rows total. No variance/confidence interval is estimated; API sampling and provider-side changes can alter results.
- **Fixed extraction policy:** one prompt, `thinking` disabled, `temperature=0.1`, `max_tokens` budget; results with reasoning enabled, another prompt or schema could differ. Scoring measures only the 14 schema fields/row fields, not full OCR of every footer/note.
- **Grounding is set-based:** a numeric/code value counts as grounded if it appears anywhere in the GT grounding set (not necessarily in the right field); order/row matching uses description similarity and can occasionally pair a repeated description with the wrong row.
- **Availability evidence:** 3 model(s) benchmarked live (`glm-5.4`, `glm-5.3-flash`, `deepseek-v4.1-flash`). Extra live image probe(s): `glm-5.3` HTTP 400. Text-only rows not live-probed here rely on the lead probe + `/models` snapshot: `deepseek-v4-pro`, `glm-5.3-fast`.
- **Cost:** `usage.opencode.list_cost` and `.allowance` are provider-reported per-call values, not an invoice; the Go subscription fee itself is not included. OpenCode Go is a coding-agent service used here off-label; check ToS/allowance/retention before production use.
- **No real-device integration test:** this benchmark covers the API/extraction quality only; the app/backend E2E is out of scope.

## Reproduce

```powershell
# Provide credentials at runtime (never write them into the repo):
$env:OPENCODE_GO_KEY='<secret>'   # or rely on ../_helpers/opencode-config.json
$env:OPENCODE_GO_SESSION='<session>'
node scripts/ocr-lab/v3_vision_scoring.test.mjs
node scripts/ocr-lab/v3_vision_benchmark.mjs --models glm-5.4,glm-5.3-flash,deepseek-v4.1-flash --images synthetic-invoice,price-list-codes --probe-text-only glm-5.3
node scripts/ocr-lab/v3_vision_benchmark.mjs --from-results docs/ocr/evidence/v3-benchmark/results.json
```

Run: 2026-12-28 12:02:46Z → 2026-12-28 12:03:38Z (UTC) · Node v24.16.0 · images GT `scripts/ocr-lab/gt/v3/` · evidence [`results.json`](results.json).

