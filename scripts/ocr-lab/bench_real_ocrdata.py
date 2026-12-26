#!/usr/bin/env python3
"""Evaluate on the real samples collected by the ocr-data agent
(`_work/ocr-data/manifest_real.json`, read-only; files are copied/prepared
under `_work/ocr-lab/datasets/real_ocrdata/`).

Sources used:
  * mr3z4  - real handwritten Persian notebook pages (fa, page-level GT)
  * khatt  - real handwritten Arabic paragraph lines (ar, line-level GT)

Engines:
  * Tesseract.js tessdata_best `fas` (PSM 3) on mr3z4 pages
  * RapidOCR + PaddleOCR arabic_PP-OCRv5_mobile_rec, visual->logical RTL fix,
    on mr3z4 pages and khatt lines

Output: _work/ocr-lab/out/handwriting/real_ocrdata.json
"""
from __future__ import annotations

import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path

from PIL import Image

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
DS = WORK / "datasets" / "real_ocrdata"
OUT = WORK / "out" / "handwriting"
NODE = Path(r"C:\dev\tools\node\node-v22.11.0-win-x64\node.exe")
sys.path.insert(0, str(HERE))
from metrics import evaluate, levenshtein, normalize_text  # noqa: E402
from run_rapidocr import visual_to_logical  # noqa: E402


def prepare(manifest: dict, source: str, n: int) -> list[dict]:
    DS.mkdir(parents=True, exist_ok=True)
    rows = [s for s in manifest["samples"] if s["source"] == source and s["split"] == "test"]
    rows.sort(key=lambda s: s["id"])
    out = []
    for s in rows[:n]:
        src = REPO / "_work" / "ocr-data" / s["image_path"]
        im = Image.open(src).convert("RGB")
        long_side = max(im.size)
        if long_side > 2200:
            sc = 2200 / long_side
            im = im.resize((round(im.width * sc), round(im.height * sc)), Image.Resampling.LANCZOS)
        dst = DS / f"{s['id']}.jpg"
        im.save(dst, quality=92)
        out.append({"id": s["id"], "image": str(dst), "gt_text": s["gt_text"], "language": s["language"],
                    "source": source, "width": im.width, "height": im.height,
                    "license": s.get("license"), "source_url": s.get("source_url")})
    return out


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--n-mr3z4", type=int, default=4)
    ap.add_argument("--n-khatt", type=int, default=4)
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    manifest = json.loads((REPO / "_work" / "ocr-data" / "manifest_real.json").read_text(encoding="utf-8"))
    mr = prepare(manifest, "mr3z4", args.n_mr3z4)
    kh = prepare(manifest, "khatt", args.n_khatt)
    result = {"dataset": "real samples from _work/ocr-data/manifest_real.json", "mr3z4": mr, "khatt": kh,
              "mr3z4_gt_source": "MR3z4/persian-handwriting-ocr (CC-BY-NC-SA-4.0; research only, not for commercial use)",
              "khatt_gt_source": "Khatt (Teklia) Arabic handwriting (see ocr-data manifest for licence)"}

    # ---------------- Tesseract on mr3z4 pages ---------------------------
    jobs = [{"tag": f"real-{p['id']}-tess-fas-psm3", "image": p["image"], "lang": "fas",
             "modelDir": str(WORK / "models" / "best"), "psm": 3} for p in mr]
    jf = OUT / "_jobs_real_mr3z4_tess.json"
    jf.write_text(json.dumps(jobs, ensure_ascii=False, indent=1), encoding="utf-8")
    sub = OUT / "real_tess"
    t0 = time.time()
    p = subprocess.run([str(NODE), str(HERE / "run_tesseract_batch.mjs"), "--jobs", str(jf), "--out", str(sub)],
                       capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=2400)
    if p.returncode != 0:
        raise RuntimeError(p.stdout[-2000:] + "\n" + p.stderr[-2000:])
    (OUT / "real_tess.log").write_text(p.stdout + p.stderr, encoding="utf-8")
    batch = json.loads((sub / "_batch.json").read_text(encoding="utf-8"))
    tess_rows = []
    for item, page in zip(batch["jobs"], mr):
        m = evaluate({"reference_text": page["gt_text"], "language": "fa"}, item["text"])
        tess_rows.append({"id": page["id"], "cer": m["cer"], "wer": m["wer"], "ref_chars": m["reference_chars"],
                          "out_chars": m["output_chars"], "confidence": item["confidence"],
                          "recognizeMs": item["recognizeMs"]})
        print(f"TESS {page['id']}: CER={m['cer']:.4f} WER={m['wer']:.4f} conf={item['confidence']:.0f}", flush=True)
    ref = sum(r["ref_chars"] for r in tess_rows)
    result["tesseract_fas_mr3z4"] = {
        "pages": len(tess_rows), "pooled_cer": round(sum(r["cer"] * r["ref_chars"] for r in tess_rows) / max(1, ref), 4),
        "mean_wer": round(sum(r["wer"] for r in tess_rows) / len(tess_rows), 4),
        "mean_recognize_ms": round(sum(r["recognizeMs"] for r in tess_rows) / len(tess_rows)),
        "peakRssMB": batch["peakRssMB"], "rows": tess_rows,
    }

    # ---------------- RapidOCR (Arabic model) on mr3z4 + khatt -----------
    import psutil
    from rapidocr_onnxruntime import RapidOCR
    proc = psutil.Process()
    peak = proc.memory_info().rss
    t = time.perf_counter()
    engine = RapidOCR(
        rec_model_path=str(WORK / "models" / "arabic_PP-OCRv5_mobile_rec.onnx"),
        rec_keys_path=str(WORK / "models" / "arabic_rec_keys.txt"),
    )
    init_ms = round((time.perf_counter() - t) * 1000)
    rapid_rows = []
    for page in mr + kh:
        t = time.perf_counter()
        res, _ = engine(page["image"])
        ms = round((time.perf_counter() - t) * 1000)
        peak = max(peak, proc.memory_info().rss)
        text = visual_to_logical("\n".join(str(r[1]) for r in (res or [])))
        m = evaluate({"reference_text": page["gt_text"], "language": page["language"]}, text)
        row = {"id": page["id"], "source": page["source"], "cer": m["cer"], "wer": m["wer"],
               "ref_chars": m["reference_chars"], "out_chars": m["output_chars"], "ms": ms,
               "mean_score": round(sum(float(r[2]) for r in (res or [])) / max(1, len(res or [])), 3)}
        rapid_rows.append(row)
        print(f"RAPID {page['id']}: CER={m['cer']:.4f} WER={m['wer']:.4f} {ms}ms", flush=True)
    for src in ("mr3z4", "khatt"):
        rows = [r for r in rapid_rows if r["source"] == src]
        ref = sum(r["ref_chars"] for r in rows)
        result[f"rapidocr_arabic_{src}"] = {
            "samples": len(rows),
            "pooled_cer": round(sum(r["cer"] * r["ref_chars"] for r in rows) / max(1, ref), 4),
            "mean_wer": round(sum(r["wer"] for r in rows) / len(rows), 4),
            "mean_ms": round(sum(r["ms"] for r in rows) / len(rows)),
            "rows": rows,
        }
    result["rapidocr_config"] = {
        "model": "PaddleOCR arabic_PP-OCRv5_mobile_rec (ONNX) + RapidOCR det/cls",
        "initMs": init_ms, "peakRssMB": round(peak / 1048576, 1), "rtlFix": "visual_to_logical per line",
    }
    (OUT / "real_ocrdata.json").write_text(json.dumps(result, ensure_ascii=False, indent=2), encoding="utf-8")
    print("RAPID:", json.dumps({k: {kk: vv for kk, vv in v.items() if kk != "rows"} for k, v in result.items() if k.startswith("rapidocr_") and isinstance(v, dict) and "rows" in v}))
    print("TESS:", json.dumps({k: v for k, v in result["tesseract_fas_mr3z4"].items() if k != "rows"}))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
