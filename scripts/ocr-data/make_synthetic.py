# -*- coding: utf-8 -*-
"""Generate the clearly separated SYNTHETIC stress subset (24 images).

NOT real handwriting. These are rendered with handwriting-like fonts and are
never counted toward the >=100 real handwritten images. They exist to stress
numeric/price/code/unit extraction, RTL mixed script, tables and image quality
(rotation, blur, low light, crossed-out line, shadow, shear, JPEG artifacts).

Outputs:
    _work/ocr-data/images/synthetic/*
    _work/ocr-data/manifest_synthetic.json

Run from the repo root:
    python _work/ocr-data/scripts/make_synthetic.py

Fonts (not redistributed; only rendered pixels are kept):
    - Noto Nastaliq Urdu (SIL OFL 1.1), raw/fonts/NotoNastaliqUrdu.ttf
    - Windows-bundled Segoe Print / Segoe Print Bold / Ink Free / Bradley Hand ITC /
      Lucida Handwriting (present on this Windows host; no font files copied)
"""
from __future__ import annotations

import io
import json
import random
import re
import sys
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve()

def _find_root() -> Path:
    for p in (HERE.parents[1], HERE.parents[2]):
        if (p / "raw").exists() and (p / "scripts").exists():
            return p
    for p in (HERE.parents[2], HERE.parents[3]):
        cand = p / "_work" / "ocr-data"
        if (cand / "raw").exists():
            return cand
    return Path.cwd() / "_work" / "ocr-data"

ROOT = _find_root()
RAW = ROOT / "raw"
IMAGES = ROOT / "images" / "synthetic"
sys.path.insert(0, str(ROOT / "pylibs"))
sys.path.insert(0, str(ROOT / "scripts"))

import numpy as np  # noqa: E402
from PIL import Image, ImageDraw, ImageEnhance, ImageFilter, ImageFont  # noqa: E402
import arabic_reshaper  # noqa: E402
from bidi.algorithm import get_display  # noqa: E402

from common import image_metrics, numeric_fields, privacy_flags, quality_label, sha256_file  # noqa: E402

SEED = 20261224
WIN = Path("C:/Windows/Fonts")
FONT_FILES = {
    "en_hand": WIN / "segoepr.ttf",
    "en_hand_b": WIN / "segoeprb.ttf",
    "en_ink": WIN / "Inkfree.ttf",
    "en_brad": WIN / "BRADHITC.TTF",
    "en_lucida": WIN / "LHANDW.TTF",
    "fa": RAW / "fonts" / "NotoNastaliqUrdu.ttf",
}
EN_BODY_CHOICES = ["en_hand", "en_ink", "en_brad", "en_lucida"]
INK = (26, 30, 72)
INK_BLACK = (22, 22, 26)

FONT_PROVENANCE = [
    {"font": "Noto Nastaliq Urdu (variable)", "file": "raw/fonts/NotoNastaliqUrdu.ttf",
     "license": "SIL Open Font License 1.1", "license_file": "raw/fonts/notonastaliqurdu_OFL.txt",
     "redistributed": False},
    {"font": "Segoe Print / Segoe Print Bold", "file": "C:/Windows/Fonts/segoepr(f|b).ttf",
     "license": "Windows-bundled Microsoft font; rendered output only; font file not copied", "redistributed": False},
    {"font": "Ink Free", "file": "C:/Windows/Fonts/Inkfree.ttf",
     "license": "Windows-bundled Microsoft font; rendered output only; font file not copied", "redistributed": False},
    {"font": "Bradley Hand ITC", "file": "C:/Windows/Fonts/BRADHITC.TTF",
     "license": "Windows-bundled font; rendered output only; font file not copied", "redistributed": False},
    {"font": "Lucida Handwriting", "file": "C:/Windows/Fonts/LHANDW.TTF",
     "license": "Windows-bundled font; rendered output only; font file not copied", "redistributed": False},
]

PERSIAN_DIGITS = "۰۱۲۳۴۵۶۷۸۹"
ASCII_TO_FA = {ord(str(i)): PERSIAN_DIGITS[i] for i in range(10)}


def fa_digits(s: str) -> str:
    return s.translate(ASCII_TO_FA)


def fa_group(n: int) -> str:
    return fa_digits(f"{n:,}".replace(",", "٬"))


def shape_fa(text: str) -> str:
    return get_display(arabic_reshaper.reshape(text))


def paper_noise(im: Image.Image, rng: random.Random, sigma: float = 2.5) -> Image.Image:
    arr = np.asarray(im.convert("RGB"), dtype=np.float32)
    nr = np.random.RandomState(rng.randint(0, 2**31 - 1))
    noise = nr.normal(0.0, sigma, arr.shape[:2] + (1,))
    out = np.clip(arr + noise, 0, 255).astype(np.uint8)
    return Image.fromarray(out, "RGB")


def fit_font(draw, text, path, max_width, start_size, min_size=14):
    size = start_size
    while size >= min_size:
        f = ImageFont.truetype(str(path), size)
        if draw.textlength(text, font=f) <= max_width:
            return f, size
        size -= 1
    f = ImageFont.truetype(str(path), min_size)
    return f, min_size


def ltr_line(draw, text, x, y, path, size, max_width=None, fill=INK, anchor="la"):
    if max_width is not None:
        font, size = fit_font(draw, text, path, max_width, size)
    else:
        font = ImageFont.truetype(str(path), size)
    draw.text((x, y), text, font=font, fill=fill, anchor=anchor)
    return size


# =========================================================================== EN invoices
CATALOG_EN = [
    ("SKU-8842", "Ball Bearing 6204", "pcs", 12.50, [4, 6, 8, 10, 12]),
    ("SKU-2210", "Hydraulic Hose 1/2", "box", 48.00, [1, 2, 3]),
    ("SKU-1055", "Oil Filter A-12", "pcs", 7.75, [6, 8, 10, 12]),
    ("SKU-3390", "Steel Washer M8", "kg", 3.20, [5, 10, 15]),
    ("SKU-4412", "V-Belt B-42", "pcs", 18.40, [2, 4, 6]),
    ("SKU-7781", "Grease Pump 5kg", "kg", 26.00, [2, 4, 6]),
    ("SKU-6620", "Pressure Gauge 10", "pcs", 31.50, [2, 3, 4]),
    ("SKU-5513", "Copper Pipe 15mm", "box", 22.80, [2, 4, 5]),
    ("SKU-9904", "Gasket Set C-30", "pcs", 9.60, [5, 8, 10]),
]


def render_en_invoice(idx: int, rng: random.Random):
    W, H = 1060, 1380
    paper = rng.choice([(252, 251, 246), (250, 248, 240), (251, 252, 250)])
    im = Image.new("RGB", (W, H), paper)
    d = ImageDraw.Draw(im)
    body = rng.choice(EN_BODY_CHOICES)
    body_path = FONT_FILES[body]
    title_path = FONT_FILES["en_hand_b"]
    margin = 62
    lines = []
    layout = {}

    # header
    d.text((W // 2, 48), "INVOICE", font=ImageFont.truetype(str(title_path), 62), fill=INK_BLACK, anchor="ma")
    lines.append("INVOICE")
    ltr_line(d, "Azin Proforma Supplies", W // 2, 150, title_path, 34, fill=INK_BLACK, anchor="ma")
    lines.append("Azin Proforma Supplies")
    ltr_line(d, "Market Street 17, Tehran", W // 2, 200, body_path, 27, max_width=W - 2 * margin, anchor="ma")
    lines.append("Market Street 17, Tehran")

    inv_no = f"INV-{2041 + idx}"
    inv_date = f"2026-12-{10 + idx:02d}"
    po = f"PO-{8841 + idx}"
    # meta row 1
    y = 280
    ltr_line(d, f"Invoice No: {inv_no}", margin, y, body_path, 30, max_width=430)
    ltr_line(d, f"Date: {inv_date}", W - margin, y, body_path, 30, max_width=300, anchor="ra")
    lines.append(f"Invoice No: {inv_no} Date: {inv_date}")
    # meta row 2
    y = 335
    ltr_line(d, "Customer: Sample Buyer", margin, y, body_path, 30, max_width=500)
    ltr_line(d, f"Ref: {po}", W - margin, y, body_path, 30, max_width=300, anchor="ra")
    lines.append(f"Customer: Sample Buyer Ref: {po}")

    # items
    k = rng.randint(2, 3)
    items = rng.sample(CATALOG_EN, k)
    rows = []
    for code, name, unit, price, qtys in items:
        qty = rng.choice(qtys)
        amount = round(qty * price, 2)
        rows.append((code, name, qty, unit, price, amount))
    subtotal = round(sum(r[5] for r in rows), 2)
    tax = round(subtotal * 0.09, 2)
    total = round(subtotal + tax, 2)

    cols = [(margin, "Code", 135), (205, "Description", 300), (525, "Qty", 55),
            (595, "Unit", 85), (700, "Unit Price", 125), (850, "Amount", 140)]
    ty = 420
    for x, head, mw in cols:
        ltr_line(d, head, x, ty, title_path, 25, max_width=mw, fill=INK_BLACK)
    lines.append("Code Description Qty Unit Unit Price Amount")
    d.line([(margin, ty + 46), (W - margin, ty + 46)], fill=(120, 120, 120), width=2)
    row_y = []
    y = ty + 62
    for i, (code, name, qty, unit, price, amount) in enumerate(rows):
        ry = y + i * 62
        row_y.append(ry)
        ltr_line(d, code, cols[0][0], ry, body_path, 25, max_width=cols[0][2])
        ltr_line(d, name, cols[1][0], ry, body_path, 25, max_width=cols[1][2])
        ltr_line(d, str(qty), cols[2][0], ry, body_path, 25, max_width=cols[2][2])
        ltr_line(d, unit, cols[3][0], ry, body_path, 25, max_width=cols[3][2])
        ltr_line(d, f"${price:,.2f}", cols[4][0], ry, body_path, 25, max_width=cols[4][2])
        ltr_line(d, f"${amount:,.2f}", cols[5][0], ry, body_path, 25, max_width=cols[5][2])
        lines.append(f"{code} {name} {qty} {unit} ${price:,.2f} ${amount:,.2f}")
        d.line([(margin, ry + 48), (W - margin, ry + 48)], fill=(185, 185, 185), width=1)
    layout["strike_box"] = [int(margin), int(row_y[0] - 6), int(W - margin), int(row_y[0] + 52)]
    layout["row_y"] = row_y

    # totals
    y = row_y[-1] + 88
    for label, val in (("Subtotal:", subtotal), ("Tax (9%):", tax), ("Total:", total)):
        txt = f"{label} ${val:,.2f}"
        ltr_line(d, txt, W - margin, y, title_path, 32, max_width=430, fill=INK_BLACK, anchor="ra")
        lines.append(txt)
        y += 52
    d.line([(W - 500, y - 10), (W - margin, y - 10)], fill=INK_BLACK, width=3)

    # footer
    ltr_line(d, "Thank you for your business!", margin, H - 120, body_path, 30, max_width=520)
    lines.append("Thank you for your business!")
    ltr_line(d, "Authorized signature: ________________", margin, H - 68, body_path, 26, max_width=560)
    lines.append("Authorized signature: ________________")

    im = paper_noise(im, rng, sigma=2.6)
    prices = [f"${r[4]:,.2f}" for r in rows] + [f"${r[5]:,.2f}" for r in rows] + [f"${subtotal:,.2f}", f"${tax:,.2f}", f"${total:,.2f}"]
    codes = [inv_no, po] + [r[0] for r in rows]
    units = sorted({r[3] for r in rows} | {"%"})
    return {"image": im, "lines": lines, "prices": prices, "codes": codes, "units": units,
            "layout": layout, "template": f"en_invoice_{idx}", "font": body}


# =========================================================================== FA invoices
CATALOG_FA = [
    ("10244", "شیرآلات بهداشتی", "عدد", 1250000, [2, 4, 6]),
    ("10245", "لوله مسی ۱۵ میلی‌متر", "متر", 480000, [5, 10, 20]),
    ("10246", "فیلتر روغن A-12", "عدد", 775000, [6, 12]),
    ("10247", "واشر فولادی M8", "کیلوگرم", 320000, [5, 10]),
    ("10248", "پمپ گریس ۵ کیلوگرمی", "دستگاه", 2600000, [2, 3]),
    ("10249", "شمعک گاز صنعتی", "بسته", 1840000, [2, 4]),
]
CATALOG_FA_SAFE = [
    ("10244", "شیرآلات بهداشتی", "عدد", 1250000, [2, 4, 6]),
    ("10245", "لوله مسی ۱۵ میلی متر", "متر", 480000, [5, 10, 20]),
    ("10246", "فیلتر روغن A-12", "عدد", 775000, [6, 12]),
    ("10247", "واشر فولادی M8", "کیلوگرم", 320000, [5, 10]),
    ("10248", "پمپ گریس ۵ کیلوگرمی", "دستگاه", 2600000, [2, 3]),
    ("10249", "شمعک گاز صنعتی", "بسته", 1840000, [2, 4]),
]


def render_fa_invoice(idx: int, rng: random.Random):
    W, H = 1000, 1640
    paper = rng.choice([(252, 250, 243), (250, 249, 242), (253, 252, 248)])
    im = Image.new("RGB", (W, H), paper)
    d = ImageDraw.Draw(im)
    fa_path = FONT_FILES["fa"]
    margin = 60
    inv_code = f"FA-1403-{125 + idx}"
    date_fa = f"۱۴۰۳/۰۹/{20 + idx:02d}"

    k = rng.randint(2, 3)
    items = rng.sample(CATALOG_FA_SAFE, k)
    rows = []
    for code, name, unit, price, qtys in items:
        qty = rng.choice(qtys)
        amount = qty * price
        rows.append((code, name, unit, price, qty, amount))
    subtotal = sum(r[5] for r in rows)
    tax = round(subtotal * 0.09)
    total = subtotal + tax

    spec = [
        ("فاکتور فروش", 56, True),
        ("شرکت اتحاد تجارت", 40, False),
        (f"شماره فاکتور: {inv_code} — تاریخ: {date_fa}", 30, False),
        ("خریدار: مشتری نمونه", 30, False),
    ]
    for code, name, unit, price, qty, amount in rows:
        spec.append((f"کد کالا: {fa_digits(code)} — شرح: {name} — تعداد: {fa_digits(str(qty))} {unit}", 29, False))
        spec.append((f"قیمت واحد: {fa_group(price)} ریال — مبلغ: {fa_group(amount)} ریال", 29, False))
    spec += [
        (f"جمع کل: {fa_group(subtotal)} ریال", 31, False),
        (f"مالیات بر ارزش افزوده (۹٪): {fa_group(tax)} ریال", 29, False),
        (f"مبلغ قابل پرداخت: {fa_group(total)} ریال", 33, True),
        ("توضیحات: پرداخت نقدی — تحویل در انبار", 28, False),
    ]

    lines = [s[0] for s in spec]
    y = 36
    layout = {}
    y_after = []
    for text, size, emphasize in spec:
        vis = shape_fa(text)
        font, got = fit_font(d, vis, fa_path, W - 2 * margin, size, min_size=19)
        w = d.textlength(vis, font=font)
        x = (W - w) // 2 if emphasize else (W - margin - w)
        if x < margin - 2:
            raise RuntimeError(f"FA line overflow: {text[:40]}")
        bb = d.textbbox((0, 0), vis, font=font)
        h = bb[3] - bb[1]
        d.text((x, y), vis, font=font, fill=INK_BLACK if emphasize else INK)
        adv = max(int(got * 2.05) + 10, h + 22)
        y_after.append((y, y + adv, text))
        y += adv
    if y > H - 30:
        raise RuntimeError(f"FA invoice {idx} too tall: {y} > {H - 30}")
    # rule under header
    d.line([(margin, y_after[3][1] + 2), (W - margin, y_after[3][1] + 2)], fill=(130, 120, 105), width=2)
    # strike box on first item code line
    sy0, sy1, _ = y_after[4]
    layout["strike_box"] = [margin, int(sy0 - 2), W - margin, int(sy1 - 4)]
    layout["rows_height"] = y
    # crop the unused blank bottom (Persian invoices are shorter than the canvas)
    used_h = min(H, y + 70)
    im = im.crop((0, 0, W, used_h))
    im = paper_noise(im, rng, sigma=2.8)
    prices = []
    for _c, _n, _u, price, _q, amount in rows:
        prices += [fa_group(price), fa_group(amount)]
    prices += [fa_group(subtotal), fa_group(tax), fa_group(total)]
    codes = [inv_code] + [fa_digits(r[0]) for r in rows]
    units = ["ریال", "عدد", "متر", "کیلوگرم", "دستگاه", "بسته", "٪"]
    return {"image": im, "lines": lines, "prices": prices, "codes": codes, "units": units,
            "layout": layout, "template": f"fa_invoice_{idx}", "font": "fa"}


# =========================================================================== notes
def render_note_en(idx: int, rng: random.Random):
    W, H = 1000, 1150
    paper = rng.choice([(252, 251, 244), (249, 249, 242)])
    im = Image.new("RGB", (W, H), paper)
    d = ImageDraw.Draw(im)
    # ruled lines
    for yy in range(150, H - 60, 58):
        d.line([(55, yy), (W - 55, yy)], fill=(196, 205, 220), width=1)
    d.line([(95, 40), (95, H - 40)], fill=(220, 130, 130), width=2)
    body = rng.choice(["en_ink", "en_brad", "en_lucida"])
    body_path = FONT_FILES[body]
    title_path = FONT_FILES["en_hand_b"]
    margin = 115
    if idx == 1:
        title = "Supplier Follow-up"
        raw = [
            "Call supplier about order 2041",
            "Confirm 12 boxes of filters at $48.00 each",
            "Ask for invoice INV-2041 and SKU-2210 quote",
            "Pay deposit $576.00 before 2026-12-30",
            "Check 2 kg sample and 3 pcs spare parts",
            "Call back on 2026-12-28 at 10:30",
        ]
    else:
        title = "Stock Count — 24 Dec"
        raw = [
            "SKU-8842 bearings: 14 pcs",
            "SKU-2210 hoses: 6 boxes",
            "SKU-3390 washers: 50 kg",
            "SKU-1055 filters: 9 pcs",
            "Total value: $1,840.50",
            "Reorder level reached for 2 items",
            "Check INV-2041 before 2026-12-31",
        ]
    d.text((W // 2, 52), title, font=ImageFont.truetype(str(title_path), 46), fill=INK_BLACK, anchor="ma")
    lines = [title]
    y = 170
    for ln in raw:
        ltr_line(d, ln, margin, y, body_path, 33, max_width=W - margin - 60)
        lines.append(ln)
        y += 58
    im = paper_noise(im, rng, sigma=2.6)
    prices = re.findall(r"\$[0-9][0-9,]*\.[0-9]{2}", "\n".join(lines))
    codes = re.findall(r"\b(?:SKU|INV|PO)-[0-9]+\b", "\n".join(lines))
    units = [u for u in ("pcs", "boxes", "box", "kg", "%") if re.search(r"\b" + u + r"\b", "\n".join(lines))]
    return {"image": im, "lines": lines, "prices": prices, "codes": codes, "units": units,
            "layout": {"strike_box": [margin - 10, 165 + 58, W - 80, 165 + 58 + 50]},
            "template": f"en_note_{idx}", "font": body}


def render_note_fa(rng: random.Random):
    W, H = 1000, 1200
    paper = (252, 251, 244)
    im = Image.new("RGB", (W, H), paper)
    d = ImageDraw.Draw(im)
    for yy in range(200, H - 60, 86):
        d.line([(55, yy), (W - 55, yy)], fill=(196, 205, 220), width=1)
    fa_path = FONT_FILES["fa"]
    margin = 70
    lines = [
        "یادداشت سفارش",
        "کد کالا ۱۰۲۴۴: ۲ عدد شیرآلات",
        "قیمت واحد: ۱٬۲۵۰٬۰۰۰ ریال",
        "جمع: ۲٬۵۰۰٬۰۰۰ ریال",
        "پیگیری با تامین کننده تا ۱۴۰۳/۰۹/۳۰",
        "شماره فاکتور: FA-1403-131",
    ]
    y = 48
    for i, text in enumerate(lines):
        vis = shape_fa(text)
        font, got = fit_font(d, vis, fa_path, W - 2 * margin, 52 if i == 0 else 34, min_size=20)
        w = d.textlength(vis, font=font)
        x = (W - w) // 2 if i == 0 else (W - margin - w)
        d.text((x, y), vis, font=font, fill=INK_BLACK)
        bb = d.textbbox((0, 0), vis, font=font)
        y += max(int(got * 2.0) + 12, (bb[3] - bb[1]) + 26)
    if y > H - 20:
        raise RuntimeError(f"FA note too tall: {y}")
    im = paper_noise(im, rng, sigma=2.6)
    prices = ["۱٬۲۵۰٬۰۰۰", "۲٬۵۰۰٬۰۰۰"]
    codes = ["FA-1403-131", "۱۰۲۴۴"]
    units = ["عدد", "ریال"]
    return {"image": im, "lines": lines, "prices": prices, "codes": codes, "units": units,
            "layout": {"strike_box": [60, 190, W - 60, 290]}, "template": "fa_note_1", "font": "fa"}


BASE_SPECS = (
    [("syn_invoice_en_%02d" % (i + 1), "en_invoice", i) for i in range(8)]
    + [("syn_invoice_fa_%02d" % (i + 1), "fa_invoice", i) for i in range(5)]
    + [("syn_note_en_01", "en_note", 1), ("syn_note_en_02", "en_note", 2), ("syn_note_fa_01", "fa_note", 0)]
)


def render_base(kind: str, idx: int):
    if kind == "en_invoice":
        return render_en_invoice(idx + 1, random.Random(SEED + 100 + idx))
    if kind == "fa_invoice":
        return render_fa_invoice(idx + 1, random.Random(SEED + 200 + idx))
    if kind == "en_note":
        return render_note_en(idx, random.Random(SEED + 300 + idx))
    if kind == "fa_note":
        return render_note_fa(random.Random(SEED + 400 + idx))
    raise ValueError(kind)


# =========================================================================== stress ops
def rotate_im(im, angle, bg):
    return im.rotate(angle, resample=Image.BICUBIC, expand=False, fillcolor=bg)


def shear_im(im, k, bg):
    W, H = im.size
    # horizontal shear: x' = x + k*(y - H/2)
    coeffs = (1, k, -k * H / 2.0, 0, 1, 0)
    return im.transform((W, H), Image.AFFINE, coeffs, resample=Image.BICUBIC, fillcolor=bg)


def shadow_im(im, strength=0.55):
    arr = np.asarray(im.convert("RGB"), dtype=np.float32)
    H, W = arr.shape[:2]
    gx = np.linspace(1.0, strength, W, dtype=np.float32)[None, :, None]
    gx = np.minimum(gx, 1.0)
    # soft diagonal shadow from the right/bottom
    gy = np.linspace(1.0, max(strength + 0.1, 0.75), H, dtype=np.float32)[:, None, None]
    out = np.clip(arr * gx * gy, 0, 255).astype(np.uint8)
    return Image.fromarray(out, "RGB")


def low_light(im, brightness=0.5, contrast=0.8, noise_sigma=5.0, rng=None):
    out = ImageEnhance.Brightness(im).enhance(brightness)
    out = ImageEnhance.Contrast(out).enhance(contrast)
    if rng is not None and noise_sigma:
        out = paper_noise(out, rng, sigma=noise_sigma)
    return out


def crossed_out(im, box, rng):
    out = im.copy()
    d = ImageDraw.Draw(out)
    x0, y0, x1, y1 = box
    col = (18, 18, 24)
    for j in range(4):
        pts = []
        ya = y0 + 8 + j * max(2, (y1 - y0 - 16) // 4)
        x = x0 - 8
        while x < x1 + 8:
            pts.append((x, int(ya + rng.uniform(-7, 7))))
            x += rng.randint(22, 48)
        pts.append((x1 + 8, int(ya + rng.uniform(-4, 4))))
        d.line(pts, fill=col, width=rng.randint(3, 5), joint="curve")
    return out


def jpeg_roundtrip(im, quality=30):
    buf = io.BytesIO()
    im.save(buf, format="JPEG", quality=quality, optimize=True)
    buf.seek(0)
    return Image.open(buf).convert("RGB")


STRESS_SPECS = [
    {"id": "syn_stress_01", "base": "syn_invoice_en_01", "ops": [("rotate", -4.5)], "tags": ["rotated_4p5deg"]},
    {"id": "syn_stress_02", "base": "syn_invoice_en_02", "ops": [("blur", 1.6)], "tags": ["gaussian_blur_r1p6"]},
    {"id": "syn_stress_03", "base": "syn_invoice_en_03", "ops": [("low_light", 0.5, 0.85, 6.0)], "tags": ["low_light", "sensor_noise"]},
    {"id": "syn_stress_04", "base": "syn_invoice_en_05", "ops": [("crossed_out",)], "tags": ["crossed_out_line"]},
    {"id": "syn_stress_05", "base": "syn_invoice_fa_01", "ops": [("rotate", 5.0), ("blur", 0.8)], "tags": ["rotated_5deg", "gaussian_blur_r0p8"]},
    {"id": "syn_stress_06", "base": "syn_invoice_fa_02", "ops": [("shear", 0.055), ("low_light", 0.62, 0.75, 4.0)], "tags": ["shear_skew", "low_light"]},
    {"id": "syn_stress_07", "base": "syn_invoice_en_04", "ops": [("shadow", 0.55), ("jpeg", 30)], "tags": ["shadow_gradient", "jpeg_quality_30"]},
    {"id": "syn_stress_08", "base": "syn_note_en_02", "ops": [("rotate", -3.0), ("shadow", 0.6), ("blur", 0.7)], "tags": ["rotated_3deg", "shadow_gradient", "gaussian_blur_r0p7"]},
]


def apply_ops(im, ops, layout, bg, rng):
    im = im.convert("RGB")
    used = []
    for op in ops:
        name = op[0]
        if name == "rotate":
            im = rotate_im(im, op[1], bg)
        elif name == "blur":
            im = im.filter(ImageFilter.GaussianBlur(radius=op[1]))
        elif name == "low_light":
            im = low_light(im, op[1], op[2], op[3], rng)
        elif name == "crossed_out":
            im = crossed_out(im, layout["strike_box"], rng)
        elif name == "shadow":
            im = shadow_im(im, op[1])
        elif name == "shear":
            im = shear_im(im, op[1], bg)
        elif name == "jpeg":
            im = jpeg_roundtrip(im, op[1])
        used.append(name)
    return im, used


# =========================================================================== records
SYN_SOURCE = {
    "dataset": "synthetic:azin-proforma-ocr-stress-v1",
    "dataset_revision": "generated",
    "source_url": "local generator: scripts/ocr-data/make_synthetic.py",
    "upstream_url": "local generator: scripts/ocr-data/make_synthetic.py",
    "license": "Project-generated images (CC0-1.0); fonts not redistributed",
    "license_url": "https://creativecommons.org/publicdomain/zero/1.0/",
    "license_note": "Synthetic handwriting-like renders, NOT real handwriting; only rendered pixels are stored. Font licenses: Noto Nastaliq Urdu OFL-1.1; Windows-bundled fonts used for rendering under their host license (not copied).",
}


def make_record(syn_id, data, rel, width, height, *, split="synthetic_stress", stress_tags=None,
                stress_of=None, doc_id=None, extra_layout=None):
    text = "\n".join(data["lines"])
    struct = {"prices": list(data.get("prices", [])), "codes": list(data.get("codes", [])),
              "units": list(data.get("units", []))}
    nf = numeric_fields(text, struct["prices"], struct["codes"], struct["units"])
    rm = image_metrics(ROOT / rel)
    lang = "fa" if data.get("font") == "fa" else "en"
    rec = {
        "id": syn_id,
        "source": "synthetic",
        "dataset": SYN_SOURCE["dataset"],
        "dataset_revision": "generated",
        "source_url": SYN_SOURCE["source_url"],
        "upstream_url": SYN_SOURCE["upstream_url"],
        "source_item": data["template"] + ("::" + stress_of if stress_of else ""),
        "license": SYN_SOURCE["license"],
        "license_url": SYN_SOURCE["license_url"],
        "license_note": SYN_SOURCE["license_note"],
        "language": lang,
        "script": "Arabic (Persian)" if lang == "fa" else "Latin",
        "doc_type": "synthetic_" + ("invoice" if "invoice" in data["template"] else "note"),
        "layout": "invoice_table" if "invoice" in data["template"] else "ruled_note",
        "style": "synthetic_font",
        "handwritten": False,
        "synthetic": True,
        "split": split,
        "source_split": "generated",
        "doc_id": doc_id or syn_id,
        "image_path": rel,
        "width": width,
        "height": height,
        "sha256": sha256_file(ROOT / rel),
        "quality": "degraded" if stress_tags else "clean",
        "quality_metrics": {k: rm[k] for k in ("mean_luma", "contrast_std", "sharpness_lapvar")},
        "gt_text": text,
        "gt_lines": list(data["lines"]),
        "gt_numbers": nf["gt_numbers"],
        "gt_prices": nf["gt_prices"],
        "gt_codes": nf["gt_codes"],
        "gt_units": nf["gt_units"],
        "gt_source": "generated from the same structured fields used to render the image (exact; no OCR)",
        "gt_source_url": SYN_SOURCE["source_url"],
        "structured_gt": struct,
        "review": "programmatic",
        "human_review": "none",
        "review_policy": "numeric_gt_v1 (regex + generated structured fields; see docs/ocr/GROUND_TRUTH.md)",
        "counts_toward_real": False,
        "benchmark_group": "synthetic_stress",
        "privacy_flags": privacy_flags(text),
        "stress_tags": list(stress_tags or []),
        "stress_of": stress_of,
        "synthetic_details": {
            "template": data["template"],
            "font_key": data.get("font"),
            "base_id": stress_of,
            "layout_meta": extra_layout or {},
        },
    }
    return rec


def _save(im, path: Path, fmt="PNG"):
    path.parent.mkdir(parents=True, exist_ok=True)
    if fmt == "JPEG":
        im.save(path, format="JPEG", quality=88, optimize=True)
    else:
        im.save(path, format="PNG", optimize=True)


def main():
    # The OFL Persian font is fetched on demand so a fresh checkout can regenerate
    # the synthetic subset. Windows handwriting fonts must exist on the host.
    font_dir = RAW / "fonts"
    font_dir.mkdir(parents=True, exist_ok=True)
    fa_font = font_dir / "NotoNastaliqUrdu.ttf"
    if not fa_font.exists():
        import urllib.request
        print("downloading NotoNastaliqUrdu.ttf (OFL-1.1) ...", flush=True)
        req = urllib.request.Request(
            "https://raw.githubusercontent.com/google/fonts/main/ofl/notonastaliqurdu/NotoNastaliqUrdu%5Bwght%5D.ttf",
            headers={"User-Agent": "azin-proforma-ocr-dataset/1.0"})
        fa_font.write_bytes(urllib.request.urlopen(req, timeout=120).read())
    ofl = font_dir / "notonastaliqurdu_OFL.txt"
    if not ofl.exists():
        import urllib.request
        req = urllib.request.Request(
            "https://raw.githubusercontent.com/google/fonts/main/ofl/notonastaliqurdu/OFL.txt",
            headers={"User-Agent": "azin-proforma-ocr-dataset/1.0"})
        ofl.write_bytes(urllib.request.urlopen(req, timeout=60).read())
    missing = [str(FONT_FILES[k]) for k in FONT_FILES if not Path(FONT_FILES[k]).exists()]
    if missing:
        raise SystemExit("missing fonts required for synthetic generation: " + ", ".join(missing))
    IMAGES.mkdir(parents=True, exist_ok=True)
    for old in IMAGES.glob("*"):
        if old.is_file():
            old.unlink()
    samples = []
    base_data = {}
    for syn_id, kind, idx in BASE_SPECS:
        data = render_base(kind, idx)
        base_data[syn_id] = data
        im = data["image"]
        W, H = im.size
        rel = f"images/synthetic/{syn_id}.png"
        _save(im, ROOT / rel, "PNG")
        rec = make_record(syn_id, data, rel, W, H, doc_id=syn_id)
        samples.append(rec)
        print(f"{syn_id}: {W}x{H} lines={len(data['lines'])}", flush=True)

    for spec in STRESS_SPECS:
        base = spec["base"]
        data = base_data[base]
        bg = tuple(int(x) for x in data["image"].getpixel((2, 2)))
        rng = random.Random(SEED + 900 + int(spec["id"].rsplit("_", 1)[1]))
        im, used = apply_ops(data["image"], spec["ops"], data["layout"], bg, rng)
        W, H = im.size
        if "jpeg" in used:
            rel = f"images/synthetic/{spec['id']}.jpg"
            _save(im, ROOT / rel, "JPEG")
        else:
            rel = f"images/synthetic/{spec['id']}.png"
            _save(im, ROOT / rel, "PNG")
        rec = make_record(spec["id"], data, rel, W, H, stress_tags=spec["tags"], stress_of=base,
                          doc_id=base, extra_layout={"ops": used, "source_layout": data["layout"]})
        samples.append(rec)
        print(f"{spec['id']}: {W}x{H} stress_of={base} tags={spec['tags']}", flush=True)

    ids = [s["id"] for s in samples]
    assert len(ids) == len(set(ids)) == 24, len(ids)
    hs = [s["sha256"] for s in samples]
    assert len(hs) == len(set(hs)), "duplicate synthetic bytes"
    assert all(s["synthetic"] and not s["counts_toward_real"] for s in samples)
    assert all(s["split"] == "synthetic_stress" for s in samples)
    manifest = {
        "schema_version": "1.0",
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "generator": "make_synthetic.py",
        "seed": SEED,
        "note": "SYNTHETIC handwriting-like renders: NOT real handwriting, NOT counted toward the 100 real images; split='synthetic_stress' sits outside the real train/dev/test splits.",
        "license": SYN_SOURCE["license"],
        "fonts": FONT_PROVENANCE,
        "counts": {
            "total": len(samples),
            "clean": sum(1 for s in samples if not s["stress_tags"]),
            "stress_variants": sum(1 for s in samples if s["stress_tags"]),
            "by_doc_type": {k: sum(1 for s in samples if s["doc_type"] == k) for k in sorted({s["doc_type"] for s in samples})},
            "by_language": {k: sum(1 for s in samples if s["language"] == k) for k in sorted({s["language"] for s in samples})},
        },
        "samples": samples,
    }
    (ROOT / "manifest_synthetic.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=1), encoding="utf-8")
    print("TOTAL synthetic:", len(samples), manifest["counts"])


if __name__ == "__main__":
    main()
