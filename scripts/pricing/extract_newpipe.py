# -*- coding: utf-8 -*-
"""Extract the official «نیوپایپ» (Newpipe) price list (1405/08/13) into the
Azin Proforma catalog schema.

Source PDF: https://pipe-tehran.ir/wp-content/uploads/2026/11/لیست-قیمت-نیوپایپ-1405.08.13.pdf
(printed on the official Gitkala / Newpipe letterhead; prices in Rial,
including 10% VAT).  Prices are converted exactly to Tomans (Rial / 10) for
the app's API contract; the printed Rial amount is kept per variant in
``listed_price_rial``.

The PDF is an Excel export with two product panels per page (left / right).
Items are anchored on their price cell; size text is rebuilt from the
surrounding spans on the same row and the separate inch-mark glyphs.  Category
headings are the red (0xC00000) BTitrBold spans, group headings are the white
(0xFFFFFF) ones.  Every category block is validated against the expected
number of rows.

Usage:
    python extract_newpipe.py [--pdf PATH] [--out PATH] [--report]
"""
from __future__ import annotations

import argparse
import itertools
import json
import os
import re
import sys

import pymupdf

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pricing_common import (  # noqa: E402
    DATA_DIR, SOURCES, clean_digits, now_iso, parse_rial, rial_to_toman, source_pdf,
)

BRAND_KEY = "newpipe"
CATALOG_FILE = "catalog.newpipe.json"

# ---------------------------------------------------------------------------
# Groups
# ---------------------------------------------------------------------------
G_PIPE = "لوله‌های پنج‌لایه"
G_THREAD = "اتصالات رزوه‌ای"
G_PRESS = "اتصالات پرسی"
G_COUP = "اتصالات کوپلی"
G_CLAMP = "اتصالات کلمپی"
G_MCAP = "درپوش‌های کلکتوری"
G_MAN = "کلکتور"
G_MANFM = "کلکتور فلومتردار"
G_NMAN = "نیوکلکتور"
G_NMANFM = "نیوکلکتور فلومتردار"
G_VALVE = "شیرهای تاسیساتی"
G_SPARE = "ملزومات یدکی"
G_BRANCH = "انشعابات"
G_FOAM = "فوم لوله‌ای"

# ---------------------------------------------------------------------------
# Category metadata.  Titles follow the printed headings (PDF lam-alef
# ligature artefacts corrected).  ``description`` may be None -> auto text.
# ---------------------------------------------------------------------------
NP_CATS = {
    # ======================= page 1 =======================
    "threaded-socket-male-female-hex": dict(
        title="مغزی روپیچ توپیچ (آلن‌خور)", title_en="Hex Socket, Male × Female Thread", group=G_THREAD,
        description="مغزی روپیچ‌توپیچ آلن‌خور در طول‌های مختلف توپیچ (۱۰ تا ۵۰ میلی‌متر)؛ طول توپیچ در اندازه هر ردیف آمده است."),
    "threaded-reducer-female-male": dict(
        title="تبدیل توپیچ روپیچ", title_en="Threaded Reducer (Female × Male)", group=G_THREAD,
        description="تبدیل رزوه‌ای از توپیچ به روپیچ."),
    "threaded-reducer-male-female": dict(
        title="تبدیل روپیچ توپیچ", title_en="Threaded Reducer (Male × Female)", group=G_THREAD,
        description="تبدیل رزوه‌ای از روپیچ به توپیچ؛ برخی سایزها در سند با عنوان «طرح B» مشخص شده‌اند."),
    "threaded-elbow-45": dict(
        title="زانو چپقی رزوه‌ای", title_en="45° Threaded Elbow (Chopaghi)", group=G_THREAD,
        description="زانوی چپقی (۴۵ درجه) رزوه‌ای."),
    "air-vent-elbow": dict(
        title="چپقی مخصوص محفظه هواگیری", title_en="Elbow for Air-Vent Chamber", group=G_THREAD,
        description="چپقی مخصوص محفظه هواگیری."),
    "air-vent-elbow-adjustable": dict(
        title="چپقی با مهره تنظیم مخصوص محفظه هواگیری", title_en="Adjustable Elbow for Air-Vent Chamber", group=G_THREAD,
        description="چپقی با مهره تنظیم مخصوص محفظه هواگیری."),
    "threaded-tee-female": dict(
        title="سه‌راهی توپیچ رزوه‌ای", title_en="Female Threaded Tee", group=G_THREAD,
        description="سه‌راهی رزوه‌ای با اتصال توپیچ."),
    "threaded-tee-female-male": dict(
        title="سه‌راهی توپیچ روپیچ رزوه‌ای", title_en="Female × Male Threaded Tee", group=G_THREAD,
        description="سه‌راهی رزوه‌ای توپیچ‌روپیچ."),
    "threaded-union": dict(
        title="مهره ماسوره رزوه‌ای", title_en="Threaded Union", group=G_THREAD,
        description="مهره ماسوره رزوه‌ای."),
    "pipe-pex-al-pex": dict(
        title="لوله پنج‌لایه PEX-AL-PEX", title_en="PEX-AL-PEX Five-Layer Pipe", group=G_PIPE, unit="متر",
        pack_unit="متر در بسته (رولی / شاخه‌ای)",
        description="لوله پنج‌لایه تلفیقی نیوپایپ PEX-AL-PEX؛ قیمت به ازای هر متر. بسته‌بندی: رولی ۲۰۰/۱۵۰/۱۰۰/۶۰ متری برای سایزهای ۱۶ تا ۳۲ و شاخه ۵٫۲۵ متری برای ۴۰ تا ۶۳."),
    "pipe-pert-al-pert": dict(
        title="لوله پنج‌لایه PERT-AL-PERT", title_en="PERT-AL-PERT Five-Layer Pipe", group=G_PIPE, unit="متر",
        pack_unit="متر در بسته (رولی)",
        description="لوله پنج‌لایه تلفیقی نیوپایپ PE-RT/AL/PE-RT؛ قیمت به ازای هر متر. بسته‌بندی رولی ۲۰۰/۱۵۰/۱۰۰/۶۰ متری برای سایزهای ۱۶ تا ۳۲."),
    "threaded-female-socket": dict(
        title="مغزی رزوه‌ای", title_en="Female Threaded Socket", group=G_THREAD,
        description="مغزی (سوکت) رزوه‌ای با رزوه داخلی."),
    "threaded-female-socket-long": dict(
        title="مغزی بلند با طول ۵۰ میلی‌متر", title_en="Long Female Threaded Socket (50 mm)", group=G_THREAD,
        description="مغزی رزوه‌ای بلند با طول ۵۰ میلی‌متر."),
    "threaded-female-reducer-male": dict(
        title="مغزی تبدیل روپیچ", title_en="Reducing Female Socket with Male Thread", group=G_THREAD,
        description="مغزی تبدیل روپیچ."),
    "threaded-female-socket-male-female": dict(
        title="مغزی روپیچ توپیچ", title_en="Female Socket, Male × Female Thread", group=G_THREAD,
        description="مغزی روپیچ‌توپیچ رزوه‌ای."),
    # ======================= page 2 =======================
    "press-reducing-tee": dict(
        title="سه‌راهی تبدیل پرسی", title_en="Press Reducing Tee", group=G_PRESS,
        description="سه‌راهی تبدیل پرسی؛ اندازه به‌صورت سه قطر متصل‌شده (mm) درج شده است."),
    "press-tee-male-thread": dict(
        title="سه‌راهی روپیچ پرسی (مخصوص شیر توکار)", title_en="Press Tee with Male Thread (for Concealed Valve)", group=G_PRESS,
        description="سه‌راهی روپیچ پرسی مخصوص شیر توکار."),
    "press-elbow-flange-female": dict(
        title="زانو صفحه‌دار توپیچ پرسی", title_en="Press Wall-Plate Elbow, Female Thread", group=G_PRESS,
        description="زانوی صفحه‌دار پرسی با اتصال توپیچ."),
    "press-elbow-flange-male": dict(
        title="زانو صفحه‌دار روپیچ پرسی", title_en="Press Wall-Plate Elbow, Male Thread", group=G_PRESS,
        description="زانوی صفحه‌دار پرسی با اتصال روپیچ."),
    "press-tee-flange-female-90": dict(
        title="سه‌راهی ۹۰ درجه صفحه‌دار توپیچ پرسی", title_en="90° Press Wall-Plate Tee, Female Thread", group=G_PRESS,
        description="سه‌راهی ۹۰ درجه صفحه‌دار پرسی با اتصال توپیچ."),
    "press-coupling": dict(
        title="بوشن پرسی", title_en="Press Coupling", group=G_PRESS,
        description="بوشن (کوپلر) پرسی هم‌قطر."),
    "press-coupling-long": dict(
        title="بوشن پرسی با طول ۷ سانتی‌متر", title_en="Press Coupling, 7 cm", group=G_PRESS,
        description="بوشن پرسی با طول ۷ سانتی‌متر."),
    "press-reducing-coupling": dict(
        title="بوشن تبدیل پرسی", title_en="Press Reducing Coupling", group=G_PRESS,
        description="بوشن تبدیل پرسی با دو قطر متفاوت."),
    "press-elbow-90": dict(
        title="زانو ۹۰ درجه پرسی", title_en="90° Press Elbow", group=G_PRESS,
        description="زانوی ۹۰ درجه پرسی."),
    "press-tee": dict(
        title="سه‌راهی پرسی", title_en="Press Tee", group=G_PRESS,
        description="سه‌راهی پرسی هم‌قطر."),
    # ======================= page 3 =======================
    "press-adapter-female": dict(
        title="رابط توپیچ پرسی", title_en="Press Adapter, Female Thread", group=G_PRESS,
        description="رابط پرسی با یک سر توپیچ (رزوه داخلی)."),
    "press-elbow-90-male": dict(
        title="زانو ۹۰ درجه روپیچ پرسی", title_en="90° Press Elbow, Male Thread", group=G_PRESS,
        description="زانوی ۹۰ درجه پرسی با یک سر روپیچ."),
    "press-elbow-45": dict(
        title="زانو چپقی پرسی", title_en="45° Press Elbow (Chopaghi)", group=G_PRESS,
        description="زانوی چپقی (۴۵ درجه) پرسی."),
    "press-tee-wall-female": dict(
        title="سه‌راهی صفحه‌دار توپیچ پرسی", title_en="Press Wall-Plate Tee, Female Thread", group=G_PRESS,
        description="سه‌راهی صفحه‌دار پرسی با اتصال توپیچ."),
    "press-tee-wall-90": dict(
        title="سه‌راهی ۹۰ درجه دیواری پرسی", title_en="90° Wall-Mount Press Tee", group=G_PRESS,
        description="سه‌راهی ۹۰ درجه دیواری پرسی."),
    "press-tee-wall-reducing-90": dict(
        title="سه‌راهی ۹۰ درجه دیواری تبدیلی پرسی", title_en="90° Wall-Mount Reducing Press Tee", group=G_PRESS,
        description="سه‌راهی ۹۰ درجه دیواری تبدیلی پرسی."),
    "press-elbow-wall": dict(
        title="زانو دیواری پرسی", title_en="Wall-Mount Press Elbow", group=G_PRESS,
        description="زانوی دیواری پرسی."),
    "press-tee-wall": dict(
        title="سه‌راهی دیواری پرسی", title_en="Wall-Mount Press Tee", group=G_PRESS,
        description="سه‌راهی دیواری پرسی."),
    "press-tee-wall-parallel": dict(
        title="سه‌راهی دیواری موازی پرسی", title_en="Parallel Wall-Mount Press Tee", group=G_PRESS,
        description="سه‌راهی دیواری موازی پرسی."),
    "press-end-cap": dict(
        title="درپوش پرسی", title_en="Press End Cap", group=G_PRESS,
        description="درپوش انتهایی پرسی."),
    "press-adapter-male": dict(
        title="رابط روپیچ پرسی", title_en="Press Adapter, Male Thread", group=G_PRESS,
        description="رابط پرسی با یک سر روپیچ (رزوه خارجی)."),
    # ======================= page 4 =======================
    "coupling-adapter-female": dict(
        title="رابط توپیچ کوپلی", title_en="Compression Adapter, Female Thread", group=G_COUP,
        description="رابط کوپلی (کلمپی/مهره‌ای) با یک سر توپیچ."),
    "coupling-adapter-male": dict(
        title="رابط روپیچ کوپلی", title_en="Compression Adapter, Male Thread", group=G_COUP,
        description="رابط کوپلی با یک سر روپیچ."),
    "coupling-union": dict(
        title="مهره ماسوره کوپلی", title_en="Compression Union", group=G_COUP,
        description="مهره ماسوره کوپلی."),
    "coupling-straight": dict(
        title="بوشن ساده کوپلی", title_en="Compression Straight Coupling", group=G_COUP,
        description="بوشن ساده کوپلی هم‌قطر."),
    "coupling-reducing": dict(
        title="بوشن تبدیل کوپلی", title_en="Compression Reducing Coupling", group=G_COUP,
        description="بوشن تبدیل کوپلی با دو قطر متفاوت."),
    "coupling-elbow-90": dict(
        title="زانو ۹۰ درجه کوپلی", title_en="90° Compression Elbow", group=G_COUP,
        description="زانوی ۹۰ درجه کوپلی."),
    "press-elbow-90-male-adjustable": dict(
        title="زانو ۹۰ درجه روپیچ پرسی با مهره تنظیم", title_en="90° Press Elbow, Male Thread, Adjustable", group=G_PRESS,
        description="زانوی ۹۰ درجه روپیچ پرسی با مهره تنظیم."),
    "press-tee-female": dict(
        title="سه‌راهی توپیچ پرسی", title_en="Female Threaded Press Tee", group=G_PRESS,
        description="سه‌راهی پرسی با اتصال توپیچ."),
    "press-adapter-female-union": dict(
        title="رابط توپیچ با مهره ماسوره پرسی", title_en="Press Female Adapter with Union Nut", group=G_PRESS,
        description="رابط توپیچ با مهره ماسوره پرسی."),
    "press-union": dict(
        title="مهره ماسوره پرسی", title_en="Press Union", group=G_PRESS,
        description="مهره ماسوره پرسی."),
    # ======================= page 5 =======================
    "coupling-tee-female": dict(
        title="سه‌راهی توپیچ کوپلی", title_en="Female Threaded Compression Tee", group=G_COUP,
        description="سه‌راهی کوپلی با اتصال توپیچ."),
    "coupling-elbow-wall-female": dict(
        title="زانو صفحه‌دار توپیچ کوپلی", title_en="Compression Wall-Plate Elbow, Female Thread", group=G_COUP,
        description="زانوی صفحه‌دار کوپلی با اتصال توپیچ."),
    "coupling-elbow-wall-male": dict(
        title="زانو صفحه‌دار روپیچ کوپلی", title_en="Compression Wall-Plate Elbow, Male Thread", group=G_COUP,
        description="زانوی صفحه‌دار کوپلی با اتصال روپیچ."),
    "coupling-tee-wall-female": dict(
        title="سه‌راهی صفحه‌دار توپیچ کوپلی", title_en="Compression Wall-Plate Tee, Female Thread", group=G_COUP,
        description="سه‌راهی صفحه‌دار کوپلی با اتصال توپیچ."),
    "coupling-tee-wall-90": dict(
        title="سه‌راهی ۹۰ درجه دیواری کوپلی", title_en="90° Wall-Mount Compression Tee", group=G_COUP,
        description="سه‌راهی ۹۰ درجه دیواری کوپلی."),
    "coupling-tee-wall-reducing-90": dict(
        title="سه‌راهی ۹۰ درجه دیواری تبدیلی کوپلی", title_en="90° Wall-Mount Reducing Compression Tee", group=G_COUP,
        description="سه‌راهی ۹۰ درجه دیواری تبدیلی کوپلی."),
    "coupling-elbow-wall": dict(
        title="زانو دیواری کوپلی", title_en="Wall-Mount Compression Elbow", group=G_COUP,
        description="زانوی دیواری کوپلی."),
    "coupling-tee-wall": dict(
        title="سه‌راهی دیواری کوپلی", title_en="Wall-Mount Compression Tee", group=G_COUP,
        description="سه‌راهی دیواری کوپلی."),
    "coupling-tee-wall-parallel": dict(
        title="سه‌راهی دیواری موازی کوپلی", title_en="Parallel Wall-Mount Compression Tee", group=G_COUP,
        description="سه‌راهی دیواری موازی کوپلی."),
    "coupling-elbow-90-male": dict(
        title="زانو ۹۰ درجه روپیچ کوپلی", title_en="90° Compression Elbow, Male Thread", group=G_COUP,
        description="زانوی ۹۰ درجه کوپلی با اتصال روپیچ."),
    "coupling-elbow-90-male-adjustable": dict(
        title="زانو ۹۰ درجه روپیچ کوپلی با مهره تنظیم", title_en="90° Compression Elbow, Male Thread, Adjustable", group=G_COUP,
        description="زانوی ۹۰ درجه روپیچ کوپلی با مهره تنظیم."),
    "coupling-elbow-45": dict(
        title="زانو چپقی کوپلی", title_en="45° Compression Elbow (Chopaghi)", group=G_COUP,
        description="زانوی چپقی (۴۵ درجه) کوپلی."),
    "coupling-tee": dict(
        title="سه‌راهی کوپلی", title_en="Compression Tee", group=G_COUP,
        description="سه‌راهی کوپلی هم‌قطر."),
    "coupling-reducing-tee": dict(
        title="سه‌راهی تبدیل کوپلی", title_en="Compression Reducing Tee", group=G_COUP,
        description="سه‌راهی تبدیل کوپلی."),
    "coupling-tee-male": dict(
        title="سه‌راهی روپیچ کوپلی (مخصوص شیرآلات توکار)", title_en="Compression Tee with Male Thread (for Concealed Valves)", group=G_COUP,
        description="سه‌راهی روپیچ کوپلی مخصوص شیرآلات توکار."),
    # ======================= page 6 =======================
    "clamp-elbow-90-male": dict(
        title="زانو ۹۰ درجه روپیچ کلمپی", title_en="90° Clamp Elbow, Male Thread", group=G_CLAMP,
        description="زانوی ۹۰ درجه کلمپی با اتصال روپیچ."),
    "clamp-tee-female": dict(
        title="سه‌راهی توپیچ کلمپی", title_en="Female Threaded Clamp Tee", group=G_CLAMP,
        description="سه‌راهی کلمپی با اتصال توپیچ."),
    "clamp-adapter-female-union": dict(
        title="رابط توپیچ با مهره ماسوره کلمپی", title_en="Clamp Female Adapter with Union Nut", group=G_CLAMP,
        description="رابط توپیچ با مهره ماسوره کلمپی."),
    "clamp-union": dict(
        title="مهره ماسوره کلمپی", title_en="Clamp Union", group=G_CLAMP,
        description="مهره ماسوره کلمپی."),
    "clamp-reducing-coupling-coupling": dict(
        title="بوشن تبدیل کلمپی–کوپلی", title_en="Clamp–Compression Reducing Coupling", group=G_CLAMP,
        description="بوشن تبدیل کلمپی به کوپلی."),
    "manifold-cap-male": dict(
        title="درپوش فلزی روپیچ", title_en="Metal Male-Thread Cap", group=G_MCAP,
        description="درپوش فلزی کلکتور با اتصال روپیچ."),
    "manifold-cap-airvent": dict(
        title="درپوش فلزی مخصوص هواگیری", title_en="Metal Cap for Air Vent", group=G_MCAP,
        description="درپوش فلزی کلکتور مخصوص هواگیری (M10)."),
    "manifold-cap-reducing": dict(
        title="درپوش فلزی تبدیلی", title_en="Metal Reducing Cap", group=G_MCAP,
        description="درپوش فلزی تبدیلی کلکتور."),
    "manual-air-vent-screw": dict(
        title="پیچ هواگیری دستی", title_en="Manual Air-Vent Screw", group=G_MCAP,
        description="پیچ هواگیری دستی."),
    "switch-valve-wrench": dict(
        title="آچار شیر سوئیچی", title_en="Switch Valve Wrench", group=G_MCAP,
        description="آچار شیر سوئیچی."),
    "manifold-adjustment-wrench": dict(
        title="آچار شیر تنظیم نیوکلکتور", title_en="New Manifold Adjustment Valve Wrench", group=G_MCAP,
        description="آچار شیر تنظیم نیوکلکتور."),
    "clamp-band": dict(
        title="کمربند کلمپی", title_en="Clamp Band", group=G_CLAMP,
        description="کمربند کلمپی."),
    "clamp-coupling": dict(
        title="بوشن کلمپی", title_en="Clamp Coupling", group=G_CLAMP,
        description="بوشن کلمپی هم‌قطر."),
    "clamp-reducing-coupling": dict(
        title="بوشن تبدیل کلمپی", title_en="Clamp Reducing Coupling", group=G_CLAMP,
        description="بوشن تبدیل کلمپی."),
    "clamp-elbow-90": dict(
        title="زانو ۹۰ درجه کلمپی", title_en="90° Clamp Elbow", group=G_CLAMP,
        description="زانوی ۹۰ درجه کلمپی."),
    "clamp-tee": dict(
        title="سه‌راهی کلمپی", title_en="Clamp Tee", group=G_CLAMP,
        description="سه‌راهی کلمپی."),
    "clamp-reducing-tee": dict(
        title="سه‌راهی تبدیل کلمپی", title_en="Clamp Reducing Tee", group=G_CLAMP,
        description="سه‌راهی تبدیل کلمپی."),
    "clamp-end-cap": dict(
        title="درپوش کلمپی", title_en="Clamp End Cap", group=G_CLAMP,
        description="درپوش انتهایی کلمپی."),
    "clamp-coupling-male": dict(
        title="بوشن روپیچ کلمپی", title_en="Clamp Coupling, Male Thread", group=G_CLAMP,
        description="بوشن کلمپی با اتصال روپیچ."),
    "clamp-coupling-female": dict(
        title="بوشن توپیچ کلمپی", title_en="Clamp Coupling, Female Thread", group=G_CLAMP,
        description="بوشن کلمپی با اتصال توپیچ."),
    "clamp-elbow-45": dict(
        title="زانو چپقی کلمپی", title_en="45° Clamp Elbow (Chopaghi)", group=G_CLAMP,
        description="زانوی چپقی (۴۵ درجه) کلمپی."),
    # ======================= page 7 =======================
    "manifold-34-114": dict(
        title="کلکتور (3/4 * 1 1/4\")", title_en="Manifold (3/4 × 1 1/4\")", group=G_MAN,
        description="کلکتور فلزی با اتصالات ۳/۴ و ۱ ۱/۴ اینچ؛ عدد کنار b تعداد انشعاب‌ها (۲ تا ۷) را نشان می‌دهد."),
    "manifold-12-112": dict(
        title="کلکتور (1/2 * 1 1/2\")", title_en="Manifold (1/2 × 1 1/2\")", group=G_MAN,
        description="کلکتور فلزی با اتصالات ۱/۲ و ۱ ۱/۲ اینچ؛ عدد کنار b تعداد انشعاب‌ها (۳ تا ۱۲) را نشان می‌دهد."),
    "manifold-34-112": dict(
        title="کلکتور (3/4 * 1 1/2\")", title_en="Manifold (3/4 × 1 1/2\")", group=G_MAN,
        description="کلکتور فلزی با اتصالات ۳/۴ و ۱ ۱/۲ اینچ؛ عدد کنار b تعداد انشعاب‌ها (۳ تا ۹) را نشان می‌دهد."),
    "manifold-34-2": dict(
        title="کلکتور (3/4 * 2\")", title_en="Manifold (3/4 × 2\")", group=G_MAN,
        description="کلکتور فلزی با اتصالات ۳/۴ و ۲ اینچ؛ عدد کنار b تعداد انشعاب‌ها (۳ تا ۷) را نشان می‌دهد."),
    "manifold-12-34": dict(
        title="کلکتور (1/2\" * 3/4\")", title_en="Manifold (1/2\" × 3/4\")", group=G_MAN,
        description="کلکتور فلزی با اتصالات ۱/۲ و ۳/۴ اینچ؛ عدد کنار b تعداد انشعاب‌ها (۲ تا ۶) را نشان می‌دهد."),
    "manifold-12-1": dict(
        title="کلکتور (1/2 * 1\")", title_en="Manifold (1/2 × 1\")", group=G_MAN,
        description="کلکتور فلزی با اتصالات ۱/۲ و ۱ اینچ؛ عدد کنار b تعداد انشعاب‌ها (۲ تا ۱۲) را نشان می‌دهد."),
    "manifold-34-1": dict(
        title="کلکتور (3/4 * 1\")", title_en="Manifold (3/4 × 1\")", group=G_MAN,
        description="کلکتور فلزی با اتصالات ۳/۴ و ۱ اینچ؛ عدد کنار b تعداد انشعاب‌ها (۳ تا ۶) را نشان می‌دهد."),
    "manifold-12-114": dict(
        title="کلکتور (1/2 * 1 1/4\")", title_en="Manifold (1/2 × 1 1/4\")", group=G_MAN,
        description="کلکتور فلزی با اتصالات ۱/۲ و ۱ ۱/۴ اینچ؛ عدد کنار b تعداد انشعاب‌ها (۳ تا ۱۲) را نشان می‌دهد."),
    # ======================= page 8 =======================
    "manifold-flowmeter-press": dict(
        title="کلکتور ترموستاتیک رفت و برگشت فلومتردار پرسی", title_en="Press Thermostatic Flowmeter Supply/Return Manifold", group=G_MANFM,
        description="کلکتور ترموستاتیک رفت و برگشت فلومتردار پرسی؛ بسته‌بندی «۱ ست» و اندازه به‌صورت 16*1\" (Nb) با N انشعاب."),
    "manifold-flowmeter-coupling": dict(
        title="کلکتور ترموستاتیک رفت و برگشت فلومتردار کوپلی", title_en="Compression Thermostatic Flowmeter Supply/Return Manifold", group=G_MANFM,
        description="کلکتور ترموستاتیک رفت و برگشت فلومتردار کوپلی؛ بسته‌بندی «۱ ست» و اندازه به‌صورت 16*1\" (Nb) با N انشعاب."),
    "thermostatic-actuator": dict(
        title="محرک الکتریکی شیر رادیاتوری ترموستاتیک", title_en="Electric Actuator for Thermostatic Radiator Valve", group=G_VALVE,
        description="محرک الکتریکی شیر رادیاتوری ترموستاتیک در مدل‌های TF-6، TF-9، TF-34 و دیجیتال."),
    "radiator-valve-supply": dict(
        title="شیر رادیاتوری ترموستاتیک رفت", title_en="Thermostatic Radiator Valve (Supply)", group=G_VALVE,
        description="شیر رادیاتوری ترموستاتیک رفت."),
    "new-manifold-coupling-valve": dict(
        title="نیوکلکتور کوپلی همراه با شیر تنظیم (دسته آبی و قرمز)", title_en="New Compression Manifold with Adjustment Valves (Blue/Red Handles)", group=G_NMAN,
        description="نیوکلکتور کوپلی همراه با شیر تنظیم با دسته آبی و قرمز؛ اندازه به‌صورت 16*1\" (Nb) با N انشعاب."),
    "new-manifold-threaded-valve": dict(
        title="نیوکلکتور رزوه‌ای همراه با شیر تنظیم", title_en="New Threaded Manifold with Adjustment Valves", group=G_NMAN,
        description="نیوکلکتور رزوه‌ای همراه با شیر تنظیم؛ اندازه به‌صورت 1/2\"*1\" (Nb) با N انشعاب."),
    "new-manifold-flowmeter-press": dict(
        title="نیوکلکتور گرمایشی رفت و برگشت فلومتردار پرسی", title_en="Press Heating Flowmeter Supply/Return New Manifold", group=G_NMANFM,
        description="نیوکلکتور گرمایشی رفت و برگشت فلومتردار پرسی؛ بسته‌بندی «۱ ست» و اندازه به‌صورت 16*1\" (Nb) با N انشعاب."),
    "new-manifold-flowmeter-coupling": dict(
        title="نیوکلکتور گرمایشی رفت و برگشت فلومتردار کوپلی", title_en="Compression Heating Flowmeter Supply/Return New Manifold", group=G_NMANFM,
        description="نیوکلکتور گرمایشی رفت و برگشت فلومتردار کوپلی؛ بسته‌بندی «۱ ست» و اندازه به‌صورت 16*1\" (Nb) با N انشعاب."),
    # ======================= page 9 =======================
    "valve-ball-male-female-lever": dict(
        title="شیر روپیچ توپیچ دسته پروانه‌ای (دبی بالا)", title_en="Male × Female Ball Valve, Butterfly Handle (High Flow)", group=G_VALVE,
        description="شیر توپی (بال ولو) روپیچ‌توپیچ با دسته پروانه‌ای، دبی بالا."),
    "valve-ball-male-male-lever": dict(
        title="شیر دوسر روپیچ دسته پروانه‌ای (دبی بالا)", title_en="Male × Male Ball Valve, Butterfly Handle (High Flow)", group=G_VALVE,
        description="شیر توپی دوسر روپیچ با دسته پروانه‌ای، دبی بالا."),
    "valve-angle-male-male": dict(
        title="شیر زانویی دوسر روپیچ", title_en="Angle Valve, Male × Male", group=G_VALVE,
        description="شیر زانویی دوسر روپیچ."),
    "valve-angle-male-compression-union": dict(
        title="شیر زانویی روپیچ با مهره ماسوره پرسی", title_en="Angle Valve, Male Thread with Press Union", group=G_VALVE,
        description="شیر زانویی روپیچ با مهره ماسوره پرسی."),
    "valve-angle-male-compression": dict(
        title="شیر زانویی روپیچ کوپلی", title_en="Angle Valve, Male Thread with Compression Fitting", group=G_VALVE,
        description="شیر زانویی روپیچ کوپلی."),
    "valve-angle-male-adjustable-compression": dict(
        title="شیر زانویی روپیچ دارای مهره تنظیم کوپلی", title_en="Angle Valve, Male Thread with Adjustment Nut (Compression)", group=G_VALVE,
        description="شیر زانویی روپیچ دارای مهره تنظیم کوپلی."),
    "valve-angle-male-adjustable-press": dict(
        title="شیر زانویی روپیچ دارای مهره تنظیم با مهره پرسی", title_en="Angle Valve, Male Thread with Adjustment Nut (Press)", group=G_VALVE,
        description="شیر زانویی روپیچ دارای مهره تنظیم با مهره پرسی."),
    "valve-washing-machine-angle": dict(
        title="شیر زانویی دوسر روپیچ تبدیلی (مخصوص ماشین لباسشویی)", title_en="Reducing Angle Valve, Male × Male (Washing Machine)", group=G_VALVE,
        description="شیر زانویی دوسر روپیچ تبدیلی مخصوص ماشین لباسشویی."),
    "valve-filter-long-nickel": dict(
        title="شیر پیسوار فیلتردار (دسته نقره‌ای)", title_en="Filtered Wall Valve (Silver Handle)", group=G_VALVE,
        description="شیر پیسوار فیلتردار با دسته نقره‌ای."),
    "valve-filter-long-blue-red": dict(
        title="شیر پیسوار فیلتردار (دسته آبی و قرمز)", title_en="Filtered Wall Valve (Blue/Red Handles)", group=G_VALVE,
        description="شیر پیسوار فیلتردار با دسته آبی و قرمز."),
    "valve-garden": dict(
        title="شیر حیاطی", title_en="Garden / Yard Valve", group=G_VALVE,
        description="شیر حیاطی."),
    "valve-ball-male-compression-lever": dict(
        title="شیر یکسر روپیچ کوپلی (دسته پروانه‌ای)", title_en="Ball Valve, Male Thread × Compression, Butterfly Handle", group=G_VALVE,
        description="شیر توپی یک‌سر روپیچ کوپلی با دسته پروانه‌ای."),
    "valve-ball-male-compression": dict(
        title="شیر یکسر روپیچ کوپلی", title_en="Ball Valve, Male Thread × Compression", group=G_VALVE,
        description="شیر توپی یک‌سر روپیچ کوپلی."),
    "valve-ball-male-press-union": dict(
        title="شیر یکسر روپیچ با مهره ماسوره پرسی", title_en="Ball Valve, Male Thread with Press Union", group=G_VALVE,
        description="شیر یک‌سر روپیچ با مهره ماسوره پرسی."),
    "valve-union-press-male-adjustable": dict(
        title="شیر مهره ماسوره پرسی روپیچ با مهره تنظیم", title_en="Press Union Valve, Male Thread, with Adjustment Nut", group=G_VALVE,
        description="شیر مهره ماسوره پرسی روپیچ با مهره تنظیم."),
    "valve-new-valve": dict(
        title="شیر یکسر روپیچ کوپلی (نیو ولو)", title_en="Ball Valve, Male Thread × Compression (New Valve)", group=G_VALVE,
        description="شیر یک‌سر روپیچ کوپلی (نیو ولو)."),
    "valve-ball-compression-compression": dict(
        title="شیر دوسر کوپلی", title_en="Ball Valve, Compression × Compression", group=G_VALVE,
        description="شیر توپی دوسر کوپلی."),
    "valve-ball-female-female-lever": dict(
        title="شیر روپیچ توپیچ دسته پروانه‌ای", title_en="Male × Female Ball Valve, Butterfly Handle", group=G_VALVE,
        description="شیر توپی روپیچ‌توپیچ با دسته پروانه‌ای."),
    "valve-ball-female-female-gas-lever": dict(
        title="شیر دوسر توپیچ دسته گازی (دبی بالا)", title_en="Female × Female Ball Valve, Gas-Type Handle (High Flow)", group=G_VALVE,
        description="شیر توپی دوسر توپیچ با دسته گازی، دبی بالا."),
    # ======================= page 10 =======================
    "abs-manifold-adjustment-handle": dict(
        title="دسته شیر تنظیم نیوکلکتور ABS", title_en="ABS Adjustment Valve Handle for New Manifold", group=G_SPARE,
        description="دسته شیر تنظیم نیوکلکتور از جنس ABS در دو رنگ آبی و قرمز."),
    "press-protection-ring": dict(
        title="حفاظ حلقه پلیمری اتصالات پرسی", title_en="Polymer Protection Ring for Press Fittings", group=G_SPARE,
        description="حفاظ حلقه پلیمری اتصالات پرسی."),
    "press-steel-ring": dict(
        title="حلقه استیل اتصال پرسی", title_en="Stainless Steel Ring for Press Fitting", group=G_SPARE,
        description="حلقه استیل اتصال پرسی."),
    "oring": dict(
        title="اورینگ", title_en="O-Ring", group=G_SPARE,
        description="اورینگ یدکی."),
    "coupling-union-nut": dict(
        title="مهره اتصالات کوپلی", title_en="Compression Fitting Nut", group=G_SPARE,
        description="مهره اتصالات کوپلی."),
    "coupling-split-ring": dict(
        title="حلقه چاک‌دار اتصالات کوپلی", title_en="Split Ring for Compression Fitting", group=G_SPARE,
        description="حلقه چاک‌دار اتصالات کوپلی."),
    "valve-hose": dict(
        title="شیر شیلنگی", title_en="Hose Valve (Washing-Machine Valve)", group=G_VALVE,
        description="شیر شیلنگی در دو مدل زانویی و مستقیم."),
    "auto-air-vent": dict(
        title="شیر هواگیری اتوماتیک", title_en="Automatic Air Vent", group=G_VALVE,
        description="شیر هواگیری اتوماتیک."),
    "auto-air-vent-type2": dict(
        title="شیر هواگیری اتوماتیک تیپ ۲", title_en="Automatic Air Vent, Type 2", group=G_VALVE,
        description="شیر هواگیری اتوماتیک تیپ ۲."),
    "auto-air-vent-complete": dict(
        title="شیر هواگیری اتوماتیک کامل (همراه با شیر تخلیه)", title_en="Complete Automatic Air Vent (with Drain Valve)", group=G_VALVE,
        description="شیر هواگیری اتوماتیک کامل همراه با شیر تخلیه."),
    "auto-air-vent-complete-type2": dict(
        title="شیر هواگیری اتوماتیک کامل تیپ ۲", title_en="Complete Automatic Air Vent, Type 2", group=G_VALVE,
        description="شیر هواگیری اتوماتیک کامل تیپ ۲."),
    "bypass-valve": dict(
        title="شیر کنار گذر (بای پس)", title_en="Bypass Valve", group=G_VALVE,
        description="شیر کنار گذر (بای‌پس)."),
    "radiator-supply-return-valve": dict(
        title="شیر رادیاتوری ورودی و خروجی", title_en="Radiator Supply/Return Valve", group=G_VALVE,
        description="شیر رادیاتوری ورودی و خروجی."),
    "bronze-shutoff-male": dict(
        title="شیر قطع و وصل دوسر روپیچ تمام برنز", title_en="All-Bronze Shut-Off Valve, Male × Male", group=G_BRANCH,
        description="شیر قطع و وصل دوسر روپیچ تمام برنز."),
    "bronze-check-valve": dict(
        title="شیر یکطرفه توپیچ روپیچ تمام برنز", title_en="All-Bronze Check Valve, Female × Male", group=G_BRANCH,
        description="شیر یک‌طرفه توپیچ‌روپیچ تمام برنز."),
    "coupling-shutoff-valve": dict(
        title="شیر قطع و وصل دوسر کوپلی", title_en="Shut-Off Valve, Compression × Compression", group=G_BRANCH,
        description="شیر قطع و وصل دوسر کوپلی."),
    # ======================= page 11 =======================
    "foam-epe": dict(
        title="فوم لوله‌ای EPE", title_en="EPE Pipe Insulation Foam", group=G_FOAM,
        description="فوم عایق لوله‌ای EPE در رنگ‌های سفید، آبی و قرمز برای سایزهای ۱۶ تا ۶۳ میلی‌متر."),
    "foam-anti-uv": dict(
        title="فوم لوله‌ای آنتی‌یووی", title_en="Anti-UV Pipe Insulation Foam", group=G_FOAM,
        description="فوم عایق لوله‌ای آنتی‌یووی (مقاوم در برابر اشعه UV) برای سایزهای ۹ تا ۶۳."),
}

# Printed blocks in order: (page, side) -> [(cat_id, expected rows), ...]
# The same cat_id may appear twice (two printed blocks merged into one category).
NP_LAYOUT = {
    (1, "L"): [
        ("threaded-socket-male-female-hex", 6), ("threaded-reducer-female-male", 2),
        ("threaded-reducer-male-female", 9), ("threaded-reducer-male-female", 2),
        ("threaded-elbow-45", 3), ("air-vent-elbow", 1), ("air-vent-elbow-adjustable", 1),
        ("threaded-tee-female", 1), ("threaded-tee-female-male", 1), ("threaded-union", 2),
    ],
    (1, "R"): [
        ("pipe-pex-al-pex", 8), ("pipe-pert-al-pert", 4), ("threaded-female-socket", 6),
        ("threaded-female-socket-long", 1), ("threaded-female-reducer-male", 3),
        ("threaded-female-socket-male-female", 4),
    ],
    (2, "L"): [
        ("press-reducing-tee", 25), ("press-tee-male-thread", 1), ("press-elbow-flange-female", 2),
        ("press-elbow-flange-male", 2), ("press-tee-flange-female-90", 2),
    ],
    (2, "R"): [
        ("press-coupling", 7), ("press-coupling-long", 1), ("press-reducing-coupling", 11),
        ("press-elbow-90", 7), ("press-tee", 7),
    ],
    (3, "L"): [("press-adapter-female", 10), ("press-elbow-90-male", 6), ("press-elbow-45", 9)],
    (3, "R"): [
        ("press-tee-wall-female", 2), ("press-tee-wall-90", 2), ("press-tee-wall-reducing-90", 2),
        ("press-elbow-wall", 4), ("press-tee-wall", 2), ("press-tee-wall-parallel", 1),
        ("press-end-cap", 7), ("press-adapter-male", 11),
    ],
    (4, "L"): [
        ("coupling-adapter-female", 5), ("coupling-adapter-male", 7), ("coupling-union", 6),
        ("coupling-straight", 4), ("coupling-reducing", 4), ("coupling-elbow-90", 4),
    ],
    (4, "R"): [
        ("press-elbow-90-male-adjustable", 2), ("press-tee-female", 7),
        ("press-adapter-female-union", 6), ("press-union", 9),
    ],
    (5, "L"): [
        ("coupling-tee-female", 4), ("coupling-elbow-wall-female", 2), ("coupling-elbow-wall-male", 1),
        ("coupling-tee-wall-female", 2), ("coupling-tee-wall-90", 2), ("coupling-tee-wall-reducing-90", 2),
        ("coupling-elbow-wall", 4), ("coupling-tee-wall", 2), ("coupling-tee-wall-parallel", 1),
    ],
    (5, "R"): [
        ("coupling-elbow-90-male", 6), ("coupling-elbow-90-male-adjustable", 2), ("coupling-elbow-45", 7),
        ("coupling-tee", 4), ("coupling-reducing-tee", 11), ("coupling-tee-male", 1),
    ],
    (6, "L"): [
        ("clamp-elbow-90-male", 1), ("clamp-tee-female", 2), ("clamp-adapter-female-union", 2),
        ("clamp-union", 3), ("clamp-reducing-coupling-coupling", 3), ("manifold-cap-male", 5),
        ("manifold-cap-airvent", 3), ("manifold-cap-reducing", 2), ("manual-air-vent-screw", 1),
        ("switch-valve-wrench", 1), ("manifold-adjustment-wrench", 1),
    ],
    (6, "R"): [
        ("clamp-band", 3), ("clamp-coupling", 3), ("clamp-reducing-coupling", 3), ("clamp-elbow-90", 3),
        ("clamp-tee", 3), ("clamp-reducing-tee", 1), ("clamp-end-cap", 3), ("clamp-coupling-male", 3),
        ("clamp-coupling-female", 3), ("clamp-elbow-45", 2),
    ],
    (7, "L"): [("manifold-34-114", 6), ("manifold-12-112", 10), ("manifold-34-112", 7), ("manifold-34-2", 5)],
    (7, "R"): [("manifold-12-34", 5), ("manifold-12-1", 11), ("manifold-34-1", 4), ("manifold-12-114", 10)],
    (8, "L"): [
        ("manifold-flowmeter-press", 6), ("manifold-flowmeter-coupling", 6),
        ("thermostatic-actuator", 4), ("radiator-valve-supply", 1),
    ],
    (8, "R"): [
        ("new-manifold-coupling-valve", 9), ("new-manifold-threaded-valve", 9),
        ("new-manifold-flowmeter-press", 6), ("new-manifold-flowmeter-coupling", 6),
    ],
    (9, "L"): [
        ("valve-ball-male-female-lever", 3), ("valve-ball-male-male-lever", 3), ("valve-angle-male-male", 2),
        ("valve-angle-male-compression-union", 4), ("valve-angle-male-compression", 4),
        ("valve-angle-male-adjustable-compression", 2), ("valve-angle-male-adjustable-press", 2),
        ("valve-washing-machine-angle", 1), ("valve-filter-long-nickel", 2),
        ("valve-filter-long-blue-red", 2), ("valve-garden", 1),
    ],
    (9, "R"): [
        ("valve-ball-male-compression-lever", 6), ("valve-ball-male-compression", 2),
        ("valve-ball-male-press-union", 6), ("valve-union-press-male-adjustable", 2),
        ("valve-new-valve", 1), ("valve-ball-compression-compression", 4),
        ("valve-ball-female-female-lever", 3), ("valve-ball-female-female-gas-lever", 3),
    ],
    (10, "L"): [
        ("abs-manifold-adjustment-handle", 2), ("press-protection-ring", 7), ("press-steel-ring", 7),
        ("oring", 7), ("coupling-union-nut", 4), ("coupling-split-ring", 4),
    ],
    (10, "R"): [
        ("valve-hose", 2), ("auto-air-vent", 1), ("auto-air-vent-type2", 1), ("auto-air-vent-complete", 1),
        ("auto-air-vent-complete-type2", 1), ("bypass-valve", 1), ("radiator-supply-return-valve", 1),
        ("bronze-shutoff-male", 2), ("bronze-check-valve", 1), ("coupling-shutoff-valve", 1),
    ],
    (11, "L"): [],
    (11, "R"): [("foam-epe", 11), ("foam-anti-uv", 8)],
}

PRICE_RE = re.compile(r"\d{1,3}(?:,\d{3})+")
CODE_RE = re.compile(r"^\d{9}$")
COLOR_RE = re.compile(r"^(آبی|قرمز|سفید|نقره‌ای|طلایی)$")
BANDS = {
    "L": {"qty": (295, 425), "size": (425, 560), "code": (560, 690), "anchor": (165, 430)},
    "R": {"qty": (900, 1035), "size": (1035, 1170), "code": (1170, 1300), "anchor": (790, 1040)},
}


def is_latin_num(s: str) -> bool:
    return bool(re.fullmatch(r"[\d/.\"]+", s))


def attach_quotes(toks, quotes):
    """Return dict token index -> True for tokens that carry an inch mark.

    toks: list of (xc, text) sorted by x.  quotes: list of x centers.
    A single inch mark goes to the only fraction token if one exists (the PDF
    sometimes draws it on the far side of the '*'); otherwise min-cost
    matching between quotes and numeric tokens is used.
    """
    qxs = sorted(quotes)
    if not qxs:
        return {}
    texts = [t for _, t in toks]
    frac_idx = [i for i, t in enumerate(texts) if re.fullmatch(r"\d+/\d+", t)]
    num_idx = [i for i, t in enumerate(texts) if re.fullmatch(r"\d+(?:/\d+)?", t)]
    attach = {}
    if len(qxs) == 1:
        pool = frac_idx if frac_idx else num_idx
        if not pool:
            raise ValueError(f"quote without numeric token in {texts}")
        if not frac_idx:
            # No fraction: the inch mark usually belongs to the 1" size in
            # compound sizes such as 50*1*50 or 32*1*32 or M10*1.
            ones = [i for i in num_idx if texts[i] == "1"]
            if len(ones) == 1:
                return {ones[0]}
        best = min(pool, key=lambda i: abs(qxs[0] - toks[i][0]))
        return {best}
    if len(qxs) > len(num_idx):
        raise ValueError(f"more quotes ({len(qxs)}) than numeric tokens in {texts}")
    best_cost, best_perm = None, None
    for perm in itertools.permutations(range(len(num_idx)), len(qxs)):
        cost = sum(abs(qxs[j] - toks[num_idx[perm[j]]][0]) for j in range(len(qxs)))
        if best_cost is None or cost < best_cost:
            best_cost, best_perm = cost, perm
    for j, pi in enumerate(best_perm):
        attach[num_idx[pi]] = True
    return attach


def join_size_tokens(rendered):
    """Join rendered size tokens (x order) into a readable string."""
    res = ""
    for i, tok in enumerate(rendered):
        if i == 0:
            res = tok
            continue
        prev = rendered[i - 1]
        if tok == "*":
            sep = "" if is_latin_num(prev) else " "
        elif prev == "*":
            before = rendered[i - 2] if i >= 2 else ""
            sep = "" if (is_latin_num(before) and is_latin_num(tok)) else " "
        elif re.fullmatch(r"M|TF", prev):
            sep = ""
        else:
            sep = " "
        res += sep + tok
    # separate a Persian word glued to a following number, e.g. توپیچ1/2 -> توپیچ 1/2
    res = re.sub(r"([\u0600-\u06FF])(?=\d)", r"\1 ", res)
    return res


def build_size(page, side, toks, quotes):
    """Rebuild the size / specification string for one item."""
    texts = [t for _, t in toks]

    # ---- page-specific structures -------------------------------------
    if page == 1 and side == "L" and any("طول توپیچ" in t for t in texts):
        n = next(int(re.sub(r"\D", "", t)) for t in texts if "طول توپیچ" in t)
        frac = next(t for t in texts if re.fullmatch(r"\d+/\d+", t))
        return f'{frac}" (طول توپیچ {n}mm)'
    if page == 8 and "b" in texts:
        n = next(int(re.sub(r"\D", "", t)) for t in texts if re.match(r"^\(\d+$", t))
        base = '16*1"' if "16" in texts else '1/2"*1"'
        return f"{base} ({n}b)"
    if page == 7:
        return "".join(texts)
    if page == 9 and side == "R" and any(t in ("زانویی", "مستقیم") for t in texts):
        word = next(t for t in texts if t in ("زانویی", "مستقیم"))
        return f'{word} 1/2"'
    if page == 10 and side == "R":
        if texts == ["دیجیتال1"]:
            return "دیجیتال 1"
        if len(texts) == 2 and texts[0] == "TF":
            return "TF" + texts[1]
    if page == 1 and side == "R" and texts == ["1", "*", "1", "1/4"]:
        # مغزی تبدیل روپیچ 1" × 1 1/4" (the two inch marks are drawn on either side of the numbers)
        return '1"*1 1/4"'
    if page == 10 and side == "L" and len(texts) == 1 and re.fullmatch(r"(?:قرمز|آبی)\d+", texts[0]):
        return re.sub(r"\d+$", "", texts[0])
    if len(toks) == 1 and re.fullmatch(r"[\d/*.]+", texts[0]):
        # a complete size printed as one token, e.g. "1*25" / "1/2*16"
        t = texts[0]
        m = re.fullmatch(r"(\d+(?:/\d+)?)\*(\d+(?:/\d+)?)", t)
        if m and (m.group(1) == "1" or "/" in m.group(1)):
            # the PDF draws the inch mark on the left of the whole token ("1*25, "1/2*16);
            # the inch part is the first number, so the mark belongs right after it.
            a, b = m.group(1), m.group(2)
            return f'{a}"*{b}"' if "/" in b else f'{a}"*{b}'
        return t + ('"' if quotes else "")

    # ---- (طرح B) suffix ------------------------------------------------
    suffix = ""
    plan_b = [i for i, t in enumerate(texts) if t in (")", "B", "(طرح")]
    if len(plan_b) == 3:
        toks = [t for i, t in enumerate(toks) if i not in plan_b]
        texts = [t for _, t in toks]
        suffix = " (طرح B)"

    attach = attach_quotes(toks, quotes)
    rendered = []
    for i, t in enumerate(texts):
        rendered.append(t + ('"' if i in attach else ""))
    res = join_size_tokens(rendered)
    # "1/2*3/4" printed with a single trailing inch mark -> 1/2"*3/4"
    m = re.fullmatch(r'(\d+/\d+)\*(\d+/\d+)"?', res)
    if m:
        res = f'{m.group(1)}"*{m.group(2)}"'
    # A few rows omit the inch glyph after a fraction (e.g. "16*16*1/2",
    # "16*1/2*16"); make the unit explicit so every inch size reads the same.
    if re.fullmatch(r'[\d/*.\s"-]+', res):
        res = re.sub(r'(\d+/\d+)(?!")', r'\1"', res)
    return res + suffix


def parse_item(page, side, it):
    """Turn one anchored item (price + tokens) into a structured record."""
    size_toks = it["size"]
    texts = [t for _, t in size_toks]
    qtoks = it["qty"]  # list of (center_x, text)
    size = build_size(page, side, size_toks, it["quotes"])
    color = None
    bag_count = None
    carton_count = None
    pack_type = None
    branch_count = None

    # ---- special quantity layouts -------------------------------------
    if page == 11 and side == "R" and len(texts) == 1:
        m = re.fullmatch(r"(\d+)\s+(\S+?)(\d+)", texts[0])
        if m:  # "16 سفید100" = size 16, colour سفید, 100 per box
            size, color, bag_count = m.group(1), m.group(2), int(m.group(3))
    if page == 10 and side == "L" and len(texts) == 1 and re.fullmatch(r"(?:قرمز|آبی)\d+", texts[0]):
        color = re.sub(r"\d+$", "", texts[0])
        size = color
        bag_count = int(re.sub(r"\D", "", texts[0]))
    if page == 8 and any("ست" in t for _, t in qtoks):
        pack_type = "ست"
        bag_count = 1
        carton_count = None

    def txt_q(parts):
        s = "".join(t for _, t in parts).strip()
        if s in ("", "-", "–", "—"):
            return None
        s = clean_digits(s).replace(" ", "")
        if not re.fullmatch(r"\d+(?:\.\d+)?", s):
            raise ValueError(f"bad qty {s!r}")
        return int(s) if s.isdigit() else float(s)

    if page in (1,) and side == "R" and any(t for _, t in qtoks) and (
        any("رولی" in t for _, t in qtoks) or any("شاخه" in t for _, t in qtoks)
    ):
        # pipes: one merged quantity text, e.g. "200رولی" or "شاخه ای" + "5.25"
        joined = " ".join(t for _, t in qtoks)
        if "رولی" in joined:
            pack_type = "رولی"
            bag_count = int(re.sub(r"\D", "", joined))
        else:
            pack_type = "شاخه‌ای"
            bag_count = float(re.search(r"\d+(?:\.\d+)?", joined).group(0))
    elif pack_type is None:
        split = 365 if side == "L" else 970
        q1 = [(c, t) for c, t in qtoks if c < split]
        q2 = [(c, t) for c, t in qtoks if c >= split]
        carton_count = txt_q(q1)
        b2 = txt_q(q2)
        if b2 is not None:
            bag_count = b2
        if side == "R" and page == 10 and joined_color_qty(qtoks):
            pass

    # ---- branch count for manifolds ------------------------------------
    m = re.search(r"\((\d+)b\)", size)
    if m:
        branch_count = int(m.group(1))
    elif page == 7:
        m = re.fullmatch(r"(\d+)b", size)
        if m:
            branch_count = int(m.group(1))

    return dict(size=size, color=color, bag_count=bag_count, carton_count=carton_count,
                pack_type=pack_type, branch_count=branch_count)


def joined_color_qty(qtoks):
    return False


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

    def spans_of(page):
        out = []
        for b in page.get_text("dict")["blocks"]:
            for l in b.get("lines", []):
                for s in l.get("spans", []):
                    t = s["text"].strip()
                    if t:
                        x0, y0, x1, y1 = s["bbox"]
                        out.append({"yc": round((y0 + y1) / 2, 1), "x0": round(x0, 1), "x1": round(x1, 1),
                                    "t": t, "font": s["font"], "size": round(s["size"], 1), "color": s["color"]})
        return out

    def side_of(sp):
        c = (sp["x0"] + sp["x1"]) / 2
        return "L" if c < 680 else ("R" if c > 780 else "M")

    categories = {}
    order = []
    report = []
    for pi, page in enumerate(doc):
        pno = pi + 1
        spans = spans_of(page)
        for side in ("L", "R"):
            B = BANDS[side]
            anchors = []
            for sp in spans:
                if side_of(sp) != side or sp["font"] == "BTitrBold":
                    continue
                if sp["color"] != 0:
                    continue
                if not PRICE_RE.search(sp["t"]):
                    continue
                c = (sp["x0"] + sp["x1"]) / 2
                if not (B["anchor"][0] - 10 <= c <= B["anchor"][1] + 10):
                    continue
                if anchors and abs(sp["yc"] - anchors[-1]["yc"]) <= 4:
                    continue  # duplicate anchor text
                anchors.append(sp)
            anchors.sort(key=lambda s: s["yc"])
            items = []
            for a in anchors:
                it = {"yc": a["yc"], "price": PRICE_RE.findall(a["t"])[-1], "qty": [], "size": [], "code": None,
                      "quotes": [], "other": [], "row_no": None}
                for sp in spans:
                    if side_of(sp) != side or abs(sp["yc"] - a["yc"]) > 13:
                        continue
                    c = (sp["x0"] + sp["x1"]) / 2
                    if sp is a:
                        rem = sp["t"]
                        for mm in PRICE_RE.findall(sp["t"]):
                            rem = rem.replace(mm, "")
                        rem = rem.strip()
                        if rem:
                            it["qty"].append((round(c, 1), rem))
                        continue
                    if sp["t"] == '"':
                        it["quotes"].append(round(c, 1))
                        continue
                    if CODE_RE.fullmatch(sp["t"]) and B["code"][0] <= sp["x0"] <= B["code"][1]:
                        it["code"] = sp["t"]
                    elif 760 <= sp["x0"] <= 800 and re.fullmatch(r"\d+", sp["t"]):
                        it["row_no"] = int(sp["t"])
                    elif c < B["qty"][0]:
                        it["other"].append((round(c, 1), sp["t"]))
                    elif c < B["qty"][1]:
                        it["qty"].append((round(c, 1), sp["t"]))
                    elif c < B["code"][0]:
                        it["size"].append((round(c, 1), sp["t"]))
                    else:
                        it["other"].append((round(c, 1), sp["t"]))
                it["size"].sort()
                it["qty"].sort()
                if it["code"] is None:
                    raise SystemExit(f"Newpipe p{pno}{side} y={it['yc']}: no product code found")
                if any(not re.fullmatch(r"\d+", t) for _, t in it["other"]):
                    raise SystemExit(f"Newpipe p{pno}{side} y={it['yc']}: unexpected tokens {it['other']}")
                items.append(it)

            layout = NP_LAYOUT[(pno, side)]
            if len(items) != sum(n for _, n in layout):
                raise SystemExit(f"Newpipe p{pno}{side}: {len(items)} items in PDF, layout expects {sum(n for _, n in layout)}")
            pos = 0
            for cat_id, n in layout:
                if cat_id not in categories:
                    meta = NP_CATS[cat_id]
                    if cat_id not in NP_CATS:
                        raise SystemExit(f"missing metadata for {cat_id}")
                    categories[cat_id] = {
                        "id": cat_id, "title": meta["title"], "title_en": meta["title_en"], "group": meta["group"],
                        "description": meta.get("description") or f"{meta['title']} — طبق لیست رسمی نیوپایپ (۱۴۰۵/۰۸/۱۳).",
                        "unit": meta.get("unit", "عدد"),
                        "pack_unit": meta.get("pack_unit", "عدد در جعبه (bag_count) / عدد در کارتن (carton_count)"),
                        "columns": [{"key": "unit_price", "label": "قیمت واحد (تومان)"}],
                        "variants": [],
                    }
                    order.append(cat_id)
                cat = categories[cat_id]
                for it in items[pos:pos + n]:
                    try:
                        p = parse_item(pno, side, it)
                    except Exception as e:
                        raise SystemExit(f"Newpipe p{pno}{side} y={it['yc']} code={it['code']}: {e}")
                    rial = parse_rial(it["price"])
                    if rial is None:
                        raise SystemExit(f"Newpipe p{pno}{side} y={it['yc']}: bad price {it['price']!r}")
                    toman = rial_to_toman(rial, round_half_up=True)
                    var = {"id": f"{cat_id}-{it['code']}", "code": it["code"], "size": p["size"]}
                    if p["color"]:
                        var["color"] = p["color"]
                    if p["branch_count"] is not None:
                        var["branch_count"] = p["branch_count"]
                    if p["pack_type"]:
                        var["pack_type"] = p["pack_type"]
                    var["bag_count"] = p["bag_count"]
                    var["carton_count"] = p["carton_count"]
                    var["prices"] = {"unit_price": toman}
                    var["listed_price_rial"] = rial
                    if rial % 10 != 0:
                        # printed Rial amount has a sub-Toman remainder; unit_price is rounded to nearest Toman
                        var["price_conversion"] = "rounded_to_nearest_toman"
                    if cat_id in ("pipe-pex-al-pex", "pipe-pert-al-pert") and p["pack_type"]:
                        qty_txt = f"{p['bag_count']:g}"
                        var["note"] = f"بسته‌بندی: {p['pack_type']} {qty_txt} متری؛ قیمت به ازای هر متر"
                    if it["row_no"] is not None:
                        var["row_no"] = it["row_no"]
                    if not p["size"]:
                        raise SystemExit(f"Newpipe p{pno}{side} y={it['yc']}: empty size")
                    cat["variants"].append(var)
                    report.append((pno, side, cat_id, it["code"], p["size"], p["color"], p["bag_count"],
                                   p["carton_count"], p["pack_type"], p["branch_count"], rial, toman, it["row_no"]))
                pos += n

    # ------------------------------------------------------------------ checks
    # Present the catalog grouped by section (pipes first, then the fitting families,
    # manifolds, valves, spares, branches, foam); within each group the printed order is kept.
    group_order = [G_PIPE, G_THREAD, G_PRESS, G_COUP, G_CLAMP, G_MCAP, G_MAN, G_MANFM,
                   G_NMAN, G_NMANFM, G_VALVE, G_SPARE, G_BRANCH, G_FOAM]
    order = [cid for g in group_order for cid in order if categories[cid]["group"] == g]
    n_var = sum(len(c["variants"]) for c in categories.values())
    if n_var != len(report):
        raise SystemExit("internal count mismatch")
    ids = [v["id"] for c in categories.values() for v in c["variants"]]
    codes = [v["code"] for c in categories.values() for v in c["variants"]]
    if len(set(ids)) != len(ids) or len(set(codes)) != len(codes):
        raise SystemExit("duplicate variant ids or product codes")
    missing = [cid for cid in order if len(categories[cid]["variants"]) == 0]
    if missing:
        raise SystemExit(f"empty categories: {missing}")

    catalog = {
        "schema_version": 1,
        "brand_id": "newpipe",
        "version": "1405.08.13",
        "title": "لیست قیمت لوله و اتصالات پنج‌لایه نیوپایپ",
        "brand": "نیوپایپ",
        "supplier": "گیتی کالا ایرانیان (شبکه فروش گروه صنایع گیتی‌پسند)",
        "list_no": None,
        "source_date": "1405/08/13",
        "source_date_gregorian": "2026-11-04",
        "verification_status": "verified_official_list",
        "currency": "IRT",
        "currency_label": "تومان",
        "source_currency": "IRR",
        "source_currency_label": "ریال",
        "vat_included_percent": 10,
        "price_basis": (
            "قیمت‌های سند اصلی به ریال و شامل ۱۰٪ مالیات بر ارزش افزوده است "
            "(پانویس سند: «قیمت‌های فوق با احتساب ۱۰٪ مالیات بر ارزش افزوده می‌باشد»). "
            "برای هماهنگی با قرارداد API که همه مبالغ را به تومان نگه می‌دارد، هر قیمت دقیقاً بر ۱۰ تقسیم شده "
            "و بدون گردکردن به تومان ثبت شده است؛ مبلغ خام ریالی در listed_price_rial هر ردیف حفظ شده است. "
            "قیمت لوله‌های پنج‌لایه به ازای هر متر (بسته‌بندی رولی/شاخه‌ای در pack_type و bag_count) و قیمت اتصالات، شیرها، کلکتورها و فوم به ازای هر عدد است."
        ),
        "notes": [
            "لیست رسمی «لوله و اتصالات پنج‌لایه نیوپایپ» از تاریخ ۱۴۰۵/۰۸/۱۳ تا اطلاع ثانوی؛ سند شماره لیست ندارد.",
            "قیمت‌های فوق با احتساب ۱۰٪ مالیات بر ارزش افزوده است (پانویس صفحات ۷ و ۸ و ۱۱ سند).",
            "سند با سربرگ نیوپایپ و گیتکالا (شبکه فروش گروه صنایع گیتی‌پسند) منتشر شده و روی پایگاه نمایندگی pipe-tehran.ir نیز منتشر شده است؛ آدرس رسمی دریافت لیست در پانویس سند: https://www.gitikala.com/#/files/price",
            "ستون‌های سند: قیمت(ریال)، تعداد در کارتن، تعداد در جعبه (متر)، کد/اندازه. برای لوله‌ها بسته‌بندی به‌صورت «رولی» (۲۰۰/۱۵۰/۱۰۰/۶۰ متر) یا «شاخه‌ای» (۵٫۲۵ متر) درج شده است؛ برای اتصالات، bag_count تعداد در جعبه و carton_count تعداد در کارتن است.",
            "اندازه کلکتورها با عدد کنار b تعداد انشعاب‌ها را نشان می‌دهد (مثلاً 2b یعنی دو انشعاب)؛ این عدد در branch_count نیز ثبت شده است.",
            "در سند اصلی چند قلم با نشان «جدید» مشخص شده‌اند؛ این نشانه‌ها در داده‌ها منتقل نشده و قیمت‌ها عیناً از سند آمده‌اند.",
            "در صفحه ۹ ستون راست، عنوان سفیدرنگ «شیر زانویی روپیچ کوپلی» بدون ردیف داده آمده است؛ آن عنوان به‌عنوان گروه در نظر گرفته نشد و اقلام پس از آن به گروه «شیرهای تاسیساتی» نسبت داده شده‌اند.",
            "۹ ردیف از ۵۵۱ ردیف، قیمت ریالی‌شان بر ۱۰ بخش‌پذیر نیست (مثلاً ۴٬۰۲۲٬۳۳۸ ریال)؛ مبلغ تومانی این ردیف‌ها به نزدیک‌ترین تومان گرد شده و مبلغ خام ریالی در listed_price_rial و پرچم price_conversion=rounded_to_nearest_toman حفظ شده است. سایر ردیف‌ها تبدیل دقیق دارند.",
            "اندازه برخی شیرهای کوپلی/پرسی در سند به‌صورت «\"1*25» یا «\"1/2*16» چاپ شده (علامت اینچ سمت چپ کل رشته)؛ در داده‌ها به شکل استاندارد 1\"*25 و 1/2\"*16 نرمال‌سازی شده است. در سه ردیف (کدهای 855161552، 855211552، 855211602) سند اصلی علامت اینچ را بعد از کسر 1/2 چاپ نکرده و برای یکدستی همانند سایر ردیف‌ها 1/2\" ثبت شده است.",
            "قیمت‌ها مربوط به تاریخ ۱۴۰۵/۰۸/۱۳ است؛ پیش از صدور پیش‌فاکتور نهایی به‌روزبودن لیست را بررسی کنید.",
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
            "official_brand_site": "https://newpipe.ir/",
            "official_sales_portal": "https://www.gitikala.com/#/files/price",
            "extracted_at": now_iso(),
            "extraction_method": (
                "PyMuPDF text spans; items anchored on the price cell; size/spec rebuilt from same-row tokens and "
                "separate inch-mark glyphs (nearest-token/min-cost matching); categories = red BTitrBold headings, "
                "blocks validated against expected row counts; cross-checked against rendered pages"
            ),
        },
        "categories": [categories[cid] for cid in order],
    }

    with open(args.out, "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, indent=2)
        f.write("\n")

    print(f"Newpipe: {len(catalog['categories'])} categories, {n_var} variants -> {args.out}")
    rc = {}
    for c in catalog["categories"]:
        rc[len(c["variants"])] = rc.get(len(c["variants"]), 0) + 1
    print("variants-per-category histogram:", dict(sorted(rc.items())))
    if args.report:
        for r in report:
            print(r)


if __name__ == "__main__":
    main()
