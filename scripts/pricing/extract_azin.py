# -*- coding: utf-8 -*-
"""Extract the official «آذین لوله» (Azin Pipe) price list (1405/09/21) into the
Azin Proforma catalog schema.

Source PDF: https://pipe-tehran.ir/wp-content/uploads/2026/12/لیست-قیمت-آذین-1405.09.21_.pdf
(printed on the official Gitkala / Azin Luleh letterhead; prices in Rial,
including 10% VAT).  Prices are converted exactly to Tomans (Rial / 10) for
the app's API contract; the printed Rial amount is kept per variant in
``listed_price_rial``.

Usage:
    python extract_azin.py [--pdf PATH] [--out PATH]
"""
from __future__ import annotations

import argparse
import json
import os
import re
import sys

import pymupdf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pricing_common import (  # noqa: E402
    DATA_DIR, SOURCES, clean_digits, now_iso, parse_rial, rial_to_toman, source_pdf,
)

BRAND_KEY = "azin"
CATALOG_FILE = "catalog.azin.json"

# ---------------------------------------------------------------------------
# Category metadata (titles are the printed headings, cleaned of PDF ligature
# artifacts; English titles are translations for the bilingual UI).
# ---------------------------------------------------------------------------
G_PIPES = "لوله‌های پلیمری"
G_FITTINGS = "اتصالات پلیمری"
G_METAL = "اتصالات پلیمری — فلزی"
G_VALVES = "شیرهای پلیمری"
G_ACC = "ملزومات لوله‌کشی پلیمری"

AZIN_CATS = {
    # ---------------- page 1 : pipes and couplings ----------------
    "pipe-3layer": dict(
        title="لوله سه‌لایه PP-RCT", title_en="PP-RCT Three-Layer Pipe", group=G_PIPES,
        description="لوله پلی‌پروپیلن سه‌لایه PP-RCT؛ قیمت به ازای هر متر است و عدد ستون bag_count متراژ هر بسته (کارتن) را نشان می‌دهد.",
        unit="متر", pack_unit="متر در بسته"),
    "pipe-single-layer": dict(
        title="لوله تک‌لایه PP-RCT", title_en="PP-RCT Single-Layer Pipe", group=G_PIPES,
        description="لوله پلی‌پروپیلن تک‌لایه PP-RCT؛ قیمت به ازای هر متر است و عدد ستون bag_count متراژ هر بسته (کارتن) را نشان می‌دهد.",
        unit="متر", pack_unit="متر در بسته"),
    "bushing-reducer": dict(
        title="بوشن تبدیل", title_en="Reducing Coupling (Bushing)", group=G_FITTINGS,
        description="بوشن تبدیل پلی‌پروپیلن برای اتصال دو لوله با قطر متفاوت (اندازه به‌صورت قطر بزرگ*قطر کوچک).",
        unit="عدد", pack_unit="عدد در کارتن"),
    "bushing": dict(
        title="بوشن", title_en="Coupling (Bushing)", group=G_FITTINGS,
        description="بوشن (کوپلر) پلی‌پروپیلن هم‌قطر برای اتصال دو لوله.",
        unit="عدد", pack_unit="عدد در کارتن"),
    # ---------------- page 2 ----------------
    "tee-corner": dict(
        title="سه‌راهی سه‌کنج", title_en="Corner Tee (3-Way)", group=G_FITTINGS,
        description="سه‌راهی سه‌کنج پلی‌پروپیلن.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "tee-reducer": dict(
        title="سه‌راهی تبدیل", title_en="Reducing Tee", group=G_FITTINGS,
        description="سه‌راهی تبدیل پلی‌پروپیلن؛ اندازه به‌صورت سه قطر متصل‌شده درج شده است.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "end-cap": dict(
        title="درپوش", title_en="End Cap", group=G_FITTINGS,
        description="درپوش انتهایی پلی‌پروپیلن برای مسدود کردن انتهای لوله.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "bend-pipe-single": dict(
        title="لوله خم‌دار تک‌لایه PP-RCT", title_en="PP-RCT Single-Layer Bend Pipe", group=G_FITTINGS,
        description="لوله خم‌دار (زانودار) تک‌لایه PP-RCT؛ فروش به‌صورت عدد.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "bend-pipe-3layer": dict(
        title="لوله خم‌دار سه‌لایه PP-RCT", title_en="PP-RCT Three-Layer Bend Pipe", group=G_FITTINGS,
        description="لوله خم‌دار (زانودار) سه‌لایه PP-RCT؛ فروش به‌صورت عدد.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-90": dict(
        title="زانو ۹۰ درجه", title_en="90° Elbow", group=G_FITTINGS,
        description="زانوی ۹۰ درجه پلی‌پروپیلن.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-chopaghi": dict(
        title="زانو چپقی", title_en="45° Elbow (Chopaghi)", group=G_FITTINGS,
        description="زانو چپقی (۴۵ درجه) پلی‌پروپیلن؛ در لیست رسمی به‌صورت ردیفی جدا از «زانو ۴۵ درجه» آمده است.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-90-reducer": dict(
        title="زانو تبدیل ۹۰ درجه", title_en="90° Reducing Elbow", group=G_FITTINGS,
        description="زانوی تبدیل ۹۰ درجه پلی‌پروپیلن با دو قطر متفاوت.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-45": dict(
        title="زانو ۴۵ درجه", title_en="45° Elbow", group=G_FITTINGS,
        description="زانوی ۴۵ درجه پلی‌پروپیلن.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "tee": dict(
        title="سه‌راهی", title_en="Tee", group=G_FITTINGS,
        description="سه‌راهی هم‌قطر پلی‌پروپیلن.",
        unit="عدد", pack_unit="عدد در کارتن"),
    # ---------------- page 3 : metal-reinforced / transitional fittings ----------------
    "bushing-male-thread": dict(
        title="بوشن یک‌سر ماسوره فلزی", title_en="Metal Coupling with Male Thread", group=G_METAL,
        description="بوشن پلیمری با یک سر ماسوره فلزی (روپیچ) برای اتصال به سیستم رزوه‌ای.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "socket-female": dict(
        title="مغزی یک‌سر فلزی", title_en="Metal Female Threaded Socket", group=G_METAL,
        description="مغزی (سوکت) با یک سر رزوه فلزی داخلی (توپیچ).",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-bushing": dict(
        title="زانو یک‌سر بوشن فلزی", title_en="Metal Elbow with One Coupling End", group=G_METAL,
        description="زانوی ۹۰ درجه با یک سر بوشن فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-bushing-double": dict(
        title="زانو بوشن فلزی زوج", title_en="Metal Elbow with Two Coupling Ends", group=G_METAL,
        description="زانوی ۹۰ درجه با دو سر بوشن فلزی (زوج).",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-radiator-double": dict(
        title="زانو زوج رادیاتوری ۵۰۰ یک‌سر بوشن فلزی", title_en="Radiator Elbow 500 mm with Coupling", group=G_METAL,
        description="زانوی زوج رادیاتوری با فاصله ۵۰۰ میلی‌متر و یک سر بوشن فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-female": dict(
        title="زانو یک‌سر مغزی فلزی", title_en="Metal Elbow with One Female Thread", group=G_METAL,
        description="زانوی ۹۰ درجه با یک سر مغزی فلزی (رزوه داخلی).",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-male-thread": dict(
        title="زانویی یک‌سر ماسوره فلزی", title_en="Metal Elbow with One Male Thread", group=G_METAL,
        description="زانویی ۹۰ درجه با یک سر ماسوره فلزی (رزوه خارجی).",
        unit="عدد", pack_unit="عدد در کارتن"),
    "bend-pipe-double-bushing": dict(
        title="لوله خم‌دار دوسربوشن", title_en="Bend Pipe with Two Coupling Ends", group=G_FITTINGS,
        description="لوله خم‌دار (زانودار) با بوشن در دو سر؛ فروش به‌صورت عدد.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "pipe-clamp": dict(
        title="پل بست‌دار", title_en="Pipe Clamp with Bracket", group=G_FITTINGS,
        description="پل (بست نگه‌دارنده) لوله همراه با بست.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "pipe-clamp-export": dict(
        title="پل (صادراتی)", title_en="Pipe Clamp (Export)", group=G_FITTINGS,
        description="پل لوله نسخه صادراتی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "cross": dict(
        title="چهارراهی", title_en="Cross", group=G_FITTINGS,
        description="چهارراهی پلی‌پروپیلن.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-bushing-wall": dict(
        title="زانو بوشن فلزی دیواری", title_en="Wall-Mount Metal Elbow with Coupling", group=G_METAL,
        description="زانوی دیواری با بوشن فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "elbow-female-wall": dict(
        title="زانو مغزی فلزی دیواری", title_en="Wall-Mount Metal Elbow with Female Thread", group=G_METAL,
        description="زانوی دیواری با مغزی فلزی (رزوه داخلی).",
        unit="عدد", pack_unit="عدد در کارتن"),
    "bushing-single": dict(
        title="بوشن یک‌سر فلزی", title_en="Metal Coupling with One Threaded End", group=G_METAL,
        description="بوشن با یک سر فلزی رزوه‌شده (ماسوره/مغزی) برای اتصال به سیستم فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    # ---------------- page 4 : valves + metal unions / tees ----------------
    "valve-brass-female": dict(
        title="شیر مغزی برنجی", title_en="Brass Female Valve", group=G_VALVES,
        description="شیر (شیرفلکه) با مغزی برنجی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "valve-weld-45": dict(
        title="شیرفلکه دوسر جوش ۴۵ درجه", title_en="Valve, Both Ends Weldable, 45°", group=G_VALVES,
        description="شیرفلکه با دو سر جوشی و زاویه ۴۵ درجه.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "valve-complete": dict(
        title="شیر فلکه کامل", title_en="Complete Valve", group=G_VALVES,
        description="شیرفلکه کامل. دو سایز ۵۰ و ۶۳ در لیست رسمی «بزودی» اعلام شده و قیمت ندارند.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "valve-old-design": dict(
        title="شیر فلکه طرح قدیم", title_en="Valve (Old Design)", group=G_VALVES,
        description="شیرفلکه طرح قدیم.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "valve-complete-clamp": dict(
        title="شیر فلکه کامل بست‌دار", title_en="Complete Valve with Clamp", group=G_VALVES,
        description="شیرفلکه کامل همراه با بست.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "valve-body-upper": dict(
        title="بالا تنه شیرفلکه", title_en="Valve Upper Body", group=G_VALVES,
        description="بدنه بالایی (بالا تنه) شیرفلکه.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "valve-body-upper-old": dict(
        title="بالا تنه شیر فلکه طرح قدیم", title_en="Valve Upper Body (Old Design)", group=G_VALVES,
        description="بدنه بالایی شیرفلکه طرح قدیم.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "valve-body-lower": dict(
        title="پایین تنه شیر فلکه", title_en="Valve Lower Body", group=G_VALVES,
        description="بدنه پایینی (پایین تنه) شیرفلکه.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "valve-handle": dict(
        title="دسته شیرفلکه", title_en="Valve Handle", group=G_VALVES,
        description="دسته شیرفلکه؛ تعداد در کارتن در لیست رسمی با «–» (بدون مقدار) درج شده است.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "union-bushing": dict(
        title="مهره ماسوره بوشن فلزی", title_en="Metal Union with Coupling End", group=G_METAL,
        description="مهره ماسوره با یک سر بوشن فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "union-bushing-combined": dict(
        title="مهره ماسوره تلفیقی بوشن فلزی", title_en="Combined Metal Union with Coupling End", group=G_METAL,
        description="مهره ماسوره تلفیقی با بوشن فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "union-female-combined": dict(
        title="مهره ماسوره تلفیقی مغزی فلزی", title_en="Combined Metal Union with Female Thread", group=G_METAL,
        description="مهره ماسوره تلفیقی با مغزی فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "tee-bushing": dict(
        title="سه‌راهی بوشن فلزی", title_en="Metal Tee with Coupling End", group=G_METAL,
        description="سه‌راهی با بوشن فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "tee-female": dict(
        title="سه‌راهی مغزی فلزی", title_en="Metal Tee with Female Thread", group=G_METAL,
        description="سه‌راهی با مغزی فلزی (رزوه داخلی).",
        unit="عدد", pack_unit="عدد در کارتن"),
    "tee-bushing-wall": dict(
        title="سه‌راهی بوشن فلزی دیواری", title_en="Wall-Mount Metal Tee with Coupling", group=G_METAL,
        description="سه‌راهی دیواری با بوشن فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "tee-female-wall": dict(
        title="سه‌راهی مغزی فلزی دیواری", title_en="Wall-Mount Metal Tee with Female Thread", group=G_METAL,
        description="سه‌راهی دیواری با مغزی فلزی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "union-weld": dict(
        title="مهره ماسوره دوسر جوش", title_en="Union, Both Ends Weldable", group=G_METAL,
        description="مهره ماسوره با دو سر جوشی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    # ---------------- page 5 : accessories ----------------
    "flange": dict(
        title="فلنج پلیمری", title_en="Polymer Flange", group=G_ACC,
        description="فلنج پلیمری.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "flange-adapter": dict(
        title="آداپتور فلنج پلیمری", title_en="Polymer Flange Adapter", group=G_ACC,
        description="آداپتور فلنج پلیمری.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "pipe-clip": dict(
        title="بست لوله", title_en="Pipe Clip", group=G_ACC,
        description="بست نگه‌دارنده لوله.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "pipe-clip-double": dict(
        title="بست زوج لوله", title_en="Double Pipe Clip", group=G_ACC,
        description="بست زوج (دو لوله در کنار هم).",
        unit="عدد", pack_unit="عدد در کارتن"),
    "plug-tall-new": dict(
        title="درپوش پایه بلند پلاستیکی طرح جدید", title_en="Tall Plastic Plug (New Design)", group=G_ACC,
        description="درپوش پایه بلند پلاستیکی طرح جدید؛ در دو رنگ آبی و قرمز.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "plug-tall": dict(
        title="درپوش پایه بلند پلاستیکی", title_en="Tall Plastic Plug", group=G_ACC,
        description="درپوش پایه بلند پلاستیکی؛ در دو رنگ آبی و قرمز.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "plug-short": dict(
        title="درپوش پایه کوتاه پلاستیکی", title_en="Short Plastic Plug", group=G_ACC,
        description="درپوش پایه کوتاه پلاستیکی.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "plug-short-oring": dict(
        title="درپوش پایه کوتاه پلاستیکی اُرینگ‌دار", title_en="Short Plastic Plug with O-Ring", group=G_ACC,
        description="درپوش پایه کوتاه پلاستیکی دارای اورینگ.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "installation-template": dict(
        title="شابلون نصب کوتاه", title_en="Short Installation Template", group=G_ACC,
        description="شابلون نصب کوتاه.",
        unit="عدد", pack_unit="عدد در کارتن"),
    "radiator-mount-plate": dict(
        title="صفحه نصب رادیاتوری پلیمری", title_en="Polymer Radiator Mounting Plate", group=G_ACC,
        description="صفحه نصب رادیاتور پلیمری.",
        unit="عدد", pack_unit="عدد در کارتن"),
}

# Layout: for every (page, side) the printed blocks in order, with the number of
# data rows printed under each heading and a keyword that must occur in that
# heading (self-check against the PDF text).  Two «بوشن تبدیل» blocks on page 1
# are merged into one category (same printed heading, complementary sizes).
AZIN_LAYOUT = {
    (1, "L"): [("pipe-3layer", 10, ["سه", "الیه"]), ("bushing-reducer", 13, ["بوشن", "تبدیل"])],
    (1, "R"): [("pipe-single-layer", 10, ["تک", "الیه"]), ("bushing", 10, ["بوشن"]), ("bushing-reducer", 11, ["بوشن", "تبدیل"])],
    (2, "L"): [("tee-corner", 2, ["کنج"]), ("tee-reducer", 15, ["تبدیل"]), ("end-cap", 9, ["درپوش"]),
               ("bend-pipe-single", 3, ["خم", "تک"]), ("bend-pipe-3layer", 3, ["خم", "سه"])],
    (2, "R"): [("elbow-90", 10, ["زانو"]), ("elbow-chopaghi", 2, ["چپقی"]), ("elbow-90-reducer", 2, ["تبدیل"]),
               ("elbow-45", 6, ["زانو"]), ("tee", 10, ["سه"])],
    (3, "L"): [("bushing-male-thread", 2, ["ماسوره"]), ("socket-female", 9, ["مغز"]), ("elbow-bushing", 9, ["زانو", "بوشن"]),
               ("elbow-bushing-double", 2, ["زوج"]), ("elbow-radiator-double", 2, ["رادیاتوری"]),
               ("elbow-female", 4, ["زانو", "مغز"]), ("elbow-male-thread", 2, ["زانو", "ماسوره"])],
    (3, "R"): [("bend-pipe-double-bushing", 3, ["دوسربوشن"]), ("pipe-clamp", 2, ["بست"]), ("pipe-clamp-export", 1, ["صادراتی"]),
               ("cross", 2, ["چهارراهی"]), ("elbow-bushing-wall", 3, ["زانو", "بوشن"]), ("elbow-female-wall", 3, ["زانو", "مغز"]),
               ("bushing-single", 12, ["بوشن", "یکسر"])],
    (4, "L"): [("valve-brass-female", 6, ["برنج"]), ("valve-weld-45", 1, ["دوسر"]), ("valve-complete", 6, ["کامل"]),
               ("valve-old-design", 3, ["قدیم"]), ("valve-complete-clamp", 2, ["کامل", "بست"]),
               ("valve-body-upper", 3, ["باال"]), ("valve-body-upper-old", 3, ["قدیم"]),
               ("valve-body-lower", 3, ["پایین"]), ("valve-handle", 3, ["دسته"])],
    (4, "R"): [("union-bushing", 6, ["مهره", "بوشن"]), ("union-bushing-combined", 3, ["تلفیقى", "بوشن"]),
               ("union-female-combined", 4, ["تلفیقى", "مغز"]), ("tee-bushing", 9, ["سه", "بوشن"]),
               ("tee-female", 1, ["سه", "مغز"]), ("tee-bushing-wall", 3, ["سه", "بوشن"]),
               ("tee-female-wall", 2, ["سه", "مغز"]), ("union-weld", 6, ["دوسر"])],
    (5, "L"): [("flange", 4, ["فلنج"]), ("flange-adapter", 4, ["آداپتور"])],
    (5, "R"): [("pipe-clip", 4, ["بست", "لوله"]), ("pipe-clip-double", 2, ["زوج"]), ("plug-tall-new", 2, ["طرح جدید"]),
               ("plug-tall", 6, ["بلند"]), ("plug-short", 6, ["کوتاه"]), ("plug-short-oring", 2, ["رینگ"]),
               ("installation-template", 2, ["شابلون"]), ("radiator-mount-plate", 1, ["صفحه"])],
}


def norm_key(s: str) -> str:
    s = s.translate(str.maketrans("يىئكۀةأإآ", "یییکهههها"))
    s = s.replace("\u200c", "").replace(" ", "").replace("\u00a0", "")
    s = re.sub(r"[\u064b-\u065f\u0670\u0640]", "", s)  # strip Arabic diacritics / tatweel
    s = re.sub(r"[0-9۰-۹٠-٩]", "", s)
    return s


# ---------------------------------------------------------------------------
# Size normalisation.  The PDF stores inch marks in separate text spans and
# sometimes emits the inch-first compound sizes in visual order; we normalise
# them to a single readable string such as 1/2"*20 or 1 1/2"*50.
# ---------------------------------------------------------------------------
COLORS = ("آبی", "قرمز", "سفید", "نقره‌ای", "طلایی")


def norm_azin_size(tokens):
    tokens = [t.strip() for t in tokens if t.strip()]
    color = None
    rest = []
    for t in tokens:
        if t in COLORS:
            color = t
        else:
            rest.append(t)
    raw = re.sub(r"[\s\u00a0\u200c\u200e\u200f]+", " ", "".join(rest)).strip()
    if re.fullmatch(r"\s*(?:mm\s*500|500\s*mm)\s*", raw):
        return "500 mm", color
    if raw.startswith('"'):
        # The inch-first sizes lose their inch mark to the left of the number
        # in the PDF text layer:  "1/2*20 -> 1/2"*20 ,  "1*32 -> 1"*32 ,
        # "1/4 1*40 -> 1 1/4"*40 ,  "1/2 2*75 -> 2 1/2"*75.
        body = raw[1:].strip()
        if "*" in body:
            left, tail = body.split("*", 1)
            tail = "*" + tail
        else:
            left, tail = body, ""
        left = left.strip()
        m = re.match(r"^(\d+)/(\d+) (\d+)$", left)  # "1/4 1" -> "1 1/4"
        if m:
            left = f"{m.group(3)} {m.group(1)}/{m.group(2)}"
        raw = f'{left}"{tail}'
    raw = raw.replace(" *", "*").replace("* ", "*").replace('""', '"')
    return raw.strip(), color


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    ap = argparse.ArgumentParser()
    ap.add_argument("--pdf", default=None, help="path to the original PDF (verified by SHA-256)")
    ap.add_argument("--out", default=os.path.join(DATA_DIR, CATALOG_FILE))
    ap.add_argument("--report", action="store_true", help="print every extracted variant for review")
    args = ap.parse_args()

    pdf_path = source_pdf(BRAND_KEY, args.pdf)
    src = SOURCES[BRAND_KEY]
    doc = pymupdf.open(pdf_path)

    def rows_of(page):
        spans = []
        for b in page.get_text("dict")["blocks"]:
            for l in b.get("lines", []):
                for s in l.get("spans", []):
                    t = s["text"].strip()
                    if t:
                        x0, y0, x1, y1 = s["bbox"]
                        spans.append((round((y0 + y1) / 2, 1), round(x0, 1), round(x1, 1), t))
        spans.sort()
        rows = []
        for sp in spans:
            if rows and abs(sp[0] - rows[-1][0][0]) <= 3.2:
                rows[-1].append(sp)
            else:
                rows.append([sp])
        return [(round(sum(s[0] for s in r) / len(r), 1), sorted(r, key=lambda s: s[1])) for r in rows]

    def side_cells(cells, side):
        out = []
        for yc, x0, x1, t in cells:
            c = (x0 + x1) / 2
            if side == "L" and c >= 305:
                continue
            if side == "R" and c < 305:
                continue
            out.append((c, t))
        return out

    def is_data(sc):
        return any(re.fullmatch(r"\d{9}", t) for _, t in sc)

    categories = {}   # cat_id -> category dict (insertion order = first appearance)
    order = []
    report = []
    for pi, page in enumerate(doc):
        pno = pi + 1
        rows = rows_of(page)
        for side in ("L", "R"):
            buckets = []
            cur = None
            for yc, cells in rows:
                if yc < 75 or yc > 760:
                    continue
                sc = side_cells(cells, side)
                if not sc:
                    continue
                if is_data(sc):
                    if cur is None:
                        cur = {"header": "", "yc": yc, "rows": []}
                        buckets.append(cur)
                    cur["rows"].append((yc, sc))
                else:
                    alpha = "".join(t for _, t in sc)
                    if re.search(r"[A-Za-z\u0600-\u06FF]", alpha):
                        cur = {"header": alpha, "yc": yc, "rows": []}
                        buckets.append(cur)
            data_buckets = [b for b in buckets if b["rows"]]
            layout = AZIN_LAYOUT[(pno, side)]
            if len(data_buckets) != len(layout):
                raise SystemExit(f"Azin p{pno}{side}: {len(data_buckets)} printed blocks in PDF, {len(layout)} expected: "
                                 + " | ".join(f"{b['header']}({len(b['rows'])})" for b in data_buckets))
            for bucket, (cat_id, expected_n, keywords) in zip(data_buckets, layout):
                h = norm_key(bucket["header"])
                missing = [k for k in keywords if norm_key(k) not in h]
                if missing:
                    raise SystemExit(f"Azin p{pno}{side}: heading {bucket['header']!r} does not contain {missing}")
                rows_ = bucket["rows"]
                if len(rows_) != expected_n:
                    raise SystemExit(f"Azin p{pno}{side} {cat_id}: expected {expected_n} rows, got {len(rows_)}: {bucket['header']!r}")
                if cat_id not in categories:
                    meta = AZIN_CATS[cat_id]
                    categories[cat_id] = {
                        "id": cat_id, "title": meta["title"], "title_en": meta["title_en"],
                        "group": meta["group"], "description": meta["description"],
                        "unit": meta["unit"], "pack_unit": meta["pack_unit"],
                        "columns": [{"key": "unit_price", "label": "قیمت واحد (تومان)"}],
                        "variants": [],
                    }
                    order.append(cat_id)
                cat = categories[cat_id]
                for yc, sc in rows_:
                    toks = [t for _, t in sc]
                    code = [t for t in toks if re.fullmatch(r"\d{9}", t)]
                    if len(code) != 1:
                        raise SystemExit(f"Azin p{pno}{side} {cat_id} y={yc}: code tokens {code}")
                    code = code[0]
                    price_toks, qty_toks, size_toks, rownum = [], [], [], None
                    for c, t in sc:
                        if re.fullmatch(r"\d{9}", t):
                            continue  # product code (validated above)
                        if side == "R" and 305 <= c < 330 and re.fullmatch(r"\d+", t):
                            rownum = int(t)  # printed row number of the right-hand table
                            continue
                        if side == "L":
                            if c < 85:
                                continue
                            if c < 150:
                                price_toks.append(t)
                            elif c < 179:
                                qty_toks.append(t)
                            elif c < 218:
                                size_toks.append(t)
                            elif c < 275:
                                continue
                            else:
                                raise SystemExit(f"Azin p{pno}{side} {cat_id} y={yc}: unexpected token {t!r} at x={c}")
                        else:
                            if c < 330:
                                continue
                            if c < 380:
                                price_toks.append(t)
                            elif c < 412:
                                qty_toks.append(t)
                            elif c < 446:
                                size_toks.append(t)
                            elif c < 505:
                                continue
                            else:
                                raise SystemExit(f"Azin p{pno}{side} {cat_id} y={yc}: unexpected token {t!r} at x={c}")
                    if len(price_toks) != 1:
                        raise SystemExit(f"Azin p{pno}{side} {cat_id} y={yc}: price tokens {price_toks}")
                    price_raw = price_toks[0]
                    if price_raw == "بزودی":
                        rial, toman, price_note = None, None, "بزودی"
                    else:
                        rial = parse_rial(price_raw)
                        if rial is None:
                            raise SystemExit(f"Azin p{pno}{side} {cat_id} y={yc}: bad price {price_raw!r}")
                        toman, price_note = rial_to_toman(rial), None
                    qty_s = "".join(qty_toks).strip()
                    if qty_s in ("", "-", "_", "_ _", "–", "—"):
                        bag_count = None
                    else:
                        qd = clean_digits(qty_s).replace(" ", "")
                        if not re.fullmatch(r"\d+(\.\d+)?", qd):
                            raise SystemExit(f"Azin p{pno}{side} {cat_id} y={yc}: bad qty {qty_s!r}")
                        bag_count = int(qd) if qd.isdigit() else float(qd)
                    size, color = norm_azin_size(size_toks)
                    if not size:
                        raise SystemExit(f"Azin p{pno}{side} {cat_id} y={yc}: empty size (tokens {size_toks})")
                    if not re.fullmatch(r"\d{9}", code):
                        raise SystemExit(f"Azin p{pno}{side} {cat_id} y={yc}: bad code {code}")
                    variant = {
                        "id": f"{cat_id}-{code}",
                        "code": code,
                        "size": size,
                    }
                    if color:
                        variant["color"] = color
                    variant["bag_count"] = bag_count
                    variant["prices"] = {"unit_price": toman}
                    variant["listed_price_rial"] = rial
                    if rownum is not None:
                        variant["row_no"] = rownum
                    if price_note:
                        variant["price_note"] = price_note
                        variant["note"] = "بزودی — قیمت در لیست رسمی اعلام نشده است"
                    if cat_id in ("pipe-3layer", "pipe-single-layer") and bag_count is not None:
                        variant["note"] = f"بسته‌بندی: {bag_count} متر در بسته؛ قیمت به ازای هر متر"
                    cat["variants"].append(variant)
                    report.append((pno, side, cat_id, code, size, color, bag_count, rial, toman, price_note, rownum))

    # ------------------------------------------------------------------ checks
    # Present the catalog grouped by section (pipes, fittings, metal fittings, valves,
    # accessories); within each group the printed order is kept.
    group_order = [G_PIPES, G_FITTINGS, G_METAL, G_VALVES, G_ACC]
    order = [cid for g in group_order for cid in order if categories[cid]["group"] == g]
    n_var = sum(len(c["variants"]) for c in categories.values())
    n_null = sum(1 for r in report if r[8] is None)
    if n_var != len(report):
        raise SystemExit("internal count mismatch")
    # unique ids and codes
    ids = [v["id"] for c in categories.values() for v in c["variants"]]
    codes = [v["code"] for c in categories.values() for v in c["variants"]]
    if len(set(ids)) != len(ids):
        raise SystemExit("duplicate variant ids")
    if len(set(codes)) != len(codes):
        raise SystemExit("duplicate product codes")

    catalog = {
        "schema_version": 1,
        "brand_id": "azin",
        "version": "1405.09.21",
        "title": "لیست قیمت لوله و اتصالات پلی‌پروپیلن آذین لوله",
        "brand": "آذین لوله",
        "supplier": "گیتی کالا ایرانیان (شبکه فروش گروه صنایع گیتی‌پسند)",
        "list_no": None,
        "source_date": "1405/09/21",
        "source_date_gregorian": "2026-12-12",
        "verification_status": "verified_official_list",
        "currency": "IRT",
        "currency_label": "تومان",
        "source_currency": "IRR",
        "source_currency_label": "ریال",
        "vat_included_percent": 10,
        "price_basis": (
            "قیمت‌های سند اصلی به ریال و شامل ۱۰٪ مالیات بر ارزش افزوده است "
            "(«قیمت‌های فوق با احتساب ۱۰٪ مالیات بر ارزش افزوده می‌باشد»). "
            "برای هماهنگی با قرارداد API که همه مبالغ را به تومان نگه می‌دارد، هر قیمت دقیقاً بر ۱۰ تقسیم شده "
            "و بدون گردکردن به تومان ثبت شده است؛ مبلغ خام ریالی در listed_price_rial هر ردیف حفظ شده است. "
            "قیمت لوله‌ها به ازای هر متر (ستون متراژ در بسته) و قیمت اتصالات، شیرها و ملزومات به ازای هر عدد است. "
            "ستون bag_count برای لوله‌ها متراژ هر بسته و برای سایر اقلام تعداد در کارتن است (pack_unit)."
        ),
        "notes": [
            "لیست رسمی «لوله و اتصالات پلی‌پروپیلن آذین لوله» از تاریخ ۱۴۰۵/۰۹/۲۱ تا اطلاع ثانوی؛ سند شماره لیست ندارد.",
            "قیمت‌های فوق با احتساب ۱۰٪ مالیات بر ارزش افزوده است.",
            "سند با سربرگ آذین لوله و گیتکالا (شبکه فروش گروه صنایع گیتی‌پسند) منتشر شده و روی پایگاه نمایندگی pipe-tehran.ir نیز منتشر شده است.",
            "در سند اصلی چند ردیف با رنگ زرد/سبز و نشان «جدید» مشخص شده‌اند؛ این نشانه‌ها در داده‌ها منتقل نشده‌اند و قیمت‌ها عیناً از سند آمده‌اند.",
            "دو ردیف «شیر فلکه کامل» سایز ۵۰ و ۶۳ به‌جای قیمت «بزودی» دارند و قیمت آن‌ها null ثبت شده است.",
            "قیمت‌ها مربوط به تاریخ ۱۴۰۵/۰۹/۲۱ است؛ پیش از صدور پیش‌فاکتور نهایی به‌روزبودن لیست را بررسی کنید.",
        ],
        "source": {
            "site": "https://pipe-tehran.ir/",
            "page_url": "https://pipe-tehran.ir/",
            "pdf_url": src["url"],
            "pdf_url_pretty": src["url_pretty"],
            "file_name": src["file"],
            "sha256": src["sha256"],
            "pages": src["pages"],
            "media_id": src["media_id"],
            "wp_uploaded": src["wp_uploaded"],
            "pdf_created": src["pdf_created"],
            "publisher": src["publisher"],
            "official_brand_site": "https://fa.sgpco.com/brand/azin-fa/",
            "official_sales_portal": "https://www.gitikala.com/#/files/price",
            "extracted_at": now_iso(),
            "extraction_method": (
                "PyMuPDF text spans mapped by table column bands (price / carton count / size / code); "
                "rows grouped into the printed category blocks; sizes normalised; cross-checked against rendered pages"
            ),
        },
        "categories": [categories[cid] for cid in order],
    }

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=2)
        f.write("\n")

    print(f"Azin: {len(catalog['categories'])} categories, {n_var} variants ({n_null} without price) -> {args.out}")
    rc = {}
    for c in catalog["categories"]:
        rc[len(c["variants"])] = rc.get(len(c["variants"]), 0) + 1
    print("variants-per-category histogram:", dict(sorted(rc.items())))
    if args.report:
        for r in report:
            print(r)


if __name__ == "__main__":
    main()
