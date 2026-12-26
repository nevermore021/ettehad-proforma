# OCR Error Analysis — numeric confusion, hallucinations, fields and preprocessing

Requirement IDs: **OCR-1, HW-2, SEC-OCR-1**. Date: **2026-12-24**. Scope: the measured runs in
[`OCR_ENGINE_BENCHMARK.md`](OCR_ENGINE_BENCHMARK.md). Raw numbers:
[`evidence/benchmark-summary.json`](evidence/benchmark-summary.json),
[`evidence/ocr-error-analysis.json`](evidence/ocr-error-analysis.json).

**One-line conclusion:** the engines can find the structure (item lines and `عدد` units are
recognised, codes/date are sometimes right), but **Persian-digit monetary values are not
recovered** — 0/12 amounts on a clean synthetic invoice and 0/12 on real handwritten pages. The
observed failures are **missing, truncated, digit-substituted and RTL-reordered amounts**, plus
misread codes. No plausible *unrelated* price was produced by the OCR engines, but the numeric
output is unsafe for money and must never be auto-accepted.

---

## 1. Numeric error taxonomy (observed)

| # | Pattern | Examples (OCR → GT) | Where seen | Severity |
|---|---|---|---|---|
| N1 | **Persian digit glyph substitution `۲ → ۳`** (and extra/misplaced digits in phone) | invoice `۰۳۳۱-۱۴۰۵` → `۰۲۳۱-۱۴۰۵`; economic code `۴۱۱۳۳۴۵۶۷۸` → `۴۱۱۲۳۴۵۶۷۸`; phone `۰۳۲۱۸۸۷۷۶۶۵۵` / `۰۳۱۸۸۷۷۶۶۵۵` → `۰۲۱۸۸۷۷۶۶۵۵` | Tesseract best `fas` psm3/psm4 (all preprocess variants); also the v1 isolated-digit test (`۲→۳`) | High — wrong code/phone |
| N2 | **Amount columns not recognised at all** | Item and total rows keep labels but values become `را۱`, `۱۰`, `رترد`, `۳0`, `۳`, `۱۵`, `رتمد`, `موم مش۳`; totals `جمع کل:۳` | Tesseract best `fas`, psm4 + app_gray (the best text run) | Fatal for pricing — 0/12 |
| N3 | **Truncated amount** (last digit/zero lost; thousands grouping broken) | RapidOCR RTL-fixed: `2,650,00` → `265000` (GT 2,650,000), `3,900,0`, `2,880,0`, `1,950,00`; EasyOCR: `1950`, `2650`, `27130`, `2880`; RapidOCR raw: `2,650,00`, `3,900,0`, `2,880,0` | RapidOCR arabic (+/- RTL fix), EasyOCR `fa`; also `tessdata_fast` fragments `1231`, `8600` | Fatal — a truncated price may look like a real smaller price |
| N4 | **RTL digit-group reversal / reorder** | RapidOCR raw output: `٠٠،۶۵۰،٢` (2,650,00), `،٩٠٠،٣` (3,900,), `١۳،٢٧` (27,13, …), `۱۲،۱` | RapidOCR arabic without RTL fix; residual fragments `00600/00650/00850/00950/0880` after fix | Fatal — numbers are right digits in wrong order |
| N5 | **Date / phone digits** | RapidOCR RTL-fixed: date `۱۴۵/٢/٢٢` → `۱۴۰۵/۰۲/۲۲` (missing 0); phone `۲۱۸۸۷۷۶۶۵۵` (missing leading 0); EasyOCR date wrong | RapidOCR, EasyOCR | Medium/High |
| N6 | **Amount-like code misread** | `03188776655` for phone; `0331` for invoice prefix; `4113345678` for economic code | Tesseract best (see §2) | High — wrong identifier |
| N7 | **Extra numeric tokens / fragments** | `1360`, `1399` (fast psm3); `500000` (fas+eng psm4 app_gray); `039391` (latin fas+eng psm4); `2000`, `3001` (latin fas-only) | see §2 | Medium — potential fake price; classify as unexplained |
| N8 | **Legitimate numbers preserved** | date `۱۴۰۵/۰۲/۲۲` correct in Tesseract best; quantities 4/2/6/3 and `عدد` ×4; row order/line order correct; estimates `90`, `6`, `4`, `10`, `7` | Tesseract best, RapidOCR, EasyOCR (units/order usually OK) | — |

The `۲ → ۳` confusion is consistent with the v1 finding in `docs/MODELS.md` §3.1: the problem is
the glyph shapes themselves, not the thousands separator. Upscaling (2×) improved overall CER but
still left **0/12** amounts and the same code errors (`0331`, `4113345678`), so it is not a fix.

---

## 2. "Hallucination" / invented numeric tokens

`hallucinated_numeric_tokens` in `metrics.py` = OCR numeric tokens with ≥4 digits not present in
the GT allowed numeric set. That is a **strict proxy**: it includes digits substituted inside a
real field and truncated fragments. `scripts/ocr-lab/error_analysis.py` classifies each token:

- **misread_gt_field** — within edit distance 1–2 of a GT value (digit substitution in a real code/amount);
- **truncated_or_fragment** — a substring/superset of a GT value (e.g. `2650` ⊂ `2650000`);
- **unexplained** — not attributable to any GT value by that rule (closest to a fabricated value,
  but manually it is mostly digit-reordered fragments of real amounts; e.g. `00650` from RapidOCR).

| run | not-in-GT | misread field | truncated/fragment | unexplained | examples |
|---|---|---|---|---|---|
| Tesseract best `fas` psm4 app_gray | 3 | **3** | 0 | **0** | `032188776655`, `0331`, `4113345678` |
| Tesseract best `fas` psm4 orig | 3 | **3** | 0 | **0** | `03188776655`, `0331`, `4113345678` |
| Tesseract best `fas` psm3 orig | 3 | **3** | 0 | **0** | same |
| Tesseract best `fas` psm3 upscale2x | 3 | **3** | 0 | **0** | same + `032188776655` |
| Tesseract fast `fas` psm3 | 5 | 0 | 3 | **2** | `1231`, `24112345678`, `8600`; unexplained `1360`, `1399` |
| Tesseract best `fas+eng` psm4 app_gray | 5 | **5** | 0 | **0** | `032188776655`, `0331`, `4113345678`, `500000` |
| Tesseract latin `fas+eng` psm4 (control) | 1 | 0 | 0 | **1** | `039391` |
| Tesseract latin `fas` only psm3 | 6 | 0 | 4 | **2** | `000200`, `0031000`, `1000`, `1000500`; `2000`, `3001` |
| Tesseract latin `eng` only psm3 | 2 | 0 | 0 | **2** | `039391`, `1511` |
| RapidOCR arabic + RTL fix | 6 | 0 | 1 | **5** | `2188776655`; `00600`, `00650`, `00850`, `00950`, `0880` |
| RapidOCR arabic raw | 7 | 0 | 7 | 0 | `1950`, `2650`, `28600`, `2880`, `3900`, `5850`, `2188776655` |
| EasyOCR `fa` | 5 | 0 | 5 | **0** | `1950`, `2650`, `27130`, `2880`, `2188776` |

Reading this honestly:

- On the best Tesseract configurations, **all** non-GT numeric tokens are digit misreads of real
  fields; there is **no evidence of an invented plausible price**. The `500000` in the `fas+eng`
  run is a fragment/extra; it is not a GT amount.
- RapidOCR's RTL-fixed "unexplained" tokens (`00600`, `00650`, …) are inspected amounts whose
  digit order was mangled by the RTL handling; they are not free-standing fabricated prices, but
  under the strict rule they are unexplained → **must be counted as unsafe**.
- EasyOCR and raw RapidOCR mostly produce **truncated amounts** — which is the most dangerous
  class for a human, because `2650` looks like a valid small price and `2,650,00` looks like
  `2,650,00…`.
- **No OCR engine output was allowed to become a catalog price.** Per SEC-OCR-1 any numeric field
  must be grounded and human-confirmed. The AI layer is designed to return `null` +
  `needs_review=true` rather than fill an ungrounded number; it was not live-tested (no key).

**Requirement answer (measured):** *"hallucinated price/code count"* — strict non-GT numeric
tokens: **3** for the best Tesseract run (all 3 are misread real codes; 0 invented), **5** for
Tesseract fast psm3 (2 unexplained), **6** for RapidOCR RTL-fixed, **5** for EasyOCR (all
truncated fragments). For a count of "plausible unrelated values", **0** were observed; but
**0/12 amounts exact** is itself a failing result under the ≥95 % goal.

---

## 3. Code / unit / line-order accuracy (not just amounts)

| run | codes exact (invoice, econ, phone, date) | units `عدد` = 4 | item line order | checklist fails |
|---|---|---|---|---|
| Tesseract best `fas` psm4 app_gray | **1/4** (only date) | ✅ 4/4 | ✅ 1.00 | invoice_no, economic_code, phone |
| Tesseract best `fas` psm4 orig | **1/4** (only date) | ✅ 4/4 | ✅ 1.00 | invoice_no, economic_code, phone, payable_label |
| Tesseract best `fas` psm3 app_gray | **1/4** (only date) | ✅ 4/4 | ✅ 1.00 | invoice_no, economic_code, phone |
| Tesseract best `fas` psm3 orig | **1/4** (only date) | ✅ 4/4 | ✅ 1.00 | invoice_no, economic_code, phone, discount_label |
| **Tesseract fast `fas` psm3** | **4/4** ✅ (invoice, econ, phone, date all correct in this run) | ✅ 4/4 | ✅ 1.00 | item_cap, discount_label, payable_label |
| Tesseract best `fas+eng` psm4 app_gray | **1/4** | ✅ 4/4 | ✅ 1.00 | 11 failed (see benchmark) |
| RapidOCR arabic + RTL fix | **2/4** (invoice_no ✅, economic_code ✅; phone ✗, date ✗) | ✅ 4/4 | ✅ 1.00 | date, phone, discount_label, footer_system |
| RapidOCR arabic + RTL fix, latin | 4/4 | ✅ 4/4 | ❌ 0.33 (item recall 0.75) | item_tee, discount_label, footer_cash, footer_system |
| EasyOCR `fa` | **1/4** (economic_code only) | ✅ 4/4 | ✅ 1.00 | 13 failed (most text) |
| Tesseract latin `fas+eng` psm4 | 4/4 | ✅ 4/4 | ✅ 1.00 | 7 label/field fails |
| Tesseract latin `eng` only | 4/4 | ❌ 0/4 | ❌ 0 | 13 Persian-text fails |

Notes:

- **Structure is mostly right**: units (`عدد` ×4), row order, and most labels are recovered by
  Tesseract best, RapidOCR and EasyOCR. The failure is concentrated in digits and the dense table.
- **Codes are not reliably safe either.** `tessdata_fast` happened to read all four codes
  correctly on this invoice while best did not (different binarisation/segmentation); this is
  run-to-run luck, not a rule. Never treat a code as verified because it appeared in OCR.
- **`item_cap` / `discount_label` / `payable_label`** fail when the text is visually split or
  words are joined (e.g. `مبلغ قابل پرداخت` may not match compact text; discount label missing).
- **Line-order metric** checks first occurrence of anchors in the whole text; it is lenient —
  1.00 does not mean a table was correctly reconstructed. Table structure/columns are **not**
  measured by these metrics; see blockers.

---

## 4. Examples of failed outputs vs ground truth

Tesseract best `fas`, PSM 4, app_gray (best text run):

```
GT : شماره فاکتور: ۰۲۳۱-۱۴۰۵        OCR: شماره فاکتور: ۰۳۳۱-۱۴۰۵
GT : کد اقتصادی: ۴۱۱۲۳۴۵۶۷۸           OCR: کد اقتصادی:۴۱۱۳۳۴۵۶۷۸
GT : تلفن: ۰۲۱۸۸۷۷۶۶۵۵              OCR: تلفن:۰۳۲۱۸۸۷۷۶۶۵۵
GT : ۱ زانویی ۹۰ درجه ۶ اینچ درزدار ۴ عدد ۲٬۶۵۰٬۰۰۰ ۱۰٬۶۰۰٬۰۰۰
OCR: ۱ زانویی ۹۰ درجه ۶ اینچ درزدار ۴ عدد را۱
GT : جمع کل: ۲۷٬۱۳۰٬۰۰۰           OCR: جمع کل:۳
GT : مبلغ قابل پرداخت: ۲۸٬۶۰۰٬۰۰۰ OCR: مبلغ قابل پرداخت: موم مش۳
```

RapidOCR arabic + RTL fix (examples):

```
GT : تاریخ: ۱۴۰۵/۰۲/۲۲              OCR: تاریخ: ۱۴۵/٢/٢٢
GT : ۲٬۶۵۰٬۰۰۰ / ۱۰٬۶۰۰٬۰۰۰        OCR: ٢،۶۵۰،٠٠ / ۸,  (truncated; thousands split)
GT : ۲۷٬۱۳۰٬۰۰۰                    OCR: ١۳،٢٧      (reordered/truncated)
GT : تلفن: ۰۲۱۸۸۷۷۶۶۵۵              OCR: تلفن: ۲۱۸۸۷۷۶۶۵۵•   (leading 0 lost)
```

ASCII-digit control (Tesseract best `fas+eng` psm4): **all 12 amounts exact** (`2,650,000` …
`28,600,000`), 4/4 codes, 4/4 units, order 1.00, CER 0.1575. Same invoice, Persian digits:
**0/12**. This isolates the failure to digit glyphs/RTL ordering.

---

## 5. Preprocessing A/B (measured; only claim what changed)

From `OCR_ENGINE_BENCHMARK.md` §3.2 (Tesseract best fas PSM 3 on the Persian-digit invoice):

- `upscale2x`: CER **0.4986 → 0.2932** (WER 0.7516 → 0.4575), checklist 13/17 (unchanged),
  amounts still **0/12**, RSS 157.7 → 235.3 MB, time 4.5 → 9.9 s. **Measured improvement in
  text; no numeric benefit.**
- `app_gray` (grayscale + contrast 1.18 + brightness 1.025): CER **0.4658**, checklist **14/17**,
  amounts 0/12. At PSM 4: CER 0.2288, 14/17. **Modest measured improvement for text / field
  checks; no numeric benefit.**
- `otsu`, `autocontrast + unsharp`, `app_gray + otsu`: CER 0.4767 / 0.4685 / 0.4767 — **no
  meaningful gain** over orig (0.4986); checklist 13–14/17; amounts 0/12.
- `upscale2x_gray`: CER 0.2959 (not better than upscale2x alone), checklist 12/17, not-in-GT 5.
- **Deskew, perspective, denoise, rotation, text-region cropping were not evaluated** on the
  synthetic image (it is already axis-aligned, clean, white background, so those transforms would
  be no-ops). They must be evaluated on real camera photos before being claimed.

> The v1 MODELS.md note "cropping amounts / 3× upscale / digit whitelist did not fix amounts" is
> consistent with our 2× upscale result: better text, still 0/12 amounts.

---

## 6. Handwriting errors (real data)

- **mr3z4** (4 real Persian handwritten pages): Tesseract best `fas` pooled CER **0.7241**, mean
  WER **0.9978**; RapidOCR arabic+RTF **0.7913** / WER 0.9308. Confidence means were 35–65, and
  the output is dominated by broken words and missing digits. Per-page CER 0.68–0.80 (Tess) and
  0.60–0.96 (Rapid).
- **khatt** (4 real Arabic handwritten lines): RapidOCR CER **0.6612**, WER 0.9458.
- **GNHK** (real English handwriting): Tesseract eng page CER **0.6524**, mean WER 1.0636;
  word crops (48) pooled CER **0.6460** with only **4/48 exact**. Word confidence 26.6; many
  crops produce empty or one-letter output.
- These are **not invoice** samples, so there are no amounts/codes to assess; they show that
  handwriting recognition itself is far from usable. Handwriting flows must default to manual
  entry (OCR as a hint) until a proper HWR benchmark passes.

---

## 7. Root causes (why this happens)

1. **Persian digit glyph similarity** (`۲/۳`, `۰/۵`, `۴/۶` etc.) in Tesseract's LSTM — the model
   was trained on printed Persian text where digits are often isolated; in a dense table with
   RTL context and thousands separators the digit cells become ambiguous. v1 isolated-digit tests
   reproduced `۲→۳` and inserted digits.
2. **Bidi / visual order for digit groups.** Persian digits are written LTR inside an RTL line.
   Tesseract's text order is inconsistent around `٬` and hyphenated numbers, and the Arabic
   recogniser returns lines in visual order. RapidOCR's raw output reverses every RTL line
   (CER 0.71); a visual→logical fix (`visual_to_logical`) recovers text (0.39) but still loses
   leading zeros/trailing zeros because the digits are already mis-segmented by the recogniser.
3. **Column segmentation in dense tables.** Amount cells in adjacent columns are close; without
   geometry-informed cropping the recogniser mixes digits between columns or drops them. The v1
   docs already observed adjacent amounts concatenated in ASCII mode; hOCR/box geometry is
   needed to split by column.
4. **Model/language coverage.** PaddleOCR's Arabic rec is trained on Arabic, not Persian; no
   official Persian-specific PaddleOCR model was found. EasyOCR `fa` uses its Arabic `g1` model.
   Tesseract `fas` is the only Persian-specific model evaluated.
5. **Session/scale effects.** `tessdata_fast` vs `best`, PSM 3/4/6 and preprocessing change CER
   substantially (0.23–0.84) without changing the core numeric failure. Code errors vary run to
   run (fast got 4/4 codes, best got 1/4) — do not rely on a single run.

---

## 8. What this means for the product (no invented numbers)

- Present the **original image region**, OCR text, and per-field confidence side by side; numeric
  fields are **`needs_review` by default**. Never pre-fill a price from OCR (or from an LLM) as
  `user_confirmed`.
- A price/code may be accepted only if it is grounded in the image/OCR evidence **and** confirmed
  by a human; otherwise keep `null` and ask for manual entry. Similarity to a catalog item is a
  suggestion, not a price source.
- `OcrQuality` (heuristic score in `ocr_service.dart`) is **not** a calibrated probability; in
  this benchmark a run with good text (CER 0.23, 14/17) still had 0/12 amounts. Add a dedicated
  **numeric-field confidence / needs-review gate** rather than trusting overall OCR confidence.
- Log the failure type (missing / truncated / digit-substituted / reordered) with the correction
  for LAB-1/LAB-2 so the same errors can be measured as models change.

---

## 9. Files / reproducibility

- Metrics: `scripts/ocr-lab/metrics.py` (`--selftest` passes).
- Error classification: `scripts/ocr-lab/error_analysis.py` → `docs/ocr/evidence/ocr-error-analysis.json`.
- Raw outputs: `_work/ocr-lab/out/tess/*.txt|.meta.json`, `_work/ocr-lab/out/rapid/`,
  `_work/ocr-lab/out/easyocr/`, `_work/ocr-lab/out/handwriting/`.
- Benchmark doc: [`OCR_ENGINE_BENCHMARK.md`](OCR_ENGINE_BENCHMARK.md).
- Architecture: [`HYBRID_OCR_ARCHITECTURE.md`](HYBRID_OCR_ARCHITECTURE.md).

**Unresolved / blocked:** real Persian invoice with prices (no GT yet); real handwritten Persian
*invoices* (mr3z4 is generic handwriting, non-commercial); full-dataset (95 real) evaluation;
Android device run; Ketab OCR / Unlimited OCR / VLM / TrOCR measurements. See benchmark §7.
