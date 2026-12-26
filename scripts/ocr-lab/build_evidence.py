#!/usr/bin/env python3
"""Assemble compact, machine-readable evidence for docs/ocr/evidence/ from the
raw benchmark outputs in `_work/ocr-lab/out/`.
"""
from __future__ import annotations

import json
import platform
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
OUT = WORK / "out"
EV = REPO / "docs" / "ocr" / "evidence"
EV.mkdir(parents=True, exist_ok=True)


def load(p: Path, default=None):
    return json.loads(p.read_text(encoding="utf-8")) if p.exists() else default


def main() -> int:
    env = {
        "host_os": platform.platform(),
        "cpu": "AMD Ryzen 5 PRO 2400G (4 cores / 8 threads)",
        "ram_gb": 14.9,
        "gpu": "none used (CPU only)",
        "node": "v22.11.0",
        "python": platform.python_version(),
        "measured_on": "2026-12-24 (Asia/Tehran)",
        "no_paid_api": True,
        "no_secrets": True,
    }
    runs = []
    tess = load(OUT / "bench_tesseract.json", [])
    for r in tess:
        runs.append({
            "engine": "tesseract.js", "variant": f"tessdata_{r['model']}", "lang": r["lang"],
            "psm": r["psm"], "preprocess": r["variant"], "dataset": "synthetic-fa" if r["tag"].startswith("fa-") else "synthetic-latin",
            "tag": r["tag"], "cer": r["cer"], "wer": r["wer"],
            "amounts_exact": r.get("amounts_exact"), "amounts_total": r.get("amounts_total"),
            "codes_exact": r.get("codes_exact"), "codes_total": r.get("codes_total"),
            "unit_count_exact": r.get("unit_count_exact"),
            "line_order_exact": r.get("line_order_exact"),
            "checklist": f"{r.get('checklist_passed')}/{r.get('checklist_total')}",
            "hallucinated_numeric_tokens": r.get("hallucinated_numeric_tokens"),
            "ms_total": r["ms"]["total"], "peak_rss_mb": r["peakRssMB"],
            "confidence": r.get("confidence"),
            "text_file": r["text_file"],
        })
    for sub, tags in (
        ("rapid", ["rapid-arabic-fa", "rapid-arabic-rtl-fa", "rapid-arabic-rtl-latin",
                   "rapid-arabic-rtl-fa-app_gray", "rapid-default-fa"]),
        ("easyocr", ["easyocr-fa"]),
    ):
        for tag in tags:
            m = load(OUT / sub / f"{tag}.meta.json")
            if not m:
                continue
            mt = m["metrics"]
            runs.append({
                "engine": "rapidocr" if sub == "rapid" else "easyocr",
                "config": m.get("config") or ",".join(m.get("langs", [])),
                "rtl_fix": m.get("rtlFix"), "tag": tag,
                "dataset": "synthetic-latin" if "latin" in tag else "synthetic-fa",
                "cer": mt["cer"], "wer": mt["wer"],
                "amounts_exact": mt.get("amounts_exact"), "amounts_total": mt.get("amounts_total"),
                "codes_exact": mt.get("codes_exact"), "codes_total": mt.get("codes_total"),
                "unit_count_exact": mt.get("unit_count_exact"), "line_order_exact": mt.get("line_order_exact"),
                "checklist": f"{mt.get('checklist_passed')}/{mt.get('checklist_total')}",
                "hallucinated_numeric_tokens": mt.get("hallucinated_numeric_tokens"),
                "ms_total": m["timingMs"]["total"], "peak_rss_mb": m["peakRssMB"],
                "confidence_mean": m.get("meanScore"),
            })
    # Handwriting (GNHK) Tesseract
    tg = load(OUT / "handwriting" / "tess_gnhk.json")
    if tg:
        for k, v in tg["page_aggregate"].items():
            runs.append({"engine": "tesseract.js", "variant": "tessdata_best", "lang": "eng", "config": k,
                         "dataset": "gnhk-real-handwriting-pages", "cer": v["pooled_cer"], "wer": v["mean_wer"],
                         "pages": v["pages"], "ms": v["mean_recognize_ms"], "peak_rss_mb": v["peakRssMB"]})
        w = tg["word_aggregate"]
        runs.append({"engine": "tesseract.js", "variant": "tessdata_best", "lang": "eng", "config": "word crops psm7",
                     "dataset": "gnhk-real-handwriting-words", "cer": w["pooled_cer"],
                     "word_exact_accuracy": w["exact_accuracy"], "words": w["words"],
                     "ms": w["mean_recognize_ms"], "peak_rss_mb": w["peakRssMB"]})
    # Real ocr-data (mr3z4 / khatt)
    real = load(OUT / "handwriting" / "real_ocrdata.json")
    if real:
        t = real["tesseract_fas_mr3z4"]
        runs.append({"engine": "tesseract.js", "variant": "tessdata_best", "lang": "fas", "config": "mr3z4 pages psm3",
                     "dataset": "mr3z4-real-fa-handwriting", "cer": t["pooled_cer"], "wer": t["mean_wer"],
                     "pages": t["pages"], "ms": t["mean_recognize_ms"], "peak_rss_mb": t["peakRssMB"]})
        for src in ("mr3z4", "khatt"):
            r = real.get(f"rapidocr_arabic_{src}")
            if r:
                runs.append({"engine": "rapidocr", "variant": "arabic_PP-OCRv5_mobile_rec ONNX",
                             "config": f"{src} + rtl fix", "dataset": f"{src}-real-handwriting",
                             "cer": r["pooled_cer"], "wer": r["mean_wer"], "samples": r["samples"],
                             "ms": r["mean_ms"], "peak_rss_mb": real["rapidocr_config"]["peakRssMB"]})
    # TrOCR
    tr = load(OUT / "handwriting" / "trocr_gnhk.json")
    if tr:
        a = tr["aggregate"]
        runs.append({"engine": "trocr", "variant": "microsoft/trocr-small-handwritten", "config": "greedy, 4 threads",
                     "dataset": "gnhk-real-handwriting-words", "cer": a["pooled_cer"],
                     "word_exact_accuracy": a["exact_accuracy"], "words": a["words"],
                     "ms": a["mean_ms_per_word"], "peak_rss_mb": a["peakRssMB"]})
    # EasyOCR GNHK
    eg = load(OUT / "handwriting" / "easyocr_gnhk.json")
    if eg:
        runs.append({"engine": "easyocr", "variant": "english_g2", "dataset": "gnhk-real-handwriting-pages",
                     "cer": eg["page_aggregate"]["pooled_cer"], "wer": eg["page_aggregate"]["mean_wer"],
                     "pages": eg["page_aggregate"]["pages"], "peak_rss_mb": eg["peakRssMB"]})
        runs.append({"engine": "easyocr", "variant": "english_g2", "dataset": "gnhk-real-handwriting-words",
                     "cer": eg["word_aggregate"]["pooled_cer"],
                     "word_exact_accuracy": eg["word_aggregate"]["exact_accuracy"],
                     "words": eg["word_aggregate"]["words"], "peak_rss_mb": eg["peakRssMB"]})

    # Engine survey matrix (run = measured; research = docs only; not-run = no feasible local run)
    survey = [
        {"engine": "Tesseract.js 6.0.1 (tessdata_best/fast, fas/eng)", "run": "yes", "license": "Apache-2.0",
         "offline": "yes", "android": "n/a (WASM run; app uses native tesseract4android with same weights)", "handwriting": "tested; weak (GNHK page CER 0.65, word CER 0.65)"},
        {"engine": "RapidOCR 1.4.4 + PaddleOCR arabic_PP-OCRv5_mobile_rec ONNX", "run": "yes", "license": "Apache-2.0 (RapidOCR, PaddleOCR)",
         "offline": "yes", "android": "not tested (ONNXRuntime; feasible in principle)", "handwriting": "tested; weak (mr3z4 page CER 0.79; khatt line CER 0.66)"},
        {"engine": "EasyOCR 1.7.2 (fa -> arabic_g1)", "run": "yes", "license": "Apache-2.0",
         "offline": "yes", "android": "not tested (PyTorch; heavy)", "handwriting": "not run on handwriting (CPU cost); printed fa CER 0.63 on synthetic"},
        {"engine": "TrOCR small handwritten (microsoft/trocr-small-handwritten)", "run": "no - attempt blocked by weight download speed", "license": "MIT (model card)",
         "offline": "after download: yes", "android": "not tested (PyTorch/ONNX)",
         "handwriting": "English-only; prepared 48 GNHK word crops and fixed tokenizer loading (transformers 4.46.3, sentencepiece, use_fast=False), but HF weight download reached 10.2 MB of 245.9 MB in 500 s (~20 KB/s) and was stopped - NOT RUN"},
        {"engine": "PaddleOCR (full pipeline, PP-OCRv5)", "run": "no (only its ONNX rec used through RapidOCR)", "license": "Apache-2.0",
         "offline": "yes", "note": "PaddleOCR install not attempted; the same Arabic rec model was run via RapidOCR; dedicated Persian model not found in official model list"},
        {"engine": "Ketab OCR (iw4p/ketab-ocr)", "run": "no", "license": "open-source (verify repo licence before commercial use)",
         "note": "Printed Persian book-line OCR, pip/HF; not run (time); claims 83% exact number lines on v8 reader (vendor claim, unverified)"},
        {"engine": "FarsiOCR (stafazzoli/FarsiOCR)", "run": "no", "license": "open-source GitHub (verify)",
         "note": "Tesseract 5.1 wrapper, not a commercial API; not run; FastOCR SaaS (api.fastocr.org, 20 free pages/month) is a different product; not evaluated"},
        {"engine": "Unlimited OCR (Baidu, open-source 3B VLM; Unlimited OCR 2)", "run": "no", "license": "verify GitHub/HF licence (model card not asserted)",
         "note": "Not a cloud OCR API by default: 3B VLM for long-horizon document parsing; reference inference on NVIDIA A800-80GB / SGLang; Baidu AI Cloud TextMind offers a hosted edition. CPU box cannot run it; no paid API used."},
        {"engine": "OpenEmbed (UCSC-VLAA, 0.8B-9B multimodal embedding)", "run": "no", "license": "open (see repo)",
         "note": "Not an OCR engine: multimodal retrieval/embedding models for search (OCR-2 semantic search), needs GPU (demo ~10 GB for T4 fp32); not evaluated"},
        {"engine": "OpenCode Go", "run": "no", "license": "commercial subscription $10/mo; API at /inference/go",
         "note": "Coding-agent subscription with API; not an OCR product; not recommended; no live call made"},
        {"engine": "Gemma 4 E2B local VLM (existing app option)", "run": "no", "license": "Apache-2.0 (metadata only)",
         "note": "On-device LiteRT-LM; download/inference not verified in this task; needs Android 11+/arm64; no OCR accuracy measured"},
        {"engine": "PaddleOCR Persian / other HF Persian HTR (e.g. RayR1/trocr-base-arabic-handwritten)", "run": "no",
         "note": "No official Persian-specific PaddleOCR model found; Arabic TrOCR exists on HF; no Persian handwriting GT images were downloaded at run time (mr3z4/khatt were only staged late), so not run"},
    ]
    evidence = {
        "schema_version": "1.0",
        "generated_at": "2026-12-24",
        "environment": env,
        "datasets": {
            "synthetic-fa": "v1 synthetic invoice, 1500x1800 PNG, Tahoma RTL, Persian digits with U+066C separators, 17 field checks, 12 amounts",
            "synthetic-latin": "same invoice with ASCII digits and ',' separators (control)",
            "gnhk-real-handwriting-pages": "6 camera-photo GNHK English handwritten pages (CC-BY-4.0); page-level GT",
            "gnhk-real-handwriting-words": "48 annotated GNHK word crops from those 6 pages (6px padding)",
            "mr3z4-real-fa-handwriting": "4 real Persian handwritten pages from _work/ocr-data manifest_real (test split, ids page_0451/0810/0859/1038); GT from manifest; dataset CC-BY-NC-SA-4.0 (research only)",
            "khatt-real-handwriting": "4 real Arabic handwritten lines (test split) from _work/ocr-data manifest_real; rapidocr only",
        },
        "metric_definitions": {
            "cer": "Levenshtein / reference chars after normalisation (Persian/Arabic digits -> ASCII, Arabic letter variants, ZWNJ/bidi removed, whitespace collapsed)",
            "wer": "Levenshtein / reference tokens",
            "amounts_exact": "GT amount appears as a complete numeric token (thousands separators ignored) - strict",
            "checklist": "17 field/substring checks (same as v1 evaluate-invoice.mjs) on compact normalised text",
            "hallucinated_numeric_tokens": ">=4-digit OCR numeric tokens not present in GT allowed numeric set; includes digit-misreads and truncated fragments (classified in ocr-error-analysis.json)",
        },
        "measured_runs": runs,
        "engine_survey": survey,
        "limitations": [
            "tesseract.js is the WASM build; the app uses native tesseract4android with the same tessdata_best weights - per-phone timing may differ",
            "synthetic invoice is rendered clean text; real camera invoices are not yet benchmarked for a full invoice (ocr-data collected handwritten/printed samples, not a Persian invoice with prices)",
            "latency measured on this Windows CPU with other jobs running; treat as indicative",
            "No paid API and no secret was used; no live vendor API was called",
            "TrOCR (microsoft/trocr-small-handwritten) was NOT run: weight download stalled at 10.2/245.9 MB in 500 s; tokenizer loading itself was fixed (transformers 4.46.3 + sentencepiece + use_fast=False)",
        ],
    }
    (EV / "benchmark-summary.json").write_text(json.dumps(evidence, ensure_ascii=False, indent=2), encoding="utf-8")
    print("runs:", len(runs), "->", EV / "benchmark-summary.json")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
