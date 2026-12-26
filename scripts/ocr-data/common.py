# -*- coding: utf-8 -*-
"""Shared helpers for the Azin Proforma V2 handwritten/printed-form OCR dataset.

No network, no secrets. Everything here is deterministic.
"""
from __future__ import annotations

import hashlib
import re
from pathlib import Path

# Persian (U+06F0..U+06F9) and Arabic-Indic (U+0660..U+0669) digits -> ASCII
DIGIT_TRANS = {ord(p): ord(str(i)) for i, p in enumerate("۰۱۲۳۴۵۶۷۸۹")}
DIGIT_TRANS.update({ord(p): ord(str(i)) for i, p in enumerate("٠١٢٣٤٥٦٧٨٩")})

NUMBER_RE = re.compile(r"[0-9۰-۹٠-٩]+(?:[.,٬٫][0-9۰-۹٠-٩]+)*")
THOUSANDS_RE = re.compile(r"^[0-9۰-۹٠-٩]{1,3}(?:[٬,][0-9۰-۹٠-٩]{3})+$|^[0-9۰-۹٠-٩]{1,3}(?:\.[0-9۰-۹٠-٩]{3})+$")
CURRENCY = r"(?:\$|€|£|¥|₹|₩|₺|﷼|IRR|USD|EUR|GBP|AED|TRY|SAR|ریال|تومان|Rial|Toman|dollars?|Dollars?)"
PRICE_PREFIX_RE = re.compile(CURRENCY + r"\s*([0-9۰-۹٠-٩]+(?:[.,٬٫][0-9۰-۹٠-٩]+)*)")
PRICE_SUFFIX_RE = re.compile(r"([0-9۰-۹٠-٩]+(?:[.,٬٫][0-9۰-۹٠-٩]+)*)\s*" + CURRENCY)
UNIT_RE = re.compile(
    r"(?<![A-Za-z])(?:kg|kgs|g|gr|gram|grams|mg|ml|l|litre|liter|liters|pcs|pc|ea|each|"
    r"box|boxes|pack|packs|carton|cartons|dozen|unit|units|hours?|days?|"
    r"USD|EUR|GBP|IRR|AED|TRY|SAR|dollars?|Rial|Toman)(?![A-Za-z])"
    r"|(?:کیلوگرم|کیلو|گرم|لیتر|متر|بسته|دستگاه|کارتن|جعبه|دسته|عدد|درصد|ریال|تومان|سال|ماه|روز|ساعت|دقیقه|نفر)"
    r"|[%٪]",
    re.IGNORECASE,
)
ALNUM_CODE_RE = re.compile(r"(?<![A-Za-z0-9])(?=[A-Za-z0-9\-/]*\d)(?=[A-Za-z0-9\-/]*[A-Za-z])[A-Za-z0-9][A-Za-z0-9\-/]{2,}(?![A-Za-z0-9])")
LONG_DIGIT_RE = re.compile(r"(?<![0-9۰-۹٠-٩])(?:[0-9۰-۹٠-٩][\s\-]?){5,}[0-9۰-۹٠-٩](?![0-9۰-۹٠-٩])")

EMAIL_RE = re.compile(r"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}")
URL_RE = re.compile(r"https?://|www\.[A-Za-z0-9]|t\.me/|instagram\.com|wa\.me", re.IGNORECASE)
# 10+ digit run allowing spaces/hyphens/parentheses: phone numbers, national IDs, card numbers
PHONE_RE = re.compile(r"(?:\d[\s\-()]*){10,}")


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def dedupe(seq):
    out, seen = [], set()
    for x in seq:
        if x not in seen:
            seen.add(x)
            out.append(x)
    return out


def privacy_flags(text: str):
    flags = []
    if EMAIL_RE.search(text or ""):
        flags.append("email_pattern")
    if URL_RE.search(text or ""):
        flags.append("url_pattern")
    if PHONE_RE.search(text or ""):
        flags.append("long_digit_run_10plus")
    return flags


def to_ascii_digits(s: str) -> str:
    return (s or "").translate(DIGIT_TRANS)


def numeric_fields(text: str, extra_prices=(), extra_codes=(), extra_units=()):
    """Programmatic numeric extraction used for the numeric GT slice.

    - gt_numbers: every numeric token as written (Persian/Arabic/Latin digits preserved).
    - gt_prices: tokens with a currency marker adjacent, thousands-grouped tokens, plus
      structured price fields supplied by the caller (CORD).
    - gt_codes: alphanumeric tokens containing digits, >=5-digit runs, plus structured
      code fields supplied by the caller (CORD).
    - gt_units: unit / currency / percent tokens as written, plus structured units.

    These are label-derived heuristics only; see GROUND_TRUTH.md. No semantic
    "price" claim is made beyond the stated regex/structured rules.
    """
    text = text or ""
    numbers = [m.group(0) for m in NUMBER_RE.finditer(text)]

    prices = []
    for m in PRICE_PREFIX_RE.finditer(text):
        prices.append(m.group(1))
    for m in PRICE_SUFFIX_RE.finditer(text):
        prices.append(m.group(1))
    for n in numbers:
        if THOUSANDS_RE.match(n):
            prices.append(n)

    codes = []
    for m in ALNUM_CODE_RE.finditer(text):
        codes.append(m.group(0))
    for m in LONG_DIGIT_RE.finditer(text):
        codes.append(re.sub(r"\s+", "", m.group(0)))

    units = [m.group(0) for m in UNIT_RE.finditer(text)]

    return {
        "gt_numbers": dedupe(numbers),
        "gt_prices": dedupe(list(extra_prices) + prices),
        "gt_codes": dedupe(list(extra_codes) + codes),
        "gt_units": dedupe(list(extra_units) + units),
    }


def image_metrics(path: Path):
    """Grayscale mean/contrast + variance-of-Laplacian sharpness (numpy only)."""
    import numpy as np
    from PIL import Image

    im = Image.open(path)
    w, h = im.size
    g = im.convert("L")
    scale = min(1.0, 512.0 / max(w, h))
    if scale < 1.0:
        g = g.resize((max(1, int(w * scale)), max(1, int(h * scale))), Image.BILINEAR)
    a = np.asarray(g, dtype=np.float32)
    mean = float(a.mean())
    contrast = float(a.std())
    if a.shape[0] >= 3 and a.shape[1] >= 3:
        lap = (
            -4.0 * a[1:-1, 1:-1]
            + a[:-2, 1:-1]
            + a[2:, 1:-1]
            + a[1:-1, :-2]
            + a[1:-1, 2:]
        )
        sharpness = float(lap.var())
    else:
        sharpness = 0.0
    return {
        "width": w,
        "height": h,
        "mean_luma": round(mean, 2),
        "contrast_std": round(contrast, 2),
        "sharpness_lapvar": round(sharpness, 2),
    }


def quality_label(metrics, min_side, synthetic=False, stress=False):
    """Heuristic bucket; not a human quality rating. Thresholds documented in docs."""
    if synthetic:
        return "degraded" if stress else "clean"
    if min_side < 40:
        return "tiny_digit_crop"
    sharp = metrics["sharpness_lapvar"]
    contrast = metrics["contrast_std"]
    if sharp >= 150 and contrast >= 30:
        return "high"
    if sharp >= 40 and contrast >= 15:
        return "medium"
    return "low"


def write_manifest_csv(samples, path: Path):
    """Flat CSV convenience view; list fields are JSON-encoded strings."""
    import csv
    import json

    cols = [
        "id", "source", "dataset", "license", "language", "script", "doc_type",
        "layout", "style", "handwritten", "synthetic", "split", "source_split",
        "doc_id", "image_path", "width", "height", "sha256", "quality",
        "gt_text", "gt_numbers", "gt_prices", "gt_codes", "gt_units",
        "gt_source", "review", "human_review", "counts_toward_real",
        "benchmark_group", "stress_tags", "license_note", "dataset_revision",
    ]
    with open(path, "w", encoding="utf-8", newline="") as f:
        w = csv.writer(f)
        w.writerow(cols)
        for s in samples:
            row = []
            for c in cols:
                v = s.get(c, "")
                if isinstance(v, (list, dict)):
                    v = json.dumps(v, ensure_ascii=False)
                elif isinstance(v, bool):
                    v = "true" if v else "false"
                row.append(v)
            w.writerow(row)
