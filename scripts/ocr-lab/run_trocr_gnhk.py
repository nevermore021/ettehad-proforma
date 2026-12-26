#!/usr/bin/env python3
"""TrOCR (microsoft/trocr-small-handwritten, PyTorch CPU) on the 48 GNHK
annotated handwriting word crops. Word-level CER / exact accuracy.

Model: https://huggingface.co/microsoft/trocr-small-handwritten
(~246 MB pytorch_model.bin, MIT licence per model card).

Usage: python run_trocr_gnhk.py [--limit N]
Outputs: _work/ocr-lab/out/handwriting/trocr_gnhk.json
"""
from __future__ import annotations

import argparse
import json
import sys
import time
from pathlib import Path

import psutil
import torch
from PIL import Image
from transformers import TrOCRProcessor, VisionEncoderDecoderModel

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
DS = WORK / "datasets" / "gnhk"
OUT = WORK / "out" / "handwriting"
MODEL = "microsoft/trocr-small-handwritten"
sys.path.insert(0, str(HERE))
from metrics import levenshtein, normalize_text  # noqa: E402


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--limit", type=int, default=0)
    ap.add_argument("--model", default=MODEL)
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    words = json.loads((DS / "words_manifest.json").read_text(encoding="utf-8"))
    if args.limit:
        words = words[: args.limit]
    proc = psutil.Process()
    peak = proc.memory_info().rss
    torch.set_num_threads(4)
    t0 = time.perf_counter()
    # This checkpoint ships a SentencePiece tokenizer; use_fast=False avoids a
    # transformers>=4.46 slow->fast conversion bug (tiktoken parsing of the SP model).
    processor = TrOCRProcessor.from_pretrained(args.model, use_fast=False)
    model = VisionEncoderDecoderModel.from_pretrained(args.model)
    model.eval()
    t_load = time.perf_counter()
    peak = max(peak, proc.memory_info().rss)
    rows = []
    for i, w in enumerate(words):
        img = Image.open(WORK / w["crop"]).convert("RGB")
        t = time.perf_counter()
        pixel_values = processor(images=img, return_tensors="pt").pixel_values
        with torch.inference_mode():
            ids = model.generate(pixel_values, max_new_tokens=24, num_beams=1)
        hyp = processor.batch_decode(ids, skip_special_tokens=True)[0].strip()
        ms = round((time.perf_counter() - t) * 1000)
        nr, nh = normalize_text(w["text"]), normalize_text(hyp)
        rows.append({"id": w["id"], "page": w["page"], "ref": w["text"], "hyp": hyp,
                     "cer": round(levenshtein(nr, nh) / max(1, len(nr)), 4),
                     "exact": nr == nh, "ms": ms})
        if (i + 1) % 8 == 0:
            print(f"{i+1}/{len(words)} words; last: {w['text']!r} -> {hyp!r}", flush=True)
    peak = max(peak, proc.memory_info().rss)
    total_ref = sum(max(1, len(normalize_text(w["text"]))) for w in words)
    total_ed = sum(levenshtein(normalize_text(w["text"]), normalize_text(r["hyp"])) for w, r in zip(words, rows))
    agg = {
        "words": len(words),
        "pooled_cer": round(total_ed / total_ref, 4),
        "exact_accuracy": round(sum(1 for r in rows if r["exact"]) / len(words), 4),
        "mean_ms_per_word": round(sum(r["ms"] for r in rows) / len(rows), 1),
        "model_load_ms": round((t_load - t0) * 1000),
        "peakRssMB": round(peak / 1048576, 1),
        "model": args.model,
        "transformersVersion": __import__("transformers").__version__,
        "torchVersion": torch.__version__,
        "threads": 4,
    }
    (OUT / "trocr_gnhk.json").write_text(json.dumps({
        "dataset": "GNHK real handwritten English word crops (48, 6 pages), CC-BY-4.0",
        "aggregate": agg, "results": rows,
        "note": "Greedy decoding (num_beams=1), max_new_tokens=24, CPU 4 threads. Word crops are the GNHK annotated polygons + 6px padding.",
    }, ensure_ascii=False, indent=2), encoding="utf-8")
    print(json.dumps(agg))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
