#!/usr/bin/env python3
"""Generate preprocessing A/B variants for the OCR lab.

Requires Pillow + numpy (installed in `_work/ocr-lab/venv`).
Every variant is written losslessly as PNG so the only difference is the
preprocessing step. `app_gray` approximates the v1 Flutter ImagePreprocessor
(grayscale -> contrast 1.18 -> brightness +0.025 -> JPEG q91); it is a Pillow
emulation, not bit-identical to Dart's `image` package.

Usage: python preprocess.py --image <in.png> --out-dir <dir> [--prefix name]
"""
from __future__ import annotations

import argparse
from pathlib import Path

import numpy as np
from PIL import Image, ImageEnhance, ImageFilter, ImageOps


def app_gray(im: Image.Image) -> Image.Image:
    g = ImageOps.grayscale(im)
    g = ImageEnhance.Contrast(g).enhance(1.18)
    g = ImageEnhance.Brightness(g).enhance(1.025)
    return g


def otsu(im: Image.Image) -> Image.Image:
    g = np.asarray(ImageOps.grayscale(im), dtype=np.uint8)
    hist = np.bincount(g.ravel(), minlength=256).astype(np.float64)
    total = g.size
    sum_all = np.dot(np.arange(256), hist)
    sum_b, w_b, best_t, best_var = 0.0, 0.0, 127, -1.0
    for t in range(256):
        w_b += hist[t]
        if w_b == 0:
            continue
        w_f = total - w_b
        if w_f == 0:
            break
        sum_b += t * hist[t]
        m_b = sum_b / w_b
        m_f = (sum_all - sum_b) / w_f
        var = w_b * w_f * (m_b - m_f) ** 2
        if var > best_var:
            best_var, best_t = var, t
    out = np.where(g > best_t, 255, 0).astype(np.uint8)
    return Image.fromarray(out, mode="L")


def build(im: Image.Image) -> dict[str, Image.Image]:
    variants: dict[str, Image.Image] = {}
    variants["orig"] = im.convert("RGB")
    variants["app_gray"] = app_gray(im)
    up = im.resize((im.width * 2, im.height * 2), Image.Resampling.LANCZOS)
    variants["upscale2x"] = up.convert("RGB")
    variants["upscale2x_gray"] = app_gray(up)
    variants["otsu"] = otsu(im)
    ac = ImageOps.autocontrast(ImageOps.grayscale(im), cutoff=1)
    variants["autocontrast_sharpen"] = ac.filter(ImageFilter.UnsharpMask(radius=1.5, percent=120, threshold=3))
    # Binarise the app-style grayscale (no upscale) to isolate binarisation effect.
    variants["app_gray_otsu"] = otsu(app_gray(im))
    return variants


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--image", required=True)
    ap.add_argument("--out-dir", required=True)
    ap.add_argument("--prefix", default="")
    args = ap.parse_args()
    src = Path(args.image)
    out = Path(args.out_dir)
    out.mkdir(parents=True, exist_ok=True)
    im = Image.open(src)
    im.load()
    prefix = args.prefix or src.stem
    for name, variant in build(im).items():
        p = out / f"{prefix}__{name}.png"
        variant.save(p, optimize=True)
        print(f"{p} {variant.size[0]}x{variant.size[1]}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
