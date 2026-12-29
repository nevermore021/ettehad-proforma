# V4 PDF generation — 53 scenarios + edge regressions

**Date:** 2026-12-29 (Asia/Tehran) · **Branch:** `feature/v4-scan-reconstruction`
**Service under test:** `app/lib/core/services/invoice_pdf_service.dart` (real
`InvoicePdfService.build`/`save`; no mocked PDF generation)
**Tests:** `app/test/v4_pdf_scenarios_test.dart` (+ `v4_pdf_scenario_helpers.dart`)
**Local evidence:** [`evidence/local_v4_pdf_tests.log`](evidence/local_v4_pdf_tests.log)

## Final result

```
flutter test --no-pub --concurrency=1 --reporter expanded test/v4_pdf_scenarios_test.dart
03:50 +64: All tests passed!
```

- **64/64 tests passed** (53 data-driven scenario tests + 11 catalogue,
  determinism, helper, save-path and opt-in guard tests).
- Every scenario invokes the real PDF builder and parses the output with
  Syncfusion; assertions cover exact page count, A4 pages, embedded Vazirmatn
  TrueType programs, headers/footers/page numbers, row integrity and verifiable
  text content.
- The suite was run locally with `--concurrency=1` because four agents running
  Flutter suites concurrently exhausted the 8 GB host (one earlier PDF run was
  killed; nothing from it is reported as passing). The CI run is recorded in
  `RELEASE_APPROVAL_V4.md`.

## Scenario coverage (53 distinct scenarios)

The catalogue is validated by the test `catalogue has >=50 distinct scenarios
covering the required areas` (unique ids/titles and calibrated exact page
counts). Areas:

| Area | Examples covered |
|---|---|
| Pagination | 1, 2, 10, 25, 40, 80, 150 and 500 rows; repeating table header; page numbers; row/spec/code integrity; summary placement; footer-only final page at 80 rows |
| Long content | 800-char description, 400-char spec, 320/321-char notes, all cells at ceilings, 5000-char multi-paragraph notes; multiline table cells and multiline buyer address (previously crashing regressions) |
| Totals | 0%, 8.25% (two-decimal), 100% tax; amount and percent discounts; discount clamped to subtotal; shipping only; combined adjustments; max Toman value; zero-price enquiry row; negative values; inconsistent stored snapshot printed verbatim |
| Metadata / snapshot | full price-list snapshot with source hash and verify URL; token-only URL; self-contained payload; Jalali/numeric metadata; active source; partial/legacy snapshot; seller override |
| Buyer / brand / currency | mixed RTL/LTR buyer card; missing buyer fields; empty brand; explicit IRT vs IRR labels (amount never converted) |
| State / revision | draft; issued+locked; archived revision 2; archived revision across multiple pages |
| Text | Arabic-Indic digits; quotes/ampersand/angle brackets/percent/×/°/parentheses; ZWNJ; mixed Persian/Latin item lines |
| Items | empty description/unit fallback; all details cells; duplicate descriptions kept (no dedupe) |
| QR | token without persisted id; empty verify_url fallback; verification payload stability |

Other tests: deterministic snapshot (volatile CreationDate/ID masked only),
wall-clock independence, QR payload stability, pure currency/tax helper tests,
ASCII-safe `save()` paths, nested-directory save, and an **opt-in** maxPages
guard test (`AZIN_V4_GUARD=1`, not run by the default suite).

## Real defects found and fixed (production service)

These were reproduced by tests against the real service before fixes:

1. **HIGH — multiline item note crashed PDF generation.** A 319-char note
   containing 160 newlines grew an atomic table row across the pdf package's
   300-page guard and threw `PdfTooBigPageException` after several seconds.
   The editor/backend accept multiline notes. **Fix:** `_clip()` now collapses
   every whitespace run (including newlines) to one space and enforces the
   character ceiling without splitting a UTF-16 surrogate pair; all table cell
   fields and bounded buyer fields use it. A 160-newline note now builds
   normally. Regression tests: `newline-table-cells`, `notes-5000-multiline`,
   `note-321-clipped`, `max-all-fields`.
2. **HIGH — long multiline buyer address crashed PDF generation.** A
   2000-char/300-line address is accepted by the backend but exceeded page
   height in the unsplittable buyer/document row (`PdfException: Widget won't
   fit into the page`). **Fix:** buyer name/phone/address (and item unit) are
   flattened and bounded for display (`maxCustomerNameChars=190`,
   `maxCustomerPhoneChars=60`, `maxCustomerAddressChars=400`,
   `maxUnitChars=50`); the stored invoice snapshot keeps the complete values.
   Regression tests: `newline-address-collapsed`, `buyer-full-bidi`.
3. **LOW — invoice currency was ignored by the PDF.** The service hardcoded
   تومان/IRT even for an IRR invoice. **Fix:** `currencyLabels()` now selects
   ریال/IRR or تومان/IRT from `invoice.currency` and uses it in table summary
   labels and the Latin total; amounts are never converted. Backend issuance
   still forces IRT today (the app/draft currency path is a separate open
   item), so this is a latent-trap fix plus a tested service capability.
4. **LOW — tax-percent label disagreed with the computed amount.** The label
   used one-decimal `formatPercent` while the amount is calculated from a
   two-decimal basis-point value (8.25% showed as 8.3%). **Fix:**
   `taxPercentLabel()` prints up to two decimals consistently with
   `InvoiceTotals.normalizeTaxPercent`; tested with 8.25% and 100%.

Existing tests were not weakened; the full pre-existing
`invoice_pdf_service_test.dart` remains part of the full CI suite.

## Mixed RTL/LTR text: extraction vs visual truth

An initial version of the new suite failed 12 scenarios. Investigation found
the PDF renderer itself was correct for ordinary mixed phrases: I rendered
`rows-001.pdf` with PyMuPDF and visually verified the row shows
**«Brass Ball Valve 1/2" — Full Bore»** intact, with the Persian name on the
right. Syncfusion extraction returns mixed runs in visual/reversed order
(`Bore Full — 1/2" Valve Ball Brass`), which caused the false failures.

The test helper was corrected to:
- try an exact normalized substring first; if absent, require every normalized
  token (order-independent) — positive assertions only;
- check the repeating table header only on pages that actually contain a row
  code (a footer-only page after the table ended has no table header);
- account for a footer-only final page in the 80-row scenario (summary is on
  page 6, notes/footer on page 7; summary still appears exactly once);
- fix the 321-char note fixture so whitespace collapsing does not shorten it
  below the clipping threshold (the sentinel is now actually dropped);
- count distinctive duplicate-row tokens/codes instead of one contiguous
  phrase whose extraction order is reversed;
- for the deliberately adversarial `quotes-special-chars` row, assert the
  content pieces (`40`, `°`, `نشتی`, percent text, etc.) without requiring one
  particular bidi extraction order.

**Open visual limitation:** in the adversarial quotes row, complex
mixed-direction punctuation/units (e.g. `< 40°C`) are rendered according to
Unicode bidi as `C°40` (and percent/parentheses can reorder). Ordinary Latin
product phrases remain intact. The PDF still renders all content and no data is
lost, but exact visual ordering of math-like mixed-direction expressions is
not guaranteed. This is a pre-existing bidi limitation of the `pdf` package /
text layout, not introduced by V4; it is recorded for follow-up rather than
hidden by the token-tolerant tests.

## Other open PDF limits

- The `pdf` package's `maxPages` guard is an `assert` and is compiled out in
  release builds; the 300-page guard is not a runtime guarantee. Normal tested
  invoices (≤500 rows) stay far below it; a pathological input beyond the
  guard remains a risk. The opt-in 20k-line guard test was not run in the
  default suite (it is intentionally excluded to avoid OOM/very long runs).
- `InvoiceDraft`/backend still do not carry an IRR currency into issuance, so
  end-to-end Rial invoice issuance is not supported even though the PDF service
  now labels an IRR snapshot correctly.
- No real printer/Share/Print intent test was executed here; those are
  existing Flutter/printing paths covered by separate tests and the emulator
  E2E where applicable.
- `InvoicePdfService.maxDescriptionChars=800`, `maxSpecChars=400`,
  `maxNoteChars=320` are display ceilings; full text remains in stored data
  where the app keeps it, but values beyond those ceilings are intentionally
  ellipsized in the printed PDF.

## Commands

```powershell
cd D:\myproject\ettehad-proforma\app
$env:FLUTTER_STORAGE_BASE_URL='https://mirrors.cloud.tencent.com/flutter'
$env:PUB_HOSTED_URL='https://pub.flutter-io.cn'
C:\src\flutter-3.50.2\bin\flutter.bat test --no-pub --concurrency=1 `
  --reporter expanded test/v4_pdf_scenarios_test.dart
```

The `pdf`-rendering inspection used `AZIN_V4_PDF_DUMP=...` (test-only) and
PyMuPDF outside the app; no customer data was involved (all synthetic).
