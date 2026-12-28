# Dataset and Owner-Sample Audit — v4 Scan Reconstruction

| Field | Value |
|---|---|
| Audit ID | `DATASET-AND-SAMPLES-AUDIT-v4` |
| Date | 2026-12-28 (Asia/Tehran) |
| Repo | `D:\myproject\ettehad-proforma` |
| Branch at audit start | `audit/v3.0.0-final` |
| Branch observed when writing this report | `feature/v4-scan-reconstruction` — changed externally during the audit; the auditor made **no** branch switch, commit, stash, or push |
| Task | task-11 (dataset-auditor) |
| Scope | Read-only audit of owner samples, repository data, local filesystem, DSH attachment/session storage, and public handwriting dataset options |
| Production | **Not touched.** No production endpoint, credential, database, or customer record was accessed |
| New samples acquired | **0 images / 0 archives** (no new downloads; no fabricated samples) |
| Final verdict | **BLOCKED for the required ≥1000 real handwritten invoice samples with independent ground truth** |

> **No real customer data was used.** No owner invoice image, customer name, phone number, address, or handwritten note was copied into this repository or used as test evidence. Pre-existing DSH session attachments were visually classified only (see §2.5) and were not copied. The sample images referenced by the old public benchmark are not present in the workspace.

---

## 0. Bottom line

1. **No owner-provided handwritten invoice samples, sample archive, or sample ZIP exists in any location searched.** The only repository ZIP is the WordPress plugin bundle. Zero image files in the repository are handwritten invoice samples.
2. **The old OCR benchmark's 171 images are all missing locally** (`0/171` paths resolve). The manifest, counts, and SHA-256 records still exist; the `_work/ocr-data/images/` tree and the historical `C:\important_mohsen\...` root do not. `verification_report.json`'s "all images exist" result is a historical 2026-12-24 statement, not the current state.
3. The old manifest's **135 "real handwritten" images are notes and isolated digits, not invoices**: 75 handwritten note pages, 25 handwritten sentence lines, 15 handwritten paragraph lines, 20 isolated 32×32 digit crops. The closest receipt data (CORD, 12 images) is **printed** Korean/English, and synthetic invoice images are rendered, not handwritten.
4. Even if all 135 were re-downloaded, they are **0 invoices**, **only 13/135 carry price-like heuristic candidates**, and every record is `review=programmatic`, `human_review=none`. They cannot satisfy "≥1000 real handwritten invoice samples with independent ground truth".
5. A public HF search found a **6,690-page synthetic Persian invoice** dataset with exact HTML labels, but its README says it is **not** an OCR evaluation benchmark and should be assessed on independent real pages; it is **not handwritten**, **not real**, and declares **no license**. It cannot fill the gap and was not downloaded.
6. **Verdict: BLOCKED.** The target is 0/1000 real handwritten invoices and 0/1000 independently verified invoice ground-truth documents. A bounded auxiliary test of public handwritten **notes/digits** would be `PARTIAL` only for handwriting-relevance smoke testing, not for invoice extraction claims.
7. Required next action is **owner data intake** under a written consent/licence + independent double-annotation protocol (see §6–§7). Without it, any claim that the pipeline was evaluated on 1000 real handwritten invoice samples would be unsupported.

---

## 1. Audit questions and verdicts

| Question | Verdict | Evidence |
|---|---|---|
| Owner handwritten invoice images found | **NO — 0 files** | Filesystem, attachment, and git-history searches in §2 |
| Owner sample archive/ZIP found | **NO — 0 archives** | Only `backend/dist/azin-proforma-api.zip` (WordPress plugin, 29 entries, no image/sample entries) and unrelated CI/release artifacts |
| Old 135 "real handwritten" images present locally | **NO — 0/171 image paths resolve** | §1.1 |
| Those 135 are invoices | **NO — 0 invoice-form samples** | Manifest `doc_type` counts: 75 notes pages + 25 sentence lines + 15 paragraph lines + 20 isolated digits |
| ≥1000 real handwritten invoice samples with independent field GT available from public sources | **NO suitable corpus found** | HF API searches + dataset cards in §4 |
| ≥1000-sample real handwritten invoice evaluation feasible today | **BLOCKED** | 0 owner samples + 0 suitable public invoices |
| Small lawful public handwritten relevance subset acquired | **NOT ACQUIRED — BLOCKED** | No lawful, domain-relevant corpus identified; the only candidates are notes/digits (mixed/NC licences) or an unlicensed synthetic invoice set; no new download made per lead freeze |
| Auxiliary handwriting smoke test possible later | **PARTIAL** (public notes/digits only; images must be re-downloaded; not invoice evidence) | 135 public note/digit references, 12 printed receipts |

### 1.1 Manifest image resolution check

```powershell
$m = Get-Content -Raw -Encoding UTF8 scripts/ocr-data/manifest.json | ConvertFrom-Json
$present = 0; $missing = 0
foreach ($s in $m.samples) {
  if (Test-Path (Join-Path '_work/ocr-data' $s.image_path)) { $present++ } else { $missing++ }
}
"present=$present missing=$missing total=$($m.samples.Count)"
```

Observed result:

```text
present=0 missing=171 total=171
_work\ocr-data              = False
_work\ocr-data\images       = False
_work\ocr-data\manifest.json = False
C:\important_mohsen         = False
```

`scripts/ocr-data/verification_report.json` recorded `"manifest": "C:\\important_mohsen\\ettehad-proforma\\_work\\ocr-data\\manifest.json"` and a passing `all_images_exist_and_match_sha_dims` check on 2026-12-24T17:59:19Z. That report is evidence the images existed on that machine at that time; it is not evidence they are present now. `scripts/ocr-data/redownload_spotcheck.json` similarly records five MR3z4 page URLs and SHA-256 matches from 2026-12-24; those files are not in the workspace.

---

## 2. Searches performed, commands, and results

All searches were run locally in `D:\myproject\ettehad-proforma` or against read-only local paths. No production credentials were used.

### 2.1 Repository and manifest

```powershell
git rev-parse --abbrev-ref HEAD
git status --short
git rev-list --all --count
git rev-list --objects --all |
  git cat-file --batch-check='%(objecttype) %(objectname) %(objectsize) %(rest)' |
  Select-String ' (.*\.(zip|rar|7z|tar|gz|jpg|jpeg|png|webp|pdf|heic|docx|xlsx))$'
git log --all --name-status -- docs/ocr
Get-ChildItem -Recurse -File -Include *.jpg,*.jpeg,*.png,*.webp,*.tif,*.tiff,*.bmp,*.heic
Get-ChildItem -Recurse -File -Include *.zip,*.7z,*.rar,*.tar,*.gz,*.tgz,*.xz
```

Results:

- Branch at start: `audit/v3.0.0-final`. Working tree already had many other agents' modified/untracked files; the auditor did not change them.
- **History:** 78 commits across all refs; **1,012 blob paths** across all history. Image/archive extensions in history: **325 PNG, 1 JPG, 8 ZIP** (plus app/source files).
  - All tracked image paths are UI screenshots, app icons/splash/brand assets, upgrade-E2E screenshots, or rendered OCR evidence; **no path under `images/gnhk`, `images/mr3z4`, `images/iam`, `images/khatt`, `images/hoda`, `images/cord`, or `images/synthetic` was ever tracked**.
  - All 8 historical ZIP paths are `backend/dist/azin-proforma-api.zip` (plugin bundles). No owner sample archive was ever committed.
  - `git log --all --name-status -- docs/ocr` shows only `HYBRID_OCR_ARCHITECTURE.md`, `OCR_ENGINE_BENCHMARK.md`, `OCR_ERROR_ANALYSIS.md`, `OPENCODE_GO_INTEGRATION.md`, `V3_VISION_BENCHMARK.md`, and benchmark evidence. `GROUND_TRUTH.md` and `HANDWRITTEN_DATASET_CATALOG.md` (listed as required by `DOC-OCR-1`) are **not present now and were never added in the 78-commit history**.
- **Current repo image inventory:** 239 image files (233 PNG, 6 JPG). By folder: 159 `docs/screenshots`, 10 upgrade-E2E screenshots, 4+4 rendered OCR evidence in `docs/ocr/evidence/v3-benchmark/images` and `.../v3-adversarial/images`, and the rest app icons/mipmaps/brand/splash/test assets. **No handwritten or invoice sample images.**
- **Current repo ZIP inventory:** `backend/dist/azin-proforma-api.zip` only (276,563 bytes, 29 entries: plugin PHP, catalogs, size data). No images, handwritten notes, or invoice samples inside. `D:\myproject\ettehad-proforma\_work` currently contains only `final-audit`, `pdf-lab`, and `v4-bench`; **`_work\ocr-data` does not exist**.

### 2.2 Likely filesystem locations

```powershell
Test-Path 'C:\important_mohsen'
Get-ChildItem -Force C:\Users\mohsen\Desktop, C:\Users\mohsen\Downloads, C:\Users\mohsen\Documents, C:\Users\mohsen\Pictures, C:\Users\mohsen\OneDrive
Get-ChildItem -Force D:\myproject
```

Results:

| Location | Observed at top level | Owner invoice samples? |
|---|---|---|
| `C:\important_mohsen` | **Path absent** | No — historical manifest root is gone |
| `C:\Users\mohsen\Desktop` | 20 files + 7 folders; `Desktop\azin` holds 20 product JPGs, research markdown, HTML previews; unrelated Loleomdeh/SEO material | **No invoices** |
| `C:\Users\mohsen\Downloads` | 21 files + `Telegram Desktop`; PDFs are unrelated contracts; installers; one `Telegram Desktop\dekolife-platform-main.zip`; 198 files in Telegram Desktop (105 JPG, 36 TXT, 27 MD, 1 PDF, 1 ZIP) | **No Azin/ettehad invoice sample ZIP or handwritten invoice files** |
| `C:\Users\mohsen\Documents` | 4 files + 12 folders; unrelated PDFs, `Default Project.rar`, `newpipe` images/CSV, personal `mohsen-1405-06-06.pdf` | **No invoices** |
| `C:\Users\mohsen\Pictures` | 2 folders; only `Screenshots\Screenshot 2026-09-17 150949.png` + AnyDesk | **No** |
| `C:\Users\mohsen\OneDrive` | `desktop.ini` only | **No** |
| `D:\myproject` | Azin release/CI artifacts, other projects (`Trade`, `REsearch`, `ai-web`, `wpcc`, etc.) | **No owner invoice sample archive** |
| `D:\myproject\azin-deliverables` | `azin-proforma-*.apk/.aab`, CI zips, upgrade-E2E evidence (screenshots/logs/APK snapshots), `_audit_tmp` tools | **No invoice samples** |
| `D:\myproject\_work` | `v3-vision-raw`, `v3-adversarial-chrome-profile`, logs | **No invoice samples** |
| `D:\davoodi\mohsen.zip` (3.97 GB) | Unrelated workspace backup (contract-review/restaurant/storefront work); **not opened** | Not searched — unrelated project/personal archive, privacy/size out of scope |
| Other `D:\` project folders (`backups`, `Final`, `office`, etc.) | Not Azin/ettehad-associated; not opened | Not searched — not a likely Azin sample location |

### 2.3 Recursive filename search

A Python `os.walk` scan searched **111,341 files** across `D:\myproject`, Desktop, Downloads, Documents, Pictures, and OneDrive (pruning `node_modules`, `.git`, `build`, `.dart_tool`, browser profiles, Android SDK, `.venv`, CI release extraction, and temporary audit folders) for names matching:

```text
invoice|proforma|faktur|factor|فاکتور|پیش.?فاکتور|دست.?نویس|handwrit|hand.?written|رسید|receipt|سفارش|نمونه|sample
```

Result: **421 filename hits**, none an owner-provided handwritten invoice sample or sample archive. Hits included:

- source code/test names (`invoice_parser.dart`, `invoice_pdf_service.dart`, `class-azin-invoices.php`, `test_sample.py` in vendored Python packages, `factory.py`, etc.);
- rendered synthetic test fixtures (`docs/ocr/evidence/v3-*/images/*invoice*.png`, `scripts/ocr-lab/gt/*synthetic-invoice*.json`);
- Azin release artifacts (`azin-proforma-3.0.0-arm64.apk/.aab`, CI ZIPs, APK snapshots);
- 8 analysis JSONs from the v3/v4 vision probes in `D:\myproject\_work\v3-vision-raw` and `D:\myproject\_work\v4-vision-raw`.

### 2.4 ZIP / archive inventory

| Archive | Location | Content/result |
|---|---|---|
| `backend/dist/azin-proforma-api.zip` | repo | WordPress plugin bundle, 29 entries, no images/samples |
| `D:\myproject\azin-deliverables\ci-*.zip`, `release-dryrun-*.zip`, `v3-upgrade-e2e-evidence-*.zip`, `upgrade-e2e-*.zip` | release/CI evidence | APK/AAB/screenshots/logs — no handwritten invoice samples |
| `D:\myproject\Telegram Desktop\dekolife-platform-main.zip` | Downloads | unrelated platform source ZIP |
| `D:\myproject\instagram.zip`, `Trade.zip` | project root | unrelated projects |
| `D:\davoodi\mohsen.zip` (3.97 GB) | unrelated workspace | not opened |

### 2.5 DSH attachment/session/upload locations

DeepSeek Harness app data: `C:\Users\mohsen\.dsh`.

```powershell
# every attachment file at 2026-12-28 20:17–20:40 was read for magic bytes
# (435 PNG + 107 JPEG = 542 files; none ZIP/PDF/Office; total 137.14 MB)
# 128 files dated 2026-12-01/02 were rendered into contact sheets and inspected visually
```

Findings:

- `.dsh\attachments\v1\objects`: **542–543 image files at 20:17–20:40**, all PNG/JPEG by magic bytes; **0 ZIP, 0 PDF, 0 Office, 0 other**. The count grew to **590 (471 PNG + 119 JPEG) by 21:20** because this audit's own session and other agents were still writing screenshots. Only SHA-256-like names exist; there is no original filename metadata.
- **Pre-existing images (128 total: 77 on 2026-12-01, 51 on 2026-12-02)** were reviewed on contact sheets. They are: Persian **printed** pipe/fitting price lists and catalog pages (Pars/Pishtaz-style tables), product photographs, website and mobile-app screenshots, social/chat screenshots, and Xiaomi store price-list renders. **Zero handwritten invoices, zero handwritten order forms, zero handwritten price lists.** These appear to be owner/session business assets, not customer data; none were copied into the repository or treated as benchmark samples.
- **2026-12-28 images** are audit-run UI/web screenshots and rendered synthetic OCR fixtures. None carried camera EXIF `Make`/`Model`; no camera-photo-like images were found. They were not counted as owner samples.
- `.dsh\sessions` contains 437 `.zstd` session files (not decoded for customer data; no image files); `.dsh\storages` has no sample store; `C:\important_mohsen` is absent.

**Conclusion for attachments:** the only owner/session images discoverable are **printed price lists, product photos, and screenshots**, not handwritten invoice samples. They are not a substitute for the requested benchmark.

### 2.6 Public dataset search method

The `web_search` tool was unavailable (HTTP 402, insufficient balance). Public dataset discovery was therefore done through the Hugging Face API and dataset READMEs (read-only, no data download):

```text
https://huggingface.co/api/datasets?search=persian%20invoice&limit=20
https://huggingface.co/api/datasets?search=handwritten%20invoice&limit=20        -> []
https://huggingface.co/api/datasets?search=persian%20receipt&limit=30            -> []
https://huggingface.co/api/datasets?search=farsi%20handwriting&limit=30          -> []
https://huggingface.co/api/datasets?search=persian%20handwriting&limit=30
https://huggingface.co/api/datasets?search=handwriting%20form&limit=30
https://huggingface.co/api/datasets/Reza2kn/persian-invoice-tables-synthetic-scanned-20261017
```

Limitation: this is not an exhaustive search of Kaggle, GitHub, academic portals, or non-HF providers. No other public dataset was cited by the repository evidence files. A deeper licensed-data search should be done only if the owner wants to pursue a public-data route.

---

## 3. What was actually found (sample inventory)

### 3.1 Real/usable samples found locally

| Category | Count | Where | Usable as invoice benchmark? |
|---|---|---|---|
| Owner handwritten invoice photos/scans | **0** | — | — |
| Owner handwritten order forms / price slips | **0** | — | — |
| Owner-provided printed price-list/catalog images | **Not individually counted** — a visually reviewed subset of the 128 pre-existing attachments (files have hash-only names) | `.dsh\attachments\v1\objects` (2026-12-01/02) | **No** — printed price lists/catalog pages, not invoices, not handwritten, not in repo, rights/privacy not cleared |
| Product photos / website / chat screenshots | remainder of the 128 pre-existing attachments | `.dsh\attachments` | No |
| Old public benchmark images (any source) | **0/171 present** | manifest paths under missing `_work/ocr-data` | No (absent) |
| Rendered synthetic invoice/OCR fixtures in repo | **8 PNG/JPG** in `docs/ocr/evidence/v3-benchmark/images` (4) and `docs/ocr/evidence/v3-adversarial/images` (4) | repo | **No** — rendered HTML/synthetic or degraded synthetic; not real handwriting |
| App/UI screenshots in repo | 159 + 10 upgrade-E2E + other assets | repo | No |
| Old public benchmark images *referenced* (not present) | 171 = 135 handwritten notes/digits + 12 printed receipts + 24 synthetic stress | manifest only | **No for invoices**; notes/digits only; see §3.2 |

### 3.2 Old 171-sample public benchmark — reference inventory

Source: `scripts/ocr-data/manifest.json`, `scripts/ocr-data/manifest_summary.json`, `scripts/ocr-data/verification_report.json` (generated 2026-12-24).

| Group | Count | Source breakdown | What it actually is |
|---|---:|---|---|
| Real handwritten (counted toward real) | 135 | GNHK 40, MR3z4 35, IAM 25, KHATT 15, HODA 20 | 75 handwritten note pages, 25 handwritten sentence lines, 15 handwritten paragraph lines, 20 isolated 32×32 Persian digit crops |
| Printed auxiliary | 12 | CORD 12 | Printed Korean/English receipts; **not handwritten** |
| Synthetic stress | 24 | project generator | Rendered synthetic invoices/notes and degraded variants; **not real** |
| **Total** | **171** | | |

Real-handwritten splits: **train 61 / dev 23 / test 51**; doc types are `handwritten_notes_page`, `handwritten_sentence_line`, `handwritten_paragraph_line`, `isolated_digit` only. Language mix (whole manifest): en 81, fa 63, ar 15, ko+en 12. Real-handwritten language mix: en 65, fa 55, ar 15.

Numeric fields on real handwritten (135): `gt_numbers` 69, `gt_prices` 13, `gt_codes` 21, `gt_units` 33; 361 numeric tokens total. These are regex/structured parses; `gt_prices` on real handwriting are **price-like heuristic candidates, not semantically verified prices** (`review=programmatic`, `human_review=none`).

**Conclusion:** this is a public **handwriting-notes/digits** benchmark, not an invoice benchmark. It has no seller/buyer fields, no line-item table annotations, no quantity/unit-price/line-total/tax/discount/grand-total ground truth, and no human double annotation.

### 3.3 Dataset provenance and licences recorded in the old manifest

| Source | Dataset / upstream | Selected | What it is | Licence as recorded | Commercial/evaluation suitability |
|---|---|---:|---|---|---|
| GNHK | `radhakrishnadeshpande/gnhk-pagelevel`; GNHK (GoodNotes), ICDAR 2021 | 40 pages | English handwritten notes in the wild; word annotations | **CC-BY-4.0** (upstream + mirror) | Lawful with attribution, but **English notes**, not Persian invoices |
| MR3z4 | `MR3z4/persian-handwriting-ocr` | 35 pages | Real Persian handwritten course-note pages, word-level bboxes; 1,115 pages / 216,202 word annotations total | **CC-BY-NC-SA-4.0** — non-commercial + share-alike | **Not for commercial product use** without owner/legal decision; not invoices |
| IAM | `Teklia/IAM-line` | 25 lines | English handwritten sentence lines | **MIT on HF card, upstream IAM is non-commercial research only — conflict flagged** in manifest | Treat research-only; not invoices |
| KHATT | `ahmedheakl/arocrbench_khatt` | 15 lines | Arabic handwritten paragraph lines (200-line subset) | **MIT on mirror card, upstream academic/research only — conflict flagged** | Treat research-only; not Persian invoices |
| HODA | `Azadeh/HodaDataset` | 20 digit crops | Isolated 32×32 Persian handwritten digits | **MIT card; upstream terms not independently verified** | Digits only; not invoices |
| CORD | `naver-clova-ix/cord-v2` | 12 receipts | **Printed** Korean/English receipts | **CC-BY-4.0** | Not handwritten; not invoices of the Azin type |
| Synthetic | `synthetic:azin-proforma-ocr-stress-v1` | 24 images | Project-rendered invoices/notes + degradations | Project-generated images CC0-1.0; fonts not redistributed | Synthetic only; **not real handwriting** |

Recorded dataset revisions exist in `manifest.json` (`gnhk 0189a76a…`, `mr3z4 591b05c9…`, `iam fbdad975…`, `khatt 0535f85e…`, `hoda 7e546273…`, `cord 7f0115a4…`).

---

## 4. Public options evaluated (not obtained)

### 4.1 Directly relevant public options

| Candidate | Content and counts | Handwritten? | Real? | Licence / provenance | Suitability |
|---|---|---|---|---|---|
| **`Reza2kn/persian-invoice-tables-synthetic-scanned-20261017`** | 6,690 generated Persian invoice pages; 73,567 item rows; 6–16 rows/page; 9 HTML tables; exact HTML table labels, structured numeric source, scan transform; scan profiles: light 1,665 / moderate 3,297 / heavy 1,728; revision `85e22c7990f8ea19f1290dcd74c31069387c12fe` | **No — browser-rendered printed-style pages with scan effects** | **No** — “contains no source scans or real invoice IDs” | **No licence declared** in README or cardData at audit time (no `license:` field) | **Not usable as real-handwritten evidence; not clearly licensed.** README explicitly says it is “intended for training and robustness experiments, not as a Persian OCR evaluation benchmark” and “No evaluation split is provided; users should assess on independent real pages.” Could be an auxiliary synthetic robustness set only after written licence clearance; cannot count toward 1000 real samples |
| **`Reza2kn/persian-handwriting-pages-369k`** (and `…-3.69m`) | 369,000 / 3,690,000 synthetic full pages composed from labelled **real** Persian handwriting crops; two columns: `image`, `label`; no invoice fields | Source crops real, **pages synthetic/composed** | No (composed) | HF card tags `cc-by-sa-3.0` + `gfdl`; README not retrieved before timeout — **verify source-crop licence** before any use | Auxiliary Persian-handwriting pretraining/smoke only; **not invoices**, no field GT; not counted as real samples |
| **`MR3z4/persian-handwriting-ocr`** | 1,115 real Persian handwritten course-note pages; 216,202 word annotations | Yes | Yes | **CC-BY-NC-SA-4.0** (non-commercial, share-alike) | Closest real Persian page-handwriting data found, but **not invoices** and **not for commercial use**. Old manifest already uses 35 pages as research reference; no new download |

### 4.2 Other public references already in the manifest

- **GNHK (CC-BY-4.0)** — English handwritten notes; lawful but not Persian and not invoices. Would be the cleanest small auxiliary subset if a lawful public handwriting smoke set is wanted (needs attribution).
- **HODA (MIT card)** — Persian isolated digits; useful only for digit-recognition smoke, not layout/fields/invoices; upstream terms should be independently confirmed.
- **CORD (CC-BY-4.0)** — printed receipts; not handwritten; useful only as printed receipt/table auxiliary.
- **IAM / KHATT** — research-only upstream conflicts; not recommended for the commercial product without legal review.

### 4.3 Search conclusion

**No public dataset of real handwritten Persian invoices with item/price ground truth was found.** Searches for “handwritten invoice” and “Persian receipt” returned no datasets. The only invoice-specific Persian dataset is synthetic, unlicensed, and explicitly not an evaluation benchmark. The only real Persian handwriting corpus is non-commercial notes. Therefore public data cannot lift the `BLOCKED` verdict.

---

## 5. 1000-sample feasibility verdict

**Verdict: `BLOCKED`.**

### 5.1 Counts against the target

| Requirement | Available now | Required | Gap |
|---|---:|---:|---:|
| Real handwritten invoice documents (owner or public) | **0** | ≥1,000 | **−1,000** |
| Real handwritten note/digit images (old public manifest, images absent) | 135 referenced, 0 present | (not invoice evidence) | terminal for invoice target |
| Documents with independent human-verified invoice field GT | **0** | ≥1,000 | **−1,000** |
| Old-manifest docs with *some* programmatic numeric GT (notes/digits) | 69/135 numbers; 13/135 price-like only | — | insufficient and not invoice-specific |
| Owner-provided archive/ZIP candidates | **0** | ≥1 | **−1** |

### 5.2 Why this is not “PARTIAL” for the invoice target

- **Counting notes/digits as invoices would be false.** The 135 old-manifest items contain 0 invoice forms; 20 are 32×32 digit crops and 75 are free-form notes pages. They test handwriting OCR at best, not item rows, catalog codes, units, prices, discounts, tax, or totals.
- **Synthetic invoice pages do not satisfy “real handwritten”.** They are generated/printed-style images; even the 6,690-page candidate says to validate on independent real pages and calls itself not an evaluation benchmark.
- **Old meeting of ≥100 public notes/digits does not meet ≥1000 handwritten invoices.** The documented owner requirement in `docs/requirements/RECEIVED_DIRECTIVES.md` (HW-1) was actually **≥100 real independent handwritten samples from public sources**, including form/invoice variety; `MASTER_PROMPT_V2.md` also says ≥100. The new mission's ≥1000 target is 10× the recorded baseline and has **no supporting corpus** in the repo. This scope change should be confirmed with the owner.
- **Images are not even locally available for the 135.** Any public-notes smoke test would require re-downloading under the recorded licences (and NR/NR conflicts for MR3z4/IAM/KHATT need a decision).

### 5.3 What would change the verdict

`AVAILABLE` requires: ≥1,000 real handwritten invoice/order documents, written use rights, independent double-annotated field ground truth, and a frozen test split. A `PARTIAL` status for *handwriting OCR relevance* could be claimed only for the old 135 public notes/digits **after re-download**, clearly labelled as non-invoice, non-commercial/research where applicable; it must not be reported as invoice accuracy.

---

## 6. Required owner inputs

Owner action is mandatory before any 1000-sample claim. Minimum package:

1. **Rights and consent**
   - Written permission to use the supplied images for internal OCR/AI evaluation and, if intended, model training/benchmarking; state whether derivative models may be commercialised.
   - Source/provenance of each batch (who photographed it, when, which business, any third-party rights).
   - Anonymisation/redaction instructions and a lawful basis for any personal data. Prefer **fully synthetic or owner-owned** order forms if customer data cannot be de-identified.
   - Separate written approval before sending any image or extracted text to external AI providers (per `SEC-OCR-1`).
2. **Sample volume and split**
   - **≥1,000 distinct real handwritten invoice/order documents held out for final testing** (the target), plus a separate development set (recommend 200–500) and, if fine-tuning is planned, a training set. Do not reuse the test documents for tuning or prompt iteration.
   - If 1,000 is the total collection rather than the test size, the final claim must be downgraded to the actual sealed test size; at 135 samples a 95% accuracy has a roughly ±3.7 pp confidence half-width, versus roughly ±1.4 pp at n=1,000.
   - Split by document and by writer/source to prevent leakage; no near-duplicate pages across splits.
3. **Diversity quotas (minimum)**
   - Multiple writers; Persian handwriting (and where relevant Latin digits/codes), doctor-slip/market-note/form styles; printed pre-printed forms with handwritten fills; official invoice books, carbon copies, notebook pages.
   - Capture conditions: phone photos and flatbed scans; perspective/rotation, shadows, blur, low light, JPEG artefacts, paper colours; 1–5 item rows and 15+ rows; crowded/crossed-out/corrected lines; multi-page/continued orders.
   - Content coverage: pipe/fitting item names and catalog codes, sizes/units, quantities, unit prices, line totals, discounts, tax/shipping, totals, handwriting vs printed distinction.
4. **Independent ground truth**
   - Two independent human annotators per document (not the OCR/AI vendor, not outputs of any OCR/model, not the prompt author); adjudication by a third reviewer or documented reconciliation.
   - Field schema: document ID, page, item lines (name as written, catalog code, qty, unit, unit price, line total), discount, tax, shipping, grand total, handwritten/printed flags, legibility/uncertain flags, and an "unreadable" option.
   - Blind re-check of ≥10% of GT and ≥10% of adjudications; log inter-annotator agreement. Freeze GT with SHA-256, version, and change log before model evaluation.
   - Preserve original images and GT separately; store only hashes/metadata in git; keep source images in access-controlled storage.
5. **Operational**
   - A named owner for data delivery, privacy/redaction decisions, and licence questions; delivery format (folder + manifest with SHA-256); retention/deletion requirements; whether failed OCR outputs may be kept for error analysis.

**If owner samples do not exist**, the only honest alternatives are: (a) owner commissions/creates synthetic or consented mock documents with a known writer and GT; or (b) the programme explicitly funds licensed data collection. Public notes/digits and synthetic PDFs must not be presented as real handwritten invoices.

---

## 7. Safe test design for real handwritten invoice samples

### 7.1 Intake and privacy gate

- Written consent/licence on file before any work; data-protection review; redact customer names, phone numbers, addresses, national IDs, bank/card numbers, signatures, and any unrelated notes; assign `doc_id` plus random study ID; store originals in an encrypted, access-controlled location, never in public git.
- Record SHA-256, file type, dimensions, page count, source batch, writer ID (or anonymous writer code), capture device, date, consent scope, redaction status.
- Do not send images to external OCR/AI vendors without explicit written approval; log any approved transfer and provider retention settings. Default to local OCR.
- Keep public/public-notes and synthetic data in separate manifests from the owner invoice corpora. No mixing in headline metrics.

### 7.2 Ground-truth protocol (independent)

- Annotation on the **original image**, unassisted by OCR/model output; two annotators, then adjudication; disagreements and "unreadable" preserved, not silently overwritten.
- Double-entry for all invoice fields and totals; do not accept inferred totals as GT — record what is written, and only separately compute arithmetic consistency.
- Verify arithmetic consistency as a data-quality flag, not as a replacement for reading the image.
- Blind QA of ≥10%; freeze the adjudicated GT with a version hash; any later correction creates a new GT version and requires re-running all comparisons.
- Split at document + writer level (e.g., 80/10/10 or a held-out sealed test) before any tuning; no document-family leakage.

### 7.3 Evaluation matrix

| Phase | Data | Purpose | Rule |
|---|---|---|---|
| A. Smoke | 20–30 owner invoices with independent GT | Pipeline sanity, failure taxonomy, annotation-schema dry run | Results are smoke only; not final claims |
| B. Development | 200–500 separate invoices | Prompt/model/preprocess tuning; error analysis | Never reuse in sealed test |
| C. Sealed final | **≥1,000 real handwritten invoices** with independent GT | Final acceptance | Pre-register metrics/targets; no tuning after opening; report all runs including failures |

Run each document through the full path: image → preprocess → OCR → field extraction → catalog match → price lookup → review flags → proforma/PDF → finalise. Record raw OCR text, structured fields, model/provider/version, prompt hash, latency, token/cost where applicable, and confidence.

### 7.4 Metrics and acceptance

Headline metrics (all on sealed real handwritten invoices, with 95% Wilson confidence intervals):

- **Amount correctness:** exact match after normalisation for line-level and document-total amounts; digit-level CER for amounts; report Persian vs Latin digits separately. Owner directive P1-6 target: ≥95% amounts fully correct; report the observed value and interval, never a point estimate alone.
- **Field accuracy:** item name/description, catalog code, quantity, unit, unit price, line total, discount, tax, shipping, grand total — exact match, normalised fuzzy match, and F1 for item-line extraction (precision/recall).
- **Document success:** % of documents where *all critical fields* (code where present, quantity, unit price, line total, grand total) are exactly correct.
- **Safety:** rate of unflagged fabricated items/prices (must be 0 for acceptance); rate of outputs traced to the source image and catalog; recall of `needs_review` on wrong/uncertain rows; false-review rate on correct rows.
- **Table/structure:** row-count exactness, row assignment accuracy; handwriting vs printed discrimination accuracy.
- **Operational:** median/p95 latency, cost per invoice, human correction time, end-to-end success through PDF.
- **Stratified results:** by digit script, handwriting/print mix, legibility, number of rows, discount/tax/shipping presence, capture quality, writer, form type. Report worst-slice accuracy, not only the average.
- **Acceptance rule:** no "≥1000 real handwritten invoices validated" statement unless the sealed test contains ≥1,000 qualifying real documents with independent GT and all exclusions are listed. Synthetic/notes/digits results appear only in a separate section; include failures, not only best runs.

### 7.5 Error analysis and reporting

- Publish a failure taxonomy (misread Persian digits, decimal/thousands separators, unit vs quantity, ambiguous catalog codes, wrong row association, hallucinated item/price, missed discount/tax, crossed-out lines, blur/rotation, unsupported layout).
- Keep raw outputs and per-document scores for audit; sample redacted image/GT/output triples for the report; never include unredacted customer data.
- Include a "not tested / blocked" register. Until owner data arrives, the only defensible status is:
  - Public notes/digits: **not invoice evidence** (currently 0 images on disk).
  - Real invoice handwriting: **0 samples, 0 GT, BLOCKED**.
  - Synthetic-only results: allowed as synthetic robustness evidence, clearly labelled.

---

## 8. Evidence file

`docs/ocr/evidence/v4-handwriting/README.md` records the `BLOCKED` status, zero acquired files, the licences/provenance of the datasets reviewed, and the rule that notes/digits are not invoices. No images were placed there (nothing lawful and suitable was obtained in this pass, and the lead directed no further downloads).

## 9. Immediate recommended actions

1. Tell the owner/reconstruction sponsor: **0 owner samples and 0 real invoice samples were found; ≥1000-sample real handwritten invoice testing is BLOCKED.**
2. Request the owner data package described in §6; if unavailable, formally agree a fallback claim (public notes/digits smoke only, or synthetic-only robustness) and label it accordingly.
3. Obtain a written licence decision for any public dataset before use:
   - MR3z4 (NC): not for commercial use.
   - Reza2kn synthetic invoices: no licence declared; not an evaluation benchmark; needs creator permission and is still not real/handwritten.
   - GNHK (CC-BY-4.0) / HODA (MIT card) / CORD (CC-BY-4.0): only lawful auxiliary candidates for notes/digits/printed receipts, with attribution.
4. If owner approves a small public auxiliary subset, download only a bounded set (e.g., 3–5 GNHK pages, 5–10 HODA digit crops), record SHA-256, licence, revision, and keep it under `docs/ocr/evidence/v4-handwriting/` in a clearly labelled `auxiliary-notes-digits/` folder — never report it as invoice testing.
5. Do not start OCR/provider comparisons on real invoices until §6 consent, redaction, GT freeze, and split rules are in place.

---

### Appendix A — manifest/evidence files inspected

- `scripts/ocr-data/manifest.json` (171 samples; image_paths, counts, sources, licences, GT, review fields)
- `scripts/ocr-data/manifest_summary.json` (counts, diversity, selection, sources, GT notes)
- `scripts/ocr-data/verification_report.json` (historical 2026-12-24 image/SHA/dim verification; manifest path `C:\important_mohsen\...`)
- `scripts/ocr-data/redownload_spotcheck.json` (5 MR3z4 re-download hashes from 2026-12-24)
- `scripts/ocr-data/real_selection.json`
- `scripts/ocr-data/evidence/` — dataset card snapshots, READMEs, MR3z4 licence, GNHK/IAM/KHATT/CORD READMEs
- `docs/ocr/*.md` — engine benchmark, error analysis, hybrid architecture, OpenCode integration, v3 vision benchmark
- `docs/requirements/RECEIVED_DIRECTIVES.md` (HW-1 ≥100 real public handwritten; P1-6 ≥95% amounts; OCR-1/2; SEC-OCR-1; DOC-OCR-1)
- `docs/requirements/MASTER_PROMPT_V2.md` (≥100 handwritten public samples; synthetic reported separately)
- `docs/project-management/BLOCKER_REGISTER.md` (BLOCKER-010: handwriting benchmark/quota/licence block)
- `docs/project-management/AGENT_ASSIGNMENTS.md` (OCR/handwriting subagents QUOTA/partial output)
- `docs/audits/secret-scan-2026-12-25.md` (note that `.secrets`/`owner-provided-2026-12-25.json` names existed at that time; **no `.secrets` or owner-provided JSON was present in this audit**)

### Appendix B — external sources consulted

- Hugging Face dataset API search results (2026-12-28): `persian invoice`, `handwritten invoice` (empty), `persian receipt` (empty), `farsi handwriting` (empty), `persian handwriting`, `handwriting form`.
- [`Reza2kn/persian-invoice-tables-synthetic-scanned-20261017`](https://huggingface.co/datasets/Reza2kn/persian-invoice-tables-synthetic-scanned-20261017) — README and `qa_manifest.json` (6,690 pages; 73,567 rows; no licence field; explicit "not as a Persian OCR evaluation benchmark"; "no source scans or real invoice IDs"; no evaluation split).
- [`Reza2kn/persian-handwriting-pages-369k`](https://huggingface.co/datasets/Reza2kn/persian-handwriting-pages-369k) — API card (369,000 synthetic composed pages; tags `cc-by-sa-3.0`/`gfdl`) and [`…-3.69m`](https://huggingface.co/datasets/Reza2kn/persian-handwriting-pages-3.69m).
- [`MR3z4/persian-handwriting-ocr`](https://huggingface.co/datasets/MR3z4/persian-handwriting-ocr) — local evidence README/licence (1,115 pages; 216,202 word annotations; CC-BY-NC-SA-4.0).
- Global non-HF web search was unavailable (`web_search` HTTP 402), so this is not an exhaustive survey of all public/academic datasets.

### Appendix C — audit hygiene

- No production endpoint or credential was used.
- No commit, push, branch switch, or stash was performed by this auditor.
- Only `docs/reconstruction/DATASET_AND_SAMPLES_AUDIT.md` and `docs/ocr/evidence/v4-handwriting/README.md` were created by this audit. Temporary inspection scripts/contact sheets were written under `%TEMP%\dataset-audit` and are not part of the repository.
- No real customer data was used; no fabricated samples, no synthetic data relabelled as real, no notes/digits relabelled as invoices.
