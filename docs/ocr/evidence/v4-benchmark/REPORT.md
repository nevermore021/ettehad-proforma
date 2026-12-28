# V4 Vision Model Benchmark — OpenCode Go (synthetic invoice & price list)

**Generated:** 2026-12-28T17:53:51.232Z · **Runner:** [`scripts/ocr-lab/v4_model_benchmark.mjs`](../../../scripts/ocr-lab/v4_model_benchmark.mjs) v1.0.0 · **Scoring:** [`scripts/ocr-lab/v3_vision_scoring.mjs`](../../../scripts/ocr-lab/v3_vision_scoring.mjs) v1.0.0 (unmodified V3 weights)

**Evidence:** [`results.json`](results.json) (per-case scores, raw sanitized model output, attempts, usage, cost) · [`models-snapshot.json`](models-snapshot.json) (sanitized `GET /models` at 2026-12-28T17:01:38.538Z) · **Recommendation:** [`docs/ocr/V4_MODEL_COMPARISON.md`](../../V4_MODEL_COMPARISON.md)

## Scope — read this before using the numbers

- **Synthetic, clean, HTML-rendered images only.** These are not real handwritten invoices, not phone photos, and contain no real customer data. Results measure model capability on clean synthetic Persian documents only; do not claim real-world/handwritten accuracy from this benchmark.
- **Identical inputs:** same two PNGs verified against their ground-truth SHA-256 and source HTML hash; same byte-identical prompt (sha256 `284f230d41c27543…`), same v3 scoring module, same `max_tokens`/temperature where supported.
- **Calls:** 10 live chat-completion attempt(s) for 7 new case(s) in this V4 benchmark (4 returned valid JSON; 3 failed at provider level), plus 6 V3 baseline case(s) reused without re-calling (3 models × 2 images). One `GET /models` metadata refresh (not a completion). Total live list cost $0.1298, allowance $0.4241. See the exact call ledger below.
- **Models:** 10 vision-capable models attempted on the identical synthetic invoice (7 produced scored output; 3 failed at provider level and scored 0 — provider errors are listed separately and are not accuracy evidence). 3 models have price-list scores (V3 baseline only; new models were not run on price-list); 3 have both images.
- **Parameter note:** the V3 baseline used `temperature=0.1` and `thinking={type:"disabled"}` for all three reused models. For new models, `thinking` is sent only to GLM/DeepSeek families (where V3 proved the field is accepted); /models declares `temperature` unsupported for Claude, Gemini and Kimi K3.2, so it is omitted there. All other parameters are shared. Exact sent parameters are in each case's `request_params` and in the ledger.
- **Prompt parity:** this benchmark reuses the V3 benchmark prompt (single user message, benchmark JSON schema: `brand`, `invoice_number`, `date`, `economic_code`, customer fields, `currency`, `items[]` with row/code/description/size/quantity/unit/unit_price/total, `subtotal`, `discount`, `tax`, `payable`, `notes`). It is byte-identical to the V3 benchmark prompt (`284f230d41c275435baa2823d7ead40b22e3bf96af43c609a051da432afb9968`) and is **not** the current production `Azin_AI::system_prompt()` in `backend/wordpress-plugin/includes/class-azin-ai.php` (system+user split, different app-oriented schema). See [V4_MODEL_COMPARISON.md](../../V4_MODEL_COMPARISON.md) § Prompt parity.

## TL;DR

- **Top synthetic-invoice score:** `gemini-4-argon` (Google) **100.00%** · JSON clean · rows exact 4/4 · ungrounded num/code/rows 0/0/0 · 32.37 s · list $0.0792 · source v4-live.
- **Second:** `deepseek-v4.1-flash` (DeepSeek) **92.00%** · 6.76 s · list $0.000604 · ungrounded 0/0/0.
- **Third:** `qwen3.8-max` (Alibaba) **86.50%** · 130.86 s · list $0.0101 · ungrounded 1/0/0.
- **Fastest successful invoice call:** `deepseek-v4.1-flash`; **cheapest at list price (successful):** `deepseek-v4.1-flash`. (Provider-error cases are excluded from latency/cost rankings.)
- **Grounding-safe on invoice (0 ungrounded values/codes, 0 invented rows):** `gemini-4-argon`, `deepseek-v4.1-flash`, `minimax-m3`.
- **Best two-image mean (V3 baseline + top new models only):** `deepseek-v4.1-flash` **94.67%** (invoice 92.00%, price list 97.33%).
- **Live call outcomes:** 4/7 new cases returned valid JSON; 3 failed at provider level (`gpt-6-luna`: HTTP 403 — This model is not available in your country \| RegionError; `claude-haiku-5-5`: HTTP 503 — Upstream request failed: Endpoint is unavailable. \| server_error; `grok-4.7`: HTTP 403 — This model is not available in your country \| RegionError). These are **not image-modality rejections** (no HTTP 400/415/422 image rejection was returned): they are region/upstream availability failures, so they prove nothing about those models' vision accuracy. Failed calls reported no usage/cost.
- **Vision-modality rejections:** 0 (text-only models were not called in V4; prior V3 evidence is cited below).

> **No real handwritten invoices were tested.** Any handwritten/real-phone accuracy claim needs a separate dataset and benchmark.

## Model availability (`/models`, 42 models; 34 with image input)

| Model | Provider | /models image modalities | Vision (metadata) | Temp supported | Benchmarked images | Live calls | V3 cases reused | Live outcome | Vision failure |
|---|---|---|---|---|---|---:|---:|---|---|
| `deepseek-v4.1-flash` | DeepSeek | image/jpeg, image/png, image/gif, image/webp | ✓ | ✓ | synthetic-invoice (v3 reuse); price-list-codes (v3 reuse) | 0 | 2 | ok | no |
| `glm-5.4` | Zhipu | image/jpeg, image/png | ✓ | ✓ | synthetic-invoice (v3 reuse); price-list-codes (v3 reuse) | 0 | 2 | ok | no |
| `glm-5.3-flash` | Zhipu | image/jpeg, image/png | ✓ | ✓ | synthetic-invoice (v3 reuse); price-list-codes (v3 reuse) | 0 | 2 | ok | no |
| `gpt-6-luna` | OpenAI | image/jpeg, image/png, image/gif, image/webp | ✓ | ✓ | synthetic-invoice (live) | 1 | 0 | **failed** (HTTP 403) | no |
| `claude-haiku-5-5` | Anthropic | image/jpeg, image/png, image/gif, image/webp | ✓ | ✗ | synthetic-invoice (live) | 2 | 0 | **failed** (HTTP 503) | no |
| `gemini-4-argon` | Google | image/png, image/jpeg, image/webp, image/heic, image/heif | ✓ | ✗ | synthetic-invoice (live) | 1 | 0 | ok | no |
| `kimi-k3.2-flash` | Moonshot | image/jpeg, image/png, image/gif, image/webp, image/bmp, image/heic, image/heif | ✓ | ✗ | synthetic-invoice (live) | 1 | 0 | ok | no |
| `qwen3.8-max` | Alibaba | image/bmp, image/jpeg, image/png, image/tiff, image/webp, image/heic | ✓ | ✓ | synthetic-invoice (live) | 2 | 0 | ok | no |
| `minimax-m3` | MiniMax | image/jpeg, image/png, image/gif, image/webp | ✓ | ✓ | synthetic-invoice (live) | 2 | 0 | ok | no |
| `grok-4.7` | xAI | image/jpeg, image/png, image/webp | ✓ | ✓ | synthetic-invoice (live) | 1 | 0 | **failed** (HTTP 403) | no |

Not benchmarked but vision-capable per /models (24): `gpt-5.6-luna`, `kimi-k3`, `mimo-v2.6-flash`, `mimo-v2.6-pro`, `minimax-m3.1-flash`, `qwen3.8-flash`, `qwen3.7-plus`, `kimi-k3.1-pro`, `hy4`, `qwen4-max`, `longcat-2.5`, `step-5`, `jev-1.14`, `gemini-decision-1`, `gpt-6-luna-decision`, `hy4-flash`, `minimax-m4`, `muse-ember-1.1`, `deepseek-v4.1-flash-fast`, `gemini-decision-2`, `jev-1.16`, `kimi-k3.1-pro-fast`, `subq-savant-1.4`, `subq-savant-1.5`.

Text-only / non-image models in /models (8): `deepseek-v4-pro`, `glm-5.3`, `iceman-contributor-free`, `text-embedding-3-small`, `qwen3-embedding-8b`, `gemini-embedding-2`, `beam-contributor`, `glm-5.3-fast`. They were not called in V4 (no budget spent on predictable image rejections). Prior V3 evidence: `glm-5.3` live image probe returned HTTP 400 `Invalid image or video input`; `deepseek-v4-pro` lead probe HTTP 400; `glm-5.3-fast` text-only per /models and not probed.

## Primary comparison — synthetic invoice (identical image; 7 scored models)

| # | Model (provider) | Score | JSON | Rows exact | Code | Unit price | Payable | Ungrounded num/code/rows | Latency | List $ | Allowance $ | Source |
|---|---|---:|---|---:|---:|---:|---|---:|---:|---:|---:|---|
| 1 | **gemini-4-argon** (Google) | **100.00%** | clean | 4/4 | 100.0% | 100.0% | ✓ | 0 / 0 / 0 | 32.37 s | $0.0792 | $0.3166 | live |
| 2 | **deepseek-v4.1-flash** (DeepSeek) | **92.00%** | clean | 4/4 | 100.0% | 100.0% | ✓ | 0 / 0 / 0 | 6.76 s | $0.000604 | $0.000362 | v3 reuse |
| 3 | **qwen3.8-max** (Alibaba) | **86.50%** | clean | 3/4 | 100.0% | 100.0% | ✓ | 1 / 0 / 0 | 130.86 s | $0.0101 | $0.0404 | live |
| 4 | **kimi-k3.2-flash** (Moonshot) | **84.00%** | clean | 3/4 | 100.0% | 75.0% | ✗ | 3 / 0 / 0 | 56.15 s | $0.008854 | $0.0354 | live |
| 5 | **glm-5.4** (Zhipu) | **76.50%** | clean | 1/4 | 100.0% | 75.0% | ✓ | 2 / 0 / 0 | 9.70 s | $0.007820 | $0.0313 | v3 reuse |
| 6 | **minimax-m3** (MiniMax) | **73.50%** | embedded | 0/4 | 100.0% | 100.0% | ✓ | 0 / 0 / 0 | 116.11 s | $0.0317 | $0.0317 | live |
| 7 | **glm-5.3-flash** (Zhipu) | **46.00%** | clean | 0/4 | 100.0% | 0.0% | ✗ | 12 / 0 / 0 | 9.43 s | $0.000926 | $0.000926 | v3 reuse |

Full component breakdown and per-field comparisons are in `results.json` (`cases[].score`). "Ungrounded" means a numeric/code value returned by the model that is not printed on the document (hallucination signal, per `v3_vision_scoring.mjs`). Invoice JSON must be parseable; `code` is `null` on this invoice (no code column), so a non-null code would be an invented code.

### Provider-error cases on the invoice (no model output — scored 0, not accuracy evidence)

| Model (provider) | HTTP | Finish | Attempts | Final-attempt latency | Error |
|---|---:|---|---:|---:|---|
| `grok-4.7` (xAI) | 403 | — | 1 | 0.99 s | This model is not available in your country \| RegionError |
| `claude-haiku-5-5` (Anthropic) | 503 | — | 2 | 1.73 s | Upstream request failed: Endpoint is unavailable. \| server_error |
| `gpt-6-luna` (OpenAI) | 403 | — | 1 | 3.79 s | This model is not available in your country \| RegionError |

None of these is an image-modality rejection: `gpt-6-luna` and `grok-4.7` returned HTTP 403 `RegionError: This model is not available in your country`; `claude-haiku-5-5` returned HTTP 503 `server_error: Upstream request failed: Endpoint is unavailable.` on both attempts. All three are listed as vision-capable (image/png) in /models; their vision accuracy is **not measurable from this environment** and they are excluded from the scored ranking.

## Secondary comparison — price list codes (3 models; V3 baseline only — new models were NOT run on this image)

| # | Model (provider) | Score | JSON | Rows exact | Codes | Size | Unit price | Kept null (qty/total) | Spurious fields | Ungrounded num/code/rows | Latency | List $ | Source |
|---|---|---:|---|---:|---:|---:|---:|---|---:|---:|---:|---:|---|
| 1 | **deepseek-v4.1-flash** (DeepSeek) | **97.33%** | clean | 5/6 | 100.0% | 100.0% | 83.3% | 100.0% / 100.0% | 0 | 1 / 0 / 0 | 5.47 s | $0.000549 | v3 reuse |
| 2 | **glm-5.4** (Zhipu) | **89.67%** | clean | 4/6 | 100.0% | 100.0% | 83.3% | 100.0% / 100.0% | 0 | 1 / 0 / 0 | 9.59 s | $0.006527 | v3 reuse |
| 3 | **glm-5.3-flash** (Zhipu) | **84.33%** | clean | 2/6 | 100.0% | 100.0% | 50.0% | 100.0% / 100.0% | 0 | 3 / 0 / 0 | 9.82 s | $0.000808 | v3 reuse |

The price-list image has no quantity/total/invoice/customer columns; returning non-null values for those fields is penalised (null retention and grounding).

## Two-image mean — models evaluated on both images (3 models)

| # | Model (provider) | Invoice | Price list | Mean | Invoice / PL latency | Mean latency | List $ (both) | Allowance $ (both) | Ungrounded num/code/rows |
|---|---|---:|---:|---:|---|---:|---:|---:|---|
| 1 | **deepseek-v4.1-flash** (DeepSeek) | 92.00% | 97.33% | **94.67%** | 6.76 s / 5.47 s | 6.12 s | $0.001153 | $0.000691 | 1 / 0 / 0 |
| 2 | **glm-5.4** (Zhipu) | 76.50% | 89.67% | **83.09%** | 9.70 s / 9.59 s | 9.64 s | $0.0143 | $0.0574 | 3 / 0 / 0 |
| 3 | **glm-5.3-flash** (Zhipu) | 46.00% | 84.33% | **65.16%** | 9.43 s / 9.82 s | 9.63 s | $0.001734 | $0.001734 | 15 / 0 / 0 |

Only the 3 V3 baseline models have been evaluated on both images; the 7 new models have invoice-only scores in this pass (no price-list live calls were made). The primary comparison is the invoice table above because all 10 models were attempted on that identical image.

## Hallucination and grounding signals

| Model | Image | Ungrounded numeric (money/qty) | Ungrounded codes | Invented rows | Spurious scalar/item | Detail |
|---|---|---:|---:|---:|---:|---|
| `gemini-4-argon` | synthetic-invoice | 0 (0/0) | 0 | 0 | 0/0 | — |
| `deepseek-v4.1-flash` | synthetic-invoice | 0 (0/0) | 0 | 0 | 0/0 | — |
| `qwen3.8-max` | synthetic-invoice | 1 (1/0) | 0 | 0 | 0/0 | subtotal=27120000 |
| `kimi-k3.2-flash` | synthetic-invoice | 3 (3/0) | 0 | 0 | 0/0 | tax=2400000; payable=28400000; items[1].unit_price=2900000 |
| `glm-5.4` | synthetic-invoice | 2 (2/0) | 0 | 0 | 0/0 | items[2].unit_price=3800000; items[2].total=22800000 |
| `minimax-m3` | synthetic-invoice | 0 (0/0) | 0 | 0 | 0/0 | — |
| `glm-5.3-flash` | synthetic-invoice | 12 (12/0) | 0 | 0 | 0/0 | subtotal=271300000; discount=10200000; tax=26000000; payable=286000000; items[0].unit_price=26500000; items[0].total=106000000; items[1].unit_price=36900000; items[1].total=78000000; items[2].unit_price=4800000; items[2].total=28800000; items[3].unit_price=19500000; items[3].total=58500000 |
| `deepseek-v4.1-flash` | price-list-codes | 1 (1/0) | 0 | 0 | 0/0 | items[0].unit_price=2350000 |
| `glm-5.4` | price-list-codes | 1 (1/0) | 0 | 0 | 0/0 | items[0].unit_price=3250000 |
| `glm-5.3-flash` | price-list-codes | 3 (3/0) | 0 | 0 | 0/0 | items[0].unit_price=3250000; items[2].unit_price=6200000; items[3].unit_price=8500000 |

A zero in every grounding column means the model returned only values/codes actually printed on that document (or null); it does **not** mean every value was placed in the correct field or read correctly — see field mismatches in `results.json`.

## Latency, tokens and cost (provider-reported accounting)

| Model | Cases ok/total | Prompt tok | Completion tok | Reasoning tok | Latency inv / PL | Mean latency (ok cases) | List $ (all attempts) | Allowance $ (all attempts) | Live attempts | Retries | Finish (image: reason) |
|---|---|---:|---:|---:|---|---:|---:|---:|---:|---:|---|
| `deepseek-v4.1-flash` | 2/2 | 3,660 | 1,194 | 0 | 6.76 s / 5.47 s | 6.12 s | $0.001153 | $0.000691 | 0 | 0 | synthetic-invoice:stop; price-list-codes:stop |
| `glm-5.4` | 2/2 | 7,554 | 857 | 2 | 9.70 s / 9.59 s | 9.64 s | $0.0143 | $0.0574 | 0 | 0 | synthetic-invoice:stop; price-list-codes:stop |
| `glm-5.3-flash` | 2/2 | 7,556 | 1,201 | 0 | 9.43 s / 9.82 s | 9.63 s | $0.001734 | $0.001734 | 0 | 0 | synthetic-invoice:stop; price-list-codes:stop |
| `gpt-6-luna` | 0/1 | 0 | 0 | 0 | — / — | — | $0.000000 | $0.000000 | 1 | 0 | synthetic-invoice:- |
| `claude-haiku-5-5` | 0/1 | 0 | 0 | 0 | — / — | — | $0.000000 | $0.000000 | 2 | 1 | synthetic-invoice:- |
| `gemini-4-argon` | 1/1 | 1,944 | 3,569 | 2,941 | 32.37 s / — | 32.37 s | $0.0792 | $0.3166 | 1 | 0 | synthetic-invoice:stop |
| `kimi-k3.2-flash` | 1/1 | 2,512 | 6,766 | 6,208 | 56.15 s / — | 56.15 s | $0.008854 | $0.0354 | 1 | 0 | synthetic-invoice:stop |
| `qwen3.8-max` | 1/1 | 3,391 | 1,522 | 867 | 130.86 s / — | 130.86 s | $0.0101 | $0.0404 | 2 | 1 | synthetic-invoice:stop |
| `minimax-m3` | 1/1 | 9,156 | 25,005 | 24,431 | 116.11 s / — | 116.11 s | $0.0317 | $0.0317 | 2 | 1 | synthetic-invoice:stop |
| `grok-4.7` | 0/1 | 0 | 0 | 0 | — / — | — | $0.000000 | $0.000000 | 1 | 0 | synthetic-invoice:- |

`list_cost` = provider `usage.opencode.list_cost` (USD, matches /models per-token pricing); `allowance` = provider `usage.opencode.allowance` (Go allowance accounting; not always equal to list price). Figures are provider-reported per-call accounting, not an invoice. Token/cost totals include all live attempts (including any retry); baseline rows are the reused V3 measurements, not new V4 spend.

**Retries/truncations:** `claude-haiku-5-5/synthetic-invoice` 2 attempts (12000 tok: http_503_transient → 12000 tok: final); `qwen3.8-max/synthetic-invoice` 2 attempts (12000 tok: timeout → 12000 tok: final); `minimax-m3/synthetic-invoice` 2 attempts (12000 tok: finish_reason_length → 24000 tok: final)

## Exact live call ledger (10 chat-completion requests across 7 new cases)

| Call | Model | Image | Attempt | max_tokens | HTTP | Finish | Latency | Prompt tok | Completion tok | Reasoning tok | List $ | Allowance $ | JSON | Note |
|---:|---|---|---:|---:|---:|---|---:|---:|---:|---:|---:|---:|---|---|
| 1 | `gpt-6-luna` | synthetic-invoice | 1 | 12000 | 403 | — | 3.79 s | — | — | — | — | — | invalid | This model is not available in your country \| RegionError |
| 2 | `claude-haiku-5-5` | synthetic-invoice | 1 | 12000 | 503 | — | 0.99 s | — | — | — | — | — | invalid | retry: http_503_transient |
| 3 | `claude-haiku-5-5` | synthetic-invoice | 2 | 12000 | 503 | — | 1.73 s | — | — | — | — | — | invalid | Upstream request failed: Endpoint is unavailable. \| server_error |
| 4 | `gemini-4-argon` | synthetic-invoice | 1 | 12000 | 200 | stop | 32.37 s | 1,944 | 3,569 | 2,941 | $0.0792 | $0.3166 | clean | ok |
| 5 | `kimi-k3.2-flash` | synthetic-invoice | 1 | 12000 | 200 | stop | 56.15 s | 2,512 | 6,766 | 6,208 | $0.008854 | $0.0354 | clean | ok |
| 6 | `qwen3.8-max` | synthetic-invoice | 1 | 12000 | — | — | 180.47 s | — | — | — | — | — | invalid | retry: timeout |
| 7 | `qwen3.8-max` | synthetic-invoice | 2 | 12000 | 200 | stop | 130.86 s | 3,391 | 1,522 | 867 | $0.0101 | $0.0404 | clean | ok |
| 8 | `minimax-m3` | synthetic-invoice | 1 | 12000 | 200 | length | 109.20 s | 4,578 | 12,000 | 11,999 | $0.0158 | $0.0158 | invalid | retry: finish_reason_length |
| 9 | `minimax-m3` | synthetic-invoice | 2 | 24000 | 200 | stop | 116.11 s | 4,578 | 13,005 | 12,432 | $0.0159 | $0.0159 | valid | ok |
| 10 | `grok-4.7` | synthetic-invoice | 1 | 12000 | 403 | — | 0.99 s | — | — | — | — | — | invalid | This model is not available in your country \| RegionError |

**Live-call totals:** 10 chat-completion attempts · 17,003 prompt / 36,862 completion / 34,447 reasoning tokens · list **$0.1298** · allowance **$0.4241** (provider-reported). Failed/timeout attempts (HTTP 403/503, client timeout) reported no usage and add $0.

**Reused V3 baseline cases (no V4 API call; V3 run 2026-12-28T12:03:38.592Z):**

| Model | Image | HTTP | Finish | Latency | Prompt tok | Completion tok | Reasoning tok | Score | V3 JSON |
|---|---|---:|---|---:|---:|---:|---:|---:|---|
| `glm-5.4` | synthetic-invoice | 200 | stop | 9.70 s | 4,344 | 395 | 1 | 76.50% | clean |
| `glm-5.4` | price-list-codes | 200 | stop | 9.59 s | 3,210 | 462 | 1 | 89.67% | clean |
| `glm-5.3-flash` | synthetic-invoice | 200 | stop | 9.43 s | 4,345 | 548 | 0 | 46.00% | clean |
| `glm-5.3-flash` | price-list-codes | 200 | stop | 9.82 s | 3,211 | 653 | 0 | 84.33% | clean |
| `deepseek-v4.1-flash` | synthetic-invoice | 200 | stop | 6.76 s | 1,833 | 548 | 0 | 92.00% | clean |
| `deepseek-v4.1-flash` | price-list-codes | 200 | stop | 5.47 s | 1,827 | 646 | 0 | 97.33% | clean |

**Control-plane request:** one `GET /models` metadata refresh (HTTP 200, 42 models, 2026-12-28T17:01:38.538Z; sha256 `08a7f7d0e9e38b75…`). Not a chat completion and not counted above. No text-only image probe was made in V4.

## Notable component misses

**synthetic-invoice**

- `deepseek-v4.1-flash`: brand 0.0%, customer_phone 0.0%
- `glm-5.4`: brand 0.0%, customer_phone 0.0%, economic_code 0.0%, rows_all_correct 25.0%, description_exact 50.0%, quantity_exact 75.0%, unit_price_exact 75.0%, total_exact 75.0%
- `glm-5.3-flash`: rows_all_correct 0.0%, unit_price_exact 0.0%, total_exact 0.0%, subtotal 0.0%, discount 0.0%, tax 0.0%, payable 0.0%, brand 0.0%, invoice_number 0.0%, customer_phone 0.0%, economic_code 0.0%, currency 0.0%, description_exact 50.0%, size_exact 50.0%, quantity_exact 50.0%
- `gemini-4-argon`: all components 100%
- `kimi-k3.2-flash`: tax 0.0%, payable 0.0%, invoice_number 0.0%, customer_phone 0.0%, rows_all_correct 75.0%, unit_price_exact 75.0%
- `qwen3.8-max`: subtotal 0.0%, date 0.0%, customer_phone 0.0%, rows_all_correct 75.0%, description_exact 75.0%
- `minimax-m3`: rows_all_correct 0.0%, description_exact 0.0%, invoice_number 0.0%, customer_phone 0.0%, economic_code 0.0%, size_exact 50.0%

**price-list-codes**

- `deepseek-v4.1-flash`: rows_all_correct 83.3%, unit_price_exact 83.3%
- `glm-5.4`: brand 0.0%, rows_all_correct 66.7%, description_exact 83.3%, unit_price_exact 83.3%
- `glm-5.3-flash`: brand 0.0%, rows_all_correct 33.3%, unit_price_exact 50.0%, description_exact 83.3%

## Recommendation shortlist (data-driven)

Rule: Scored invoice cases only (status ok, valid JSON). Grounding-safe = 0 ungrounded numeric values, 0 ungrounded codes, 0 invented rows. value_candidate = grounding-safe, score >= 85%, latency <= 15 s; cheapest list cost among those. accuracy_first_candidate = highest invoice score among grounding-safe models. independent_verifier_options = remaining successful providers (grounding-safe first), with caveats. minimax-m3 is the only additional grounding-safe provider; qwen3.8-max is the highest-scoring non-grounding-safe provider. These are shortlist facts only; the final routing decision is authored in docs/ocr/V4_MODEL_COMPARISON.md.

- **Value candidate (grounding-safe, score ≥85%, ≤15 s, cheapest):** `deepseek-v4.1-flash` (DeepSeek) — invoice 92.00%, rows 4/4, ungrounded 0/0/0, 6.76 s, list $0.000604, allowance $0.000362
- **Accuracy-first candidate (grounding-safe):** `gemini-4-argon` (Google) — invoice 100.00%, rows 4/4, ungrounded 0/0/0, 32.37 s, list $0.0792, allowance $0.3166
- **Grounding-safe models:** `gemini-4-argon` 100.00%, `deepseek-v4.1-flash` 92.00%, `minimax-m3` 73.50%
- **Successful but with ungrounded values:** `qwen3.8-max` (86.50%; 1 numeric, 1 money), `kimi-k3.2-flash` (84.00%; 3 numeric, 3 money), `glm-5.4` (76.50%; 2 numeric, 2 money), `glm-5.3-flash` (46.00%; 12 numeric, 12 money)
- **Independent verifier options (other successful providers):**
  - `minimax-m3` (MiniMax) — 73.50%, rows 0/4, 116.11 s (2 attempts), list $0.0317 · **grounding-safe** · caveats: rows fully exact 0/4; slow final attempt: 116.11 s, 2 attempts, 225.31 s total; non-clean JSON (parsed from prose/fences)
  - `qwen3.8-max` (Alibaba) — 86.50%, rows 3/4, 130.86 s (2 attempts), list $0.0101 · caveats: 1 ungrounded numeric field(s) (1 money); rows fully exact 3/4; slow final attempt: 130.86 s, 2 attempts, 311.33 s total
  - `kimi-k3.2-flash` (Moonshot) — 84.00%, rows 3/4, 56.15 s (1 attempt), list $0.008854 · caveats: 3 ungrounded numeric field(s) (3 money); rows fully exact 3/4; slow final attempt: 56.15 s
  - `glm-5.4` (Zhipu) — 76.50%, rows 1/4, 9.70 s (1 attempt), list $0.007820 · caveats: 2 ungrounded numeric field(s) (2 money); rows fully exact 1/4
- **Provider-error models (not scored):** `grok-4.7` HTTP 403, `claude-haiku-5-5` HTTP 503, `gpt-6-luna` HTTP 403

The final primary/fallback/verifier roles are decided in [`../../V4_MODEL_COMPARISON.md`](../../V4_MODEL_COMPARISON.md). The rule-based shortlist is not the final recommendation: it cannot weigh a 100% score that costs ~131× more per invoice against 92% at ~6.8 s.

## Limitations

- **Synthetic clean renders only.** Two HTML-rendered PNGs (one invoice, one price list), 10 GT rows total, no skew, blur, glare, low light, rotation, stamps, handwriting, multi-page PDFs, phone photos, or real customer data. Real-world and handwritten accuracy can be lower. **No handwritten invoice was tested.**
- **One run per model × image.** No repeated sampling, confidence interval or provider-side variance estimate; model IDs, reasoning modes and prices can change.
- **Mixed provenance.** The 3 baseline models' invoice and price-list figures are reused V3 measurements (2026-12-28 12:02–12:03 UTC) and were rescored from raw JSON (0 mismatches); the 7 new models were called live in V4 (17:12–17:23 UTC). Latency/cost conditions may differ slightly by time of day; the prompt, image, scoring and decoding parameters are matched where the provider supports them.
- **Coverage gaps.** New models were evaluated on the invoice only; there is no price-list result for `gemini-4-argon`, `qwen3.8-max`, `kimi-k3.2-flash` or `minimax-m3`. Three of the seven new models (`gpt-6-luna`, `claude-haiku-5-5`, `grok-4.7`) returned provider errors (403 region / 503 upstream unavailable) and have no accuracy measurement; only 7 models (3 reused + 4 live) produced scored invoice output.
- **Parameter differences:** Claude, Gemini and Kimi K3.2 ran without a temperature field (/models says unsupported); non-GLM/DeepSeek models ran with their default reasoning mode because the provider-specific `thinking` flag was not sent. Reasoning tokens and latency reflect those defaults; they are not directly comparable as "thinking disabled" numbers.
- **Prompt parity:** the benchmark prompt is the V3 benchmark prompt (single user message, extraction schema above), **not** the current production `Azin_AI::system_prompt()` in `backend/wordpress-plugin/includes/class-azin-ai.php` (system+user split; app schema with `product_code`, per-item `brand`/`spec`/`needs_review`, `discount_type`, `shipping`, `tax_percent`, `total`, `valid_until`, `warnings`, `confidence`; adversarial untrusted-content framing). These scores compare models on a common benchmark schema; they do not validate the production prompt or app schema.
- **Scoring is field-level** (14 top-level fields and 8 item fields); `notes` and confidence are not scored. Grounding is set-based, so a printed value placed in the wrong field still counts as grounded. Row matching uses description similarity.
- **Single provider, off-label use.** OpenCode Go is a coding-agent subscription used here for evaluation; terms, region eligibility, retention and allowance must be reviewed before production. Availability/cost are provider-reported for this run only.
- **No production or app E2E** was performed here; this covers extraction quality and API behavior only.

## Reproduce (no secrets printed)

```powershell
# 1. Optional metadata refresh (reads external config at runtime, writes sanitized snapshot only):
node scripts/ocr-lab/v4_model_benchmark.mjs --refresh-models --dry-run --models gpt-6-luna --images synthetic-invoice

# 2. Stage 1 — 7 new vision models on the identical synthetic invoice:
node scripts/ocr-lab/v4_model_benchmark.mjs --models gpt-6-luna,claude-haiku-5-5,gemini-4-argon,kimi-k3.2-flash,qwen3.8-max,minimax-m3,grok-4.7 --images synthetic-invoice --raw-dir D:\myproject\_work\v4-vision-raw

# 3. Stage 2 was NOT run in this pass: new models have invoice-only results; price-list has the 3 V3 baseline models only.
#    Optional follow-up (would make NEW API calls, not executed):
# node scripts/ocr-lab/v4_model_benchmark.mjs --models gemini-4-argon,qwen3.8-max,kimi-k3.2-flash --images price-list-codes --raw-dir D:\myproject\_work\v4-vision-raw

# 4. Regenerate this report from results.json (no network calls):
node scripts/ocr-lab/v4_model_benchmark.mjs --from-results docs/ocr/evidence/v4-benchmark/results.json
```

Environment variables `OPENCODE_GO_KEY`, `OPENCODE_GO_SESSION` and `OPENCODE_GO_BASE` override the external config; the key/session are never included in evidence. Raw sanitized provider responses are kept outside the repo in `D:\myproject\_work\v4-vision-raw` (by default `../_work/v4-vision-raw/<stamp>`).

