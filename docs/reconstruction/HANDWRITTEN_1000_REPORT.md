# 1000 real handwritten invoice test — status report

**Status: BLOCKED — 0/1000 real handwritten invoice samples evaluated.**
No accuracy figure is claimed for real handwriting.

This is the concise report required by the mission; the full evidence and
search log is [`DATASET_AND_SAMPLES_AUDIT.md`](DATASET_AND_SAMPLES_AUDIT.md).

## What was required

- At least 1000 **real handwritten proforma invoices**, each with independent
  ground truth for item names, quantities, units, unit prices, row totals,
  header fields and document totals.
- First priority: all owner-provided ZIP/images/samples. If fewer than 1000
  exist, a lawful supplementary dataset with ground truth.
- Models compared on the same set, with field-level and document-level
  accuracy, JSON validity, latency, cost and manual-review rate.

## What exists and what was found

| Item | Count / result |
|---|---|
| Owner-provided handwritten invoice images | **0** |
| Owner sample ZIP/archive | **0** (only the plugin ZIP exists in the repo) |
| Old benchmark image files present locally | **0/171** (the image tree is missing) |
| Old "real handwritten" references | 135 public **notes/sentences/isolated digits**, 0 invoice forms |
| Public real handwritten Persian invoice datasets with field ground truth found | **0 suitable** |
| New samples acquired/fabricated | **0 / 0** |
| Real handwritten invoices evaluated | **0 / 1000** |

Search locations included the repository and git history, `D:\myproject`,
`Downloads`, `Desktop`, `Documents`, `Pictures`, `OneDrive`, old DSH
attachment/session storage, and the old OCR-data manifest. HF/Open public
dataset searches were performed. Details, commands, hashes and licenses are
recorded in the dataset audit.

The closest public options are not acceptable substitutes:
- GNHK/IAM/KHATT/HODA/MR3z4 are handwritten **notes, sentences, paragraphs or
  digit crops** (mixed research/non-commercial licenses), not invoices, with no
  item/price ground truth. They cannot be counted as handwritten invoices.
- CORD is 12 **printed** receipts (auxiliary only).
- Public synthetic Persian invoice sets found are generated, not real, not
  handwritten, and/or explicitly not OCR evaluation sets; they were not
  downloaded or passed off as real samples.

## Why the requirement is not waived or approximated

The user's rules forbid hiding failed samples, fabricating samples, passing
notes/digits off as invoices, and claiming unexecuted tests. The honest result
is **BLOCKED**, not PASS and not PARTIAL for the invoice target. The synthetic
benchmark (`docs/ocr/V4_MODEL_COMPARISON.md`) and production-prompt probes
(`LIVE_PROBE_REPORT.md`) support model/routing decisions on synthetic
documents only; they are **not** a substitute for this benchmark and are never
reported as handwriting accuracy.

## Required to close this gate

1. Owner or authorized provider supplies **≥1000 real handwritten invoice
   documents** (with explicit consent/legal basis and privacy redaction), or
   authorizes a lawful dataset acquisition plus annotation budget.
2. Independent ground truth: double annotation/verification per document,
   including unclear digits marked as unknown (never guessed).
3. Split by writer/document (no near-duplicate images across train/test) and
   hold out the test set; version the manifest and hashes.
4. Run the same production prompt/gateway/models on the held-out set; report
   per-field and per-document accuracy, review rate, JSON validity, latency,
   cost, and every failure. Keep all samples; no cherry-picking.
5. Record provenance, licenses, retention and consent/withdrawal.

Until those inputs exist, the acceptance target of ≥99% extraction on readable
real handwritten fields remains **unverified**. The model benchmark's 100%
on one clean synthetic invoice is not evidence for handwriting.

## What was tested instead (clearly labelled)

- 10 vision-capable models attempted on identical synthetic images; 7 produced
  scores (V4 benchmark, benchmark prompt). Three provider failures documented.
- Production-prompt live gateway probe on 1 clean synthetic invoice and 1
  degraded synthetic invoice; DeepSeek 4/4 rows correct but 2 header errors on
  clean; Gemini verifier caught them; direct Gemini 42/42 fields on clean.
- Adversarial prompt injection (7/7 blocked), duplicate rows, IRR, discount and
  arithmetic validation (see `docs/final-audit/workstreams/ai_ocr.md`).
- Automated tests for parser, gateway failover/verifier, history, UI and PDF.

All of this is necessary engineering evidence, but none of it removes the
blocker above.
