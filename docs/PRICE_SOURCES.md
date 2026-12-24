# Price-list sources, provenance and extraction notes

Last updated: **2026-12-24** (Asia/Tehran, UTC+03:30) by the pricing research task (`task-4`).

This document records where the three brand catalogs of the Azin Proforma app come from, how
they were extracted, and what is **not** verified. No price or product in
`backend/wordpress-plugin/data/catalog*.json` was invented: every row comes from an official
price-list PDF, and every catalog row carries the product code and the printed Rial amount
(`listed_price_rial`) next to the Toman price used by the app.

## 1. Status of the three brands

| Brand | Catalog file | Status | List no. / date | Categories | Variants | Priced |
|---|---|---|---|---:|---:|---:|
| ایران اتصال (Iran Ettehad) | `catalog.iran-ettehad.json` (= `catalog.json`) | **verified** — existing canonical list, unchanged | `PL1405-02` / 1405/02/22 (2026-05-12) | 11 | 167 | see catalog |
| آذین لوله (Azin Pipe) | `catalog.azin.json` | **verified official list found & extracted** | no list number printed / 1405/09/21 (2026-12-12) | 55 | 269 | 267 (+2 «بزودی» = `null`) |
| نیوپایپ (Newpipe) | `catalog.newpipe.json` | **verified official list found & extracted** | no list number printed / 1405/08/13 (2026-11-04) | 135 | 551 | 551 |

All three have real, brand-letterhead price lists. The two new lists (Azin, Newpipe) are
published by **گیتی کالا ایرانیان / Gitkala** — the sales network of **گروه صنایع گیتی‌پسند**
(Giti Pasand Group), which owns the Newpipe and Azin Luleh brands — and were obtained from the
public media library of the authorised dealer **pipe-tehran.ir** (پایپ تهران), which mirrors the
Gitkala-issued PDFs. See §4 for the official-site corroboration.

> **Note for the lead about Iran Ettehad:** a newer official Iran Ettehad list exists
> (`PL1405-08`, dated 1405/09/18, uploaded 2026-12-09). Per the task instructions,
> `catalog.iran-ettehad.json` is a byte-identical copy of the current `catalog.json`
> (`PL1405-02`), and `catalog.json` was not modified (SHA-256 checked). Details about the
> newer list and how to obtain it are in §6.

## 2. How the sources were found (what was searched)

Access window: **2026-12-24, 13:33–14:45 Asia/Tehran**; all network reads were public
(unauthenticated) GET/POST probes. No WordPress admin, credentials, or live-site writes were used.

### 2.1 `pipe-tehran.ir` (WordPress / WoodMart, authorised dealer)

`https://pipe-tehran.ir/wp-json/` identifies the site as «پایپ تهران»، «نمایندگی نیوپایپ، … آذین لوله، …».
The following public WP REST endpoints were queried and saved under
`C:\important_mohsen\_work\pricing\api\`:

- `GET /wp-json/wp/v2/media?mime_type=application/pdf&per_page=100&page=1..4&orderby=date&order=desc`
  — the **400 most recent PDF uploads** (newest `2026-12-13T13:39:46`, oldest scanned `2023-06-20`);
- `GET /wp-json/wp/v2/media?search=نیوپایپ`, `?search=آذین`, `?search=ایران اتصال`;
- `GET /wp-json/wp/v2/search?search=قیمت` and `?search=لیست قیمت`;
- `GET /wp-json/wp/v2/pages?search=قیمت` / `posts?search=قیمت` (only useful for finding the media above).

The media library contains long, regularly updated series for all three brands (see §3).
The best (newest) candidate of each brand was downloaded, SHA-256-hashed and inspected; older
editions were sampled for cross-checking. The WP media IDs, upload dates and byte sizes in §3
come from the API responses; SHA-256 values were computed locally on the downloaded files.

### 2.2 Official brand / group websites

| Site | Result (2026-12-24) | Use |
|---|---|---|
| `https://newpipe.ir/` | HTTP 200 — «نیوپایپ \| پر فروش‌ترین محصولات در گروه لوله و اتصالات»; meta description «پرفروش‌ترین لوله پنج لایه ایرانی» | Official Newpipe site. Its product page for «لوله نیوپایپ PE-RT/AL/PE-RT» lists sizes 20 mm/150 m, 25 mm/100 m, 32 mm/60 m — consistent with the PDF rows `813141020/025/032` (رولی ۱۵۰/۱۰۰/۶۰ متر) — and says purchase is through **gitikala.com**. No price-list PDF is hosted on newpipe.ir itself. |
| `https://fa.sgpco.com/brand/azin-fa/` | HTTP 200 — title «آذین - Giti Pasand» | Official Giti Pasand brand page for آذین لوله; linked from the Gitkala web app. |
| `https://iranetesal.com/` | HTTP 200 — «ایران اتصال آسیا \| تولیدکننده اتصالات جوشی مانیسمان و درزدار» | Official Iran Ettehad site (also printed as `WWW.IRANETESAL.COM` on the Iran Ettehad PDF). |
| `https://gitikala.com/` | HTTP 200 — «گیتی کالا ایرانیان: شبکه فروش گروه صنایع گیتی‌پسند»; description names «نیوپایپ، آذین لوله، نیوفلکس، آذین+، …» | Official sales network for Azin/Newpipe lists. The PDFs' footer points to `https://www.gitikala.com/#/files/price`. |
| `https://newpipe.co/` | parked (114-byte page) | not official |
| `https://azinpipe.ir/` | parked «در حال انتقال» | not official |
| `https://azin-pipe.com/` | unrelated plumbing/drain-cleaning service | not official |
| `azinluleh.ir/.com`, `azinloleh.*`, `azin-luleh.ir`, `azinpipe.com`, `newpipe-pipe.ir`, `gitkala.*` | DNS NXDOMAIN / expired cert | not official |

`gitikala.com` is an Angular SPA. Its JS bundle (downloaded to
`_work/pricing/sites/gitikala-script-*.js`) calls a private API (`generalSettingFiles/getSelectItems`,
`generalSettingFiles/filesDownload`, base URL injected at runtime) for the «دریافت لیست قیمت»
page; the API base is not exposed publicly and unauthenticated guesses returned HTTP 405, so the
Gitkala portal was used only to confirm the publisher/brand relationship and the official list URL,
not as a download source. The PDFs themselves are Gitkala-issued documents: they carry the
«گیتکالا Gitkala» logo and QR code next to the brand logo, and the Newpipe PDF footer prints
`https://www.gitikala.com/#/files/price`.

Search engines were not reachable from this environment (`web_search` returned HTTP 402), so
discovery was done via DNS probing, the official sites above, the Gitkala bundle, and the
dealer's WP REST API.

### 2.3 Domain probes (DNS, 2026-12-24)

Resolved: `gitikala.com` → 5.160.112.172; `newpipe.ir` → 89.42.208.186; `iranetesal.com` →
79.127.127.96; `pipe-tehran.ir` → 195.28.168.37; `azinpipe.ir` → 5.61.30.202 (parked);
`azin-pipe.com` → 217.144.107.85 (unrelated); `newpipe.co` → CloudFront parked;
`newpipe.com` → timeout. Not found: `azinluleh.ir/.com`, `azinpipe.com`, `azinpipe.co`,
`azinloleh.*`, `azin-luleh.ir`, `newpipe-pipe.ir`, `newpipepipe.*`, `gitkala.*`.

## 3. Price lists used

Original PDFs are kept **outside the repository** in `C:\important_mohsen\_work\pricing\originals\`
(the repo only stores the extracted JSON and the scripts). Download metadata is in
`C:\important_mohsen\_work\pricing\downloads.json`; page renders used for visual verification are
in `C:\important_mohsen\_work\pricing\renders\`.

### 3.1 آذین لوله — `catalog.azin.json`  ✅ verified

| Field | Value |
|---|---|
| Title printed on PDF | «لیست قیمت لوله و اتصالات پلی‌پروپیلن آذین لوله (از تاریخ ۱۴۰۵/۰۹/۲۱ تا اطلاع ثانوی)» |
| List no. | **none printed** (the document carries only the date) |
| Effective date | 1405/09/21 = 2026-12-12 |
| Source URL (encoded) | `https://pipe-tehran.ir/wp-content/uploads/2026/12/%D9%84%DB%8C%D8%B3%D8%AA-%D9%82%DB%8C%D9%85%D8%AA-%D8%A2%D8%B0%DB%8C%D9%86-1405.09.21_.pdf` |
| Source URL (readable) | `https://pipe-tehran.ir/wp-content/uploads/2026/12/لیست-قیمت-آذین-1405.09.21_.pdf` |
| WP media ID / uploaded | `27590` / 2026-12-13T13:28:30 (API `date`); HTTP `Last-Modified` Sun, 13 Dec 2026 09:58:30 GMT |
| Downloaded | 2026-12-24T10:05:01Z (13:35:01 Tehran) |
| Size / pages | 885,438 bytes / 5 pages, PDF 1.7 |
| SHA-256 | `68841d5978cbefe5f49127adc7f73cfacc3e7169ff5dc995f5aa511bf7370bb1` |
| PDF metadata | author `S. M. Javad Rejali`, creator/producer `Microsoft® Excel® LTSC`, created 2026-12-09 09:53:28 +03:30 |
| Publisher / letterhead | «آذین لوله» + «گیتکالا Gitkala» logos and QR; header note «قیمت‌های فوق با احتساب ۱۰٪ مالیات بر ارزش افزوده می‌باشد» |
| Currency / unit | printed `قیمت(ریال)`; prices include 10 % VAT. Pipes: per metre (column «متراژ در بسته»); fittings/valves/accessories: per piece (column «تعداد در کارتن») |
| Extracted | **55 categories, 269 variants**, 267 priced + 2 printed «بزودی» (codes `861645167`, `861645171`, sizes 50 & 63 of «شیر فلکه کامل») stored as `null` with a note |

What is in the list: PP-RCT single-layer and three-layer pipes (20–125 mm), PP-R/PP-RCT fittings
(couplings, reducers, tees, elbows, caps, bends, clamps, crosses), metal-reinforced threaded
transition fittings, polymer valves (brass/complete/old design bodies and handles), polymer flanges,
clips and plugs. Variants carry the printed 9-digit product **code**, size, packaging count
(`bag_count`; see §5) and colour where printed (blue/red for plugs and handles).

Edition history seen on `pipe-tehran.ir` (newest first): 1405/09/21 (media 27590, this catalog),
1405/08/13 (27242, 2026-11-04, 1,717,749 bytes), 1405/07/09 (27096, 2026-10-03), 1405/05/27
(26849), 1405/05/10 (26804), 1405/04/31 (26780), 1405/04/06 (26702), 1405/03/09 (26455),
1404/10/02 (25986), 1404/09/18 (25843), 1404/08/28 (25590/25588), … The 1405/09/21 file is the
most recent Azin price list uploaded as of 2026-12-24. The previous edition (1405/08/13) was
also downloaded (`azin-1405.08.13.pdf`, 5 pages, SHA-256
`00c1fc2cd875f67902a1ffdce0c675a7f4947972fbba79e36ba2511a9eece746`) as a cross-check: it has the
same 5-page structure and the same product codes at the same positions, with older prices
(e.g. 20 mm single-layer pipe 1,718,970 Rial vs 1,462,230 in 1405/09/21; 20 mm three-layer
2,121,240 vs 1,803,560; «شیر فلکه کامل» 20 mm 6,845,520 vs 6,754,220). This independently
confirms the row/code alignment of the extraction.

### 3.2 نیوپایپ — `catalog.newpipe.json`  ✅ verified

| Field | Value |
|---|---|
| Title printed on PDF | «لیست قیمت لوله و اتصالات پنج لایه نیوپایپ (از تاریخ ۱۴۰۵/۰۸/۱۳ تا اطلاع ثانوی)» |
| List no. | **none printed** |
| Effective date | 1405/08/13 = 2026-11-04 |
| Source URL (encoded) | `https://pipe-tehran.ir/wp-content/uploads/2026/11/%D9%84%DB%8C%D8%B3%D8%AA-%D9%82%DB%8C%D9%85%D8%AA-%D9%86%DB%8C%D9%88%D9%BE%D8%A7%DB%8C%D9%BE-1405.08.13.pdf` |
| Source URL (readable) | `https://pipe-tehran.ir/wp-content/uploads/2026/11/لیست-قیمت-نیوپایپ-1405.08.13.pdf` |
| WP media ID / uploaded | `27245` / 2026-11-04T15:31:35 (API); HTTP `Last-Modified` Wed, 04 Nov 2026 12:01:35 GMT |
| Downloaded | 2026-12-24T10:05:04Z (13:35:04 Tehran) |
| Size / pages | 3,744,777 bytes / 11 pages, PDF 1.7 |
| SHA-256 | `1bee35609762890d3c4d4cc7f6f2c82ed78f3c12a5ca36c3003db8c17b061e8c` |
| PDF metadata | author `Saeed Nayyeri`, creator/producer `Microsoft® Excel® LTSC`, created 2026-11-03 16:19:55 +03:30 |
| Publisher / letterhead | «نیوپایپ» + «گیتکالا Gitkala» logos, QR and footer link `https://www.gitikala.com/#/files/price`; footer note «قیمت‌های فوق با احتساب ۱۰٪ مالیات بر ارزش افزوده می‌باشد» |
| Currency / unit | printed `قیمت(ریال)`; incl. 10 % VAT. Pipes: per metre (packaging in «تعداد در جعبه (متر)» — rolls or 5.25 m sticks); fittings/valves/manifolds/foam: per piece |
| Extracted | **135 categories, 551 variants**, all 551 priced |

What is in the list: five-layer PEX-AL-PEX and PERT-AL-PERT pipes (16–63 mm), threaded fittings,
press fittings (three series), compression (کوپلی) fittings, clamp (کلمپی) fittings, manifold caps
and tools, brass manifolds, flow-meter manifolds, «نیوکلکتور» and «نیوکلکتور فلومتردار», plumbing
valves (ball, angle, radiator, filter, air vents, drain, etc.), spare parts (rings, O-rings, nuts,
handles), bronze branches and EPE / anti-UV pipe insulation foam. Variants carry the printed
9-digit **code**, size/spec (including thread sizes, branch counts and colours), packaging counts
and the exact Rial amount.

Edition history (newest first): 1405/08/13 (media 27245, this catalog), 1405/08/02 (27181,
2026-10-24), 1405/07/18 (27144), 1405/07/09 (27095), 1405/07/04 (27008), 1405/06/10 (26895),
1405/06/04 (26880), 1405/05/27 (26848), 1405/05/10 (26806), 1405/04/31 (26779), 1405/04/06
(26696), 1405/03/16 (26546), 1405/03/09 (26456), 1405/02/27 (26283), … The 1405/08/13 upload is
the newest Newpipe list on `pipe-tehran.ir` as of 2026-12-24. The previous edition
(`newpipe-1405.08.02.pdf`, media 27181, 11 pages, SHA-256
`a5c7412189a770f59807a120c63849f967d380c1b5a627470aa44f77434bcf37`) was downloaded as a
cross-check: it has the same 11-page layout and the same codes, with older prices (e.g.
PEX-AL-PEX 16 mm 1,244,650 Rial in 1405/08/02 vs 1,369,830 in 1405/08/13; many other rows are
unchanged, e.g. the ABS adjustment handle `855465466` at 1,033,120 Rial).

### 3.3 ایران اتصال — canonical `PL1405-02` (kept) and newer `PL1405-08` (reported)

Canonical catalog (provided, verified, **not modified**):

| Field | Value |
|---|---|
| File | `backend/wordpress-plugin/data/catalog.json` → copied byte-identically to `catalog.iran-ettehad.json` |
| List no. / date | `PL1405-02` / 1405/02/22 = 2026-05-12 |
| Source | `https://pipe-tehran.ir/wp-content/uploads/2026/05/ایران-اتصال-.pdf` (WP media 26295, uploaded 2026-05-18) |
| Local original | `C:\important_mohsen\_work\research\iran-ettehad-price-list.pdf` (912,078 bytes, 2 pages) |
| SHA-256 | `f84a3d604c4c124f14f6c654e0367388c05c4cf9453941faa54326599704f903` (matches `catalog.json` → `source.sha256`) |
| SHA-256 of `catalog.json` | at start of pricing work: `c4cce88c2b9596a8ecd40dca892f58fd3643410c80029300c99f82447b08bce0` (backup: `_work/pricing/backup-catalog.json`). While this task was running, the lead (owner of the file) added two top-level keys — `brand_id: "iran-ettehad"` and `verification_status: "verified_official_list"` — leaving all 11 categories / 167 variants unchanged; current hash: `fc822f90574a44d3dce5efc4c4311252eb8b6c43e9e549447a42310c74514fc9`. `catalog.iran-ettehad.json` is a byte-identical copy of the **current** file. |
| Extracted | 11 categories, 167 variants (existing extraction, untouched) |

Newer official lists found on the same media library (downloaded to `_work/pricing/originals/`):

| List no. | Date on PDF | WP media / uploaded | File | Bytes | SHA-256 |
|---|---|---|---|---|---|
| `PL1405-06` | 1405/08/11 | 27226 / 2026-11-02 | `iran-ettehad-1405.08.11.pdf` | 303,696 | `e615b75fd2050eefd0acff6ae9365115422735baa497911af2d56acbd26e00c2` |
| `PL1405-07` | 1405/08/28 | 27477 / 2026-11-22 | `iran-ettehad-1405.08.28.pdf` | 281,487 | `c7dc26630ee9c80e8e9c9310f7018596d99bbd38d0f208d8e2d9792ede48681f` |
| `PL1405-08` | 1405/09/09 | 27501 / 2026-12-01 | `iran-ettehad-1405.09.09.pdf` | 281,265 | `c103a5b9faab988948e2d7a18354d2b3218c5bc95400ce8c21079da6317c17be` |
| **`PL1405-08`** | **1405/09/18** | **27561 / 2026-12-09** | `iran-ettehad-1405.09.18.pdf` | 281,427 | `64f3250d7e505a9ee3d0780dc68cc51b8684a8cee9658e77935697e293212f80` |

Earlier uploads: PL1405-05? / 1405/07/20 (27169), 1405/07/16 (27163), 1405/06/25 (26986),
1405/04/01 (26693, `iran-etesal-pricelist1405-04-01.pdf`). The **latest official Iran Ettehad price
list is `PL1405-08` dated 1405/09/18** (2026-12-09), URL
`https://pipe-tehran.ir/wp-content/uploads/2026/12/pricelist1405-09-18.pdf` (media 27561,
281,427 bytes, 2 pages, Google-Sheets export). Its printed title is «لیست قیمت اتصالات جوشی صنایع
فولادی آسیا (ایران اتصال)»; it carries a «فروش به صورت نقدی» note and «WWW.IRANETESAL.COM»;
prices are Toman like the canonical list, and they have changed (e.g. cap 2″: light 47,000 →
44,000; heavy 120,000 → 152,000; 90° elbow 2″: SCH40/SCH20 420,000 → 790,000, welded heavy
200,000 → 250,000). The page layout also
differs (new «درزدار سبک / درزدار سنگین» columns, extra rows), so it would need a fresh
extraction, not a patch of the old one.

**Why it is not in `catalog.iran-ettehad.json`:** the task brief for this job explicitly requires
`catalog.iran-ettehad.json` to be a copy of the current `catalog.json` (kept equal), and
`catalog.json` is lead-owned. The lead can decide to re-extract PL1405-08 and update both files;
the PDF is already downloaded and hashed in `_work/pricing/originals/`.

Other Gitkala documents visible in the media library but **not** part of the three requested
brands (not used): «لیست قیمت جدید ملزومات 1405.09.21» (media 27591), «لیست قیمت لوله و اتصالات
نیوفلکس», «مولتی پایپ», «سوپرفیکس/سوپردرین/سوپرپایپ», and third-party brands (امین، مک، کیز ایران، …).

## 4. Why the Azin / Newpipe lists are considered official and current

1. **Letterhead & QR:** both PDFs are Gitkala-produced Excel exports (creator
   `Microsoft® Excel® LTSC`) with the Gitkala logo/QR next to the brand logo; the Newpipe PDF
   prints the official Gitkala price-list URL `https://www.gitikala.com/#/files/price` in its
   footer and the note that prices include 10 % VAT.
2. **Official brand → Gitkala link:** `newpipe.ir` (official Newpipe site) says Newpipe products
   are sold through Gitkala and links to `gitikala.com`; the Giti Pasand brand page for Azin
   (`fa.sgpco.com/brand/azin-fa/`) is linked from the Gitkala app; the Gitkala homepage lists
   «نیوپایپ، آذین لوله، …» as its brands.
3. **Authorised dealer mirror:** `pipe-tehran.ir` publishes these Gitkala PDFs as its price
   lists (the file names/titles exactly match the «لیست قیمت نیوپایپ …» / «لیست قیمت آذین …»
   series and are updated on the same dates as the Gitkala lists).
4. **Current:** the selected files are the newest Azin / Newpipe lists uploaded before
   2026-12-24; the complete 400-file PDF media scan shows nothing newer for either brand.
5. **Cross-checks:** Newpipe product sizes/packaging on `newpipe.ir` match the PDF rows
   (`813141020/025/032` = 20 mm/150 m, 25 mm/100 m, 32 mm/60 m); the previous editions have the
   same structure and codes at the same positions, with older prices (§3.1, §3.2).

**Confidence:** high for the price values and row counts (text-layer extraction + visual page
review + automated count validation against the printed blocks). Medium-high for English
category translations and for the unit wording “per metre” for pipes (the PDF prints
`قیمت(ریال)` next to `متراژ در بسته`/`رولی`/`شاخه‌ای`; per-metre is the only economically
sensible reading of e.g. 1,369,830 Rial for a 16 mm five-layer pipe — a 200 m roll at that
price would be implausible — and matches the way the list's package column works). The `unit`
in the catalog is therefore `متر` for pipe categories and `عدد` for everything else.

## 5. Data format, currency and conversion

Both new catalogs follow the schema of `catalog.json`
(`schema_version`, `brand_id`, `version`, `title`, `brand`, `supplier`, `list_no`, `source_date`,
`source_date_gregorian`, `currency`, `notes`, `source`, `categories[]` with
`id/title/title_en/group/description/unit/columns[]/variants[]`). Additions are backwards
compatible (extra keys only):

- **Currency:** the printed prices are in **Rial, including 10 % VAT**. The API contract states
  that all money values are integer **Tomans** (`currency: "IRT"`, see `docs/API_CONTRACT.md`),
  so `prices.unit_price` is in Tomans and the printed Rial amount is preserved per variant in
  **`listed_price_rial`**. `source_currency: "IRR"`, `source_currency_label: "ریال"`,
  `vat_included_percent: 10` and a `price_basis` text explain this.
  - Azin: every printed Rial price is a multiple of 10 → **exact** conversion (×0.1).
  - Newpipe: 542 of 551 rows convert exactly; **9 rows** have a printed Rial amount not divisible
    by 10 (e.g. `4,022,338` Rial). Their `unit_price` is rounded to the nearest Toman and flagged
    with `"price_conversion": "rounded_to_nearest_toman"`; the exact printed amount stays in
    `listed_price_rial`. The 9 codes: `855682221`, `855642125`, `855642133`, `855642137`,
    `861641992`, `861641960`, `855682225`, `855682229`, `855682261`.
- **Columns:** every category has one price column `{key: "unit_price", label: "قیمت واحد (تومان)"}`
  because each row has a single printed price. (The original Iran Ettehad catalog uses several
  price columns per category for its light/heavy/etc. variants; the variant `prices` dict keeps
  the same shape.)
- **Variants:** `id` (= `{category-id}-{code}`), `code` (the printed 9-digit product code),
  `size` (cleaned printed size/spec), optional `color`, optional `branch_count` (manifolds),
  `bag_count`, `carton_count` (Newpipe), optional `pack_type`, `prices`, `listed_price_rial`,
  optional `row_no` (printed row number where the source prints one — only the right-hand table
  in these PDFs has row numbers), optional `note`.
- **Packaging counts:** for **Azin** the single printed column «تعداد در کارتن / متراژ در بسته»
  is stored in `bag_count`; `pack_unit` on each category says whether it is «عدد در کارتن»
  (fittings, valves, accessories) or «متر در بسته» (pipes). For **Newpipe** the two printed
  columns are «تعداد در کارتن» (`carton_count`) and «تعداد در جعبه» (`bag_count`); for pipes the
  packaging is printed as «رولی ۲۰۰/۱۵۰/۱۰۰/۶۰» or «شاخه‌ای ۵٫۲۵»: `pack_type` = `رولی`/`شاخه‌ای`
  and `bag_count` = metres per roll/stick (200, 150, 100, 60 or 5.25), `carton_count` empty.
  - ⚠️ **App note:** `app/lib/core/utils/catalog_utils.dart` currently hard-codes
    `'تعداد در کارتن: ${variant.bagCount}'` in invoice notes. For the original list this already
    reads the bag count as “carton”; for the new catalogs `bag_count` means cartons (Azin),
    boxes (Newpipe fittings) or metres per pack (pipes). Recommend making that note
    brand/pack-aware or using the variant `note` (pipe variants already carry e.g.
    `بسته‌بندی: رولی ۲۰۰ متری؛ قیمت به ازای هر متر`).
- **Unpriced rows:** the two Azin rows printed «بزودی» have `prices.unit_price = null`,
  `price_note: "بزودی"` and a `note`; they are never given a price. Every other row has an
  integer Toman price > 0.
- **English titles:** `title_en` is a translation for the bilingual UI; the Persian `title` is
  the printed heading (lam-alef ligature artefacts of the PDF text layer corrected, e.g.
  «اتصاالت» → «اتصالات»، «پالستیکی» → «پلاستیکی»، «باال» → «بالا»).
- **Category order:** `categories` are ordered by section (`group`: pipes first, then the fitting
  families, manifolds, valves, spares, branches, foam) and inside each section by the printed
  order. Azin groups: لوله‌های پلیمری، اتصالات پلیمری، اتصالات پلیمری — فلزی، شیرهای پلیمری،
  ملزومات لوله‌کشی پلیمری. Newpipe groups: لوله‌های پنج‌لایه، اتصالات رزوه‌ای، اتصالات پرسی،
  اتصالات کوپلی، اتصالات کلمپی، درپوش‌های کلکتوری، کلکتور، کلکتور فلومتردار، نیوکلکتور،
  نیوکلکتور فلومتردار، شیرهای تاسیساتی، ملزومات یدکی، انشعابات، فوم لوله‌ای. (`group` is
  our grouping of the printed sections; the headings themselves are the official text.)

## 6. Extraction method and verification

Scripts (in `scripts/pricing/`, no secrets, no network):

| File | Purpose |
|---|---|
| `pricing_common.py` | paths, SHA-256 verification of the original PDFs, source metadata, Rial→Toman conversion, helpers |
| `extract_azin.py` | rebuilds `catalog.azin.json` from the 5-page Azin PDF |
| `extract_newpipe.py` | rebuilds `catalog.newpipe.json` from the 11-page Newpipe PDF |
| `verify_catalogs.py` | validates all deliverables (see below) |
| `extract_brand.py` | thin CLI dispatcher: `python extract_brand.py azin\|newpipe\|iran-ettehad [--check]` |

Reproduce (DSH Python has PyMuPDF):

```powershell
$py = "C:\Users\HP\.dsh\dsh-runtimes\dsh-primary-runtime\dependencies\python\python.exe"
& $py -X utf8 scripts\pricing\extract_brand.py all
& $py -X utf8 scripts\pricing\verify_catalogs.py
```

The scripts read the original PDFs from `C:\important_mohsen\_work\pricing\originals\` (override
with `--pdf PATH` or env `PRICING_ORIGINALS`), verify their SHA-256 against the expected value
and refuse to extract if the hash differs.

**Method.** Both new PDFs are Excel exports with a real text layer (no OCR needed) and two
product panels per page. PyMuPDF text spans with bounding boxes are mapped to columns:

- **Azin:** per page & side, rows are formed by y-clustering; a data row is recognised by its
  9-digit code; the printed block headings (e.g. «زانو ۹۰ درجه») delimit categories. Every block
  is validated against the expected number of rows and a keyword check on the heading. Sizes with
  separated inch marks (`"1/2*20`) and mixed numbers (`"1/4 1*40`) are normalised to `1/2"*20`,
  `1 1/4"*40`; colours (`آبی`/`قرمز`) are split from the size; «–» quantities become `null`.
  The two printed «بوشن تبدیل» blocks (large sizes left, small sizes right) are merged into one
  category with 24 variants.
- **Newpipe:** items are anchored on their price cell (the PDF sometimes merges price and
  packaging text, e.g. `200رولی1,369,830`). The product code, quantity columns and size tokens
  are collected from the same row (±13 pt). Inch marks are separate glyphs; a single mark is
  attached to the fraction token (or to the unique “1” in compounds like `50*1*50`), and multiple
  marks are assigned by minimum-cost matching. Multi-line cells (`طول توپیچ 10mm`, `(طرح B)`,
  `(3b)` branch counts, `M10*1"`, `TF-6`, colours) are rebuilt with explicit rules. Category
  headings are the red (`#C00000`) BTitrBold spans, groups the white ones; the blocks are
  validated against the expected row counts (135 categories, 551 rows).
- **Encoding quirks handled:** the PDF text layer spells lam-alef ligatures as «ال»; titles were
  written from the visually verified headings. In the Newpipe valve series the inch mark is
  printed on the far left of single-token sizes (`"1*25`, `"1/2*16`); these are normalised to
  `1"*25`, `1/2"*16`. `3/4*25` (no mark printed in that row) → `3/4"*25`. Three rows omit the
  inch glyph after the 1/2 fraction in the PDF (`855161552` = tee 16×16×1/2, `855211552` = tee
  16×16×1/2, `855211602` = coupling tee 16×1/2×16); for consistency the unit is made explicit
  there too (`16*16*1/2"`, `16*1/2"*16`), which is the only size normalisation that adds a
  character not present in the source. The white heading «شیر زانویی روپیچ کوپلی» on p. 9 right has no rows and
  was ignored; its following categories are grouped under «شیرهای تاسیساتی».

**Verification performed:**

- Every page of both PDFs was rendered at 2.2–5× zoom and read visually, including cropped
  close-ups of the tricky rows (mixed numbers, quotes, manifolds, merged qty cells, colours).
- Automated: row counts per printed block; unique variant ids and product codes; every code
  matches `^\d{9}$`; every price parses; Toman = Rial/10 exact (Azin) or documented rounding
  (9 Newpipe rows); non-empty sizes; no duplicate sizes inside a category except intended ones
  (pipes 40 mm in roll + stick form; foam 16/20 mm in three colours); category counts vs
  `brands.json`.
- `verify_catalogs.py` passes: every pre-existing key/category/variant of `catalog.json` is
identical to the start-of-work backup (the lead's two added top-level keys are accepted),
`catalog.iran-ettehad.json` is byte-identical to the current `catalog.json`, 167 + 269 + 551
variants, original Azin/Newpipe PDF hashes verified.
- Spot checks against rendered pages, e.g. Azin p1: 3-layer pipe 20 mm `1,803,560` Rial / 140 m
  → `180,356` Toman; 1-layer 20 mm `1,462,230` → `146,223`; Newpipe p1: PEX 16 mm `1,369,830`
  → `136,983`, «رولی 200» → `pack_type=رولی`, `bag_count=200`; Azin p4 «شیر فلکه کامل» 20 mm
  `6,754,220` → `675,422`, sizes 50/63 «بزودی» → `null`; Newpipe p8 «نیوکلکتور کوپلی» 2b
  `24,384,140` → `2,438,414` with `branch_count=2`.

## 7. Known limitations / unavailable items

- **No list number** on the Azin and Newpipe documents (only the effective date); `list_no` is
  `null` and `version` is the date string. `brands.json` mirrors this.
- **Azin `شیر فلکه کامل` sizes 50 & 63** are «بزودی» in the official list → `null` price.
- **9 Newpipe rows** have a Rial amount not divisible by 10 → Toman price rounded to nearest
  Toman (flagged, exact Rial kept). If the app must avoid any rounding, use `listed_price_rial`.
- **Packaging semantics** differ per brand/category (see §5); the current app's generic
  “تعداد در کارتن” note needs adjusting by the app team.
- **Units:** pipes are stored with `unit: "متر"`; the source does not print the word “per metre”
  explicitly, only `قیمت(ریال)` alongside `متراژ در بسته` / `رولی` / `شاخه‌ای`. Everything else
  is per piece. VAT (10 %) is included in the printed prices; no tax should be added again.
- **English translations and category descriptions** are ours (for UI); they are not part of
  the official documents. Persian titles follow the printed headings.
- **No product photos** were extracted (the PDFs contain small images per row; the catalog
  schema has no image field).
- **Brand logos:** the repo only has the supplied «آذین نیو پایپ ایران» logo (`assets/brand-logo.jpg`
  and its derivatives). No official logo file for the three individual brands was downloaded;
  `logo_hint` in `brands.json` points to the available app logo and the official websites.
- **Gitkala portal API** is private/behind runtime config; the official list PDFs were obtained
  from the authorised dealer mirror `pipe-tehran.ir` (identical Gitkala-issued documents). If
  Gitkala changes its files, the dealer copies may lag; the `sha256` of the used files is
  recorded so any future replacement can be detected.
- **Prices are time-sensitive** (sanad dates 1405/09/21 and 1405/08/13; accessed 2026-12-24).
  Always re-check with the sales portal before issuing a final proforma.
- **Iran Ettehad canonical list is PL1405-02 (1405/02/22)** while the manufacturer's latest is
  PL1405-08 (1405/09/18); the newer one is downloaded and documented in §3.3 but not merged
  (per instruction). This is the main freshness gap in the app right now.

## 8. Files delivered by the pricing task

```
backend/wordpress-plugin/data/brands.json               (3 brands, metadata + list/date/counts)
backend/wordpress-plugin/data/catalog.iran-ettehad.json (= catalog.json, byte-identical)
backend/wordpress-plugin/data/catalog.azin.json         (55 categories / 269 variants)
backend/wordpress-plugin/data/catalog.newpipe.json      (135 categories / 551 variants)
docs/PRICE_SOURCES.md                                   (this file)
scripts/pricing/pricing_common.py
scripts/pricing/extract_azin.py
scripts/pricing/extract_newpipe.py
scripts/pricing/extract_brand.py
scripts/pricing/verify_catalogs.py
```

Working copies outside the repo (`C:\important_mohsen\_work\pricing\`): `originals/` (8 PDFs),
`downloads.json` (URL/SHA-256/timestamps), `renders/` (page PNGs used for visual checks),
`backup-catalog.json` (backup of `catalog.json` as it was when this task started, before the lead added `brand_id`/`verification_status`), `api/` (raw WP REST responses),
`catalog.*.draft.json` and `*_report.txt` (extraction review dumps).
