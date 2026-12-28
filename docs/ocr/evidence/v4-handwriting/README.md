# v4 Handwriting Evidence — BLOCKED

**Status:** `BLOCKED` — no lawful, suitable public handwritten-invoice subset was acquired in this audit.

**Date:** 2026-12-28
**Auditor:** dataset-auditor (task-11)
**Related report:** `docs/reconstruction/DATASET_AND_SAMPLES_AUDIT.md`

## Acquired files

| Kind | Count |
|---|---:|
| Owner-provided handwritten invoice images | **0** |
| Public handwritten invoice images | **0** |
| Public handwritten note/digit images (newly acquired) | **0** |
| Archives / sample ZIPs | **0** |
| Ground-truth JSON files | **0** |

No images, archives, or GT were copied into this folder. Nothing here should be cited as a sample count. This is a deliberate `BLOCKED` record, not an empty dataset.

## Why nothing was acquired

1. **No owner samples exist in the searched locations.** Repository, `D:\myproject`, user profile folders, DSH attachment/session storage, and git history contain 0 owner handwritten invoice images and 0 sample archives. The old manifest's 171 benchmark images are all missing locally (`0/171` paths resolve; `_work/ocr-data` and `C:\important_mohsen` do not exist).
2. **The old 135 "real handwritten" public references are notes and isolated digits, not invoices** (75 notes pages, 25 sentence lines, 15 paragraph lines, 20 isolated 32×32 Persian digit crops). Their GT is programmatic only (`human_review=none`); only 13/135 have price-like heuristic candidates. They cannot be presented as invoice tests.
3. **No public dataset of real handwritten Persian invoices with invoice-field ground truth was found.**
   - `Reza2kn/persian-invoice-tables-synthetic-scanned-20261017`: 6,690 **synthetic** Persian invoice pages (73,567 rows, exact HTML/structured labels) — **not handwritten**, contains no real scans/invoice IDs, **no licence declared**, and its README explicitly states it is **not** a Persian OCR evaluation benchmark, has no evaluation split, and users should assess on independent real pages. Not downloaded.
   - `Reza2kn/persian-handwriting-pages-369k`: 369,000 **synthetic composed** pages from real handwriting crops (tags `cc-by-sa-3.0`/`gfdl`) — not invoices, no field GT, licence of source crops not verified. Not downloaded.
   - `MR3z4/persian-handwriting-ocr`: 1,115 real Persian handwritten **course-note** pages; **CC-BY-NC-SA-4.0** (non-commercial, share-alike); not invoices and not for commercial product use. Not downloaded.
   - `GNHK` (CC-BY-4.0, English notes), `HODA` (MIT card, isolated Persian digits), `CORD` (CC-BY-4.0, printed receipts), `IAM`/`KHATT` (research-only upstream conflicts): lawful/relevant only as auxiliary notes/digits/printed-receipt smoke data, not invoices. Not downloaded.
4. **Lead directed no further large downloads and completion in this pass;** no lawful, domain-relevant small set was already available in the workspace. No files were fabricated, and existing synthetic fixtures were not relabelled.

## Licence and provenance of datasets reviewed

| Dataset | URL | Recorded licence | What it is | Why not used here |
|---|---|---|---|---|
| GNHK page-level | https://huggingface.co/datasets/radhakrishnadeshpande/gnhk-pagelevel | CC-BY-4.0 | English handwritten note pages | Not Persian, not invoices; images absent |
| MR3z4 Persian handwriting | https://huggingface.co/datasets/MR3z4/persian-handwriting-ocr | CC-BY-NC-SA-4.0 | Real Persian handwritten course-note pages (1,115 pages; 216,202 word annotations) | Non-commercial; not invoices; images absent |
| IAM-line | https://huggingface.co/datasets/Teklia/IAM-line | MIT on HF card; upstream IAM research/non-commercial — conflict | English handwritten lines | Not invoices; licence conflict |
| KHATT mirror | https://huggingface.co/datasets/ahmedheakl/arocrbench_khatt | MIT on mirror card; upstream academic/research-only — conflict | Arabic handwritten lines | Not Persian invoices; licence conflict |
| HODA | https://huggingface.co/datasets/Azadeh/HodaDataset | MIT card (upstream not independently verified) | Isolated 32×32 Persian digits | Digits only; not invoices |
| CORD v2 | https://huggingface.co/datasets/naver-clova-ix/cord-v2 | CC-BY-4.0 | Printed Korean/English receipts | Printed, not handwritten; not the Azin invoice domain |
| Persian synthetic invoice tables | https://huggingface.co/datasets/Reza2kn/persian-invoice-tables-synthetic-scanned-20261017 | **No licence field at audit time** (README/cardData) | 6,690 synthetic Persian invoice page renders + exact HTML labels | Synthetic/not handwritten; README says not an OCR evaluation benchmark; licence unclear |
| Persian handwriting pages | https://huggingface.co/datasets/Reza2kn/persian-handwriting-pages-369k | API tags `cc-by-sa-3.0`, `gfdl` (README not retrieved; verify) | 369,000 synthetic composed pages from real handwriting crops | Not invoices; synthetic pages; source-crop licence unverified |

Attribution: any later use of GNHK, CORD, HODA, MR3z4, IAM, or KHATT must carry the dataset citation/attribution required by its licence and must be reviewed for the commercial context. In particular, MR3z4 is **non-commercial**, and IAM/KHATT carry upstream research-only conflicts.

## What would make this folder populated

Owner delivery of real handwritten invoice/order samples with written use rights and independent double-annotated field ground truth, or a written licence clearance for a lawful public subset plus a separate bounded-download approval. If a small public **auxiliary** subset is later approved, store it in `auxiliary-notes-digits/` with SHA-256, revision, licence text/URL, source URLs, and a manifest that labels `handwritten=true, invoice=false, synthetic=false`, and never mix it with invoice metrics.

## Compliance statement

No real customer data was used. No samples were invented. No handwritten notes or isolated digits are presented as invoices. No image or archive was acquired or redistributed in this pass.
