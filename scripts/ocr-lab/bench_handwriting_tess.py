#!/usr/bin/env python3
"""Tesseract (tesseract.js, tessdata_best eng) on the real GNHK handwriting
subset: 6 camera-photo pages (page-level CER/WER) + 48 annotated word crops
(word-level CER / exact accuracy).

Page images are resized to max side 2200 and passed through the same
grayscale/contrast step as the app pipeline (Pillow emulation).

Output: _work/ocr-lab/out/handwriting/tess_gnhk.json
"""
from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageEnhance, ImageOps

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
DS = WORK / "datasets" / "gnhk"
OUT = WORK / "out" / "handwriting"
NODE = Path(r"C:\dev\tools\node\node-v22.11.0-win-x64\node.exe")
sys.path.insert(0, str(HERE))
from metrics import evaluate, levenshtein, normalize_text, tokens  # noqa: E402


def prepare_pages() -> list[dict]:
    ready = DS / "pages_ready"
    ready.mkdir(parents=True, exist_ok=True)
    pages = json.loads((DS / "pages_manifest.json").read_text(encoding="utf-8"))
    out = []
    for p in pages:
        src = REPO / p["image"]
        im = Image.open(src).convert("RGB")
        long_side = max(im.size)
        if long_side > 2200:
            s = 2200 / long_side
            im = im.resize((round(im.width * s), round(im.height * s)), Image.Resampling.LANCZOS)
        g = ImageEnhance.Contrast(ImageOps.grayscale(im)).enhance(1.18)
        g = ImageEnhance.Brightness(g).enhance(1.025)
        dst = ready / f"{p['id']}.png"
        g.save(dst)
        out.append({"id": p["id"], "ready": str(dst), "gt": p["gt"]})
    return out


def run_batch(jobs: list[dict], tag: str, reuse: bool = False) -> dict:
    OUT.mkdir(parents=True, exist_ok=True)
    sub = OUT / tag
    if reuse and (sub / "_batch.json").exists():
        print(f"reusing cached batch {tag}")
        return json.loads((sub / "_batch.json").read_text(encoding="utf-8"))
    jf = OUT / f"_jobs_{tag}.json"
    jf.write_text(json.dumps(jobs, ensure_ascii=False, indent=1), encoding="utf-8")
    p = subprocess.run(
        [str(NODE), str(HERE / "run_tesseract_batch.mjs"), "--jobs", str(jf), "--out", str(sub)],
        capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=1800,
    )
    if p.returncode != 0:
        raise RuntimeError(p.stdout + "\n" + p.stderr)
    (OUT / f"{tag}.log").write_text(p.stdout + "\n" + p.stderr, encoding="utf-8")
    return json.loads((sub / "_batch.json").read_text(encoding="utf-8"))


def main() -> int:
    pages = prepare_pages()
    page_jobs, page_meta = [], {}
    for p in pages:
        for psm in (3, 6):
            tag = f"gnhk-page-{p['id']}-tess-eng-psm{psm}"
            page_jobs.append({"tag": tag, "image": p["ready"], "lang": "eng", "modelDir": str(WORK / "models" / "best"), "psm": psm})
            page_meta[tag] = p
    reuse = "--reuse" in sys.argv
    pb = run_batch(page_jobs, "gnhk_tess_pages", reuse=reuse)
    page_rows = []
    for item in pb["jobs"]:
        p = page_meta[item["tag"]]
        gt = json.loads((WORK / p["gt"]).read_text(encoding="utf-8"))
        text = item["text"]
        m = evaluate(gt, text)
        page_rows.append({
            "tag": item["tag"], "page": p["id"], "psm": item["psm"], "cer": m["cer"], "wer": m["wer"],
            "ref_chars": m["reference_chars"], "out_chars": m["output_chars"], "confidence": item["confidence"],
            "recognizeMs": item["recognizeMs"], "text_file": str(sub_rel(item["tag"], "gnhk_tess_pages")),
        })
        print(f"{item['tag']}: CER={m['cer']:.4f} WER={m['wer']:.4f} conf={item['confidence']:.0f} {item['recognizeMs']}ms")
    page_agg = {}
    for psm in (3, 6):
        rows = [r for r in page_rows if r["psm"] == psm]
        ref = sum(r["ref_chars"] for r in rows)
        wer_ref = 0
        # pooled CER is weighted by reference chars; pooled WER by ref tokens
        page_agg[f"tess-eng-psm{psm}"] = {
            "pages": len(rows),
            "pooled_cer": round(sum(r["cer"] * r["ref_chars"] for r in rows) / max(1, ref), 4),
            "mean_wer": round(sum(r["wer"] for r in rows) / len(rows), 4),
            "mean_confidence": round(sum(r["confidence"] for r in rows) / len(rows), 1),
            "mean_recognize_ms": round(sum(r["recognizeMs"] for r in rows) / len(rows)),
            "peakRssMB": pb["peakRssMB"],
        }

    # --- word crops -------------------------------------------------------
    words = json.loads((DS / "words_manifest.json").read_text(encoding="utf-8"))
    word_jobs = [
        {"tag": f"gnhk-word-{w['id']}-tess-eng-psm7", "image": str(WORK / w["crop"]), "lang": "eng",
         "modelDir": str(WORK / "models" / "best"), "psm": 7}
        for w in words
    ]
    wb = run_batch(word_jobs, "gnhk_tess_words", reuse=reuse)
    rows = []
    for w, item in zip(words, wb["jobs"]):
        ref, hyp = w["text"], item["text"]
        nr, nh = normalize_text(ref), normalize_text(hyp)
        ed = levenshtein(nr, nh)
        rows.append({
            "id": w["id"], "page": w["page"], "ref": ref, "hyp": hyp.strip(), "cer": round(ed / max(1, len(nr)), 4),
            "exact": nr == nh, "confidence": item["confidence"], "recognizeMs": item["recognizeMs"],
        })
    total_ref = sum(len(normalize_text(w["text"])) for w in words)
    total_ed = sum(levenshtein(normalize_text(w["text"]), normalize_text(r["hyp"])) for w, r in zip(words, rows))
    exact = sum(1 for r in rows if r["exact"])
    word_agg = {
        "words": len(words), "pooled_cer": round(total_ed / max(1, total_ref), 4), "exact_accuracy": round(exact / len(words), 4),
        "mean_confidence": round(sum(r["confidence"] for r in rows) / len(rows), 1),
        "mean_recognize_ms": round(sum(r["recognizeMs"] for r in rows) / len(rows), 1),
        "peakRssMB": wb["peakRssMB"], "psm": 7, "config": "tessdata_best eng",
    }
    (OUT / "tess_gnhk.json").write_text(json.dumps({
        "dataset": "GNHK real handwritten English pages; 6 pages / 48 word crops; CC-BY-4.0",
        "page_results": page_rows, "page_aggregate": page_agg,
        "word_results": rows, "word_aggregate": word_agg,
        "note": "tesseract.js 6.0.1 WASM + tessdata_best eng; pages resized max 2200 + app-style grayscale/contrast; word crops are annotated GNHK words with 6px padding.",
    }, ensure_ascii=False, indent=2), encoding="utf-8")
    print("WORD:", json.dumps(word_agg))
    print("PAGE:", json.dumps(page_agg))
    return 0


def sub_rel(tag: str, sub: str) -> str:
    return f"_work/ocr-lab/out/handwriting/{sub}/{tag}.txt"


if __name__ == "__main__":
    raise SystemExit(main())
