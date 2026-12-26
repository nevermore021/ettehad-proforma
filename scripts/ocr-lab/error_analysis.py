#!/usr/bin/env python3
"""Classify numeric errors from the synthetic-invoice benchmark runs and write
`docs/ocr/evidence/ocr-error-analysis.json` (plus a console summary).

`hallucinated_numeric_tokens` in metrics.py is a strict proxy: any >=4-digit
token that is not a GT value. That includes digit-substitution errors on real
fields and truncated amounts. Here each such token is classified:

  * truncated_or_fragment - token is a substring/superset of a GT value
  * misread_gt_field      - within small edit distance of a GT value (code/amount)
  * unexplained           - not attributable to any GT value (closest to a
                            fabricated value; still could be a garbled field)
"""
from __future__ import annotations

import json
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
REPO = HERE.parent.parent
WORK = REPO / "_work" / "ocr-lab"
GT = json.loads((HERE / "gt" / "synthetic-invoice.gt.json").read_text(encoding="utf-8"))
sys.path.insert(0, str(HERE))
from metrics import numeric_tokens, _gt_numeric_set, levenshtein  # noqa: E402

ALLOWED = _gt_numeric_set(GT)
AMOUNTS = [str(a) for a in GT["amounts"]]


def classify(tok: str) -> str:
    if tok in ALLOWED:
        return "ok"
    # concatenation / fragment of a GT value
    for g in ALLOWED:
        if len(g) >= 2 and (tok in g or g in tok):
            return "truncated_or_fragment"
    # digit substitution / insertion / deletion on a GT value
    for g in ALLOWED:
        if len(g) >= 3:
            tol = 1 if len(g) <= 5 else 2
            if levenshtein(tok, g) <= tol:
                return "misread_gt_field"
    return "unexplained"


def main() -> int:
    rows = []
    # --- Tesseract key runs ------------------------------------------------
    tess = json.loads((WORK / "out" / "bench_tesseract.json").read_text(encoding="utf-8"))
    key_tess = ["fa-best-fas-psm4-app_gray", "fa-best-fas-psm4", "fa-best-fas-psm3",
                "fa-best-fas-psm3-upscale2x", "fa-fast-fas-psm3", "fa-best-fas_eng-psm4-app_gray",
                "latin-best-fas_eng-psm4", "latin-best-fas-psm3", "latin-best-eng-psm3"]
    for r in tess:
        if r["tag"] not in key_tess:
            continue
        text = (REPO / r["text_file"]).read_text(encoding="utf-8", errors="replace")
        toks = numeric_tokens(text)
        flagged = [t for t in toks if len(t) >= 4 and t not in ALLOWED]
        cls = {}
        for t in flagged:
            cls.setdefault(classify(t), []).append(t)
        rows.append({
            "engine": "tesseract.js", "tag": r["tag"], "language": r["language"],
            "numeric_tokens": len(toks), "not_in_gt": len(flagged),
            "classes": {k: len(v) for k, v in cls.items()},
            "examples": {k: sorted(set(v))[:8] for k, v in cls.items()},
            "amounts_exact": r["amounts_exact"], "amounts_total": r["amounts_total"],
        })
    # --- RapidOCR / EasyOCR -------------------------------------------------
    for sub, tag in (("rapid", "rapid-arabic-rtl-fa"), ("rapid", "rapid-arabic-fa"),
                     ("easyocr", "easyocr-fa")):
        meta = json.loads((WORK / "out" / sub / f"{tag}.meta.json").read_text(encoding="utf-8"))
        text = (WORK / "out" / sub / f"{tag}.txt").read_text(encoding="utf-8", errors="replace")
        toks = numeric_tokens(text)
        flagged = [t for t in toks if len(t) >= 4 and t not in ALLOWED]
        cls = {}
        for t in flagged:
            cls.setdefault(classify(t), []).append(t)
        rows.append({
            "engine": sub, "tag": tag, "numeric_tokens": len(toks), "not_in_gt": len(flagged),
            "classes": {k: len(v) for k, v in cls.items()},
            "examples": {k: sorted(set(v))[:8] for k, v in cls.items()},
            "amounts_exact": meta["metrics"]["amounts_exact"], "amounts_total": meta["metrics"]["amounts_total"],
        })
    out = {
        "note": "Numeric-token hallucination proxy classified. 'unexplained' = token not within small edit distance of any GT number and not a substring/fragment; these are the closest thing to fabricated values. Digit substitutions on real codes/amounts are counted as misread_gt_field, not invented.",
        "gt_allowed": sorted(ALLOWED),
        "rows": rows,
    }
    ev = REPO / "docs" / "ocr" / "evidence" / "ocr-error-analysis.json"
    ev.parent.mkdir(parents=True, exist_ok=True)
    ev.write_text(json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8")
    for r in rows:
        print(f"{r['tag']:<34} flagged={r['not_in_gt']:>2} classes={r['classes']}")
    print("wrote", ev)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
