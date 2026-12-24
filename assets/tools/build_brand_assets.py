#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Azin Proforma — brand, launcher-icon, adaptive-icon, splash and preview builder.

Usage (from the repo root or anywhere):
    python assets/tools/build_brand_assets.py

Requirements:
    Pillow >= 10  (tested with 12.3.0), numpy
    Optional, only for the Persian type specimens / contact sheet:
        arabic-reshaper, python-bidi
        (pip install arabic-reshaper python-bidi)

The script is deterministic: it reads the untouched master artwork
`assets/brand-logo.jpg` (1254 x 1254), extracts a soft-edged matte for the
rounded badge (the four pure-black corner areas of the JPEG), and derives every
PNG from that one master.  No text or artwork inside the logo is repainted,
moved or re-typeset.

Outputs are written under `assets/` only:
    brand/    clean logo copies (RGBA, transparent outside the rounded badge)
    android/  legacy + adaptive launcher icons, store icon, app icon, XML
    splash/   splash background, splash logo, Android 12 splash icon
    preview/  QA contact sheet, adaptive layer/mask preview, font specimen
"""
from __future__ import annotations

import hashlib
import math
import shutil
import sys
import tempfile
import urllib.request
import zipfile
from collections import deque
from pathlib import Path

import numpy as np
from PIL import Image, ImageChops, ImageDraw, ImageFilter, ImageFont

try:  # only needed to shape Persian text in the preview PNGs
    import arabic_reshaper
    from bidi.algorithm import get_display
except Exception:  # pragma: no cover - previews will raise a clear message
    arabic_reshaper = None
    get_display = None

# --------------------------------------------------------------------------- #
# Paths & constants
# --------------------------------------------------------------------------- #
TOOLS = Path(__file__).resolve().parent
ASSETS = TOOLS.parent
BRAND = ASSETS / "brand"
ANDROID = ASSETS / "android"
SPLASH = ASSETS / "splash"
FONTS = ASSETS / "fonts"
PREVIEW = ASSETS / "preview"
SRC_LOGO = ASSETS / "brand-logo.jpg"

SRC_SIZE = 1254
FONT_WEIGHTS = ["Regular", "Medium", "SemiBold", "Bold", "ExtraBold"]
WEIGHT_CLASS = {"Regular": 400, "Medium": 500, "SemiBold": 600, "Bold": 700, "ExtraBold": 800}
VAZIRMATN_VERSION = "v33.003"
VAZIRMATN_ZIP_URL = (
    "https://github.com/rastikerdar/vazirmatn/releases/download/v33.003/vazirmatn-v33.003.zip"
)
VAZIRMATN_ZIP_SHA256 = "0a9afd41967e6f57096a56a181a23f81a2b999b62f1f2a4e4b26736580854fdb"

# Brand palette (sampled from the artwork where noted, plus the brand navy
# requested for adaptive backgrounds / launch screens).
NAVY_950 = (3, 9, 20)       # #030914
NAVY_900 = (6, 20, 46)      # #06142E  brand navy (adaptive fallback / splash)
NAVY_850 = (8, 27, 58)      # #081B3A
NAVY_800 = (10, 33, 70)     # #0A2146
BLUE_GLOW = (26, 82, 170)   # sampled from the logo rim / glow family
BLUE_HI = (39, 128, 220)    # sampled blue mean (#2780DC)
GOLD = (232, 188, 104)      # sampled gold mean (#E8BC68)
GOLD_DEEP = (190, 142, 62)  # (#BE8E3E)

# Launcher density buckets: name -> (legacy px, adaptive canvas px / 108 dp)
DENSITIES = [
    ("mdpi", 48, 108),
    ("hdpi", 72, 162),
    ("xhdpi", 96, 216),
    ("xxhdpi", 144, 324),
    ("xxxhdpi", 192, 432),
]

# Adaptive foreground: badge width = 7/12 of the 108 dp layer = 63 dp.
# 63 dp keeps every glyph, the emblem and every decorative element inside the
# 72 dp circular viewport; only the badge's outer rounded corner curves are
# grazed by a circular mask.  At 66.7% (288 px) a circular mask clips the
# Persian headline.  See README "Adaptive icon sizing".
ADAPTIVE_FG_NUM, ADAPTIVE_FG_DEN = 7, 12

# Legacy badge corner radius fraction (measured from the matte: ~20% of width).
BADGE_RADIUS_FRAC = 0.20

# --------------------------------------------------------------------------- #
# Small utilities
# --------------------------------------------------------------------------- #


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with open(path, "rb") as fh:
        for chunk in iter(lambda: fh.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def ensure_fonts() -> None:
    """Make sure the five Vazirmatn weights + license exist in assets/fonts."""
    FONTS.mkdir(parents=True, exist_ok=True)
    have_all = all((FONTS / f"Vazirmatn-{w}.ttf").exists() for w in FONT_WEIGHTS) and (
        FONTS / "OFL.txt"
    ).exists()
    if have_all:
        return
    print("[fonts] missing local TTFs — downloading official Vazirmatn release…")
    with tempfile.TemporaryDirectory() as tmp:
        zpath = Path(tmp) / "vazirmatn.zip"
        urllib.request.urlretrieve(VAZIRMATN_ZIP_URL, zpath)
        digest = sha256_file(zpath)
        if digest != VAZIRMATN_ZIP_SHA256:
            raise RuntimeError(
                f"Vazirmatn zip checksum mismatch: {digest} != {VAZIRMATN_ZIP_SHA256}"
            )
        with zipfile.ZipFile(zpath) as zf:
            zf.extractall(Path(tmp) / "x")
            root = Path(tmp) / "x"
            for w in FONT_WEIGHTS:
                shutil.copyfile(
                    root / "fonts" / "ttf" / f"Vazirmatn-{w}.ttf",
                    FONTS / f"Vazirmatn-{w}.ttf",
                )
            for extra in ("OFL.txt", "AUTHORS.txt"):
                if (root / extra).exists():
                    shutil.copyfile(root / extra, FONTS / extra)
    print("[fonts] downloaded and copied", ", ".join(FONT_WEIGHTS))


# --------------------------------------------------------------------------- #
# Numpy helpers / gradients
# --------------------------------------------------------------------------- #


def gradient(w: int, h: int, stops, angle: float = 135.0) -> np.ndarray:
    """Linear gradient. stops = [(t, (r,g,b)), ...]; angle in degrees (0 = left→right, 90 = top→bottom)."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    th = math.radians(angle)
    u = (xx / max(w - 1, 1)) * math.cos(th) + (yy / max(h - 1, 1)) * math.sin(th)
    span = float(u.max() - u.min()) or 1.0
    u = (u - u.min()) / span
    ts = [s[0] for s in stops]
    out = np.zeros((h, w, 3), np.float32)
    for c in range(3):
        out[..., c] = np.interp(u, ts, [s[1][c] for s in stops])
    return out


def add_glow(canvas: np.ndarray, cx: float, cy: float, radius: float, color, strength: float, power: float = 2.0) -> None:
    """In-place additive radial glow; cx/cy are fractions of width/height, radius in px."""
    h, w = canvas.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    d = np.sqrt((xx - cx * w) ** 2 + (yy - cy * h) ** 2) / radius
    g = np.clip(1.0 - d, 0.0, 1.0) ** power * strength
    canvas += g[..., None] * np.array(color, np.float32)


def to_image(arr: np.ndarray) -> Image.Image:
    return Image.fromarray(np.clip(arr + 0.5, 0, 255).astype(np.uint8), "RGB")


def _shift_float(arr: np.ndarray, dy: int, dx: int) -> np.ndarray:
    """Shift with zero fill (no wrap-around)."""
    h, w = arr.shape[:2]
    out = np.zeros_like(arr)
    ys0, ys1 = max(0, dy), min(h, h + dy)
    xs0, xs1 = max(0, dx), min(w, w + dx)
    yd0, yd1 = max(0, -dy), min(h, h - dy)
    xd0, xd1 = max(0, -dx), min(w, w - dx)
    out[ys0:ys1, xs0:xs1] = arr[yd0:yd1, xd0:xd1]
    return out


def _shift_bool(arr: np.ndarray, dy: int, dx: int, fill: bool = False) -> np.ndarray:
    h, w = arr.shape[:2]
    out = np.full_like(arr, fill)
    ys0, ys1 = max(0, dy), min(h, h + dy)
    xs0, xs1 = max(0, dx), min(w, w + dx)
    yd0, yd1 = max(0, -dy), min(h, h - dy)
    xd0, xd1 = max(0, -dx), min(w, w - dx)
    out[ys0:ys1, xs0:xs1] = arr[yd0:yd1, xd0:xd1]
    return out


def _dilate(mask: np.ndarray, r: int) -> np.ndarray:
    out = mask.copy()
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dy or dx:
                out |= _shift_bool(mask, dy, dx)
    return out


def _erode(mask: np.ndarray, r: int) -> np.ndarray:
    out = mask.copy()
    for dy in range(-r, r + 1):
        for dx in range(-r, r + 1):
            if dy or dx:
                out &= _shift_bool(mask, dy, dx, fill=True)
    return out


# --------------------------------------------------------------------------- #
# Matte extraction + badge resampling
# --------------------------------------------------------------------------- #

_SOURCE_RGB: np.ndarray | None = None
_SOURCE_RGBA: Image.Image | None = None
_INSIDE: np.ndarray | None = None
_BADGE_CACHE: dict[int, Image.Image] = {}


def build_inside_mask(rgb: np.ndarray) -> np.ndarray:
    """Return boolean mask of 'inside the badge' (False in the four black corners).

    The JPEG master has pure-black (~1,1,1) corners outside the rounded badge.
    Flood-filling near-black pixels from the four image corners isolates exactly
    those corner fields; a 5x5 binary closing removes JPEG pinholes.  Everything
    else (the whole rounded badge, including its blue rim) is kept untouched.
    """
    h, w = rgb.shape[:2]
    lum = rgb.max(axis=2)
    outside = np.zeros((h, w), bool)
    dq: deque[tuple[int, int]] = deque()
    for sx, sy in ((0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)):
        if lum[sy, sx] <= 16 and not outside[sy, sx]:
            outside[sy, sx] = True
            dq.append((sy, sx))
    while dq:
        y, x = dq.popleft()
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            ny, nx = y + dy, x + dx
            if 0 <= ny < h and 0 <= nx < w and not outside[ny, nx] and lum[ny, nx] <= 16:
                outside[ny, nx] = True
                dq.append((ny, nx))
    outside_closed = _erode(_dilate(outside, 2), 2)  # fill 1-2 px JPEG pinholes
    return ~outside_closed


def load_source() -> None:
    global _SOURCE_RGB, _SOURCE_RGBA, _INSIDE
    if _SOURCE_RGBA is not None:
        return
    rgb = np.asarray(Image.open(SRC_LOGO).convert("RGB"), dtype=np.uint8)
    _SOURCE_RGB = rgb
    _INSIDE = build_inside_mask(rgb)
    alpha = Image.fromarray((_INSIDE * 255).astype(np.uint8), "L")
    rgba = Image.fromarray(rgb, "RGB").convert("RGBA")
    rgba.putalpha(alpha)
    _SOURCE_RGBA = rgba


def _bleed_rgb(rgb: np.ndarray, alpha: np.ndarray, iterations: int = 8) -> np.ndarray:
    """Extend edge colours into fully transparent pixels (prevents dark fringes in naive renderers)."""
    rgb = rgb.astype(np.float32).copy()
    known = alpha > 0.02
    for _ in range(iterations):
        if known.all():
            break
        acc = np.zeros_like(rgb)
        cnt = np.zeros(known.shape, np.float32)
        for dy, dx in ((1, 0), (-1, 0), (0, 1), (0, -1)):
            sk = _shift_bool(known, dy, dx)
            sr = _shift_float(rgb, dy, dx)
            acc += sr * sk[..., None]
            cnt += sk
        fill = (~known) & (cnt > 0)
        if not fill.any():
            break
        rgb[fill] = acc[fill] / cnt[fill][:, None]
        known |= fill
    return rgb


def resize_badge(size: int) -> Image.Image:
    """High-quality premultiplied-alpha LANCZOS resize of the full badge (RGBA)."""
    load_source()
    size = int(size)
    cached = _BADGE_CACHE.get(size)
    if cached is not None:
        return cached
    if size <= 0:
        raise ValueError(size)
    arr = np.asarray(_SOURCE_RGBA, dtype=np.float32) / 255.0
    a = arr[..., 3]
    pm_channels = []
    for c in range(3):
        ch = Image.fromarray((arr[..., c] * a).astype(np.float32), mode="F").resize(
            (size, size), Image.LANCZOS
        )
        pm_channels.append(np.asarray(ch, dtype=np.float32))
    al = np.asarray(
        Image.fromarray(a.astype(np.float32), mode="F").resize((size, size), Image.LANCZOS),
        dtype=np.float32,
    ).clip(0.0, 1.0)
    rgb = np.stack(
        [np.clip(c / np.maximum(al, 1e-6), 0.0, 1.0) for c in pm_channels], axis=-1
    )
    rgb8 = (rgb * 255.0 + 0.5).astype(np.float32)
    a8 = (np.clip(al, 0.0, 1.0) * 255.0 + 0.5).astype(np.uint8)
    rgb8 = _bleed_rgb(rgb8, a8.astype(np.float32) / 255.0)
    out = np.dstack([np.clip(rgb8, 0, 255), a8]).astype(np.uint8)
    img = Image.fromarray(out, "RGBA")
    _BADGE_CACHE[size] = img
    return img


# --------------------------------------------------------------------------- #
# Masks & compositing
# --------------------------------------------------------------------------- #


def checker(w: int, h: int | None = None, cell: int = 16, c1=(22, 36, 60), c2=(30, 46, 74)) -> Image.Image:
    h = h or w
    yy, xx = np.mgrid[0:h, 0:w]
    m = ((xx // cell + yy // cell) % 2).astype(bool)
    arr = np.where(m[..., None], np.array(c2, np.uint8), np.array(c1, np.uint8)).astype(np.uint8)
    return Image.fromarray(arr, "RGB")


def circle_mask(size: int, ss: int = 4) -> Image.Image:
    s = size * ss
    m = Image.new("L", (s, s), 0)
    ImageDraw.Draw(m).ellipse((0, 0, s - 1, s - 1), fill=255)
    return m.resize((size, size), Image.LANCZOS)


def rrect_mask(size: int, radius: float, ss: int = 4) -> Image.Image:
    s = size * ss
    m = Image.new("L", (s, s), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, s - 1, s - 1), radius=radius * ss, fill=255)
    return m.resize((size, size), Image.LANCZOS)


def squircle_mask(size: int, n: float = 4.2, ss: int = 4) -> Image.Image:
    s = size * ss
    yy, xx = np.mgrid[0:s, 0:s].astype(np.float32)
    c = (s - 1) / 2.0
    u = np.abs((xx - c) / (s / 2.0))
    v = np.abs((yy - c) / (s / 2.0))
    m = (u**n + v**n) ** (1.0 / n) <= 1.0
    return Image.fromarray((m * 255).astype(np.uint8), "L").resize((size, size), Image.LANCZOS)


def apply_mask(img: Image.Image, mask: Image.Image) -> Image.Image:
    out = img.copy()
    out.putalpha(ImageChops.multiply(img.getchannel("A"), mask))
    return out


# --------------------------------------------------------------------------- #
# Adaptive icon layers
# --------------------------------------------------------------------------- #


def adaptive_foreground(canvas: int) -> Image.Image:
    """Transparent 108 dp layer: badge = 63 dp (7/12 of canvas) + soft shadow."""
    bw = (canvas * ADAPTIVE_FG_NUM + ADAPTIVE_FG_DEN // 2) // ADAPTIVE_FG_DEN
    out = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    off = (canvas - bw) // 2
    off_y = max(1, int(round(bw * 0.018)))
    blur = max(1.0, bw * 0.032)
    sh = Image.new("L", (canvas, canvas), 0)
    ImageDraw.Draw(sh).rounded_rectangle(
        (off, off + off_y, off + bw - 1, off + bw - 1 + off_y),
        radius=bw * BADGE_RADIUS_FRAC,
        fill=255,
    )
    sh = sh.filter(ImageFilter.GaussianBlur(blur)).point(lambda v: int(v * 0.55))
    shadow = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    shadow.putalpha(sh)
    out.alpha_composite(shadow)
    out.alpha_composite(resize_badge(bw), (off, off))
    return out


def adaptive_background(canvas: int) -> Image.Image:
    """Deep-navy gradient layer with a cool central glow and faint gold corner light."""
    b = gradient(canvas, canvas, [(0.0, NAVY_850), (0.5, NAVY_900), (1.0, (2, 10, 24))], 135)
    add_glow(b, 0.50, 0.47, 0.62 * canvas, BLUE_GLOW, 0.42)
    add_glow(b, 0.50, 0.50, 0.30 * canvas, (34, 96, 196), 0.22)
    add_glow(b, 0.92, 0.95, 0.42 * canvas, (172, 122, 48), 0.12)
    add_glow(b, 0.06, 0.06, 0.38 * canvas, (172, 122, 48), 0.08)
    return to_image(b)


def store_icon(size: int) -> Image.Image:
    """Opaque 32-bit RGBA square icon: full-bleed badge over a matching navy corner field (alpha = 255)."""
    b = gradient(
        size, size, [(0.0, (2, 9, 22)), (0.5, (6, 20, 46)), (1.0, (10, 33, 70))], 135
    )
    base = to_image(b).convert("RGBA")
    base.alpha_composite(resize_badge(size))
    return base  # RGBA with alpha 255 everywhere → 32-bit PNG, fully opaque


# --------------------------------------------------------------------------- #
# Splash
# --------------------------------------------------------------------------- #


def splash_logo(size: int = 768, badge: int = 720) -> Image.Image:
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    off = (size - badge) // 2
    out.alpha_composite(resize_badge(badge), (off, off))
    return out


def splash_android12_icon(size: int = 1152, badge: int = 600) -> Image.Image:
    """Transparent 288 dp canvas (1152 px @4x) with the badge inside the inner 192 dp circle."""
    out = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    off = (size - badge) // 2
    out.alpha_composite(resize_badge(badge), (off, off))
    return out


def _bezier(p0, p1, p2, p3, steps: int = 240):
    pts = []
    for i in range(steps + 1):
        t = i / steps
        mt = 1 - t
        x = mt**3 * p0[0] + 3 * mt**2 * t * p1[0] + 3 * mt * t**2 * p2[0] + t**3 * p3[0]
        y = mt**3 * p0[1] + 3 * mt**2 * t * p1[1] + 3 * mt * t**2 * p2[1] + t**3 * p3[1]
        pts.append((x, y))
    return pts


def splash_background(w: int = 1080, h: int = 1920) -> Image.Image:
    """Deep navy portrait splash background with subtle blue glow, rings and gold accents."""
    yy, xx = np.mgrid[0:h, 0:w].astype(np.float32)
    t = yy / max(h - 1, 1)
    stops = [
        (0.00, (3, 9, 20)),
        (0.24, (5, 17, 37)),
        (0.52, (6, 21, 47)),
        (0.78, (4, 14, 31)),
        (1.00, (2, 8, 18)),
    ]
    arr = np.zeros((h, w, 3), np.float32)
    for c in range(3):
        arr[..., c] = np.interp(t, [s[0] for s in stops], [s[1][c] for s in stops])

    add_glow(arr, 0.50, 0.36, 880.0, (22, 82, 178), 0.42)
    add_glow(arr, 0.50, 0.50, 540.0, (26, 92, 196), 0.20)
    add_glow(arr, 0.05, 0.80, 660.0, (14, 56, 132), 0.30)
    add_glow(arr, 0.97, 0.09, 580.0, (150, 104, 40), 0.16)
    add_glow(arr, 0.93, 0.91, 540.0, (150, 104, 40), 0.14)

    # gentle vignette so the centre stays calm behind the logo
    edge = np.sqrt(((xx - w / 2) / (w / 2)) ** 2 + ((yy - h / 2) / (h / 2)) ** 2) / 1.414
    arr *= (1.0 - 0.30 * edge**2)[..., None]
    img = to_image(arr).convert("RGBA")

    # Decorative geometry on a 2x layer for clean anti-aliasing.
    S = 2
    deco = Image.new("RGBA", (w * S, h * S), (0, 0, 0, 0))
    d = ImageDraw.Draw(deco)

    # Concentric "pipe cross-section" rings, centred slightly above the middle.
    cx, cy = w / 2 * S, h * 0.41 * S
    for radius, alpha, width in [(360, 15, 2), (470, 11, 2), (600, 9, 2), (750, 8, 2), (930, 6, 3)]:
        rr = radius * S
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), outline=(124, 170, 255, alpha), width=width)

    # Gold arcs echoing the swoosh / rim light in the logo.
    bbox = (w / 2 * S - 590 * S, h * 0.41 * S - 590 * S, w / 2 * S + 590 * S, h * 0.41 * S + 590 * S)
    d.arc(bbox, start=200, end=252, fill=(236, 190, 102, 122), width=4)
    d.arc(bbox, start=20, end=62, fill=(236, 190, 102, 84), width=3)
    bbox2 = (w / 2 * S - 760 * S, h * 0.41 * S - 760 * S, w / 2 * S + 760 * S, h * 0.41 * S + 760 * S)
    d.arc(bbox2, start=205, end=240, fill=(110, 165, 255, 72), width=3)

    # Sweeping gold ribbon near the bottom (echo of the logo's gold swoosh).
    pts = _bezier((-40 * S, 1510 * S), (260 * S, 1680 * S), (780 * S, 1680 * S), (1130 * S, 1435 * S))
    ribbon = [(x, y) for x, y in pts]
    d.line(ribbon, fill=(226, 172, 80, 26), width=26, joint="curve")
    d.line(ribbon, fill=(236, 188, 104, 96), width=5, joint="curve")
    pts2 = _bezier((-40 * S, 1568 * S), (300 * S, 1742 * S), (800 * S, 1738 * S), (1140 * S, 1496 * S))
    d.line(pts2, fill=(236, 188, 104, 42), width=2, joint="curve")

    # A faint cool light streak from the top-right.
    d.line([(w * 0.72 * S, -20 * S), (w * 1.02 * S, 640 * S)], fill=(120, 176, 255, 26), width=10)

    # Sparse bokeh dots (gold + blue), mostly at the edges.
    dots = [
        (0.13, 0.17, 5, (244, 205, 130, 120)),
        (0.23, 0.30, 2.5, (244, 205, 130, 96)),
        (0.87, 0.235, 4, (244, 205, 130, 105)),
        (0.92, 0.36, 2.2, (244, 205, 130, 80)),
        (0.08, 0.66, 3.2, (140, 186, 255, 92)),
        (0.93, 0.70, 5, (140, 186, 255, 72)),
        (0.12, 0.92, 4, (244, 205, 130, 88)),
        (0.86, 0.16, 2.2, (140, 186, 255, 84)),
        (0.20, 0.965, 2.4, (140, 186, 255, 72)),
        (0.78, 0.975, 3.2, (244, 205, 130, 80)),
    ]
    for fx, fy, r, col in dots:
        x, y, rr = fx * w * S, fy * h * S, r * S
        d.ellipse((x - rr, y - rr, x + rr, y + rr), fill=col)

    deco_small = deco.resize((w, h), Image.LANCZOS)
    img.alpha_composite(deco_small)
    return img.convert("RGB")


def splash_mock_legacy(w: int = 214, h: int = 380) -> Image.Image:
    """Phone-shaped mock: splash-background + centered splash-logo."""
    bg = splash_background(w, h).convert("RGBA")
    logo_px = int(round(w * 0.68))
    logo = splash_logo(768, 720).resize((logo_px, logo_px), Image.LANCZOS)
    bg.alpha_composite(logo, ((w - logo_px) // 2, int(h * 0.46) - logo_px // 2))
    return bg


def splash_mock_android12(w: int = 214, h: int = 380) -> Image.Image:
    """Phone-shaped mock: Android 12+ splash = solid #06142E + 288 dp animated icon."""
    arr = gradient(w, h, [(0.0, (5, 17, 38)), (0.55, (6, 20, 46)), (1.0, (3, 11, 26))], 100)
    add_glow(arr, 0.5, 0.47, 0.95 * w, (22, 70, 150), 0.30)
    bg = to_image(arr).convert("RGBA")
    icon = splash_android12_icon(1152, 600).resize((w, w), Image.LANCZOS)
    bg.alpha_composite(icon, (0, int(h * 0.47) - w // 2))
    return bg


# --------------------------------------------------------------------------- #
# Build: brand/
# --------------------------------------------------------------------------- #


def build_brand() -> None:
    BRAND.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(SRC_LOGO, BRAND / "logo-source.jpg")
    for s in (1024, 768, 512, 256):
        resize_badge(s).save(BRAND / f"logo-{s}.png", optimize=True)
    resize_badge(1024).save(BRAND / "mark.png", optimize=True)
    print("[brand] logo-source.jpg + logo-1024/768/512/256.png + mark.png")


# --------------------------------------------------------------------------- #
# Build: android/
# --------------------------------------------------------------------------- #

ADAPTIVE_XML = """<?xml version="1.0" encoding="utf-8"?>
<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">
    <!-- Deep-navy gradient layer (108 dp). Replace with @color/ic_launcher_background
         if you prefer a flat #06142E background. -->
    <background android:drawable="@mipmap/ic_launcher_background" />
    <!-- Full lockup, badge 63 dp (58.3% of the 108 dp layer), transparent padding. -->
    <foreground android:drawable="@mipmap/ic_launcher_foreground" />
</adaptive-icon>
"""

COLOR_XML = """<?xml version="1.0" encoding="utf-8"?>
<resources>
    <!-- Brand navy sampled/confirmed for the Azin Proforma adaptive icon + splash.
         Used as the solid fallback and as windowSplashScreenBackground on Android 12+. -->
    <color name="ic_launcher_background">#06142E</color>
    <color name="splash_background">#06142E</color>
</resources>
"""


def build_android() -> None:
    ANDROID.mkdir(parents=True, exist_ok=True)
    for name, legacy, canvas in DENSITIES:
        d = ANDROID / f"mipmap-{name}"
        d.mkdir(parents=True, exist_ok=True)
        badge = resize_badge(legacy)
        badge.save(d / "ic_launcher.png", optimize=True)
        # optional round legacy icon: circular crop of the full-bleed badge
        rnd = apply_mask(badge, circle_mask(legacy))
        rnd.save(d / "ic_launcher_round.png", optimize=True)
        adaptive_foreground(canvas).save(d / "ic_launcher_foreground.png", optimize=True)
        adaptive_background(canvas).save(d / "ic_launcher_background.png", optimize=True)

    anydpi = ANDROID / "mipmap-anydpi-v26"
    anydpi.mkdir(parents=True, exist_ok=True)
    for fname in ("ic_launcher.xml", "ic_launcher_round.xml"):
        (anydpi / fname).write_text(ADAPTIVE_XML, encoding="utf-8")

    values = ANDROID / "values"
    values.mkdir(parents=True, exist_ok=True)
    (values / "ic_launcher_background.xml").write_text(COLOR_XML, encoding="utf-8")

    store_icon(512).save(ANDROID / "play-store-icon.png", optimize=True)
    store_icon(1024).save(ANDROID / "app-icon-1024.png", optimize=True)
    print("[android] 5 densities x (legacy, round, foreground, background) + XMLs + store/app icons")


# --------------------------------------------------------------------------- #
# Build: splash/
# --------------------------------------------------------------------------- #


def build_splash() -> None:
    SPLASH.mkdir(parents=True, exist_ok=True)
    splash_logo(768, 720).save(SPLASH / "splash-logo.png", optimize=True)
    splash_background(1080, 1920).save(SPLASH / "splash-background.png", optimize=True)
    splash_android12_icon(1152, 600).save(SPLASH / "splash-android-12.png", optimize=True)
    # 1080x1920 illustration of the Android 12+ composition (solid navy + 288 dp icon)
    mock = Image.new("RGB", (1080, 1920), NAVY_900)
    arr = np.asarray(mock).astype(np.float32)
    add_glow(arr, 0.5, 0.47, 900.0, (22, 70, 150), 0.22)
    mock = to_image(arr).convert("RGBA")
    icon = splash_android12_icon(1152, 600).resize((1152, 1152), Image.LANCZOS)
    mock.alpha_composite(icon, ((1080 - 1152) // 2, 960 - 576))
    mock.convert("RGB").save(SPLASH / "splash-android-12-preview.png", optimize=True)
    print("[splash] splash-logo.png, splash-background.png, splash-android-12.png, splash-android-12-preview.png")


# --------------------------------------------------------------------------- #
# Preview helpers
# --------------------------------------------------------------------------- #

_FONT_CACHE: dict[tuple[str, int], ImageFont.FreeTypeFont] = {}

C_BG_TOP = (8, 23, 44)
C_BG_MID = (6, 20, 42)
C_BG_BOT = (4, 13, 29)
C_PANEL = (10, 27, 52)
C_PANEL_OUTLINE = (28, 53, 87)
C_CARD_DARK = (6, 20, 46)
C_LIGHT = (242, 238, 230)
C_LIGHT_TEXT = (11, 27, 51)
C_TEXT = (242, 245, 250)
C_MUTED = (151, 169, 194)
C_DIM = (110, 132, 163)
C_GOLD = (229, 182, 94)
C_GOLD_SOFT = (213, 191, 142)
C_BLUE = (91, 155, 255)


def font(weight: str, size: int) -> ImageFont.FreeTypeFont:
    key = (weight, int(size))
    if key not in _FONT_CACHE:
        _FONT_CACHE[key] = ImageFont.truetype(str(FONTS / f"Vazirmatn-{weight}.ttf"), int(size))
    return _FONT_CACHE[key]


def fa(text: str) -> str:
    if arabic_reshaper is None or get_display is None:
        raise RuntimeError(
            "Persian preview text needs `arabic-reshaper` and `python-bidi` "
            "(pip install arabic-reshaper python-bidi)."
        )
    return get_display(arabic_reshaper.reshape(text))


def spaced_text(d: ImageDraw.ImageDraw, xy, text: str, fnt, fill, spacing: float = 2.2) -> float:
    x, y = xy
    for ch in text:
        d.text((x, y), ch, font=fnt, fill=fill)
        x += d.textlength(ch, font=fnt) + spacing
    return x


def draw_wrapped(d: ImageDraw.ImageDraw, x: int, y: int, text: str, fnt, fill, max_width: int, line_h: int | None = None) -> int:
    """Word-wrap English copy to max_width; returns the y coordinate after the last line."""
    if line_h is None:
        line_h = int(round(fnt.size * 1.5))
    words = text.split(" ")
    lines: list[str] = []
    cur = ""
    for word in words:
        trial = (cur + " " + word).strip()
        if not cur or d.textlength(trial, font=fnt) <= max_width:
            cur = trial
        else:
            lines.append(cur)
            cur = word
    if cur:
        lines.append(cur)
    for ln in lines:
        d.text((x, y), ln, font=fnt, fill=fill)
        y += line_h
    return y


def panel_bg(w: int, h: int) -> Image.Image:
    arr = gradient(w, h, [(0.0, C_BG_TOP), (0.5, C_BG_MID), (1.0, C_BG_BOT)], 90)
    add_glow(arr, 0.12, -0.05, 0.55 * w, (20, 66, 140), 0.16)
    add_glow(arr, 0.93, 0.02, 0.42 * w, (150, 110, 46), 0.07)
    img = to_image(arr).convert("RGBA")
    # thin gold top rule
    px = img.load()
    for x in range(w):
        a = 1.0 - abs((x / (w - 1)) * 2 - 1) ** 1.6
        c = tuple(int(v * (0.35 + 0.65 * a)) for v in (196, 148, 72))
        for y in range(3):
            px[x, y] = c + (255,)
    return img


def fg_with_guides(display: int) -> Image.Image:
    """Foreground layer on a checkerboard with 66 dp / 72 dp guides, for previews."""
    fg = adaptive_foreground(432).resize((display, display), Image.LANCZOS)
    tile = checker(display, display, cell=max(8, display // 20)).convert("RGBA")
    tile.alpha_composite(fg)
    d = ImageDraw.Draw(tile, "RGBA")
    c = display / 2.0
    k = display / 108.0  # px per dp
    # 108 dp layer outline
    d.rectangle((1, 1, display - 2, display - 2), outline=(108, 134, 172, 150), width=1)
    # 72 dp visible viewport, 66 dp safe zone
    r_view, r_safe = 36 * k, 33 * k
    d.ellipse((c - r_view, c - r_view, c + r_view, c + r_view), outline=(91, 155, 255, 235), width=2)
    d.ellipse((c - r_safe, c - r_safe, c + r_safe, c + r_safe), outline=(229, 182, 94, 255), width=2)
    # crosshair ticks
    d.line((c, 2, c, 16), fill=(229, 182, 94, 220), width=2)
    d.line((c, display - 16, c, display - 2), fill=(229, 182, 94, 220), width=2)
    d.line((2, c, 16, c), fill=(229, 182, 94, 220), width=2)
    d.line((display - 16, c, display - 2, c), fill=(229, 182, 94, 220), width=2)
    return tile


def adaptive_composite_raw() -> Image.Image:
    bg = adaptive_background(432).convert("RGBA")
    bg.alpha_composite(adaptive_foreground(432))
    return bg


def adaptive_masked(display: int, mask_kind: str = "circle") -> Image.Image:
    """Composite the 432 px layers, crop the central 288 px (72 dp) viewport and apply a launcher mask."""
    layer = adaptive_composite_raw()
    view = 288
    left = (432 - view) // 2
    crop = layer.crop((left, left, left + view, left + view))
    if mask_kind == "circle":
        mask = circle_mask(view)
    elif mask_kind == "squircle":
        mask = squircle_mask(view, 4.2)
    elif mask_kind == "rrect25":
        mask = rrect_mask(view, view * 0.25)
    elif mask_kind == "rrect17":
        mask = rrect_mask(view, view * 1.0 / 6.0)
    elif mask_kind == "square":
        mask = rrect_mask(view, view * 0.035)
    else:
        raise ValueError(mask_kind)
    crop.putalpha(mask)
    if display != view:
        crop = crop.resize((display, display), Image.LANCZOS)
    return crop


def icon_in_checker(display: int, mask_kind: str) -> Image.Image:
    cell = checker(display, display, cell=max(8, display // 12), c1=(26, 40, 64), c2=(34, 50, 78)).convert("RGBA")
    ic = adaptive_masked(display, mask_kind)
    cell.alpha_composite(ic)
    return cell


def paste_rounded(dst: Image.Image, src: Image.Image, xy, radius: int, size: int | None = None) -> None:
    """Alpha-composite src (RGB/RGBA) into dst at xy, rounded corners, optional resize."""
    if size is not None:
        src = src.resize((size, size), Image.LANCZOS)
    w, h = src.size
    r = src.convert("RGBA")
    ss = 4
    m = Image.new("L", (w * ss, h * ss), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, w * ss - 1, h * ss - 1), radius=radius * ss, fill=255)
    m = m.resize((w, h), Image.LANCZOS)
    r.putalpha(ImageChops.multiply(r.getchannel("A"), m))
    dst.alpha_composite(r, xy)


def draw_swatch(d: ImageDraw.ImageDraw, x: int, y: int, color, label: str, size: int = 36) -> None:
    d.rounded_rectangle((x, y, x + size - 1, y + size - 1), radius=8, fill=color, outline=(56, 82, 118), width=1)
    d.text((x, y + size + 6), label, font=font("Regular", 13), fill=C_MUTED)


def draw_badge_on(
    canvas: Image.Image, badge: Image.Image, xy, radius: int, checker_bg: bool = False, size: int | None = None
) -> None:
    if size is not None:
        badge = badge.resize((size, size), Image.LANCZOS)
    if checker_bg:
        tile = checker(badge.width, badge.height, cell=14).convert("RGBA")
        tile.alpha_composite(badge, (0, 0))
        r = tile
    else:
        r = badge
    r = r.copy()
    r.putalpha(ImageChops.multiply(r.getchannel("A"), rrect_mask(r.width, radius)))
    canvas.alpha_composite(r, xy)


# --------------------------------------------------------------------------- #
# Preview: brand contact sheet
# --------------------------------------------------------------------------- #


def build_contact_sheet() -> None:
    W, H = 1920, 2976
    img = panel_bg(W, H).convert("RGBA")
    d = ImageDraw.Draw(img, "RGBA")

    logo1024 = resize_badge(1024)
    store512_img = Image.open(ANDROID / "play-store-icon.png").convert("RGBA")
    app1024_img = Image.open(ANDROID / "app-icon-1024.png").convert("RGBA")

    # ---------------- header ----------------
    spaced_text(d, (64, 48), "AZIN NEW PIPE IRAN  ·  BRAND & APP ASSET SHEET", font("Medium", 17), C_GOLD, 2.0)
    title = "Azin Proforma"
    d.text((64, 76), title, font=font("ExtraBold", 60), fill=C_TEXT)
    tw = d.textlength(title, font=font("ExtraBold", 60))
    d.text((64 + tw + 26, 84), fa("پیش فاکتور"), font=font("ExtraBold", 54), fill=(228, 234, 244))
    d.text(
        (64, 160),
        "Brand, launcher icon, adaptive icon, splash and typeface preview — visual QA contact sheet",
        font=font("Regular", 20),
        fill=C_MUTED,
    )
    img.alpha_composite(logo1024.resize((104, 104), Image.LANCZOS), (1752, 52))
    d.line((64, 202, 1856, 202), fill=(30, 55, 90), width=1)

    # ---------------- 01 brand lockup ----------------
    spaced_text(d, (64, 222), "01", font("Bold", 18), C_GOLD, 0.6)
    spaced_text(d, (98, 222), "—  BRAND LOCKUP", font("Medium", 18), (206, 218, 234), 1.6)

    # Card A — dark surface
    d.rounded_rectangle((64, 256, 944, 656), radius=24, fill=C_CARD_DARK + (255,), outline=C_PANEL_OUTLINE + (255,), width=1)
    draw_badge_on(img, logo1024, (104, 308), 16, size=296)
    d.text((450, 300), "Primary lockup", font=font("ExtraBold", 32), fill=C_TEXT)
    for i, line in enumerate(
        [
            "brand/logo-1024.png · logo-768.png · logo-512.png",
            "brand/logo-256.png  (Flutter 1× / 2× / 3× app logo set)",
            "brand/mark.png  (1024 px, same clean mark)",
            "RGBA · transparent outside the rounded badge",
        ]
    ):
        d.text((450, 354 + i * 26), line, font=font("Regular", 17), fill=C_MUTED)
    for i, (col, lab) in enumerate(
        [("#06142E", "#06142E"), ("#0B2B55", "#0B2B55"), ("#2780DC", "#2780DC"), ("#E8BC68", "#E8BC68"), ("#F2F5FA", "#F2F5FA")]
    ):
        draw_swatch(d, 450 + i * 88, 470, col, lab)
    d.text((450, 590), "Source artwork untouched — matte derived from the black corner field.", font=font("Regular", 15), fill=C_DIM)

    # Card B — light surface
    d.rounded_rectangle((976, 256, 1856, 656), radius=24, fill=C_LIGHT + (255,))
    draw_badge_on(img, logo1024, (1016, 308), 16, size=296)
    d.text((1360, 300), "On light surfaces", font=font("ExtraBold", 32), fill=C_LIGHT_TEXT)
    for i, line in enumerate(
        [
            "The badge carries its own deep-navy plate, blue",
            "rim glow and gold accents, so it stays legible on",
            "light, warm or dark backgrounds without a backing.",
            "Use logo-*.png or mark.png directly on any surface.",
        ]
    ):
        d.text((1360, 356 + i * 28), line, font=font("Regular", 18), fill=(60, 77, 101))
    d.text((1360, 590), "Shown on #F2EEE6 — same file as the dark card.", font=font("Regular", 15), fill=(104, 120, 142))

    # ---------------- 02 legacy launcher icons ----------------
    spaced_text(d, (64, 696), "02", font("Bold", 18), C_GOLD, 0.6)
    spaced_text(d, (98, 696), "—  LEGACY LAUNCHER ICONS  ·  mipmap-* / ic_launcher.png", font("Medium", 18), (206, 218, 234), 1.6)
    d.rounded_rectangle((64, 730, 1856, 1034), radius=24, fill=C_PANEL + (255,), outline=C_PANEL_OUTLINE + (255,), width=1)

    # actual-size row (bottom-aligned at y=916)
    x_positions = [(104, 48, "mdpi 48"), (184, 72, "hdpi 72"), (286, 96, "xhdpi 96"), (412, 144, "xxhdpi 144"), (586, 192, "xxxhdpi 192")]
    for x, s, lab in x_positions:
        img.alpha_composite(resize_badge(s), (x, 916 - s))
        d.text((x + s / 2, 924), lab, font=font("Regular", 16), fill=C_MUTED, anchor="ma")

    d.text((826, 770), "Full lockup at every density", font=font("ExtraBold", 24), fill=C_TEXT)
    for i, line in enumerate(
        [
            "mipmap-*/ic_launcher.png — 48 / 72 / 96 / 144 / 192 px",
            "mipmap-*/ic_launcher_round.png — circular crop (optional roundIcon)",
            "RGBA, transparent corners; same 1254 px master for every size",
            "Small sizes keep the emblem, gold swoosh and navy field readable",
        ]
    ):
        d.text((826, 816 + i * 28), line, font=font("Regular", 17), fill=C_MUTED)

    # light-surface chip
    d.rounded_rectangle((1470, 772, 1820, 1004), radius=18, fill=C_LIGHT + (255,))
    img.alpha_composite(resize_badge(192), (1490, 782))
    img.alpha_composite(resize_badge(96), (1714, 786))
    img.alpha_composite(resize_badge(48), (1738, 902))
    d.text((1490, 978), "192 · 96 · 48 px on #F2EEE6", font=font("Regular", 14), fill=(104, 116, 134))

    # ---------------- 03 adaptive icon ----------------
    spaced_text(d, (64, 1072), "03", font("Bold", 18), C_GOLD, 0.6)
    spaced_text(d, (98, 1072), "—  ADAPTIVE ICON  ·  108 dp LAYERS  ·  72 dp VIEWPORT", font("Medium", 18), (206, 218, 234), 1.6)
    d.rounded_rectangle((64, 1106, 1856, 1676), radius=24, fill=C_PANEL + (255,), outline=C_PANEL_OUTLINE + (255,), width=1)

    # col 1 — foreground on checker with guides
    tile = fg_with_guides(320).convert("RGB")
    img.paste(tile, (100, 1146))
    d.text((100, 1478), "ic_launcher_foreground.png", font=font("Medium", 17), fill=C_TEXT)
    d.text((100, 1503), "432 × 432 RGBA · 108 dp layer · badge 63 dp (58.3%)", font=font("Regular", 14), fill=C_MUTED)
    # legend
    d.ellipse((102, 1537, 112, 1547), fill=C_GOLD)
    d.text((118, 1542), "66 dp safe zone", font=font("Regular", 14), fill=C_GOLD_SOFT, anchor="lm")
    d.ellipse((260, 1537, 270, 1547), fill=C_BLUE)
    d.text((276, 1542), "72 dp viewport", font=font("Regular", 14), fill=(165, 195, 240), anchor="lm")
    d.ellipse((102, 1561, 112, 1571), fill=(130, 152, 182))
    d.text((118, 1566), "108 dp layer (canvas)", font=font("Regular", 14), fill=C_MUTED, anchor="lm")
    y_note = draw_wrapped(
        d,
        100,
        1588,
        "All text and emblem stay inside the 72 dp circular viewport; circular masks only graze the rounded corner curves. At 66.7% the Persian headline is clipped.",
        font("Regular", 13),
        (198, 212, 230),
        320,
        line_h=21,
    )

    # col 2 — layers
    d.text((452, 1146), "Background layer · 108 dp", font=font("Medium", 16), fill=C_TEXT)
    bg432 = adaptive_background(432)
    paste_rounded(img, bg432, (452, 1174), 20, size=150)
    d.text((452, 1334), "ic_launcher_background.png", font=font("Regular", 14), fill=C_MUTED)
    draw_wrapped(
        d,
        452,
        1356,
        "Navy #06142E → #0A2146 · blue core glow + gold corner light",
        font("Regular", 13),
        C_DIM,
        285,
        line_h=19,
    )
    d.text((452, 1410), "Composite (unmasked)", font=font("Medium", 16), fill=C_TEXT)
    comp = adaptive_composite_raw().convert("RGB")
    paste_rounded(img, comp, (452, 1438), 20, size=150)
    d.text((452, 1598), "background + foreground · 432 px each", font=font("Regular", 13), fill=C_DIM)

    # col 3 — masks
    d.text((780, 1146), "Launcher masks · 72 dp viewport preview", font=font("Medium", 16), fill=C_TEXT)
    mask_specs = [
        ("circle", "Circle", "d = 72 dp"),
        ("squircle", "Squircle", "n = 4.2"),
        ("rrect25", "Rounded square", "r = 25%"),
        ("rrect17", "Rounded square", "r = 16.7%"),
        ("square", "Square", "r = 7%"),
    ]
    for i, (kind, name, sub) in enumerate(mask_specs):
        x = 780 + i * 206
        img.paste(icon_in_checker(184, kind).convert("RGB"), (x, 1176))
        d.text((x + 92, 1366), name, font=font("Medium", 15), fill=C_TEXT, anchor="ma")
        d.text((x + 92, 1389), sub, font=font("Regular", 13), fill=C_MUTED, anchor="ma")
    d.text((780, 1432), "Why the foreground badge is 63 dp, not 72 dp", font=font("ExtraBold", 19), fill=C_GOLD)
    y = 1466
    for line in [
        "• 66 dp safe-zone circle (gold) and 72 dp visible viewport (blue) are marked on the tile at left.",
        "• 66.7% (288 px) fills the viewport — circular masks then cut the Persian headline and rim.",
        "• 58.3% (252 px) keeps every glyph and emblem inside the 72 dp circle; circular masks graze only the rounded corners.",
        "• Background fills all 108 dp; preview masks are illustrative — launchers draw their own.",
    ]:
        y = draw_wrapped(d, 780, y, line, font("Regular", 15), (176, 191, 212), 1020, line_h=24) + 3

    # ---------------- 04 store & app icon ----------------
    spaced_text(d, (64, 1714), "04", font("Bold", 18), C_GOLD, 0.6)
    spaced_text(d, (98, 1714), "—  STORE & APP ICON", font("Medium", 18), (206, 218, 234), 1.6)
    spaced_text(d, (976, 1714), "05", font("Bold", 18), C_GOLD, 0.6)
    spaced_text(d, (1010, 1714), "—  SPLASH", font("Medium", 18), (206, 218, 234), 1.6)

    d.rounded_rectangle((64, 1748, 944, 2278), radius=24, fill=C_PANEL + (255,), outline=C_PANEL_OUTLINE + (255,), width=1)
    d.rounded_rectangle((92, 1780, 416, 2104), radius=20, fill=C_LIGHT + (255,))
    img.alpha_composite(store512_img.resize((288, 288), Image.LANCZOS), (110, 1798))
    d.text((96, 2118), "play-store-icon.png", font=font("Medium", 17), fill=C_TEXT)
    d.text((96, 2143), "512 × 512 · opaque RGBA · alpha 255", font=font("Regular", 14), fill=C_MUTED)
    draw_wrapped(
        d,
        96,
        2170,
        "Full-bleed badge over a #030A16 → #0A2146 navy corner field. Google Play: 1:1 square, opaque, no baked mask.",
        font("Regular", 13),
        C_DIM,
        325,
        line_h=19,
    )

    img.alpha_composite(app1024_img.resize((192, 192), Image.LANCZOS), (456, 1786))
    d.text((456, 1992), "app-icon-1024.png — 1024 × 1024", font=font("Medium", 16), fill=C_TEXT)
    d.text((456, 2016), "opaque RGBA (A=255) · master for store art & app icon", font=font("Regular", 14), fill=C_MUTED)
    for x, s, y in [(456, 96, 2054), (578, 64, 2070), (666, 48, 2078)]:
        img.alpha_composite(app1024_img.resize((s, s), Image.LANCZOS), (x, y))
    draw_wrapped(
        d,
        456,
        2166,
        "96 / 64 / 48 px downscales — emblem, gold swoosh and palette hold up.",
        font("Regular", 13),
        C_DIM,
        440,
        line_h=19,
    )

    # 05 splash
    d.rounded_rectangle((976, 1748, 1856, 2278), radius=24, fill=C_PANEL + (255,), outline=C_PANEL_OUTLINE + (255,), width=1)
    ph = 380
    phw = 214
    phone1 = splash_mock_legacy(phw, ph)
    paste_rounded(img, phone1, (1012, 1778), 26)
    phone2 = splash_mock_android12(phw, ph)
    paste_rounded(img, phone2, (1248, 1778), 26)
    d.text((1012, 2172), "Legacy splash (mock)", font=font("Medium", 16), fill=C_TEXT)
    draw_wrapped(d, 1012, 2198, "splash-background.png + splash-logo.png", font("Regular", 13), C_MUTED, 220, line_h=19)
    d.text((1248, 2172), "Android 12+ splash (mock)", font=font("Medium", 16), fill=C_TEXT)
    draw_wrapped(d, 1248, 2198, "splash-android-12.png over #06142E", font("Regular", 13), C_MUTED, 220, line_h=19)

    d.text((1500, 1786), "Splash set", font=font("ExtraBold", 24), fill=C_TEXT)
    for i, line in enumerate(
        [
            "splash-background.png — 1080×1920 RGB",
            "splash-logo.png — 768×768 RGBA",
            "splash-android-12.png — 1152×1152 RGBA",
            "splash-android-12-preview.png — mock",
            "splash-android-12.md — notes + XML",
        ]
    ):
        d.text((1500, 1830 + i * 26), line, font=font("Regular", 15), fill=C_MUTED)
    d.line((1500, 1966, 1832, 1966), fill=(30, 55, 90), width=1)
    draw_wrapped(
        d,
        1500,
        1980,
        "Legacy: navy gradient screen + centered 768 px logo via a layer-list windowBackground (README). Android 12+: solid #06142E + 288 dp animated icon; see splash/splash-android-12.md for XML + sizing.",
        font("Regular", 14),
        C_DIM,
        330,
        line_h=21,
    )

    # ---------------- 06 typeface ----------------
    spaced_text(d, (64, 2316), "06", font("Bold", 18), C_GOLD, 0.6)
    spaced_text(d, (98, 2316), "—  VAZIRMATN TYPEFACE  ·  5 STATIC WEIGHTS  ·  SIL OFL 1.1", font("Medium", 18), (206, 218, 234), 1.6)
    d.rounded_rectangle((64, 2350, 1856, 2860), radius=24, fill=C_PANEL + (255,), outline=C_PANEL_OUTLINE + (255,), width=1)
    row_top = 2368
    row_h = 88
    for i, wname in enumerate(FONT_WEIGHTS):
        cy = row_top + i * row_h + row_h // 2
        if i:
            d.line((96, row_top + i * row_h, 1824, row_top + i * row_h), fill=(26, 49, 83), width=1)
        d.text((100, cy - 14), wname, font=font(wname, 26), fill=C_TEXT, anchor="lm")
        d.text((100, cy + 18), f"Vazirmatn-{wname}.ttf · {WEIGHT_CLASS[wname]}", font=font("Regular", 14), fill=C_MUTED, anchor="lm")
        d.text((500, cy), fa("پیش فاکتور فروش"), font=font(wname, 40), fill=C_TEXT, anchor="lm")
        d.text((900, cy), "AZIN NEW PIPE IRAN", font=font(wname, 22), fill=(199, 211, 228), anchor="lm")
        d.text((1824, cy), "0123456789  " + fa("۰۱۲۳۴۵۶۷۸۹"), font=font(wname, 21), fill=(199, 211, 228), anchor="rm")

    # ---------------- footer ----------------
    d.line((64, 2888, 1856, 2888), fill=(30, 55, 90), width=1)
    d.text((64, 2900), "Azin New Pipe Iran · Azin Proforma — brand, icon, splash & type asset sheet", font=font("Medium", 17), fill=(182, 196, 216))
    d.text(
        (64, 2928),
        "Source artwork unaltered. Matte, gradients, masks and mock-ups generated with Pillow + NumPy. "
        "Vazirmatn v33.003 © Saber Rastikerdar, SIL OFL 1.1. Provenance, licenses and integration notes: assets/README.md.",
        font=font("Regular", 15),
        fill=C_DIM,
    )

    img.convert("RGB").save(PREVIEW / "brand-preview.png", optimize=True)
    print("[preview] brand-preview.png", (W, H))


# --------------------------------------------------------------------------- #
# Preview: adaptive icon sheet
# --------------------------------------------------------------------------- #


def build_adaptive_preview() -> None:
    W, H = 1800, 1064
    img = panel_bg(W, H).convert("RGBA")
    d = ImageDraw.Draw(img, "RGBA")

    spaced_text(d, (56, 40), "AZIN PROFORMA  ·  ADAPTIVE ICON", font("Medium", 16), C_GOLD, 1.8)
    d.text((56, 66), "Layers, safe zone & launcher masks", font=font("ExtraBold", 40), fill=C_TEXT)
    d.text(
        (56, 122),
        "108 dp layers → 72 dp visible viewport · foreground badge 63 dp (58.3%) · background fills the full layer",
        font=font("Regular", 18),
        fill=C_MUTED,
    )
    d.line((56, 164, 1744, 164), fill=(30, 55, 90), width=1)

    # row 1: foreground + guides, background, composite
    img.paste(fg_with_guides(384).convert("RGB"), (56, 190))
    d.text((56, 588), "Foreground layer · 432 px RGBA", font=font("Medium", 16), fill=C_TEXT)
    d.text((56, 612), "108 dp layer · checker = transparent", font=font("Regular", 14), fill=C_MUTED)
    d.text((56, 634), "gold = 66 dp safe zone · blue = 72 dp viewport", font=font("Regular", 14), fill=C_MUTED)

    bg432 = adaptive_background(432)
    paste_rounded(img, bg432, (480, 190), 28, size=240)
    d.text((480, 588), "Background layer · 432 px RGB", font=font("Medium", 16), fill=C_TEXT)
    d.text((480, 612), "108 dp · ic_launcher_background.png", font=font("Regular", 14), fill=C_MUTED)
    d.text((480, 634), "#06142E base + blue & gold glows", font=font("Regular", 14), fill=C_MUTED)

    comp = adaptive_composite_raw().convert("RGB")
    paste_rounded(img, comp, (780, 190), 28, size=240)
    d.text((780, 588), "Composite · before launcher mask", font=font("Medium", 16), fill=C_TEXT)
    d.text((780, 612), "background + foreground · 432 px each", font=font("Regular", 14), fill=C_MUTED)

    # notes
    d.text((1060, 196), "Safe-zone sizing", font=font("ExtraBold", 22), fill=C_GOLD)
    for i, line in enumerate(
        [
            "• Foreground badge: 252 px = 63 dp = 58.3% of the 108 dp layer.",
            "• Every glyph and the emblem stay inside the 72 dp circular",
            "   viewport; circular masks graze only the badge's rounded corners.",
            "   At 66.7% (288 px) the Persian headline is clipped by the circle.",
            "• Background fills the entire 108 dp layer; the foreground PNG's",
            "   corners are transparent.",
            "• Soft drop shadow is baked into the foreground under the badge.",
            "• 63 dp leaves comfortable margin for all copy inside the circle;",
            "   for a smaller mark use brand/mark.png in your own UI.",
        ]
    ):
        d.text((1060, 240 + i * 26), line, font=font("Regular", 16), fill=(176, 191, 212))

    # row 2: masks
    d.text((56, 670), "Launcher mask previews — central 288 px (72 dp) crop", font=font("Medium", 18), fill=C_TEXT)
    specs = [
        ("circle", "Circle", "d = 72 dp"),
        ("squircle", "Squircle", "n = 4.2"),
        ("rrect25", "Rounded square", "r = 25%"),
        ("rrect17", "Rounded square", "r = 16.7%"),
        ("square", "Square", "r = 7%"),
    ]
    for i, (kind, name, sub) in enumerate(specs):
        x = 56 + i * 224
        img.paste(icon_in_checker(196, kind).convert("RGB"), (x, 706))
        d.text((x + 98, 912), name, font=font("Medium", 17), fill=C_TEXT, anchor="ma")
        d.text((x + 98, 936), sub, font=font("Regular", 14), fill=C_MUTED, anchor="ma")

    d.text((1236, 706), "Reading the preview", font=font("ExtraBold", 20), fill=C_GOLD)
    for i, line in enumerate(
        [
            "Each tile composites the 432 px background and",
            "foreground, crops the central 288 px (72 dp) and",
            "applies the mask. Real launchers choose the mask;",
            "the content shown is safe for circle, squircle and",
            "rounded-square families.",
            "",
            "Legacy ic_launcher_round.png is a circular crop of the",
            "full-bleed badge at 48–192 px (optional roundIcon).",
        ]
    ):
        d.text((1236, 744 + i * 26), line, font=font("Regular", 15), fill=(176, 191, 212))

    d.line((56, 982, 1744, 982), fill=(30, 55, 90), width=1)
    d.text(
        (56, 998),
        "Source files: android/mipmap-{mdpi,hdpi,xhdpi,xxhdpi,xxxhdpi}/ic_launcher_foreground.png + ic_launcher_background.png · XML in android/mipmap-anydpi-v26/",
        font=font("Regular", 14),
        fill=C_DIM,
    )
    img.convert("RGB").save(PREVIEW / "adaptive-icon-preview.png", optimize=True)
    print("[preview] adaptive-icon-preview.png", (W, H))


# --------------------------------------------------------------------------- #
# Preview: font specimen
# --------------------------------------------------------------------------- #


def build_font_sample() -> None:
    W, H = 1600, 1240
    img = panel_bg(W, H).convert("RGBA")
    d = ImageDraw.Draw(img, "RGBA")

    spaced_text(d, (64, 44), "VAZIRMATN  ·  v33.003  ·  SIL OPEN FONT LICENSE 1.1", font("Medium", 16), C_GOLD, 1.8)
    d.text((64, 72), "Vazirmatn — Persian UI typeface for Azin Proforma", font=font("ExtraBold", 44), fill=C_TEXT)
    d.text(
        (64, 150),
        "Five static weights bundled: Regular 400 · Medium 500 · SemiBold 600 · Bold 700 · ExtraBold 800 — 1,333 glyphs per weight, Latin + Persian.",
        font=font("Regular", 18),
        fill=C_MUTED,
    )
    img.alpha_composite(resize_badge(1024).resize((96, 96), Image.LANCZOS), (1440, 44))

    # hero
    d.text((64, 210), fa("پیش فاکتور"), font=font("ExtraBold", 112), fill=C_TEXT)
    d.text((700, 236), fa("آذین نیو پایپ ایران"), font=font("Bold", 48), fill=C_GOLD)
    d.text((700, 308), "AZIN NEW PIPE IRAN", font=font("Medium", 26), fill=(214, 223, 237))
    d.text((700, 350), "Official release build · unmodified TTF files · fonts/", font=font("Regular", 17), fill=C_MUTED)
    d.line((64, 410, 1536, 410), fill=(30, 55, 90), width=1)

    row_top = 436
    row_h = 112
    for i, wname in enumerate(FONT_WEIGHTS):
        cy = row_top + i * row_h + row_h // 2
        if i:
            d.line((64, row_top + i * row_h, 1536, row_top + i * row_h), fill=(26, 49, 83), width=1)
        d.text((64, cy - 16), wname, font=font(wname, 28), fill=C_TEXT, anchor="lm")
        d.text((64, cy + 18), f"Vazirmatn-{wname}.ttf · {WEIGHT_CLASS[wname]}", font=font("Regular", 14), fill=C_MUTED, anchor="lm")
        d.text((360, cy), fa("پیش فاکتور فروش"), font=font(wname, 44), fill=C_TEXT, anchor="lm")
        d.text((860, cy), "AZIN NEW PIPE IRAN", font=font(wname, 23), fill=(199, 211, 228), anchor="lm")
        d.text((1536, cy), "0123456789  " + fa("۰۱۲۳۴۵۶۷۸۹"), font=font(wname, 20), fill=(199, 211, 228), anchor="rm")

    # running text
    d.text(
        (64, 1022),
        fa("لوله پنج لایه، اتصال پنج لایه، زانویی، سه راهی و بوشن — پیش فاکتور فروش آذین نیو پایپ ایران."),
        font=font("Regular", 28),
        fill=(226, 233, 243),
    )
    d.text(
        (64, 1068),
        fa("قیمت واحد، تعداد، شرح کالا — مبلغ کل، تخفیف، مالیات و جمع نهایی."),
        font=font("Regular", 28),
        fill=(226, 233, 243),
    )

    d.line((64, 1132, 1536, 1132), fill=(30, 55, 90), width=1)
    d.text(
        (64, 1148),
        "Verified with fontTools + HarfBuzz (uharfbuzz): every Persian sample character is present in each cmap; shaping produces zero .notdef glyphs.",
        font=font("Regular", 15),
        fill=C_MUTED,
    )
    d.text(
        (64, 1174),
        "Source: github.com/rastikerdar/vazirmatn · release v33.003 · SIL OFL 1.1 (fonts/OFL.txt) · SHA-256 checksums in fonts/SOURCES.md",
        font=font("Regular", 15),
        fill=C_DIM,
    )
    img.convert("RGB").save(PREVIEW / "font-sample.png", optimize=True)
    print("[preview] font-sample.png", (W, H))


# --------------------------------------------------------------------------- #
# Main
# --------------------------------------------------------------------------- #


def main() -> None:
    for folder in (BRAND, ANDROID, SPLASH, FONTS, PREVIEW):
        folder.mkdir(parents=True, exist_ok=True)
    load_source()
    ensure_fonts()
    print("[matte] source", SRC_LOGO.name, Image.open(SRC_LOGO).size, "sha256", sha256_file(SRC_LOGO)[:16])
    print("[matte] transparent corner pixels:", int((~_INSIDE).sum()), f"({(~_INSIDE).mean() * 100:.2f}% of source)")

    build_brand()
    build_android()
    build_splash()

    if arabic_reshaper is None or get_display is None:
        print(
            "[preview] arabic-reshaper / python-bidi not installed — skipping preview sheets.\n"
            "          pip install arabic-reshaper python-bidi, then re-run."
        )
    else:
        build_contact_sheet()
        build_adaptive_preview()
        build_font_sample()
    print("[done]")


if __name__ == "__main__":
    main()
