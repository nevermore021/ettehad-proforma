#!/usr/bin/env python3
"""Prepare a small real-handwriting subset (GNHK, English, CC-BY-4.0) for the
OCR lab, from the samples collected under `_work/ocr-data/raw/gnhk`
(owned by the ocr-data agent; this script only reads them and copies the
selected pages into `_work/ocr-lab/datasets/gnhk`).

Creates:
  datasets/gnhk/pages/<id>.jpg          page images (camera handwriting)
  datasets/gnhk/gt/<id>.json            page-level GT spec (metrics.py format)
  datasets/gnhk/words/<id>__wNN.png     word crops (from annotation polygons)
  datasets/gnhk/words_manifest.json     word-level GT (text, page, bbox)

Source: GNHK — GoodNotes Handwriting Kollection, https://www.goodnotes.com/gnhk
(CC-BY-4.0). Page-level text field from the HF re-packaging
`radhakrishnadeshpande/gnhk-pagelevel` (words ordered by line_idx then x).
"""
from __future__ import annotations

import json
import shutil
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
SRC = REPO / "_work" / "ocr-data" / "raw" / "gnhk"
DST = WORK / "datasets" / "gnhk"

# A spread of writers/regions from the GNHK test/train splits. Chosen before
# looking at OCR results, to keep the subset reproducible.
PAGES = [
    "test_0001_eng_AF_007",
    "test_0002_eng_AF_010",
    "test_0020_eng_AF_083",
    "test_0061_eng_EU_034",
    "test_0156_eng_NA_088",
    "train_0118_eng_AS_049",
]
MAX_WORDS_PER_PAGE = 8
MIN_W = 24
MIN_H = 14


def main() -> int:
    for d in ("pages", "gt", "words"):
        (DST / d).mkdir(parents=True, exist_ok=True)
    manifest = []
    pages_out = []
    for base in PAGES:
        img_file = SRC / f"{base}.jpg.jpg"
        json_file = SRC / f"{base}.jpg.json"
        if not img_file.exists() or not json_file.exists():
            print(f"SKIP missing {base}")
            continue
        j = json.loads(json_file.read_text(encoding="utf-8"))
        text = (j.get("text") or "").strip()
        if not text:
            print(f"SKIP empty text {base}")
            continue
        pid = base.replace(".jpg", "")
        dst_img = DST / "pages" / f"{pid}.jpg"
        shutil.copyfile(img_file, dst_img)
        gt = {
            "id": pid,
            "dataset": "GNHK real handwritten English pages (camera photos)",
            "language": "en",
            "image": f"pages/{pid}.jpg",
            "source": "GNHK — GoodNotes Handwriting Kollection, https://www.goodnotes.com/gnhk (CC-BY-4.0); page-level text from HF radhakrishnadeshpande/gnhk-pagelevel",
            "license": "CC-BY-4.0",
            "note": "Page-level text = concatenation of handwritten (H) word annotations in line order; %SC%/%NA% removed, %math% replaced by running number by the re-packager.",
            "reference_text": text,
        }
        (DST / "gt" / f"{pid}.json").write_text(json.dumps(gt, ensure_ascii=False, indent=2), encoding="utf-8")
        pages_out.append({"id": pid, "image": str(dst_img.relative_to(REPO)).replace("\\", "/"), "gt": f"datasets/gnhk/gt/{pid}.json", "chars": len(text)})

        anns = j.get("annotations")
        if isinstance(anns, str):
            anns = json.loads(anns)
        anns = anns or []
        im = Image.open(dst_img)
        W, H = im.size
        cands = []
        for a in anns:
            if a.get("type") != "H":
                continue
            wt = (a.get("text") or "").strip()
            if not wt or "%" in wt or len(wt) < 2 or wt.lower() in {"i", "a"}:
                continue
            p = a.get("polygon") or {}
            try:
                xs = [p["x0"], p["x1"], p["x2"], p["x3"]]
                ys = [p["y0"], p["y1"], p["y2"], p["y3"]]
            except KeyError:
                continue
            x0, x1 = max(0, int(min(xs)) - 6), min(W, int(max(xs)) + 6)
            y0, y1 = max(0, int(min(ys)) - 6), min(H, int(max(ys)) + 6)
            if x1 - x0 < MIN_W or y1 - y0 < MIN_H:
                continue
            cands.append((int(a.get("line_idx", 0)), int(min(xs)), wt, (x0, y0, x1, y1)))
        cands.sort(key=lambda c: (c[0], c[1]))
        picked = cands[:MAX_WORDS_PER_PAGE]
        for n, (line_idx, x, wt, box) in enumerate(picked):
            wid = f"{pid}__w{n:02d}"
            crop = im.crop(box)
            crop_path = DST / "words" / f"{wid}.png"
            crop.save(crop_path)
            manifest.append({
                "id": wid, "page": pid, "text": wt, "line_idx": line_idx,
                "bbox": list(box), "crop": f"datasets/gnhk/words/{wid}.png",
            })
        print(f"{pid}: {im.size[0]}x{im.size[1]}, page chars {len(text)}, word crops {len(picked)}")
    (DST / "words_manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2), encoding="utf-8")
    (DST / "pages_manifest.json").write_text(json.dumps(pages_out, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"pages={len(pages_out)} words={len(manifest)}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
