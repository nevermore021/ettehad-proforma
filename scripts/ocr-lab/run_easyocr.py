#!/usr/bin/env python3
"""EasyOCR (PyTorch CPU) runner for the OCR lab.

Usage:
  python run_easyocr.py --image <png> --langs fa --tag easyocr-fa --gt <gt.json>
  python run_easyocr.py --image <png> --langs fa,en --tag easyocr-fa-en --gt <gt.json>
Outputs: _work/ocr-lab/out/easyocr/<tag>.txt + .meta.json
"""
from __future__ import annotations

import argparse
import hashlib
import json
import sys
import time
from pathlib import Path

import psutil

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
OUT = WORK / "out" / "easyocr"
sys.path.insert(0, str(HERE))
from metrics import evaluate  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--image", required=True)
    ap.add_argument("--langs", default="fa")
    ap.add_argument("--tag", required=True)
    ap.add_argument("--gt", default="")
    ap.add_argument("--model-dir", default=str(WORK / "models" / "easyocr"))
    ap.add_argument("--network-dir", default=str(WORK / "models" / "easyocr_network"))
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    Path(args.model_dir).mkdir(parents=True, exist_ok=True)
    Path(args.network_dir).mkdir(parents=True, exist_ok=True)
    import easyocr
    import torch

    image = Path(args.image).resolve()
    langs = [x.strip() for x in args.langs.split(",") if x.strip()]
    proc = psutil.Process()
    peak = proc.memory_info().rss
    t0 = time.perf_counter()
    reader = easyocr.Reader(
        langs, gpu=False, model_storage_directory=args.model_dir,
        user_network_directory=args.network_dir, download_enabled=False, verbose=False,
        quantize=False,
    )
    t_init = time.perf_counter()
    peak = max(peak, proc.memory_info().rss)
    result = reader.readtext(str(image), detail=1, paragraph=False)
    t1 = time.perf_counter()
    peak = max(peak, proc.memory_info().rss)
    lines = [str(r[1]) for r in result]
    text = "\n".join(lines)
    scores = [float(r[2]) for r in result]
    txt = OUT / f"{args.tag}.txt"
    txt.write_text(text, encoding="utf-8")
    # Record which model files were actually used.
    model_files = []
    for f in sorted(Path(args.model_dir).glob("*.pth")):
        h = hashlib.sha256(f.read_bytes()).hexdigest()
        model_files.append({"file": f.name, "sizeBytes": f.stat().st_size, "sha256": h})
    meta = {
        "tag": args.tag,
        "engine": "EasyOCR (PyTorch CPU, CRAFT detector + CRNN recogniser)",
        "easyocrVersion": getattr(easyocr, "__version__", "unknown"),
        "torchVersion": torch.__version__,
        "langs": langs,
        "image": str(image).replace(str(REPO) + "\\", "").replace("\\", "/"),
        "imageSha256": hashlib.sha256(image.read_bytes()).hexdigest(),
        "timingMs": {"init": round((t_init - t0) * 1000), "inference": round((t1 - t_init) * 1000),
                     "total": round((t1 - t0) * 1000)},
        "peakRssMB": round(peak / 1048576, 1),
        "boxes": len(result),
        "meanScore": round(sum(scores) / len(scores), 4) if scores else None,
        "modelFiles": model_files,
        "textFile": str(txt).replace(str(REPO) + "\\", "").replace("\\", "/"),
    }
    if args.gt:
        gt = json.loads(Path(args.gt).read_text(encoding="utf-8"))
        meta["metrics"] = evaluate(gt, text)
    (OUT / f"{args.tag}.meta.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    m = meta.get("metrics", {})
    print(
        f"{args.tag}: init={meta['timingMs']['init']}ms infer={meta['timingMs']['inference']}ms boxes={len(result)} "
        f"rss={meta['peakRssMB']}MB CER={m.get('cer','-')} WER={m.get('wer','-')} "
        f"amt={m.get('amounts_exact','-')}/{m.get('amounts_total','-')} chk={m.get('checklist_passed','-')}/{m.get('checklist_total','-')} "
        f"hall={m.get('hallucinated_numeric_tokens','-')}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
