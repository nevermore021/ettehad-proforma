#!/usr/bin/env python3
"""EasyOCR (English, PyTorch CPU) on the GNHK real handwriting subset:
6 page photos (page-level CER/WER) and 48 annotated word crops.

Output: _work/ocr-lab/out/handwriting/easyocr_gnhk.json
"""
from __future__ import annotations

import json
import sys
import time
from pathlib import Path

import psutil

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
DS = WORK / "datasets" / "gnhk"
OUT = WORK / "out" / "handwriting"
sys.path.insert(0, str(HERE))
from metrics import evaluate, levenshtein, normalize_text  # noqa: E402


def main() -> int:
    import easyocr
    import torch
    from PIL import Image

    OUT.mkdir(parents=True, exist_ok=True)
    model_dir = WORK / "models" / "easyocr"
    network_dir = WORK / "models" / "easyocr_network"
    proc = psutil.Process()
    peak = proc.memory_info().rss
    t0 = time.perf_counter()
    reader = easyocr.Reader(
        ["en"], gpu=False, model_storage_directory=str(model_dir),
        user_network_directory=str(network_dir), download_enabled=False, verbose=False,
        quantize=False,
    )
    t_load = time.perf_counter()
    peak = max(peak, proc.memory_info().rss)

    pages = json.loads((DS / "pages_manifest.json").read_text(encoding="utf-8"))
    page_rows = []
    for p in pages:
        img = Image.open(DS / "pages_ready" / f"{p['id']}.png").convert("RGB")
        t = time.perf_counter()
        res = reader.readtext(img, detail=1, paragraph=False)
        ms = round((time.perf_counter() - t) * 1000)
        text = "\n".join(str(r[1]) for r in res)
        gt = json.loads((WORK / p["gt"]).read_text(encoding="utf-8"))
        m = evaluate(gt, text)
        page_rows.append({"page": p["id"], "cer": m["cer"], "wer": m["wer"],
                          "ref_chars": m["reference_chars"], "out_chars": m["output_chars"],
                          "confidence": round(sum(float(r[2]) for r in res) / max(1, len(res)), 3),
                          "ms": ms, "boxes": len(res), "text": text})
        print(f"page {p['id']}: CER={m['cer']:.4f} WER={m['wer']:.4f} {ms}ms", flush=True)

    words = json.loads((DS / "words_manifest.json").read_text(encoding="utf-8"))
    word_rows = []
    for i, w in enumerate(words):
        img = Image.open(WORK / w["crop"]).convert("RGB")
        t = time.perf_counter()
        res = reader.readtext(img, detail=1, paragraph=False)
        ms = round((time.perf_counter() - t) * 1000)
        hyp = " ".join(str(r[1]) for r in res).strip()
        nr, nh = normalize_text(w["text"]), normalize_text(hyp)
        word_rows.append({"id": w["id"], "page": w["page"], "ref": w["text"], "hyp": hyp,
                          "cer": round(levenshtein(nr, nh) / max(1, len(nr)), 4),
                          "exact": nr == nh, "ms": ms})
        if (i + 1) % 8 == 0:
            print(f"{i+1}/{len(words)} word crops done", flush=True)
    peak = max(peak, proc.memory_info().rss)
    total_ref = sum(max(1, len(normalize_text(w["text"]))) for w in words)
    total_ed = sum(levenshtein(normalize_text(w["text"]), normalize_text(r["hyp"])) for w, r in zip(words, word_rows))
    ref_chars = sum(r["ref_chars"] for r in page_rows)
    page_agg = {
        "pages": len(page_rows),
        "pooled_cer": round(sum(r["cer"] * r["ref_chars"] for r in page_rows) / max(1, ref_chars), 4),
        "mean_wer": round(sum(r["wer"] for r in page_rows) / len(page_rows), 4),
        "mean_ms": round(sum(r["ms"] for r in page_rows) / len(page_rows)),
    }
    word_agg = {
        "words": len(words), "pooled_cer": round(total_ed / total_ref, 4),
        "exact_accuracy": round(sum(1 for r in word_rows if r["exact"]) / len(words), 4),
        "mean_ms_per_word": round(sum(r["ms"] for r in word_rows) / len(word_rows), 1),
    }
    (OUT / "easyocr_gnhk.json").write_text(json.dumps({
        "dataset": "GNHK real handwritten English pages + word crops (6 pages / 48 words), CC-BY-4.0",
        "engine": "EasyOCR 1.7.2, PyTorch CPU, detector craft, recognizer english_g2 (lang='en')",
        "easyocrVersion": getattr(easyocr, "__version__", "unknown"),
        "torchVersion": torch.__version__,
        "modelLoadMs": round((t_load - t0) * 1000),
        "peakRssMB": round(peak / 1048576, 1),
        "page_aggregate": page_agg, "word_aggregate": word_agg,
        "page_results": page_rows, "word_results": word_rows,
    }, ensure_ascii=False, indent=2), encoding="utf-8")
    print("PAGE:", json.dumps(page_agg))
    print("WORD:", json.dumps(word_agg))
    print("RSS", round(peak / 1048576, 1), "MB")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
