# -*- coding: utf-8 -*-
"""Shared helpers for the Azin Proforma price-list extraction scripts.

No secrets, no network access.  The extractors work on the ORIGINAL PDFs kept
outside the repository (see docs/PRICE_SOURCES.md for URLs and SHA-256).
"""
from __future__ import annotations

import hashlib
import os
import re
from datetime import datetime, timezone

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DATA_DIR = os.path.join(REPO_ROOT, "backend", "wordpress-plugin", "data")

# Original PDFs are kept outside the repo (they are large and may be updated).
ORIGINALS_DIR = os.environ.get(
    "PRICING_ORIGINALS", r"C:\important_mohsen\_work\pricing\originals"
)

# ---------------------------------------------------------------------------
# Source files (verified SHA-256 of the downloaded originals)
# ---------------------------------------------------------------------------
SOURCES = {
    "azin": {
        "file": "azin-1405.09.21.pdf",
        "url": "https://pipe-tehran.ir/wp-content/uploads/2026/12/%D9%84%DB%8C%D8%B3%D8%AA-%D9%82%DB%8C%D9%85%D8%AA-%D8%A2%D8%B0%DB%8C%D9%86-1405.09.21_.pdf",
        "url_pretty": "https://pipe-tehran.ir/wp-content/uploads/2026/12/لیست-قیمت-آذین-1405.09.21_.pdf",
        "sha256": "68841d5978cbefe5f49127adc7f73cfacc3e7169ff5dc995f5aa511bf7370bb1",
        "pages": 5,
        "media_id": 27590,
        "wp_uploaded": "2026-12-13T13:28:30",
        "list_no": None,
        "source_date": "1405/09/21",
        "source_date_gregorian": "2026-12-12",
        "pdf_created": "2026-12-09T09:53:28+03:30",
        "publisher": "گیتی کالا ایرانیان (Gitkala)",
        "brand": "آذین لوله",
    },
    "newpipe": {
        "file": "newpipe-1405.08.13.pdf",
        "url": "https://pipe-tehran.ir/wp-content/uploads/2026/11/%D9%84%DB%8C%D8%B3%D8%AA-%D9%82%DB%8C%D9%85%D8%AA-%D9%86%DB%8C%D9%88%D9%BE%D8%A7%DB%8C%D9%BE-1405.08.13.pdf",
        "url_pretty": "https://pipe-tehran.ir/wp-content/uploads/2026/11/لیست-قیمت-نیوپایپ-1405.08.13.pdf",
        "sha256": "1bee35609762890d3c4d4cc7f6f2c82ed78f3c12a5ca36c3003db8c17b061e8c",
        "pages": 11,
        "media_id": 27245,
        "wp_uploaded": "2026-11-04T15:31:35",
        "list_no": None,
        "source_date": "1405/08/13",
        "source_date_gregorian": "2026-11-04",
        "pdf_created": "2026-11-03T16:19:55+03:30",
        "publisher": "گیتی کالا ایرانیان (Gitkala)",
        "brand": "نیوپایپ",
    },
    "iran-ettehad-new": {
        "file": "iran-ettehad-1405.09.18.pdf",
        "url": "https://pipe-tehran.ir/wp-content/uploads/2026/12/pricelist1405-09-18.pdf",
        "url_pretty": "https://pipe-tehran.ir/wp-content/uploads/2026/12/pricelist1405-09-18.pdf",
        "sha256": "64f3250d7e505a9ee3d0780dc68cc51b8684a8cee9658e77935697e293212f80",
        "pages": 2,
        "media_id": 27561,
        "wp_uploaded": "2026-12-09T15:11:41",
        "list_no": "PL1405-08",
        "source_date": "1405/09/18",
        "source_date_gregorian": "2026-12-09",
        "pdf_created": "2026-12-08T13:49:39+00:00",
        "publisher": "ایران اتصال آسیا (iranetesal.com)",
        "brand": "ایران اتصال",
    },
}

DIGITS = str.maketrans("۰۱۲۳۴۵۶۷۸۹٠١٢٣٤٥٦٧٨٩", "01234567890123456789")


def sha256_file(path: str) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def source_pdf(key: str, explicit_path: str | None = None) -> str:
    path = explicit_path or os.path.join(ORIGINALS_DIR, SOURCES[key]["file"])
    if not os.path.exists(path):
        raise SystemExit(
            f"Original PDF not found: {path}\n"
            f"Download it from {SOURCES[key]['url']} and place it there (or pass --pdf)."
        )
    got = sha256_file(path)
    want = SOURCES[key]["sha256"]
    if got != want:
        raise SystemExit(
            f"SHA-256 mismatch for {path}\n  expected {want}\n  got      {got}\n"
            "Refusing to extract from an unverified file."
        )
    return path


def clean_digits(s: str) -> str:
    return s.translate(DIGITS)


def parse_rial(s: str):
    """Parse a source price in Rial printed with thousands separators."""
    s = clean_digits(s).strip()
    if s in ("", "*", "-", "–", "—") or not re.fullmatch(r"[\d,٬\s]+", s):
        return None
    v = int(re.sub(r"[^\d]", "", s))
    return v


def rial_to_toman(rial: int, round_half_up: bool = False) -> int:
    """The source lists are in Rial (including 10% VAT); the API contract stores
    integer Tomans.  The Azin list prices are all multiples of 10 Rial (exact
    conversion).  A few Newpipe rows carry Rial prices that are not multiples of
    10 (they look like system-computed amounts); for those the caller may pass
    round_half_up=True to get the nearest Toman while keeping the exact printed
    Rial amount in ``listed_price_rial``."""
    if rial % 10 != 0:
        if not round_half_up:
            raise ValueError(f"Rial price {rial} is not a multiple of 10; refusing to round")
        return (rial + 5) // 10
    return rial // 10


def now_iso() -> str:
    return datetime.now(timezone.utc).isoformat(timespec="seconds")


def rtl_tokens(tokens):
    """Join visual-order (left-to-right) tokens into a readable RTL phrase.

    For pure Persian headings the PDF emits tokens in visual left-to-right
    order, i.e. the reverse of the reading order.  This helper reverses token
    order and keeps LTR runs (Latin / digits) internally ordered.
    """
    out = []
    for t in reversed(tokens):
        out.append(t)
    return " ".join(out)
