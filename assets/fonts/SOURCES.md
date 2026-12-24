# Vazirmatn — source, checksums & verification

Bundled fonts are the **official static TTF files**, copied unmodified from the upstream GitHub
release. No subsetting, renaming, variable-font instancing or other modification was applied.

## Source

| | |
|---|---|
| Project | Vazirmatn (Persian/Arabic + Latin UI typeface), by Saber Rastikerdar and contributors |
| Repository | <https://github.com/rastikerdar/vazirmatn> |
| Release | **v33.003** — published 2022-06-22 — <https://github.com/rastikerdar/vazirmatn/releases/tag/v33.003> |
| Downloaded asset | `vazirmatn-v33.003.zip` — 13,047,191 bytes |
| Asset URL | <https://github.com/rastikerdar/vazirmatn/releases/download/v33.003/vazirmatn-v33.003.zip> |
| Archive SHA-256 | `0a9afd41967e6f57096a56a181a23f81a2b999b62f1f2a4e4b26736580854fdb` |
| Copied from archive paths | `fonts/ttf/Vazirmatn-<Weight>.ttf`, `OFL.txt`, `AUTHORS.txt` |
| Retrieved | 2026-12-24 (Asia/Tehran) |

GitHub's release API reports no per-asset digest for this release, so the archive SHA-256 above was
computed locally after download and is pinned in `assets/tools/build_brand_assets.py`
(`VAZIRMATN_ZIP_SHA256`), which verifies it whenever it auto-downloads the fonts.

## Files in this folder

| File | Weight class | Bytes | SHA-256 |
|---|---|---|---|
| `Vazirmatn-Regular.ttf` | 400 | 122,752 | `b69fd4c680b8f3f225feabcc655a2c585d97627b8f5f5c0f9985e894069f3a56` |
| `Vazirmatn-Medium.ttf` | 500 | 122,656 | `b986623e4ddef10755e04be39f8ea7bcb1dc08bfe8dd0aa6af395736f256ad4a` |
| `Vazirmatn-SemiBold.ttf` | 600 | 122,920 | `3f239d8364c14ee32c46b6839fa197c28958358b82a9673d2c6acc8506d78bc5` |
| `Vazirmatn-Bold.ttf` | 700 | 123,036 | `f635fdbea28f265de395ba83b4b1570dcf2f58d13c65469e61903b1c2d2ae723` |
| `Vazirmatn-ExtraBold.ttf` | 800 | 123,324 | `5181c2e436cf1d5cf1c5631821b43d81881dca040a12c9a442ef5dc0007001cf` |
| `OFL.txt` | — | 4,391 | `17e355067c8284f47743a1ee3b1ef7ff684ff0601eda357f9353b10b3016ab31` |
| `AUTHORS.txt` | — | 339 | `b57746a5f7002c0974c76c32af74079ff7ef1aaf8f35495e9409cfa1eb11e1ca` |

The upstream zip also contains Thin/ExtraLight/Light/Black, the variable font, Round-Dots and
Non-Latin variants, and woff/woff2 builds — these were **not** bundled; the app uses the five weights
above (Regular → ExtraBold). If Thin/Light/Black are ever needed, take them from the same zip.

## Verification performed

Tools: Python 3.12.14, `fontTools` 4.69.1 (`TTFont`), `uharfbuzz` 0.57.0 (HarfBuzz shaping).

| Check | Result |
|---|---|
| `TTFont(path)` opens without error; tables present | ✅ TrueType, 16 tables (`cmap`, `glyf`, `GPOS`, `GSUB`, `OS/2`, `name`, `maxp`, …) |
| `maxp.numGlyphs` | 1,333 glyphs (each weight) |
| `head.unitsPerEm` | 2048 |
| `OS/2.usWeightClass` | 400 / 500 / 600 / 700 / 800 |
| `name` family / style | Regular & Bold: "Vazirmatn" / "Regular" or "Bold". Medium / SemiBold / ExtraBold: legacy family "Vazirmatn Medium" etc. plus typographic family (name ID 16) "Vazirmatn" and subfamily (ID 17) "Medium" / "SemiBold" / "ExtraBold". Flutter registers all five under one `family: Vazirmatn` with explicit `weight:` values |
| cmap entries (Unicode BMP+ supplementary) | 811 code points |
| Arabic Presentation Forms-B (U+FE70–U+FEFF) | 141 code points |
| Persian sample coverage — `آذین نیو پایپ ایران`, `پیش فاکتور`, `قیمت واحد`, `تعداد`, `شرح کالا`, `لوله پنج لایه`, `زانویی`, `سه راهی`, `بوشن` | ✅ zero missing characters |
| Persian/Arabic letter set (آ ب پ … ی ئ ء أ ؤ إ ۀ ك ي ة), ZWNJ U+200C | ✅ all present in cmap |
| Persian digits ۰–۹ (U+06F0–06F9) and Arabic-Indic digits ٠–٩ (U+0660–0669) | ✅ present (each weight) |
| Latin A–Z / a–z / 0–9 | ✅ 62 characters present (each weight) |
| HarfBuzz shaping (`guess_segment_properties`, `kern`, `liga`) of the six sample strings | shaped glyph counts: 10, 19, 12, 9, 5, 7 for «پیش فاکتور», «آذین نیو پایپ ایران», «قیمت واحد», «تعداد», «شرح کالا», «لوله پنج لایه» — **no glyph id 0 (`.notdef`)** |
| Visual shaping check | `assets/preview/font-sample.png` — all weights show correctly joined, right-to-left Persian; Persian & Latin digits render |

The specimen PNGs were shaped with `arabic-reshaper` 3.1.0 + `python-bidi` 0.6.12 and drawn through
Pillow's FreeType (the Pillow wheel has no libraqm in this environment). Vazirmatn's cmap includes
the needed Presentation Forms-B glyphs, so this is visually equivalent for the sample. Flutter
(HarfBuzz/Skia) shapes the fonts natively at runtime — no reshaper is needed in the app.

## License

**SIL Open Font License, Version 1.1** — full text in [`OFL.txt`](OFL.txt), upstream copyright in
[`AUTHORS.txt`](AUTHORS.txt):

> Copyright 2015 The Vazirmatn Project Authors (https://github.com/rastikerdar/vazirmatn)

Keep `OFL.txt` and `AUTHORS.txt` with the fonts wherever they are redistributed. The fonts are
unmodified; the reserved font name "Vazirmatn" applies to modified versions.
