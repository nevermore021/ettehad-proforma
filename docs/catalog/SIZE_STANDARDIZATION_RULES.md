# Size standardisation rules

**Azin Proforma V2 · SIZE-1…SIZE-7 · rules as implemented on 2026-12-24**

This document describes the rules actually implemented in
`app/lib/core/services/size_engine.dart` and verified by
`app/test/size_engine_test.dart` (69 tests, all passing). It is the “how and why”
companion to the generated reference files:

- [SIZE_MASTER_TABLE.md](SIZE_MASTER_TABLE.md) — one row per distinct brand+raw size
- [BRAND_SIZE_MAPPING.md](BRAND_SIZE_MAPPING.md) — per brand → category → variant
- [CUSTOM_SIZE_HANDLING.md](CUSTOM_SIZE_HANDLING.md) — off-catalog sizes
- [SIZE_TEST_REPORT.md](SIZE_TEST_REPORT.md) — counts, evidence and residual gaps
- [size_reference.json](size_reference.json) — machine-readable snapshot

## 1. Sources, provenance and the honesty boundary

### 1.1 What the reference table is built from

The engine builds the reference mapping **at runtime from the actual extracted
catalogs** — it does not contain a hand-written size/standard table:

| Brand id | Catalog (source of truth) | Categories | Variants |
|---|---|---:|---:|
| `azin` | `backend/wordpress-plugin/data/catalog.azin.json` | 55 | 269 |
| `iran-ettehad` | `backend/wordpress-plugin/data/catalog.iran-ettehad.json` | 11 | 167 |
| `newpipe` | `backend/wordpress-plugin/data/catalog.newpipe.json` | 135 | 551 |
| **Total** | | **201 brand-category groups** | **987** |

`docs/PRICE_SOURCES.md` records the official PDF provenance, dates, list
numbers and SHA-256 hashes. The catalogs are verified price lists, but **the
verified fact is the printed price/product row**. Size semantics beyond the
printed string are not automatically verified.

Every raw `size` string is retained verbatim. Nothing is dropped because it is
unusual: `2/5`, `4*110`, `20×1/2`-style combos, `10"*4" تا 10"*8"` ranges,
`2b` branch counts, `M10` thread designations and even colour names (`آبی`,
`قرمز`) are all represented in the reference rows.

### 1.2 Targeted PDF evidence used for interpretation (not a new extraction)

No full re-extraction of the PDFs was done in this workstream. Three targeted
checks were made against the original PDFs that are already stored under
`C:\important_mohsen\_work\`:

1. **Azin `4*110`** — the JSON raw size lacks the inch mark. The Azin PDF
   (`_work/pricing/originals/azin-1405.09.21.pdf`, page 3) text layer prints
   `"4*110` for code `855341145` (catalog variant
   `bushing-single-855341145`). It is therefore read as **4 in × 110 mm**, kept
   raw, and flagged `raw_missing_inch_mark_pdf_confirms` + `ambiguous_unit`.
2. **Iran Ettehad `2/5`** — the canonical PDF
   (`_work/research/iran-ettehad-price-list.pdf`) prints the sequence
   `2, 2/5, 3, 4, …, 10` together with `5"`, `6"`, `8"` rows, and the extracted
   IDs are `cap-2-5`, `nipple-2-5`, `elbow45-2-5`, … . `2/5` is the
   **decimal-slash form of 2.5 inch** in this list, not two-fifths.
3. **Iran Ettehad category labels** — PDF page 2 headings are
   «تبدیل (REDUCER)» and «سه‌راهی (TEE)»; the extracted catalog slugs
   `reducer-mm` / `tee-mm` and their descriptions claim millimetre input, while
   their printed values (`2…10`, `2/5*2`, `8*2/5`, …) and inch-marked sibling
   rows (`5"*2"`, `8"*2"`) are nominal-inch. The values are treated as
   **nominal inch** and all 57 rows in those two categories are flagged
   `category_label_conflict_category_says_mm_but_values_are_nominal_inch`.
   This is a visible conflict for the owner/source-PDF confirmation — it is
   not silently rewritten.

### 1.3 What is deliberately **not** claimed

- **No official DN / NPS / OD table.** It is not present in the extracted
  catalogs. Every reference row therefore has `dn = nps = od = "unknown"` and
  `standardReference = "not stated in the extracted catalog; DN/NPS/OD need source-PDF confirmation"`.
  Do not replace these with remembered standards.
- **No “nominal bore vs outside diameter” assertion.** Most measurements are
  `nominal_size_as_printed`: the list’s size column only. `500 mm` is flagged as
  a likely length/mount dimension; `M10` as a thread designator; `2b` as a
  branch count; ranges as range envelopes.
- **No wall-thickness, schedule, pressure class or standard grade.**
- **No page mapping.** The extracted JSON has no page field; provenance is
  `catalog file#variant id` (Newpipe raw JSON also has `row_no`, not consumed by
  the current model). PDF page/SHA details remain in `docs/PRICE_SOURCES.md`.
- **No commercial equivalence.** `1 in = 25.4 mm` and `1 cm = 10 mm` are
  mathematical conversions and are labelled as such. A 25 mm pipe is not
  declared equal to a 1-inch pipe; see §6.5 for the clearly labelled search
  hint.

## 2. Vocabulary and canonical form

| Concept | Rule / field | Example |
|---|---|---|
| Raw size | Verbatim `catalog.variants[].size`; never edited | `2/5*2`, `20*1/2"`, `4*110`, `آبی` |
| Unit | Detected/inferred unit of each part: `inch`, `mm`, `cm`, `unknown` | `1"` → inch; `25 mm` → mm; `2.5cm` → cm |
| Value | Numeric value in its own unit | `1 1/2"` → 1.5 (inch) |
| mm value | Mathematical only: inch × 25.4, cm × 10, mm × 1 | `2/5` → 63.5 mm |
| Canonical key | mm-canonical internal identity, max 4 decimal places | `1"` → `mm:25.4`; `25 mm` & `2.5 cm` → `mm:25` |
| Kind | `nominalInch`, `millimetre`, `centimetre`, `fraction`, `combo`, `range`, `thread`, `branchCount`, `modelOrText`, `ambiguous`, `custom`, `unknown` | `3/4` → `fraction`; `3/4"` → `nominalInch` |
| Measurement type | `nominalSizeAsPrinted`, `lengthOrDimension`, `threadSize`, `branchCount`, `modelOrNonDimensional`, `rangeEnvelope`, `unknown` | `500 mm` → `lengthOrDimension` |
| Confidence | Parser confidence only (0–1; label high/medium/low). Not a commercial/standard confidence. | `1"` high 0.99; `4*110` medium 0.73 |
| Status | `parsed_from_catalog`, `needs_review`, `ambiguous_size`, `range_envelope_review`, `non_dimensional_value` | `4*110` → `ambiguous_size` |
| Flags | Review/explanation tags; see glossary in the master table | `ambiguous_unit`, `decimal_slash_2_5`, … |

**Key equality is not commercial equivalence.** Keys exist for deterministic
identity, grouping and exact mathematical/converted matching. A mm-canonical
key can coincide for mathematically identical sizes (`1"` and `25.4 mm`), which
is why the match type is reported separately (`exactNormalized` vs
`unitConversion`).

## 3. Input grammar (SIZE-3)

`parseSize(input, {brandId, categoryId, categoryTitle})` returns a structured
`SizeQuery`. `original` is always the exact input string; `tokens`, `parts`,
`qualifiers`, `candidates`, `unit`, `value`, `kind`, `normalizedKey`,
`ambiguous`, `ambiguityNote`, `measurementType`, `flags` are available.

### 3.1 Accepted forms

| Category | Accepted forms |
|---|---|
| Digits | Persian `۰-۹`, Arabic-Indic `٠-٩`, Latin `0-9` |
| Decimals | `.` and `٫` (Arabic decimal separator): `2.5`, `۲٫۵` |
| Fractions / mixed | `3/4`, `1 1/2`, `2 1/2`, `۷ و ۱/۴` (`و` mixed form), `1 و 1/2` |
| Persian number words | `یک`, `دو`, `نیم`, `یک و نیم`, `سه چهارم`, `دو و نیم`, `هفت و یک چهارم`, `بیست و پنج`, `صد و بیست و پنج`, … |
| Inch markers | `"`, `''`, `″`, `”`, `اینچ`, `in`, `inch` |
| mm | `mm`, `میلی‌متر`, `میلیمتر`, `میل` (`میلی متر` with space too) |
| cm | `cm`, `سانتی‌متر`, `سانتیمتر`, `سانت` |
| Multipliers | `×`, `x`, `X`, `*`, `در`, `به` (e.g. `20×1/2`, `25 به 20`, `20 در 1/2`) |
| Ranges | `تا`, `الی`, numeric hyphen (`9-12`); range endpoints may themselves be combos (`10"*4" تا 10"*8"`) |
| Qualifiers | Parentheses: length `(طول توپیچ 10mm)`…`(50mm)`, branch count `(2b)`…`(10b)`, series `(طرح B)` |
| Non-dimensional | `M10` / `M10*1"` thread designations; `2b`…`12b` branch counts; `TF-6`, `TF-9`, `TF-34`, `دیجیتال 1`; colours/accessory names (`آبی`, `قرمز`, `آچار …`) |

Unknown/extra words are tokenised and ignored only if a dimension was otherwise
understood; if nothing dimensional remains, the value becomes `modelOrText` and
is kept verbatim (never dropped). Empty input becomes `kind = unknown`.

### 3.2 How bare numbers get a unit

With **no brand context** (free-form entry):

| Bare form | Reading |
|---|---|
| Fraction / mixed / decimal (`3/4`, `1 1/2`, `2.5`), no unit | Fractional-inch convention → **inch** (`fraction` kind) |
| Integer ≤ 9 (`3`, `8`) | Nominal **inch** |
| Integer 10–24 (`10`, `12`, `15`, `16`, `20`, `24`) | **Ambiguous**: both inch and mm candidates are returned (`ambiguous = true`) |
| Integer ≥ 25 (`25`, `32`, `110`, `125`) | **Millimetres** |

Composite bare forms:

- `8*2` (all small integers) → both inch.
- `10*4` → two candidates: inch×inch and mm×mm (ambiguous).
- `25 به 20` / `25*20` → 25 mm × 20 mm (large anchor wins).
- `20×1/2` → 20 mm × 1/2 in (a bare integer ≥10 beside a fractional-inch part is
  read as millimetres; this is the literal SIZE-3 example).
- `4*110` → ambiguous: preferred 4 in × 110 mm (small×large transition pattern,
  consistent with the Azin bushing row and its PDF), alternative 4 mm × 110 mm.
- `2/5` (no Iran context) → ambiguous: 2.5 in (decimal-slash convention) vs
  literal 2/5 = 0.4 in.

With a **brand context**, the catalog convention wins:

- `azin` / `newpipe`: bare integers → **mm**; bare fractions/decimals → **inch**.
  Exception: small×large bare combos like `4*110` remain flagged ambiguous.
- `iran-ettehad`: every numeric size is **nominal inch**; `2/5` → 2.5 inch;
  `8*2` → 8 in × 2 in; `10*4` → 10 in × 4 in.
- If `categoryId` is supplied and that category exists in exactly one loaded
  brand, that brand is used as parser context. If it exists in several brands,
  the query is parsed without brand context and candidates are resolved by the
  matching hits.

### 3.3 Order and meaning are preserved

- Combo order is significant: `20*1/2"` (20 mm × 1/2 in) and `1/2"*20`
  (1/2 in × 20 mm) are different keys/products. The matcher never permutes
  parts; `25 به 20` matches `25*20`, not `20*25`.
- **Mixed-unit combos are flagged.** Any combo whose non-thread parts use more
  than one unit carries `mixed_unit_combo` (Azin **76 variants / 16 raw**,
  Newpipe **212 / 40**; Iran 0). The flag is informational: units and order are
  preserved in parts/key. A free-form `20×1/2` therefore parses as the preferred
  20 mm × 1/2 in with flag `mixed_unit_combo` (not marked ambiguous); an explicit
  `20mm*1/2"` has the same key. The catalog rows `20*1/2"` carry the same flag.
  A bare `20` without the combo remains genuinely ambiguous (mm vs inch).
- Orientation words are preserved on the part: `توپیچ` → `male_thread`,
  `روپیچ` → `female_thread`, `زانویی` → `elbow`, `مستقیم` → `straight`.
  A query with orientation only matches rows whose orientation agrees; a query
  without orientation acts as a wildcard. Example: the male→female reducer row
  is matched by `1/2" توپیچ * 1" روپیچ` but **not** by
  `1/2" روپیچ * 1" توپیچ`.
- Qualifiers in a query must exist on the row (branch count, hex length,
  series). Omitting them is a wildcard: `1/2"` returns all six hex lengths;
  `1/2" (طول توپیچ 25mm)` returns only the 25 mm-length row.
- Ranges are stored as `fromParts`/`rangeToParts`; they are never collapsed
  into a single number.

### 3.4 Worked examples

| Input | Kind | Key | Notes |
|---|---|---|---|
| `۱ اینچ` | nominalInch | `mm:25.4` | original preserved (`۱ اینچ`) |
| `یک و نیم اینچ` | nominalInch | `mm:38.1` | Persian number words |
| `سه چهارم` | fraction | `mm:19.05` | bare fraction → inch |
| `3/4"` | nominalInch | `mm:19.05` | explicit inch |
| `2.5cm` / `۲٫۵ سانت` | centimetre | `mm:25` | cm → mm mathematical |
| `25 mm` / `۲۵ میلی‌متر` | millimetre | `mm:25` | same key as 2.5 cm |
| `20×1/2` | combo | `mm:20*mm:12.7` | 20 mm × 1/2 in |
| `25 به 20` | combo | `mm:25*mm:20` | ordered |
| `۱ اینچ به ۳/۴` | combo | `mm:25.4*mm:19.05` | inch × inch |
| `1 1/2"*50` | combo | `mm:38.1*mm:50` | inch × mm |
| `10"*4" تا 10"*8"` | range | `range[mm:254*mm:101.6..mm:254*mm:203.2]` | tee range |
| `9-12` (newpipe) | range | `range[mm:9..mm:12]` | foam range |
| `2/5` (iran-ettehad) | nominalInch | `mm:63.5` | decimal slash 2.5 in |
| `4*110` (azin) | ambiguous | `mm:101.6*mm:110` preferred | alt `mm:4*mm:110`; flagged |
| `20` (no brand) | ambiguous | `mm:20` (preferred) / `mm:508` | mm vs 20 inch candidates |
| `M10*1"` | combo | `thread:m10*mm:25.4` | thread designation + inch |
| `2b` | branchCount | `branch:2` | manifold branch count |
| `TF-6` | modelOrText | `model:tf-6` | not a dimension |
| `آبی` | modelOrText | `text:آبی` | colour/accessory text |

## 4. Brand and category context

- Context = **brand id + category id**. A match is only ever evaluated against
  variants in the requested group. `searchBySize(catalog, query, categoryId: …)`
  restricts to the catalog’s brand and that category; `match(query, brand: …,
  categoryId: …)` restricts to those groups. Omitting `categoryId` searches every
  category of the brand (or every brand if `brand` is also omitted), but each hit
  is still evaluated within its own brand+category group.
- Cross-brand conflicts are preserved:
  - bare `20` is **20 mm** in Azin/Newpipe (polymer pipes/fittings) and
    **20 inch nominal** in Iran Ettehad (`elbow-180`). A global bare `20`
    returns both readings, flagged ambiguous; `20 mm` only reaches mm rows;
    `20 inch` only reaches Iran’s 20-inch row.
  - Iran `reducer-mm` / `tee-mm` values are nominal-inch despite the slug (see
    §1.2).
  - Azin `4*110` is inch×mm by PDF evidence, while the same raw string would be
    read as mm×mm in a pure mm context; it is flagged.
- Labels from a category are never allowed to override a unit marker in the
  raw size. `2/5` in an Iran category stays 2.5 inch even though the category
  slug says `mm`.

### 4.1 Construction / price classes (`درزدار`, `مانیسمان`, …)

`درزدار` (welded), `مانیسمان` (seamless), `سبک` / `سنگین`, `SCH40` / `SCH20`,
`SGP` and similar are **not `size` values** in the extracted catalogs. They are
Iran Ettehad price-column keys/labels (`welded_heavy`, `welded_light`, `sch40`,
`seamless`, `sgp`, `light`, `heavy`, …) or descriptions. A check confirms no
variant `size` contains «درزدار». They are deliberately **not** folded into the
canonical size key; the product/price-option picker must select the column.
The size engine resolves the dimension only. If free-form class words are ever
accepted, they need a separately reviewed mapping (not implemented here).

## 5. Reference mapping construction (SIZE-1 / SIZE-2)

One `SizeReference` per catalog variant (987 rows). Each row carries: brand,
category (id/title/group), variant id, printed code (empty for Iran Ettehad),
verbatim raw size, parsed `SizeQuery`, canonical key, kind, measurement type,
parts (and range endpoints), flags, status, parser confidence, DN/NPS/OD
(always `unknown`), standard-reference note, and source
`catalogFile#variantId`.

- **Distinct raw sizes:** 74 (Azin) + 87 (Iran) + 184 (Newpipe) = **345
  brand-distinct rows**; **306 globally distinct** strings.
- **(brand, category, raw size) groups:** 265 + 167 + 546 = **978**.
- Every catalog row is an official row; `customSizes = 0` in this table.
- Statuses: clean parsed rows are `parsed_from_catalog`; flagged rows are
  `needs_review` / `ambiguous_size` / `range_envelope_review` /
  `non_dimensional_value`. **Standard-level DN/NPS/OD is unconfirmed for all
  rows regardless of status.**

The generated files are snapshots. The runtime source of truth is always the
backend catalog JSON passed to `SizeStandardizer.fromCatalogs`.

## 6. Matching algorithm (SIZE-4)

### 6.1 API

```dart
final standardizer = SizeStandardizer.fromCatalogs([azin, iranEttehad, newpipe]);

// Whole catalog / one brand:
final a = searchBySize(newpipeCatalog, '25 mm', categoryId: 'threaded-female-socket');
final b = standardizer.match('25 mm', brand: 'newpipe', categoryId: 'threaded-female-socket');

// a.matches / b.matches are List<SizeMatch> with reason, score, type,
// needsConfirmation and interpretationKey; results also expose
// a.parsed, a.approximateMatches, a.message, a.matchedInterpretationKeys.
```

`searchBySize(catalog, query, {categoryId, nearNominalToleranceMm})` caches its
standardizer per `Catalog` identity and tolerance. `match` is the general entry
point on `SizeStandardizer` and accepts `brand` aliases as well as ids.

### 6.2 Scope resolution

1. `brand` (when given) must be a known catalog brand, otherwise the result is
   empty with an “Unknown brand” message.
2. `categoryId: 'all'` or empty means “no category filter”.
3. If no brand and the category occurs in exactly one brand, that brand is used
   as parser context; if it occurs in several brands, the search covers that
   category in all of them and parsing is context-free (ambiguous bare values
   stay ambiguous).
4. If the brand/category scope has no rows, the result is empty with a message.

### 6.3 Tier table (first matching tier wins for a given variant)

| Tier | Type | Score | When | Confirmation |
|---|---|---:|---|---|
| 1 | `exactRaw` | 1.00 | Query and raw size are equal after light digit/quote/space normalisation (`3/4"` = `3/4"`, Persian digits normalised). | no |
| 2 | `exactNormalized` | 0.97 | Same canonical key and same units: fraction/mixed/decimal/spacing/quote variants of the same size, or a structurally equal combo/range. | no |
| 3 | `unitConversion` | 0.93 | Same mathematical mm value, different units: `25.4 mm` or `2.54 cm` ↔ `1"`; `63.5 mm` ↔ Iran `2/5`; `50 cm` ↔ `500 mm`. Mathematical only. | no |
| 4 | `rangeCover` | 0.62 | No exact/converted hit; a listed range covers a point (e.g. `5"*3"` → `5"*1" تا 5"*4"`), or a range query covers a point. Range rows are kept verbatim. | **yes** |
| 5 | `nearNominal` | 0.78 | No exact/converted/range hit; mm/cm query vs **inch catalog row**, every part within 0.5 mm and at least one part differs (e.g. 25 mm → 1", 32 mm → 1 1/4"). Search hint only; **not** an official/commercial equivalence. | **yes** |

Notes:

- Tiers 4 and 5 are fallbacks: if any tier 1–3 hit exists in the scope, it is
  the result; range/near candidates are not promoted above it. Near hints for a
  scope are still available separately in `approximateMatches` (e.g. searching
  all Newpipe for `25 mm` returns exact 25 mm rows in `matches` and 1" rows in
  `approximateMatches`).
- The near-nominal fallback is deliberately **asymmetric**: a mm/cm query may
  hint at an inch catalog row, but an inch query never maps to a millimetre
  pipe (e.g. `1 inch` does not produce Newpipe’s 25 mm pipe, and it stays out of
  `threaded-female-socket` because 20 mm vs 3/4" differs by 0.95 mm > 0.5 mm).
- The tolerance is configurable (`nearNominalToleranceMm`, default 0.5) but is
  a **heuristic**, not a standards table. It does not assert DN/NPS/OD or
  commercial equivalence.
- **No fuzzy/Levenshtein/semantic matching.** Number similarity alone never
  creates a match. Cross-category and cross-brand numeric substitution is
  never performed.
- Order, orientation and explicit qualifiers are checked before tiers:
  combos must agree part-by-part in order; a query orientation that conflicts
  with the row orientation is rejected; a query branch/length/series qualifier
  must be present on the row.

### 6.4 Ambiguity

If the parsed input has more than one candidate key, `ambiguous = true` and
`candidates` lists each reading with value, unit, reason, confidence and
complete parts. Matching evaluates **all** candidates against the scoped rows;
the result is flagged ambiguous, lists `matchedInterpretationKeys`, and the
message says that no single reading was assumed. It never picks one silently.

Examples: `20` (mm vs inch), `2/5` (2.5 vs 0.4), `4*110` (4 in × 110 mm vs
4 mm × 110 mm), `10*4` (inch×inch vs mm×mm), `9-12` without brand. Brand/category
context resolves most of them for catalog rows; the conflict is still recorded
in the reference table (`4*110` remains flagged in Azin).

`20×1/2` is a mixed-unit combo rather than a multi-reading ambiguity: it is
returned with the preferred 20 mm × 1/2 in reading (plus the
`mixed_unit_combo` flag) so callers can highlight it for review; it is not
silently treated as a single-unit size. `20` alone, or `10*4` with no unit
context, does produce multiple candidates.

### 6.5 Result contract

`SizeSearchResult` contains:

- `query` (verbatim), `parsed` (`SizeQuery`), `brandId`/`categoryId` scope
- `matches` (`List<SizeMatch>`, strongest first) or empty
- `approximateMatches` (near-nominal search hints, always labelled and never
  promoted over exact hits)
- `message` (non-null when empty; also explains ambiguity, range coverage or
  rounded-nominal hints)
- `matchedInterpretationKeys`

`SizeMatch` has `reference` (with `category`/`variant` model objects),
`type`, `score`, `reason`, `needsConfirmation`, `interpretationKey`; convenience
getters `brandId`, `categoryId`, `variant`, `category`. A `reason` string is
human-readable and names the conversion/hint explicitly.

Empty results include an explicit message such as:
`No catalog size match in brand "azin" / category "plug-tall" for "7 inch". Parsed as mm:177.8; no cross-category or cross-brand numeric substitution was made. Keep the original input and record it as a CustomSize (or choose another brand/category).`

### 6.6 Branch counts and non-dimensional values

- Branch-count queries (`2b`…`12b`) match raw branch-count rows exactly and also
  rows whose qualifier is `(2b)`…`(10b)` (`branch_qualifier` match), with a
  message that a branch count is not a pipe diameter.
- Model/colour/accessory values (`TF-6`, `آبی`, …) and thread designations
  (`M10`, `M10*1"`) match only their exact rows/keys. They are not mapped to
  numeric pipe sizes; e.g. `M10` does not become a DN10 pipe and `10 mm` does
  not match the `M10` rows.

## 7. Custom sizes and “not official” rule (SIZE-5)

No search result is ever automatically created as a catalog product, and a
`CustomSize` is never automatically converted to one. If there is no match, the
caller should keep the original input and create a
`CustomSize.fromQuery(...)` record. Ambiguous input requires an explicit
`selectedCandidateIndex`. See [CUSTOM_SIZE_HANDLING.md](CUSTOM_SIZE_HANDLING.md).

## 8. Wiring guide for the app (handoff)

This workstream delivers the standalone engine, tests and docs; it does **not**
edit screens. The lead can wire it as follows:

1. **Catalog loading:** build one `SizeStandardizer.fromCatalogs([...])` after
   catalogs load (or use `searchBySize` per catalog; it caches).
2. **Category-aware search:** when the user is inside a category, call
   `searchBySize(catalog, query, categoryId: category.id)` /
   `standardizer.match(query, brand: …, categoryId: …)`. When no category is
   selected, pass only the brand to search all its groups.
3. **Show type + confirmation:** render `exactRaw`/`exactNormalized` as normal;
   show `unitConversion` with “معادل ریاضی” wording; show `rangeCover` and
   `nearNominal` with a confirmation prompt and never label them official.
   `approximateMatches` are optional “نزدیک‌ترین” hints only.
4. **Preserve original:** invoice lines should keep `SizeQuery.original` /
   `CustomSize.originalInput` (the existing `InvoiceItem.size` string can carry
   it); do not replace the user text with the canonical key.
5. **No match:** show `result.message` and offer the custom-size sheet pre-filled
   with `query.original`, parsed candidates and equivalents; require a note and
   candidate choice if ambiguous.
6. **Do not surface** DN/NPS/OD values: there are none. If the UI has a standard
   column, show `نامشخص / نیاز به تأیید`.

## 9. Maintenance

- **Rebuild after any catalog change:** the engine derives everything at
  runtime. Re-run the generator for the docs snapshot
  (`_work/size-tools/gen_docs.dart` — a local tool, not part of the app
  package), review the diff and re-run the tests. Do not hand-edit the generated
  master/mapping/JSON.
- **Add a brand:** pass its `Catalog` alongside the others; extend brand
  aliases/names and the context rules in `_inferUnitOptions` only with source
  evidence; add tests for its sizes; update `docs/PRICE_SOURCES.md`.
- **Add official DN/NPS/OD or standard data:** this needs a cited source and a
  deliberate model extension (currently always `unknown`). Do not populate it
  from memory or from a generic standard table.
- **Resolve conflicts:** the open items are the Iran `reducer-mm`/`tee-mm`
  labels (owner/source PDF), Azin `4*110` (PDF already confirms `"4*110`; the
  catalog JSON could be corrected upstream deliberately), and the Newpipe
  asset-vs-backend three-row inch-mark drift (sync assets).

## 10. Requirement traceability (honest status)

| Requirement | Status in this workstream |
|---|---|
| SIZE-1 full size extraction from all three brands, preserve all sizes, units/measurement/DN/NPS/OD | **Partial** — every distinct raw size in the three backend catalogs is captured (345 brand-distinct / 306 global; 987 variants) and typed; units and measurement hints are recorded. No full PDF/Excel re-extraction; official DN/NPS/OD/OD-bore tables are **not** present and are marked unknown; Iran label conflict and Azin `4*110` flagged. |
| SIZE-2 central reference table | **Engine + docs** — runtime `SizeStandardizer.references` (987 rows) + generated master/mapping/JSON; brand+category scoped; code, source file+variant id, flags/status. DN/NPS/OD unknown; no page field. |
| SIZE-3 free-form input with ambiguity | **Implemented and tested** — digits, units, decimals/fractions/mixed, Persian words, multipliers, ranges, combos, qualifiers, ambiguity candidates. |
| SIZE-4 whole-app wiring | **Engine API ready; UI/backend/DB/API/Excel/PDF/OCR wiring NOT done** — see §8. No screens were edited. |
| SIZE-5 custom size | **`CustomSize` implemented and tested** (validation, JSON, ambiguity selection, never official); UI/admin review flow remains to be wired. |
| SIZE-6 tests & per-brand report | **69 tests, all passing** (size engine + full catalog round-trip 978/978 groups; 987/987 variants); per-brand report in [SIZE_TEST_REPORT.md](SIZE_TEST_REPORT.md). Bulk Excel/PDF/OCR and invoice/PDF preservation not tested here. |
| SIZE-7 outputs | **Delivered** — the five docs in `docs/catalog/` + `size_reference.json`; engine exists. Full app-wide product-selection/invoice integration remains for the lead. |

## 11. Open limitations (summary)

1. DN / NPS / OD and nominal-bore-vs-OD are unconfirmed for **every** row; a
   source-PDF/technical-sheet pass is required before publishing any official
   equivalent.
2. Iran Ettehad `reducer-mm` / `tee-mm` category labels contradict their values;
   treated as inch and flagged for owner confirmation.
3. Azin `4*110` is missing its inch mark in JSON; PDF shows `"4*110`; kept raw
   and flagged.
4. `2/5` is a decimal-slash convention in Iran (2.5"), ambiguous out of context.
5. Newpipe has 66 non-dimensional catalog “size” values (58 branch-count
   variants, 8 model/text), 8 range rows and 4 thread-designation rows; these
   are preserved but are not pipe diameters.
6. Backend catalogs and `app/assets/data/` copies differ on three Newpipe rows
   (asset copies are stale); engine/tests use the backend JSON.
7. Mixed-unit combos (288 variants across Azin/Newpipe) are flagged
   `mixed_unit_combo`, and `درزدار`/`مانیسمان` remain price-column classes, not
   size values; neither is a pipe-standard claim.
8. Near-nominal matching is a 0.5 mm search hint only, not a commercial standard
   and not a substitute for an official DN/NPS/OD table.
9. UI wiring, admin review UI, bulk import/OCR/PDF paths and invoice/PDF
   preservation are separate integration work (SIZE-4/5/6/7 application scope).
