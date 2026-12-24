#!/usr/bin/env python3
"""RapidOCR (ONNXRuntime, CPU) runner for the OCR lab.

Two configurations:
  * `default`  - RapidOCR 1.4.4 bundled PP-OCRv4 Chinese+English detector/recogniser
  * `arabic`   - same detector, recogniser replaced by PaddleOCR
                 `arabic_PP-OCRv5_mobile_rec` ONNX (PaddlePaddle, Apache-2.0).
                 Arabic-script recogniser; Persian has extra letters
                 (پ چ ژ گ) that are not in the Arabic charset, so this is a
                 *proxy* for Persian, not a Persian-specific model.

Usage:
  python run_rapidocr.py --image <png> --rec arabic --tag rapid-arabic-fa --gt <gt.json>
Outputs: _work/ocr-lab/out/rapid/<tag>.txt + .meta.json
"""
from __future__ import annotations

import argparse
import hashlib
import json
import platform
import re
import sys
import time
from pathlib import Path

import psutil

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
OUT = WORK / "out" / "rapid"
MODELS = WORK / "models"
sys.path.insert(0, str(HERE))
from metrics import evaluate  # noqa: E402

_LTR_RUN = re.compile(
    r"[0-9A-Za-z\u06F0-\u06F9\u0660-\u0669]+(?:[.,/:\-][0-9A-Za-z\u06F0-\u06F9\u0660-\u0669]+)*"
)


def visual_to_logical(text: str) -> str:
    """Undo visual (LTR) ordering emitted by the PaddleOCR Arabic recogniser.

    The model returns each RTL line in visual left-to-right order. Reversing
    the whole line restores logical order, then each Latin/digit run is
    reversed back because numbers/Latin always read left-to-right.
    """
    out = []
    for line in text.splitlines():
        rev = line[::-1]
        out.append(_LTR_RUN.sub(lambda m: m.group(0)[::-1], rev))
    return "\n".join(out)


def sha256(p: Path) -> str:
    h = hashlib.sha256()
    h.update(p.read_bytes())
    return h.hexdigest()


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--image", required=True)
    ap.add_argument("--rec", choices=["default", "arabic"], default="arabic")
    ap.add_argument("--tag", required=True)
    ap.add_argument("--gt", default="")
    ap.add_argument("--rtl-fix", action="store_true", help="apply visual_to_logical() before scoring")
    args = ap.parse_args()
    OUT.mkdir(parents=True, exist_ok=True)
    import cv2
    import onnxruntime as ort
    import rapidocr_onnxruntime
    from rapidocr_onnxruntime import RapidOCR

    image = Path(args.image).resolve()
    model_file = MODELS / "arabic_PP-OCRv5_mobile_rec.onnx"
    keys_file = MODELS / "arabic_rec_keys.txt"
    kwargs = {}
    if args.rec == "arabic":
        kwargs = {"rec_model_path": str(model_file), "rec_keys_path": str(keys_file)}
    proc = psutil.Process()
    peak = proc.memory_info().rss
    t0 = time.perf_counter()
    engine = RapidOCR(**kwargs)
    t_init = time.perf_counter()
    result, elapse = engine(str(image))
    t1 = time.perf_counter()
    peak = max(peak, proc.memory_info().rss)
    res = result or []
    lines = [str(r[1]) for r in res]
    text = "\n".join(lines)
    if args.rtl_fix:
        text = visual_to_logical(text)
        lines = text.splitlines()
    scores = [float(r[2]) for r in res if len(r) > 2]
    txt = OUT / f"{args.tag}.txt"
    txt.write_text(text, encoding="utf-8")
    meta = {
        "tag": args.tag,
        "engine": "RapidOCR (rapidocr_onnxruntime) + PaddleOCR models on ONNXRuntime CPU",
        "rapidocrVersion": getattr(rapidocr_onnxruntime, "__version__", "unknown"),
        "onnxruntimeVersion": ort.__version__,
        "opencvVersion": cv2.__version__,
        "python": platform.python_version(),
        "config": args.rec,
        "rtlFix": bool(args.rtl_fix),
        "recModel": "arabic_PP-OCRv5_mobile_rec (PaddlePaddle HF ONNX)" if args.rec == "arabic" else "rapidocr bundled ch_PP-OCRv4_rec_infer",
        "recModelFile": model_file.name if args.rec == "arabic" else None,
        "recModelSizeBytes": model_file.stat().st_size if args.rec == "arabic" else None,
        "recModelSha256": sha256(model_file) if args.rec == "arabic" else None,
        "detModel": "ch_PP-OCRv4_det_infer.onnx (bundled)",
        "clsModel": "ch_ppocr_mobile_v2.0_cls_infer.onnx (bundled)",
        "language": "ar (Arabic script; proxy for fa)" if args.rec == "arabic" else "ch/en",
        "image": str(image).replace(str(REPO) + "\\", "").replace("\\", "/"),
        "imageSha256": sha256(image),
        "timingMs": {
            "init": round((t_init - t0) * 1000),
            "inference": round((t1 - t_init) * 1000),
            "total": round((t1 - t0) * 1000),
        },
        "peakRssMB": round(peak / 1048576, 1),
        "boxes": len(res),
        "meanScore": round(sum(scores) / len(scores), 4) if scores else None,
        "textFile": str(txt).replace(str(REPO) + "\\", "").replace("\\", "/"),
    }
    if args.gt:
        gt = json.loads(Path(args.gt).read_text(encoding="utf-8"))
        meta["metrics"] = evaluate(gt, text)
    (OUT / f"{args.tag}.meta.json").write_text(json.dumps(meta, ensure_ascii=False, indent=2), encoding="utf-8")
    m = meta.get("metrics", {})
    print(
        f"{args.tag}: {meta['timingMs']['inference']}ms boxes={len(res)} rss={meta['peakRssMB']}MB "
        f"CER={m.get('cer', '-')} WER={m.get('wer', '-')} amt={m.get('amounts_exact', '-')}/{m.get('amounts_total', '-')} "
        f"chk={m.get('checklist_passed', '-')}/{m.get('checklist_total', '-')} hall={m.get('hallucinated_numeric_tokens', '-')}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
