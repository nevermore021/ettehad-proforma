# V3 Vision Benchmark — OpenCode Go (Invoice & Price List)

**Run:** 2026-12-28 12:02:46–12:03:38 UTC · **Runner:** [`scripts/ocr-lab/v3_vision_benchmark.mjs`](../../scripts/ocr-lab/v3_vision_benchmark.mjs) v1.0.0 · **Scoring:** [`scripts/ocr-lab/v3_vision_scoring.mjs`](../../scripts/ocr-lab/v3_vision_scoring.mjs) v1.0.0 (95/95 self-test assertions)

**Evidence:** [`results.json`](evidence/v3-benchmark/results.json) (full per-field scores, usage, sanitised raw content) · [`REPORT.md`](evidence/v3-benchmark/REPORT.md) (generated report with mismatch details)

## TL;DR

- **Recommended default: `deepseek-v4.1-flash`** — highest weighted score **94.7%** (invoice 92.0%, price list 97.3%), fastest (**6.12 s** mean), and lowest provider-reported cost/allowance. It extracted all 4 invoice rows with every scored field correct, all 6 price-list codes and sizes, and the invoice totals/tax/payable.
- **`glm-5.4` is second (83.1%)** but slower (9.64 s), costs ~12× more at list price (~83× more provider-reported allowance), and misread more amounts (invoice row 3 price/total, price-list row 1 price, economic code, phone).
- **`glm-5.3-flash` is not suitable for invoices as configured (65.2%; invoice 46.0%)**: it inflated invoice amounts by 10× (an extra trailing zero on nearly every amount), used `IRT` instead of `IRR`, and misread the invoice number. Cheap and valid JSON, but unsafe for money fields without correction.
- All 6 required vision calls returned **HTTP 200**, `finish_reason=stop`, and clean JSON with **0 retries**. `glm-5.3` rejected an image request with **HTTP 400** (`Invalid image or video input`) as expected from `/models` metadata.
- Even the best model misread one price-list unit price and some text (brand/phone); **keep grounding/arithmetic checks and manual confirmation for money fields**.

## Scope and method

- **Images (synthetic, no real customer data):**
  - `synthetic-invoice` — Persian proforma invoice, 1500×1800, 4 rows, amounts in ریال (IRR), printed VAT amount; SHA-256 matches [`gt/v3/synthetic-invoice.gt.json`](../../scripts/ocr-lab/gt/v3/synthetic-invoice.gt.json).
  - `price-list-codes` — Persian product price list, 1500×1230, 6 coded rows, amounts in تومان (IRT), no quantities/totals/invoice fields; SHA-256 matches [`gt/v3/price-list-codes.gt.json`](../../scripts/ocr-lab/gt/v3/price-list-codes.gt.json).
  - Both GT files are transcribed from the HTML sources; source HTML hashes were also verified. Images and GT were created before this run by the prior benchmark work; this run only consumed them.
- **Ground truth policy:** absent fields must be `null`; row `code` is `null` on the invoice (no code column); price-list `quantity`/`total` are `null` (no such columns); the price-list VAT note is not a tax amount.
- **Request shape (identical for every model and image):** `POST https://opencode.ai/zen/go/v1/chat/completions`, OpenAI-compatible messages with one text prompt and one `image_url` PNG data URI; headers `Authorization: Bearer <key>`, `Content-Type: application/json`, `x-opencode-session: <session>`, `User-Agent: azin-proforma/3.0`; `max_tokens=12000`, `temperature=0.1`, `thinking={"type":"disabled"}`. Single attempt per case; one retry allowed for transient HTTP/network/empty/invalid-response/`finish_reason=length`; none was needed. The exact prompt and weights are in [`results.json`](evidence/v3-benchmark/results.json).
- **Scoring:** deterministic [`v3_vision_scoring.mjs`](../../scripts/ocr-lab/v3_vision_scoring.mjs) (v1.0.0) was used unmodified. Each image gets a weighted composite (`row_recall` 14%, `rows_all_correct` 8%, `description_exact` 8%, `code_exact` 10%, `size_exact` 5%, `quantity_exact` 5%, `unit_exact` 3%, `unit_price_exact` 8%, `total_exact` 5%, `subtotal`/`discount`/`tax`/`payable` 2.5% each, `brand` 5%, `invoice_number` 4%, `date` 4%, customer name/phone/address 3% each, `economic_code` 1%, `currency` 1%); the headline score is the mean of the two image composites. Absent fields earn credit only when returned as `null`; values not printed on the document count as ungrounded (hallucination signal).
- **Calls actually made:** 6 required vision calls (3 models × 2 images) + 1 text-only probe for `glm-5.3`; all 6 vision calls succeeded. No `deepseek-v4-pro` call was made (lead instruction; it is text-only per `/models` and the lead probe).
- **Secrets:** key/session were loaded at runtime from the external config (`../_helpers/opencode-config.json`); evidence and raw outputs were sanitised, and a scan of evidence + raw outputs found **0** live key/session values. Raw response bodies are stored only outside the repo at `../_work/v3-vision-raw/benchmark-20261228T120245Z/`.

## Model availability

| Model ID | `/models` input modalities | Image input | This run |
|---|---|---|---|
| `glm-5.4` | text, image/jpeg, image/png, application/pdf | yes | benchmarked: 2/2 HTTP 200, 2/2 valid JSON |
| `glm-5.3-flash` | text, image/jpeg, image/png, video/mp4, video/x-matroska, video/quicktime | yes | benchmarked: 2/2 HTTP 200, 2/2 valid JSON |
| `deepseek-v4.1-flash` | text, image/jpeg, image/png, image/gif, image/webp | yes | benchmarked: 2/2 HTTP 200, 2/2 valid JSON |
| `glm-5.3` | text | no | live image probe: **HTTP 400** `Invalid image or video input`; lead probe also HTTP 400 |
| `deepseek-v4-pro` | text | no | lead probe HTTP 400; **not re-called** (text-only) |
| `glm-5.3-fast` | text | no | not live-probed; text-only per `/models` |
| `deepseek-v4.1-flash-fast` | text, image/jpeg, image/png, image/gif, image/webp | yes (per `/models`) | not benchmarked |

Source: `/models` snapshot `../_helpers/opencode-models.json` (42 models, sha256 recorded in `results.json`) plus the lead's prior probes and this run's live calls/probe.

## Scores

| Model | Invoice | Price list | **Mean (weighted)** | Rows exact (inv / PL) | Unit price (inv / PL) | Payable (inv / PL) | Brand (inv / PL) | Invoice no (inv) | Ungrounded numeric | Char similarity (inv / PL) |
|---|---:|---:|---:|---:|---:|---|---|---|---:|---|
| **`deepseek-v4.1-flash`** | **92.0%** | **97.3%** | **94.7%** | 4/4 · 5/6 | 100% · 83.3% | ✓ · ✓ | ✗ · ✓ | ✓ | 1 (1 money) | 99.44% · 100.00% |
| `glm-5.4` | 76.5% | 89.7% | 83.1% | 1/4 · 4/6 | 75.0% · 83.3% | ✓ · ✓ | ✗ · ✗ | ✓ | 3 (3 money) | 97.74% · 98.68% |
| `glm-5.3-flash` | 46.0% | 84.3% | 65.2% | 0/4 · 2/6 | 0.0% · 50.0% | ✗ · ✓ | ✗ · ✗ | ✗ | 15 (15 money) | 97.18% · 98.68% |

Additional checks: **row recall was 100%** for every model on both images (4/4 and 6/6; no missing/extra rows); **product codes were exact in 18/18 price-list rows**; **ungrounded codes = 0**, **invented rows = 0**, **spurious non-null fields = 0** across all 6 cases; all 6 responses were valid **clean JSON**. On the invoice, `glm-5.4` also missed the unit price/total on row 3 (480,000 → 3,800,000; 2,880,000 → 22,800,000), and `glm-5.3-flash` inflated nearly every invoice amount by 10× with additional digit errors. Full mismatch lists are in [`REPORT.md`](evidence/v3-benchmark/REPORT.md).

## Latency, tokens and cost (2 images per model)

| Model | Mean latency (inv / PL) | Prompt · completion · reasoning tokens | List cost | Allowance (Go) | Finish / retries |
|---|---|---:|---:|---:|---|
| **`deepseek-v4.1-flash`** | **6.12 s** (6.76 / 5.47) | 3,660 · 1,194 · 0 | **$0.001153** | **$0.0006915** | stop, stop / 0 |
| `glm-5.4` | 9.64 s (9.70 / 9.59) | 7,554 · 857 · 2 | $0.014346 | $0.0573856 | stop, stop / 0 |
| `glm-5.3-flash` | 9.63 s (9.43 / 9.82) | 7,556 · 1,201 · 0 | $0.001734 | $0.0017339 | stop, stop / 0 |

`list_cost` = `usage.opencode.list_cost` (USD; matches the per-token prices in the `/models` snapshot for all six calls). `allowance` = `usage.opencode.allowance` (amount counted against Go; **not** always equal to list price: allowance/list was `glm-5.4` 4.00×, `glm-5.3-flash` 1.00×, `deepseek-v4.1-flash` 0.60×). `usage.cost` was 0 for every call. Figures are provider-reported per-call accounting, not an invoice; the subscription fee and any caching effects are outside this table. DeepSeek is ~12× cheaper at list price and ~83× lower in provider-reported allowance than GLM-5.4 for these calls.

## What failed (and why it matters)

- **Brand strings were the weakest field:** exact in only 1/6 cases. On the invoice, all three models misread the brand (`آذرین` → `آدرین` for GLM-5.4 and DeepSeek; GLM-5.3-flash also read `پایپ` → `پایه`). DeepSeek got the price-list brand right. A known-brand normalisation/confirmation step is advisable.
- **Money OCR is the real differentiator:** GLM-5.3-flash inflated nearly all invoice amounts by 10× (extra trailing zero; e.g. 2,650,000 → 26,500,000, 28,600,000 → 286,000,000), with wrong `IRT` vs `IRR`, wrong invoice number `0221` vs `0231`, and `discount` 1,130,000 → 10,200,000. GLM-5.4 misread 480,000 → 3,800,000 and 3,350,000 → 3,250,000 (plus `۴۰` → `۲۰` in a description and economic-code/phone digits). DeepSeek misread 3,350,000 → 2,350,000 on price-list row 1 and one phone digit (`...76455` vs `...76655`).
- **No structural hallucination:** all models respected `null` for absent fields (no spurious non-null scalars/item fields, no invented rows/codes); row localisation and product codes were sound. The failures are value-level OCR errors.
- **DeepSeek's only invoice losses** were the brand (5% weight) and customer phone (3% weight), hence 92.0% despite 4/4 rows being field-perfect and all printed totals/tax/payable being exact.

## Recommendation for Azin Proforma

1. **Use `deepseek-v4.1-flash` as the default vision model** with `thinking: {type: "disabled"}`, `max_tokens` ≥ 12,000 and `temperature` 0.1. Observed latency 5.5–6.8 s; plan a timeout of at least ~30 s.
2. **Keep server-side validation before accepting money fields:** verify `unit_price × quantity = total`, recompute `subtotal`/`discount`/`tax`/`payable`, compare against the document's printed totals, and require confirmation when a value is ungrounded or arithmetic disagrees. The DeepSeek price-list error (one unit price) and brand/phone errors show validation is still needed.
3. **Do not use `glm-5.3-flash` for money-bearing invoices** as configured; do not rely on `glm-5.4` as the default either (higher error rate, ~1.5× latency, much higher allowance/list cost). `glm-5.4` can be an optional secondary/escalation model if DeepSeek is unavailable, with its own accuracy caveats.
4. **Track `allowance` separately from `list_cost`** when budgeting Go usage; the provider-reported multipliers differed materially by model in this run.
5. Re-run this benchmark on real (non-customer or consented) phone photos before changing the production default; two synthetic clean renders are not sufficient evidence for real capture conditions.

## Limitations

- **Synthetic, clean input only:** two HTML-rendered PNGs (one invoice, one price list), 10 GT rows total, no phone photos, skew, glare, blur, handwriting, stamps, multi-page PDFs or real customer data. Real-world accuracy may be lower.
- **One run per model×image:** small sample, no variance/confidence interval; provider-side model updates and sampling can change results. Prompt, schema, token budget and `thinking=disabled` are fixed; other settings may behave differently.
- **Scoring is field-level:** it measures the 14 requested top-level fields and 8 item fields, not every footer/note; `notes` and confidence are not scored. Grounding is set-based (a printed value is grounded even if placed in the wrong field); row matching uses description similarity and can occasionally pair repeated descriptions.
- **Availability scope:** only the three required vision models were benchmarked; `glm-5.3` had one live image probe; `deepseek-v4-pro` and `glm-5.3-fast` are text-only per `/models` (+ lead probe for `deepseek-v4-pro`, not re-called); `deepseek-v4.1-flash-fast` is vision-capable per metadata but was not benchmarked.
- **Costs are provider-reported per-call accounting** (`list_cost`/`allowance`), not an invoice and not a monthly plan quote; OpenCode Go is a coding-agent service used here off-label, so check its terms, regional availability, retention and allowance before production use.
- **No app/backend E2E or real-device test** was performed here; this covers API extraction quality only. Backend integration is the lead's scope.

## Reproduce

```powershell
# Credentials are read at runtime only; never commit them.
# Either export env vars or rely on the external ../_helpers/opencode-config.json.
$env:OPENCODE_GO_KEY='<secret>'
$env:OPENCODE_GO_SESSION='<session>'

node scripts/ocr-lab/v3_vision_scoring.test.mjs
node scripts/ocr-lab/v3_vision_benchmark.mjs `
  --models glm-5.4,glm-5.3-flash,deepseek-v4.1-flash `
  --images synthetic-invoice,price-list-codes `
  --probe-text-only glm-5.3

# Regenerate REPORT.md from results.json without any API call:
node scripts/ocr-lab/v3_vision_benchmark.mjs --from-results docs/ocr/evidence/v3-benchmark/results.json
```

The runner accepts `OPENCODE_GO_KEY`, `OPENCODE_GO_BASE`, `OPENCODE_GO_SESSION` (falling back to the external `../_helpers/opencode-config.json` for local runs), supports `--dry-run` for preflight and writes raw sanitised responses only to an external `--raw-dir` (default `../_work/v3-vision-raw/benchmark-<UTC timestamp>/`). See [`REPORT.md`](evidence/v3-benchmark/REPORT.md) for the generated tables and [`results.json`](evidence/v3-benchmark/results.json) for full per-case evidence.
