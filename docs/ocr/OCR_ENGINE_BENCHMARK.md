# OCR Engine Benchmark — measured on this Windows CPU box

Requirement IDs: **OCR-1, HW-2, HW-3, DONE-OCR-1**. Date: **2026-12-24** (Asia/Tehran).
Machine: AMD Ryzen 5 PRO 2400G (4C/8T), ~15 GB RAM, **Windows 10 Pro**, **no GPU used**,
Node v22.11.0, Python 3.12.14. No paid API, no secret, no customer data.

> **How to read this document.** Numbers marked *measured* were actually produced by running the
> code in `scripts/ocr-lab/` on the images listed in §2, scored by
> `scripts/ocr-lab/metrics.py`. Everything else is labelled **NOT RUN** with the reason. No number
> is copied from a vendor benchmark or inferred. Machine-readable evidence:
> [`evidence/benchmark-summary.json`](evidence/benchmark-summary.json) (37 measured runs),
> [`evidence/ocr-error-analysis.json`](evidence/ocr-error-analysis.json),
> [`evidence/opencode-go-research.json`](evidence/opencode-go-research.json).
> Raw outputs/metas: `_work/ocr-lab/out/`. Reproduction commands: §8.

---

## 1. Headline results (measured)

1. **Persian-digit amounts: 0/12 exact for every engine and every setting tested** — Tesseract
   (best & fast, psm 3/4/6, 6 preprocess variants), RapidOCR with the Arabic model (+RTL fix),
   EasyOCR `fa`. The same invoice with **ASCII digits** gives **12/12 amounts** with Tesseract
   `fas+eng` (psm 4 and psm 3), RapidOCR Arabic (+RTL fix) and Tesseract `eng`. The failure is in
   **Persian digit glyph recognition / RTL digit-group ordering**, not the layout.
2. **Best printed-Persian text result:** Tesseract `tessdata_best fas`, **PSM 4** — CER **0.2274**,
   WER 0.3922, 13/17 field checks, 3 numeric tokens not in GT, 5.9 s, 164 MB. With the app-style
   grayscale/contrast image: CER 0.2288, WER 0.3922, **14/17**, 4.9 s, 151 MB. All 12 amounts are
   still missing; the three non-GT numeric tokens are **misreads of real codes**
   (`0331` for `0231`, `4113345678` for `4112345678`, `03188776655` for `02188776655`).
3. **`fas+eng` is not automatically better.** On the Persian-digit invoice it hurts
   (psm 4 app_gray: CER 0.2890, 6/17 vs 0.2288, 14/17 for `fas` only; psm 3: CER 0.6219 vs
   0.4986). On the ASCII-digit invoice, `fas+eng` is required to get both text and amounts
   (12/12). `fas` only gets 16/17 text but **0/12 amounts**; `eng` only gets 12/12 amounts but
   **4/17** Persian text. **Rule: `fas+eng` only when Latin text/digits are actually present.**
4. **No tested engine is usable for Persian handwriting.** On 4 real handwritten Persian pages
   (mr3z4, test split): Tesseract fas psm3 **CER 0.7241** (WER 1.00); RapidOCR Arabic + RTL fix
   **CER 0.7913**. On Arabic handwritten lines (khatt): RapidOCR **CER 0.6612**. On English GNHK
   handwriting pages Tesseract eng: **CER 0.6524**. This is a manual-entry / human-verification
   scenario, not an auto-extraction scenario.
5. **EasyOCR is not a candidate**: CER 0.6342, 4/17, **103 s** inference, **788 MB** RSS on the
   single synthetic invoice. RapidOCR-Arabic is fast enough on the desktop but gives no amount
   benefit over Tesseract and needs an RTL post-fix (raw CER 0.7123 → 0.3877 after fix).
6. **Hallucination proxy:** numeric tokens (≥4 digits) not present in GT are **0 "unexplained"**
   for the best Tesseract runs and EasyOCR; 5 for RapidOCR's RTL-fixed output (digit-reordered
   fragments of real amounts). No engine produced a *plausible unrelated price*; they produced
   missing, truncated, or digit-substituted values — which are still unsafe for money. Details in
   [`OCR_ERROR_ANALYSIS.md`](OCR_ERROR_ANALYSIS.md).

---

## 2. Datasets (synthetic kept separate from real)

| ID | Data | n | GT | Licence / source |
|---|---|---|---|---|
| `synthetic-fa` | v1 synthetic Persian invoice, **1500×1800** PNG, Tahoma RTL, Persian digits with `٬` separators, 4 priced rows + totals | 1 image | From the HTML source: **17 field checks**, **12 amounts** (2,650,000 … 28,600,000), 4 codes, 4 units, 4 item lines. Invoice number checked in the visual order `0231-1405` (same as v1 evaluator) | Project-generated (`scripts/models/ocr-sanity/synthetic-invoice.html`); not real data |
| `synthetic-latin` | Same invoice with **ASCII digits + `,`** | 1 image | Same 17/12 checks | Project-generated control |
| `gnhk-pages` | **Real** GNHK English handwritten camera-photo pages — 6 pages | 6 | Page-level text from GNHK `H` word annotations (line_idx/x order) | CC-BY-4.0, `GoodNotes/GNHK-dataset`, HF mirror `radhakrishnadeshpande/gnhk-pagelevel` |
| `gnhk-words` | 48 annotated GNHK **word crops** (6 px padding) from those 6 pages | 48 | Per-word GT | Same (CC-BY-4.0) |
| `mr3z4` | **Real** Persian handwritten notebook pages, test split, ids `page_0451, 0810, 0859, 1038` (resized long side ≤2200) | 4 pages | `gt_text` from `_work/ocr-data/manifest_real.json` | CC-BY-NC-SA-4.0 → **research only, not for commercial use** |
| `khatt` | **Real** Arabic handwritten paragraph lines, test split, 4 lines | 4 | `gt_text` from manifest | Khatt (see manifest; research evaluation) |

The `ocr-data` agent's full manifest at run time declared 135 real handwritten + 12 printed-aux
samples (GNHK 40, mr3z4 35, IAM 25, khatt 15, hoda 20, CORD 12). This benchmark used a time-boxed
subset (above); it is **not** the full 100-image dataset evaluation, and results on 4 mr3z4 pages
are indicative, not a final verdict. `synthetic` is never mixed with `real` in the tables.
All images copied into `_work/ocr-lab/images|datasets/`; original `_work/ocr-data/**` untouched.

### 2.1 Metric definitions (implemented in `scripts/ocr-lab/metrics.py`, self-tested)

- **CER** = Levenshtein(chars) / reference chars after normalisation: Persian/Arabic digits → ASCII;
  Arabic letter variants `ي ى ئ → ی`, `ك → ک`, `ة → ه`, `أ إ آ → ا`; ZWNJ/bidi controls/diacritics/
  tatweel removed; `٬ ،` separators → `,`; whitespace collapsed; lower-cased.
- **WER** = Levenshtein(tokens) / reference tokens, tokens = `[a-z0-9\u0600-\u06ff]+`.
- **amounts_exact** = a GT amount appears as a *complete* numeric token (thousands separators
  ignored). Adjacent amount columns such as `2,650,00010,600,000` are split with a grouping regex.
  `amounts_exact_recall` is this count / 12. (`amounts_substring` is the v1 substring variant;
  identical in practice.)
- **codes** = exact substring hits for invoice no, economic code, phone, date (after compact
  normalisation). **units** = `عدد` count must equal 4. **line order** = first-occurrence order of
  the 4 item anchors (زانویی → سه راهی → سردنده → تبدیل).
- **checklist** = the same 17 field/substring checks as v1 `evaluate-invoice.mjs`.
- **hallucinated_numeric_tokens** = OCR numeric tokens with ≥4 digits that are **not** in the GT
  allowed numeric set. This is a strict proxy: it includes digit substitutions on real codes and
  truncated amount fragments. The error-analysis script classifies them; see
  [`OCR_ERROR_ANALYSIS.md`](OCR_ERROR_ANALYSIS.md).

Note: a missing amount column lowers CER and amounts alike; a run can have low CER but 0/12
amounts because numbers are absent/garbled. Always read amounts + checklist together.

---

## 3. Measured results — printed synthetic invoice

### 3.1 Tesseract (tesseract.js 6.0.1, Tesseract WASM, OEM 1 LSTM)

Models (`_work/ocr-lab/models/`): `tessdata_best` `fas.traineddata` 3,325,955 B
SHA-256 `99e42096…44df`, `eng.traineddata` 15,400,601 B SHA-256 `8280aed0…66ba`;
`tessdata_fast` `fas` 431,500 B, `eng` 4,113,088 B. `tesseract.js-core` 6.1.2. All runs set
`preserve_interword_spaces=1`, `user_defined_dpi=300`, model dir pinned, `cacheMethod=none`.
Full 25-run grid: `evidence/benchmark-summary.json`; raw texts/meta: `_work/ocr-lab/out/tess/`.

| tag | lang | model | PSM | preprocess | CER | WER | amounts | checklist | not-in-GT num | ms | RSS MB |
|---|---|---|---|---|---|---|---|---|---|---|---|
| **fa-best-fas-psm4** | fas | best | 4 | orig | **0.2274** | 0.3922 | 0/12 | 13/17 | 3 | 5,932 | 163.8 |
| **fa-best-fas-psm4-app_gray** | fas | best | 4 | app_gray | 0.2288 | **0.3922** | 0/12 | **14/17** | 3 | 4,886 | 150.9 |
| fa-best-fas-psm3 | fas | best | 3 | orig | 0.4986 | 0.7516 | 0/12 | 13/17 | 3 | 4,542 | 157.7 |
| fa-best-fas-psm3-app_gray | fas | best | 3 | app_gray | 0.4658 | 0.6667 | 0/12 | 14/17 | 3 | 8,261 | 143.9 |
| fa-best-fas-psm3-upscale2x | fas | best | 3 | upscale 2× | 0.2932 | 0.4575 | 0/12 | 13/17 | 3 | 9,943 | 235.3 |
| fa-best-fas-psm4-upscale2x | fas | best | 4 | upscale 2× | 0.2822 | 0.4379 | 0/12 | 13/17 | 3 | 6,803 | 246.2 |
| fa-best-fas-psm6-app_gray | fas | best | 6 | app_gray | 0.4000 | 0.6078 | 0/12 | 10/17 | 3 | 3,325 | 112.2 |
| fa-fast-fas-psm3 | fas | fast | 3 | orig | 0.5110 | 0.7320 | 0/12 | 14/17 | 5 | 2,873 | 156.7 |
| fa-best-fas_eng-psm3 | fas+eng | best | 3 | orig | 0.6219 | 0.8105 | 0/12 | 8/17 | 4 | 13,347 | 202.9 |
| fa-best-fas_eng-psm4-app_gray | fas+eng | best | 4 | app_gray | 0.2890 | 0.4706 | 0/12 | 6/17 | 5 | 14,883 | 203.3 |
| fa-best-eng-psm3 | eng | best | 3 | orig | 0.8425 | 0.9673 | 0/12 | 0/17 | 5 | 12,158 | 178.6 |

**Closest emulation of the current app path** (app preprocessing = grayscale + contrast 1.18 +
brightness 2.5% in Dart, approximated in Pillow; PSM 4 default; `fas+eng` whenever both models are
installed, else `fas`): as shipped, a phone with both models installed runs
`fas+eng` → **CER 0.2890, amounts 0/12, checklist 6/17**; with `fas` only →
**CER 0.2288, 0/12, 14/17**. This is a real finding: automatically combining `fas+eng` is
counter-productive for Persian-digit invoices. (Pillow approximation is not bit-identical to
Dart `image`; the phone itself was not benchmarked — see limitations.)

### 3.2 Preprocessing A/B (Tesseract best, fas, PSM 3, same invoice)

| variant | CER | WER | checklist | amounts | not-in-GT | ms | RSS MB |
|---|---|---|---|---|---|---|---|
| orig | 0.4986 | 0.7516 | 13/17 | 0/12 | 3 | 4,542 | 157.7 |
| app_gray (grayscale, contrast 1.18, brightness 1.025) | **0.4658** | 0.6667 | 14/17 | 0/12 | 3 | 8,261 | 143.9 |
| upscale2x (LANCZOS) | **0.2932** | 0.4575 | 13/17 | 0/12 | 3 | 9,943 | 235.3 |
| upscale2x_gray | 0.2959 | 0.4641 | 12/17 | 0/12 | 5 | 13,097 | 149.5 |
| otsu | 0.4767 | 0.6732 | 14/17 | 0/12 | 3 | 4,896 | 148.3 |
| autocontrast + unsharp | 0.4685 | 0.6797 | 13/17 | 0/12 | 3 | 5,211 | 142.4 |
| app_gray + otsu | 0.4767 | 0.6732 | 14/17 | 0/12 | 3 | 5,171 | 134.3 |

Only claim what is measured: **2× upscaling gave the largest CER improvement** (0.4986 → 0.2932)
at the cost of ~2× time and +~80 MB; **app-style grayscale slightly improved text/checklist**
(13→14/17) with no amount benefit; **Otsu and autocontrast+sharpen gave no meaningful gain**.
No preprocessing recovered a single amount. `upscale2x` was not tested on other invoice layouts,
so it is a candidate to validate, not a default.

### 3.3 Engine comparison on the same invoice (measured)

| Engine / config | language | CER | WER | amounts | checklist | not-in-GT | infer ms | RSS MB |
|---|---|---|---|---|---|---|---|---|
| Tesseract best `fas` psm4 + app_gray (best overall text) | fa | **0.2288** | **0.3922** | 0/12 | 14/17 | 3 | 4,886 | 151 |
| Tesseract best `fas` psm4 orig | fa | 0.2274 | 0.3922 | 0/12 | 13/17 | 3 | 5,932 | 164 |
| RapidOCR + arabic_PP-OCRv5_mobile_rec **+ RTL fix** | ar model | 0.3877 | 0.5229 | 0/12 | 13/17 | 6 | 15,539 (+772 init) | 96.7 |
| RapidOCR arabic, raw output (no RTL fix) | ar model | 0.7123 | 0.8824 | 0/12 | 2/17 | 7 | 15,648 | 97 |
| RapidOCR bundled PP-OCRv4 (ch+en) | ch/en | 0.8658 | 0.9739 | 0/12 | 0/17 | 0 | 20,461 | 97.9 |
| EasyOCR `fa` (uses `arabic_g1` / `arabic.pth`) | ar model | 0.6342 | 0.7908 | 0/12 | 4/17 | 5 | **103,450** (init 5,756) | **788** |
| Tesseract best `fas+eng` psm3 orig | fa+en | 0.6219 | 0.8105 | 0/12 | 8/17 | 4 | 13,347 | 203 |

- **RapidOCR:** the default ch/en model is useless on Persian. Swapping only the recogniser for
  PaddleOCR's **Arabic** PP-OCRv5 mobile ONNX (same detector) and applying a **visual→logical RTL
  fix** brings text to CER 0.3877 / 13/17 — competitive with Tesseract but slower (15.5 s vs 4.9 s
  on this box), with lower RAM (97 MB). Without the RTL fix, every RTL line is reversed → CER 0.71.
  It is an *Arabic-script proxy*: no official Persian-specific PaddleOCR model was found; the dict
  does include Persian letters (747 chars) and Persian digits, but there is no Persian training
  claim. **Amounts 0/12**; output amounts are truncated/reordered (`2,650,00`, `3,900,0`, …).
- **EasyOCR 1.7.2:** `lang='fa'` maps to its `arabic_g1` model, not a dedicated Persian model.
  Heavy (PyTorch CPU, 788 MB RSS) and slow (103 s for one 1500×1800 invoice); accuracy far below
  Tesseract. Not suitable for mobile or server use here.

### 3.4 ASCII-digit control (measured) — isolates the digit-glyph problem

| run | language | CER | WER | amounts | checklist | not-in-GT | ms |
|---|---|---|---|---|---|---|---|
| Tesseract best `fas+eng` **psm4** | fa+en | **0.1575** | **0.2614** | **12/12** | 10/17 | 1 | 13,978 |
| Tesseract best `fas+eng` psm3 | fa+en | 0.5055 | 0.6863 | **12/12** | 12/17 | 0 | 13,599 |
| RapidOCR arabic + RTL fix | ar model | 0.4315 | 0.5621 | **12/12** | 13/17 | 0 | 14,959 |
| Tesseract best `eng` psm3 | en | 0.7493 | 0.8758 | **12/12** | 4/17 | 2 | 16,838 |
| Tesseract **fast** `fas+eng` psm3 | fa+en | 0.4986 | 0.6667 | **12/12** | 13/17 | 0 | 7,022 |
| Tesseract best `fas` only psm3 | fa | 0.4507 | 0.6405 | **0/12** | **16/17** | 6 | 7,397 |
| Tesseract fast `fas` only psm3 | fa | 0.4589 | 0.6471 | 1/12 | 15/17 | 2 | 2,960 |

This is the strongest evidence that the layout is fine and **digits are the blocker**: the same
engine, the same words, same table, ASCII digits → 12/12; Persian digits → 0/12. It also shows
`fas`-only and `eng`-only are complementary on mixed-script invoices, while `fas+eng` on the
Persian-digit invoice is worse for text. The control does **not** mean "ask users for Latin
digits"; real Iranian invoices use Persian digits.

---

## 4. Measured results — real handwriting

| Dataset | Engine | n | CER (pooled) | WER | exact words | ms / item | RSS MB |
|---|---|---|---|---|---|---|---|
| **mr3z4** real handwritten Persian pages | Tesseract best `fas`, PSM 3 | 4 pages | **0.7241** | 0.9978 | — | 4,787 / page | 141.8 |
| **mr3z4** real handwritten Persian pages | RapidOCR arabic + RTL fix | 4 pages | **0.7913** | 0.9308 | — | 6,152 / page | 103.0 |
| **khatt** real handwritten Arabic lines | RapidOCR arabic + RTL fix | 4 lines | **0.6612** | 0.9458 | — | 3,682 / line | 103.0 |
| **GNHK** real handwritten English pages | Tesseract best `eng`, PSM 3 | 6 pages | **0.6524** | 1.0636 | — | 3,579 / page | 159.9 |
| **GNHK** same pages, PSM 6 | Tesseract best `eng` | 6 pages | 0.6813 | 1.0913 | — | 4,958 / page | 159.9 |
| **GNHK** annotated word crops | Tesseract best `eng`, PSM 7 | 48 words | **0.6460** | — | **4/48 = 8.33 %** | 139 / word | 152.5 |
| GNHK word crops | TrOCR-small-handwritten | 48 | **NOT RUN** | — | — | — | — |

Per-page CER for mr3z4 (Tesseract): 0.7265, 0.7952, 0.7316, 0.6805; RapidOCR: 0.6547, 0.9639,
0.9000, 0.6039. GNHK page confidences were low (mean 43; word mean 26.6). Raw text: e.g. Tesseract
reads `mr3z4` pages as mostly broken words; GNHK word crops are frequently empty or one-word
garbage. **Verdict: none of the tested engines is adequate for handwritten Persian/Arabic, and
Tesseract English HTR is only marginally useful for notes. Handwriting must go to manual entry
with OCR as an assistive hint, never automatic pricing.**

**TrOCR / HF handwriting models — NOT RUN.** `microsoft/trocr-small-handwritten` (MIT, 246 MB
weights, English) was prepared for the 48 GNHK word crops. `transformers` 5.27.1 failed on its
SentencePiece tokenizer (tiktoken conversion); we downgraded to 4.46.3 + `sentencepiece` and
`use_fast=False`, which fixed loading. The HF weight download then reached only **10.2 MB of
245.9 MB in 500 s (~20 KB/s)** and was stopped. No inference was run; no accuracy number is
claimed. Arabic/Persian TrOCR variants (e.g. `RayR1/trocr-base-arabic-handwritten`) were not
run — no Persian handwritten GT images were staged until late and no weights downloaded.

---

## 5. Engine survey matrix (≥8; measured vs NOT RUN)

Legend: ✅ measured here · ◐ partially measured (component/proxy) · ❌ not run (reason).
All sizes are exact where stated; vendor claims are marked.

| # | Engine / version | Licence | Language | Weights / size | Hardware | Measured accuracy | Handwriting | Table | Offline / Android / backend | Status |
|---|---|---|---|---|---|---|---|---|---|---|
| 1 | **Tesseract.js 6.0.1** + `tessdata_best`/`fast` (Tesseract 5 engine, WASM, OEM 1) | Apache-2.0 | fas, eng (fas+eng) | fas best 3.33 MB, eng best 15.4 MB; fast 0.43 / 4.11 MB | CPU; ~150–246 MB RSS | Synthetic fa: CER 0.228–0.843, amounts 0/12; latin: 12/12; GNHK en HWR CER 0.65; mr3z4 fa HWR CER 0.72 | tested — weak | no table model (text only) | offline ✅; Android ✅ via native `tesseract4android` (same weights; not device-tested here); backend ✅ | ✅ measured |
| 2 | **RapidOCR 1.4.4** + PaddleOCR **arabic_PP-OCRv5_mobile_rec** ONNX (ONNXRuntime 1.32.0, OpenCV 5.1.0) | Apache-2.0 (RapidOCR, PaddleOCR, model) | ar (Arabic script, dict 747 incl. fa letters/digits) | rec ONNX 7,998,947 B SHA-256 `799113eb…59110`; + ch det/cls | CPU 96–103 MB RSS | fa synthetic (RTL-fixed): CER 0.3877, 0/12; latin 12/12; mr3z4 HWR 0.7913; khatt HWR 0.6612 | tested — weak | no table structure | offline ✅; Android: ONNX feasible, not tested; backend ✅ | ✅ measured |
| 3 | **EasyOCR 1.7.2** (PyTorch 2.16 CPU) — `fa` uses `arabic_g1` | Apache-2.0 | ar/fa (`arabic.pth` 215.4 MB) + craft det 83.2 MB | `arabic.pth` SHA-256 `2a9afd42…b1a8` | CPU; **788 MB RSS**, 103 s | synthetic fa CER 0.6342, 0/12, 4/17 | not run | no | offline ✅; Android ❌ (PyTorch heavy); backend possible but slow | ✅ measured |
| 4 | **TrOCR `microsoft/trocr-small-handwritten`** (transformers 4.46.3, CPU) | MIT | en (handwritten) | 245.9 MB `pytorch_model.bin` | CPU; GPU optional | **NOT RUN** | intended HWR word-level | no | offline after download; Android via ONNX possible | ❌ download stalled (10.2/245.9 MB in 500 s) |
| 5 | **PaddleOCR full pipeline** (PP-OCRv5/PP-Structure) | Apache-2.0 | multilingual incl. Arabic | Paddle models; PP-Structure for tables | CPU/GPU | ◐ only its Arabic rec used via RapidOCR (#2); full pipeline not installed/run | not tested | PP-Structure exists, not run | backend ✅; Android via Paddle-Lite (not tested) | ◐ component measured |
| 6 | **Ketab OCR** (`ketab-ocr`, iw4p; v1.4–1.7 releases seen, reader v10) | Apache-2.0 (GH/HF) | **fa printed** book lines | pip/HF ONNX/CoreML; size not downloaded | CPU (ONNX) — not verified | **NOT RUN**; vendor claim: v8 reader "83 % of number lines exact" (v7: 70 %) | printed only; not for handwriting | yes (tables as real tables per v1.6 notes) | offline ✅; Android ❓; backend candidate | ❌ not run (time); **top next candidate for printed Persian / numbers** |
| 7 | **FarsiOCR** (stafazzoli/FarsiOCR) | MIT | fa (Tesseract 5.1 wrapper) | repo, not downloaded | CPU | **NOT RUN** | no | no | offline; desktop app/CLI | ❌ not run; not a commercial API. (FastOCR, a separate SaaS at api.fastocr.org, claims 20 free pages/month — **not verified**, not evaluated) |
| 8 | **Unlimited OCR / Unlimited OCR 2** (Baidu ERNIE, 3B VLM; arXiv 2606.23050 / 2610.39308) | **MIT** (GH/HF) | multilingual (no Persian-specific claim seen) | 3B-class VLM; HF `baidu/Unlimited-OCR`, `-2` | reference: **NVIDIA A800-80GB**; Transformers or SGLang; hosted on Baidu AI Cloud TextMind | **NOT RUN** | long-horizon document parsing; not handwriting-specific | strong on long docs per paper (not verified by us) | offline on GPU; Android ❌; backend on GPU only | ❌ not run: needs ~80 GB GPU class; no paid API used. **Not assumed best.** |
| 9 | **OpenEmbed** (UCSC-VLAA, 0.8B–9B multimodal embeddings) | open weights (repo licence to verify) | multilingual embedding | 0.8B–9B | GPU; demo ~10 GB for T4 fp32 | **NOT RUN** | n/a | n/a | **not an OCR engine** — retrieval/embedding for OCR-2 semantic search | ❌ not run; requires GPU |
| 10 | **OpenCode Go** (paid coding subscription; API `/inference/go`) | commercial, $10/mo Go | text/vision coding models | hosted | cloud | **NOT RUN** | n/a | n/a | cloud API, needs key; **not an OCR product** | ❌ research only — see [`OPENCODE_GO_INTEGRATION.md`](OPENCODE_GO_INTEGRATION.md) |
| 11 | **Gemma 4 E2B** local VLM (existing app option, `litertlm_dart`) | Apache-2.0 (metadata) | fa/en multimodal | 2.48 GB `.litertlm` | Android 11+/arm64, several GB RAM | **NOT RUN** | intended via vision | n/a | offline on device ✅; previously unverified | ❌ not run (download too slow per v1 docs) |
| 12 | **Hugging Face Arabic/Persian HTR** (e.g. `RayR1/trocr-base-arabic-handwritten`; Hoda/mr3z4 models) | varies (check each) | ar/fa | not downloaded | GPU/CPU | **NOT RUN** | intended | no | — | ❌ not run: no Persian HWR GT images staged in time; weights not downloaded |

Additional context: `hoda` (20 Persian isolated digits) and `cord` (12 printed receipts) exist in
the ocr-data manifest but were not benchmarked here (a full-manifest run is the next step).
`OpenEmbed` is not an OCR engine; the directive's OCR-2 (exact → fuzzy → semantic search with
reasons) should use a retrieval model **after** OCR, not as OCR. Semantic similarity must never
be treated as identical technical specification.

---

## 6. Recommendations

1. **Keep Tesseract `fas` (tessdata_best) as the on-device OCR baseline.** For the current app:
   do **not** auto-select `fas+eng` for Persian documents; only add `eng` when Latin text/digits
   are detected, or run `fas` and `fas+eng` and choose by quality. Use PSM 4 (measured best for
   this layout) and consider a cautious 2× upscale for small/medium screenshots (measured CER
   improvement; more CPU/RAM). `tessdata_fast` is ~2× faster with similar CER on this invoice
   (0.511 vs 0.499 psm3) but lower checklist; it is not an accuracy upgrade.
2. **Never auto-accept Persian-digit amounts from Tesseract.** 0/12 on clean synthetic input,
   0/12 on real handwriting. Show the amount region image, force human confirmation, and treat
   any OCR numeric field as `needs_review`. A digit-specific checker/crop or a strong VLM would
   have to be measured before enabling anything else.
3. **RapidOCR-Arabic + RTL fix is a viable second opinion for text, not for money.** It is
   slower on CPU and has no Persian-specific training claim; do not deploy it on phones. If used
   server-side for cross-checking text (CER 0.3877), keep it out of the amount path.
4. **Do not use EasyOCR** (accuracy/latency/RAM). **Do not advertise any engine as handwriting-
   capable** until a real Persian HWR benchmark passes; current best is CER 0.72 on mr3z4 pages.
5. **Next experiments (in order):** (a) evaluate **Ketab OCR** on Persian printed invoices/price
   lists — it is Apache-2.0 and designed for printed Persian lines, with vendor-claimed number
   accuracy; (b) run Tesseract/RapidOCR on the full ocr-data test split (95 real samples) and
   add hoda digit crops; (c) test a GPU-hosted **Unlimited OCR 2** or an open VLM (Qwen-VL/GLM-V)
   on a small real invoice set only with owner approval; (d) build the missing **real Persian
   invoice with prices** dataset (current real samples are handwriting/digits, not invoices);
   (e) on-device (Android) verification of the Tesseract path, including PSM 4 + `fas` only.
6. **AI layer:** use an LLM only for text cleanup/structure/catalog suggestions with
   grounding + human verification; never let it invent a price or code. Provider design:
   [`OPENCODE_GO_INTEGRATION.md`](OPENCODE_GO_INTEGRATION.md).

---

## 7. Blockers / limitations (honest)

- **No real Persian invoice with prices** in the benchmark yet. Synthetic clean invoice is the
  only price-accuracy measurement. Real OCR-1 needs photographed/real invoices with GT; the
  ocr-data agent's 135 real samples are handwriting/printed-aux (GNHK, mr3z4, IAM, khatt, hoda,
  CORD), not Iranian price invoices.
- **No Persian handwriting GT run** for `mr3z4` beyond 4 test pages; the dataset is
  **CC-BY-NC-SA-4.0 (non-commercial)** — it cannot be used to train a commercial model or ship in
  the product without separate licensing. Results are research evidence only.
- **TrOCR not run** (weight download ~20 KB/s; 10.2/245.9 MB in 500 s) → no HF HWR number.
- **Tesseract was run via tesseract.js (WASM), not on Android** (`flutter_tesseract_ocr` /
  `tesseract4android`). Same `traineddata`, but timing/quality can differ; no phone measurement.
- **No full PaddleOCR / PP-Structure install**, no Ketab OCR, no Unlimited OCR, no OpenEmbed, no
  FarsiOCR, no paid API. Their rows are research-only.
- **Latency is indicative**: other jobs ran concurrently on the same 4-core CPU for part of the
  time; RSS is process peak (Node/Python), not a device memory measurement.
- Web search tool was unavailable (HTTP 402); vendor facts came from fetched docs/search
  HTML and GitHub/HF metadata on 2026-12-24. Vendor claims (Ketab OCR 83 %, Unlimited OCR paper
  results, FastOCR pricing) are **not** verified by our measurements.
- 4 mr3z4 pages / 4 khatt lines are a small sample; per-page CER ranges are wide (0.60–0.96).

---

## 8. Reproduce

```powershell
$py = 'C:\important_mohsen\_work\ocr-lab\venv\Scripts\python.exe'
$node = 'C:\dev\tools\node\node-v22.11.0-win-x64\node.exe'   # used by the runners
cd C:\important_mohsen\ettehad-proforma

& $py scripts/ocr-lab/metrics.py --selftest
& $py scripts/ocr-lab/preprocess.py --image _work/ocr-lab/images/synthetic-invoice.png --out-dir _work/ocr-lab/images/variants
& $py scripts/ocr-lab/bench_tesseract.py            # 25 runs, writes _work/ocr-lab/out/bench_tesseract.json
& $py scripts/ocr-lab/run_rapidocr.py --image _work/ocr-lab/images/synthetic-invoice.png --rec arabic --rtl-fix --tag rapid-arabic-rtl-fa --gt scripts/ocr-lab/gt/synthetic-invoice.gt.json
& $py scripts/ocr-lab/run_easyocr.py  --image _work/ocr-lab/images/synthetic-invoice.png --langs fa --tag easyocr-fa --gt scripts/ocr-lab/gt/synthetic-invoice.gt.json
& $py scripts/ocr-lab/prepare_gnhk.py
& $py scripts/ocr-lab/bench_handwriting_tess.py --reuse   # GNHK pages + words
& $py scripts/ocr-lab/bench_real_ocrdata.py                # 4 mr3z4 pages + 4 khatt lines
& $py scripts/ocr-lab/error_analysis.py
& $py scripts/ocr-lab/build_evidence.py
```

Requirements are recorded in `_work/ocr-lab/`: venv (Python 3.12.14) with `pillow`, `numpy`,
`opencv-python-headless 5.1.0.95`, `rapidocr_onnxruntime 1.4.4`, `onnxruntime 1.32.0`,
`psutil`, `easyocr 1.7.2`, `torch 2.16.0+cpu`, `transformers 4.46.3`; `tesseract.js 6.0.1` in
`_work/ocr-lab/node_modules` (from the v1 `_work/ocr-test`). No product code and no
`docs/ocr/{HANDWRITTEN_DATASET_CATALOG,GROUND_TRUTH}.md` file was touched.

### Relevant sources (fetched 2026-12-24)

- Tesseract tessdata_best/fast: <https://github.com/tesseract-ocr/tessdata_best> (Apache-2.0).
- PaddleOCR Arabic rec model: <https://huggingface.co/PaddlePaddle/arabic_PP-OCRv5_mobile_rec_onnx>
  (Apache-2.0); RapidOCR: <https://github.com/SWHL/RapidOCR>.
- EasyOCR: <https://github.com/JaidedAI/EasyOCR> (Apache-2.0); models from its GitHub releases.
- GNHK: <https://www.goodnotes.com/gnhk>, <https://github.com/GoodNotes/GNHK-dataset> (CC-BY-4.0);
  page-level mirror <https://huggingface.co/datasets/radhakrishnadeshpande/gnhk-pagelevel>.
- MR3z4 Persian handwriting: <https://huggingface.co/datasets/MR3z4/persian-handwriting-ocr>
  (CC-BY-NC-SA-4.0, research only).
- Ketab OCR: <https://github.com/iw4p/ketab-ocr> (Apache-2.0), PyPI `ketab-ocr`.
- FarsiOCR: <https://github.com/stafazzoli/FarsiOCR> (MIT).
- Unlimited OCR: <https://github.com/baidu/Unlimited-OCR> (MIT), <https://huggingface.co/baidu/Unlimited-OCR>,
  <https://arxiv.org/abs/2606.23050>; Unlimited OCR 2: arXiv 2610.39308; Baidu Cloud TextMind.
- OpenEmbed: <https://github.com/UCSC-VLAA/OpenEmbed> (not OCR; embedding/retrieval).
- TrOCR: <https://huggingface.co/microsoft/trocr-small-handwritten> (MIT).
- OpenCode Go: <https://opencode.ai/docs/console/go> (see `OPENCODE_GO_INTEGRATION.md`).
