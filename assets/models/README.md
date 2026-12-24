# `assets/models/` — model manifest (no binaries here)

This folder contains only [`models.json`](models.json). **No model binaries are committed or bundled
in the APK.** The app downloads them at runtime and verifies size + SHA-256.

| entry | what | download | size |
|---|---|---|---|
| `ocr` → `fas` | Tesseract Persian (`tessdata_best`, Apache-2.0) | WordPress: `…/wp-content/uploads/azin-proforma/models/fas.traineddata` | 3,325,955 B |
| `ocr` → `eng` | Tesseract English (`tessdata_best`, Apache-2.0) | same folder, `eng.traineddata` | 15,400,601 B |
| `local_ai` → `gemma-4-e2b` | Gemma 4 E2B `.litertlm` (optional VLM, Apache-2.0) | Hugging Face (or mirror / local import) | 2,481,831,936 B |

`models.json` fields per OCR entry: `id`, `label`, `language`, `file`, `url`, `size`, `sha256`,
`source_url`, `source_repo`, `source_variant`, `license`, `license_url`, `required`, `note`.
The `local_ai` entry adds: `repo`, `hf_revision`, `sha256_source`, `min_android_api`, `abi`,
`optional`.

- OCR files land in `<app documents>/tessdata/<file>` for `flutter_tesseract_ocr`. See
  [`docs/MODELS.md`](../../docs/MODELS.md) for the mandatory empty `assets/tessdata_config.json`
  caveat, OCR test results (Persian digits are weak!) and local-AI requirements.
- The manifest currently matches `GET /app/config`'s `models.ocr` / `models.local_ai` shape in
  `docs/API_CONTRACT.md`; backend/app still have to serve it.

## Re-download / verify / publish

Nothing here downloads automatically. Use [`scripts/models/fetch_models.mjs`](../../scripts/models/fetch_models.mjs):

```powershell
node scripts/models/fetch_models.mjs download       # -> ..\..\_work\models (outside repo)
node scripts/models/fetch_models.mjs verify         # size + sha256 vs this manifest
node scripts/models/fetch_models.mjs verify-remote  # public WordPress URLs
$env:WPCC_KEY = '…'                                 # from secrets; never commit
node scripts/models/fetch_models.mjs upload         # publish OCR files via WPCC
node scripts/models/fetch_models.mjs hf-check       # live HF metadata for local_ai
```

Local master copies: `C:\important_mohsen\_work\models\` (outside the repository). If you change a
model (different variant/mirror), update `size`, `sha256`, `source_url`/`url` here and re-run
`verify-remote`; never put `.traineddata`, `.litertlm` or archives in git.
