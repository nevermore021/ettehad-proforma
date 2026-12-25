# -*- coding: utf-8 -*-
"""Extract the official «ایران اتصال آسیا» (Iran Ettehad) price list PL1405-08
(dated 1405/09/18) into the Azin Proforma catalog schema.

Source PDF: https://pipe-tehran.ir/wp-content/uploads/2026/12/pricelist1405-09-18.pdf
(Google-Sheets export, 2 landscape A4 pages, text layer present; amounts are
printed in Toman exactly as shown — the sheet carries no Rial/VAT wording).

The PDF draws NO horizontal cell borders, so rows are reconstructed from the
per-cell background fill rectangles (Skia emits one per cell; row pitch
14.067 pt) plus the text spans themselves:

  * regular tables: a data row is a text line (spans whose y-centres differ by
    <= 3.6 pt); every span is assigned to the column whose x-centre is nearest
    (declared below, derived from the PDF's own x-centre clusters);
  * Elbow-90: the sheet uses striped 2-grid-row bands.  Every size line at
    x~829.55 anchors a band of +-11 pt.  Prices (and '*' stars) sit at/above
    the size line; the wall-thickness sub-line («متر میلی…» and the millimetre
    figures below it) sits ~7 pt below the size line and is NEVER a price;
  * TEE-inch range rows span three text lines: «from» / «الی» + price / «to».

Usage:
    python extract_iran_ettehad.py [--pdf PATH] [--out PATH] [--report]

Exit code 0 on success.  Any span in a data region that cannot be assigned to
exactly one declared column, any cell text that is not understood (money or
'*'), or any checksum mismatch aborts the run — nothing is guessed.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import os
import re
import sys

import pymupdf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pricing_common import DATA_DIR, SOURCES, now_iso, sha256_file, source_pdf  # noqa: E402

BRAND_KEY = "iran-ettehad-new"
CATALOG_FILE = "catalog.iran-ettehad.PL1405-08.json"
LIST_NO = "PL1405-08"
SOURCE_DATE = "1405/09/18"
SOURCE_DATE_GREGORIAN = "2026-12-09"
BRAND_ID = "iran-ettehad"
TITLE = "لیست قیمت اتصالات جوشی صنایع فولادی ایران اتصال آسیا"
EXTRACTION_METHOD = (
    "PyMuPDF: Google-Sheets grid reconstructed from per-cell background fill rectangles; "
    "text spans assigned to columns by x-centre (declared from the PDF's own x-centre clusters); "
    "Elbow-90 2-row striped bands anchored on the size line (prices/asterisks above, wall-thickness "
    "sub-line below excluded); TEE-inch 'الی' range rows reconstructed as range_from/range_to; "
    "'*' kept as null (call for price); every table checksummed against raw span sums"
)

TOL = 14.0        # max |xc - column centre| for a span to belong to that column
LINE_TOL = 3.6    # y-centre tolerance when clustering spans into a text line

MONEY = re.compile(r"^\d{1,3}(,\d{3})+$|^\d+$")
STAR = "*"
ZERO_WIDTH = "\u200b\u200c\u200d\u200e\u200f\u00a0"

# ---------------------------------------------------------------------------
# Categories (same ids / column keys / labels as the PL1405-02 catalog so the
# two versions are directly comparable and the app/API contracts keep working).
# ---------------------------------------------------------------------------
CATEGORY_META = [
    ("cap", "کپ (CAP)", "CAP", "اتصالات جوشی", "کپ یا درپوش جوشی؛ قیمت‌ها برای نوع سبک و سنگین.",
     [("light", "سبک"), ("heavy", "سنگین")]),
    ("nipple", "سردنده (Nipple)", "Nipple", "اتصالات جوشی",
     "سردنده یک‌سر؛ مانیسمان رده ۴۰ و درزدار سنگین.",
     [("sch40", "مانیسمان رده ۴۰"), ("welded_heavy", "درزدار سنگین")]),
    ("double-nipple", "دو سردنده (Double Nipple)", "Double Nipple", "اتصالات جوشی",
     "دو سردنده ۱۰ سانتی‌متری؛ قیمت‌ها ستاره‌دار و نیازمند تماس است.",
     [("sch40", "مانیسمان رده ۴۰"), ("welded_heavy", "درزدار سنگین")]),
    ("elbow-45", "زانویی ۴۵ درجه (Elbow 45°)", "45° Elbow", "زانویی‌ها",
     "زانویی ۴۵ درجه؛ رده چهل، مانیسمان و درزدار سبک.",
     [("sch40", "رده چهل"), ("seamless", "مانیسمان"), ("welded_light", "درزدار سبک")]),
    ("elbow-180", "زانویی ۱۸۰ درجه (Elbow 180°)", "180° Elbow", "زانویی‌ها",
     "زانویی ۱۸۰ درجه؛ رده ۴۰، مانیسمان و درزدار سبک. سایزهای بالاتر از ۸ اینچ ستاره‌دار هستند.",
     [("sch40", "رده ۴۰"), ("seamless", "مانیسمان"), ("welded_light", "درزدار سبک")]),
    ("elbow-90", "زانویی ۹۰ درجه (Elbow 90°)", "90° Elbow", "زانویی‌ها",
     "زانویی ۹۰ درجه در پنج نوع ساخت: اس‌جی‌پی (درز مخفی)، مانیسمان رده ۸۰ (SCH40)، مانیسمان رده ۴۰ (SCH20)، درزدار سنگین و درزدار سبک.",
     [("sgp", "اس‌جی‌پی (درز مخفی)"), ("sch40", "مانیسمان رده ۸۰ (SCH40)"),
      ("sch20", "مانیسمان رده ۴۰ (SCH20)"), ("welded_heavy", "درزدار سنگین"),
      ("welded_light", "درزدار سبک")]),
    ("reducer-inch", "تبدیل (Reducer) — اینچی", "Reducer (inch)", "تبدیل و سه‌راهی",
     "تبدیل جوشی با سایزهای اینچی؛ مانیسمان رده ۴۰ و درزدار سنگین.",
     [("sch40", "مانیسمان رده ۴۰"), ("welded_heavy", "درزدار سنگین")]),
    ("reducer-mm", "تبدیل (Reducer) — میلی‌متری", "Reducer (mm)", "تبدیل و سه‌راهی",
     "تبدیل جوشی با سایز ورودی میلی‌متری و خروجی اینچی؛ مانیسمان رده ۴۰ و درزدار سنگین.",
     [("sch40", "مانیسمان رده ۴۰"), ("welded_heavy", "درزدار سنگین")]),
    ("tee-inch", "سه‌راهی (TEE) — اینچی", "TEE (inch)", "تبدیل و سه‌راهی",
     "سه‌راهی جوشی با سایزهای اینچی؛ مانیسمان رده ۴۰ و درزدار سنگین. ردیف‌های دارای «الی» شامل بازه‌ی اعلام‌شده در لیست هستند.",
     [("sch40", "مانیسمان رده ۴۰"), ("welded_heavy", "درزدار سنگین")]),
    ("tee-mm", "سه‌راهی (TEE) — میلی‌متری", "TEE (mm)", "تبدیل و سه‌راهی",
     "سه‌راهی جوشی با سایزهای میلی‌متری؛ مانیسمان رده ۴۰ و درزدار سنگین.",
     [("sch40", "مانیسمان رده ۴۰"), ("welded_heavy", "درزدار سنگین")]),
    ("springer", "تبدیل آتش‌نشانی (اسپرینگر) مانیسمان", "Fire Sprinkler Reducing Coupling", "اقلام ویژه",
     "تبدیل آتش‌نشانی (اسپرینگر) مانیسمان؛ قیمت تک‌قلم اعلام‌شده در لیست.",
     [("unit_price", "قیمت")]),
]

NOTES = [
    "تمامی محصولات ایران اتصال آسیا در موارد گازرسانی و آتش‌نشانی قابل استفاده می‌باشد.",
    "در صورت درخواست زانو از سایز ۵ اینچ به بالا در تیراژ قابل ملاحظه، قیمت قابل مذاکره می‌باشد.",
    "قیمت‌های درج‌شده مربوط به تاریخ ۱۴۰۵/۰۹/۱۸ (لیست PL1405-08) است؛ پیش از صدور پیش‌فاکتور نهایی، به‌روزبودن لیست را بررسی کنید.",
]

PRICE_BASIS = (
    "قیمت‌ها به تومان و طبق لیست PL1405-08 (۱۴۰۵/۰۹/۱۸) است؛ سند اصلی هیچ ذکری از ریال یا "
    "مالیات بر ارزش افزوده ندارد و مبالغ دقیقاً همان‌گونه که چاپ شده (تومان) ثبت شده‌اند. "
    "موارد «*» در لیست اصلی قیمت ندارند و باید تماس گرفته شود. "
    "ستون‌های قیمت همان ستون‌های چاپی در شیت هستند (مانیسمان رده ۴۰/۸۰، درزدار سنگین/سبک و ...)."
)

# ---------------------------------------------------------------------------
# Regular tables: page, x-range, y-range (data rows only), and column x-centres.
# Column centres were derived from the PDF's own x-centre clusters (see the
# extraction report); x/y ranges separate the tables without overlap.
# ---------------------------------------------------------------------------
REGULAR_TABLES = [
    dict(id="cap", page=1, x=(6.0, 170.0), y=(125.2, 322.8), bag=True,
         # PL1405-08 prints CAP columns as «سنگین | سبک» (heavy on the LEFT) —
         # word boxes: 'سنگين' x=[53.5,78.7], 'سبك' x=[113.2,133.0].  The PL1405-02
         # sheet had them the other way round; only the header decides, never
         # the numeric magnitude.
         cols=[("bag_count", 22.15), ("heavy", 66.11), ("light", 122.38), ("size", 161.06)],
         prices=["light", "heavy"],
         labels={"light": "سبک", "heavy": "سنگین"}),
    dict(id="nipple", page=1, x=(170.0, 311.0), y=(125.2, 251.8), bag=True,
         cols=[("bag_count", 182.93), ("sch40", 216.62), ("welded_heavy", 266.91), ("size", 302.77)],
         prices=["sch40", "welded_heavy"],
         labels={"sch40": "مانیسمان رده ۴۰", "welded_heavy": "درزدار سنگین"}),
    dict(id="double-nipple", page=1, x=(170.0, 311.0), y=(280.0, 449.4), bag=False,
         cols=[("length", 181.40), ("sch40", 216.62), ("welded_heavy", 266.91), ("size", 302.77)],
         prices=["sch40", "welded_heavy"],
         labels={"sch40": "مانیسمان رده ۴۰", "welded_heavy": "درزدار سنگین"}),
    dict(id="elbow-45", page=1, x=(311.0, 505.0), y=(125.2, 251.8), bag=False,
         cols=[("sch40", 342.16), ("seamless", 401.59), ("welded_light", 457.85), ("size", 496.54)],
         prices=["sch40", "seamless", "welded_light"],
         labels={"sch40": "رده چهل", "seamless": "مانیسمان", "welded_light": "درزدار سبک"}),
    dict(id="elbow-180", page=1, x=(311.0, 505.0), y=(280.0, 449.4), bag=False,
         cols=[("sch40", 342.16), ("seamless", 401.59), ("welded_light", 457.85), ("size", 496.54)],
         prices=["sch40", "seamless", "welded_light"],
         labels={"sch40": "رده ۴۰", "seamless": "مانیسمان", "welded_light": "درزدار سبک"}),
    dict(id="reducer-inch", page=2, x=(6.0, 213.8), y=(125.2, 379.1), bag=True,
         cols=[("bag_count", 19.69), ("sch40", 66.46), ("welded_heavy", 130.46), ("size", 188.13)],
         prices=["sch40", "welded_heavy"],
         labels={"sch40": "مانیسمان رده ۴۰", "welded_heavy": "درزدار سنگین"}),
    dict(id="reducer-mm", page=2, x=(213.8, 402.3), y=(125.2, 535.2), bag=True,
         cols=[("bag_count", 226.11), ("sch40", 270.07), ("welded_heavy", 331.96), ("size", 383.30)],
         prices=["sch40", "welded_heavy"],
         labels={"sch40": "مانیسمان رده ۴۰", "welded_heavy": "درزدار سنگین"}),
    dict(id="tee-inch", page=2, x=(402.3, 620.3), y=(125.2, 564.8), bag=True, ranges=True,
         cols=[("bag_count", 416.71), ("sch40", 469.46), ("welded_heavy", 542.60), ("size", 600.01)],
         prices=["sch40", "welded_heavy"],
         labels={"sch40": "مانیسمان رده ۴۰", "welded_heavy": "درزدار سنگین"}),
    dict(id="tee-mm", page=2, x=(620.3, 835.0), y=(125.2, 535.2), bag=True,
         cols=[("bag_count", 633.39), ("sch40", 681.86), ("welded_heavy", 750.43), ("size", 810.21)],
         prices=["sch40", "welded_heavy"],
         labels={"sch40": "مانیسمان رده ۴۰", "welded_heavy": "درزدار سنگین"}),
    dict(id="springer", page=2, x=(6.0, 213.8), y=(421.3, 449.4), bag=False,
         cols=[("unit_price", 52.75), ("size", 157.2)],
         prices=["unit_price"], labels={"unit_price": "قیمت"}),
]

# ---------------------------------------------------------------------------
# Elbow-90: column centres and band geometry.
# ---------------------------------------------------------------------------
E90_REGION = dict(page=1, x=(505.0, 845.0), y=(125.2, 578.8))
E90_COLS = [("bag_count", 516.23), ("sgp", 555.61), ("sch40", 611.88), ("sch20", 668.50),
            ("welded_heavy", 729.70), ("welded_light", 791.57), ("size", 829.55)]
E90_PRICES = ["sgp", "sch40", "sch20", "welded_heavy", "welded_light"]
E90_HEADERS = {"sgp": ["اس"], "sch40": ["SCH", "40"], "sch20": ["SCH20"],
                "welded_heavy": ["درزدارسنگین"], "welded_light": ["درزدارسبک"],
                "bag_count": ["کیسه", "تعداد"], "size": ["سایز"]}
E90_BAND_TOP = 14.0        # band = [size_yc - 14, size_yc + 14): prices sit ~6.65 pt
E90_BAND_BOTTOM = 14.0     #   above the size line, wall figures ~7 pt below it
E90_TOP_SLACK = 3.0        # spans at/above size_yc + 3 are price/star/size/bag; below = wall sub-line

# Header words (from page.get_text("words")) that must sit above each price
# column, so a swapped column order in a future list fails loudly here instead
# of silently mis-labelling prices.  (bag/size header words are shared by all
# tables and are checked through the regular header self-check below.)
REGULAR_HEADERS = {
    "cap": {"heavy": ["سنگین"], "light": ["سبک"], "size": ["سایز"], "bag_count": ["کیسه", "تعداد"]},
    "nipple": {"sch40": ["مانیسمان", "چهل", "رده"], "welded_heavy": ["درزدار", "سنگین"],
               "size": ["سایز"], "bag_count": ["کیسه", "تعداد"]},
    "double-nipple": {"sch40": ["مانیسمان"], "welded_heavy": ["درزدار", "سنگین"],
                      "size": ["سایز"], "length": ["طول"], "bag_count": []},
    "elbow-45": {"sch40": ["رده"], "seamless": ["مانیسمان"], "welded_light": ["درزدار", "سبک"],
                 "size": ["سایز"], "bag_count": []},
    "elbow-180": {"sch40": ["رده", "40"], "seamless": ["مانیسمان"], "welded_light": ["درزدار", "سبک"],
                  "size": ["سایز"], "bag_count": []},
    "reducer-inch": {"sch40": ["مانیسمان", "چهل", "رده"], "welded_heavy": ["درزدار", "سنگین"],
                     "size": ["سایز", "size"], "bag_count": ["کیسه", "تعداد"]},
    "reducer-mm": {"sch40": ["مانیسمان", "چهل", "رده"], "welded_heavy": ["درزدار", "سنگین"],
                   "size": ["سایز", "size"], "bag_count": ["کیسه", "تعداد"]},
    "tee-inch": {"sch40": ["مانیسمان", "چهل", "رده"], "welded_heavy": ["درزدار", "سنگین"],
                 "size": ["سایز", "size"], "bag_count": ["کیسه", "تعداد"]},
    "tee-mm": {"sch40": ["مانیسمان", "چهل", "رده"], "welded_heavy": ["درزدار", "سنگین"],
               "size": ["سایز", "size"], "bag_count": ["کیسه", "تعداد"]},
    "springer": {"unit_price": ["قیمت", "ریال", "تومان"], "size": ["سایز", "size"], "bag_count": []},
}
HEADER_TOL = 16.0        # header word centre must be within this of its column centre
HEADER_Y = {              # header band per table: above the first data row, below the previous table
    "cap": (60.0, 125.2), "nipple": (60.0, 125.2), "double-nipple": (250.0, 280.0),
    "elbow-45": (60.0, 125.2), "elbow-180": (250.0, 280.0), "elbow-90": (60.0, 125.2),
    "reducer-inch": (60.0, 125.2), "reducer-mm": (60.0, 125.2), "tee-inch": (60.0, 125.2),
    "tee-mm": (60.0, 125.2), "springer": (395.0, 421.3),
}


def fail(msg: str):
    raise SystemExit(f"extract_iran_ettehad: {msg}")


def consume(span, cat_id, field):
    """Mark a source span as consumed by exactly one catalog cell."""
    if span.get("_used_by") is not None:
        fail(f"{cat_id}: span {span['text']!r} at p{span['page']} yc={span['yc']:.1f} xc={span['xc']:.1f} "
             f"would be consumed twice (already {span['_used_by']}, now {field})")
    span["_used_by"] = (cat_id, field)


def clean_text(t: str) -> str:
    for ch in ZERO_WIDTH:
        t = t.replace(ch, " ")
    return re.sub(r"\s+", " ", t).strip()


def parse_money(text: str):
    """Return (int value or None for '*', is_star).  Anything else -> (None, False)."""
    t = clean_text(text)
    if t == STAR:
        return None, True
    if MONEY.match(t):
        return int(t.replace(",", "")), False
    return None, False


def parse_bag(text: str):
    t = clean_text(text)
    if t == STAR:
        return None
    if MONEY.match(t):
        return int(t.replace(",", ""))
    fail(f"bag value not understood: {text!r}")
    return None


def collect_spans(doc):
    spans = []
    idx = 0
    for pi, page in enumerate(doc):
        for b in page.get_text("dict")["blocks"]:
            if b.get("type") != 0:
                continue
            for line in b.get("lines", []):
                for s in line.get("spans", []):
                    raw = s["text"]
                    t = clean_text(raw)
                    if not t:
                        continue
                    x0, y0, x1, y1 = s["bbox"]
                    spans.append(dict(
                        i=idx, page=pi + 1, xc=(x0 + x1) / 2, yc=(y0 + y1) / 2,
                        text=t, raw=raw, bold="Bold" in s["font"], size=round(s["size"], 1),
                        color=s["color"], _used_by=None,
                    ))
                    idx += 1
    return spans


def cluster_lines(items):
    """Cluster spans (already in one table region) into text lines by y-centre."""
    items = sorted(items, key=lambda s: s["yc"])
    lines = []
    for s in items:
        if lines and abs(s["yc"] - lines[-1]["yc"]) <= LINE_TOL:
            ln = lines[-1]
            ln["spans"].append(s)
            ln["yc"] = sum(x["yc"] for x in ln["spans"]) / len(ln["spans"])
        else:
            lines.append(dict(yc=s["yc"], spans=[s]))
    return lines


def assign_columns(spans, cols, where):
    """Assign every span to the nearest column centre; fail if none is within TOL."""
    out = []
    for s in spans:
        name, centre = min(cols, key=lambda c: abs(s["xc"] - c[1]))
        if abs(s["xc"] - centre) > TOL:
            fail(f"{where}: span {s['text']!r} at xc={s['xc']:.1f} yc={s['yc']:.1f} is outside every column (nearest {name} at {centre})")
        out.append((s, name))
    return out


# ---------------------------------------------------------------------------
# Generic table extraction
# ---------------------------------------------------------------------------
def extract_regular_table(spans, spec):
    x0, x1 = spec["x"]
    y0, y1 = spec["y"]
    pg = spec["page"]
    where = f"{spec['id']} p{pg}"
    cand = [s for s in spans if s["page"] == pg and x0 <= s["xc"] < x1 and y0 <= s["yc"] < y1]
    if not cand:
        fail(f"{where}: no spans found in region")
    assigned = assign_columns(cand, spec["cols"], where)

    lines = cluster_lines([s for s, _ in assigned])
    col_of = {s["i"]: name for s, name in assigned}

    rows = []
    for ln in lines:
        cells = {}
        for s in ln["spans"]:
            name = col_of[s["i"]]
            if name in cells:
                fail(f"{where}: line yc={ln['yc']:.1f} has two spans in column {name}: {cells[name]['text']!r} and {s['text']!r}")
            cells[name] = s
        if "size" not in cells:
            fail(f"{where}: line yc={ln['yc']:.1f} has no size cell: " + ", ".join(f"{k}={v['text']!r}" for k, v in cells.items()))
        rows.append(dict(yc=ln["yc"], cells=cells))
    return rows


def build_regular_variants(cat_id, spec, rows, stats):
    """Turn rows into variants; validate/parse every cell; return (variants, table_stats)."""
    variants = []
    prices = spec["prices"]
    total = 0
    star_cells = 0
    money_cells = 0

    if spec.get("ranges"):
        # Sheet layout of a range:  row[from size, bag] / row['الی', prices, bag] / row[to size, bag].
        # A range therefore occupies exactly three consecutive lines and is emitted
        # as ONE variant (range_from / range_to); the boundary rows carry no prices.
        is_range_mid = [r["cells"]["size"]["text"] == "الی" for r in rows]
        for i, flag in enumerate(is_range_mid):
            if not flag:
                continue
            if i == 0 or i + 1 >= len(rows) or is_range_mid[i + 1] or is_range_mid[i - 1]:
                fail(f"{cat_id}: 'الی' row at yc={rows[i]['yc']:.1f} has no from/to rows")
        consumed = [False] * len(rows)
        for i, r in enumerate(rows):
            if consumed[i]:
                continue
            if i + 1 < len(rows) and is_range_mid[i + 1]:
                # 'from' row of the range starting on the next line: consumed by it
                continue
            if i > 0 and is_range_mid[i - 1]:
                # 'to' row of the range that started on the previous line: consumed by it
                continue
            if is_range_mid[i]:
                cells = r["cells"]
                prev = rows[i - 1]["cells"]
                nxt = rows[i + 1]["cells"]
                for k in prices:
                    if k in prev or k in nxt:
                        fail(f"{cat_id}: range boundary row unexpectedly carries {k}")
                    if k not in cells:
                        fail(f"{cat_id}: range row yc={r['yc']:.1f} lacks price cell {k}")
                v, t = make_variant(cat_id, spec, rng_ctx=dict(row=rows[i], prev=prev, nxt=nxt),
                                    price_cells={k: cells[k] for k in prices},
                                    bag_cell=cells.get("bag_count"))
                # boundary rows belong to the same variant (size + bag text only)
                consume(prev["size"], cat_id, "range_from")
                consume(nxt["size"], cat_id, "range_to")
                for side in (prev, nxt):
                    if "bag_count" in side:
                        consume(side["bag_count"], cat_id, "bag_count")
                consumed[i - 1] = consumed[i] = consumed[i + 1] = True
                variants.append(v)
                total += t[0]; star_cells += t[1]; money_cells += t[2]
                continue
            v, t = make_variant(cat_id, spec, row=r, price_cells={k: r["cells"].get(k) for k in prices},
                                bag_cell=r["cells"].get("bag_count"))
            variants.append(v)
            total += t[0]; star_cells += t[1]; money_cells += t[2]
            consumed[i] = True
    else:
        for r in rows:
            cells = r["cells"]
            for k in prices:
                if k not in cells:
                    fail(f"{cat_id}: line yc={r['yc']:.1f} lacks price cell {k} (size={cells['size']['text']!r})")
            v, t = make_variant(cat_id, spec, row=r, price_cells={k: cells[k] for k in prices},
                                bag_cell=cells.get("bag_count"))
            variants.append(v)
            total += t[0]; star_cells += t[1]; money_cells += t[2]

    ids = [v["id"] for v in variants]
    if len(set(ids)) != len(ids):
        fail(f"{cat_id}: duplicate variant ids: {ids}")
    return variants, dict(rows=len(rows), variants=len(variants), money_cells=money_cells,
                          star_cells=star_cells, sum_toman=total)


def make_variant(cat_id, spec, row=None, rng_ctx=None, price_cells=None, bag_cell=None):
    if rng_ctx is not None:
        cells = rng_ctx["row"]["cells"]
        size_from = rng_ctx["prev"]["size"]["text"]
        size_to = rng_ctx["nxt"]["size"]["text"]
        size = f"{size_from} تا {size_to}"
        size_key = f"{size_from}|{size_to}"
        src_size = None
    else:
        cells = row["cells"]
        size, src_size = canonical_size(cells["size"]["text"])
        size_key = size

    prices = {}
    listed = {}
    total = 0
    stars = 0
    money = 0
    for k in spec["prices"]:
        cell = price_cells[k]
        if cell is None:
            yc_txt = f"{row['yc']:.1f}" if row else "range"
            fail(f"{cat_id}: size {size!r} has no price cell {k} (row yc={yc_txt})")
        val, is_star = parse_money(cell["text"])
        if val is None and not is_star:
            fail(f"{cat_id}: price cell {k} text {cell['text']!r} is neither money nor '*' (size={size!r})")
        prices[k] = val
        listed[k] = cell["text"]
        consume(cell, cat_id, k)
        if is_star:
            stars += 1
        else:
            total += val
            money += 1

    variant = {"id": make_id(cat_id, size, range_from=(rng_ctx["prev"]["size"]["text"] if rng_ctx else None),
                             range_to=(rng_ctx["nxt"]["size"]["text"] if rng_ctx else None))}
    variant["size"] = size
    if rng_ctx is not None:
        variant["range_from"] = rng_ctx["prev"]["size"]["text"]
        variant["range_to"] = rng_ctx["nxt"]["size"]["text"]
    elif src_size is not None:
        variant["source_size"] = src_size
    if "length" in cells:
        variant["length"] = clean_text(cells["length"]["text"])
        consume(cells["length"], cat_id, "length")
    variant["bag_count"] = None
    if bag_cell is not None:
        variant["bag_count"] = parse_bag(bag_cell["text"])
        consume(bag_cell, cat_id, "bag_count")
    variant["prices"] = prices
    variant["listed_price_text"] = listed
    variant["source_page"] = spec["page"]
    consume(cells["size"], cat_id, "size")
    return variant, (total, stars, money)


# ---------------------------------------------------------------------------
# Variant ids: same scheme as the PL1405-02 catalog.
# ---------------------------------------------------------------------------
PART_PREFIX = {"cap": "cap", "nipple": "nipple", "double-nipple": "double-nipple",
               "elbow-45": "elbow45", "elbow-180": "elbow180", "elbow-90": "elbow90",
               "reducer-inch": "reducer-inch", "reducer-mm": "reducer-mm",
               "tee-inch": "tee-inch", "tee-mm": "tee-mm", "springer": "springer"}


def _plain_slug(size: str) -> str:
    """2 -> 2 ; 2/5 -> 2-5 ; 5\" -> 5in ; 2/5*2 -> 2-5-2"""
    s = size.replace('"', "in")
    s = s.replace("/", "-").replace("*", "-")
    return re.sub(r"-+", "-", s).strip("-")


def _inch_slug(size: str) -> str:
    """5\"*2\" -> 5in-2in ; 5\"*2 1/2\" -> 5in-2-1-2in"""
    s = size.replace('"', "in")
    s = s.replace("*", "-").replace(" ", "-").replace("/", "-")
    return re.sub(r"-+", "-", s).strip("-")


# Text-layer artefacts of the Google-Sheets export: the printed sheet reads
# «2 1/2» but the text layer stores «21/2» / «21*2».  The canonical form is the
# one already used by the PL1405-02 catalog ids; the raw text is kept in
# ``source_size``.
MANGLED_SIZES = {'5"*21/2"': '5"*2 1/2"', '6"*21*2"': '6"*2 1/2"'}


def canonical_size(size: str):
    """Return (canonical size, source_size or None)."""
    if size in MANGLED_SIZES:
        return MANGLED_SIZES[size], size
    return size, None


def make_id(cat_id, size, range_from=None, range_to=None) -> str:
    pref = PART_PREFIX[cat_id]
    if cat_id == "springer":
        return f"{pref}-" + size.replace("*", "x").replace("/", "-")
    if cat_id == "tee-inch":
        if range_from is not None:
            return f"{pref}-{_inch_slug(range_from)}-to-{_inch_slug(range_to)}"
        return f"{pref}-" + _plain_slug(size)
    if cat_id == "reducer-inch":
        return f"{pref}-" + _inch_slug(size)
    return f"{pref}-" + _plain_slug(size)


# ---------------------------------------------------------------------------
# Elbow-90 (2-row striped bands anchored on the size line)
# ---------------------------------------------------------------------------
def extract_e90(spans):
    pg = E90_REGION["page"]
    x0, x1 = E90_REGION["x"]
    y0, y1 = E90_REGION["y"]
    region = [s for s in spans if s["page"] == pg and x0 <= s["xc"] < x1 and y0 <= s["yc"] < y1]
    if not region:
        fail("elbow-90: no spans in region")

    size_spans = []
    for s in region:
        name, centre = min(E90_COLS, key=lambda c: abs(s["xc"] - c[1]))
        if name == "size" and abs(s["xc"] - centre) <= TOL:
            if not re.search(r"\d", s["text"]):
                fail(f"elbow-90: size column span without a digit: {s['text']!r} at yc={s['yc']:.1f}")
            size_spans.append(s)
    size_spans.sort(key=lambda s: s["yc"])
    if len(size_spans) < 5:
        fail(f"elbow-90: only {len(size_spans)} size anchors found")

    bands = []
    for i, ss in enumerate(size_spans):
        lo = ss["yc"] - E90_BAND_TOP
        hi = ss["yc"] + E90_BAND_BOTTOM
        if i > 0 and lo <= size_spans[i - 1]["yc"]:
            fail(f"elbow-90: bands overlap at size {ss['text']!r}")
        bands.append(dict(lo=lo, hi=hi, size=ss, spans=[]))

    for s in region:
        inb = [b for b in bands if b["lo"] <= s["yc"] <= b["hi"]]
        if len(inb) != 1:
            fail(f"elbow-90: span {s['text']!r} yc={s['yc']:.1f} xc={s['xc']:.1f} falls in {len(inb)} bands (expected 1)")
        inb[0]["spans"].append(s)

    variants = []
    wall_texts = []
    total = 0
    money_cells = 0
    star_cells = 0
    for b in bands:
        syc = b["size"]["yc"]
        cells = {}
        wall = []
        for s in b["spans"]:
            # The bag column carries the bag count (or '*') either on the size
            # line (sizes 2..10) or on the wall sub-line (5" and above); in this
            # column nothing else is ever printed, so it is always the bag.
            if s is not b["size"]:
                bag_name, bag_d = min(E90_COLS, key=lambda c: abs(s["xc"] - c[1]))
                if bag_name == "bag_count" and abs(s["xc"] - bag_d) <= TOL:
                    if "bag_count" in cells:
                        fail(f"elbow-90 band size={b['size']['text']!r}: two bag spans")
                    cells["bag_count"] = s
                    continue
            # vertical split first: the wall-thickness sub-line is never a price,
            # and its figures are printed slightly off the price-column centres.
            if s is not b["size"] and s["yc"] >= syc + E90_TOP_SLACK:
                consume(s, "elbow-90", "wall")
                wall.append(s)
                continue
            name, centre = min(E90_COLS, key=lambda c: abs(s["xc"] - c[1]))
            if abs(s["xc"] - centre) > TOL:
                fail(f"elbow-90 band size={b['size']['text']!r}: span {s['text']!r} xc={s['xc']:.1f} outside columns")
            if name == "size":
                if s is not b["size"]:
                    fail(f"elbow-90 band size={b['size']['text']!r}: second size span {s['text']!r}")
                continue
            # price columns: top part = price/star (already guaranteed by the split above)
            if name in cells:
                fail(f"elbow-90 band size={b['size']['text']!r}: two price spans for {name}")
            cells[name] = s
        for k in E90_PRICES:
            if k not in cells:
                fail(f"elbow-90 band size={b['size']['text']!r}: missing price cell {k}")
        size_text = b["size"]["text"]
        prices = {}
        listed = {}
        for k in E90_PRICES:
            cell = cells[k]
            val, is_star = parse_money(cell["text"])
            if val is None and not is_star:
                fail(f"elbow-90 band size={size_text!r}: price {k} text {cell['text']!r} invalid")
            prices[k] = val
            listed[k] = cell["text"]
            consume(cell, "elbow-90", k)
            if is_star:
                star_cells += 1
            else:
                total += val
                money_cells += 1
        consume(b["size"], "elbow-90", "size")
        consume(cells["bag_count"], "elbow-90", "bag_count")
        v = {"id": make_id("elbow-90", size_text), "size": size_text,
             "bag_count": parse_bag(cells["bag_count"]["text"]),
             "prices": prices, "listed_price_text": listed, "source_page": 1}
        variants.append(v)
        wall_texts.append(dict(size=size_text, texts=[w["text"] for w in wall]))
    return variants, dict(rows=len(bands), variants=len(variants), money_cells=money_cells,
                          star_cells=star_cells, sum_toman=total, wall=wall_texts)


# ---------------------------------------------------------------------------
# Span accounting: every span inside a data region must be used exactly once.
# ---------------------------------------------------------------------------
def in_data_region(sp, region):
    return (sp["page"] == region["page"] and region["x"][0] <= sp["xc"] < region["x"][1]
            and region["y"][0] <= sp["yc"] < region["y"][1])


def check_headers(doc):
    """Verify the printed header words sit above the declared columns.
    Every *required* word of a column must be found within HEADER_TOL of that
    column's centre; a required word found nearer to a DIFFERENT column of the
    same table is a swapped header and aborts the extraction."""
    words = []
    for pi, page in enumerate(doc):
        for w in page.get_text("words"):
            t = clean_text(w[4]).replace("\u200b", "")
            if not t:
                continue
            words.append(dict(page=pi + 1, xc=(w[0] + w[2]) / 2, yc=(w[1] + w[3]) / 2, text=t))
    results = []
    for spec in REGULAR_TABLES:
        pg = spec["page"]
        x0, x1 = spec["x"]
        hy = HEADER_Y[spec["id"]]
        in_hdr = [w for w in words if w["page"] == pg and x0 <= w["xc"] < x1 and hy[0] <= w["yc"] < hy[1]]
        hdr = REGULAR_HEADERS.get(spec["id"], {})
        for col, req in hdr.items():
            if not req:
                continue
            centre = dict(spec["cols"])[col]
            found_any = False
            for word in req:
                hits = [w for w in in_hdr if w["text"] == word]
                if not hits:
                    continue
                for w in hits:
                    nearest = min(spec["cols"], key=lambda c: abs(w["xc"] - c[1]))
                    d = abs(w["xc"] - centre)
                    if d <= HEADER_TOL and nearest[0] == col:
                        found_any = True
                    elif nearest[0] != col and abs(w["xc"] - nearest[1]) <= HEADER_TOL \
                            and word in (hdr.get(nearest[0]) or []):
                        fail(f"{spec['id']} p{pg}: header word {word!r} at xc={w['xc']:.1f} sits above column "
                             f"{nearest[0]} (centre {nearest[1]}) but is required by column {col} (centre {centre}) "
                             f"— column order swapped?")
            if not found_any:
                fail(f"{spec['id']} p{pg}: no header word {req} found above column {col} (centre {centre})")
        results.append(f"{spec['id']}: headers OK")
    # Elbow-90
    x0, x1 = E90_REGION["x"]
    hy = HEADER_Y["elbow-90"]
    in_hdr = [w for w in words if w["page"] == E90_REGION["page"] and x0 <= w["xc"] < x1
              and hy[0] <= w["yc"] < hy[1]]
    for col, req in E90_HEADERS.items():
        centre = dict(E90_COLS)[col]
        ok = False
        for word in req:
            for w in in_hdr:
                if w["text"] != word:
                    continue
                nearest = min(E90_COLS, key=lambda c: abs(w["xc"] - c[1]))
                if abs(w["xc"] - centre) <= HEADER_TOL and nearest[0] == col:
                    ok = True
                elif nearest[0] != col and abs(w["xc"] - nearest[1]) <= HEADER_TOL:
                    fail(f"elbow-90: header word {word!r} at xc={w['xc']:.1f} sits above {nearest[0]} "
                         f"but is required by {col} — column order swapped?")
        if not ok:
            fail(f"elbow-90: no header word {req} above column {col} (centre {centre})")
    results.append("elbow-90: headers OK")
    return results


def region_label(sp):
    for spec in REGULAR_TABLES:
        if in_data_region(sp, dict(page=spec["page"], x=spec["x"], y=spec["y"])):
            return spec["id"]
    if in_data_region(sp, E90_REGION):
        return "elbow-90"
    return "outside"


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    ap = argparse.ArgumentParser()
    ap.add_argument("--pdf", default=None, help="original PDF (SHA-256 verified)")
    ap.add_argument("--out", default=os.path.join(DATA_DIR, CATALOG_FILE))
    ap.add_argument("--report", action="store_true", help="print every extracted variant")
    ap.add_argument("--verify-report", default=None, help="write human-readable verification report")
    args = ap.parse_args()

    pdf_path = source_pdf(BRAND_KEY, args.pdf)
    src = SOURCES[BRAND_KEY]
    doc = pymupdf.open(pdf_path)
    if doc.page_count != 2:
        fail(f"expected 2 pages, got {doc.page_count}")

    spans = collect_spans(doc)
    if len(spans) < 500:
        fail(f"suspiciously few spans: {len(spans)}")

    # header self-checks (list number + date + printed title tokens)
    text1 = doc[0].get_text()
    text2 = doc[1].get_text()
    for token, txt, pg in [("PL1405-08", text1, 1), ("1405/09/18", text1, 1),
                           ("PL1405-08", text2, 2), ("1405/09/18", text2, 2), ("IRANETESAL.COM", text2, 2)]:
        if token not in txt:
            fail(f"page {pg}: expected printed token {token!r} not in text layer")

    report_lines = []
    all_variants = {}
    table_stats = {}

    header_checks = check_headers(doc)

    for spec in REGULAR_TABLES:
        rows = extract_regular_table(spans, spec)
        variants, st = build_regular_variants(spec["id"], spec, rows, table_stats)
        all_variants[spec["id"]] = variants
        table_stats[spec["id"]] = st
        report_lines.append(f"{spec['id']:14s} rows={st['rows']:3d} variants={st['variants']:3d} "
                            f"money={st['money_cells']:3d} star={st['star_cells']:3d} sum={st['sum_toman']:,}")

    e90_variants, e90_stats = extract_e90(spans)
    all_variants["elbow-90"] = e90_variants
    table_stats["elbow-90"] = e90_stats
    report_lines.append(f"{'elbow-90':14s} rows={e90_stats['rows']:3d} variants={e90_stats['variants']:3d} "
                        f"money={e90_stats['money_cells']:3d} star={e90_stats['star_cells']:3d} sum={e90_stats['sum_toman']:,}")

    # ------------------------------------------------------------ accounting
    used = {}
    used_ids = [s["i"] for s in spans if s["_used_by"] is not None]
    # (consume() already rejected any double consumption at assignment time)

    in_region = [s for s in spans if region_label(s) != "outside"]
    missing = [s for s in in_region if s.get("_used_by") is None]
    if missing:
        detail = "; ".join(f"p{s['page']} xc={s['xc']:.1f} yc={s['yc']:.1f} {s['text']!r}" for s in missing[:30])
        fail(f"{len(missing)} span(s) inside data regions are unaccounted for: {detail}")

    outside = [s for s in spans if region_label(s) == "outside"]
    # outside region = headers, footnotes, titles, red notes; classify for the report
    out_bold = sum(1 for s in outside if s["bold"])
    out_notes = len(outside) - out_bold

    # --------------------------------------------------- checksum cross-check
    grand_total = 0
    grand_money = 0
    grand_star = 0
    grand_rows = 0
    for cat in all_variants:
        st = table_stats[cat]
        grand_total += st["sum_toman"]
        grand_money += st["money_cells"]
        grand_star += st["star_cells"]
        grand_rows += st["rows"]
    # independent recomputation directly from raw span text of used price cells
    raw_total = 0
    raw_money = 0
    raw_star = 0
    for s in spans:
        ub = s.get("_used_by")
        if not ub:
            continue
        cat, field = ub
        if field in ("size", "bag_count", "length", "wall", "range_from", "range_to"):
            continue
        t = s["text"]
        if t == STAR:
            raw_star += 1
        elif MONEY.match(t):
            raw_total += int(t.replace(",", ""))
            raw_money += 1
        else:
            fail(f"used price span {t!r} is neither money nor '*'")
    if raw_total != grand_total:
        fail(f"checksum mismatch: json sum={grand_total} raw sum={raw_total}")
    if raw_money != grand_money or raw_star != grand_star:
        fail(f"cell-count mismatch: json money={grand_money}/{raw_money} star={grand_star}/{raw_star}")

    # --------------------------------------------------------------- catalog
    categories = []
    for cid, title, title_en, group, desc, cols in CATEGORY_META:
        vs = all_variants[cid]
        cat = {
            "id": cid, "title": title, "title_en": title_en, "group": group,
            "description": desc, "unit": "عدد",
            "columns": [{"key": k, "label": lab} for k, lab in cols],
            "variants": vs,
        }
        categories.append(cat)

    catalog = {
        "schema_version": 1,
        "brand_id": BRAND_ID,
        "version": SOURCE_DATE.replace("/", "."),
        "title": TITLE,
        "brand": "ایران اتصال",
        "supplier": "ایران اتصال آسیا",
        "list_no": LIST_NO,
        "source_date": SOURCE_DATE,
        "source_date_gregorian": SOURCE_DATE_GREGORIAN,
        "currency": "IRT",
        "currency_label": "تومان",
        "verification_status": "extracted_checksum_verified",
        "price_basis": PRICE_BASIS,
        "notes": NOTES,
        "source": {
            "site": "https://pipe-tehran.ir/",
            "page_url": "https://pipe-tehran.ir/",
            "pdf_url": src["url"],
            "file_name": src["file"],
            "sha256": src["sha256"],
            "pages": src["pages"],
            "media_id": src["media_id"],
            "wp_uploaded": src["wp_uploaded"],
            "list_no_printed": LIST_NO,
            "date_printed": SOURCE_DATE,
            "extracted_at": now_iso(),
            "extraction_method": EXTRACTION_METHOD,
            "currency_note": "sheet carries no Rial/VAT wording; amounts stored as printed in Toman (same convention as the PL1405-02 catalog)",
        },
        "categories": categories,
    }

    os.makedirs(os.path.dirname(os.path.abspath(args.out)), exist_ok=True)
    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=1)
        f.write("\n")

    out_sha = hashlib.sha256(open(args.out, "rb").read()).hexdigest()

    # --------------------------------------------------------------- report
    lines = []
    lines.append("PL1405-08 extraction verification report")
    lines.append(f"generated_at: {now_iso()}")
    lines.append(f"pdf: {os.path.basename(pdf_path)} sha256={sha256_file(pdf_path)} size={os.path.getsize(pdf_path)}")
    lines.append(f"output: {os.path.basename(args.out)} sha256={out_sha}")
    lines.append("")
    lines.append("Per-table summary (money = numeric price cells, star = '*' cells kept as null):")
    for r in report_lines:
        lines.append("  " + r)
    lines.append("")
    lines.append(f"TOTAL rows={grand_rows} variants={sum(len(v) for v in all_variants.values())} "
                 f"money_cells={grand_money} star_cells={grand_star} sum_toman={grand_total:,}")
    lines.append("")
    lines.append("Span accounting:")
    lines.append(f"  total spans (non-empty, zero-width stripped): {len(spans)}")
    lines.append(f"  spans inside data regions: {len(in_region)}  (all assigned exactly once: {len(used_ids)} used)")
    lines.append(f"  spans outside data regions (headers/footnotes/titles/notes): {len(outside)} "
                 f"(bold={out_bold}, other={out_notes})")
    lines.append("")
    lines.append("Checksum: sum of numeric price cells from raw spans == sum in catalog: "
                 f"{raw_total:,} == {grand_total:,}  [PASS]")
    lines.append("")
    lines.append("Header self-check (printed header words must sit above the declared columns):")
    for h in header_checks:
        lines.append("  " + h)
    lines.append("")
    lines.append("Elbow-90 wall-thickness sub-line spans excluded from prices (per band):")
    for w in e90_stats["wall"]:
        lines.append(f"  size={w['size']!r}: {w['texts']}")
    lines.append("")
    lines.append("All money strings matched ^\\d{{1,3}}(,\\d{{3}})+$ or ^\\d+$; '*' -> null; bag '1,500' -> 1500.")
    lines.append("")
    lines.append("Variant ids were generated with the same scheme as the PL1405-02 catalog; "
                 "range rows use range_from/range_to and size '<from> تا <to>'.")

    report_text = "\n".join(lines) + "\n"

    if args.verify_report:
        with open(args.verify_report, "w", encoding="utf-8") as f:
            f.write(report_text)
    print(report_text)

    if args.report:
        print("=" * 70)
        for cat in categories:
            print(f"## {cat['id']}  ({len(cat['variants'])} variants)")
            for v in cat["variants"]:
                print("  ", json.dumps(v, ensure_ascii=False))

    # sanity: no leftover marker keys in the output
    raw_out = open(args.out, encoding="utf-8").read()
    if "_used_by" in raw_out:
        fail("internal marker leaked into output")


if __name__ == "__main__":
    main()
