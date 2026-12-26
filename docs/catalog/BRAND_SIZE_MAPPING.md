# Brand size mapping — per brand, per category

**Azin Proforma V2 · SIZE-2 / SIZE-7 · snapshot 2026-12-24**

This is the source-level companion to [SIZE_MASTER_TABLE.md](SIZE_MASTER_TABLE.md).
Every catalog variant appears exactly once under its brand → category → raw size, with its
variant id and printed product code (where the source list prints one). The engine builds the
same rows at runtime from the backend JSON; this file is a generated, reviewable snapshot.

- Backend source of truth: `backend/wordpress-plugin/data/catalog.azin.json`,
  `catalog.iran-ettehad.json`, `catalog.newpipe.json`.
- `Unique raw` in each category heading counts distinct `size` strings in that category.
- `Key` is the mm-canonical **internal** key (`mm:25.4` for 1 in, `mm:25` for 25 mm,
  `mm:25` for 2.5 cm). It is a mathematical/identity key, not a commercial equivalence.
- `Code` is empty for Iran Ettehad because `catalog.iran-ettehad.json` prints no per-row codes.
- Ranges: `from..to` inside `range[...]`; non-dimensional values use `thread:`, `branch:`,
  `model:` or `text:` keys.

## 1. Raw strings shared by more than one brand

38 raw strings occur in at least two brands. Same raw string does **not** mean
same meaning: each brand is interpreted in its own context, and the conflict is kept visible.

| Raw string | Azin key | Iran Ettehad key | Newpipe key | Verdict |
|---|---|---|---|---|
| `1 1/2"` | `mm:38.1` | — | `mm:38.1` | same canonical meaning |
| `1 1/4"` | `mm:31.75` | — | `mm:31.75` | same canonical meaning |
| `1"` | `mm:25.4` | — | `mm:25.4` | same canonical meaning |
| `1"*32` | `mm:25.4*mm:32` | — | `mm:25.4*mm:32` | same canonical meaning |
| `1/2"` | `mm:12.7` | — | `mm:12.7` | same canonical meaning |
| `1/2"*20` | `mm:12.7*mm:20` | — | `mm:12.7*mm:20` | same canonical meaning |
| `2"` | `mm:50.8` | — | `mm:50.8` | same canonical meaning |
| `20` | `mm:20` | `mm:508` | `mm:20` | **CONFLICT — context-dependent** |
| `20*1/2"` | `mm:20*mm:12.7` | — | `mm:20*mm:12.7` | same canonical meaning |
| `20*20*25` | `mm:20*mm:20*mm:25` | — | `mm:20*mm:20*mm:25` | same canonical meaning |
| `20*25` | `mm:20*mm:25` | — | `mm:20*mm:25` | same canonical meaning |
| `20*32` | `mm:20*mm:32` | — | `mm:20*mm:32` | same canonical meaning |
| `25` | `mm:25` | — | `mm:25` | same canonical meaning |
| `25*1/2"` | `mm:25*mm:12.7` | — | `mm:25*mm:12.7` | same canonical meaning |
| `25*20*25` | `mm:25*mm:20*mm:25` | — | `mm:25*mm:20*mm:25` | same canonical meaning |
| `25*32` | `mm:25*mm:32` | — | `mm:25*mm:32` | same canonical meaning |
| `25*40` | `mm:25*mm:40` | — | `mm:25*mm:40` | same canonical meaning |
| `3/4"` | `mm:19.05` | — | `mm:19.05` | same canonical meaning |
| `3/4"*20` | `mm:19.05*mm:20` | — | `mm:19.05*mm:20` | same canonical meaning |
| `3/4"*25` | `mm:19.05*mm:25` | — | `mm:19.05*mm:25` | same canonical meaning |
| `32` | `mm:32` | — | `mm:32` | same canonical meaning |
| `32*20*32` | `mm:32*mm:20*mm:32` | — | `mm:32*mm:20*mm:32` | same canonical meaning |
| `32*25*32` | `mm:32*mm:25*mm:32` | — | `mm:32*mm:25*mm:32` | same canonical meaning |
| `32*40` | `mm:32*mm:40` | — | `mm:32*mm:40` | same canonical meaning |
| `32*50` | `mm:32*mm:50` | — | `mm:32*mm:50` | same canonical meaning |
| `40` | `mm:40` | — | `mm:40` | same canonical meaning |
| `40*20*40` | `mm:40*mm:20*mm:40` | — | `mm:40*mm:20*mm:40` | same canonical meaning |
| `40*25*40` | `mm:40*mm:25*mm:40` | — | `mm:40*mm:25*mm:40` | same canonical meaning |
| `40*32*40` | `mm:40*mm:32*mm:40` | — | `mm:40*mm:32*mm:40` | same canonical meaning |
| `40*50` | `mm:40*mm:50` | — | `mm:40*mm:50` | same canonical meaning |
| `40*63` | `mm:40*mm:63` | — | `mm:40*mm:63` | same canonical meaning |
| `50` | `mm:50` | — | `mm:50` | same canonical meaning |
| `50*25*50` | `mm:50*mm:25*mm:50` | — | `mm:50*mm:25*mm:50` | same canonical meaning |
| `50*32*50` | `mm:50*mm:32*mm:50` | — | `mm:50*mm:32*mm:50` | same canonical meaning |
| `50*63` | `mm:50*mm:63` | — | `mm:50*mm:63` | same canonical meaning |
| `63` | `mm:63` | — | `mm:63` | same canonical meaning |
| `63*25*63` | `mm:63*mm:25*mm:63` | — | `mm:63*mm:25*mm:63` | same canonical meaning |
| `63*32*63` | `mm:63*mm:32*mm:63` | — | `mm:63*mm:32*mm:63` | same canonical meaning |

Shared: 37 agree, 1 conflict. Only `20`
is a true cross-brand semantic conflict (raw `20`: 20 mm in Azin/Newpipe, 20 inch in Iran Ettehad).

## 2. آذین لوله — Azin Pipe (`azin`)

- Catalog: `backend/wordpress-plugin/data/catalog.azin.json`
- Categories: **55** · variants: **269** · distinct raw sizes: **74** · (category, raw) groups: **265**
- Round-trip matched: **269/269** variants (100.0%); distinct raw matched: 74/74
- Ambiguous: 1 variants / 1 raw (4*110) · custom: 0 · needs review: 2 variants / 2 raw
- Cross-brand conflict raw strings present here: `20`

**Azin notes.** `آذین لوله` lists polymer pipes and fittings. Bare integers (20, 25, 32, 40, 50, 63, 75, 90, 110, 125) are **millimetres**;
explicit `"` values are inch threads/sizes. Mixed combos (76 variants, flagged `mixed_unit_combo`) follow the pipe side first: `20*1/2"` = 20 mm × 1/2 in, `1/2"*20` = 1/2 in × 20 mm
(order is meaningful). `4*110` in `bushing-single` is kept raw and flagged: the JSON drops the inch mark, the PDF text layer prints `"4*110`
(= 4 in × 110 mm, code 855341145). `500 mm` is a mounting length, not a pipe bore. There are no range rows in Azin.

### `pipe-3layer` — لوله سه‌لایه PP-RCT

Group: لوله‌های پلیمری · unit: `متر` · variants: 10 · unique raw: 10

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121020` | `819121020` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121025` | `819121025` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121032` | `819121032` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121040` | `819121040` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121050` | `819121050` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121063` | `819121063` | `parsed_from_catalog` |
| `75` | `mm:75` | 2.9528 | 75 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121075` | `819121075` | `parsed_from_catalog` |
| `90` | `mm:90` | 3.5433 | 90 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121090` | `819121090` | `parsed_from_catalog` |
| `110` | `mm:110` | 4.3307 | 110 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121110` | `819121110` | `parsed_from_catalog` |
| `125` | `mm:125` | 4.9213 | 125 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-3layer-819121125` | `819121125` | `parsed_from_catalog` |

### `pipe-single-layer` — لوله تک‌لایه PP-RCT

Group: لوله‌های پلیمری · unit: `متر` · variants: 10 · unique raw: 10

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161020` | `819161020` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161025` | `819161025` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161032` | `819161032` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161040` | `819161040` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161050` | `819161050` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161063` | `819161063` | `parsed_from_catalog` |
| `75` | `mm:75` | 2.9528 | 75 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161075` | `819161075` | `parsed_from_catalog` |
| `90` | `mm:90` | 3.5433 | 90 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161090` | `819161090` | `parsed_from_catalog` |
| `110` | `mm:110` | 4.3307 | 110 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161110` | `819161110` | `parsed_from_catalog` |
| `125` | `mm:125` | 4.9213 | 125 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-single-layer-819161125` | `819161125` | `parsed_from_catalog` |

### `bushing-reducer` — بوشن تبدیل

Group: اتصالات پلیمری · unit: `عدد` · variants: 24 · unique raw: 24

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `32*63` | `mm:32*mm:63` | 1.2598 × 2.4803 | 32 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321245` | `855321245` | `parsed_from_catalog` |
| `40*63` | `mm:40*mm:63` | 1.5748 × 2.4803 | 40 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321249` | `855321249` | `parsed_from_catalog` |
| `50*63` | `mm:50*mm:63` | 1.9685 × 2.4803 | 50 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321253` | `855321253` | `parsed_from_catalog` |
| `40*75` | `mm:40*mm:75` | 1.5748 × 2.9528 | 40 × 75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321257` | `855321257` | `parsed_from_catalog` |
| `50*75` | `mm:50*mm:75` | 1.9685 × 2.9528 | 50 × 75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321261` | `855321261` | `parsed_from_catalog` |
| `63*75` | `mm:63*mm:75` | 2.4803 × 2.9528 | 63 × 75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321265` | `855321265` | `parsed_from_catalog` |
| `50*90` | `mm:50*mm:90` | 1.9685 × 3.5433 | 50 × 90 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321269` | `855321269` | `parsed_from_catalog` |
| `63*90` | `mm:63*mm:90` | 2.4803 × 3.5433 | 63 × 90 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321273` | `855321273` | `parsed_from_catalog` |
| `75*90` | `mm:75*mm:90` | 2.9528 × 3.5433 | 75 × 90 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321277` | `855321277` | `parsed_from_catalog` |
| `63*110` | `mm:63*mm:110` | 2.4803 × 4.3307 | 63 × 110 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321281` | `855321281` | `parsed_from_catalog` |
| `75*110` | `mm:75*mm:110` | 2.9528 × 4.3307 | 75 × 110 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321285` | `855321285` | `parsed_from_catalog` |
| `90*110` | `mm:90*mm:110` | 3.5433 × 4.3307 | 90 × 110 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321289` | `855321289` | `parsed_from_catalog` |
| `125*110` | `mm:125*mm:110` | 4.9213 × 4.3307 | 125 × 110 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321293` | `855321293` | `parsed_from_catalog` |
| `20*25` | `mm:20*mm:25` | 0.7874 × 0.9843 | 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321201` | `855321201` | `parsed_from_catalog` |
| `20*32` | `mm:20*mm:32` | 0.7874 × 1.2598 | 20 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321205` | `855321205` | `parsed_from_catalog` |
| `25*32` | `mm:25*mm:32` | 0.9843 × 1.2598 | 25 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321209` | `855321209` | `parsed_from_catalog` |
| `20*40` | `mm:20*mm:40` | 0.7874 × 1.5748 | 20 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321213` | `855321213` | `parsed_from_catalog` |
| `25*40` | `mm:25*mm:40` | 0.9843 × 1.5748 | 25 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321217` | `855321217` | `parsed_from_catalog` |
| `32*40` | `mm:32*mm:40` | 1.2598 × 1.5748 | 32 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321221` | `855321221` | `parsed_from_catalog` |
| `20*50` | `mm:20*mm:50` | 0.7874 × 1.9685 | 20 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321225` | `855321225` | `parsed_from_catalog` |
| `25*50` | `mm:25*mm:50` | 0.9843 × 1.9685 | 25 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321229` | `855321229` | `parsed_from_catalog` |
| `32*50` | `mm:32*mm:50` | 1.2598 × 1.9685 | 32 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321233` | `855321233` | `parsed_from_catalog` |
| `40*50` | `mm:40*mm:50` | 1.5748 × 1.9685 | 40 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321237` | `855321237` | `parsed_from_catalog` |
| `25*63` | `mm:25*mm:63` | 0.9843 × 2.4803 | 25 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-reducer-855321241` | `855321241` | `parsed_from_catalog` |

### `bushing` — بوشن

Group: اتصالات پلیمری · unit: `عدد` · variants: 10 · unique raw: 10

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321101` | `855321101` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321105` | `855321105` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321109` | `855321109` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321113` | `855321113` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321117` | `855321117` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321121` | `855321121` | `parsed_from_catalog` |
| `75` | `mm:75` | 2.9528 | 75 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321125` | `855321125` | `parsed_from_catalog` |
| `90` | `mm:90` | 3.5433 | 90 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321129` | `855321129` | `parsed_from_catalog` |
| `110` | `mm:110` | 4.3307 | 110 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321133` | `855321133` | `parsed_from_catalog` |
| `125` | `mm:125` | 4.9213 | 125 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bushing-855321137` | `855321137` | `parsed_from_catalog` |

### `tee-corner` — سه‌راهی سه‌کنج

Group: اتصالات پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-corner-855321551` | `855321551` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-corner-855321555` | `855321555` | `parsed_from_catalog` |

### `tee-reducer` — سه‌راهی تبدیل

Group: اتصالات پلیمری · unit: `عدد` · variants: 15 · unique raw: 15

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20*20*25` | `mm:20*mm:20*mm:25` | 0.7874 × 0.7874 × 0.9843 | 20 × 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321601` | `855321601` | `parsed_from_catalog` |
| `25*20*25` | `mm:25*mm:20*mm:25` | 0.9843 × 0.7874 × 0.9843 | 25 × 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321605` | `855321605` | `parsed_from_catalog` |
| `20*25*25` | `mm:20*mm:25*mm:25` | 0.7874 × 0.9843 × 0.9843 | 20 × 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321609` | `855321609` | `parsed_from_catalog` |
| `20*20*32` | `mm:20*mm:20*mm:32` | 0.7874 × 0.7874 × 1.2598 | 20 × 20 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321613` | `855321613` | `parsed_from_catalog` |
| `32*20*32` | `mm:32*mm:20*mm:32` | 1.2598 × 0.7874 × 1.2598 | 32 × 20 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321617` | `855321617` | `parsed_from_catalog` |
| `32*25*32` | `mm:32*mm:25*mm:32` | 1.2598 × 0.9843 × 1.2598 | 32 × 25 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321621` | `855321621` | `parsed_from_catalog` |
| `40*20*40` | `mm:40*mm:20*mm:40` | 1.5748 × 0.7874 × 1.5748 | 40 × 20 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321625` | `855321625` | `parsed_from_catalog` |
| `40*25*40` | `mm:40*mm:25*mm:40` | 1.5748 × 0.9843 × 1.5748 | 40 × 25 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321629` | `855321629` | `parsed_from_catalog` |
| `40*32*40` | `mm:40*mm:32*mm:40` | 1.5748 × 1.2598 × 1.5748 | 40 × 32 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321633` | `855321633` | `parsed_from_catalog` |
| `50*25*50` | `mm:50*mm:25*mm:50` | 1.9685 × 0.9843 × 1.9685 | 50 × 25 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321637` | `855321637` | `parsed_from_catalog` |
| `50*32*50` | `mm:50*mm:32*mm:50` | 1.9685 × 1.2598 × 1.9685 | 50 × 32 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321641` | `855321641` | `parsed_from_catalog` |
| `63*25*63` | `mm:63*mm:25*mm:63` | 2.4803 × 0.9843 × 2.4803 | 63 × 25 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321645` | `855321645` | `parsed_from_catalog` |
| `63*32*63` | `mm:63*mm:32*mm:63` | 2.4803 × 1.2598 × 2.4803 | 63 × 32 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321649` | `855321649` | `parsed_from_catalog` |
| `63*40*63` | `mm:63*mm:40*mm:63` | 2.4803 × 1.5748 × 2.4803 | 63 × 40 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321653` | `855321653` | `parsed_from_catalog` |
| `63*50*63` | `mm:63*mm:50*mm:63` | 2.4803 × 1.9685 × 2.4803 | 63 × 50 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-reducer-855321657` | `855321657` | `parsed_from_catalog` |

### `end-cap` — درپوش

Group: اتصالات پلیمری · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321701` | `855321701` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321705` | `855321705` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321709` | `855321709` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321713` | `855321713` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321717` | `855321717` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321721` | `855321721` | `parsed_from_catalog` |
| `75` | `mm:75` | 2.9528 | 75 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321725` | `855321725` | `parsed_from_catalog` |
| `90` | `mm:90` | 3.5433 | 90 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321729` | `855321729` | `parsed_from_catalog` |
| `110` | `mm:110` | 4.3307 | 110 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `end-cap-855321733` | `855321733` | `parsed_from_catalog` |

### `bend-pipe-single` — لوله خم‌دار تک‌لایه PP-RCT

Group: اتصالات پلیمری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-single-855321736` | `855321736` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-single-855321737` | `855321737` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-single-855321738` | `855321738` | `parsed_from_catalog` |

### `bend-pipe-3layer` — لوله خم‌دار سه‌لایه PP-RCT

Group: اتصالات پلیمری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-3layer-855321746` | `855321746` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-3layer-855321747` | `855321747` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-3layer-855321748` | `855321748` | `parsed_from_catalog` |

### `elbow-90` — زانو ۹۰ درجه

Group: اتصالات پلیمری · unit: `عدد` · variants: 10 · unique raw: 10

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321301` | `855321301` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321305` | `855321305` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321309` | `855321309` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321313` | `855321313` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321317` | `855321317` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321321` | `855321321` | `parsed_from_catalog` |
| `75` | `mm:75` | 2.9528 | 75 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321325` | `855321325` | `parsed_from_catalog` |
| `90` | `mm:90` | 3.5433 | 90 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321329` | `855321329` | `parsed_from_catalog` |
| `110` | `mm:110` | 4.3307 | 110 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321333` | `855321333` | `parsed_from_catalog` |
| `125` | `mm:125` | 4.9213 | 125 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-90-855321337` | `855321337` | `parsed_from_catalog` |

### `elbow-chopaghi` — زانو چپقی

Group: اتصالات پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-chopaghi-855321351` | `855321351` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-chopaghi-855321355` | `855321355` | `parsed_from_catalog` |

### `elbow-90-reducer` — زانو تبدیل ۹۰ درجه

Group: اتصالات پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `25*20` | `mm:25*mm:20` | 0.9843 × 0.7874 | 25 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-90-reducer-855321371` | `855321371` | `parsed_from_catalog` |
| `32*25` | `mm:32*mm:25` | 1.2598 × 0.9843 | 32 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-90-reducer-855321375` | `855321375` | `parsed_from_catalog` |

### `elbow-45` — زانو ۴۵ درجه

Group: اتصالات پلیمری · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-45-855321401` | `855321401` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-45-855321405` | `855321405` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-45-855321409` | `855321409` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-45-855321413` | `855321413` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-45-855321417` | `855321417` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `elbow-45-855321421` | `855321421` | `parsed_from_catalog` |

### `tee` — سه‌راهی

Group: اتصالات پلیمری · unit: `عدد` · variants: 10 · unique raw: 10

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321501` | `855321501` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321505` | `855321505` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321509` | `855321509` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321513` | `855321513` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321517` | `855321517` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321521` | `855321521` | `parsed_from_catalog` |
| `75` | `mm:75` | 2.9528 | 75 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321525` | `855321525` | `parsed_from_catalog` |
| `90` | `mm:90` | 3.5433 | 90 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321529` | `855321529` | `parsed_from_catalog` |
| `110` | `mm:110` | 4.3307 | 110 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321533` | `855321533` | `parsed_from_catalog` |
| `125` | `mm:125` | 4.9213 | 125 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `tee-855321537` | `855321537` | `parsed_from_catalog` |

### `bend-pipe-double-bushing` — لوله خم‌دار دوسربوشن

Group: اتصالات پلیمری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-double-bushing-855321751` | `855321751` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-double-bushing-855321755` | `855321755` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `bend-pipe-double-bushing-855321759` | `855321759` | `parsed_from_catalog` |

### `pipe-clamp` — پل بست‌دار

Group: اتصالات پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clamp-855321761` | `855321761` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clamp-855321765` | `855321765` | `parsed_from_catalog` |

### `pipe-clamp-export` — پل (صادراتی)

Group: اتصالات پلیمری · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clamp-export-855321769` | `855321769` | `parsed_from_catalog` |

### `cross` — چهارراهی

Group: اتصالات پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `cross-855321771` | `855321771` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `cross-855321775` | `855321775` | `parsed_from_catalog` |

### `bushing-male-thread` — بوشن یک‌سر ماسوره فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-male-thread-855341173` | `855341173` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-male-thread-855341177` | `855341177` | `parsed_from_catalog` `mixed_unit_combo` |

### `socket-female` — مغزی یک‌سر فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341201` | `855341201` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*20` | `mm:19.05*mm:20` | 0.75 × 0.7874 | 19.05 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341205` | `855341205` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*25` | `mm:12.7*mm:25` | 0.5 × 0.9843 | 12.7 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341209` | `855341209` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341213` | `855341213` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*32` | `mm:19.05*mm:32` | 0.75 × 1.2598 | 19.05 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341217` | `855341217` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341221` | `855341221` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/4"*40` | `mm:31.75*mm:40` | 1.25 × 1.5748 | 31.75 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341225` | `855341225` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/2"*50` | `mm:38.1*mm:50` | 1.5 × 1.9685 | 38.1 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341229` | `855341229` | `parsed_from_catalog` `mixed_unit_combo` |
| `2"*63` | `mm:50.8*mm:63` | 2 × 2.4803 | 50.8 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `socket-female-855341233` | `855341233` | `parsed_from_catalog` `mixed_unit_combo` |

### `elbow-bushing` — زانو یک‌سر بوشن فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341325` | `855341325` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*20` | `mm:19.05*mm:20` | 0.75 × 0.7874 | 19.05 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341329` | `855341329` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*25` | `mm:12.7*mm:25` | 0.5 × 0.9843 | 12.7 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341333` | `855341333` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341337` | `855341337` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*32` | `mm:19.05*mm:32` | 0.75 × 1.2598 | 19.05 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341341` | `855341341` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341345` | `855341345` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/4"*40` | `mm:31.75*mm:40` | 1.25 × 1.5748 | 31.75 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341349` | `855341349` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/2"*50` | `mm:38.1*mm:50` | 1.5 × 1.9685 | 38.1 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341353` | `855341353` | `parsed_from_catalog` `mixed_unit_combo` |
| `2"*63` | `mm:50.8*mm:63` | 2 × 2.4803 | 50.8 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-855341357` | `855341357` | `parsed_from_catalog` `mixed_unit_combo` |

### `elbow-bushing-double` — زانو بوشن فلزی زوج

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-double-855341401` | `855341401` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1/2"` | `mm:25*mm:12.7` | 0.9843 × 0.5 | 25 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-double-855341405` | `855341405` | `parsed_from_catalog` `mixed_unit_combo` |

### `elbow-radiator-double` — زانو زوج رادیاتوری ۵۰۰ یک‌سر بوشن فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-radiator-double-855341409` | `855341409` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1/2"` | `mm:25*mm:12.7` | 0.9843 × 0.5 | 25 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-radiator-double-855341413` | `855341413` | `parsed_from_catalog` `mixed_unit_combo` |

### `elbow-female` — زانو یک‌سر مغزی فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-female-855341501` | `855341501` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*20` | `mm:19.05*mm:20` | 0.75 × 0.7874 | 19.05 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-female-855341505` | `855341505` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-female-855341509` | `855341509` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*25` | `mm:12.7*mm:25` | 0.5 × 0.9843 | 12.7 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-female-855341513` | `855341513` | `parsed_from_catalog` `mixed_unit_combo` |

### `elbow-male-thread` — زانویی یک‌سر ماسوره فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-male-thread-855341533` | `855341533` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-male-thread-855341537` | `855341537` | `parsed_from_catalog` `mixed_unit_combo` |

### `elbow-bushing-wall` — زانو بوشن فلزی دیواری

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-wall-855341301` | `855341301` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-wall-855341305` | `855341305` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*25` | `mm:12.7*mm:25` | 0.5 × 0.9843 | 12.7 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-bushing-wall-855341309` | `855341309` | `parsed_from_catalog` `mixed_unit_combo` |

### `elbow-female-wall` — زانو مغزی فلزی دیواری

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-female-wall-855341313` | `855341313` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*20` | `mm:19.05*mm:20` | 0.75 × 0.7874 | 19.05 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-female-wall-855341317` | `855341317` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `elbow-female-wall-855341321` | `855341321` | `parsed_from_catalog` `mixed_unit_combo` |

### `bushing-single` — بوشن یک‌سر فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 12 · unique raw: 12

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341101` | `855341101` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*20` | `mm:19.05*mm:20` | 0.75 × 0.7874 | 19.05 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341105` | `855341105` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*25` | `mm:12.7*mm:25` | 0.5 × 0.9843 | 12.7 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341109` | `855341109` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341113` | `855341113` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*32` | `mm:19.05*mm:32` | 0.75 × 1.2598 | 19.05 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341117` | `855341117` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341121` | `855341121` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/4"*40` | `mm:31.75*mm:40` | 1.25 × 1.5748 | 31.75 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341125` | `855341125` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/2"*50` | `mm:38.1*mm:50` | 1.5 × 1.9685 | 38.1 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341129` | `855341129` | `parsed_from_catalog` `mixed_unit_combo` |
| `2"*63` | `mm:50.8*mm:63` | 2 × 2.4803 | 50.8 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341133` | `855341133` | `parsed_from_catalog` `mixed_unit_combo` |
| `2 1/2"*75` | `mm:63.5*mm:75` | 2.5 × 2.9528 | 63.5 × 75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341137` | `855341137` | `parsed_from_catalog` `mixed_unit_combo` |
| `3"*90` | `mm:76.2*mm:90` | 3 × 3.5433 | 76.2 × 90 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `bushing-single-855341141` | `855341141` | `parsed_from_catalog` `mixed_unit_combo` |
| `4*110` | `mm:101.6*mm:110` | 4 × 4.3307 | 101.6 × 110 | unknown / needs_review | `ambiguous` | `nominal_size_as_printed` | `bushing-single-855341145` | `855341145` | `ambiguous_size` `ambiguous_unit` `mixed_unit_combo` `raw_missing_inch_mark_pdf_confirms` |

### `union-bushing` — مهره ماسوره بوشن فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-855341801` | `855341801` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-855341805` | `855341805` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-855341809` | `855341809` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/4"*40` | `mm:31.75*mm:40` | 1.25 × 1.5748 | 31.75 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-855341813` | `855341813` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/2"*50` | `mm:38.1*mm:50` | 1.5 × 1.9685 | 38.1 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-855341817` | `855341817` | `parsed_from_catalog` `mixed_unit_combo` |
| `2"*63` | `mm:50.8*mm:63` | 2 × 2.4803 | 50.8 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-855341821` | `855341821` | `parsed_from_catalog` `mixed_unit_combo` |

### `union-bushing-combined` — مهره ماسوره تلفیقی بوشن فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-combined-855341901` | `855341901` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-combined-855341909` | `855341909` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-bushing-combined-855341917` | `855341917` | `parsed_from_catalog` `mixed_unit_combo` |

### `union-female-combined` — مهره ماسوره تلفیقی مغزی فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-female-combined-855341905` | `855341905` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-female-combined-855341913` | `855341913` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*32` | `mm:19.05*mm:32` | 0.75 × 1.2598 | 19.05 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-female-combined-855341915` | `855341915` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `union-female-combined-855341921` | `855341921` | `parsed_from_catalog` `mixed_unit_combo` |

### `tee-bushing` — سه‌راهی بوشن فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341601` | `855341601` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*20` | `mm:19.05*mm:20` | 0.75 × 0.7874 | 19.05 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341605` | `855341605` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*25` | `mm:12.7*mm:25` | 0.5 × 0.9843 | 12.7 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341609` | `855341609` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341613` | `855341613` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*32` | `mm:12.7*mm:32` | 0.5 × 1.2598 | 12.7 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341617` | `855341617` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*32` | `mm:19.05*mm:32` | 0.75 × 1.2598 | 19.05 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341621` | `855341621` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341625` | `855341625` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*40` | `mm:25.4*mm:40` | 1 × 1.5748 | 25.4 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341626` | `855341626` | `parsed_from_catalog` `mixed_unit_combo` |
| `1 1/2"*50` | `mm:38.1*mm:50` | 1.5 × 1.9685 | 38.1 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-855341627` | `855341627` | `parsed_from_catalog` `mixed_unit_combo` |

### `tee-female` — سه‌راهی مغزی فلزی

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-female-855341629` | `855341629` | `parsed_from_catalog` `mixed_unit_combo` |

### `tee-bushing-wall` — سه‌راهی بوشن فلزی دیواری

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-wall-855341701` | `855341701` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*25` | `mm:12.7*mm:25` | 0.5 × 0.9843 | 12.7 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-wall-855341705` | `855341705` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-bushing-wall-855341709` | `855341709` | `parsed_from_catalog` `mixed_unit_combo` |

### `tee-female-wall` — سه‌راهی مغزی فلزی دیواری

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-female-wall-855341713` | `855341713` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-female-wall-855341717` | `855341717` | `parsed_from_catalog` `mixed_unit_combo` |

### `union-weld` — مهره ماسوره دوسر جوش

Group: اتصالات پلیمری — فلزی · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `union-weld-855321901` | `855321901` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `union-weld-855321905` | `855321905` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `union-weld-855321909` | `855321909` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `union-weld-855321910` | `855321910` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `union-weld-855321911` | `855321911` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `union-weld-855321913` | `855321913` | `parsed_from_catalog` |

### `valve-brass-female` — شیر مغزی برنجی

Group: شیرهای پلیمری · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-brass-female-861645201` | `861645201` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-brass-female-861645205` | `861645205` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-brass-female-861645209` | `861645209` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-brass-female-861645213` | `861645213` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-brass-female-861645217` | `861645217` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-brass-female-861645221` | `861645221` | `parsed_from_catalog` |

### `valve-weld-45` — شیرفلکه دوسر جوش ۴۵ درجه

Group: شیرهای پلیمری · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-weld-45-861645181` | `861645181` | `parsed_from_catalog` |

### `valve-complete` — شیر فلکه کامل

Group: شیرهای پلیمری · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-complete-861645151` | `861645151` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-complete-861645155` | `861645155` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-complete-861645159` | `861645159` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-complete-861645163` | `861645163` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-complete-861645167` | `861645167` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-complete-861645171` | `861645171` | `parsed_from_catalog` |

### `valve-old-design` — شیر فلکه طرح قدیم

Group: شیرهای پلیمری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-old-design-861645101` | `861645101` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-old-design-861645105` | `861645105` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-old-design-861645109` | `861645109` | `parsed_from_catalog` |

### `valve-complete-clamp` — شیر فلکه کامل بست‌دار

Group: شیرهای پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-complete-clamp-861645175` | `861645175` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-complete-clamp-861645179` | `861645179` | `parsed_from_catalog` |

### `valve-body-upper` — بالا تنه شیرفلکه

Group: شیرهای پلیمری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-upper-855461131` | `855461131` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-upper-855461135` | `855461135` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-upper-855461139` | `855461139` | `parsed_from_catalog` |

### `valve-body-upper-old` — بالا تنه شیر فلکه طرح قدیم

Group: شیرهای پلیمری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-upper-old-855461121` | `855461121` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-upper-old-855461125` | `855461125` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-upper-old-855461129` | `855461129` | `parsed_from_catalog` |

### `valve-body-lower` — پایین تنه شیر فلکه

Group: شیرهای پلیمری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-lower-855461151` | `855461151` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-lower-855461155` | `855461155` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-body-lower-855461159` | `855461159` | `parsed_from_catalog` |

### `valve-handle` — دسته شیرفلکه

Group: شیرهای پلیمری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-handle-855461101` | `855461101` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-handle-855461105` | `855461105` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `valve-handle-855461109` | `855461109` | `parsed_from_catalog` |

### `flange` — فلنج پلیمری

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `flange-855321801` | `855321801` | `parsed_from_catalog` |
| `75` | `mm:75` | 2.9528 | 75 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `flange-855321805` | `855321805` | `parsed_from_catalog` |
| `90` | `mm:90` | 3.5433 | 90 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `flange-855321809` | `855321809` | `parsed_from_catalog` |
| `110` | `mm:110` | 4.3307 | 110 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `flange-855321813` | `855321813` | `parsed_from_catalog` |

### `flange-adapter` — آداپتور فلنج پلیمری

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `flange-adapter-855321831` | `855321831` | `parsed_from_catalog` |
| `75` | `mm:75` | 2.9528 | 75 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `flange-adapter-855321835` | `855321835` | `parsed_from_catalog` |
| `90` | `mm:90` | 3.5433 | 90 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `flange-adapter-855321839` | `855321839` | `parsed_from_catalog` |
| `110` | `mm:110` | 4.3307 | 110 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `flange-adapter-855321843` | `855321843` | `parsed_from_catalog` |

### `pipe-clip` — بست لوله

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clip-807211105` | `807211105` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clip-807211109` | `807211109` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clip-807211113` | `807211113` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clip-807211117` | `807211117` | `parsed_from_catalog` |

### `pipe-clip-double` — بست زوج لوله

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clip-double-807211125` | `807211125` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-clip-double-807211129` | `807211129` | `parsed_from_catalog` |

### `plug-tall-new` — درپوش پایه بلند پلاستیکی طرح جدید

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 2 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-tall-new-807261301` | `807261301` | `parsed_from_catalog` |
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-tall-new-807261305` | `807261305` | `parsed_from_catalog` |

### `plug-tall` — درپوش پایه بلند پلاستیکی

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 6 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-tall-807261401` | `807261401` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-tall-807261405` | `807261405` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-tall-807261409` | `807261409` | `parsed_from_catalog` |
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-tall-807261501` | `807261501` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-tall-807261505` | `807261505` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-tall-807261509` | `807261509` | `parsed_from_catalog` |

### `plug-short` — درپوش پایه کوتاه پلاستیکی

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-short-807261101` | `807261101` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-short-807261105` | `807261105` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-short-807261109` | `807261109` | `parsed_from_catalog` |
| `1 1/4"` | `mm:31.75` | 1.25 | 31.75 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-short-807261113` | `807261113` | `parsed_from_catalog` |
| `1 1/2"` | `mm:38.1` | 1.5 | 38.1 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-short-807261117` | `807261117` | `parsed_from_catalog` |
| `2"` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-short-807261121` | `807261121` | `parsed_from_catalog` |

### `plug-short-oring` — درپوش پایه کوتاه پلاستیکی اُرینگ‌دار

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-short-oring-807261201` | `807261201` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `plug-short-oring-807261205` | `807261205` | `parsed_from_catalog` |

### `installation-template` — شابلون نصب کوتاه

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `installation-template-807311101` | `807311101` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `installation-template-807311104` | `807311104` | `parsed_from_catalog` |

### `radiator-mount-plate` — صفحه نصب رادیاتوری پلیمری

Group: ملزومات لوله‌کشی پلیمری · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `500 mm` | `mm:500` | 19.685 | 500 | unknown / needs_review | `millimetre` | `length_or_dimension` | `radiator-mount-plate-807311107` | `807311107` | `needs_review` `length_dimension_suspected` |

## 3. ایران اتصال — Iran Ettehad (`iran-ettehad`)

- Catalog: `backend/wordpress-plugin/data/catalog.iran-ettehad.json`
- Categories: **11** · variants: **167** · distinct raw sizes: **87** · (category, raw) groups: **167**
- Round-trip matched: **167/167** variants (100.0%); distinct raw matched: 87/87
- Ambiguous: 0 variants / 0 raw () · custom: 0 · needs review: 61 variants / 42 raw
- Cross-brand conflict raw strings present here: `20`
- **Label conflict:** category slug(s) `reducer-mm`, `tee-mm` say «میلی‌متری / mm», but the printed values are nominal-inch; flagged on every row in those categories.

**Iran Ettehad notes.** All numeric `size` values in this catalog are **nominal inch** (welded fittings), including bare `2`, `3`, … `10`, `12`, `15`, `20`
and the `reducer-mm` / `tee-mm` categories. `2/5` is the **decimal-slash form of 2.5 inch** (sequence 2, 2/5, 3, …, 10; IDs such as `cap-2-5`),
not two-fifths. The category slugs/titles/descriptions for `reducer-mm` and `tee-mm` claim millimetre input, which contradicts their values
(2…10, 2/5) and the inch-marked sibling rows; this is flagged `category_label_conflict…` on all 57 rows in those two categories and needs owner/PDF confirmation.
Ranges (`5"*1" تا 5"*4"`, `6"*1" تا 6"*5"`, `8"*2" تا 8"*6"`, `10"*4" تا 10"*8"`) keep `from`/`to` verbatim.
No per-row product codes are printed in the source, so `variantCode` is empty. DN/NPS/OD unknown as everywhere.

### `cap` — کپ (CAP)

Group: اتصالات جوشی · unit: `عدد` · variants: 14 · unique raw: 14

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-2` | — | `parsed_from_catalog` |
| `2/5` | `mm:63.5` | 2.5 | 63.5 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-2-5` | — | `parsed_from_catalog` `decimal_slash_2_5` |
| `3` | `mm:76.2` | 3 | 76.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-3` | — | `parsed_from_catalog` |
| `4` | `mm:101.6` | 4 | 101.6 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-4` | — | `parsed_from_catalog` |
| `5` | `mm:127` | 5 | 127 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-5` | — | `parsed_from_catalog` |
| `6` | `mm:152.4` | 6 | 152.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-6` | — | `parsed_from_catalog` |
| `7` | `mm:177.8` | 7 | 177.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-7` | — | `parsed_from_catalog` |
| `8` | `mm:203.2` | 8 | 203.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-8` | — | `parsed_from_catalog` |
| `10` | `mm:254` | 10 | 254 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-10` | — | `parsed_from_catalog` |
| `5"` | `mm:127` | 5 | 127 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-5in` | — | `parsed_from_catalog` |
| `6"` | `mm:152.4` | 6 | 152.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-6in` | — | `parsed_from_catalog` |
| `8"` | `mm:203.2` | 8 | 203.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-8in` | — | `parsed_from_catalog` |
| `10"` | `mm:254` | 10 | 254 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-10in` | — | `parsed_from_catalog` |
| `12"` | `mm:304.8` | 12 | 304.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `cap-12in` | — | `parsed_from_catalog` |

### `nipple` — سردنده (Nipple)

Group: اتصالات جوشی · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-2` | — | `parsed_from_catalog` |
| `2/5` | `mm:63.5` | 2.5 | 63.5 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-2-5` | — | `parsed_from_catalog` `decimal_slash_2_5` |
| `3` | `mm:76.2` | 3 | 76.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-3` | — | `parsed_from_catalog` |
| `4` | `mm:101.6` | 4 | 101.6 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-4` | — | `parsed_from_catalog` |
| `5` | `mm:127` | 5 | 127 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-5` | — | `parsed_from_catalog` |
| `6` | `mm:152.4` | 6 | 152.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-6` | — | `parsed_from_catalog` |
| `7` | `mm:177.8` | 7 | 177.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-7` | — | `parsed_from_catalog` |
| `8` | `mm:203.2` | 8 | 203.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-8` | — | `parsed_from_catalog` |
| `10` | `mm:254` | 10 | 254 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `nipple-10` | — | `parsed_from_catalog` |

### `double-nipple` — دو سردنده (Double Nipple)

Group: اتصالات جوشی · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-2` | — | `parsed_from_catalog` |
| `2/5` | `mm:63.5` | 2.5 | 63.5 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-2-5` | — | `parsed_from_catalog` `decimal_slash_2_5` |
| `3` | `mm:76.2` | 3 | 76.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-3` | — | `parsed_from_catalog` |
| `4` | `mm:101.6` | 4 | 101.6 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-4` | — | `parsed_from_catalog` |
| `5` | `mm:127` | 5 | 127 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-5` | — | `parsed_from_catalog` |
| `6` | `mm:152.4` | 6 | 152.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-6` | — | `parsed_from_catalog` |
| `7` | `mm:177.8` | 7 | 177.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-7` | — | `parsed_from_catalog` |
| `8` | `mm:203.2` | 8 | 203.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-8` | — | `parsed_from_catalog` |
| `10` | `mm:254` | 10 | 254 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `double-nipple-10` | — | `parsed_from_catalog` |

### `elbow-45` — زانویی ۴۵ درجه (Elbow 45°)

Group: زانویی‌ها · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-2` | — | `parsed_from_catalog` |
| `2/5` | `mm:63.5` | 2.5 | 63.5 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-2-5` | — | `parsed_from_catalog` `decimal_slash_2_5` |
| `3` | `mm:76.2` | 3 | 76.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-3` | — | `parsed_from_catalog` |
| `4` | `mm:101.6` | 4 | 101.6 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-4` | — | `parsed_from_catalog` |
| `5` | `mm:127` | 5 | 127 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-5` | — | `parsed_from_catalog` |
| `6` | `mm:152.4` | 6 | 152.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-6` | — | `parsed_from_catalog` |
| `7` | `mm:177.8` | 7 | 177.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-7` | — | `parsed_from_catalog` |
| `8` | `mm:203.2` | 8 | 203.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-8` | — | `parsed_from_catalog` |
| `10` | `mm:254` | 10 | 254 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow45-10` | — | `parsed_from_catalog` |

### `elbow-180` — زانویی ۱۸۰ درجه (Elbow 180°)

Group: زانویی‌ها · unit: `عدد` · variants: 12 · unique raw: 12

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-2` | — | `parsed_from_catalog` |
| `2/5` | `mm:63.5` | 2.5 | 63.5 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-2-5` | — | `parsed_from_catalog` `decimal_slash_2_5` |
| `3` | `mm:76.2` | 3 | 76.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-3` | — | `parsed_from_catalog` |
| `4` | `mm:101.6` | 4 | 101.6 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-4` | — | `parsed_from_catalog` |
| `5` | `mm:127` | 5 | 127 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-5` | — | `parsed_from_catalog` |
| `6` | `mm:152.4` | 6 | 152.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-6` | — | `parsed_from_catalog` |
| `7` | `mm:177.8` | 7 | 177.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-7` | — | `parsed_from_catalog` |
| `8` | `mm:203.2` | 8 | 203.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-8` | — | `parsed_from_catalog` |
| `10` | `mm:254` | 10 | 254 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-10` | — | `parsed_from_catalog` |
| `12` | `mm:304.8` | 12 | 304.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-12` | — | `parsed_from_catalog` |
| `15` | `mm:381` | 15 | 381 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-15` | — | `parsed_from_catalog` |
| `20` | `mm:508` | 20 | 508 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow180-20` | — | `parsed_from_catalog` |

### `elbow-90` — زانویی ۹۰ درجه (Elbow 90°)

Group: زانویی‌ها · unit: `عدد` · variants: 16 · unique raw: 16

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-2` | — | `parsed_from_catalog` |
| `2/5` | `mm:63.5` | 2.5 | 63.5 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-2-5` | — | `parsed_from_catalog` `decimal_slash_2_5` |
| `3` | `mm:76.2` | 3 | 76.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-3` | — | `parsed_from_catalog` |
| `4` | `mm:101.6` | 4 | 101.6 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-4` | — | `parsed_from_catalog` |
| `5` | `mm:127` | 5 | 127 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-5` | — | `parsed_from_catalog` |
| `6` | `mm:152.4` | 6 | 152.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-6` | — | `parsed_from_catalog` |
| `7` | `mm:177.8` | 7 | 177.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-7` | — | `parsed_from_catalog` |
| `8` | `mm:203.2` | 8 | 203.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-8` | — | `parsed_from_catalog` |
| `10` | `mm:254` | 10 | 254 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-10` | — | `parsed_from_catalog` |
| `5"` | `mm:127` | 5 | 127 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-5in` | — | `parsed_from_catalog` |
| `6"` | `mm:152.4` | 6 | 152.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-6in` | — | `parsed_from_catalog` |
| `8"` | `mm:203.2` | 8 | 203.2 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-8in` | — | `parsed_from_catalog` |
| `10"` | `mm:254` | 10 | 254 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-10in` | — | `parsed_from_catalog` |
| `12"` | `mm:304.8` | 12 | 304.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-12in` | — | `parsed_from_catalog` |
| `14"` | `mm:355.6` | 14 | 355.6 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-14in` | — | `parsed_from_catalog` |
| `16"` | `mm:406.4` | 16 | 406.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `elbow90-16in` | — | `parsed_from_catalog` |

### `reducer-inch` — تبدیل (Reducer) — اینچی

Group: تبدیل و سه‌راهی · unit: `عدد` · variants: 17 · unique raw: 17

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `5"*2"` | `mm:127*mm:50.8` | 5 × 2 | 127 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-5in-2in` | — | `parsed_from_catalog` |
| `5"*2 1/2"` | `mm:127*mm:63.5` | 5 × 2.5 | 127 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-5in-2-1-2in` | — | `parsed_from_catalog` |
| `5"*3"` | `mm:127*mm:76.2` | 5 × 3 | 127 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-5in-3in` | — | `parsed_from_catalog` |
| `5"*4"` | `mm:127*mm:101.6` | 5 × 4 | 127 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-5in-4in` | — | `parsed_from_catalog` |
| `6"*2 1/2"` | `mm:152.4*mm:63.5` | 6 × 2.5 | 152.4 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-6in-2-1-2in` | — | `parsed_from_catalog` |
| `6"*3"` | `mm:152.4*mm:76.2` | 6 × 3 | 152.4 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-6in-3in` | — | `parsed_from_catalog` |
| `6"*4"` | `mm:152.4*mm:101.6` | 6 × 4 | 152.4 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-6in-4in` | — | `parsed_from_catalog` |
| `6"*5"` | `mm:152.4*mm:127` | 6 × 5 | 152.4 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-6in-5in` | — | `parsed_from_catalog` |
| `8"*4"` | `mm:203.2*mm:101.6` | 8 × 4 | 203.2 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-8in-4in` | — | `parsed_from_catalog` |
| `8"*5"` | `mm:203.2*mm:127` | 8 × 5 | 203.2 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-8in-5in` | — | `parsed_from_catalog` |
| `8"*6"` | `mm:203.2*mm:152.4` | 8 × 6 | 203.2 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-8in-6in` | — | `parsed_from_catalog` |
| `10"*5"` | `mm:254*mm:127` | 10 × 5 | 254 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-10in-5in` | — | `parsed_from_catalog` |
| `10"*6"` | `mm:254*mm:152.4` | 10 × 6 | 254 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-10in-6in` | — | `parsed_from_catalog` |
| `10"*8"` | `mm:254*mm:203.2` | 10 × 8 | 254 × 203.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-10in-8in` | — | `parsed_from_catalog` |
| `12"*6"` | `mm:304.8*mm:152.4` | 12 × 6 | 304.8 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-12in-6in` | — | `parsed_from_catalog` |
| `12"*8"` | `mm:304.8*mm:203.2` | 12 × 8 | 304.8 × 203.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-12in-8in` | — | `parsed_from_catalog` |
| `12"*10"` | `mm:304.8*mm:254` | 12 × 10 | 304.8 × 254 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-inch-12in-10in` | — | `parsed_from_catalog` |

### `reducer-mm` — تبدیل (Reducer) — میلی‌متری

Group: تبدیل و سه‌راهی · unit: `عدد` · variants: 29 · unique raw: 29

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2/5*2` | `mm:63.5*mm:50.8` | 2.5 × 2 | 63.5 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-2-5-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `3*2` | `mm:76.2*mm:50.8` | 3 × 2 | 76.2 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-3-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `3*2/5` | `mm:76.2*mm:63.5` | 3 × 2.5 | 76.2 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-3-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `4*2` | `mm:101.6*mm:50.8` | 4 × 2 | 101.6 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-4-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `4*2/5` | `mm:101.6*mm:63.5` | 4 × 2.5 | 101.6 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-4-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `4*3` | `mm:101.6*mm:76.2` | 4 × 3 | 101.6 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-4-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `5*2` | `mm:127*mm:50.8` | 5 × 2 | 127 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-5-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `5*2/5` | `mm:127*mm:63.5` | 5 × 2.5 | 127 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-5-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `5*3` | `mm:127*mm:76.2` | 5 × 3 | 127 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-5-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `5*4` | `mm:127*mm:101.6` | 5 × 4 | 127 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-5-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*2` | `mm:152.4*mm:50.8` | 6 × 2 | 152.4 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-6-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*2/5` | `mm:152.4*mm:63.5` | 6 × 2.5 | 152.4 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-6-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `6*3` | `mm:152.4*mm:76.2` | 6 × 3 | 152.4 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-6-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*4` | `mm:152.4*mm:101.6` | 6 × 4 | 152.4 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-6-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*5` | `mm:152.4*mm:127` | 6 × 5 | 152.4 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-6-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*3` | `mm:177.8*mm:76.2` | 7 × 3 | 177.8 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-7-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*4` | `mm:177.8*mm:101.6` | 7 × 4 | 177.8 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-7-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*5` | `mm:177.8*mm:127` | 7 × 5 | 177.8 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-7-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*6` | `mm:177.8*mm:152.4` | 7 × 6 | 177.8 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-7-6` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `8*3` | `mm:203.2*mm:76.2` | 8 × 3 | 203.2 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-8-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `8*4` | `mm:203.2*mm:101.6` | 8 × 4 | 203.2 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-8-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `8*5` | `mm:203.2*mm:127` | 8 × 5 | 203.2 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-8-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `8*6` | `mm:203.2*mm:152.4` | 8 × 6 | 203.2 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-8-6` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `8*7` | `mm:203.2*mm:177.8` | 8 × 7 | 203.2 × 177.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-8-7` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `10*4` | `mm:254*mm:101.6` | 10 × 4 | 254 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-10-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `10*5` | `mm:254*mm:127` | 10 × 5 | 254 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-10-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `10*6` | `mm:254*mm:152.4` | 10 × 6 | 254 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-10-6` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `10*7` | `mm:254*mm:177.8` | 10 × 7 | 254 × 177.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-10-7` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `10*8` | `mm:254*mm:203.2` | 10 × 8 | 254 × 203.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `reducer-mm-10-8` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |

### `tee-inch` — سه‌راهی (TEE) — اینچی

Group: تبدیل و سه‌راهی · unit: `عدد` · variants: 23 · unique raw: 23

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `8*2` | `mm:203.2*mm:50.8` | 8 × 2 | 203.2 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8-2` | — | `parsed_from_catalog` |
| `8*2/5` | `mm:203.2*mm:63.5` | 8 × 2.5 | 203.2 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8-2-5` | — | `parsed_from_catalog` `decimal_slash_2_5` |
| `8*3` | `mm:203.2*mm:76.2` | 8 × 3 | 203.2 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8-3` | — | `parsed_from_catalog` |
| `8*4` | `mm:203.2*mm:101.6` | 8 × 4 | 203.2 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8-4` | — | `parsed_from_catalog` |
| `8*5` | `mm:203.2*mm:127` | 8 × 5 | 203.2 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8-5` | — | `parsed_from_catalog` |
| `8*6` | `mm:203.2*mm:152.4` | 8 × 6 | 203.2 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8-6` | — | `parsed_from_catalog` |
| `8*7` | `mm:203.2*mm:177.8` | 8 × 7 | 203.2 × 177.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8-7` | — | `parsed_from_catalog` |
| `8*8` | `mm:203.2*mm:203.2` | 8 × 8 | 203.2 × 203.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8-8` | — | `parsed_from_catalog` |
| `10*3` | `mm:254*mm:76.2` | 10 × 3 | 254 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-10-3` | — | `parsed_from_catalog` |
| `10*4` | `mm:254*mm:101.6` | 10 × 4 | 254 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-10-4` | — | `parsed_from_catalog` |
| `10*5` | `mm:254*mm:127` | 10 × 5 | 254 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-10-5` | — | `parsed_from_catalog` |
| `10*6` | `mm:254*mm:152.4` | 10 × 6 | 254 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-10-6` | — | `parsed_from_catalog` |
| `10*7` | `mm:254*mm:177.8` | 10 × 7 | 254 × 177.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-10-7` | — | `parsed_from_catalog` |
| `10*8` | `mm:254*mm:203.2` | 10 × 8 | 254 × 203.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-10-8` | — | `parsed_from_catalog` |
| `10*10` | `mm:254*mm:254` | 10 × 10 | 254 × 254 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-10-10` | — | `parsed_from_catalog` |
| `5"*1" تا 5"*4"` | `range[mm:127*mm:25.4..mm:127*mm:101.6]` | 5 × 1 → 5 × 4 | 127 × 25.4 → 127 × 101.6 | unknown / needs_review | `range` | `range_envelope` | `tee-inch-5in-1in-to-5in-4in` | — | `range_envelope_review` `range_envelope` |
| `5"*5"` | `mm:127*mm:127` | 5 × 5 | 127 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-5in-5in` | — | `parsed_from_catalog` |
| `6"*1" تا 6"*5"` | `range[mm:152.4*mm:25.4..mm:152.4*mm:127]` | 6 × 1 → 6 × 5 | 152.4 × 25.4 → 152.4 × 127 | unknown / needs_review | `range` | `range_envelope` | `tee-inch-6in-1in-to-6in-5in` | — | `range_envelope_review` `range_envelope` |
| `6"*6"` | `mm:152.4*mm:152.4` | 6 × 6 | 152.4 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-6in-6in` | — | `parsed_from_catalog` |
| `8"*2" تا 8"*6"` | `range[mm:203.2*mm:50.8..mm:203.2*mm:152.4]` | 8 × 2 → 8 × 6 | 203.2 × 50.8 → 203.2 × 152.4 | unknown / needs_review | `range` | `range_envelope` | `tee-inch-8in-2in-to-8in-6in` | — | `range_envelope_review` `range_envelope` |
| `8"*8"` | `mm:203.2*mm:203.2` | 8 × 8 | 203.2 × 203.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-8in-8in` | — | `parsed_from_catalog` |
| `10"*4" تا 10"*8"` | `range[mm:254*mm:101.6..mm:254*mm:203.2]` | 10 × 4 → 10 × 8 | 254 × 101.6 → 254 × 203.2 | unknown / needs_review | `range` | `range_envelope` | `tee-inch-10in-4in-to-10in-8in` | — | `range_envelope_review` `range_envelope` |
| `10"*10"` | `mm:254*mm:254` | 10 × 10 | 254 × 254 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-inch-10in-10in` | — | `parsed_from_catalog` |

### `tee-mm` — سه‌راهی (TEE) — میلی‌متری

Group: تبدیل و سه‌راهی · unit: `عدد` · variants: 28 · unique raw: 28

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2*2` | `mm:50.8*mm:50.8` | 2 × 2 | 50.8 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-2-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `2/5*2` | `mm:63.5*mm:50.8` | 2.5 × 2 | 63.5 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-2-5-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `2/5*2/5` | `mm:63.5*mm:63.5` | 2.5 × 2.5 | 63.5 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-2-5-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `3*2` | `mm:76.2*mm:50.8` | 3 × 2 | 76.2 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-3-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `3*2/5` | `mm:76.2*mm:63.5` | 3 × 2.5 | 76.2 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-3-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `3*3` | `mm:76.2*mm:76.2` | 3 × 3 | 76.2 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-3-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `4*2` | `mm:101.6*mm:50.8` | 4 × 2 | 101.6 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-4-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `4*2/5` | `mm:101.6*mm:63.5` | 4 × 2.5 | 101.6 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-4-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `4*3` | `mm:101.6*mm:76.2` | 4 × 3 | 101.6 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-4-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `4*4` | `mm:101.6*mm:101.6` | 4 × 4 | 101.6 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-4-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `5*2` | `mm:127*mm:50.8` | 5 × 2 | 127 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-5-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `5*2/5` | `mm:127*mm:63.5` | 5 × 2.5 | 127 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-5-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `5*3` | `mm:127*mm:76.2` | 5 × 3 | 127 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-5-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `5*4` | `mm:127*mm:101.6` | 5 × 4 | 127 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-5-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `5*5` | `mm:127*mm:127` | 5 × 5 | 127 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-5-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*2` | `mm:152.4*mm:50.8` | 6 × 2 | 152.4 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-6-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*2/5` | `mm:152.4*mm:63.5` | 6 × 2.5 | 152.4 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-6-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `6*3` | `mm:152.4*mm:76.2` | 6 × 3 | 152.4 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-6-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*4` | `mm:152.4*mm:101.6` | 6 × 4 | 152.4 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-6-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*5` | `mm:152.4*mm:127` | 6 × 5 | 152.4 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-6-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `6*6` | `mm:152.4*mm:152.4` | 6 × 6 | 152.4 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-6-6` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*2` | `mm:177.8*mm:50.8` | 7 × 2 | 177.8 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-7-2` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*2/5` | `mm:177.8*mm:63.5` | 7 × 2.5 | 177.8 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-7-2-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` `decimal_slash_2_5` |
| `7*3` | `mm:177.8*mm:76.2` | 7 × 3 | 177.8 × 76.2 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-7-3` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*4` | `mm:177.8*mm:101.6` | 7 × 4 | 177.8 × 101.6 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-7-4` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*5` | `mm:177.8*mm:127` | 7 × 5 | 177.8 × 127 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-7-5` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*6` | `mm:177.8*mm:152.4` | 7 × 6 | 177.8 × 152.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-7-6` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |
| `7*7` | `mm:177.8*mm:177.8` | 7 × 7 | 177.8 × 177.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `tee-mm-7-7` | — | `needs_review` `category_label_conflict_category_says_mm_but_values_are_nominal_inch` |

### `springer` — تبدیل آتش‌نشانی (اسپرینگر) مانیسمان

Group: اقلام ویژه · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3*2/5` | `mm:76.2*mm:63.5` | 3 × 2.5 | 76.2 × 63.5 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `springer-3x2-5` | — | `parsed_from_catalog` `decimal_slash_2_5` |

## 4. نیوپایپ — Newpipe (`newpipe`)

- Catalog: `backend/wordpress-plugin/data/catalog.newpipe.json`
- Categories: **135** · variants: **551** · distinct raw sizes: **184** · (category, raw) groups: **546**
- Round-trip matched: **551/551** variants (100.0%); distinct raw matched: 184/184
- Ambiguous: 0 variants / 0 raw () · custom: 0 · needs review: 78 variants / 31 raw
- Cross-brand conflict raw strings present here: `20`

**Newpipe notes.** Bare 16–63 values are **millimetres** (pipes, press/clamp/coupling fittings, rings); explicit `"` values are inch threads/valves.
Mixed combos (212 variants, flagged `mixed_unit_combo`) follow the pipe side first: `20*1/2"`, `32*1"`, `63*2"`; `1/2"*1"` is inch × inch. `2b`…`12b` are **manifold branch counts**, not diameters
(58 variants); `(2b)`…`(10b)` are branch qualifiers on valve/tee rows. `TF-6`, `TF-9`, `TF-34`, `دیجیتال 1` are actuator models;
`آبی`, `قرمز`, `آچار…` are colours/accessory names — all 66 non-dimensional variants are kept verbatim, not discarded.
`(طول توپیچ 10mm)`…`(50mm)` are hex-socket length qualifiers on `1/2"` rows; `(طرح B)` is a series qualifier. `M10` / `M10*1"`… are metric thread designations.
`9-12`…`9-63` are foam range rows (mm), not single sizes. All these are flagged and never treated as diameters.

### `pipe-pex-al-pex` — لوله پنج‌لایه PEX-AL-PEX

Group: لوله‌های پنج‌لایه · unit: `متر` · variants: 8 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pex-al-pex-813121016` | `813121016` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pex-al-pex-813121020` | `813121020` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pex-al-pex-813121025` | `813121025` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pex-al-pex-813121032` | `813121032` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pex-al-pex-813121041` | `813121041` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pex-al-pex-813121040` | `813121040` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pex-al-pex-813121050` | `813121050` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pex-al-pex-813121063` | `813121063` | `parsed_from_catalog` |

### `pipe-pert-al-pert` — لوله پنج‌لایه PERT-AL-PERT

Group: لوله‌های پنج‌لایه · unit: `متر` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pert-al-pert-813141016` | `813141016` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pert-al-pert-813141020` | `813141020` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pert-al-pert-813141025` | `813141025` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `pipe-pert-al-pert-813141032` | `813141032` | `parsed_from_catalog` |

### `threaded-socket-male-female-hex` — مغزی روپیچ توپیچ (آلن‌خور)

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2" (طول توپیچ 10mm)` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-socket-male-female-hex-855121180` | `855121180` | `parsed_from_catalog` |
| `1/2" (طول توپیچ 15mm)` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-socket-male-female-hex-855121182` | `855121182` | `parsed_from_catalog` |
| `1/2" (طول توپیچ 25mm)` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-socket-male-female-hex-855121186` | `855121186` | `parsed_from_catalog` |
| `1/2" (طول توپیچ 30mm)` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-socket-male-female-hex-855121188` | `855121188` | `parsed_from_catalog` |
| `1/2" (طول توپیچ 40mm)` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-socket-male-female-hex-855121190` | `855121190` | `parsed_from_catalog` |
| `1/2" (طول توپیچ 50mm)` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-socket-male-female-hex-855121192` | `855121192` | `parsed_from_catalog` |

### `threaded-reducer-female-male` — تبدیل توپیچ روپیچ

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2" روپیچ * 3/4" توپیچ` | `mm:12.7*mm:19.05` | 0.5 × 0.75 | 12.7 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-female-male-855121202` | `855121202` | `parsed_from_catalog` |
| `3/4" روپیچ * 1" توپیچ` | `mm:19.05*mm:25.4` | 0.75 × 1 | 19.05 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-female-male-855121224` | `855121224` | `parsed_from_catalog` |

### `threaded-reducer-male-female` — تبدیل روپیچ توپیچ

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 11 · unique raw: 11

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2" توپیچ * 3/4" روپیچ (طرح B)` | `mm:12.7*mm:19.05` | 0.5 × 0.75 | 12.7 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121222` | `855121222` | `parsed_from_catalog` |
| `1/2" توپیچ * 1" روپیچ` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121232` | `855121232` | `parsed_from_catalog` |
| `3/4" توپیچ * 1" روپیچ (طرح B)` | `mm:19.05*mm:25.4` | 0.75 × 1 | 19.05 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121235` | `855121235` | `parsed_from_catalog` |
| `1" توپیچ * 1 1/4" روپیچ` | `mm:25.4*mm:31.75` | 1 × 1.25 | 25.4 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121244` | `855121244` | `parsed_from_catalog` |
| `3/4" توپیچ * 1 1/4" روپیچ` | `mm:19.05*mm:31.75` | 0.75 × 1.25 | 19.05 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121242` | `855121242` | `parsed_from_catalog` |
| `1" توپیچ * 1 1/2" روپیچ` | `mm:25.4*mm:38.1` | 1 × 1.5 | 25.4 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121254` | `855121254` | `parsed_from_catalog` |
| `1 1/4" توپیچ * 1 1/2" روپیچ` | `mm:31.75*mm:38.1` | 1.25 × 1.5 | 31.75 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121256` | `855121256` | `parsed_from_catalog` |
| `1 1/4" توپیچ * 2" روپیچ` | `mm:31.75*mm:50.8` | 1.25 × 2 | 31.75 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121264` | `855121264` | `parsed_from_catalog` |
| `1 1/2" توپیچ * 2" روپیچ` | `mm:38.1*mm:50.8` | 1.5 × 2 | 38.1 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121266` | `855121266` | `parsed_from_catalog` |
| `3/4" توپیچ * 1" روپیچ` | `mm:19.05*mm:25.4` | 0.75 × 1 | 19.05 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121234` | `855121234` | `parsed_from_catalog` |
| `1 1/4" توپیچ * 1" روپیچ` | `mm:31.75*mm:25.4` | 1.25 × 1 | 31.75 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-reducer-male-female-855121236` | `855121236` | `parsed_from_catalog` |

### `threaded-elbow-45` — زانو چپقی رزوه‌ای

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-elbow-45-855121402` | `855121402` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-elbow-45-855121404` | `855121404` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-elbow-45-855121406` | `855121406` | `parsed_from_catalog` |

### `air-vent-elbow` — چپقی مخصوص محفظه هواگیری

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1" روپیچ * 1/2" توپیچ` | `mm:25.4*mm:12.7` | 1 × 0.5 | 25.4 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `air-vent-elbow-855121432` | `855121432` | `parsed_from_catalog` |

### `air-vent-elbow-adjustable` — چپقی با مهره تنظیم مخصوص محفظه هواگیری

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1" روپیچ * 1/2" توپیچ` | `mm:25.4*mm:12.7` | 1 × 0.5 | 25.4 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `air-vent-elbow-adjustable-855121442` | `855121442` | `parsed_from_catalog` |

### `threaded-tee-female` — سه‌راهی توپیچ رزوه‌ای

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-tee-female-855121502` | `855121502` | `parsed_from_catalog` |

### `threaded-tee-female-male` — سه‌راهی توپیچ روپیچ رزوه‌ای

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*1"*1/2"` | `mm:12.7*mm:25.4*mm:12.7` | 0.5 × 1 × 0.5 | 12.7 × 25.4 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-tee-female-male-855121542` | `855121542` | `parsed_from_catalog` |

### `threaded-union` — مهره ماسوره رزوه‌ای

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3/4"*3/4"` | `mm:19.05*mm:19.05` | 0.75 × 0.75 | 19.05 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-union-855121702` | `855121702` | `parsed_from_catalog` |
| `1"*1"` | `mm:25.4*mm:25.4` | 1 × 1 | 25.4 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-union-855121706` | `855121706` | `parsed_from_catalog` |

### `threaded-female-socket` — مغزی رزوه‌ای

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-855121102` | `855121102` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-855121104` | `855121104` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-855121106` | `855121106` | `parsed_from_catalog` |
| `1 1/4"` | `mm:31.75` | 1.25 | 31.75 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-855121108` | `855121108` | `parsed_from_catalog` |
| `1 1/2"` | `mm:38.1` | 1.5 | 38.1 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-855121110` | `855121110` | `parsed_from_catalog` |
| `2"` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-855121112` | `855121112` | `parsed_from_catalog` |

### `threaded-female-socket-long` — مغزی بلند با طول ۵۰ میلی‌متر

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-long-855121132` | `855121132` | `parsed_from_catalog` |

### `threaded-female-reducer-male` — مغزی تبدیل روپیچ

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*3/4"` | `mm:12.7*mm:19.05` | 0.5 × 0.75 | 12.7 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-female-reducer-male-855121142` | `855121142` | `parsed_from_catalog` |
| `1"*3/4"` | `mm:25.4*mm:19.05` | 1 × 0.75 | 25.4 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-female-reducer-male-855121144` | `855121144` | `parsed_from_catalog` |
| `1"*1 1/4"` | `mm:25.4*mm:31.75` | 1 × 1.25 | 25.4 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `threaded-female-reducer-male-855121148` | `855121148` | `parsed_from_catalog` |

### `threaded-female-socket-male-female` — مغزی روپیچ توپیچ

Group: اتصالات رزوه‌ای · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-male-female-855121160` | `855121160` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-male-female-855121162` | `855121162` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-male-female-855121164` | `855121164` | `parsed_from_catalog` |
| `1 1/4"` | `mm:31.75` | 1.25 | 31.75 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `threaded-female-socket-male-female-855121166` | `855121166` | `parsed_from_catalog` |

### `press-reducing-tee` — سه‌راهی تبدیل پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 25 · unique raw: 25

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*20*16` | `mm:16*mm:20*mm:16` | 0.6299 × 0.7874 × 0.6299 | 16 × 20 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141522` | `855141522` | `parsed_from_catalog` |
| `16*16*20` | `mm:16*mm:16*mm:20` | 0.6299 × 0.6299 × 0.7874 | 16 × 16 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141530` | `855141530` | `parsed_from_catalog` |
| `20*16*20` | `mm:20*mm:16*mm:20` | 0.7874 × 0.6299 × 0.7874 | 20 × 16 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141534` | `855141534` | `parsed_from_catalog` |
| `16*20*20` | `mm:16*mm:20*mm:20` | 0.6299 × 0.7874 × 0.7874 | 16 × 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141536` | `855141536` | `parsed_from_catalog` |
| `16*16*25` | `mm:16*mm:16*mm:25` | 0.6299 × 0.6299 × 0.9843 | 16 × 16 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141550` | `855141550` | `parsed_from_catalog` |
| `20*16*25` | `mm:20*mm:16*mm:25` | 0.7874 × 0.6299 × 0.9843 | 20 × 16 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141552` | `855141552` | `parsed_from_catalog` |
| `25*16*25` | `mm:25*mm:16*mm:25` | 0.9843 × 0.6299 × 0.9843 | 25 × 16 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141554` | `855141554` | `parsed_from_catalog` |
| `20*20*25` | `mm:20*mm:20*mm:25` | 0.7874 × 0.7874 × 0.9843 | 20 × 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141556` | `855141556` | `parsed_from_catalog` |
| `25*20*25` | `mm:25*mm:20*mm:25` | 0.9843 × 0.7874 × 0.9843 | 25 × 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141558` | `855141558` | `parsed_from_catalog` |
| `32*16*25` | `mm:32*mm:16*mm:25` | 1.2598 × 0.6299 × 0.9843 | 32 × 16 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141570` | `855141570` | `parsed_from_catalog` |
| `32*16*32` | `mm:32*mm:16*mm:32` | 1.2598 × 0.6299 × 1.2598 | 32 × 16 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141572` | `855141572` | `parsed_from_catalog` |
| `32*20*32` | `mm:32*mm:20*mm:32` | 1.2598 × 0.7874 × 1.2598 | 32 × 20 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141580` | `855141580` | `parsed_from_catalog` |
| `25*25*32` | `mm:25*mm:25*mm:32` | 0.9843 × 0.9843 × 1.2598 | 25 × 25 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141586` | `855141586` | `parsed_from_catalog` |
| `32*25*32` | `mm:32*mm:25*mm:32` | 1.2598 × 0.9843 × 1.2598 | 32 × 25 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141588` | `855141588` | `parsed_from_catalog` |
| `32*20*25` | `mm:32*mm:20*mm:25` | 1.2598 × 0.7874 × 0.9843 | 32 × 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141578` | `855141578` | `parsed_from_catalog` |
| `32*25*20` | `mm:32*mm:25*mm:20` | 1.2598 × 0.9843 × 0.7874 | 32 × 25 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141584` | `855141584` | `parsed_from_catalog` |
| `40*20*40` | `mm:40*mm:20*mm:40` | 1.5748 × 0.7874 × 1.5748 | 40 × 20 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141610` | `855141610` | `parsed_from_catalog` |
| `40*25*40` | `mm:40*mm:25*mm:40` | 1.5748 × 0.9843 × 1.5748 | 40 × 25 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141614` | `855141614` | `parsed_from_catalog` |
| `32*32*40` | `mm:32*mm:32*mm:40` | 1.2598 × 1.2598 × 1.5748 | 32 × 32 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141618` | `855141618` | `parsed_from_catalog` |
| `40*32*40` | `mm:40*mm:32*mm:40` | 1.5748 × 1.2598 × 1.5748 | 40 × 32 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141620` | `855141620` | `parsed_from_catalog` |
| `50*25*50` | `mm:50*mm:25*mm:50` | 1.9685 × 0.9843 × 1.9685 | 50 × 25 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141640` | `855141640` | `parsed_from_catalog` |
| `50*32*50` | `mm:50*mm:32*mm:50` | 1.9685 × 1.2598 × 1.9685 | 50 × 32 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141650` | `855141650` | `parsed_from_catalog` |
| `50*40*50` | `mm:50*mm:40*mm:50` | 1.9685 × 1.5748 × 1.9685 | 50 × 40 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141660` | `855141660` | `parsed_from_catalog` |
| `63*25*63` | `mm:63*mm:25*mm:63` | 2.4803 × 0.9843 × 2.4803 | 63 × 25 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141670` | `855141670` | `parsed_from_catalog` |
| `63*32*63` | `mm:63*mm:32*mm:63` | 2.4803 × 1.2598 × 2.4803 | 63 × 32 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-tee-855141680` | `855141680` | `parsed_from_catalog` |

### `press-tee-male-thread` — سه‌راهی روپیچ پرسی (مخصوص شیر توکار)

Group: اتصالات پرسی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16*1/2"` | `mm:16*mm:16*mm:12.7` | 0.6299 × 0.6299 × 0.5 | 16 × 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-male-thread-855161552` | `855161552` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-elbow-flange-female` — زانو صفحه‌دار توپیچ پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-flange-female-855163402` | `855163402` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-flange-female-855163410` | `855163410` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-elbow-flange-male` — زانو صفحه‌دار روپیچ پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*3/4"` | `mm:16*mm:19.05` | 0.6299 × 0.75 | 16 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-flange-male-855163304` | `855163304` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-flange-male-855163312` | `855163312` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-tee-flange-female-90` — سه‌راهی ۹۰ درجه صفحه‌دار توپیچ پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-flange-female-90-855163642` | `855163642` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-flange-female-90-855163650` | `855163650` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-coupling` — بوشن پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16` | `mm:16*mm:16` | 0.6299 × 0.6299 | 16 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-coupling-855141102` | `855141102` | `parsed_from_catalog` |
| `20*20` | `mm:20*mm:20` | 0.7874 × 0.7874 | 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-coupling-855141104` | `855141104` | `parsed_from_catalog` |
| `25*25` | `mm:25*mm:25` | 0.9843 × 0.9843 | 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-coupling-855141106` | `855141106` | `parsed_from_catalog` |
| `32*32` | `mm:32*mm:32` | 1.2598 × 1.2598 | 32 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-coupling-855141108` | `855141108` | `parsed_from_catalog` |
| `40*40` | `mm:40*mm:40` | 1.5748 × 1.5748 | 40 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-coupling-855141110` | `855141110` | `parsed_from_catalog` |
| `50*50` | `mm:50*mm:50` | 1.9685 × 1.9685 | 50 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-coupling-855141112` | `855141112` | `parsed_from_catalog` |
| `63*63` | `mm:63*mm:63` | 2.4803 × 2.4803 | 63 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-coupling-855141114` | `855141114` | `parsed_from_catalog` |

### `press-coupling-long` — بوشن پرسی با طول ۷ سانتی‌متر

Group: اتصالات پرسی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-coupling-long-855141092` | `855141092` | `parsed_from_catalog` |

### `press-reducing-coupling` — بوشن تبدیل پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 11 · unique raw: 11

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*20` | `mm:16*mm:20` | 0.6299 × 0.7874 | 16 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141122` | `855141122` | `parsed_from_catalog` |
| `16*25` | `mm:16*mm:25` | 0.6299 × 0.9843 | 16 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141124` | `855141124` | `parsed_from_catalog` |
| `20*25` | `mm:20*mm:25` | 0.7874 × 0.9843 | 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141126` | `855141126` | `parsed_from_catalog` |
| `20*32` | `mm:20*mm:32` | 0.7874 × 1.2598 | 20 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141130` | `855141130` | `parsed_from_catalog` |
| `25*32` | `mm:25*mm:32` | 0.9843 × 1.2598 | 25 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141132` | `855141132` | `parsed_from_catalog` |
| `25*40` | `mm:25*mm:40` | 0.9843 × 1.5748 | 25 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141138` | `855141138` | `parsed_from_catalog` |
| `32*40` | `mm:32*mm:40` | 1.2598 × 1.5748 | 32 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141140` | `855141140` | `parsed_from_catalog` |
| `32*50` | `mm:32*mm:50` | 1.2598 × 1.9685 | 32 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141148` | `855141148` | `parsed_from_catalog` |
| `40*50` | `mm:40*mm:50` | 1.5748 × 1.9685 | 40 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141150` | `855141150` | `parsed_from_catalog` |
| `40*63` | `mm:40*mm:63` | 1.5748 × 2.4803 | 40 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141160` | `855141160` | `parsed_from_catalog` |
| `50*63` | `mm:50*mm:63` | 1.9685 × 2.4803 | 50 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-reducing-coupling-855141162` | `855141162` | `parsed_from_catalog` |

### `press-elbow-90` — زانو ۹۰ درجه پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16` | `mm:16*mm:16` | 0.6299 × 0.6299 | 16 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-855141302` | `855141302` | `parsed_from_catalog` |
| `20*20` | `mm:20*mm:20` | 0.7874 × 0.7874 | 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-855141304` | `855141304` | `parsed_from_catalog` |
| `25*25` | `mm:25*mm:25` | 0.9843 × 0.9843 | 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-855141306` | `855141306` | `parsed_from_catalog` |
| `32*32` | `mm:32*mm:32` | 1.2598 × 1.2598 | 32 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-855141308` | `855141308` | `parsed_from_catalog` |
| `40*40` | `mm:40*mm:40` | 1.5748 × 1.5748 | 40 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-855141310` | `855141310` | `parsed_from_catalog` |
| `50*50` | `mm:50*mm:50` | 1.9685 × 1.9685 | 50 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-855141312` | `855141312` | `parsed_from_catalog` |
| `63*63` | `mm:63*mm:63` | 2.4803 × 2.4803 | 63 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-855141314` | `855141314` | `parsed_from_catalog` |

### `press-tee` — سه‌راهی پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16*16` | `mm:16*mm:16*mm:16` | 0.6299 × 0.6299 × 0.6299 | 16 × 16 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-855141502` | `855141502` | `parsed_from_catalog` |
| `20*20*20` | `mm:20*mm:20*mm:20` | 0.7874 × 0.7874 × 0.7874 | 20 × 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-855141504` | `855141504` | `parsed_from_catalog` |
| `25*25*25` | `mm:25*mm:25*mm:25` | 0.9843 × 0.9843 × 0.9843 | 25 × 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-855141506` | `855141506` | `parsed_from_catalog` |
| `32*32*32` | `mm:32*mm:32*mm:32` | 1.2598 × 1.2598 × 1.2598 | 32 × 32 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-855141508` | `855141508` | `parsed_from_catalog` |
| `40*40*40` | `mm:40*mm:40*mm:40` | 1.5748 × 1.5748 × 1.5748 | 40 × 40 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-855141510` | `855141510` | `parsed_from_catalog` |
| `50*50*50` | `mm:50*mm:50*mm:50` | 1.9685 × 1.9685 × 1.9685 | 50 × 50 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-855141512` | `855141512` | `parsed_from_catalog` |
| `63*63*63` | `mm:63*mm:63*mm:63` | 2.4803 × 2.4803 × 2.4803 | 63 × 63 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-855141514` | `855141514` | `parsed_from_catalog` |

### `press-adapter-female` — رابط توپیچ پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 10 · unique raw: 10

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161202` | `855161202` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161210` | `855161210` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161212` | `855161212` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161224` | `855161224` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161226` | `855161226` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161236` | `855161236` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1 1/4"` | `mm:32*mm:31.75` | 1.2598 × 1.25 | 32 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161238` | `855161238` | `parsed_from_catalog` `mixed_unit_combo` |
| `40*1 1/2"` | `mm:40*mm:38.1` | 1.5748 × 1.5 | 40 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161250` | `855161250` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161258` | `855161258` | `parsed_from_catalog` `mixed_unit_combo` |
| `63*2"` | `mm:63*mm:50.8` | 2.4803 × 2 | 63 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-855161268` | `855161268` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-elbow-90-male` — زانو ۹۰ درجه روپیچ پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-male-855161302` | `855161302` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-male-855161310` | `855161310` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-male-855161312` | `855161312` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-male-855161324` | `855161324` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-male-855161326` | `855161326` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-male-855161336` | `855161336` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-elbow-45` — زانو چپقی پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161402` | `855161402` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161410` | `855161410` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161412` | `855161412` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161424` | `855161424` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161426` | `855161426` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*3/4"` | `mm:32*mm:19.05` | 1.2598 × 0.75 | 32 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161434` | `855161434` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161436` | `855161436` | `parsed_from_catalog` `mixed_unit_combo` |
| `40*1 1/2"` | `mm:40*mm:38.1` | 1.5748 × 1.5 | 40 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161450` | `855161450` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-45-855161458` | `855161458` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-tee-wall-female` — سه‌راهی صفحه‌دار توپیچ پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-female-855163602` | `855163602` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-female-855163610` | `855163610` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-tee-wall-90` — سه‌راهی ۹۰ درجه دیواری پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-90-855162642` | `855162642` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-90-855162650` | `855162650` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-tee-wall-reducing-90` — سه‌راهی ۹۰ درجه دیواری تبدیلی پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20*1/2"*16` | `mm:20*mm:12.7*mm:16` | 0.7874 × 0.5 × 0.6299 | 20 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-reducing-90-855162670` | `855162670` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1/2"*20` | `mm:16*mm:12.7*mm:20` | 0.6299 × 0.5 × 0.7874 | 16 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-reducing-90-855162662` | `855162662` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-elbow-wall` — زانو دیواری پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-wall-855162402` | `855162402` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-wall-855162410` | `855162410` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-wall-855162424` | `855162424` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-wall-855162436` | `855162436` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-tee-wall` — سه‌راهی دیواری پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-855162602` | `855162602` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-855162610` | `855162610` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-tee-wall-parallel` — سه‌راهی دیواری موازی پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-wall-parallel-855162682` | `855162682` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-end-cap` — درپوش پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-end-cap-855141902` | `855141902` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-end-cap-855141904` | `855141904` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-end-cap-855141906` | `855141906` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-end-cap-855141908` | `855141908` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-end-cap-855141910` | `855141910` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-end-cap-855141912` | `855141912` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-end-cap-855141914` | `855141914` | `parsed_from_catalog` |

### `press-adapter-male` — رابط روپیچ پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 11 · unique raw: 11

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161102` | `855161102` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161110` | `855161110` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161112` | `855161112` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1/2"` | `mm:25*mm:12.7` | 0.9843 × 0.5 | 25 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161122` | `855161122` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161124` | `855161124` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161126` | `855161126` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161136` | `855161136` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1 1/4"` | `mm:32*mm:31.75` | 1.2598 × 1.25 | 32 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161138` | `855161138` | `parsed_from_catalog` `mixed_unit_combo` |
| `40*1 1/4"` | `mm:40*mm:31.75` | 1.5748 × 1.25 | 40 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161148` | `855161148` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161158` | `855161158` | `parsed_from_catalog` `mixed_unit_combo` |
| `63*2"` | `mm:63*mm:50.8` | 2.4803 × 2 | 63 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-male-855161168` | `855161168` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-elbow-90-male-adjustable` — زانو ۹۰ درجه روپیچ پرسی با مهره تنظیم

Group: اتصالات پرسی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-male-adjustable-855161356` | `855161356` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-elbow-90-male-adjustable-855161366` | `855161366` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-tee-female` — سه‌راهی توپیچ پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-female-855161602` | `855161602` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-female-855161610` | `855161610` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1/2"*25` | `mm:25*mm:12.7*mm:25` | 0.9843 × 0.5 × 0.9843 | 25 × 12.7 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-female-855161620` | `855161620` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"*25` | `mm:25*mm:19.05*mm:25` | 0.9843 × 0.75 × 0.9843 | 25 × 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-female-855161622` | `855161622` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*3/4"*32` | `mm:32*mm:19.05*mm:32` | 1.2598 × 0.75 × 1.2598 | 32 × 19.05 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-female-855161632` | `855161632` | `parsed_from_catalog` `mixed_unit_combo` |
| `40*3/4"*40` | `mm:40*mm:19.05*mm:40` | 1.5748 × 0.75 × 1.5748 | 40 × 19.05 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-female-855161642` | `855161642` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1"*50` | `mm:50*mm:25.4*mm:50` | 1.9685 × 1 × 1.9685 | 50 × 25.4 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-tee-female-855161656` | `855161656` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-adapter-female-union` — رابط توپیچ با مهره ماسوره پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-union-855161772` | `855161772` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-union-855161774` | `855161774` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-union-855161778` | `855161778` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-union-855161786` | `855161786` | `parsed_from_catalog` `mixed_unit_combo` |
| `40*1 1/4"` | `mm:40*mm:31.75` | 1.5748 × 1.25 | 40 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-union-855161788` | `855161788` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-adapter-female-union-855161790` | `855161790` | `parsed_from_catalog` `mixed_unit_combo` |

### `press-union` — مهره ماسوره پرسی

Group: اتصالات پرسی · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161702` | `855161702` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161710` | `855161710` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161712` | `855161712` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161724` | `855161724` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161726` | `855161726` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161736` | `855161736` | `parsed_from_catalog` `mixed_unit_combo` |
| `40*1 1/4"` | `mm:40*mm:31.75` | 1.5748 × 1.25 | 40 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161748` | `855161748` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161760` | `855161760` | `parsed_from_catalog` `mixed_unit_combo` |
| `63*2"` | `mm:63*mm:50.8` | 2.4803 × 2 | 63 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `press-union-855161768` | `855161768` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-adapter-female` — رابط توپیچ کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 5 · unique raw: 5

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-female-855211202` | `855211202` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-female-855211210` | `855211210` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-female-855211212` | `855211212` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-female-855211224` | `855211224` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-female-855211236` | `855211236` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-adapter-male` — رابط روپیچ کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-male-855211102` | `855211102` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-male-855211110` | `855211110` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1/2"` | `mm:25*mm:12.7` | 0.9843 × 0.5 | 25 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-male-855211122` | `855211122` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-male-855211124` | `855211124` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-male-855211112` | `855211112` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-male-855211136` | `855211136` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-adapter-male-855211126` | `855211126` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-union` — مهره ماسوره کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-union-855211702` | `855211702` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-union-855211710` | `855211710` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-union-855211712` | `855211712` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-union-855211724` | `855211724` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-union-855211726` | `855211726` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-union-855211736` | `855211736` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-straight` — بوشن ساده کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16` | `mm:16*mm:16` | 0.6299 × 0.6299 | 16 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-straight-855181102` | `855181102` | `parsed_from_catalog` |
| `20*20` | `mm:20*mm:20` | 0.7874 × 0.7874 | 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-straight-855181104` | `855181104` | `parsed_from_catalog` |
| `25*25` | `mm:25*mm:25` | 0.9843 × 0.9843 | 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-straight-855181106` | `855181106` | `parsed_from_catalog` |
| `32*32` | `mm:32*mm:32` | 1.2598 × 1.2598 | 32 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-straight-855181108` | `855181108` | `parsed_from_catalog` |

### `coupling-reducing` — بوشن تبدیل کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*20` | `mm:16*mm:20` | 0.6299 × 0.7874 | 16 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-855181122` | `855181122` | `parsed_from_catalog` |
| `16*25` | `mm:16*mm:25` | 0.6299 × 0.9843 | 16 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-855181124` | `855181124` | `parsed_from_catalog` |
| `20*25` | `mm:20*mm:25` | 0.7874 × 0.9843 | 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-855181126` | `855181126` | `parsed_from_catalog` |
| `25*32` | `mm:25*mm:32` | 0.9843 × 1.2598 | 25 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-855181132` | `855181132` | `parsed_from_catalog` |

### `coupling-elbow-90` — زانو ۹۰ درجه کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16` | `mm:16*mm:16` | 0.6299 × 0.6299 | 16 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-855181302` | `855181302` | `parsed_from_catalog` |
| `20*20` | `mm:20*mm:20` | 0.7874 × 0.7874 | 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-855181304` | `855181304` | `parsed_from_catalog` |
| `25*25` | `mm:25*mm:25` | 0.9843 × 0.9843 | 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-855181306` | `855181306` | `parsed_from_catalog` |
| `32*32` | `mm:32*mm:32` | 1.2598 × 1.2598 | 32 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-855181308` | `855181308` | `parsed_from_catalog` |

### `coupling-tee-female` — سه‌راهی توپیچ کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-female-855211602` | `855211602` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-female-855211610` | `855211610` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"*25` | `mm:25*mm:19.05*mm:25` | 0.9843 × 0.75 × 0.9843 | 25 × 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-female-855211622` | `855211622` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"*32` | `mm:32*mm:25.4*mm:32` | 1.2598 × 1 × 1.2598 | 32 × 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-female-855211634` | `855211634` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-elbow-wall-female` — زانو صفحه‌دار توپیچ کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-wall-female-855213402` | `855213402` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-wall-female-855213410` | `855213410` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-elbow-wall-male` — زانو صفحه‌دار روپیچ کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*3/4"` | `mm:16*mm:19.05` | 0.6299 × 0.75 | 16 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-wall-male-855213304` | `855213304` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-tee-wall-female` — سه‌راهی صفحه‌دار توپیچ کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-female-855213602` | `855213602` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-female-855213610` | `855213610` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-tee-wall-90` — سه‌راهی ۹۰ درجه دیواری کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-90-855212642` | `855212642` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-90-855212650` | `855212650` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-tee-wall-reducing-90` — سه‌راهی ۹۰ درجه دیواری تبدیلی کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20*1/2"*16` | `mm:20*mm:12.7*mm:16` | 0.7874 × 0.5 × 0.6299 | 20 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-reducing-90-855212670` | `855212670` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1/2"*20` | `mm:16*mm:12.7*mm:20` | 0.6299 × 0.5 × 0.7874 | 16 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-reducing-90-855212662` | `855212662` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-elbow-wall` — زانو دیواری کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-wall-855212402` | `855212402` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-wall-855212410` | `855212410` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-wall-855212424` | `855212424` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-wall-855212436` | `855212436` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-tee-wall` — سه‌راهی دیواری کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-855212602` | `855212602` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"*20` | `mm:20*mm:12.7*mm:20` | 0.7874 × 0.5 × 0.7874 | 20 × 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-855212610` | `855212610` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-tee-wall-parallel` — سه‌راهی دیواری موازی کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"*16` | `mm:16*mm:12.7*mm:16` | 0.6299 × 0.5 × 0.6299 | 16 × 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-wall-parallel-855212682` | `855212682` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-elbow-90-male` — زانو ۹۰ درجه روپیچ کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-male-855211302` | `855211302` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-male-855211310` | `855211310` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-male-855211312` | `855211312` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-male-855211324` | `855211324` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-male-855211326` | `855211326` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-male-855211336` | `855211336` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-elbow-90-male-adjustable` — زانو ۹۰ درجه روپیچ کوپلی با مهره تنظیم

Group: اتصالات کوپلی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-male-adjustable-855211356` | `855211356` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-90-male-adjustable-855211366` | `855211366` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-elbow-45` — زانو چپقی کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-45-855211402` | `855211402` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-45-855211410` | `855211410` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-45-855211412` | `855211412` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-45-855211424` | `855211424` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-45-855211426` | `855211426` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*3/4"` | `mm:32*mm:19.05` | 1.2598 × 0.75 | 32 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-45-855211434` | `855211434` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-elbow-45-855211436` | `855211436` | `parsed_from_catalog` `mixed_unit_combo` |

### `coupling-tee` — سه‌راهی کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16*16` | `mm:16*mm:16*mm:16` | 0.6299 × 0.6299 × 0.6299 | 16 × 16 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-855181502` | `855181502` | `parsed_from_catalog` |
| `20*20*20` | `mm:20*mm:20*mm:20` | 0.7874 × 0.7874 × 0.7874 | 20 × 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-855181504` | `855181504` | `parsed_from_catalog` |
| `25*25*25` | `mm:25*mm:25*mm:25` | 0.9843 × 0.9843 × 0.9843 | 25 × 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-855181506` | `855181506` | `parsed_from_catalog` |
| `32*32*32` | `mm:32*mm:32*mm:32` | 1.2598 × 1.2598 × 1.2598 | 32 × 32 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-855181508` | `855181508` | `parsed_from_catalog` |

### `coupling-reducing-tee` — سه‌راهی تبدیل کوپلی

Group: اتصالات کوپلی · unit: `عدد` · variants: 11 · unique raw: 11

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*20*16` | `mm:16*mm:20*mm:16` | 0.6299 × 0.7874 × 0.6299 | 16 × 20 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181522` | `855181522` | `parsed_from_catalog` |
| `16*16*20` | `mm:16*mm:16*mm:20` | 0.6299 × 0.6299 × 0.7874 | 16 × 16 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181530` | `855181530` | `parsed_from_catalog` |
| `20*16*20` | `mm:20*mm:16*mm:20` | 0.7874 × 0.6299 × 0.7874 | 20 × 16 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181534` | `855181534` | `parsed_from_catalog` |
| `20*20*16` | `mm:20*mm:20*mm:16` | 0.7874 × 0.7874 × 0.6299 | 20 × 20 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181536` | `855181536` | `parsed_from_catalog` |
| `25*16*20` | `mm:25*mm:16*mm:20` | 0.9843 × 0.6299 × 0.7874 | 25 × 16 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181552` | `855181552` | `parsed_from_catalog` |
| `25*16*25` | `mm:25*mm:16*mm:25` | 0.9843 × 0.6299 × 0.9843 | 25 × 16 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181554` | `855181554` | `parsed_from_catalog` |
| `25*20*20` | `mm:25*mm:20*mm:20` | 0.9843 × 0.7874 × 0.7874 | 25 × 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181556` | `855181556` | `parsed_from_catalog` |
| `25*20*25` | `mm:25*mm:20*mm:25` | 0.9843 × 0.7874 × 0.9843 | 25 × 20 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181558` | `855181558` | `parsed_from_catalog` |
| `32*16*32` | `mm:32*mm:16*mm:32` | 1.2598 × 0.6299 × 1.2598 | 32 × 16 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181572` | `855181572` | `parsed_from_catalog` |
| `32*20*32` | `mm:32*mm:20*mm:32` | 1.2598 × 0.7874 × 1.2598 | 32 × 20 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181580` | `855181580` | `parsed_from_catalog` |
| `32*25*25` | `mm:32*mm:25*mm:25` | 1.2598 × 0.9843 × 0.9843 | 32 × 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-reducing-tee-855181586` | `855181586` | `parsed_from_catalog` |

### `coupling-tee-male` — سه‌راهی روپیچ کوپلی (مخصوص شیرآلات توکار)

Group: اتصالات کوپلی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16*1/2"` | `mm:16*mm:16*mm:12.7` | 0.6299 × 0.6299 × 0.5 | 16 × 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `coupling-tee-male-855211552` | `855211552` | `parsed_from_catalog` `mixed_unit_combo` |

### `clamp-elbow-90-male` — زانو ۹۰ درجه روپیچ کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*1 1/4"` | `mm:40*mm:31.75` | 1.5748 × 1.25 | 40 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-elbow-90-male-855241348` | `855241348` | `parsed_from_catalog` `mixed_unit_combo` |

### `clamp-tee-female` — سه‌راهی توپیچ کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*3/4"*40` | `mm:40*mm:19.05*mm:40` | 1.5748 × 0.75 × 1.5748 | 40 × 19.05 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-tee-female-855241642` | `855241642` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1"*50` | `mm:50*mm:25.4*mm:50` | 1.9685 × 1 × 1.9685 | 50 × 25.4 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-tee-female-855241656` | `855241656` | `parsed_from_catalog` `mixed_unit_combo` |

### `clamp-adapter-female-union` — رابط توپیچ با مهره ماسوره کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*1 1/4"` | `mm:40*mm:31.75` | 1.5748 × 1.25 | 40 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-adapter-female-union-855241788` | `855241788` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-adapter-female-union-855241790` | `855241790` | `parsed_from_catalog` `mixed_unit_combo` |

### `clamp-union` — مهره ماسوره کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*1 1/4"` | `mm:40*mm:31.75` | 1.5748 × 1.25 | 40 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-union-855241748` | `855241748` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-union-855241760` | `855241760` | `parsed_from_catalog` `mixed_unit_combo` |
| `63*2"` | `mm:63*mm:50.8` | 2.4803 × 2 | 63 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-union-855241768` | `855241768` | `parsed_from_catalog` `mixed_unit_combo` |

### `clamp-reducing-coupling-coupling` — بوشن تبدیل کلمپی–کوپلی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*25` | `mm:40*mm:25` | 1.5748 × 0.9843 | 40 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-reducing-coupling-coupling-855261138` | `855261138` | `parsed_from_catalog` |
| `40*32` | `mm:40*mm:32` | 1.5748 × 1.2598 | 40 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-reducing-coupling-coupling-855261140` | `855261140` | `parsed_from_catalog` |
| `50*32` | `mm:50*mm:32` | 1.9685 × 1.2598 | 50 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-reducing-coupling-coupling-855261150` | `855261150` | `parsed_from_catalog` |

### `clamp-band` — کمربند کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `clamp-band-855462451` | `855462451` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `clamp-band-855462455` | `855462455` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `clamp-band-855462459` | `855462459` | `parsed_from_catalog` |

### `clamp-coupling` — بوشن کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*40` | `mm:40*mm:40` | 1.5748 × 1.5748 | 40 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-855221110` | `855221110` | `parsed_from_catalog` |
| `50*50` | `mm:50*mm:50` | 1.9685 × 1.9685 | 50 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-855221112` | `855221112` | `parsed_from_catalog` |
| `63*63` | `mm:63*mm:63` | 2.4803 × 2.4803 | 63 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-855221114` | `855221114` | `parsed_from_catalog` |

### `clamp-reducing-coupling` — بوشن تبدیل کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*50` | `mm:40*mm:50` | 1.5748 × 1.9685 | 40 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-reducing-coupling-855221150` | `855221150` | `parsed_from_catalog` |
| `63*40` | `mm:63*mm:40` | 2.4803 × 1.5748 | 63 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-reducing-coupling-855221160` | `855221160` | `parsed_from_catalog` |
| `63*50` | `mm:63*mm:50` | 2.4803 × 1.9685 | 63 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-reducing-coupling-855221162` | `855221162` | `parsed_from_catalog` |

### `clamp-elbow-90` — زانو ۹۰ درجه کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*40` | `mm:40*mm:40` | 1.5748 × 1.5748 | 40 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-elbow-90-855221310` | `855221310` | `parsed_from_catalog` |
| `50*50` | `mm:50*mm:50` | 1.9685 × 1.9685 | 50 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-elbow-90-855221312` | `855221312` | `parsed_from_catalog` |
| `63*63` | `mm:63*mm:63` | 2.4803 × 2.4803 | 63 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-elbow-90-855221314` | `855221314` | `parsed_from_catalog` |

### `clamp-tee` — سه‌راهی کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*40*40` | `mm:40*mm:40*mm:40` | 1.5748 × 1.5748 × 1.5748 | 40 × 40 × 40 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-tee-855221510` | `855221510` | `parsed_from_catalog` |
| `50*50*50` | `mm:50*mm:50*mm:50` | 1.9685 × 1.9685 × 1.9685 | 50 × 50 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-tee-855221512` | `855221512` | `parsed_from_catalog` |
| `63*63*63` | `mm:63*mm:63*mm:63` | 2.4803 × 2.4803 × 2.4803 | 63 × 63 × 63 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-tee-855221514` | `855221514` | `parsed_from_catalog` |

### `clamp-reducing-tee` — سه‌راهی تبدیل کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `50*40*50` | `mm:50*mm:40*mm:50` | 1.9685 × 1.5748 × 1.9685 | 50 × 40 × 50 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-reducing-tee-855221660` | `855221660` | `parsed_from_catalog` |

### `clamp-end-cap` — درپوش کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `clamp-end-cap-855221910` | `855221910` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `clamp-end-cap-855221912` | `855221912` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `clamp-end-cap-855221914` | `855221914` | `parsed_from_catalog` |

### `clamp-coupling-male` — بوشن روپیچ کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*1 1/4"` | `mm:40*mm:31.75` | 1.5748 × 1.25 | 40 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-male-855241148` | `855241148` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-male-855241158` | `855241158` | `parsed_from_catalog` `mixed_unit_combo` |
| `63*2"` | `mm:63*mm:50.8` | 2.4803 × 2 | 63 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-male-855241168` | `855241168` | `parsed_from_catalog` `mixed_unit_combo` |

### `clamp-coupling-female` — بوشن توپیچ کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*1 1/2"` | `mm:40*mm:38.1` | 1.5748 × 1.5 | 40 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-female-855241250` | `855241250` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-female-855241258` | `855241258` | `parsed_from_catalog` `mixed_unit_combo` |
| `63*2"` | `mm:63*mm:50.8` | 2.4803 × 2 | 63 × 50.8 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-coupling-female-855241268` | `855241268` | `parsed_from_catalog` `mixed_unit_combo` |

### `clamp-elbow-45` — زانو چپقی کلمپی

Group: اتصالات کلمپی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `40*1 1/2"` | `mm:40*mm:38.1` | 1.5748 × 1.5 | 40 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-elbow-45-855241450` | `855241450` | `parsed_from_catalog` `mixed_unit_combo` |
| `50*1 1/2"` | `mm:50*mm:38.1` | 1.9685 × 1.5 | 50 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `clamp-elbow-45-855241458` | `855241458` | `parsed_from_catalog` `mixed_unit_combo` |

### `manifold-cap-male` — درپوش فلزی روپیچ

Group: درپوش‌های کلکتوری · unit: `عدد` · variants: 5 · unique raw: 5

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `manifold-cap-male-855121904` | `855121904` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `manifold-cap-male-855121906` | `855121906` | `parsed_from_catalog` |
| `1 1/4"` | `mm:31.75` | 1.25 | 31.75 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `manifold-cap-male-855121908` | `855121908` | `parsed_from_catalog` |
| `1 1/2"` | `mm:38.1` | 1.5 | 38.1 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `manifold-cap-male-855121910` | `855121910` | `parsed_from_catalog` |
| `2"` | `mm:50.8` | 2 | 50.8 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `manifold-cap-male-855121912` | `855121912` | `parsed_from_catalog` |

### `manifold-cap-airvent` — درپوش فلزی مخصوص هواگیری

Group: درپوش‌های کلکتوری · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `M10*1"` | `thread:m10*mm:25.4` | M10 (thread) × 1 | — × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-cap-airvent-855121964` | `855121964` | `needs_review` `thread_designation` |
| `M10*1 1/4"` | `thread:m10*mm:31.75` | M10 (thread) × 1.25 | — × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-cap-airvent-855121966` | `855121966` | `needs_review` `thread_designation` |
| `M10*1 1/2"` | `thread:m10*mm:38.1` | M10 (thread) × 1.5 | — × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-cap-airvent-855121968` | `855121968` | `needs_review` `thread_designation` |

### `manifold-cap-reducing` — درپوش فلزی تبدیلی

Group: درپوش‌های کلکتوری · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `توپیچ 1/2 * 1 1/4"` | `mm:12.7*mm:31.75` | 0.5 × 1.25 | 12.7 × 31.75 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-cap-reducing-855121936` | `855121936` | `parsed_from_catalog` |
| `توپیچ 1/2 * 1 1/2"` | `mm:12.7*mm:38.1` | 0.5 × 1.5 | 12.7 × 38.1 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-cap-reducing-855121938` | `855121938` | `parsed_from_catalog` |

### `manual-air-vent-screw` — پیچ هواگیری دستی

Group: درپوش‌های کلکتوری · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `M10` | `thread:m10` | M10 (thread) | — | n/a (thread designation) | `thread` | `thread_size` | `manual-air-vent-screw-855466725` | `855466725` | `needs_review` `thread_designation` |

### `switch-valve-wrench` — آچار شیر سوئیچی

Group: درپوش‌های کلکتوری · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `آچار شیر سوئیچی` | `text:آچار_شیر_سوییچی` | — | — | n/a (non-dimensional) | `model_or_text` | `model_or_non_dimensional` | `switch-valve-wrench-855682221` | `855682221` | `non_dimensional_value` `non_dimensional_value` |

### `manifold-adjustment-wrench` — آچار شیر تنظیم نیوکلکتور

Group: درپوش‌های کلکتوری · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `آچار شیر تنظیم نیوکلکتور` | `text:آچار_شیر_تنظیم_نیوکلکتور` | — | — | n/a (non-dimensional) | `model_or_text` | `model_or_non_dimensional` | `manifold-adjustment-wrench-807341338` | `807341338` | `non_dimensional_value` `non_dimensional_value` |

### `manifold-34-114` — کلکتور (3/4 * 1 1/4")

Group: کلکتور · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2b` | `branch:2` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-114-855311252` | `855311252` | `non_dimensional_value` `branch_count_not_a_size` |
| `3b` | `branch:3` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-114-855311253` | `855311253` | `non_dimensional_value` `branch_count_not_a_size` |
| `4b` | `branch:4` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-114-855311254` | `855311254` | `non_dimensional_value` `branch_count_not_a_size` |
| `5b` | `branch:5` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-114-855311255` | `855311255` | `non_dimensional_value` `branch_count_not_a_size` |
| `6b` | `branch:6` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-114-855311256` | `855311256` | `non_dimensional_value` `branch_count_not_a_size` |
| `7b` | `branch:7` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-114-855311257` | `855311257` | `non_dimensional_value` `branch_count_not_a_size` |

### `manifold-12-112` — کلکتور (1/2 * 1 1/2")

Group: کلکتور · unit: `عدد` · variants: 10 · unique raw: 10

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3b` | `branch:3` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311333` | `855311333` | `non_dimensional_value` `branch_count_not_a_size` |
| `4b` | `branch:4` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311334` | `855311334` | `non_dimensional_value` `branch_count_not_a_size` |
| `5b` | `branch:5` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311335` | `855311335` | `non_dimensional_value` `branch_count_not_a_size` |
| `6b` | `branch:6` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311336` | `855311336` | `non_dimensional_value` `branch_count_not_a_size` |
| `7b` | `branch:7` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311337` | `855311337` | `non_dimensional_value` `branch_count_not_a_size` |
| `8b` | `branch:8` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311338` | `855311338` | `non_dimensional_value` `branch_count_not_a_size` |
| `9b` | `branch:9` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311339` | `855311339` | `non_dimensional_value` `branch_count_not_a_size` |
| `10b` | `branch:10` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311340` | `855311340` | `non_dimensional_value` `branch_count_not_a_size` |
| `11b` | `branch:11` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311341` | `855311341` | `non_dimensional_value` `branch_count_not_a_size` |
| `12b` | `branch:12` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-112-855311342` | `855311342` | `non_dimensional_value` `branch_count_not_a_size` |

### `manifold-34-112` — کلکتور (3/4 * 1 1/2")

Group: کلکتور · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3b` | `branch:3` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-112-855311353` | `855311353` | `non_dimensional_value` `branch_count_not_a_size` |
| `4b` | `branch:4` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-112-855311354` | `855311354` | `non_dimensional_value` `branch_count_not_a_size` |
| `5b` | `branch:5` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-112-855311355` | `855311355` | `non_dimensional_value` `branch_count_not_a_size` |
| `6b` | `branch:6` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-112-855311356` | `855311356` | `non_dimensional_value` `branch_count_not_a_size` |
| `7b` | `branch:7` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-112-855311357` | `855311357` | `non_dimensional_value` `branch_count_not_a_size` |
| `8b` | `branch:8` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-112-855311358` | `855311358` | `non_dimensional_value` `branch_count_not_a_size` |
| `9b` | `branch:9` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-112-855311359` | `855311359` | `non_dimensional_value` `branch_count_not_a_size` |

### `manifold-34-2` — کلکتور (3/4 * 2")

Group: کلکتور · unit: `عدد` · variants: 5 · unique raw: 5

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3b` | `branch:3` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-2-855311953` | `855311953` | `non_dimensional_value` `branch_count_not_a_size` |
| `4b` | `branch:4` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-2-855311954` | `855311954` | `non_dimensional_value` `branch_count_not_a_size` |
| `5b` | `branch:5` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-2-855311955` | `855311955` | `non_dimensional_value` `branch_count_not_a_size` |
| `6b` | `branch:6` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-2-855311956` | `855311956` | `non_dimensional_value` `branch_count_not_a_size` |
| `7b` | `branch:7` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-2-855311957` | `855311957` | `non_dimensional_value` `branch_count_not_a_size` |

### `manifold-12-34` — کلکتور (1/2" * 3/4")

Group: کلکتور · unit: `عدد` · variants: 5 · unique raw: 5

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2b` | `branch:2` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-34-855311112` | `855311112` | `non_dimensional_value` `branch_count_not_a_size` |
| `3b` | `branch:3` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-34-855311113` | `855311113` | `non_dimensional_value` `branch_count_not_a_size` |
| `4b` | `branch:4` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-34-855311114` | `855311114` | `non_dimensional_value` `branch_count_not_a_size` |
| `5b` | `branch:5` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-34-855311115` | `855311115` | `non_dimensional_value` `branch_count_not_a_size` |
| `6b` | `branch:6` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-34-855311116` | `855311116` | `non_dimensional_value` `branch_count_not_a_size` |

### `manifold-12-1` — کلکتور (1/2 * 1")

Group: کلکتور · unit: `عدد` · variants: 11 · unique raw: 11

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `2b` | `branch:2` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311132` | `855311132` | `non_dimensional_value` `branch_count_not_a_size` |
| `3b` | `branch:3` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311133` | `855311133` | `non_dimensional_value` `branch_count_not_a_size` |
| `4b` | `branch:4` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311134` | `855311134` | `non_dimensional_value` `branch_count_not_a_size` |
| `5b` | `branch:5` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311135` | `855311135` | `non_dimensional_value` `branch_count_not_a_size` |
| `6b` | `branch:6` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311136` | `855311136` | `non_dimensional_value` `branch_count_not_a_size` |
| `7b` | `branch:7` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311137` | `855311137` | `non_dimensional_value` `branch_count_not_a_size` |
| `8b` | `branch:8` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311138` | `855311138` | `non_dimensional_value` `branch_count_not_a_size` |
| `9b` | `branch:9` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311139` | `855311139` | `non_dimensional_value` `branch_count_not_a_size` |
| `10b` | `branch:10` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311140` | `855311140` | `non_dimensional_value` `branch_count_not_a_size` |
| `11b` | `branch:11` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311141` | `855311141` | `non_dimensional_value` `branch_count_not_a_size` |
| `12b` | `branch:12` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-1-855311142` | `855311142` | `non_dimensional_value` `branch_count_not_a_size` |

### `manifold-34-1` — کلکتور (3/4 * 1")

Group: کلکتور · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3b` | `branch:3` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-1-855311153` | `855311153` | `non_dimensional_value` `branch_count_not_a_size` |
| `4b` | `branch:4` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-1-855311154` | `855311154` | `non_dimensional_value` `branch_count_not_a_size` |
| `5b` | `branch:5` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-1-855311155` | `855311155` | `non_dimensional_value` `branch_count_not_a_size` |
| `6b` | `branch:6` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-34-1-855311156` | `855311156` | `non_dimensional_value` `branch_count_not_a_size` |

### `manifold-12-114` — کلکتور (1/2 * 1 1/4")

Group: کلکتور · unit: `عدد` · variants: 10 · unique raw: 10

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3b` | `branch:3` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311233` | `855311233` | `non_dimensional_value` `branch_count_not_a_size` |
| `4b` | `branch:4` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311234` | `855311234` | `non_dimensional_value` `branch_count_not_a_size` |
| `5b` | `branch:5` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311235` | `855311235` | `non_dimensional_value` `branch_count_not_a_size` |
| `6b` | `branch:6` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311236` | `855311236` | `non_dimensional_value` `branch_count_not_a_size` |
| `7b` | `branch:7` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311237` | `855311237` | `non_dimensional_value` `branch_count_not_a_size` |
| `8b` | `branch:8` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311238` | `855311238` | `non_dimensional_value` `branch_count_not_a_size` |
| `9b` | `branch:9` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311239` | `855311239` | `non_dimensional_value` `branch_count_not_a_size` |
| `10b` | `branch:10` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311240` | `855311240` | `non_dimensional_value` `branch_count_not_a_size` |
| `11b` | `branch:11` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311241` | `855311241` | `non_dimensional_value` `branch_count_not_a_size` |
| `12b` | `branch:12` | — | — | n/a (non-dimensional) | `branch_count` | `branch_count` | `manifold-12-114-855311242` | `855311242` | `non_dimensional_value` `branch_count_not_a_size` |

### `manifold-flowmeter-press` — کلکتور ترموستاتیک رفت و برگشت فلومتردار پرسی

Group: کلکتور فلومتردار · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1" (3b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-press-855312403` | `855312403` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (4b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-press-855312404` | `855312404` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (5b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-press-855312405` | `855312405` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (6b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-press-855312406` | `855312406` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (7b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-press-855312407` | `855312407` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (8b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-press-855312408` | `855312408` | `parsed_from_catalog` `mixed_unit_combo` |

### `manifold-flowmeter-coupling` — کلکتور ترموستاتیک رفت و برگشت فلومتردار کوپلی

Group: کلکتور فلومتردار · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1" (3b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-coupling-855312453` | `855312453` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (4b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-coupling-855312454` | `855312454` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (5b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-coupling-855312455` | `855312455` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (6b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-coupling-855312456` | `855312456` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (7b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-coupling-855312457` | `855312457` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (8b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `manifold-flowmeter-coupling-855312458` | `855312458` | `parsed_from_catalog` `mixed_unit_combo` |

### `new-manifold-coupling-valve` — نیوکلکتور کوپلی همراه با شیر تنظیم (دسته آبی و قرمز)

Group: نیوکلکتور · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1" (2b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312202` | `855312202` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (3b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312203` | `855312203` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (4b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312204` | `855312204` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (5b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312205` | `855312205` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (6b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312206` | `855312206` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (7b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312207` | `855312207` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (8b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312208` | `855312208` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (9b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312209` | `855312209` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (10b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-coupling-valve-855312210` | `855312210` | `parsed_from_catalog` `mixed_unit_combo` |

### `new-manifold-threaded-valve` — نیوکلکتور رزوه‌ای همراه با شیر تنظیم

Group: نیوکلکتور · unit: `عدد` · variants: 9 · unique raw: 9

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*1" (2b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312252` | `855312252` | `parsed_from_catalog` |
| `1/2"*1" (3b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312253` | `855312253` | `parsed_from_catalog` |
| `1/2"*1" (4b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312254` | `855312254` | `parsed_from_catalog` |
| `1/2"*1" (5b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312255` | `855312255` | `parsed_from_catalog` |
| `1/2"*1" (6b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312256` | `855312256` | `parsed_from_catalog` |
| `1/2"*1" (7b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312257` | `855312257` | `parsed_from_catalog` |
| `1/2"*1" (8b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312258` | `855312258` | `parsed_from_catalog` |
| `1/2"*1" (9b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312259` | `855312259` | `parsed_from_catalog` |
| `1/2"*1" (10b)` | `mm:12.7*mm:25.4` | 0.5 × 1 | 12.7 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-threaded-valve-855312260` | `855312260` | `parsed_from_catalog` |

### `new-manifold-flowmeter-press` — نیوکلکتور گرمایشی رفت و برگشت فلومتردار پرسی

Group: نیوکلکتور فلومتردار · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1" (3b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-press-855312353` | `855312353` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (4b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-press-855312354` | `855312354` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (5b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-press-855312355` | `855312355` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (6b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-press-855312356` | `855312356` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (7b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-press-855312357` | `855312357` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (8b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-press-855312358` | `855312358` | `parsed_from_catalog` `mixed_unit_combo` |

### `new-manifold-flowmeter-coupling` — نیوکلکتور گرمایشی رفت و برگشت فلومتردار کوپلی

Group: نیوکلکتور فلومتردار · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1" (3b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-coupling-855312303` | `855312303` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (4b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-coupling-855312304` | `855312304` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (5b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-coupling-855312305` | `855312305` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (6b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-coupling-855312306` | `855312306` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (7b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-coupling-855312307` | `855312307` | `parsed_from_catalog` `mixed_unit_combo` |
| `16*1" (8b)` | `mm:16*mm:25.4` | 0.6299 × 1 | 16 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `new-manifold-flowmeter-coupling-855312308` | `855312308` | `parsed_from_catalog` `mixed_unit_combo` |

### `thermostatic-actuator` — محرک الکتریکی شیر رادیاتوری ترموستاتیک

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `TF-6` | `model:tf-6` | — | — | n/a (non-dimensional) | `model_or_text` | `model_or_non_dimensional` | `thermostatic-actuator-855642129` | `855642129` | `non_dimensional_value` `non_dimensional_value` |
| `TF-9` | `model:tf-9` | — | — | n/a (non-dimensional) | `model_or_text` | `model_or_non_dimensional` | `thermostatic-actuator-855642125` | `855642125` | `non_dimensional_value` `non_dimensional_value` |
| `TF-34` | `model:tf-34` | — | — | n/a (non-dimensional) | `model_or_text` | `model_or_non_dimensional` | `thermostatic-actuator-855642133` | `855642133` | `non_dimensional_value` `non_dimensional_value` |
| `دیجیتال 1` | `model:دیجیتال_1` | — | — | n/a (non-dimensional) | `model_or_text` | `model_or_non_dimensional` | `thermostatic-actuator-855642137` | `855642137` | `non_dimensional_value` `non_dimensional_value` |

### `radiator-valve-supply` — شیر رادیاتوری ترموستاتیک رفت

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `radiator-valve-supply-861641992` | `861641992` | `parsed_from_catalog` |

### `valve-ball-male-female-lever` — شیر روپیچ توپیچ دسته پروانه‌ای (دبی بالا)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-male-female-lever-861641622` | `861641622` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-male-female-lever-861641624` | `861641624` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-male-female-lever-861641626` | `861641626` | `parsed_from_catalog` |

### `valve-ball-male-male-lever` — شیر دوسر روپیچ دسته پروانه‌ای (دبی بالا)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-male-male-lever-861641642` | `861641642` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-male-male-lever-861641644` | `861641644` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-male-male-lever-861641646` | `861641646` | `parsed_from_catalog` |

### `valve-angle-male-male` — شیر زانویی دوسر روپیچ

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-angle-male-male-861641704` | `861641704` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-angle-male-male-861641706` | `861641706` | `parsed_from_catalog` |

### `valve-angle-male-compression-union` — شیر زانویی روپیچ با مهره ماسوره پرسی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-compression-union-861641412` | `861641412` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-compression-union-861641424` | `861641424` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-compression-union-861641426` | `861641426` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-compression-union-861641436` | `861641436` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-angle-male-compression` — شیر زانویی روپیچ کوپلی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-compression-861641312` | `861641312` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-compression-861641324` | `861641324` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-compression-861641326` | `861641326` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-compression-861641336` | `861641336` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-angle-male-adjustable-compression` — شیر زانویی روپیچ دارای مهره تنظیم کوپلی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-adjustable-compression-861641356` | `861641356` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-adjustable-compression-861641366` | `861641366` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-angle-male-adjustable-press` — شیر زانویی روپیچ دارای مهره تنظیم با مهره پرسی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-adjustable-press-861641456` | `861641456` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-angle-male-adjustable-press-861641466` | `861641466` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-washing-machine-angle` — شیر زانویی دوسر روپیچ تبدیلی (مخصوص ماشین لباسشویی)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*3/4"` | `mm:12.7*mm:19.05` | 0.5 × 0.75 | 12.7 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-washing-machine-angle-861641722` | `861641722` | `parsed_from_catalog` |

### `valve-filter-long-nickel` — شیر پیسوار فیلتردار (دسته نقره‌ای)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*3/8"` | `mm:12.7*mm:9.525` | 0.5 × 0.375 | 12.7 × 9.525 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-filter-long-nickel-861641742` | `861641742` | `parsed_from_catalog` |
| `1/2"*1/2"` | `mm:12.7*mm:12.7` | 0.5 × 0.5 | 12.7 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-filter-long-nickel-861641744` | `861641744` | `parsed_from_catalog` |

### `valve-filter-long-blue-red` — شیر پیسوار فیلتردار (دسته آبی و قرمز)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*3/8"` | `mm:12.7*mm:9.525` | 0.5 × 0.375 | 12.7 × 9.525 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-filter-long-blue-red-861641752` | `861641752` | `parsed_from_catalog` |
| `1/2"*1/2"` | `mm:12.7*mm:12.7` | 0.5 × 0.5 | 12.7 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-filter-long-blue-red-861641754` | `861641754` | `parsed_from_catalog` |

### `valve-garden` — شیر حیاطی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*1/2"` | `mm:12.7*mm:12.7` | 0.5 × 0.5 | 12.7 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-garden-861681802` | `861681802` | `parsed_from_catalog` |

### `valve-ball-male-compression-lever` — شیر یکسر روپیچ کوپلی (دسته پروانه‌ای)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*1/2"` | `mm:16*mm:12.7` | 0.6299 × 0.5 | 16 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-compression-lever-861641102` | `861641102` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*1/2"` | `mm:20*mm:12.7` | 0.7874 × 0.5 | 20 × 12.7 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-compression-lever-861641110` | `861641110` | `parsed_from_catalog` `mixed_unit_combo` |
| `20*3/4"` | `mm:20*mm:19.05` | 0.7874 × 0.75 | 20 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-compression-lever-861641112` | `861641112` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*3/4"` | `mm:25*mm:19.05` | 0.9843 × 0.75 | 25 × 19.05 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-compression-lever-861641124` | `861641124` | `parsed_from_catalog` `mixed_unit_combo` |
| `25*1"` | `mm:25*mm:25.4` | 0.9843 × 1 | 25 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-compression-lever-861641126` | `861641126` | `parsed_from_catalog` `mixed_unit_combo` |
| `32*1"` | `mm:32*mm:25.4` | 1.2598 × 1 | 32 × 25.4 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-compression-lever-861641136` | `861641136` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-ball-male-compression` — شیر یکسر روپیچ کوپلی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1"*25` | `mm:25.4*mm:25` | 1 × 0.9843 | 25.4 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-compression-861641156` | `861641156` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-compression-861641166` | `861641166` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-ball-male-press-union` — شیر یکسر روپیچ با مهره ماسوره پرسی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 6 · unique raw: 6

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*16` | `mm:12.7*mm:16` | 0.5 × 0.6299 | 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-press-union-861641202` | `861641202` | `parsed_from_catalog` `mixed_unit_combo` |
| `1/2"*20` | `mm:12.7*mm:20` | 0.5 × 0.7874 | 12.7 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-press-union-861641210` | `861641210` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*20` | `mm:19.05*mm:20` | 0.75 × 0.7874 | 19.05 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-press-union-861641212` | `861641212` | `parsed_from_catalog` `mixed_unit_combo` |
| `3/4"*25` | `mm:19.05*mm:25` | 0.75 × 0.9843 | 19.05 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-press-union-861641224` | `861641224` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*25` | `mm:25.4*mm:25` | 1 × 0.9843 | 25.4 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-press-union-861641226` | `861641226` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-male-press-union-861641236` | `861641236` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-union-press-male-adjustable` — شیر مهره ماسوره پرسی روپیچ با مهره تنظیم

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1"*25` | `mm:25.4*mm:25` | 1 × 0.9843 | 25.4 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-union-press-male-adjustable-861641276` | `861641276` | `parsed_from_catalog` `mixed_unit_combo` |
| `1"*32` | `mm:25.4*mm:32` | 1 × 1.2598 | 25.4 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-union-press-male-adjustable-861641286` | `861641286` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-new-valve` — شیر یکسر روپیچ کوپلی (نیو ولو)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"*16` | `mm:12.7*mm:16` | 0.5 × 0.6299 | 12.7 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-new-valve-861641170` | `861641170` | `parsed_from_catalog` `mixed_unit_combo` |

### `valve-ball-compression-compression` — شیر دوسر کوپلی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16*16` | `mm:16*mm:16` | 0.6299 × 0.6299 | 16 × 16 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-compression-compression-861641182` | `861641182` | `parsed_from_catalog` |
| `20*20` | `mm:20*mm:20` | 0.7874 × 0.7874 | 20 × 20 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-compression-compression-861641184` | `861641184` | `parsed_from_catalog` |
| `25*25` | `mm:25*mm:25` | 0.9843 × 0.9843 | 25 × 25 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-compression-compression-861641186` | `861641186` | `parsed_from_catalog` |
| `32*32` | `mm:32*mm:32` | 1.2598 × 1.2598 | 32 × 32 | unknown / needs_review | `combo` | `nominal_size_as_printed` | `valve-ball-compression-compression-861641188` | `861641188` | `parsed_from_catalog` |

### `valve-ball-female-female-lever` — شیر روپیچ توپیچ دسته پروانه‌ای

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-female-female-lever-861641522` | `861641522` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-female-female-lever-861641524` | `861641524` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-female-female-lever-861641526` | `861641526` | `parsed_from_catalog` |

### `valve-ball-female-female-gas-lever` — شیر دوسر توپیچ دسته گازی (دبی بالا)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 3 · unique raw: 3

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-female-female-gas-lever-861641602` | `861641602` | `parsed_from_catalog` |
| `3/4"` | `mm:19.05` | 0.75 | 19.05 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-female-female-gas-lever-861641604` | `861641604` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-ball-female-female-gas-lever-861641606` | `861641606` | `parsed_from_catalog` |

### `valve-hose` — شیر شیلنگی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2" زانویی` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-hose-861641902` | `861641902` | `parsed_from_catalog` |
| `1/2" مستقیم` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `valve-hose-861641912` | `861641912` | `parsed_from_catalog` |

### `auto-air-vent` — شیر هواگیری اتوماتیک

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `auto-air-vent-861641930` | `861641930` | `parsed_from_catalog` |

### `auto-air-vent-type2` — شیر هواگیری اتوماتیک تیپ ۲

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `auto-air-vent-type2-861641932` | `861641932` | `parsed_from_catalog` |

### `auto-air-vent-complete` — شیر هواگیری اتوماتیک کامل (همراه با شیر تخلیه)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `auto-air-vent-complete-861641940` | `861641940` | `parsed_from_catalog` |

### `auto-air-vent-complete-type2` — شیر هواگیری اتوماتیک کامل تیپ ۲

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `auto-air-vent-complete-type2-861641942` | `861641942` | `parsed_from_catalog` |

### `bypass-valve` — شیر کنار گذر (بای پس)

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `bypass-valve-861641960` | `861641960` | `parsed_from_catalog` |

### `radiator-supply-return-valve` — شیر رادیاتوری ورودی و خروجی

Group: شیرهای تاسیساتی · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `radiator-supply-return-valve-861641980` | `861641980` | `parsed_from_catalog` |

### `abs-manifold-adjustment-handle` — دسته شیر تنظیم نیوکلکتور ABS

Group: ملزومات یدکی · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `قرمز` | `text:قرمز` | — | — | n/a (non-dimensional) | `model_or_text` | `model_or_non_dimensional` | `abs-manifold-adjustment-handle-855465466` | `855465466` | `non_dimensional_value` `non_dimensional_value` |
| `آبی` | `text:آبی` | — | — | n/a (non-dimensional) | `model_or_text` | `model_or_non_dimensional` | `abs-manifold-adjustment-handle-855465476` | `855465476` | `non_dimensional_value` `non_dimensional_value` |

### `press-protection-ring` — حفاظ حلقه پلیمری اتصالات پرسی

Group: ملزومات یدکی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-protection-ring-855462401` | `855462401` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-protection-ring-855462405` | `855462405` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-protection-ring-855462409` | `855462409` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-protection-ring-855462413` | `855462413` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-protection-ring-855462417` | `855462417` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-protection-ring-855462421` | `855462421` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-protection-ring-855462425` | `855462425` | `parsed_from_catalog` |

### `press-steel-ring` — حلقه استیل اتصال پرسی

Group: ملزومات یدکی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-steel-ring-855462101` | `855462101` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-steel-ring-855462105` | `855462105` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-steel-ring-855462109` | `855462109` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-steel-ring-855462113` | `855462113` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-steel-ring-855462117` | `855462117` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-steel-ring-855462121` | `855462121` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `press-steel-ring-855462125` | `855462125` | `parsed_from_catalog` |

### `oring` — اورینگ

Group: ملزومات یدکی · unit: `عدد` · variants: 7 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `oring-855462801` | `855462801` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `oring-855462805` | `855462805` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `oring-855462809` | `855462809` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `oring-855462813` | `855462813` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `oring-855462817` | `855462817` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `oring-855462821` | `855462821` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `oring-855462825` | `855462825` | `parsed_from_catalog` |

### `coupling-union-nut` — مهره اتصالات کوپلی

Group: ملزومات یدکی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-union-nut-855462351` | `855462351` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-union-nut-855462355` | `855462355` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-union-nut-855462359` | `855462359` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-union-nut-855462363` | `855462363` | `parsed_from_catalog` |

### `coupling-split-ring` — حلقه چاک‌دار اتصالات کوپلی

Group: ملزومات یدکی · unit: `عدد` · variants: 4 · unique raw: 4

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-split-ring-855462301` | `855462301` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-split-ring-855462305` | `855462305` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-split-ring-855462309` | `855462309` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-split-ring-855462313` | `855462313` | `parsed_from_catalog` |

### `bronze-shutoff-male` — شیر قطع و وصل دوسر روپیچ تمام برنز

Group: انشعابات · unit: `عدد` · variants: 2 · unique raw: 2

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1/2"` | `mm:12.7` | 0.5 | 12.7 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `bronze-shutoff-male-855682225` | `855682225` | `parsed_from_catalog` |
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `bronze-shutoff-male-855682229` | `855682229` | `parsed_from_catalog` |

### `bronze-check-valve` — شیر یکطرفه توپیچ روپیچ تمام برنز

Group: انشعابات · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `1"` | `mm:25.4` | 1 | 25.4 | unknown / needs_review | `nominal_inch` | `nominal_size_as_printed` | `bronze-check-valve-855682261` | `855682261` | `parsed_from_catalog` |

### `coupling-shutoff-valve` — شیر قطع و وصل دوسر کوپلی

Group: انشعابات · unit: `عدد` · variants: 1 · unique raw: 1

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `coupling-shutoff-valve-855682241` | `855682241` | `parsed_from_catalog` |

### `foam-epe` — فوم لوله‌ای EPE

Group: فوم لوله‌ای · unit: `عدد` · variants: 11 · unique raw: 7

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879371016` | `879371016` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879371020` | `879371020` | `parsed_from_catalog` |
| `25` | `mm:25` | 0.9843 | 25 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879371025` | `879371025` | `parsed_from_catalog` |
| `32` | `mm:32` | 1.2598 | 32 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879371032` | `879371032` | `parsed_from_catalog` |
| `40` | `mm:40` | 1.5748 | 40 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879371040` | `879371040` | `parsed_from_catalog` |
| `50` | `mm:50` | 1.9685 | 50 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879371050` | `879371050` | `parsed_from_catalog` |
| `63` | `mm:63` | 2.4803 | 63 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879371063` | `879371063` | `parsed_from_catalog` |
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879372016` | `879372016` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879372020` | `879372020` | `parsed_from_catalog` |
| `16` | `mm:16` | 0.6299 | 16 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879373016` | `879373016` | `parsed_from_catalog` |
| `20` | `mm:20` | 0.7874 | 20 | unknown / needs_review | `millimetre` | `nominal_size_as_printed` | `foam-epe-879373020` | `879373020` | `parsed_from_catalog` |

### `foam-anti-uv` — فوم لوله‌ای آنتی‌یووی

Group: فوم لوله‌ای · unit: `عدد` · variants: 8 · unique raw: 8

| Raw size (verbatim) | Key | Inch (math) | mm (math) | DN/NPS/OD | Kind | Measurement | Variant id | Code | Status / flags |
|---|---|---|---|---|---|---|---|---|---|
| `9-12` | `range[mm:9..mm:12]` | 0.3543 → 0.4724 | 9 → 12 | unknown / needs_review | `range` | `range_envelope` | `foam-anti-uv-879531912` | `879531912` | `range_envelope_review` `range_envelope` |
| `9-16` | `range[mm:9..mm:16]` | 0.3543 → 0.6299 | 9 → 16 | unknown / needs_review | `range` | `range_envelope` | `foam-anti-uv-879531916` | `879531916` | `range_envelope_review` `range_envelope` |
| `9-20` | `range[mm:9..mm:20]` | 0.3543 → 0.7874 | 9 → 20 | unknown / needs_review | `range` | `range_envelope` | `foam-anti-uv-879531920` | `879531920` | `range_envelope_review` `range_envelope` |
| `9-25` | `range[mm:9..mm:25]` | 0.3543 → 0.9843 | 9 → 25 | unknown / needs_review | `range` | `range_envelope` | `foam-anti-uv-879531925` | `879531925` | `range_envelope_review` `range_envelope` |
| `9-32` | `range[mm:9..mm:32]` | 0.3543 → 1.2598 | 9 → 32 | unknown / needs_review | `range` | `range_envelope` | `foam-anti-uv-879531932` | `879531932` | `range_envelope_review` `range_envelope` |
| `9-40` | `range[mm:9..mm:40]` | 0.3543 → 1.5748 | 9 → 40 | unknown / needs_review | `range` | `range_envelope` | `foam-anti-uv-879531940` | `879531940` | `range_envelope_review` `range_envelope` |
| `9-50` | `range[mm:9..mm:50]` | 0.3543 → 1.9685 | 9 → 50 | unknown / needs_review | `range` | `range_envelope` | `foam-anti-uv-879531950` | `879531950` | `range_envelope_review` `range_envelope` |
| `9-63` | `range[mm:9..mm:63]` | 0.3543 → 2.4803 | 9 → 63 | unknown / needs_review | `range` | `range_envelope` | `foam-anti-uv-879531963` | `879531963` | `range_envelope_review` `range_envelope` |

## 5. Source limitations

- No page number is stored in the extracted catalog JSON; provenance is `catalog file#variant id`
  (Newpipe raw JSON also has `row_no`; the engine model does not consume it). See `docs/PRICE_SOURCES.md`
  for PDF URLs, dates and SHA-256 hashes.
- DN / NPS / OD and nominal-bore-vs-OD are **not established** from these lists; all rows say unknown/needs_review.
- The app asset copies under `app/assets/data/` are a separate build input. At snapshot time the
  Newpipe asset copy lacked the inch glyph on three rows (`16*1/2*16`, `16*16*1/2` ×2) that the backend JSON has
  as `16*1/2"*16`, `16*16*1/2"`. The engine/tests use the backend JSON; sync the assets before release.

