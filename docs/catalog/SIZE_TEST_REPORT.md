# Size engine test report

**Azin Proforma V2 · SIZE-6 / SIZE-7 · run date 2026-12-24 (Asia/Tehran)**

## 1. Result

| Item | Result |
|---|---|
| Size-engine test suite | **69 tests, 69 passed, 0 failed** |
| Full app test suite (regression check after the additive `CatalogVariant.code` field) | **Not green at final check** — 255 passed, 2 test files failed to load in unrelated, in-progress invoice/auth work (`InvoicePdfService.latinAmount` / `mixedInvoice` missing in `invoice_pdf_service_test.dart`, compiler cascade in `auth_layout_test.dart`). An earlier checkpoint before those edits was 246/246 green. Size-engine suite remained **69/69**. |
| Command | `flutter test --no-pub test/size_engine_test.dart` (from `app/`) |
| Toolchain | Flutter 3.50.2 · Dart 3.14.2 · Windows |
| Size-engine log | `C:\important_mohsen\_work\size-engine-test.log` (workspace `_work/size-engine-test.log`) |
| Full-suite log | `C:\important_mohsen\_work\size-engine-full-suite.log` (records the final not-green state above) |
| Test source | `app/test/size_engine_test.dart` |
| Engine | `app/lib/core/services/size_engine.dart` |

The tests are pure Dart (no widgets, fonts, assets or network). Catalog
fixtures are the real **backend** files
`backend/wordpress-plugin/data/catalog.azin.json`,
`catalog.iran-ettehad.json` and `catalog.newpipe.json`; the app asset copies are
not used as fixtures. Tests fail immediately if the fixture path or counts
change, so a catalog update that changes the reference must be reviewed.

## 2. Test groups (69 tests)

| Group | Tests | What it proves |
|---|---:|---|
| parse — digits, units, fractions and Persian words | 10 | original preserved; Persian/Arabic digits; inch/cm/mm markers; decimals `.`/`٫`; fractions and mixed; Persian number words; mixed `۷ و ۱/۴`; `500 mm` length |
| parse — combos, ranges and ambiguity | 12 | `× x * در به`; `20×1/2`; ordered `25 به 20`; inch-to-combo; `1 1/2"*50`; `8*2` vs `10*4`; ranges; ambiguous `20`, `2/5`, `4*110`; brand-context resolution; thresholds |
| parse — non-dimensional catalog values and tokens | 4 | `M10`/`M10*1"`; `2b…12b`; `TF-6`, `دیجیتال 1`, `آبی`, wrench text; structured tokens/qualifiers |
| reference — counts and coverage | 11 | 987 rows; 345 brand-distinct / 306 global raw; per-brand stats; 978/978 group round-trip; 345 brand-distinct raw round-trip via `searchBySize`; DN/NPS/OD unknown; raw-20 conflict; ambiguous/range/non-dim sets; Iran label conflict; source provenance; `4*110` flags |
| matching — scope, units and no false matches | 18 | exact raw first; bare fraction; no cross-category; no numeric-similarity match; `25.4 mm`/`2.54 cm` → 1"; `63.5 mm` → Iran `2/5`; 25 mm → 1" fallback flagged; 25 mm whole Newpipe exact-first; asymmetry; brand isolation; ambiguous bare 20; combos; ordered `25*20`; `4*110`; `2/5`; `500 mm`/`50 cm`; empty + messages |
| matching — ranges, qualifiers and non-dimensional values | 8 | tee range fallback; range endpoint exact; 9 branch variants; 6 hex lengths; orientation male/female/elbow/straight; branch count `2b`; colours/models; `M10` exact only |
| CustomSize | 6 | verbatim + math equivalents + never official; Persian mixed; ambiguous selection; validation; JSON round-trip; no catalog mutation |

Command to reproduce from the workspace:

```powershell
$env:Path = 'C:\dev\flutter\flutter\bin;C:\dev\flutter\flutter\bin\cache\dart-sdk\bin;' + $env:Path
Set-Location 'C:\important_mohsen\ettehad-proforma\app'
flutter test --no-pub test/size_engine_test.dart *> 'C:\important_mohsen\_work\size-engine-test.log'
```

## 3. Per-brand report

### 3.1 Summary

| Brand | Source catalog | Categories | Variants | Distinct raw sizes | (cat, raw) groups | Matched variants | Matched raw sizes | Coverage | Ambiguous variants / raw | Custom | Needs-review variants / raw | Conflicts (cross-brand raw) | Test failures |
|---|---|---:|---:|---:|---:|---:|---:|---:|---:|---:|---:|---|---:|
| آذین لوله — Azin | `catalog.azin.json` | 55 | 269 | 74 | 265 | 269 | 74 | **100.0%** | 1 / 1 | 0 | 2 / 2 | `20` | 0 |
| ایران اتصال — Iran Ettehad | `catalog.iran-ettehad.json` | 11 | 167 | 87 | 167 | 167 | 87 | **100.0%** | 0 / 0 | 0 | 61 / 42 | `20` | 0 |
| نیوپایپ — Newpipe | `catalog.newpipe.json` | 135 | 551 | 184 | 546 | 551 | 184 | **100.0%** | 0 / 0 | 0 | 78 / 31 | `20` | 0 |
| **Total** | 3 catalogs | **201** brand-category groups | **987** | **345** brand-distinct | **978** | **987** | **345** | **100.0%** | 1 / 1 | **0** | 141 / 75 | 1 conflict raw | **0** |

Definitions:

- **Matched** = the verbatim raw size, searched in its own brand+category,
  returns **every** variant that carries it. `Coverage = matched variants ÷ variants`.
- **Distinct raw sizes** counts strings, not variants; `(cat, raw) groups` is
  the number of distinct brand+category+raw combinations (978).
- **Custom = 0** in this table: all 987 rows are official catalog rows. Customer
  custom sizes are outside the catalog and handled by `CustomSize`; the class
  and its validation/JSON tests pass, but no custom record was added to the
  reference index.
- **Needs-review** = variant status other than `parsed_from_catalog` (review
  flags); **every** row additionally has `dn/nps/od = unknown` in the model
  (tables show `n/a` for non-dimensional/thread-only values) and standard
  equivalence unconfirmed.

### 3.2 Azin (آذین لوله), 55 categories / 269 variants / 74 distinct raw sizes

- **Matched:** 269/269 variants, 74/74 distinct raw sizes, 265/265 (category,
  raw) groups; coverage **100%**. All via `searchBySize` round-trip tests.
- **Ambiguous:** 1 variant / 1 raw — `4*110` in `bushing-single` (variant
  `bushing-single-855341145`, code `855341145`). Candidates:
  `mm:101.6*mm:110` (preferred, 4 in × 110 mm) and `mm:4*mm:110` (4 mm × 110 mm);
  flags `ambiguous_unit`, `raw_missing_inch_mark_pdf_confirms`. The PDF text
  layer prints `"4*110`; the JSON raw string is kept verbatim.
- **Needs review:** 2 variants / 2 raw (`4*110`, `500 mm`). `500 mm`
  (`radiator-mount-plate-807311107`) is a length/mount dimension, not a pipe
  bore (status `needs_review`, flag `length_dimension_suspected`).
- **Standard differences:** bare `20` is 20 mm here but 20 inch in Iran Ettehad.
  Azin also has inch-thread items (`1/2"`, `3/4"`, …) and inch×mm transition
  combos (`20*1/2"` = 20 mm × 1/2 in; order matters).
- **Mixed-unit combos:** 76 variants / 16 raw carry `mixed_unit_combo`; they
  are flagged for review but remain `parsed_from_catalog` (not counted as
  needs-review). `4*110` also carries this flag.
- **Custom:** 0 catalog rows. **Range:** 0. **Non-dimensional:** 0.
- **Test errors remaining:** none. Open source question: the catalog JSON drops
  the inch mark on `4*110`; PDF confirms it (recommend owner correction or
  acceptance of the flag).

### 3.3 Iran Ettehad (ایران اتصال), 11 categories / 167 variants / 87 distinct raw sizes

- **Matched:** 167/167 variants, 87/87 raw sizes, 167/167 groups; coverage
  **100%**.
- **Ambiguous:** 0 in brand context. `2/5` is resolved to 2.5 inch by the Iran
  context; without context it is ambiguous (2.5 vs literal 0.4) by design.
- **Needs review:** 61 variants / 42 raw sizes:
  - **57 variants** in the two label-conflict categories `reducer-mm` (29) and
    `tee-mm` (28), flagged
    `category_label_conflict_category_says_mm_but_values_are_nominal_inch`;
  - **4 range variants** (`5"*1" تا 5"*4"`, `6"*1" تا 6"*5"`,
    `8"*2" تا 8"*6"`, `10"*4" تا 10"*8"`), flagged `range_envelope`;
  - overlap: none between those sets.
- **Standard differences / conflicts:** category slugs `reducer-mm` and
  `tee-mm` say millimetre, but their values (`2…10`, `2/5`, `8*2/5`, …) and
  inch-marked sibling rows are nominal-inch; treated as inch and flagged.
  Bare `20` is 20 inch here (elbow-180), unlike Azin/Newpipe’s 20 mm.
- **Decimal-slash convention:** 20 variants carry `decimal_slash_2_5` (rows
  containing `2/5`); resolved to 2.5 in, no ambiguity in this brand.
- **Custom:** 0. **Non-dimensional:** 0. **Tee ranges:** 4. **Per-row product
  codes:** none printed in the source (`variantCode` empty).
- **Test errors remaining:** none. Open source question: owner/PDF confirmation
  of `reducer-mm`/`tee-mm` labels (do not publish as mm before review).

### 3.4 Newpipe (نیوپایپ), 135 categories / 551 variants / 184 distinct raw sizes

- **Matched:** 551/551 variants, 184/184 raw sizes, 546/546 groups; coverage
  **100%**.
- **Ambiguous:** 0 in brand context. Ranges with hyphen (e.g. `9-16`) are not
  ambiguous under Newpipe context (they are mm ranges).
- **Needs review:** 78 variants / 31 raw sizes:
  - **66 non-dimensional variants / 19 raw**: 58 branch-count variants
    (`2b`…`12b`; 11 raw) and 8 model/text variants (`TF-6`, `TF-9`, `TF-34`,
    `دیجیتال 1`, `آبی`, `قرمز`, two wrench names);
  - **8 range variants** (`9-12`…`9-63`) in `foam-anti-uv` (mm envelopes);
  - **4 thread-designation variants** (`M10`, `M10*1"`, `M10*1 1/4"`,
    `M10*1 1/2"`; flag `thread_designation`). Only `M10` is
    `kind = thread`; the three combos are `combo (thread × inch)`.
  `M10*1"` etc. are matched only exactly, never as a 10 mm pipe.
- **Standard differences:** bare `16…63` are mm; inch threads/valves are
  explicitly marked; combinations like `20*1/2"`, `32*1"`, `63*2"` are mm × inch.
  `2b…12b` are manifold branch counts; `(2b)…(10b)`, `(طول توپیچ 10mm)…(50mm)`,
  `(طرح B)` are qualifiers, not diameters. Bare `20` is 20 mm here, unlike
  Iran Ettehad’s 20 inch.
- **Mixed-unit combos:** 212 variants / 40 raw carry `mixed_unit_combo`; they
  stay `parsed_from_catalog` (informational flag, not counted as needs-review).
- **Custom:** 0. **Ranges:** 8. **Non-dimensional:** 66. **Ambiguous:** 0.
- **Test errors remaining:** none. Open integration issue: the three Newpipe
  rows where the backend has `16*1/2"*16`, `16*16*1/2"` (×2) appear in
  `app/assets/data/catalog.newpipe.json` without the inch glyph
  (`16*1/2*16`, `16*16*1/2`). The engine/tests use the backend JSON; **sync the
  app asset copies** before wiring the UI.

## 4. Coverage and round-trip evidence

| Evidence | Result |
|---|---|
| Every distinct raw size per brand → `searchBySize(catalog, raw, categoryId: its own category)` | **345/345** brand-distinct raws found (test: “every brand-distinct raw size round-trips via top-level `searchBySize`”) |
| Every distinct `(brand, category, raw)` group → `match(raw, brand, categoryId)` returns every variant in that group | **978/978** groups; **987/987** variants (test: “every (category, raw size) group round-trips through `match`”) |
| Parser original preservation | `parsed.original == rawSize` for all **987** references |
| Per-brand coverage | Azin 269/269; Iran 167/167; Newpipe 551/551 → **100%** |
| Units / fractions / Persian digits / Persian words | tests in group 1 (10) |
| `20×1/2`, `25 به 20`, `۱ اینچ به ۳/۴`, order/reversal | tests in group 2 and matching group |
| No cross-category / no numeric-similarity false match | tests in matching group: `3/4"` in `pipe-3layer` empty; `20 mm` vs `threaded-female-socket` empty; `3/4"` vs `elbow-female` combos empty; `1 inch` vs `pipe-pex-al-pex` empty; `1"` vs 25 mm pipe excluded |
| Unit-different search (`25 mm` → 1", `25.4 mm`→1", `2.54 cm`→1", `63.5 mm`→Iran `2/5`) | tests in matching group; near-nominal only as fallback/hint with `needsConfirmation` |
| Ambiguity returns multiple candidates | `20`, `2/5`, `4*110`, `10*4`, `9-12` free-form tests; brand-context resolution tests |
| JSON snapshot consistency | `docs/catalog/size_reference.json` generated from the same 987 references; counts match the tables |

## 5. What this report does **not** claim

- **DN / NPS / OD are `unknown` for every row in the model** (tables show `n/a`
  for non-dimensional/thread-only values). No official DN/NPS/OD or OD/ID
  table was present in the extracted catalogs; nothing was invented. Source-PDF
  or technical-sheet confirmation is required before publishing any official
  equivalent. `1 in = 25.4 mm` is a mathematical conversion, not a pipe standard.
- **Nominal bore vs outside diameter** is not established; most rows are
  `nominal_size_as_printed`. `500 mm` is flagged as length.
- **No full PDF/Excel re-extraction** was performed; the reference is built
  from the verified backend catalog JSON, with targeted PDF checks for `4*110`,
  `2/5` and the Iran category labels. Page numbers are not in the catalog JSON.
- **No UI / backend / API / DB wiring, no custom-size screen, no admin review
  UI, no invoice/PDF rendering, no Excel/PDF/OCR bulk-size entry** was done or
  tested in this workstream. Those remain SIZE-4/SIZE-5/SIZE-6/SIZE-7
  application integration work for the lead. The additive
  `CatalogVariant.code` field is the only change to an existing app model
  (optional, non-breaking; mid-work full-suite checkpoint 246/246 passed; the
  final run was blocked only by the unrelated in-progress invoice/auth tests
  described in §1).
- **No commercial-equivalence table.** The 0.5 mm rounded-nominal search hint
  (`25 mm`→`1"`, `32 mm`→`1 1/4"`) is a heuristic, asymmetric fallback, always
  `needsConfirmation`; it does not assert DN/NPS/commercial equivalence.
- **Construction classes are not sizes.** `درزدار` / `مانیسمان` / `سبک` /
  `سنگین` / `SCH40` / `SGP` appear in Iran Ettehad **price columns**, not in
  any `size` string (verified: no variant size contains «درزدار»). They are not
  folded into the canonical key; the price-option picker must choose the column.
- **Custom sizes = 0 in the reference table.** All catalog rows are official
  rows. `CustomSize` is implemented and tested as a separate contract; no
  custom rows were auto-promoted.

## 6. Residual risk / handoff checklist

1. Sync `app/assets/data/catalog.newpipe.json` with the backend copy for the
   three inch-mark rows (and rebuild app assets), then use the backend JSON as
   the fixture of record.
2. Confirm Iran `reducer-mm`/`tee-mm` meaning with the owner/source PDF; keep
   the flags until then.
3. Decide whether to correct Azin `4*110` raw to `4"*110` upstream; until then
   the engine reads it as 4 in × 110 mm with an alternative 4 mm × 110 mm and
   flags both.
4. Obtain official DN/NPS/OD and bore-type tables from source PDFs/technical
   sheets before adding any official standard equivalents (currently unknown).
5. Wire the engine into product search/filter, custom-size entry, invoice
   snapshot/PDF, admin panel, API and bulk import; preserve `original` input
   through invoice/PDF and block auto-promotion of custom sizes.
6. Re-run the size tests and full suite after any catalog/engine change; the
   master/mapping/JSON snapshot was generated by `_work/size-tools/gen_docs.dart`
   (local tool) and must be regenerated rather than hand-edited.
