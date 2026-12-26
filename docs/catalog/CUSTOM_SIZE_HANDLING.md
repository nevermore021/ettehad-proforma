# Custom size handling (SIZE-5)

**Azin Proforma V2 · implemented contract + wiring guide · 2026-12-24**

`CustomSize` is implemented in `app/lib/core/services/size_engine.dart` and
covered by the `CustomSize` tests in `app/test/size_engine_test.dart`.
It is a **standalone data contract**; the custom-size screen and admin UI still
need to be wired by the lead (this workstream did not edit screens).

## 1. The non-negotiable rule

> A custom size is **never** an official catalog product, and is **never**
> converted into one automatically.

Concretely, in code:

- `custom.isOfficialCatalogProduct` is always `false`.
- `custom.catalogVariantId` is always `null`.
- There is no method that returns a `CatalogVariant`/`InvoiceItem` from a
  `CustomSize`.
- Creating a `CustomSize` does not change the engine, the catalogs or the
  reference index (`standardizer.references.length` is unchanged; see test
  “creating a custom size never mutates catalogs or turns into a match”).
- Admin approval (`status = approved`) only records that a human reviewed the
  custom record. Adding it to the official reference table is a separate
  catalog change (edit backend JSON → rebuild/tests → regenerate docs), never
  an automatic promotion.
- The invoice must print the **original input text**, not a normalized or
  invented equivalent: `custom.originalInput` / `custom.invoiceSizeText`.

## 2. Data contract

`CustomSize` fields (all persisted by `toJson()`):

| Field | Type | Meaning / rule |
|---|---|---|
| `originalInput` | `String` | **Verbatim** customer input; never rewritten. Required, non-empty. This is what the invoice/PDF must show. |
| `normalizedKey` | `String` | Selected candidate key (e.g. `mm:184.15`), or empty when ambiguous and no candidate was selected. Internal only. |
| `parsedKind` | `SizeKind` | Kind of the selected candidate (`nominalInch`, `combo`, `ambiguous`, …). |
| `candidates` | `List<SizeCandidate>` | All interpretations returned by `parseSize`, with value/unit/mm/reason/confidence/key. |
| `selectedCandidateIndex` | `int?` | Index into `candidates`; required if `ambiguous == true`; default `0` only when unambiguous. |
| `ambiguous` | `bool` | From `SizeQuery.ambiguous`. If true, saving without a selection fails validation. |
| `unit` | `String` | Display unit: selected candidate’s unit (`inch`, `mm`, `cm`), or the caller’s free-text unit; `''` for unknown. |
| `value` | `double?` | Numeric value in `unit` (from the selected candidate). |
| `mmEquivalent` | `double?` | **Mathematical** equivalent only (`inch × 25.4`, `cm × 10`). Optional; null when not inferable. |
| `inchEquivalent` | `double?` | Mathematical `mm ÷ 25.4`. Optional. |
| `note` | `String` | Required explanation: what/why the custom size is, which product/spec it belongs to. Max 2000 chars. |
| `spec` | `String` | Optional specification/connection/thread/description. Max 500 chars. |
| `sourceReference` | `String?` | Optional reference to a file/photo/URL/document: e.g. `photo://order-123/size.jpg`, `docs/custom/…`. Max 500 chars. |
| `status` | `CustomSizeStatus` | `pendingReview` (default) · `approved` · `rejected`. |
| `reviewedBy` | `String` | Admin identifier; **required** when `status == approved`. |
| `reviewNote` | `String` | Optional reviewer note. |
| `requiresAdminReview` | getter | `status == pendingReview`. |
| `invoiceSizeText` | getter | Alias of `originalInput`. |
| `isOfficialCatalogProduct` | getter | Always `false` (also serialized as `is_official_catalog_product: false`). |
| `catalogVariantId` | getter | Always `null` (also serialized as `catalog_variant_id: null`). |

JSON also carries `"kind": "custom_size"`. `CustomSize.fromJson` reconstructs
the record (including candidates) and preserves all values.

## 3. Creating a record

### 3.1 Well-formed custom size (unambiguous input)

```dart
final query = parseSize('7 1/4 inch'); // original is exactly '7 1/4 inch'
final custom = CustomSize.fromQuery(
  query,
  note: 'سایز درخواستی مشتری؛ در لیست رسمی وجود ندارد',
  spec: 'رزوه ۷ ۱/۴ اینچ',
  sourceReference: 'photo://order-123/size.jpg',
);

// Equivalent values:
// custom.originalInput      == '7 1/4 inch'  (verbatim)
// custom.normalizedKey      == 'mm:184.15'
// custom.parsedKind         == SizeKind.nominalInch
// custom.unit               == 'inch'
// custom.value              == 7.25
// custom.mmEquivalent       == 184.15   (mathematical: 7.25 × 25.4)
// custom.inchEquivalent     == 7.25
// custom.status             == CustomSizeStatus.pendingReview
// custom.isOfficialCatalogProduct == false
// custom.catalogVariantId   == null
custom.validate(); // []
```

The Persian input is preserved just as literally:
`parseSize('۷ و ۱/۴ اینچ')` → `custom.originalInput == '۷ و ۱/۴ اینچ'`,
`value == 7.25`, `mmEquivalent == 184.15`.

### 3.2 Ambiguous input — the user must choose

`parseSize('20')` returns two candidates (`mm:20` then `mm:508`) and
`ambiguous = true`. A custom record without a choice is **invalid**:

```dart
final q = parseSize('20');
final invalid = CustomSize.fromQuery(q, note: 'سایز مبهم');
// invalid.validate() contains:
// 'ambiguous input: select one candidate (selectedCandidateIndex) before saving; never auto-pick'

final mmChoice = CustomSize.fromQuery(q, selectedCandidateIndex: 0, note: '۲۰ میلی‌متر');
// normalizedKey 'mm:20', unit 'mm', value 20, mmEquivalent 20

final inchChoice = CustomSize.fromQuery(q, selectedCandidateIndex: 1, note: '۲۰ اینچ');
// normalizedKey 'mm:508', unit 'inch', value 20, mmEquivalent 508
```

The UI should list the candidate value + unit + reason + confidence (all in
`query.candidates`) and pass the chosen index. Never auto-pick a candidate for
an ambiguous input.

### 3.3 Inputs that are not pipe sizes

`CustomSize` also works for non-dimensional catalog requests (e.g. a model or
colour) because value/equivalents are optional:

- `parseSize('TF-6')` → `unit ''`, `value null`, `mmEquivalent null`,
  `normalizedKey 'model:tf-6'`; use `spec`/`note` to describe it.
- For a genuinely off-catalog numeric size, keep `originalInput` as typed; the
  optional mathematical equivalents are shown only as “معادل ریاضی (غیررسمی)”.

## 4. Validation

`custom.validate()` returns a list of human-readable errors; `custom.isValid`
is `validate().isEmpty`. Rules (as implemented):

| Rule | Error (message contains) |
|---|---|
| `originalInput.trim()` non-empty | `originalInput is required` |
| `note.trim()` non-empty | `note is required` |
| `ambiguous == true` requires `selectedCandidateIndex` | `ambiguous input: select one candidate` |
| Selected index must be in range when candidates are present / non-negative | `selectedCandidateIndex is out of range` |
| `value`, `mmEquivalent`, `inchEquivalent` when present must be finite and > 0 | `must be a positive finite number` |
| `note` ≤ 2000, `spec` ≤ 500, `sourceReference` ≤ 500, `unit` ≤ 32 chars | `is longer than … characters` |
| `status == approved` requires `reviewedBy` non-empty | `approved status requires reviewedBy (admin reviewer)` |

Unknown/extra keys in `fromJson` are ignored; missing optional fields default
to empty/null. An empty candidate list is tolerated for an approved historical
record (the selected index is not range-checked when `candidates` is empty);
for new records created via `fromQuery`, candidates are always present.

## 5. Lifecycle and admin review

1. **Search first.** Call `standardizer.match(...)` / `searchBySize(...)` in
   the chosen brand+category scope. Exact matches are offered to the user; a
   near-nominal or range hint must be confirmed and is never labelled official.
2. **No match → custom draft.** Pre-fill `originalInput` with the verbatim
   query; show parsed candidates and optional math equivalents; require a
   `note`; optionally attach `spec` and `sourceReference` (photo/file/URL).
3. **Validate** with `validate()`; if the input was ambiguous, require the user
   to select a candidate.
4. **Save as `pendingReview`.** The invoice line carries the custom record /
   original text with a clear “سایز سفارشی” marker. It is not a catalog product
   and has no catalog code/Variant id.
5. **Admin review.** A reviewer either:
   - **approves** (`copyWith(status: approved, reviewedBy: 'admin@…', reviewNote: …)`),
     which only records approval of the custom record; or
   - **rejects** (`status: rejected`).
6. **Adding to the official reference table is separate.** If the owner wants
   the size to become official, an admin must add the row to the backend
   catalog/reference source with evidence, re-run tests and regenerate the
   snapshot. Only then can the engine match it as an official row. Nothing in
   `CustomSize` does this automatically; `catalogVariantId` remains `null`.
7. If the catalog later adds the same raw size, a new search will match it; the
   old custom record stays a historical document (the UI may link them, but the
   engine does not rewrite history).

Statuses: `pending_review` → `approved` or `rejected`; `approved` without
`reviewedBy` is invalid. `requiresAdminReview` is true while pending.

## 6. JSON example

```json
{
  "kind": "custom_size",
  "original_input": "7 1/4 inch",
  "normalized_key": "mm:184.15",
  "parsed_kind": "nominal_inch",
  "candidates": [
    {
      "value": 7.25,
      "unit": "inch",
      "value_mm": 184.15,
      "key": "mm:184.15",
      "reason": "7.25 has an explicit inch marker",
      "confidence": 0.99,
      "kind": "nominal_inch",
      "parts": [
        {"text": "7.25\"", "value": 7.25, "unit": "inch", "value_mm": 184.15,
         "explicit_unit": true, "source_kind": "decimal"}
      ]
    }
  ],
  "selected_candidate_index": 0,
  "ambiguous": false,
  "unit": "inch",
  "value": 7.25,
  "mm_equivalent": 184.15,
  "inch_equivalent": 7.25,
  "note": "سایز درخواستی مشتری؛ در لیست رسمی وجود ندارد",
  "spec": "رزوه ۷ ۱/۴ اینچ",
  "source_reference": "photo://order-123/size.jpg",
  "status": "pending_review",
  "reviewed_by": "",
  "review_note": "",
  "requires_admin_review": true,
  "is_official_catalog_product": false,
  "catalog_variant_id": null
}
```

For an ambiguous `20` draft with no selection, `selected_candidate_index` is
`null`, `normalized_key` is `""`, `unit` is `""`, `mm_equivalent` is `null`,
`ambiguous` is `true`, and `validate()` reports the missing selection.

## 7. Invoice / PDF presentation rules

- Print **`originalInput` verbatim** in the size cell (e.g. `7 1/4 inch` or
  `۷ و ۱/۴ اینچ`); never replace it with a canonical key or a guessed inch/mm
  number.
- Add an explicit “سایز سفارشی / Custom size” badge/note and the user’s
  `note`/`spec`.
- If equivalents are shown, label them clearly:
  “معادل ریاضی (غیررسمی): ۱۸۴٫۱۵ میلی‌متر” — **not** “معادل استاندارد”.
  They are mathematical conversions only; no DN/NPS/OD/commercial claim.
- Do **not** show a catalog product code, `catalogVariantId`, official brand
  product name, or an official-product link for a custom row.
- Keep `sourceReference` in the record and, if the source is a photo/file,
  allow the admin/reviewer to view it (per the app’s file/storage policy).

## 8. What is tested vs. still to wire

Tested in `app/test/size_engine_test.dart` (6 `CustomSize` tests):

- verbatim preservation (including Persian mixed `۷ و ۱/۴ اینچ`); unit/value/
  inch/mm equivalents; `status = pendingReview`; never official / no catalog id;
- ambiguous `20` requires explicit selection; index 0 → mm, index 1 → inch;
  out-of-range index is invalid;
- empty input, missing note, approved without `reviewedBy`, negative
  `mmEquivalent` are invalid; approved with reviewer is valid;
- JSON round-trip of input, note, spec, source reference, selected index and
  status; candidate list restored; JSON carries
  `is_official_catalog_product: false` and `catalog_variant_id: null`;
- creating a custom size does not mutate the catalog/reference index and does
  not make `7 1/4 inch` match an existing row.

Still to wire by the lead: custom-size entry sheet (pre-fill from a failed
search), visual candidate chooser for ambiguous inputs, file/photo capture into
`sourceReference`, admin review panel (approve/reject with reviewer identity),
invoice/PDF badge + verbatim rendering, and persistence/API fields. The engine
contract above is ready for those screens; no existing screen was modified.

## 9. Guardrails for reviewers

- Never mark a custom row “تأییدشده” while `reviewedBy` is empty (validation
  blocks it).
- Do not copy a near-nominal hint (e.g. 25 mm → 1") into a custom/official
  record as an equivalence; it is a search hint only.
- A custom record may keep an ambiguous reading as **unselected** (draft) but
  cannot be saved/invoiced until the user selects one candidate; if still
  unresolved, keep the carton/photo + note and ask the customer.
- Approval is not publication: an approved custom size is still not an official
  catalog product unless a separate, evidence-backed catalog update adds it.
