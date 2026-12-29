# On-device models — Persian OCR and optional local AI

Last verified: **2026-12-24** (Asia/Tehran).

Model binaries are **not** committed to this repository and are **not** bundled in the APK.
The app downloads the small Tesseract files and the optional local-AI model at runtime.
The machine-readable manifest is [`assets/models/models.json`](../assets/models/models.json).

| Item | Status |
|---|---|
| `fas.traineddata` / `eng.traineddata` downloaded from official `tessdata_best` | ✅ verified size + SHA-256 |
| Uploaded to WordPress + public HTTPS re-download | ✅ HTTP 200, `application/octet-stream`, size + SHA-256 match |
| Gemma 4 E2B metadata (size, LFS SHA-256, license, revision) from Hugging Face API | ✅ verified (API, 2026-12-24) |
| Gemma 4 E2B download / local inference | ❌ **not verified** — download too slow (~21–28 min); Dart/`litertlm_dart` Windows toolchain confirmed ready — see [§4.3](#43-verification-attempt-log-2026-12-24-follow-up) |
| OCR sanity tests with `tesseract.js` 6.0.1 (WASM) + the exact downloaded models | ✅ results below (text good, Persian digits weak — read carefully) |
| Android native `tesseract4android` / real-device OCR | ❌ not verified in this task |

---

## V4 update — server-side remote vision gateway (app 4.0.0 / plugin 2.1.0, 2026-12-29)

On-device Tesseract/Gemma remain **optional offline fallbacks**. In V4 the
primary scan engine is the server-side multi-model vision gateway configured
through OpenCode Go; no local OCR model is required when remote AI is enabled.
Full architecture: [`reconstruction/ARCHITECTURE_V4.md`](reconstruction/ARCHITECTURE_V4.md);
live probe: [`reconstruction/LIVE_PROBE_REPORT.md`](reconstruction/LIVE_PROBE_REPORT.md);
model benchmark: [`ocr/V4_MODEL_COMPARISON.md`](ocr/V4_MODEL_COMPARISON.md).

### V4 remote model routing (defaults for OpenCode hosts)

| Role | Model | Measured synthetic evidence | Notes |
|---|---|---|---|
| Primary | `deepseek-v4.1-flash` | 92.00% invoice, 97.33% price list (94.67% mean); 6.1 s mean; 0 ungrounded on invoice | Live production-prompt probe: all 4 clean rows/totals exact, but misread invoice number + one phone digit; verifier caught both. Kept as primary. |
| Fallback 1 | `glm-5.4` | 76.50% invoice, 89.67% price list (83.09% mean); 9.6 s mean; 2 ungrounded money fields on invoice | Fast fallback only; **not** a verifier. On fallback success the Gemini verifier runs. |
| Fallback 2 / Verifier | `gemini-4-argon` | 100.00% invoice on the clean synthetic image, 4/4 rows, 0 ungrounded; 32.4 s; $0.079 list/call | Strongest read; expensive/slow, so used as fallback/escalation and only as verifier when a result is suspicious/forced/fallback or by user selection. Live production-prompt probe: 42/42 fields on clean invoice. |
| Optional picker | `glm-5.3-flash`, `kimi-k3.2-flash`, `qwen3.8-max`, `minimax-m3` | See benchmark | Benchmarked vision models, selectable per scan; not defaults (latency/hallucination caveats). |
| Excluded from image engine | `deepseek-v4-pro`, `glm-5.3`, `glm-5.3-fast` | text-only metadata / previous HTTP 400 image probes | Never used for image extraction; could only assist text-side checks in future. |
| Unavailable here | `gpt-6-luna`, `grok-4.7` (403 region), `claude-haiku-5-5` (503 endpoint) | no model output | Vision quality unmeasured; excluded from defaults. |

Benchmark prompt caveat: the V4 benchmark used the V3 **benchmark** prompt on two
synthetic images, not the production Azin prompt. It is a relative model
comparison, not real-handwriting accuracy. The live gateway probe used the real
production prompt/schema and real gateway; it tested two synthetic documents
(clean + degraded) and found/fixed two integration defects (model-specific
`temperature`/`thinking` support; missing header comparison). **No real
handwritten invoice accuracy is claimed** — the 1000-sample benchmark is
BLOCKED (`reconstruction/HANDWRITTEN_1000_REPORT.md`).

### V4 settings

Admin → AI settings: `remote_ai_fallback_models` (`glm-5.4,gemini-4-argon`),
`remote_ai_verifier_model` (`gemini-4-argon`), `remote_ai_available_models`
(the seven usable benchmarked vision models), `remote_ai_verify_threshold`
(`0.85`), `remote_ai_max_attempts` (`4`) in addition to base URL/key/model/
session/max tokens/thinking. OpenCode defaults apply only to OpenCode hosts;
explicit stored values (including empty) win. The API key/session stay
server-side; `/app/config` exposes only enabled/provider/model/roles/limits.

Gateway behaviour: candidates ordered requested/primary → primary if different →
fallbacks; failover on network/timeout/non-2xx/empty/invalid JSON/truncation;
one same-model length retry with larger token budget; ~120 s total budget;
20 requests/hour/user (one hit per extraction request, even with multiple
upstream calls); optional verifier with critical-field comparison; verifier
never overwrites primary values; disagreement/unavailable verifier flags all
rows for review. `temperature` omitted for Gemini/Kimi/Claude; `thinking` only
for GLM/DeepSeek; all other models use provider defaults.

The on-device sections below remain valid for offline/no-remote mode and are
unchanged except that the vision JPEG preparation bound was raised to 2048 px
(quality 88, colour) for better small-digit/handwriting detail; the untouched
original is preserved for review/history. No local OCR is run on the remote
path. Advanced local preprocessing (document bounds/perspective/table-line
detection/deskew/shadow removal) is not implemented; see
`reconstruction/REMAINING_ERRORS_AND_BLOCKERS.md`.

---

## 1. Model files

### 1.1 Tesseract OCR (`tessdata_best`, Apache-2.0)

| id | file | size (bytes) | SHA-256 | public URL |
|---|---|---|---|---|
| `fas` | `fas.traineddata` | 3,325,955 | `99e420969b5ddd2cb135b416316a7ed417c59c4faf9e0d28941348f6448114df` | https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/models/fas.traineddata |
| `eng` | `eng.traineddata` | 15,400,601 | `8280aed0782fe27257a68ea10fe7ef324ca0f8d85bd2fd145d1c2b560bcb66ba` | https://mohsenfathiai.ir/wp-content/uploads/azin-proforma/models/eng.traineddata |

- Source (both): `https://github.com/tesseract-ocr/tessdata_best/raw/main/<file>`
  (repo: <https://github.com/tesseract-ocr/tessdata_best>, variant `tessdata_best`, license Apache-2.0,
  <https://github.com/tesseract-ocr/tessdata_best/blob/main/LICENSE>).
- Local working copies (outside the repo): `C:\important_mohsen\_work\models\fas.traineddata`,
  `C:\important_mohsen\_work\models\eng.traineddata`.
- Total OCR download: **18,726,556 bytes ≈ 17.9 MiB**. `fas` is required for Persian; `eng` is optional
  but needed for `language: 'fas+eng'` or Latin-only text/name recognition.
- `tessdata_best` is the most accurate Tesseract 4/5 LSTM model; it is slower and larger than
  `tessdata_fast`. `tessdata` (the legacy-compatible mix) remains a fallback if `tessdata_best`
  ever proves too slow on low-end phones.

### 1.2 Local AI — Gemma 4 E2B (`litertlm_dart ^0.21.0`)

From the Hugging Face API (`GET https://huggingface.co/api/models/litert-community/gemma-4-E2B-it-litert-lm?blobs=true`,
checked 2026-12-24):

| field | value |
|---|---|
| id | `gemma-4-e2b` |
| repo | `litert-community/gemma-4-E2B-it-litert-lm` |
| file | `gemma-4-E2B-it.litertlm` |
| direct URL | https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/resolve/main/gemma-4-E2B-it.litertlm |
| size | **2,481,831,936 bytes** (~2.31 GiB / 2.48 GB) |
| SHA-256 | `3bbd6af6e175fec302cf1a0ebbbf13a0dd15a446215e20abec980042d9f27415` |
| SHA-256 source | Hugging Face LFS oid (`lfs.sha256` in the API response) at repo revision `c6a1202a829ddd234650c1adaebfa7215c935c8b` — **not** checked by downloading the file |
| license | Apache-2.0 (HF `cardData.license = "apache-2.0"` for the repo and for upstream `google/gemma-4-E2B-it`) |
| license URL | https://www.apache.org/licenses/LICENSE-2.0 (model card: https://huggingface.co/litert-community/gemma-4-E2B-it-litert-lm/blob/main/README.md) |
| requirements | Android 11+ / **API 30+**, **arm64-v8a only** (per `litertlm_dart` README), ~2.5 GB download + free storage, several GB RAM |

> **Verification status: metadata only.** The 2.48 GB file was not downloaded and no inference was run.
> A time-boxed follow-up found the Dart/Flutter SDK and confirmed the `litertlm_dart` Windows
> toolchain is ready, but every model host measured ~1.5–1.9 MB/s (~21–28 min for the full file), so
> the download was not started — see [§4.3](#43-verification-attempt-log-2026-12-24-follow-up).
> The `download-ai` command in the script will fetch and SHA-256-verify it when a fast link is
> available. Treat on-device runtime behaviour as **unverified** until tested on a real API-30+
> arm64 device (or on a fast Windows link).

---

## 2. How the app should install and use the OCR models

`flutter_tesseract_ocr` (`^0.4.32`) reads its language files from
`getApplicationDocumentsDirectory()/tessdata/<lang>.traineddata` on Android — that is exactly where
the downloads must be written:

1. Download `fas.traineddata` (and optionally `eng.traineddata`) from the manifest URL.
2. Verify **byte size and SHA-256** from `models.json`; on mismatch delete the temp file and retry.
3. Write to `<app documents>/tessdata/<file>` atomically (`.part` → rename).
4. Call `FlutterTesseractOcr.extractText(imagePath, language: 'fas', args: {...})`,
   or `language: 'fas+eng'` when both files are present.
   `extractHocr` returns word/line bounding boxes and is the better choice if fields are located
   by position.

### ⚠️ Plugin caveat — `assets/tessdata_config.json` is mandatory

Even though the models are **not bundled**, `flutter_tesseract_ocr` 0.4.32's Dart wrapper
(`_loadTessData()` in `lib/android_ios.dart`) calls
`rootBundle.loadString('assets/tessdata_config.json')` on **every** `extractText` / `extractHocr`
call, then tries to copy each file listed there from `assets/tessdata/` if it is missing from the
documents directory. With the stock plugin assets present, it would try to copy the bundled
models (which we don't ship). To avoid a crash / unwanted bundled copy, the app must ship a minimal
`assets/tessdata_config.json`:

```json
{ "files": [] }
```

(and register it under `flutter: assets:` in `pubspec.yaml`; an empty `assets/tessdata/` folder is
optional). The downloaded files in `<app documents>/tessdata/` are then used as-is by the native
`TessBaseAPI.init(appDocumentsDir, language)` call. This file belongs to the app's asset scope and
was not created by this task.

Other observations from the plugin source (v0.4.32):

- The native side caches one `TessBaseAPI` and re-inits only when `language` changes. Make sure the
  traineddata files exist **before** the first OCR call (the Dart wrapper creates the `tessdata`
  directory lazily and would otherwise copy nothing/an empty list), and restart/recreate the
  language instance after a model is replaced.
- Default page-segmentation mode is `PSM_AUTO_OSD` (3). For invoice-sized single blocks pass
  `args: {"psm": "6"}` (or `"4"`/`"3"`); all other `args` keys are forwarded to
  `baseApi.setVariable`.
- On Android the native library is `tesseract4android` (bundled `tesseract4android-release.aar`
  in the plugin). No special ABI restriction was added by this task; Tesseract works on the app's
  minimum Android API (24 per `API_CONTRACT.md`), unlike the local AI model.
- `assets/models/models.json` is currently **not** read automatically by the backend; the app/backend
  must copy or serve these entries (`GET /app/config` → `models.ocr` / `models.local_ai`).

---

## 3. OCR sanity check — what was actually measured

Test setup: Node **v22.11.0**, **tesseract.js 6.0.1** (Tesseract compiled to WASM, OEM 1 = LSTM only),
`langPath` pointing at the exact downloaded `tessdata_best` files, `gzip: false`, `cacheMethod: none`,
`preserve_interword_spaces: '1'`. This is **not** the Android native library — same model weights,
but the WASM build can behave differently; on-device results must still be spot-checked.

Raw scripts, outputs and logs: `C:\important_mohsen\_work\ocr-test\` (outside the repo; `out/*.txt`,
`out/*.summary.json`, `out/invoice-evaluation.json`). A copy of the test kit is in
[`scripts/models/ocr-sanity/`](../scripts/models/ocr-sanity/README.md).

### 3.1 Synthetic clean Persian invoice (the realistic use case)

`_work/ocr-test/synthetic-invoice.png` — 1500×1800, white background, Tahoma, RTL, a header, 4-row
priced table and totals, **Persian digits with `٬` separators** (as many real Iranian invoices use).
Ground truth is known because it was generated from HTML. The strict checklist covers 17
field/label checks (brand, title, invoice no, date, economic code, phone, buyer, 4 item lines, 4
total labels, 2 footer phrases) plus all 12 monetary amounts.

| run | langs | PSM | confidence | chars | field checklist | amounts exact | note |
|---|---|---|---|---|---|---|---|
| `invoice-fas-psm3` | `fas` | 3 | 79 | 947 | **14/17** | **0/12** | best Persian text; digits fail |
| `invoice-fas-psm4` | `fas` | 4 | 77 | 1038 | 13/17 | 0/12 | similar |
| `invoice-faseng-psm3` | `fas+eng` | 3 | 75 | 1021 | 9/17 | 0/12 | no help on Persian digits, garbles more |
| `invoice-latin-faseng-psm3` | `fas+eng` | 3 | 84 | 1307 | **10/17** | **12/12** | same layout, ASCII digits |

Recognized lines (Persian-digit run, `fas`, PSM 3; exact output, minor spacing normalized):

```
 بازرگانی آذرین نیو پایپایران
 پخش اتصالات جوشی فولادی ومانیسمان
 شماره فاکتور:۰۳۳۱-۱۴۰۵        ← wrong: should be ۰۲۳۱-۱۴۰۵ (visually)
 تاریخ:۱۴۰۵/۰۲/۲۲               ← correct
 خریدار: شرکت تأسیسات مکانیکیپارس ← correct (word gap lost)
 تلفن:۰۳۱۸۸۷۷۶۶۵۵               ← wrong: should be ۰۲۱۸۸۷۷۶۶۵۵
 کد اقتصادی:۴۱۱۳۳۴۵۶۷۸           ← wrong: should be ۴۱۱۲۳۴۵۶۷۸
 فروش به صورت نقدی می‌باشد. کالاهای فروخته‌شده تا ۷ روز ضمانت سلامتدارند.  ← correct
```

Its table rows came out as only the description/unit cells (`۱ زانویی ۹۰ درجه ۶ اینچ درزدار۴`, ...);
**none of the 12 amounts were recovered**. PSM 4 was similar; `fas+eng` was worse.

The **same invoice with ASCII digits** (`0-9`, `,`) and `fas+eng` produced:

```
 شماره فاکتور: 0231-1405 صفحه: 1 از1        ← invoice no exact (RTL visual order)
 تاریخ: 1405/02/22 کد اقتصادی:4112345678    ← exact
 خریدار؛ شرکت تأسیسات مکانیکیپارس
 تلفن:02188776655                             ← exact
 1 زانویی 90 درجه 6 ‎awl‏ درزدار 4 عدد 2,650,00010,600,000
 2 سه راهی 6 ‎awl‏ مانیسمان 2 عدد 3,900,0007,800,000
 3 | سردنده 4 ‎awl‏ 6 عدد 480,0002,880,000
 4 تبدیل 6 اینچ به 4 اینچ 3 عدد 1,950,0005,850,000
 جمع ‎JS‏27,130,000
 ‎HEWES]‏1,130,000
 مالیات بر ارزش ... (10) ... 2,600,000
 ‎JB glo‏ پرداخت:28,600,000
```

All **12/12** amounts were found (adjacent amount columns are concatenated in the text, e.g.
`2,650,00010,600,000` — split them by column geometry / hOCR boxes, not by whitespace). Labels such
as «جمع کل», «تخفیف», «مالیات بر ارزش افزوده», «مبلغ قابل پرداخت» were partly garbled by the
column noise; «اینچ» was sometimes read as Latin noise (`awl`). A strict 17-check field checklist
therefore only scored 10/17 even in this good run, but the numeric content is complete.

Isolated-digit test (`digits-test.png`, Tahoma, `fas`, PSM 6):

```
 با جداکننده: ۳,۶۵۰,۰۰۰ و ۱۰,۶۰۰,۰۰۰ و۳۲۸,۶۰۰,۹۰۰   (expected ۲٬۶۵۰٬۰۰۰ / ۱۰٬۶۰۰٬۰۰۰ / ۲۸٬۶۰۰٬۰۰۰)
 بدون جداکننده: ۳۶۵۰۰۰۰ و ۱۰۶۰۰۰۰۰ و۳۲۸۶۰۰۰۰۰        (expected ۲۶۵۰۰۰۰ ...)
 شماره فاکتور:۰۳۳۱-۱۴۰۵                                (expected ۰۲۳۱-۱۴۰۵ visually)
 تاریخ:۱۴۰۵/۰۳/۳۲                                     (expected ۱۴۰۵/۰۲/۲۲)
```

So the failures are in the Persian digit glyphs themselves (notably **۲ confused with ۳**, plus extra
digits), not just the thousands separator. Cropping just the amount columns (480×300 px) and running
`fas` PSM 6 gave confidence 37 and no amounts; 3× upscaling gave 39 and garbage; a digit whitelist
gave `0 ۱`. Neither re-scaling nor whitelisting fixed it in these tests.

**Practical conclusion**

- Use Tesseract `fas` for **Persian text, item names and labels** — it is decent on clean input
  (confidence ~79–84, most header/footer/item text readable).
- Do **not** trust Tesseract for **Persian-digit monetary amounts** without review. On clean synthetic
  input it got 0/12 amounts; it did read all 12 when amounts used ASCII digits. Prefer invoices with
  Latin digits, or crop tight numeric cells and post-process with a digit-specific checker; always
  show extracted fields to the user for confirmation. A VLM (when available) or a manual entry
  fallback is advisable for totals.
- Whole-page dense price tables are a different, much harder input (see next).

### 3.2 Real catalog pages (dense table, tiny fonts)

From the real price-list rasterizations in `_work/research/pdf/` (1743×1347, 7–11 px table text):

| image | langs/PSM | time | confidence | chars | observations |
|---|---|---|---|---|---|
| `page-1.png` | `fas`, 3 | 28.1 s | 74 | 2,087 | 12/17 key phrases found; header/words partly readable; most row numbers lost |
| `page-2.png` | `fas`, 3 | 12.8 s | 56 | 3,707 | header roughly readable; numeric columns heavily garbled |

For `page-1.png`, an order-insensitive comparison against the PDF's embedded text layer gave
**22.5% unique-token recall (61/271)** and **23.6% multiset recall (124/525)**. That metric is
pessimistic (the PDF layer splits some Persian words into fragments and uses different number
formatting) but the visual inspection agrees: on this dense page OCR loses most table values.
Example output lines: ` تاریخ`, `درزدارسنگین`, ` زانویی ۹۰ درجه(0۷۷ط۴1)`, ` آتولید شده ازلوله`,
` مانیسمانرده40`; phrases that *were* recognized include «ایران اتصال», «شماره لیست», «سردنده»,
«زانویی», «درجه», «درزدار», «سنگین», «سبک», «مانیسمان», «قیمت قابل مذاکره», «درخواست زانو».

Takeaway: for full catalog pages expect to need higher-resolution source images / upscaling and
region-based extraction (or the searchable PDF text layer where available), and treat numbers as
unreliable. The primary product should not depend on OCR of such pages alone.

---

## 4. Local AI: Gemma 4 E2B

### 4.1 What it is

- Optional on-device VLM, `litertlm_dart: ^0.21.0`, model `gemma-4-E2B-it.litertlm` from
  `litert-community/gemma-4-E2B-it-litert-lm` (converted/quantized from `google/gemma-4-E2B-it`).
- Supports image input through LiteRT-LM's vision encoder. From the package README, an image is
  passed as content and requires naming a vision backend, e.g.:

  ```dart
  final engine = await Engine.create(EngineConfig(
    modelPath: modelPath,
    backend: const Backend.cpu(),        // GPU/CPU per device; README has details
    visionBackend: const Backend.cpu(),  // required for images (or Backend.gpu())
    maxNumImages: 1,
  ));
  final conversation = await engine.createConversation();
  final reply = await conversation.sendMessage(Message(
    role: Role.user,
    contents: [
      Content.imageFile(invoiceImagePath),
      Content.text('این فاکتور را بخوان و اقلام، تعداد و مبلغ کل را به صورت JSON بده.'),
    ],
  ));
  ```

  (Check `litertlm_dart` 0.21.0 README/example for the exact backend support on the target phones;
  the snippet above follows the package documentation but was **not run** on Android.)
- Requirements: **Android 11+ (API 30)**, **arm64-v8a only**, 2.48 GB model file, several GB of free
  RAM/storage, and time for first load (weights mmap / caches). Devices below API 30 or non-arm64
  must hide/disable the local AI feature and keep OCR + manual entry.
- Treat the local AI as **best-effort and optional**; the app must stay fully usable without it.

### 4.2 Download / reachability

- The public Hugging Face URL is in `models.json`. From this machine (Iran), measured 32 MiB range
  probes on 2026-12-24 gave **1.5–1.9 MB/s** single-stream (hf-mirror.com ~1.93 MB/s, huggingface.co
  ~1.51 MB/s, modelscope.cn ~1.45 MB/s), i.e. **~21–29 min** for the full 2.48 GB; parallel ranges
  did not improve the aggregate (~1.7 MB/s). HF may be blocked or slower on other Iranian networks.
  Details in [§4.3](#43-verification-attempt-log-2026-12-24-follow-up).
- Use a **resumable** download (HTTP `Range`, `.part` file), Wi-Fi-only by default, with the exact
  size + SHA-256 check from `models.json`; keep the file in app-private storage and delete on failed
  hash.
- Provide fallbacks:
  - a configurable **mirror URL** (the manifest `url` can be overridden by the app/backend config);
  - **local import** of a user-provided `.litertlm` file (SAF file picker) with the same SHA-256 check;
  - if the model is unavailable, keep the UI disabled and fall back to OCR/manual entry.
- Do **not** host the 2.48 GB model on the WordPress site; only the two small OCR files live there.
- Never commit `.litertlm` / `.traineddata` / archives to git, and never bundle them in the APK
  (APK size and Play limits).

### 4.3 Verification attempt log (2026-12-24 follow-up)

A time-boxed follow-up checked whether Windows inference could be verified after the initial report.
**Outcome: toolchain ready, model download not feasible within the time box, inference still NOT
verified.**

**Toolchain — verified on Windows x64.**

- Dart SDK **3.14.2** at `C:\dev\flutter\flutter\bin\cache\dart-sdk\bin\dart.exe`
  (Flutter at `C:\dev\flutter\flutter\bin\flutter.bat`).
- Temp project (outside the repo): `C:\important_mohsen\_work\ai-test\` with
  `litertlm_dart: ^0.21.0` in `pubspec.yaml`; `dart pub get` with
  `PUB_HOSTED_URL=https://pub.flutter-io.cn` succeeded (16 packages, incl. `litertlm_dart 0.21.0`).
- `dart run bin/probe.dart` triggered the package's native build hook: it downloaded
  `litertlm-windows_x86_64.tar.gz` from
  `https://github.com/DenisovAV/flutter_edge_ai/releases/download/native-v0.21.0/`, **checksum
  verified**, cached to `C:\Users\HP\AppData\Local\litertlm_dart\native\native-v0.21.0\windows_x86_64\`
  (LiteRtLm.dll, LiteRt.dll, LiteRtWebGpuAccelerator.dll, openvino/dawn runtime DLLs, …).
  The import/probe run exits 0. So the Dart + native-library side is ready for a model.

**Model download — not started (throughput gate failed).** 32 MiB range probes from this network
(2026-12-24, `_work/ai-test/probe*.mjs`), projected over the full 2.31 GiB file:

| source | concurrency | measured throughput | projected full download |
|---|---|---|---|
| `hf-mirror.com` (single range) | 1 | 1.93 MB/s | ~21.4 min |
| `huggingface.co` (single range) | 1 | 1.51 MB/s | ~27.4 min |
| `modelscope.cn` mirror (single range) | 1 | 1.45 MB/s | ~28.6 min |
| `hf-mirror.com` (parallel ranges) | 8 | 1.72 MB/s (1.64 MiB/s) | ~24.0 min |
| `huggingface.co` (parallel ranges) | 4 | 1.86 MB/s (1.77 MiB/s) | ~22.3 min |
| `hf-mirror.com` + `modelscope.cn` | 6 + 6 | 1.72 MB/s (1.64 MiB/s) | ~24.0 min |

All hosts converge on a ~13–16 Mbps egress cap; parallel ranges across two CDNs do not help. A
single-stream `hf-mirror.com` download would take ~21 min, above the <15 min feasibility gate, so
the full file was **not** downloaded. `C:\important_mohsen\_work\ai-test\gemma-4-E2B-it.litertlm`
does not exist; no inference prompt was sent.

Next attempt on a faster link (≈5+ MB/s needed to finish comfortably):

1. `node scripts/models/fetch_models.mjs download-ai` → verifies size + SHA-256 into
   `C:\important_mohsen\_work\models\gemma-4-E2B-it.litertlm` (or pass `MODELS_DIR`).
2. `cd _work\ai-test`; `dart run bin/probe.dart <model path>` → prints `readBundleInfo` (validates
   the `.litertlm` loads).
3. Extend `bin/probe.dart` with an `Engine.create(EngineConfig(modelPath: ..., backend: const
   Backend.cpu(), visionBackend: const Backend.cpu(), maxNumImages: 1))` + `Content.imageFile(...)`
   prompt (see §4.1) and run on a crop of `synthetic-invoice.png`; compare the JSON against the
   known ground truth. Windows x64 CPU is a smoke test, not proof for Android arm64/API 30+ — the
   Android device test in §8 is still required.

---

## 5. Publishing the OCR models to WordPress (WPCC)

Already done for this release (2026-12-24). WordPress stores them at:

```
wp-content/uploads/azin-proforma/models/fas.traineddata
wp-content/uploads/azin-proforma/models/eng.traineddata
```

Steps performed by `scripts/models/fetch_models.mjs upload` (API base
`https://mohsenfathiai.ir/wp-json/wpcc/v1`, `Authorization: Bearer $WPCC_KEY`):

1. `POST /files/mkdir` JSON `{"path":"wp-content/uploads","name":"azin-proforma"}` → HTTP 200.
2. `POST /files/mkdir` JSON `{"path":"wp-content/uploads/azin-proforma","name":"models"}` → HTTP 200.
3. `POST /files/upload` multipart `path=wp-content/uploads/azin-proforma/models`,
   `file=<filename>` (bytes, `application/octet-stream`) → HTTP 200 for both files
   (`{"path":"…/fas.traineddata","bytes":3325955}`, `{"path":"…/eng.traineddata","bytes":15400601}`).
4. `GET` the public URLs: **HTTP 200**, `content-type: application/octet-stream`,
   `content-length` and full-body SHA-256 match the manifest exactly.

The WPCC key is read from the environment only (`WPCC_KEY`); it is not stored in the repo or printed
by the script. The upload endpoint overwrites/replaces by path; `upload` is safe to re-run and
`verify-remote` then confirms the served bytes. If WordPress ever blocks `.traineddata` uploads or
returns an HTML 200 page, `verify-remote` fails (checks content type and body) — report it.

---

## 6. Reproducing (script + env vars)

```powershell
# Node 22 is at C:\dev\tools\node\node-v22.11.0-win-x64\node.exe (any Node >= 18 works)
$node = 'C:\dev\tools\node\node-v22.11.0-win-x64\node.exe'
cd C:\important_mohsen\ettehad-proforma

& $node scripts/models/fetch_models.mjs download        # -> C:\important_mohsen\_work\models (outside repo)
& $node scripts/models/fetch_models.mjs verify          # local size + sha256 vs manifest
& $node scripts/models/fetch_models.mjs verify-remote   # public URLs: 200, bytes, sha256, content-type
& $node scripts/models/fetch_models.mjs hf-check        # live HF API vs local_ai metadata

# upload (never put the key on the command line or in the repo):
$env:WPCC_KEY = (Get-Content C:\important_mohsen\.secrets\secrets.json -Raw | ConvertFrom-Json).wpcc_key
& $node scripts/models/fetch_models.mjs upload
& $node scripts/models/fetch_models.mjs verify-remote

# optional 2.48 GB model (slow link in Iran; SHA-256-verified after download):
& $node scripts/models/fetch_models.mjs download-ai
```

Environment: `WPCC_KEY` (upload only), `WPCC_BASE_URL` (default
`https://mohsenfathiai.ir/wp-json/wpcc/v1`), `MODELS_DIR` (default `<repo>/../_work/models`),
`WPCC_UPLOAD_PATH` (default `wp-content/uploads/azin-proforma/models`). `--only=fas,eng` limits the
ids. `all` = download + verify + upload + verify-remote. No npm dependencies are needed for the
fetch/upload script.

If a source URL becomes unreachable, `tessdata_best` mirrors exist at
`https://github.com/tesseract-ocr/tessdata_best`; the official fallback variants are `tessdata` and
`tessdata_fast` — **if you switch variant you must update size + SHA-256 + source_url in
`assets/models/models.json`** (the current values are only valid for the files listed above).

---

## 7. Licenses and attribution

- **Tesseract OCR** — traineddata from `tesseract-ocr/tessdata_best`, **Apache-2.0**
  (LICENSE in repo: <https://github.com/tesseract-ocr/tessdata_best/blob/main/LICENSE>).
  Tesseract itself: © Google LLC and contributors, Apache-2.0; Android wrapper
  `flutter_tesseract_ocr` (MIT) and `tesseract4android` (Apache-2.0) are app dependencies.
- **Gemma 4 E2B** — `litert-community/gemma-4-E2B-it-litert-lm`, model card license
  **Apache-2.0** (HF API `cardData.license`, also upstream `google/gemma-4-E2B-it` reports
  `apache-2.0`); see the repo README/LICENSE on Hugging Face. `litertlm_dart` is a separate
  dependency with its own license (see its package).
- Retain the above attribution in the app's open-source/licenses screen. If a model file is
  replaced by a different source/variant, re-check its license and update
  `license`/`license_url`/`source_url` in `models.json` and this document.

## 8. Not verified / follow-ups

- [ ] Real Android device: `flutter_tesseract_ocr` + downloaded models in app documents, including
      the empty `assets/tessdata_config.json` workaround, PSM choices and timing.
- [ ] Real Android API 30+ arm64 device with `gemma-4-E2B-it.litertlm`: download, hash, load,
      image → JSON inference, memory/time; verify `litertlm_dart` 0.21.0 works in the app build.
- [ ] Windows x64 inference smoke test: the `litertlm_dart` 0.21.0 toolchain is confirmed working
      (§4.3) but the 2.48 GB model was not downloaded in the time box (~1.5–1.9 MB/s link). On a
      faster link run `download-ai`, then `_work/ai-test/bin/probe.dart` with a vision prompt. This
      is a desktop smoke test, not a substitute for the Android device test above.
- [ ] Confirming `GET /app/config` serves exactly the `models.json` entries (backend/app task).
- [ ] Consider a better path for Persian-digit amounts (VLM, numeric post-processing, or a
      dedicated OCR model) and always keep a manual correction UI.
- [ ] Optionally test `tessdata_fast` for speed on low-end phones (would change hashes/URLs).
