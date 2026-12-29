# V4 production-prompt live gateway probe

**Date:** 2026-12-28 (Asia/Tehran) · **Branch:** `feature/v4-scan-reconstruction`
**Probe script:** [`scripts/ocr-lab/v4_gateway_live_probe.php`](../scripts/ocr-lab/v4_gateway_live_probe.php)
**Scorer:** [`scripts/ocr-lab/v4_live_probe_score.mjs`](../scripts/ocr-lab/v4_live_probe_score.mjs)
**Sanitized evidence:** [`docs/ocr/evidence/v4-live-gateway/`](../ocr/evidence/v4-live-gateway/)
**Implementation notes:** [`GATEWAY_IMPLEMENTATION.md`](GATEWAY_IMPLEMENTATION.md)

> **Scope and honesty.** These are live calls to OpenCode Go through the real
> `Azin_AI::gateway_extract()` code, the production system prompt/schema and
> the real failover/verifier logic. The inputs are **synthetic** documents: a
> clean HTML-rendered invoice and a synthetic invoice degraded with rotation,
> blur and low contrast. **No real handwritten invoice was tested**; no
> handwriting accuracy is claimed. The real handwritten 1000-sample benchmark
> remains **BLOCKED** (`DATASET_AND_SAMPLES_AUDIT.md`).

## Why this probe exists

The V4 model benchmark (`docs/ocr/V4_MODEL_COMPARISON.md`) used the **V3
benchmark prompt** on synthetic images. It is a relative model comparison, not
proof that the production Azin prompt/schema works through the real gateway.
This probe exercises the production prompt, the real gateway, the new schema
and verifier. The external OpenCode credentials were loaded at runtime from an
environment-specific file outside the repository and are not present in any
evidence file (verified by a byte check against the key/session).

## Runs and outcomes

All runs used image-only requests (no local OCR text), matching the app's
vision-first path. Default routing: primary `deepseek-v4.1-flash`; fallbacks
`glm-5.4`, `gemini-4-argon`; verifier `gemini-4-argon`; budget 120 s.

| # | Evidence label | Input | Requested / verify | Outcome | Latency | Primary usage (prompt + completion) |
|---|---|---|---|---|---:|---|
| 1 | `clean-synthetic-invoice-deepseek-auto` | clean synthetic invoice | primary, auto | DeepSeek 200; 4 items; Gemini verifier **HTTP 400 → unavailable** (pre-fix payload) | 15.1 s | 2,281 + 753 |
| 2 | `gemini-requested-probe` | clean synthetic invoice | `gemini-4-argon`, verify=false | Gemini **HTTP 400**; gateway failed over to DeepSeek 200; 4 items | 14.4 s | 2,281 + 718 (DeepSeek) |
| 3 | `gemini-requested-after-payload-fix` | clean synthetic invoice | `gemini-4-argon`, verify=false | **Gemini 200**; 4 items; no fallback; 42/42 field checks | 29.8 s | 2,440 + 2,501 |
| 4 | `clean-synthetic-invoice-deepseek-auto-v2` | clean synthetic invoice | primary, auto | DeepSeek 200; auto-triggered **Gemini verifier 200**; **disagreed** on 2 header fields; all rows flagged | 36.7 s | 2,281 + 760 (verifier usage not captured) |
| 5 | `hard-degraded-deepseek-auto` | `hard-invoice-degraded.jpg` (rotated/blurred/low-contrast) | primary, auto | DeepSeek 200; auto-triggered **Gemini verifier 200**; **disagreed** on phone; duplicate rows preserved; all rows flagged | 22.4 s | 2,281 + 717 (verifier usage not captured) |

**Exact upstream attempts:** 9 total: 7 returned HTTP 200, 2 returned HTTP 400
(both Gemini before the payload fix; failed calls reported no usage). Four
DeepSeek 200 calls + three Gemini 200 calls (one direct, two verifiers).
There were **5 probe invocations**. No live call was made from production.

**Reported usage:** 17,013 total tokens across the five primary calls (the
DeepSeek calls and the direct Gemini call); the verifier token usage was not
captured in `gateway.verification` in this version. Using the provider list
price measured in the V4 benchmark, the three Gemini calls alone cost about
**$0.0792 list each** (~$0.238 list); DeepSeek calls are ~$0.0006 each. This is
an estimate, **not an invoice**; allowance/usage accounting should be checked
in the OpenCode dashboard. The failed Gemini 400 calls reported no usage.

## Defects found by the live probe (and fixed)

1. **Gemini verifier and Gemini fallback returned HTTP 400.** The gateway sent
   `temperature: 0.1` and `thinking: {type:"disabled"}` to every OpenCode
   model. The provider metadata (`/models` snapshot and V4 benchmark) declares
   temperature unsupported for `gemini-*`, `kimi-*`, `claude-*`, and only the
   GLM/DeepSeek families were verified to accept the `thinking` flag. Fix:
   model-aware payload construction; other providers keep the old shape.
   **Verified after the fix:** run 3 Gemini direct 200, run 4 Gemini verifier
   200, run 5 Gemini verifier 200. Regression tests assert the full payload
   matrix.
2. **Header misreads were not covered by verification.** On the clean invoice,
   DeepSeek read all 4 rows and every money field correctly but returned
   invoice number `0331-1405` (GT `0231-1405`) and phone
   `02188776455` (GT `02188776655`), with overall confidence 0.96 and no
   warning. Fix: compare `seller_name`, `customer_name`, `customer_phone` in
   addition to invoice number, date, currency, totals and rows. **Run 4**
   flagged `customer_phone` and `invoice_number`, retained the primary values
   (never overwrote them), added a Persian warning and set all rows and the
   top-level result to `needs_review`.
3. **Equivalent RTL invoice-number order.** The verifier read the clean invoice
   number as `1405-0231`, which is the correct RTL visual order (GT explicitly
   allows `0231-1405` and `1405-0231`). Invoice-number comparison now
   normalizes/sorts alphanumeric groups, so equivalent variants agree while a
   differing group (e.g. `0331` vs `0231`) still disagrees. Run 4's mismatch
   remains valid because `0331` differs from `0231` as well as from the
   verifier's `1405-0231`.

## Primary accuracy against independent ground truth

Scorer output is in [`docs/ocr/evidence/v4-live-gateway/scoring.json`](../ocr/evidence/v4-live-gateway/scoring.json).
It checks 14 header/document/summary fields plus 7 fields for each of 4 rows
(42 checks per scored run). It compares the **primary normalized result** to
independent GT (not the verifier's opinion); review flags are reported
separately.

| Evidence label | Model | Field checks | Rows fully correct | Failed checks |
|---|---|---:|---:|---|
| `clean-synthetic-invoice-deepseek-auto-v2` | DeepSeek V4.1 Flash | 40/42 (95.24%) | 4/4 | `invoice_number`, `customer_phone` |
| `clean-synthetic-invoice-deepseek-auto` (verifier unavailable) | DeepSeek V4.1 Flash | 40/42 (95.24%) | 4/4 | `invoice_number`, `customer_phone` |
| `gemini-requested-probe` (Gemini 400 → DeepSeek fallback) | DeepSeek V4.1 Flash | 41/42 (97.62%) | 4/4 | `customer_phone` |
| `gemini-requested-after-payload-fix` | Gemini 4 Argon | **42/42 (100%)** | 4/4 | — |
| `hard-degraded-deepseek-auto` | DeepSeek V4.1 Flash | 41/42 (97.62%) | 4/4 | `customer_phone` |

All 4 rows on both synthetic invoices were fully correct under the production
prompt for DeepSeek (descriptions, sizes, quantities, units, unit prices, row
totals, product codes on the degraded invoice, and all summary money fields).
The header errors above were not hidden: where the verifier was available the
gateway flagged disagreement and forced review. On the degraded invoice the
primary's phone matched the independent GT while the Gemini verifier misread it
(`02144433333` vs GT `02144443322`), a reminder that the verifier is advisory
and itself fallible; it caused a conservative review flag, not a value
overwrite. Deduplicated rows 3 and 4 were preserved and flagged as expected.

Clean-result fields: seller `بازرگانی آذرین نیو پایپ ایران`, buyer `شرکت تأسیسات
مکانیکی پارس`, subtotal 27,130,000, discount 1,130,000, tax 10% (2,600,000),
payable 28,600,000 IRR; all 4 unit prices and row totals exact against GT.
Direct Gemini (run 3) returned all of these correctly, including invoice
number and phone, with 0.99 confidence and no warnings.

**Interpretation, not overclaiming:** on this clean synthetic document
DeepSeek's fields were 40/42 (95.24%) while Gemini's were 42/42 (100%); the
verifier caught DeepSeek's two header errors. On the degraded synthetic
document DeepSeek's fields were 41/42 and the verifier's disagreement flagged
it (though the verifier's phone value was the wrong one). A larger real
dataset is required before claiming field accuracies for production invoices;
these are n=2 synthetic documents.

## What this proves and does not prove

Proven by these live calls:
- Real `POST`-equivalent production prompt/schema through `gateway_extract` to
  OpenCode Go works for DeepSeek and Gemini.
- Automatic fallback works (run 2: Gemini 400 → DeepSeek 200).
- The new fields (`seller_*`, `raw_name`, per-row `confidence`, `bbox`,
  server-assigned page/row, duplicate rows, IRR preservation) parse correctly.
- The Gemini verifier is invoked automatically on suspicious/IRR/fallback
  results, and a disagreement forces review without replacing primary values.
- The model-aware payload fix is required in practice; without it Gemini
  verifier/fallback silently failed (HTTP 400) and the flow still returned the
  primary with a conservative `verifier_failed` review warning.

Not proven:
- Real handwriting, phone-camera photos, mixed-language handwriting, stamps,
  skew/perspective beyond the one synthetic degradation, or 1000 samples.
- Accuracy of GLM 5.4 fallback, Kimi, Qwen or MiniMax through the production
  prompt (not called live in this probe; benchmark used the benchmark prompt).
- Verifier token/cost accounting (not captured in this version).
- End-user UI/emulator flow against a real model (separate emulator E2E and
  widget tests; the UI E2E uses a deterministic mock upstream for plumbing and
  labels that clearly).

## Reproduction

```powershell
$env:AZIN_CURL_CAINFO = 'C:\Program Files\Git\mingw64\etc\ssl\certs\ca-bundle.crt'
$php = 'D:\myproject\wpcc\tools\php83\php.exe'
$ext = @('-d','extension_dir=D:\myproject\wpcc\tools\php83\ext','-d','extension=zip')
& $php @ext scripts/ocr-lab/v4_gateway_live_probe.php `
  --image docs/ocr/evidence/v3-benchmark/images/synthetic-invoice.png `
  --label clean-synthetic-invoice-deepseek-auto-v2 --out <php-writable-path>.json
node scripts/ocr-lab/v4_live_probe_score.mjs
```

The probe loads credentials from `AZIN_OPENCODE_CONFIG` (default
`D:/myproject/_helpers/opencode-config.json`; external to the repository). The
standalone PHP distribution on this Windows host had no CA bundle and all
writes outside the `wpcc` working area were denied by the environment, so the
CA bundle was supplied explicitly and evidence was written first to a
PHP-writable path then copied and sanitized into the repo. Production
WordPress/cURL is not affected by this local harness detail. The key and
session were verified absent from all committed evidence files.
