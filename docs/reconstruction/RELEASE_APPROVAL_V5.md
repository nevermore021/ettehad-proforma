# Azin Proforma 4.1.0+6 / plugin 2.2.0 — Release candidate approval (V5)

Status: **candidate only — NOT published, tagged, deployed or approved.**
Production `mohsenfathiai.ir` and the published `v3.0.0` release remain
untouched. This iteration is a **partial** delivery on top of the validated
4.0.0+5 baseline (`bbf1be6`); it does not complete the mandatory-update
mission. See `docs/update/MANDATORY_UPDATE_V5_STATUS.md`,
`docs/AI_CONNECTIVITY_V5.md`, `docs/OCR_ENGINE_EVALUATION_V5.md`.

Commit: `3c9b411` on `feature/v4-scan-reconstruction` for all code, backend
ZIP and tests; documentation-only updates made after the build are recorded in
the follow-up docs commit.

## 1. Scope actually included

- App 4.1.0+6: `payment_terms` extraction/serialization/review card; image
  file picker (JPG/JPEG/PNG/WEBP/TIF/TIFF) and client-side TIFF→JPEG vision
  prep with source label; unit tests.
- Backend 2.2.0: `payment_terms` in prompt/schema/normalize; admin-only
  `GET /models` connectivity test/model discovery (nonce + manage_options,
  no key exposure); aggregate per-model health from real extraction attempts;
  rebuilt `backend/dist/azin-proforma-api.zip`.
- Groundwork only: standalone Ed25519 manifest signer (19/19 self-test) and
  update contract — **not wired** into release or app.
- Docs/evidence: OCR and AI evaluation reports, live model-discovery probe,
  blockers/status documents.

## 2. Not included / not met

- Mandatory update acceptance: signed-manifest app verification, server
  force policy, pre-MainShell startup gate, periodic/resume checks, speed and
  time display, APK certificate pre-check, data backup/restore and rollback
  are **not implemented**. The failed prototype was removed to keep existing
  updater tests green (13 breaks in the prototype).
- AI: no request cache/idempotency, no native Anthropic adapter, no per-user
  keys, no direct-provider/Ollama tests (no credentials/local server), and
  the new admin UI is not deployed/E2E-tested on WordPress.
- OCR engines: metadata evaluation only; no PaddleOCR/Docling/MinerU/Surya/
  EasyOCR install, benchmark or integration.
- Real-data accuracy: 0/1000 handwritten, 0/200 real photos, 0/100 real PDFs
  (BLOCKED by sample availability); no real-device arm64 test.

## 3. Verification evidence

| Gate | Result | Evidence |
|---|---|---|
| PHP unit suite | **447 PASS / 0 FAIL** | local `scripts/php-unit/run.php` on `3c9b411` |
| PHP V5 tests | **24 PASS / 0 FAIL** | local `scripts/php-unit/ai_v5_run.php` |
| PHP lint | clean | `class-azin-ai.php`, `class-azin-admin.php`, `config.php`, main plugin |
| Manifest signer self-test | **19 PASS / 0 FAIL** | `node scripts/update-manifest-sign.mjs --self-test` |
| Flutter targeted extraction/TIFF tests | **33 PASS** | `v4_parser_fields_test.dart` + `v5_extraction_tiff_test.dart` |
| Flutter analyze (local) | **0 errors**, 216 issues (26 warnings, 190 info) | `_helpers/v5_analyze_final.log`; warnings include pre-existing lint in untouched code |
| Live model discovery | **PASS** — HTTP 200, auth accepted, 42 models, 1116 ms; all 7 configured models present | `docs/ocr/evidence/v5-connectivity/models-discovery.json` (2026-12-29T12:17Z) |
| Secret scan | 678 files scanned, 0 hits | `_helpers/secret-scan-v4.mjs` before commit |
| CI on `3c9b411` | **success** — backend lint, Flutter analyze + **698/698 tests**, Android release APK+AAB | run [`52519460156`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52519460156), job log `_helpers/run-52519460156-job-162484907173.log` |
| Flutter analyze on `3c9b411` | **0 errors**; 216 issues (26 warnings, 190 info) | CI log; local `_helpers/v5_analyze_final.log` |
| V4 scan E2E on `3c9b411` | **success** — 15/15 assertion groups, 34/34 mock checks, plugin 2.2.0, 2 history entries, PDF 588,113 bytes | run [`52519460142`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52519460142), artifact `18144218861`, extracted `_helpers/v5-e2e` |
| Release dry-run on `3c9b411` | **success, DRY_RUN=true, TAG= (nothing published)** | run [`52519484610`](https://github.com/nevermore021/ettehad-proforma/actions/runs/52519484610), artifact `18144223677`, job log `_helpers/run-52519484610-job-162484996517.log` |

## 4. Signed candidate artifacts

Downloaded from artifact `release-artifacts` id `18144223677` and verified
locally (`_helpers/v5-release`). No tag/release/site upload was created.

| Artifact | Size (bytes) | SHA-256 | Signing certificate SHA-256 |
|---|---:|---|---|
| `app-release.apk` | 76,124,523 | `a1eb6c5c6c2b7c8b9d9e1ea64d97e4c5618e3a03b0b1ca42444a543edf586287` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |
| `app-release.aab` | 60,329,259 | `f2dfafc49a22916e90ab1d334c1e6c3afff16a6d34279d260cf83be5e06a10c5` | `ee5ae5a9701ee68ebe74fd3fb6295ad7c3dc29504cb72bfd7ee633826d33f4f6` |

- Local `Get-FileHash` values match `SHA256SUMS.txt` and the workflow log.
- `apksigner verify --print-certs` on the APK reports the production DN and
  cert digest above; `keytool -printcert -jarfile` on the AAB matches the same
  cert. (apksigner itself rejects AAB format; jarsigner says `jar verified`
  with the expected self-signed production certificate warning.)
- `aapt2 dump badging`: package `ir.mohsenfathiai.azin_proforma`,
  `versionCode=6`, `versionName=4.1.0`, minSdk 30, target/compileSdk 36,
  `native-code: arm64-v8a`; permissions INTERNET, ACCESS_NETWORK_STATE,
  REQUEST_INSTALL_PACKAGES, READ_MEDIA_IMAGES.
- Backend ZIP (`backend/dist/azin-proforma-api.zip`): 300,103 bytes, 29 files,
  SHA-256 `cc99c7ef3d2248b77061647aead2174eff4efe8461c3ec4f80d808163ee37bee`,
  plugin header/config **2.2.0**.

## 4.1 E2E evidence (run `52519460142`)

- `plugin_version=2.2.0`; local WordPress/MySQL + real gateway with scripted
  loopback mock upstream (not model-accuracy evidence).
- 15/15 UI assertion groups PASS; 34/34 mock sequence checks PASS
  (`alternate=no`).
- Sequence: #1 DeepSeek 500 → #2 GLM fallback 200 (degraded) → #3 Gemini
  verifier 200 (agrees) → #4 DeepSeek clean primary 200; system prompt
  5,660 chars (payment_terms included), JPEG 74,637 bytes data URI sent.
- Review/editor/issue flow persisted a real invoice and uploaded/downloaded
  PDF (`588,113` bytes, magic `%PDF-`); 2 history entries preserved.
- Artifact `v4-scan-e2e-evidence` id `18144218861`, archive size 24,676,646
  bytes, extracted at `_helpers/v5-e2e` (also packaged in deliverables).

## 5. Approval checklist

- [ ] CI, V4 E2E and Release dry-run succeed on the exact candidate commit.
- [ ] Download/extract `release-artifacts`; record APK/AAB sizes, SHA-256 and
      production signing certificate (`ee5ae5…f4f6`) from the actual files.
- [ ] Review the mandatory-update/AI/OCR gaps above and decide whether this
      partial iteration is acceptable for owner use.
- [ ] Explicit owner approval before any tag, GitHub release, site upload or
      production plugin deployment.
- [ ] If mandatory-update is required for release, do not ship 4.1.0+6 as the
      mandatory-update deliverable; complete the missing gates first.
