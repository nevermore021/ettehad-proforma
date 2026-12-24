# OCR sanity kit (tesseract.js WASM)

Reproducible OCR quality check for the downloaded Tesseract models. **Nothing here runs at app
runtime and nothing is added to the app's dependencies.** Test artifacts live outside the repo
(`C:\important_mohsen\_work\ocr-test\` by default).

> Results and conclusions are written up in [`docs/MODELS.md`](../../../docs/MODELS.md#3-ocr-sanity-check--what-was-actually-measured).
> Headline: Persian text is decent, but **Persian-digit amounts were 0/12 on the synthetic invoice**
> while the same invoice with ASCII digits gave **12/12** amounts. Do not trust Tesseract for
> Persian-digit totals without user confirmation.

## Setup (once)

```powershell
$nodeDir = 'C:\dev\tools\node\node-v22.11.0-win-x64'
$env:PATH = "$nodeDir;$env:PATH"
cd C:\important_mohsen\_work\ocr-test     # created if missing
npm init -y
npm install tesseract.js@6                # 6.0.1 was used; 13 packages, no native build
```

Models must be at `C:\important_mohsen\_work\models` (run
`node scripts/models/fetch_models.mjs download` from the repo) — override with `MODELS_DIR` if
needed. Chrome or Edge is required only to render the synthetic invoice (`BROWSER` env overrides).

## Run the synthetic invoice test

```powershell
cd C:\important_mohsen\ettehad-proforma
$node = 'C:\dev\tools\node\node-v22.11.0-win-x64\node.exe'

& $node scripts/models/ocr-sanity/render-invoice.mjs
# -> ..\_work\ocr-test\synthetic-invoice.png        (Persian digits, ٬ separators)
# -> ..\_work\ocr-test\synthetic-invoice-latin.png  (ASCII digits, , separators)
# -> ..\_work\ocr-test\digits-test.png              (isolated digit/date/invoice-no lines)

# Persian-digit invoice: fas PSM 3 / PSM 4, and fas+eng PSM 3
& $node scripts/models/ocr-sanity/run-ocr.mjs "$PWD\..\_work\ocr-test\synthetic-invoice.png" fas 3 invoice-fas-psm3
& $node scripts/models/ocr-sanity/run-ocr.mjs "$PWD\..\_work\ocr-test\synthetic-invoice.png" fas 4 invoice-fas-psm4
& $node scripts/models/ocr-sanity/run-ocr.mjs "$PWD\..\_work\ocr-test\synthetic-invoice.png" 'fas+eng' 3 invoice-faseng-psm3

# Latin-digit invoice: fas+eng PSM 3
& $node scripts/models/ocr-sanity/run-ocr.mjs "$PWD\..\_work\ocr-test\synthetic-invoice-latin.png" 'fas+eng' 3 invoice-latin-faseng-psm3

# isolated digit test
& $node scripts/models/ocr-sanity/run-ocr.mjs "$PWD\..\_work\ocr-test\digits-test.png" fas 6 digits-test-fas-psm6

& $node scripts/models/ocr-sanity/evaluate-invoice.mjs
```

Expected summary (2026-12-24, tesseract.js 6.0.1):

| tag | fields /17 | amounts /12 | confidence |
|---|---|---|---|
| `invoice-fas-psm3` | 14 | **0** | 79 |
| `invoice-fas-psm4` | 13 | 0 | 77 |
| `invoice-faseng-psm3` | 9 | 0 | 75 |
| `invoice-latin-faseng-psm3` | 10 | **12** | 84 |

Outputs: `_work/ocr-test/out/<tag>.txt`, `.meta.json`, `invoice-evaluation.json`; scripts are in
this folder. Each run takes ~3–8 s.

## Optional: real catalog pages

The real price-list page rasters are in `_work/research/pdf/` (not part of the repo). Example:

```powershell
& $node scripts/models/ocr-sanity/run-ocr.mjs 'C:\important_mohsen\_work\research\pdf\page-1.png' fas 3 page1-fas-psm3
```

When the sibling `page-1-spans.txt` (PDF embedded text layer) exists, `run-ocr.mjs` prints phrase
hits and token recall. Measured on page 1: 28.1 s, confidence 74, 12/17 phrases, 22.5% unique-token
recall (pessimistic — the PDF layer splits words); page 2: 12.8 s, confidence 56. Dense tables are
hard for Tesseract; numbers are mostly lost. See `docs/MODELS.md` §3.2.

## Notes / limitations

- tesseract.js is **WASM**, not the Android `tesseract4android` native library. Same `traineddata`,
  but timings/accuracy on a phone may differ. This is a sanity check, not a device benchmark.
- The checklist is strict (exact adjacent characters after normalization); it is not WER. Read the
  raw `.txt` outputs for context. Bidi control characters and junk tokens (`‎awl‏`, `‎JS‏`) appear
  in outputs because the invoice mixes RTL Persian and LTR numbers.
- `TESS_WHITELIST` env can restrict characters (tested on a numeric crop: did not help).
- `run-ocr.mjs` needs `tesseract.js` resolvable from `<OCR_TEST_DIR>/package.json`.
