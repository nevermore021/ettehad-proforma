#!/usr/bin/env python3
"""OCR evaluation metrics for the Azin Proforma V2 OCR lab.

- Normalises Persian/Arabic/Latin digits to ASCII and Arabic letter variants.
- CER (character error rate) and WER (word error rate) via Levenshtein distance.
- Exact amount / code / unit / line-order / field-checklist accuracy.
- Hallucination counts: numeric tokens (>= 4 digits) that are not present in GT.

Only the Python standard library is required.

CLI:
  python metrics.py --gt <gt.json> --text <ocr.txt> [--text <ocr2.txt> ...]
  python metrics.py --selftest

Import:
  from metrics import evaluate, normalize_text
"""
from __future__ import annotations

import argparse
import json
import re
import sys
from pathlib import Path

PERSIAN_DIGITS = "۰۱۲۳۴۵۶۷۸۹"
ARABIC_DIGITS = "٠١٢٣٤٥٦٧٨٩"
DIGIT_MAP = str.maketrans(
    PERSIAN_DIGITS + ARABIC_DIGITS,
    "0123456789" * 2,
)
# Arabic letter variants -> Persian (for text comparison; does not change digits).
LETTER_MAP = str.maketrans(
    {
        "ي": "ی",
        "ى": "ی",
        "ئ": "ی",
        "ك": "ک",
        "ة": "ه",
        "أ": "ا",
        "إ": "ا",
        "آ": "ا",
        "ٱ": "ا",
    }
)
_INVISIBLE_RE = re.compile(r"[\u200b-\u200f\u202a-\u202e\u2066-\u2069\u00ad\ufeff]")
_DIACRITICS_RE = re.compile(r"[\u064b-\u065f\u0670\u0640]")
_NUM_RUN_RE = re.compile(r"[0-9]+(?:[,\u066c\u060c\u066b./-][0-9]+)*")
_NUM_PART_RE = re.compile(r"\d{1,3}(?:,\d{3})+|\d+")


def normalize_text(text: str) -> str:
    """Normalise for text comparison (CER/WER).

    - Persian/Arabic digits -> ASCII digits.
    - Arabic yeh/kaf/heh/alef variants -> Persian.
    - Strip bidi controls, ZWNJ/ZWJ, diacritics, tatweel.
    - Arabic thousands/comma variants -> ','.  '.' decimal stays '.'.
    - Collapse whitespace, lowercase Latin.
    """
    s = (text or "").translate(DIGIT_MAP).translate(LETTER_MAP)
    s = _INVISIBLE_RE.sub("", s)
    s = _DIACRITICS_RE.sub("", s)
    s = s.replace("\u066c", ",").replace("\u060c", ",").replace("\u066b", ".")
    s = s.replace("\u00a0", " ")
    s = s.lower()
    s = re.sub(r"\s+", " ", s).strip()
    return s


def tokens(text: str) -> list[str]:
    return re.findall(r"[a-z0-9\u0600-\u06ff]+", normalize_text(text))


def compact(text: str) -> str:
    return re.sub(r"\s+", "", normalize_text(text))


def levenshtein(a, b) -> int:
    """Classic DP edit distance with a single rolling row."""
    if a == b:
        return 0
    if not a:
        return len(b)
    if not b:
        return len(a)
    prev = list(range(len(b) + 1))
    for i, ca in enumerate(a, 1):
        cur = [i]
        for j, cb in enumerate(b, 1):
            cur.append(min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + (ca != cb)))
        prev = cur
    return prev[-1]


def cer(ref: str, hyp: str) -> float:
    r, h = normalize_text(ref), normalize_text(hyp)
    return levenshtein(r, h) / max(1, len(r))


def wer(ref: str, hyp: str) -> float:
    r, h = tokens(ref), tokens(hyp)
    return levenshtein(r, h) / max(1, len(r))


def numeric_tokens(text: str) -> list[str]:
    """Extract numeric tokens (digits only). Handles Persian digits, thousands
    separators, and adjacent amount columns such as `2,650,00010,600,000`."""
    out: list[str] = []
    for run in _NUM_RUN_RE.findall(normalize_text(text)):
        for part in _NUM_PART_RE.findall(run):
            digits = part.replace(",", "")
            if digits:
                out.append(digits)
    return out


def _gt_numeric_set(gt: dict) -> set[str]:
    allowed: set[str] = set()
    for a in gt.get("amounts", []):
        allowed.add(str(a).replace(",", ""))
    for variants in gt.get("codes", {}).values():
        for v in variants:
            allowed.update(re.findall(r"\d+", str(v)))
            allowed.add(re.sub(r"\D", "", str(v)))
    for v in gt.get("allowed_numeric", []):
        allowed.add(str(v).replace(",", ""))
    for n in numeric_tokens(gt.get("reference_text", "")):
        allowed.add(n)
    return {a for a in allowed if a}


def evaluate(gt: dict, hyp: str) -> dict:
    """Compute all metrics for one OCR output against a GT spec dict.

    Keys used from GT (all optional except reference_text):
      reference_text, amounts, codes {name: [accepted variants]},
      checklist [{field, patterns}], units [..], unit_pattern,
      line_keys [[pattern, ...], ...], allowed_numeric, language, note.
    """
    ref = gt.get("reference_text", "")
    hyp = hyp or ""
    nref, nhyp = normalize_text(ref), normalize_text(hyp)
    comp = compact(hyp)
    ref_tokens, hyp_tokens = tokens(ref), tokens(hyp)
    res: dict = {
        "language": gt.get("language", "unknown"),
        "reference_chars": len(nref),
        "reference_words": len(ref_tokens),
        "output_chars": len(nhyp),
        "output_words": len(hyp_tokens),
        "cer": round(cer(ref, hyp), 4),
        "wer": round(wer(ref, hyp), 4),
        "edit_distance_chars": levenshtein(nref, nhyp),
    }
    if not ref.strip():
        res["note"] = "no reference_text; CER/WER not meaningful"
        return res

    # --- amounts ---------------------------------------------------------
    amounts = [str(a).replace(",", "") for a in gt.get("amounts", [])]
    if amounts:
        ocr_nums = numeric_tokens(hyp)
        ocr_set = set(ocr_nums)
        digits_stream = re.sub(r"\D", "", nhyp)
        strict_hits = [a for a in amounts if a in ocr_set]
        substr_hits = [a for a in amounts if a in digits_stream]
        allowed = _gt_numeric_set(gt)
        hallucinations = [n for n in ocr_nums if len(n) >= 4 and n not in allowed]
        res.update(
            {
                "amounts_total": len(amounts),
                "amounts_exact": len(strict_hits),
                "amounts_exact_recall": round(len(strict_hits) / len(amounts), 4),
                "amounts_exact_missing": [a for a in amounts if a not in strict_hits],
                "amounts_substring": len(substr_hits),
                "amounts_substring_recall": round(len(substr_hits) / len(amounts), 4),
                "hallucinated_numeric_tokens": len(hallucinations),
                "hallucinated_numeric_values": sorted(set(hallucinations))[:40],
                "ocr_numeric_token_count": len(ocr_nums),
            }
        )

    # --- codes -----------------------------------------------------------
    codes = gt.get("codes", {})
    if codes:
        detail, hit = {}, 0
        for name, variants in codes.items():
            ok = any(compact(v) in comp for v in variants)
            hit += int(ok)
            detail[name] = {"hit": ok, "accepted": variants}
        res.update(
            {
                "codes_total": len(codes),
                "codes_exact": hit,
                "codes_exact_accuracy": round(hit / len(codes), 4),
                "codes_detail": detail,
            }
        )

    # --- field checklist -------------------------------------------------
    checklist = gt.get("checklist", [])
    if checklist:
        checks = []
        for item in checklist:
            ok = any(compact(p) in comp for p in item["patterns"])
            checks.append({"field": item["field"], "pass": ok})
        passed = sum(c["pass"] for c in checks)
        res.update(
            {
                "checklist_passed": passed,
                "checklist_total": len(checks),
                "checklist_accuracy": round(passed / len(checks), 4),
                "checklist_failed": [c["field"] for c in checks if not c["pass"]],
            }
        )

    # --- units -----------------------------------------------------------
    units = gt.get("units", [])
    unit_pattern = gt.get("unit_pattern", "")
    if units and unit_pattern:
        found = len(re.findall(re.escape(normalize_text(unit_pattern)), nhyp))
        res.update(
            {
                "unit_expected": len(units),
                "unit_found": found,
                "unit_count_exact": found == len(units),
                "unit_recall": round(min(found, len(units)) / len(units), 4),
            }
        )

    # --- line order ------------------------------------------------------
    line_keys = gt.get("line_keys", [])
    if line_keys:
        positions = []
        for patterns in line_keys:
            pos = -1
            for p in patterns:
                i = nhyp.find(normalize_text(p))
                if i >= 0 and (pos < 0 or i < pos):
                    pos = i
            positions.append(pos)
        present = [p for p in positions if p >= 0]
        pairs = list(zip(positions, positions[1:]))
        ordered = sum(1 for a, b in pairs if a >= 0 and b >= 0 and a < b)
        res.update(
            {
                "lines_total": len(line_keys),
                "lines_recalled": len(present),
                "line_recall": round(len(present) / len(line_keys), 4),
                "line_order_pairs_correct": ordered,
                "line_order_pairs_total": len(pairs),
                "line_order_accuracy": round(ordered / max(1, len(pairs)), 4),
                "line_order_exact": ordered == len(pairs) and len(present) == len(line_keys),
            }
        )
    return res


def _selftest() -> int:
    gt = {
        "reference_text": "شماره فاکتور: ۱۴۰۵-۰۲۳۱ مبلغ ۲٬۶۵۰٬۰۰۰ ریال",
        "amounts": ["2650000"],
        "codes": {"invoice_no": ["1405-0231"]},
        "units": ["عدد"],
        "unit_pattern": "عدد",
        "line_keys": [["مبلغ"]],
        "allowed_numeric": ["1405", "0231"],
    }
    hyp = "شماره فاکتور: 1405-0231 مبلغ 2,650,000 ریال عدد"
    gt["reference_text"] += " عدد"
    r = evaluate(gt, hyp)
    assert r["cer"] == 0.0, r
    assert r["amounts_exact"] == 1, r
    assert r["codes_exact"] == 1, r
    assert r["unit_count_exact"] is True, r
    assert r["hallucinated_numeric_tokens"] == 0, r
    # Adjacent amount columns and Persian digits.
    nums = numeric_tokens("۲٬۶۵۰٬۰۰۰۱۰٬۶۰۰٬۰۰۰ و 480000")
    assert nums == ["2650000", "10600000", "480000"], nums
    # Substitution: 2 -> 3 in an amount.
    r2 = evaluate(gt, "شماره فاکتور: 1405-0231 مبلغ 3,650,000 ریال")
    assert r2["amounts_exact"] == 0 and r2["hallucinated_numeric_tokens"] == 1, r2
    print("selftest OK")
    return 0


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--gt", help="GT spec JSON")
    ap.add_argument("--text", action="append", help="OCR text file (repeatable)")
    ap.add_argument("--label", action="append", default=[], help="label per --text")
    ap.add_argument("--json-out", help="write list of results to this path")
    ap.add_argument("--selftest", action="store_true")
    args = ap.parse_args()
    if args.selftest:
        return _selftest()
    if not args.gt or not args.text:
        ap.error("--gt and at least one --text are required")
    gt = json.loads(Path(args.gt).read_text(encoding="utf-8"))
    results = []
    for i, path in enumerate(args.text):
        text = Path(path).read_text(encoding="utf-8", errors="replace")
        r = evaluate(gt, text)
        r["label"] = args.label[i] if i < len(args.label) else Path(path).stem
        r["text_file"] = str(path)
        results.append(r)
        print(
            f"{r['label']}: CER={r['cer']:.4f} WER={r['wer']:.4f} "
            f"amounts={r.get('amounts_exact', '-')}/{r.get('amounts_total', '-')} "
            f"codes={r.get('codes_exact', '-')}/{r.get('codes_total', '-')} "
            f"checklist={r.get('checklist_passed', '-')}/{r.get('checklist_total', '-')} "
            f"halluc={r.get('hallucinated_numeric_tokens', '-')}"
        )
    if args.json_out:
        Path(args.json_out).parent.mkdir(parents=True, exist_ok=True)
        Path(args.json_out).write_text(
            json.dumps(results, ensure_ascii=False, indent=2), encoding="utf-8"
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
