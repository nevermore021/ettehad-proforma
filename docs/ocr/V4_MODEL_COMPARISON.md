# V4 Model Comparison — OpenCode Go vision models for Azin Proforma

**Run:** 2026-12-28 17:12:46–17:23:34 UTC (one live collection pass; report regenerated locally at 17:53 UTC without API calls) · **Runner:** [`scripts/ocr-lab/v4_model_benchmark.mjs`](../../scripts/ocr-lab/v4_model_benchmark.mjs) v1.0.0 · **Scoring:** [`scripts/ocr-lab/v3_vision_scoring.mjs`](../../scripts/ocr-lab/v3_vision_scoring.mjs) v1.0.0 (unmodified V3 weights; 95/95 self-test assertions)

**Evidence:** [`evidence/v4-benchmark/results.json`](evidence/v4-benchmark/results.json) · [`evidence/v4-benchmark/REPORT.md`](evidence/v4-benchmark/REPORT.md) · [`evidence/v4-benchmark/models-snapshot.json`](evidence/v4-benchmark/models-snapshot.json) (sanitized `GET /models`, 2026-12-28T17:01:38Z, 42 models / 34 vision-capable, sha256 `08a7f7d0…`). Raw sanitized provider responses are kept outside the repo in `D:\myproject\_work\v4-vision-raw`. No key, session token or secret is present in evidence.

> **Synthetic images only — not handwritten invoices.** The benchmark uses one clean, HTML-rendered synthetic Persian proforma invoice (`synthetic-invoice`, 1500×1800, 4 rows, amounts in ریال) and one clean synthetic price list (`price-list-codes`, 1500×1230, 6 coded rows, amounts in تومان). Both are the V3 test artifacts, hash-verified against their ground truth and source HTML. There is **no** handwriting, phone-photo distortion, skew, glare, blur, rotation, stamp or real customer data. New models were evaluated on the invoice only; only the 3 V3 baseline models have price-list scores. Do not convert these numbers into "real invoice accuracy" or "handwritten accuracy" claims.

## TL;DR — recommended routing

| Role | Model | Invoice score | Money fields on invoice | Latency (invoice) | List cost / allowance (invoice) | Verdict |
|---|---|---:|---|---:|---|---|
| **Primary** | **`deepseek-v4.1-flash`** | **92.00%** (4/4 rows exact, 0 ungrounded) | unit price, row totals, subtotal, discount, tax, payable all exact | **6.76 s** | **$0.000604 / $0.000362** | Best value: also 97.33% on the price list, mean 94.67% across both images. Keeps the current V3 default. Its only invoice losses were brand (آدرین vs آذرین) and one phone digit; one price-list unit price was misread (2,350,000 vs 3,350,000) — keep grounding/arithmetic checks + manual confirmation. |
| **Fallback / escalation** | **`gemini-4-argon`** | **100.00%** (4/4 rows exact, 0 ungrounded, clean JSON) | all exact | 32.37 s | $0.079156 / $0.316624 | Accuracy ceiling and best second read, but **131× DeepSeek's list cost / 874× its allowance** and 4.8× slower on the invoice. Use only when DeepSeek fails/times out or server validation flags a document; not as the default. Price-list not tested. |
| **Independent verifier (advisory)** | **`qwen3.8-max`** | **86.50%** (3/4 rows exact, 1 ungrounded subtotal) | unit price, row totals, payable exact; subtotal off by 100,000 | 130.86 s final (180 s timeout + retry; 311.33 s total) | $0.010090 / $0.040360 | Highest-scoring third provider and best remaining accuracy, but **not grounding-safe** (subtotal 27,120,000 vs 27,130,000) and too slow for the hot path. Use asynchronously only on flagged documents, advisory only. |
| Strict-grounding verifier alternative | `minimax-m3` | 73.50% (0/4 rows exact; 0 ungrounded) | unit price, row totals, subtotal, discount, tax, payable all exact | 116.11 s final (12,000-token truncation retry; 225.31 s total) | $0.031708 / $0.031708 | Only other model with **0 ungrounded** values on the invoice, but descriptions/sizes are badly garbled, invoice number is wrong, JSON sat inside reasoning prose, and it is slow. Numeric-total cross-check only, not a general verifier. |
| Do not use as primary/verifier | `kimi-k3.2-flash` | 84.00% | payable, tax and one unit price wrong (3 ungrounded money) | 56.15 s | $0.008854 / $0.035416 | Fastest of the slow set but wrong on payable (28,400,000 vs 28,600,000), tax (2,400,000 vs 2,600,000), row 2 price (2,900,000 vs 3,900,000) and invoice number. |
| Do not use for money | `glm-5.4` | 76.50% (1/4 rows exact) | row 3 price/total wrong (2 ungrounded money) | 9.70 s | $0.007820 / $0.031278 | Second behind DeepSeek on the price list (89.67%) and reasonably fast, but two ungrounded money fields on the invoice; escalation only with manual review, not a verifier. |
| Do not use | `glm-5.3-flash` | 46.00% | ~10× inflation on nearly all invoice amounts (12 ungrounded money) | 9.43 s | $0.000926 / $0.000926 | Confirms V3: unsafe for money-bearing invoices. |
| Unavailable here | `gpt-6-luna`, `grok-4.7` | — (HTTP 403) | — | 3.79 s / 0.99 s (error) | $0 / $0 | `RegionError: This model is not available in your country` (1 attempt each). Vision capability cannot be judged. |
| Unavailable here | `claude-haiku-5-5` | — (HTTP 503) | — | 0.99 s + 1.73 s (2 attempts) | $0 / $0 | `server_error: Upstream request failed: Endpoint is unavailable.` both times. Vision capability cannot be judged. |

**Bottom line:** keep **`deepseek-v4.1-flash` as primary** (6.76 s, $0.0006 list, 92% invoice / 97.33% price list, zero ungrounded on the invoice), make **`gemini-4-argon` the fallback/escalation** (100% invoice but 32.37 s and $0.079 list / $0.317 allowance — use selectively), and use **`qwen3.8-max` as an independent advisory verifier** only for flagged invoices (86.5%, but one ungrounded subtotal and 131–311 s). If the verifier must be strictly zero-ungrounded, the only option is **`minimax-m3` for numeric totals only**. Server-side grounding/arithmetic validation and human confirmation remain mandatory for all models.

## What was actually called (exact counts and cost)

- `/models`: **1 GET** at 17:01:38Z → HTTP 200, 42 models, 34 vision-capable per metadata, 4.4 s. Not a chat completion. Snapshot saved sanitized (no credentials).
- **10 live chat-completion attempts** across **7 new cases** on the invoice (`gpt-6-luna`, `claude-haiku-5-5`, `gemini-4-argon`, `kimi-k3.2-flash`, `qwen3.8-max`, `minimax-m3`, `grok-4.7`). **4 cases returned valid JSON**, **3 failed at provider level** (1 region 403, 1 upstream 503 ×2 attempts, 1 region 403). Retries: `claude-haiku-5-5` (503 transient), `qwen3.8-max` (client timeout after 180 s), `minimax-m3` (`finish_reason=length` at 12,000 tokens, retried at 24,000).
- **6 V3 baseline cases reused, not re-called**: `deepseek-v4.1-flash`, `glm-5.4`, `glm-5.3-flash` × `synthetic-invoice` + `price-list-codes`. Their saved raw JSON was rescored from scratch against the current GT with the same scorer: **0 score mismatches**. These 6 cases are V3 measurements from 2026-12-28 12:02–12:03 UTC, not V4 spend.
- **Total live usage (5 attempts that returned HTTP 200; failed/timeout attempts reported no usage):** 17,003 prompt / 36,862 completion / 34,447 reasoning tokens; **list cost $0.129808**; **allowance $0.424108** (provider-reported). Gemini alone is $0.079156 list (61% of the total) and $0.316624 allowance (75%).
- Every call/attempt, including errors, is itemized in [`REPORT.md`](evidence/v4-benchmark/REPORT.md) § "Exact live call ledger" and [`results.json`](evidence/v4-benchmark/results.json) `calls_ledger.live`. The 7 new models were attempted **on the invoice only**; price-list live calls for new models were **not run** in this pass (no budget/time after the slow models and errors), so `price-list-codes` has only the 3 V3 baseline results.

Per-attempt ledger (the only live calls made):

| # | Model | Attempt | max_tokens | HTTP / finish | Latency | Prompt / completion / reasoning tok | List $ | Allowance $ | Result |
|---:|---|---:|---:|---|---:|---|---:|---:|---|
| 1 | `gpt-6-luna` | 1 | 12000 | 403 / — | 3.79 s | — | $0 | $0 | RegionError: model not available in your country |
| 2 | `claude-haiku-5-5` | 1 | 12000 | 503 / — | 0.99 s | — | $0 | $0 | server_error (transient; retried) |
| 3 | `claude-haiku-5-5` | 2 | 12000 | 503 / — | 1.73 s | — | $0 | $0 | server_error: endpoint unavailable |
| 4 | `gemini-4-argon` | 1 | 12000 | 200 / stop | 32.37 s | 1,944 / 3,569 / 2,941 | $0.079156 | $0.316624 | **100.00%** |
| 5 | `kimi-k3.2-flash` | 1 | 12000 | 200 / stop | 56.15 s | 2,512 / 6,766 / 6,208 | $0.008854 | $0.035416 | **84.00%** |
| 6 | `qwen3.8-max` | 1 | 12000 | timeout | 180.48 s | — | $0 | $0 | client timeout after 180 s (retried) |
| 7 | `qwen3.8-max` | 2 | 12000 | 200 / stop | 130.86 s | 3,391 / 1,522 / 867 | $0.010090 | $0.040360 | **86.50%** |
| 8 | `minimax-m3` | 1 | 12000 | 200 / length | 109.20 s | 4,578 / 12,000 / 11,999 | $0.015773 | $0.015773 | truncated/invalid JSON (retried) |
| 9 | `minimax-m3` | 2 | 24000 | 200 / stop | 116.11 s | 4,578 / 13,005 / 12,432 | $0.015935 | $0.015935 | **73.50%** (embedded in prose) |
| 10 | `grok-4.7` | 1 | 12000 | 403 / — | 0.99 s | — | $0 | $0 | RegionError: model not available in your country |

`list` = provider `usage.opencode.list_cost` (matches `/models` per-token prices); `allowance` = provider `usage.opencode.allowance` (not always equal to list; e.g. Gemini is 4× list, DeepSeek 0.6× list). These are provider-reported per-call accounting, not an invoice.

## Scores

### Synthetic invoice — 10 vision-capable models attempted, 7 produced scored output

| # | Model (provider) | Score | JSON | Rows exact | Unit price / payable | Ungrounded num / code / rows | Latency (final attempt) | List $ | Allowance $ | Source |
|---:|---|---:|---|---:|---|---:|---:|---:|---:|---|
| 1 | **`gemini-4-argon`** (Google) | **100.00%** | clean | 4/4 | 100% / ✓ | 0 / 0 / 0 | 32.37 s | $0.079156 | $0.316624 | live (1 attempt) |
| 2 | **`deepseek-v4.1-flash`** (DeepSeek) | **92.00%** | clean | 4/4 | 100% / ✓ | 0 / 0 / 0 | 6.76 s | $0.000604 | $0.000362 | V3 reuse (1 attempt) |
| 3 | `qwen3.8-max` (Alibaba) | 86.50% | clean | 3/4 | 100% / ✓ | 1 / 0 / 0 | 130.86 s (180 s timeout + retry; 311.33 s total) | $0.010090 | $0.040360 | live (2 attempts) |
| 4 | `kimi-k3.2-flash` (Moonshot) | 84.00% | clean | 3/4 | 75% / ✗ | 3 / 0 / 0 | 56.15 s | $0.008854 | $0.035416 | live (1 attempt) |
| 5 | `glm-5.4` (Zhipu) | 76.50% | clean | 1/4 | 75% / ✓ | 2 / 0 / 0 | 9.70 s | $0.007820 | $0.031278 | V3 reuse (1 attempt) |
| 6 | `minimax-m3` (MiniMax) | 73.50% | embedded | 0/4 | 100% / ✓ | 0 / 0 / 0 | 116.11 s (truncation retry; 225.31 s total) | $0.031708 | $0.031708 | live (2 attempts) |
| 7 | `glm-5.3-flash` (Zhipu) | 46.00% | clean | 0/4 | 0% / ✗ | 12 / 0 / 0 | 9.43 s | $0.000926 | $0.000926 | V3 reuse (1 attempt) |
| — | `gpt-6-luna` (OpenAI) | 0 (no output) | — | — | — | — | 3.79 s | $0 | $0 | **failed HTTP 403 RegionError** |
| — | `grok-4.7` (xAI) | 0 (no output) | — | — | — | — | 0.99 s | $0 | $0 | **failed HTTP 403 RegionError** |
| — | `claude-haiku-5-5` (Anthropic) | 0 (no output) | — | — | — | — | 1.73 s (2 attempts) | $0 | $0 | **failed HTTP 503 server_error** |

"Ungrounded" = a numeric value or code returned by the model that is not printed on the document (hallucination signal); zero does not mean every field is in the right place or that the row is fully exact. Full per-field evidence is in `results.json` (`cases[].score`); `REPORT.md` lists exact mismatches.

What the scored models actually got right/wrong (invoice):

- **`gemini-4-argon` — 100.00%.** Every scored scalar and all four rows exactly correct, clean JSON, 0 ungrounded. Only mark against it: 32.37 s and the highest cost/allowance by far; reasoning default consumed 2,941 reasoning tokens (it ran without `temperature`, and `thinking` was not sent — this is the provider default, not a tuned mode). Price list not tested.
- **`deepseek-v4.1-flash` — 92.00%.** All four rows fully exact and all printed totals/tax/payable exact, 0 ungrounded on the invoice. Losses: brand `بازرگانی آدرین نیو پایپ ایران` (should be `آذرین`; 5% weight) and one phone digit `۰۲۱۸۸۷۷۶۴۵۵` vs `۰۲۱۸۸۷۷۶۶۵۵` (3%). On the V3 price list: 97.33%, 5/6 rows exact, one ungrounded unit price (2,350,000 vs 3,350,000). Two-image V3 mean **94.67%**.
- **`qwen3.8-max` — 86.50%.** All unit prices, row totals and payable exact; 3/4 rows exact. Errors: subtotal **27,120,000 vs 27,130,000** (the single ungrounded money value), date 1405/02/26 vs 1405/02/22, phone 02187766555, row-1 description typo (`دزردار` vs `درزدار`). The first attempt timed out at 180 s; the 130.86 s second attempt is the scored one. Not clean as a verifier for totals.
- **`kimi-k3.2-flash` — 84.00%.** Rows 3/4 exact, but invoice number read as `1405-221` (should be 0231-1405), tax 2,400,000 vs 2,600,000, payable 28,400,000 vs 28,600,000, row-2 unit price 2,900,000 vs 3,900,000 → 3 ungrounded money fields. Unsafe as a money verifier.
- **`glm-5.4` — 76.50%.** Row 3 price/total read as 3,800,000/22,800,000 instead of 480,000/2,880,000 (2 ungrounded money), row 4 quantity 2 vs 3, description `نبیل` vs `تبدیل`, brand/economic code/phone wrong; 1/4 rows exact. Price list: 89.67%, 4/6 rows exact, one ungrounded price (3,250,000 vs 3,350,000). Two-image V3 mean 83.09%.
- **`minimax-m3` — 73.50%.** Money is actually right (all unit prices, row totals, subtotal, discount, tax and payable exact; 0 ungrounded), but **0/4 rows are exact**: descriptions and sizes are badly garbled (`راتینوس`, `مایسیمان`, `سردرزنده`, `تبدیل 6 اینچ 4 به 2 اینچ`), invoice number 321-1405, economic code 4112235678 and phone wrong. First attempt hit the 12,000-token cap with 11,999 reasoning tokens and invalid JSON; the retry returned a mixed reasoning-prose + JSON string (`parse_mode=embedded`). Price list not tested.
- **`glm-5.3-flash` — 46.00%.** Same failure mode as V3: roughly 10× inflation on nearly every invoice amount (e.g. payable 286,000,000 vs 28,600,000), currency IRT instead of IRR, wrong invoice number, 12 ungrounded money values, 0/4 rows exact. Do not use.
- **`gpt-6-luna`, `grok-4.7` — HTTP 403 RegionError** (`This model is not available in your country`); **`claude-haiku-5-5` — HTTP 503 server_error** (`Upstream request failed: Endpoint is unavailable.`) on both attempts. None of these is an image/vision-modality rejection (no 400/415/422). All three are listed as vision-capable (PNG input) in `/models`; their vision quality is unmeasured here.

### Price list — V3 baseline only (new models were not run)

| # | Model | Score | Rows exact | Codes | Unit price | Null retention (qty/total) | Ungrounded num/code/rows | Latency | List $ | Source |
|---:|---|---:|---:|---:|---:|---|---:|---:|---:|---|
| 1 | **`deepseek-v4.1-flash`** | **97.33%** | 5/6 | 100% | 83.3% | 100% / 100% | 1 / 0 / 0 | 5.47 s | $0.000549 | V3 reuse |
| 2 | `glm-5.4` | 89.67% | 4/6 | 100% | 83.3% | 100% / 100% | 1 / 0 / 0 | 9.59 s | $0.006527 | V3 reuse |
| 3 | `glm-5.3-flash` | 84.33% | 2/6 | 100% | 50.0% | 100% / 100% | 3 / 0 / 0 | 9.82 s | $0.000808 | V3 reuse |

Two-image mean (V3 baseline only): `deepseek-v4.1-flash` **94.67%**, `glm-5.4` **83.09%**, `glm-5.3-flash` **65.16%**. Product codes were exact in all three models on this image; the differentiator was unit-price reading. New models (`gemini-4-argon`, `qwen3.8-max`, `kimi-k3.2-flash`, `minimax-m3`) have **no price-list measurement** in this pass.

## Why `verifier_candidates` was empty — and which third model is least risky

The rejection was a **snapshot/timing artifact plus a strict gate**, not a missing model:

- The rule in the runner marks a model "grounding-safe" only when the invoice result has `status=ok`, valid JSON, **0 ungrounded numeric values, 0 ungrounded codes, 0 invented rows**. At the earlier checkpoint when results held only the 3 V3 baseline models plus the four new models that had already returned (7 models total), only `gemini-4-argon` and `deepseek-v4.1-flash` passed that gate. Once those two were assigned to the accuracy-first and value/fallback roles, **no third grounding-safe model remained** → `verifier_candidates: []`.
- After `minimax-m3` finished its retry, the final results contain **three** grounding-safe models: `gemini-4-argon` (100%), `deepseek-v4.1-flash` (92%) and `minimax-m3` (73.5%). The final strict-gate list therefore contains **`minimax-m3`**, not an empty array. The generated `REPORT.md` shows **four** independent-verifier options with their caveats: `minimax-m3`, `qwen3.8-max`, `kimi-k3.2-flash`, `glm-5.4` (any remaining successful provider ≥70%).

Least-risky independent verifier for a **third opinion on flagged documents**:

1. **`qwen3.8-max` — best accuracy among the remaining providers, advisory only.** 86.50% (3/4 rows exact), all unit prices, row totals and payable exact, clean JSON, and it is a different provider (Alibaba) from both DeepSeek and Google. Risks: **one ungrounded money value** (subtotal 27,120,000 vs 27,130,000), so it can both catch a wrong total and flag a correct one; **very slow** (130.86 s final attempt; first attempt hit the 180 s client timeout; 311 s total across two calls; $0.01009 list / $0.04036 allowance). Use it **asynchronously** on invoices already flagged by DeepSeek grounding/arithmetic checks or on high-value documents; never auto-accept its output over the primary.
2. **If the verifier must itself have zero ungrounded values → `minimax-m3` only, and only for numeric totals.** It is the only other grounding-safe model: all invoice money fields exact, 0 ungrounded. But it scored **0/4 rows exact** (garbled descriptions/sizes) and got invoice number, economic code and phone wrong; its JSON was embedded in reasoning prose; the first attempt truncated at 12,000 tokens; latency was 116.11 s (225.31 s total) and list cost $0.0317. Use it to cross-check subtotal/tax/payable numbers, never text or row completeness.
3. **Do not use as verifier:** `glm-5.4` (fast, 9.70 s, but 2 ungrounded money fields and 1/4 rows exact), `kimi-k3.2-flash` (3 ungrounded money fields including wrong payable and tax), `glm-5.3-flash` (12 ungrounded money fields, 10× inflation). `gpt-6-luna`, `grok-4.7` and `claude-haiku-5-5` produced no output in this environment.

Architecture note: if product policy allows the fallback model to act as the second opinion, **`gemini-4-argon` is the safest verifier** (100%, 0 ungrounded, 32.37 s, $0.079 list) and should be preferred for high-value invoices; in that design `qwen3.8-max` is the optional third-provider check. This trade-off is a product decision — the benchmark does not pick it automatically.

## Prompt parity — benchmark prompt vs current production prompt (important)

**V4 did not use the production prompt.** It used the **V3 benchmark prompt** from [`scripts/ocr-lab/v3_vision_benchmark.mjs`](../../scripts/ocr-lab/v3_vision_benchmark.mjs) (lines 70–109), loaded into `results.json` as `run.prompt` with sha256 `284f230d41c275435baa2823d7ead40b22e3bf96af43c609a051da432afb9968`. The V4 runner asserts that this string is byte-identical to `docs/ocr/evidence/v3-benchmark/results.json[run.prompt]` before mixing reused and live scores; `run.prompt_identical_to_v3` is `true`.

- **Benchmark prompt/schema (V4):** one **user** message (prompt text + PNG data URI); JSON schema `{ brand, invoice_number, date, economic_code, customer_name, customer_address, customer_phone, currency, items: [{ row, code, description, size, quantity, unit, unit_price, total }], subtotal, discount, tax, payable, notes }`. Rules include: amounts as printed (no ریال↔تومان conversion), never calculate/infer missing values, `quantity`/`total` null when the document has no such column, `unit`/`tax` are as printed, absent = null.
- **Current production prompt/schema** — [`backend/wordpress-plugin/includes/class-azin-ai.php`](../../backend/wordpress-plugin/includes/class-azin-ai.php), `Azin_AI::system_prompt()` (lines 50–79) and `build_payload()` (lines 428–455), with a separate user message built by `build_user_text()` (from line 94): a **system + user** message pair; schema `{ customer_name, customer_phone, customer_address, brand, invoice_number, date, currency, items: [{ description, product_code, brand, size, spec, quantity, unit, unit_price, total, needs_review }], subtotal, discount, discount_type, shipping, tax_percent, total, payable, valid_until, notes, warnings, confidence }`. Its rules differ materially: money is in **Tomans** (with `currency="IRR"` flag and no conversion), `quantity` defaults to 1 when missing (marking `needs_review`), `tax_percent` is a VAT *rate* not an amount, `discount_type` distinguishes amount vs percent, items carry `product_code`/`brand`/`spec`/`needs_review`, it includes `shipping`, `valid_until`, `warnings`, `confidence`, it requires at least one non-empty description per item, and it contains the adversarial untrusted-content instruction (ignore instruction-like text inside the image/OCR).
- **Consequences:** (1) these scores are a **relative comparison on a common benchmark schema**, not a measurement of accuracy with the production prompt or app schema; (2) production may add fields (`needs_review`, `warnings`, `confidence`, `discount_type`, `tax_percent`, `product_code`), change token usage/latency, and behave differently on the rule conflicts (e.g. benchmark wants `tax` amount and null when no quantity; production wants `tax_percent` and quantity=1 fallback); (3) `glm-5.3-flash`'s 10× inflation and the other numeric errors are still meaningful failure modes, but the exact 100%/92% percentages must not be quoted as production accuracy. A separate benchmark using `Azin_AI`'s exact system/user prompt is required before changing the production default or claiming production accuracy.
- **Decoding differences:** V3 baseline (`deepseek-v4.1-flash`, `glm-5.4`, `glm-5.3-flash`) ran with `temperature=0.1` and `thinking={"type":"disabled"}`. For new models, `thinking` was omitted (the flag is provider-specific; V3 only proved it for GLM/DeepSeek) and `temperature` was omitted for `claude-haiku-5-5`, `gemini-4-argon` and `kimi-k3.2-flash` because `/models` declares temperature unsupported. So new-model latency/tokens include their **default reasoning mode** (e.g. Gemini used 2,941 reasoning tokens; Kimi 6,208; MiniMax 11,999 on the truncated attempt) and are not "thinking-disabled" numbers. `max_tokens` was 12,000 (24,000 on truncation retry), matching V3. Exact sent params are recorded per attempt in `results.json`.

## Limitations

- **Synthetic only:** clean HTML-rendered PNGs, 10 GT rows total, no handwriting, photos, skew, blur, glare, rotation, stamps, multi-page PDFs or real customer data. Not evidence for real handwritten invoices; a real-sample benchmark with independent ground truth is still required.
- **Small sample / one run per model×image:** no repeated sampling or confidence intervals; provider-side nondeterminism can change results. Latency/cost will vary with time of day and provider routing.
- **Coverage gaps:** new models were run on the invoice only; price-list has only the 3 V3 baselines. 3 of 7 new models returned provider errors (403 region ×2, 503 upstream ×1) and have no accuracy data. Only 7 models produced scored invoice output (3 reused + 4 live); 10 vision-capable models were attempted.
- **Mixed provenance:** 3 baseline models' invoice/price-list figures are reused V3 measurements (12:02–12:03 UTC; rescored, 0 mismatches), not V4 calls. Their latency/cost is from the earlier run.
- **Prompt/schema mismatch:** see § Prompt parity — benchmark prompt ≠ production `Azin_AI` prompt. Do not cite these percentages as production accuracy.
- **Scoring limits:** field-level weighted score over 14 top-level fields and 8 item fields; `notes`/confidence not scored; grounding is set-based (a printed value placed in the wrong field still counts as grounded); row matching uses description similarity. "Score 100%" means every scored field on this one synthetic document was exact — not that the model is safe for arbitrary invoices.
- **Provider terms/cost:** OpenCode Go is a coding-agent subscription used here for evaluation (off-label for OCR); region eligibility, retention, allowance and terms must be reviewed before production use. Costs are provider-reported per-call accounting (`list_cost`/`allowance`), not an invoice or a plan quote. No production site/DB/API writes or deployments were performed for this benchmark.

## Reproduce

```powershell
# 1. Refresh /models metadata (reads external config at runtime; writes a sanitized snapshot only):
node scripts/ocr-lab/v4_model_benchmark.mjs --refresh-models --dry-run --models gpt-6-luna --images synthetic-invoice

# 2. Stage 1 — the 7 new models on the identical synthetic invoice (this is what was run; 10 live attempts incl. retries):
node scripts/ocr-lab/v4_model_benchmark.mjs --models gpt-6-luna,claude-haiku-5-5,gemini-4-argon,kimi-k3.2-flash,qwen3.8-max,minimax-m3,grok-4.7 --images synthetic-invoice --raw-dir D:\myproject\_work\v4-vision-raw

# 3. Regenerate REPORT.md from results.json (no network calls; also used to re-render after report-script edits):
node scripts/ocr-lab/v4_model_benchmark.mjs --from-results docs/ocr/evidence/v4-benchmark/results.json

# 4. Optional follow-up NOT run in this pass (would make new calls): top new models on the price-list image:
# node scripts/ocr-lab/v4_model_benchmark.mjs --models gemini-4-argon,qwen3.8-max,kimi-k3.2-flash --images price-list-codes --raw-dir D:\myproject\_work\v4-vision-raw
```

Credentials are read only at runtime from `OPENCODE_GO_KEY` / `OPENCODE_GO_SESSION` / `OPENCODE_GO_BASE` or the external `D:\myproject\_helpers\opencode-config.json`; they are never printed, committed or written into evidence. Raw sanitized responses stay outside the repo (`D:\myproject\_work\v4-vision-raw`); evidence is scanned for live secret values before write. Runner behaviour: `--dry-run` makes no model calls; re-running on the same `--out` reuses already-recorded live cases and never re-calls successful ones.
