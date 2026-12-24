#!/usr/bin/env python3
"""Run the Tesseract benchmark grid (tesseract.js + tessdata_best/fast) and
score every output with `metrics.py`.

Requires Node (v22) and the staged tesseract.js install under
`_work/ocr-lab/node_modules`; no system Tesseract binary is used.

Usage: python bench_tesseract.py [--only substring]
Output: _work/ocr-lab/out/bench_tesseract.json
"""
from __future__ import annotations

import argparse
import json
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
OUT = WORK / "out"
TESS_OUT = OUT / "tess"
NODE = Path(r"C:\dev\tools\node\node-v22.11.0-win-x64\node.exe")

sys.path.insert(0, str(HERE))
from metrics import evaluate  # noqa: E402


def gt_for(tag: str) -> dict:
    name = "synthetic-invoice-latin.gt.json" if tag.startswith("latin") else "synthetic-invoice.gt.json"
    return json.loads((HERE / "gt" / name).read_text(encoding="utf-8"))


def run_one(cfg: dict) -> dict:
    image = cfg["image"]
    out = TESS_OUT
    cmd = [
        str(NODE),
        str(HERE / "run_tesseract.mjs"),
        "--image", str(image),
        "--lang", cfg["lang"],
        "--model-dir", str(WORK / "models" / cfg["model"]),
        "--psm", str(cfg["psm"]),
        "--tag", cfg["tag"],
        "--out", str(out),
    ]
    t0 = time.time()
    p = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=600)
    if p.returncode != 0:
        raise RuntimeError(f"{cfg['tag']} failed rc={p.returncode}\n{p.stdout}\n{p.stderr}")
    meta = json.loads((out / f"{cfg['tag']}.meta.json").read_text(encoding="utf-8"))
    text = (out / f"{cfg['tag']}.txt").read_text(encoding="utf-8", errors="replace")
    m = evaluate(gt_for(cfg["tag"]), text)
    m.update({
        "tag": cfg["tag"],
        "engine": meta["engine"],
        "engineVersion": meta["engineVersion"],
        "lang": cfg["lang"],
        "model": cfg["model"],
        "psm": cfg["psm"],
        "variant": cfg.get("variant", "orig"),
        "ms": meta["ms"],
        "peakRssMB": meta["peakRssMB"],
        "confidence": meta["confidence"],
        "models": meta["models"],
        "image": meta["image"],
        "text_file": f"_work/ocr-lab/out/tess/{cfg['tag']}.txt",
        "meta_file": f"_work/ocr-lab/out/tess/{cfg['tag']}.meta.json",
        "wallSeconds": round(time.time() - t0, 2),
    })
    print(
        f"{cfg['tag']:<34} CER={m['cer']:.4f} WER={m['wer']:.4f} "
        f"amt={m.get('amounts_exact', 0)}/{m.get('amounts_total', 0)} "
        f"chk={m.get('checklist_passed', 0)}/{m.get('checklist_total', 0)} "
        f"hall={m.get('hallucinated_numeric_tokens', 0)} "
        f"{meta['ms']['total']}ms rss={meta['peakRssMB']}MB",
        flush=True,
    )
    return m


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--resume", action="store_true", help="skip tags already present in bench_tesseract.json and merge")
    args = ap.parse_args()
    TESS_OUT.mkdir(parents=True, exist_ok=True)
    imgs = WORK / "images"
    variants = imgs / "variants"
    base = imgs / "synthetic-invoice.png"
    latin = imgs / "synthetic-invoice-latin.png"

    cfgs: list[dict] = []
    # 1) Engine/language/model grid on the untouched Persian-digit invoice.
    for model in ("best", "fast"):
        for lang in ("fas", "fas+eng", "eng"):
            cfgs.append(dict(tag=f"fa-{model}-{lang.replace('+', '_')}-psm3", image=base, model=model, lang=lang, psm=3))
    cfgs += [
        dict(tag="fa-best-fas-psm4", image=base, model="best", lang="fas", psm=4),
        dict(tag="fa-best-fas-psm6", image=base, model="best", lang="fas", psm=6),
        dict(tag="fa-fast-fas-psm6", image=base, model="fast", lang="fas", psm=6),
    ]
    # 2) Preprocessing A/B with the strongest model setting (best/fas/psm3).
    for v in ("app_gray", "upscale2x", "upscale2x_gray", "otsu", "autocontrast_sharpen", "app_gray_otsu"):
        cfgs.append(dict(
            tag=f"fa-best-fas-psm3-{v}", image=variants / f"synthetic-invoice__{v}.png",
            model="best", lang="fas", psm=3, variant=v,
        ))
    # Best-PSM retry on the app-style preprocessed image.
    cfgs.append(dict(
        tag="fa-best-fas-psm6-app_gray", image=variants / "synthetic-invoice__app_gray.png",
        model="best", lang="fas", psm=6, variant="app_gray",
    ))
    # Closest emulation of the current v1 app path: app-style grayscale/contrast
    # preprocessing, psm 4, fas (or fas+eng when eng is installed).
    for model, lang, psm in (
        ("best", "fas", 4), ("best", "fas+eng", 4), ("best", "fas+eng", 4),
    ):
        tag = f"fa-{model}-{lang.replace('+', '_')}-psm{psm}-app_gray"
        if lang == "fas+eng" and tag in [c["tag"] for c in cfgs]:
            continue
        cfgs.append(dict(
            tag=tag, image=variants / "synthetic-invoice__app_gray.png",
            model=model, lang=lang, psm=psm, variant="app_gray",
        ))
    cfgs.append(dict(
        tag="fa-best-fas-psm4-upscale2x", image=variants / "synthetic-invoice__upscale2x.png",
        model="best", lang="fas", psm=4, variant="upscale2x",
    ))
    # 3) ASCII-digit control invoice.
    for model, lang, psm in (
        ("best", "fas+eng", 3), ("best", "fas", 3), ("fast", "fas+eng", 3),
        ("best", "eng", 3), ("best", "fas+eng", 4), ("fast", "fas", 3),
    ):
        cfgs.append(dict(
            tag=f"latin-{model}-{lang.replace('+', '_')}-psm{psm}",
            image=latin, model=model, lang=lang, psm=psm,
        ))

    if args.only:
        cfgs = [c for c in cfgs if args.only in c["tag"]]
    existing = {}
    out = OUT / "bench_tesseract.json"
    if args.resume and out.exists():
        for r in json.loads(out.read_text(encoding="utf-8")):
            existing[r["tag"]] = r
    results = []
    for cfg in cfgs:
        if args.resume and cfg["tag"] in existing:
            results.append(existing[cfg["tag"]])
            continue
        results.append(run_one(cfg))
    out.write_text(json.dumps(results, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"wrote {out} ({len(results)} runs)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
