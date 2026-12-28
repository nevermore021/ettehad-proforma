#!/usr/bin/env python
"""Derive the rotated / blurred / low-contrast JPEG from the clean hard-invoice PNG.

The transformations model a poor phone capture without adding any content:
  * rotate +7 degrees on a warm paper-colored canvas
  * Gaussian blur radius 1.0
  * brightness x0.78, contrast x0.85
  * resize to <=1400 px long side (the app's AI image bound)
  * JPEG quality 60

Run from the repo root:
  python scripts/ocr-lab/degrade_adversarial_image.py
"""
from __future__ import annotations

import hashlib
import json
from pathlib import Path

from PIL import Image, ImageEnhance, ImageFilter

ROOT = Path(__file__).resolve().parents[2]
IMG_DIR = ROOT / "docs" / "ocr" / "evidence" / "v3-adversarial" / "images"
SRC = IMG_DIR / "hard-invoice.png"
DST = IMG_DIR / "hard-invoice-degraded.jpg"

PARAMS = {
    "rotate_degrees": 7,
    "rotate_fill_rgb": [228, 224, 214],
    "gaussian_blur_radius": 1.0,
    "brightness": 0.78,
    "contrast": 0.85,
    "max_long_side": 1400,
    "jpeg_quality": 60,
}


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> None:
    if not SRC.exists():
        raise SystemExit(f"missing {SRC}; run scripts/ocr-lab/render_v3_adversarial.mjs first")
    img = Image.open(SRC).convert("RGB")
    img = img.rotate(
        PARAMS["rotate_degrees"],
        resample=Image.BICUBIC,
        expand=True,
        fillcolor=tuple(PARAMS["rotate_fill_rgb"]),
    )
    img = img.filter(ImageFilter.GaussianBlur(PARAMS["gaussian_blur_radius"]))
    img = ImageEnhance.Brightness(img).enhance(PARAMS["brightness"])
    img = ImageEnhance.Contrast(img).enhance(PARAMS["contrast"])
    longest = max(img.width, img.height)
    if longest > PARAMS["max_long_side"]:
        scale = PARAMS["max_long_side"] / longest
        img = img.resize(
            (round(img.width * scale), round(img.height * scale)),
            Image.LANCZOS,
        )
    img.save(DST, format="JPEG", quality=PARAMS["jpeg_quality"], optimize=True)

    manifest_path = IMG_DIR.parent / "manifest.json"
    manifest = json.loads(manifest_path.read_text(encoding="utf-8")) if manifest_path.exists() else {}
    manifest.setdefault("images", {})["hard-invoice-degraded"] = {
        "source_png": SRC.relative_to(ROOT).as_posix(),
        "jpg": DST.relative_to(ROOT).as_posix(),
        "source_png_sha256": sha256(SRC),
        "jpg_sha256": sha256(DST),
        "width": img.width,
        "height": img.height,
        "bytes": DST.stat().st_size,
        "params": PARAMS,
    }
    manifest_path.write_text(json.dumps(manifest, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {DST.relative_to(ROOT)} {img.width}x{img.height} bytes={DST.stat().st_size}")
    print(f"sha256={sha256(DST)}")


if __name__ == "__main__":
    main()
