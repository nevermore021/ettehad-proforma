# -*- coding: utf-8 -*-
"""Independent re-verification of manifest.json.

Checks (fail => exit 1):
  * exact counts/groups and split sizes
  * every image exists, is decodable, dimensions and sha256 match the manifest
  * gt_numbers/prices/codes/units recompute identically from gt_text + structured_gt
  * per-source GT re-derived from the local raw source (parquet/CSV/metadata)
  * GNHK GT equals mirror metadata text; MR3z4/CORD GT equals re-derived annotation order;
    IAM/KHATT/HODA GT and image bytes equal the source parquet rows
  * synthetic base images/GT re-render byte-identically and stress variants re-degrade identically
  * no document appears in more than one split; no duplicate image bytes
  * review fields say programmatic / no human review; privacy scan empty
  * no orphan image files under images/

Run from the repo root:
    python _work/ocr-data/scripts/verify_dataset.py
"""
from __future__ import annotations

import collections
import hashlib
import io
import json
import random
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

HERE = Path(__file__).resolve()

def _find_root() -> Path:
    for p in (HERE.parents[1], HERE.parents[2]):
        if (p / "raw").exists() and (p / "scripts").exists():
            return p
    for p in (HERE.parents[2], HERE.parents[3]):
        cand = p / "_work" / "ocr-data"
        if (cand / "raw").exists():
            return cand
    return Path.cwd() / "_work" / "ocr-data"

ROOT = _find_root()
sys.path.insert(0, str(ROOT / "pylibs"))
sys.path.insert(0, str(ROOT / "scripts"))

import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402
import pyarrow.parquet as pq  # noqa: E402

import build_dataset as bd  # noqa: E402
import make_synthetic as ms  # noqa: E402
from common import (  # noqa: E402
    image_metrics, numeric_fields, privacy_flags, quality_label, sha256_file,
)

REQUIRED = [
    "id", "source", "dataset", "source_url", "license", "license_url", "language",
    "script", "doc_type", "style", "quality", "handwritten", "split", "sha256",
    "width", "height", "gt_text", "gt_numbers", "gt_prices", "gt_codes", "gt_units",
    "gt_source", "review",
]
PERSIAN_DIGITS = bd.PERSIAN_DIGITS
EXPECTED_REAL_SPLITS = {"train": 61, "dev": 23, "test": 51}
EXPECTED_SOURCE = {"gnhk": 40, "mr3z4": 35, "iam": 25, "khatt": 15, "hoda": 20,
                   "cord": 12, "synthetic": 24}
EXPECTED_REAL_SOURCE = {"gnhk": 40, "mr3z4": 35, "iam": 25, "khatt": 15, "hoda": 20}


def main():
    manifest_path = ROOT / "manifest.json"
    manifest_bytes = manifest_path.read_bytes()
    M = json.loads(manifest_bytes.decode("utf-8"))
    samples = M["samples"]
    errors, warnings = [], []
    checks = {}

    def check(name, cond, detail=""):
        ok = bool(cond)
        checks[name] = {"passed": ok, "detail": str(detail)[:500]}
        if not ok:
            errors.append(f"{name}: {detail}")
        return ok

    # ------------------------------------------------------------------ counts
    check("total_samples_171", len(samples) == 171, len(samples))
    check("unique_ids", len({s["id"] for s in samples}) == 171, len({s["id"] for s in samples}))
    check("unique_image_paths", len({s["image_path"] for s in samples}) == 171, len({s["image_path"] for s in samples}))
    check("unique_sha256_all", len({s["sha256"] for s in samples}) == 171, len({s["sha256"] for s in samples}))
    real_hw = [s for s in samples if s["benchmark_group"] == "real_handwritten"]
    aux = [s for s in samples if s["benchmark_group"] == "printed_aux"]
    syn = [s for s in samples if s["benchmark_group"] == "synthetic_stress"]
    check("groups_135_12_24", (len(real_hw), len(aux), len(syn)) == (135, 12, 24), (len(real_hw), len(aux), len(syn)))
    check("counts_toward_real_135", sum(1 for s in samples if s["counts_toward_real"]) == 135)
    check("real_splits_61_23_51", dict(collections.Counter(s["split"] for s in real_hw)) == EXPECTED_REAL_SPLITS,
          dict(collections.Counter(s["split"] for s in real_hw)))
    check("source_counts", dict(collections.Counter(s["source"] for s in samples)) == EXPECTED_SOURCE,
          dict(collections.Counter(s["source"] for s in samples)))
    check("real_source_counts", dict(collections.Counter(s["source"] for s in real_hw)) == EXPECTED_REAL_SOURCE)
    check("manifest_counts_block", M["counts"]["real_handwritten"] == 135 and M["counts"]["printed_aux"] == 12
          and M["counts"]["synthetic_stress"] == 24 and M["counts"]["total_samples"] == 171)
    check("page_or_line_115", sum(1 for s in real_hw if s["doc_type"] != "isolated_digit") == 115)
    check("isolated_digits_20", sum(1 for s in real_hw if s["doc_type"] == "isolated_digit") == 20)
    check("handwritten_flags", all(s["handwritten"] for s in real_hw) and all(not s["handwritten"] for s in aux + syn))
    check("synthetic_flags", all(s["synthetic"] for s in syn) and all(not s["synthetic"] for s in real_hw + aux))
    check("aux_splits", all(s["split"] == "printed_aux" for s in aux) and all(s["split"] == "synthetic_stress" for s in syn))

    # ------------------------------------------------------------------ per-record
    bad_images = []
    for s in samples:
        for k in REQUIRED:
            if k not in s:
                errors.append(f"{s.get('id')}: missing field {k}")
        p = (ROOT / s["image_path"]).resolve()
        if not p.exists() or ROOT / "images" not in p.parents:
            bad_images.append(s["id"])
            continue
        if sha256_file(p) != s["sha256"]:
            errors.append(f"{s['id']}: sha256 mismatch")
        try:
            im = Image.open(p)
            im.load()
            if (im.size[0], im.size[1]) != (s["width"], s["height"]):
                errors.append(f"{s['id']}: dims {im.size} != {(s['width'], s['height'])}")
        except Exception as e:  # noqa: BLE001
            errors.append(f"{s['id']}: cannot decode image: {e}")
        if not s["gt_text"] or not s["gt_text"].strip():
            errors.append(f"{s['id']}: empty gt_text")
        if s["gt_lines"] != s["gt_text"].split("\n"):
            errors.append(f"{s['id']}: gt_lines != gt_text.split")
        st = s.get("structured_gt") or {}
        nf = numeric_fields(s["gt_text"], st.get("prices", []), st.get("codes", []), st.get("units", []))
        for k in ("gt_numbers", "gt_prices", "gt_codes", "gt_units"):
            if s[k] != nf[k]:
                errors.append(f"{s['id']}: {k} recompute mismatch")
        if s.get("review") != "programmatic" or s.get("human_review") != "none":
            errors.append(f"{s['id']}: review flags wrong")
        if privacy_flags(s["gt_text"]):
            errors.append(f"{s['id']}: privacy pattern in GT: {privacy_flags(s['gt_text'])}")
        rm = image_metrics(p)
        for k in ("mean_luma", "contrast_std", "sharpness_lapvar"):
            if abs(rm[k] - s["quality_metrics"][k]) > 0.02:
                errors.append(f"{s['id']}: quality metric {k} drift {rm[k]} vs {s['quality_metrics'][k]}")
        qexp = quality_label(rm, min(s["width"], s["height"]), synthetic=s["synthetic"], stress=bool(s["stress_tags"]))
        if s["quality"] != qexp:
            errors.append(f"{s['id']}: quality {s['quality']} != {qexp}")
    check("all_images_exist_and_match_sha_dims", not bad_images and not any("sha256" in e or "dims" in e or "decode" in e for e in errors), bad_images[:5])

    # ------------------------------------------------------------------ source GT re-derivation
    gt_checked = collections.Counter()
    sha_checked = collections.Counter()

    # GNHK
    gnhk_meta = json.loads((ROOT / "raw/gnhk_meta/gnhk_all_meta.json").read_text(encoding="utf-8"))
    gnhk_by = {(m["_split"], m["filename"]): m for m in gnhk_meta}
    for s in [x for x in samples if x["source"] == "gnhk"]:
        m = gnhk_by.get((s["source_split"], s["source_item"]))
        if not m or s["gt_text"] != m["text"]:
            errors.append(f"{s['id']}: GNHK GT does not match mirror metadata")
        elif "%math%" in m["annotations"]:
            errors.append(f"{s['id']}: GNHK page has %math% token")
        else:
            gt_checked["gnhk"] += 1
            # compare saved bytes with the cached original download (when present)
            idx_g = int(s["id"].split("_", 3)[2])
            cache_p = ROOT / "raw" / "gnhk" / f"{s['source_split']}_{idx_g:04d}_{s['source_item']}.jpg"
            if cache_p.exists():
                if sha256_file(cache_p) == s["sha256"]:
                    sha_checked["gnhk"] += 1
                else:
                    errors.append(f"{s['id']}: GNHK cached source image sha mismatch")
            else:
                warnings.append(f"{s['id']}: GNHK raw cache missing; image sha checked only against saved file")
    # MR3z4
    mr_pg = {}
    for sp in ("train", "validation", "test"):
        pg = bd.mr3z4_page_rows(sp)
        mr_pg[sp] = pg
    for s in [x for x in samples if x["source"] == "mr3z4"]:
        rows = mr_pg[s["source_split"]].get(s["doc_id"])
        if not rows:
            errors.append(f"{s['id']}: MR3z4 page not in source CSV")
            continue
        gt, gt_norm, ometa = bd.mr3z4_text(rows)
        if gt != s["gt_text"] or gt_norm != s.get("gt_text_normalized") or ometa != s.get("reading_order_meta"):
            errors.append(f"{s['id']}: MR3z4 GT re-derivation mismatch")
        if not ometa["geometry_simple"] or ometa["word_order_consistency_rtl"] < 0.75:
            errors.append(f"{s['id']}: MR3z4 page violates reading-order filter")
        else:
            gt_checked["mr3z4"] += 1
    # IAM
    for sp, name in (("train", "train"), ("validation", "dev"), ("test", "test")):
        rows = pq.read_table(ROOT / "raw/iam" / f"{sp}.parquet").to_pylist()
        for s in [x for x in samples if x["source"] == "iam" and x["source_split"] == sp]:
            idx = int(s["id"].rsplit("_", 1)[1])
            r = rows[idx]
            if r["text"] != s["gt_text"] or hashlib.sha256(r["image"]["bytes"]).hexdigest() != s["sha256"]:
                errors.append(f"{s['id']}: IAM source row mismatch")
            else:
                gt_checked["iam"] += 1
                sha_checked["iam"] += 1
    # KHATT
    krows = pq.read_table(ROOT / "raw/khatt/train.parquet").to_pylist()
    for s in [x for x in samples if x["source"] == "khatt"]:
        idx = int(s["id"].split("_")[1])
        r = krows[idx]
        if r["text"] != s["gt_text"] or hashlib.sha256(r["image"]["bytes"]).hexdigest() != s["sha256"]:
            errors.append(f"{s['id']}: KHATT source row mismatch")
        elif s["doc_id"] != "khatt:" + s["doc_id"].split(":", 1)[1]:
            errors.append(f"{s['id']}: KHATT doc id")
        else:
            gt_checked["khatt"] += 1
            sha_checked["khatt"] += 1
    # KHATT unique writer/form prefixes
    kpre = [s["khatt_writer_form_prefix"] for s in samples if s["source"] == "khatt"]
    check("khatt_15_distinct_prefixes", len(set(kpre)) == 15, len(set(kpre)))
    # HODA
    hrows = pq.read_table(ROOT / "raw/hoda/train.parquet", columns=["__key__", "png"]).to_pylist()
    hby = {r["__key__"]: r for r in hrows}
    for s in [x for x in samples if x["source"] == "hoda"]:
        r = hby.get(s["source_item"])
        c = int(s["digit_class_ascii"])
        if not r or s["gt_text"] != PERSIAN_DIGITS[c] or hashlib.sha256(r["png"]["bytes"]).hexdigest() != s["sha256"]:
            errors.append(f"{s['id']}: HODA source key/GT mismatch")
        elif not s["source_item"].startswith("Hoda_Test_20000/"):
            errors.append(f"{s['id']}: HODA row is not from Test split")
        else:
            gt_checked["hoda"] += 1
            sha_checked["hoda"] += 1
    # CORD
    crows = pq.read_table(ROOT / "raw/cord/test.parquet").to_pylist()
    for s in [x for x in samples if x["source"] == "cord"]:
        idx = int(s["id"].rsplit("_", 1)[1])
        r = crows[idx]
        gt, st, g = bd.cord_text_and_struct(r)
        if gt != s["gt_text"] or st != s["structured_gt"] or hashlib.sha256(r["image"]["bytes"]).hexdigest() != s["sha256"]:
            errors.append(f"{s['id']}: CORD source row mismatch")
        else:
            gt_checked["cord"] += 1
            sha_checked["cord"] += 1
    # GNHK / MR3z4 image sha re-check is not possible from the cached metadata (image bytes
    # are not in the metadata); their images are verified by sha256 against the saved file only.

    # ------------------------------------------------------------------ synthetic re-render
    base_spec = {sid: (kind, idx) for sid, kind, idx in ms.BASE_SPECS}
    base_data = {}
    for sid, (kind, idx) in base_spec.items():
        base_data[sid] = ms.render_base(kind, idx)
    syn_by_id = {s["id"]: s for s in syn}
    checked_syn = 0
    for s in syn:
        tpl = s["synthetic_details"]["template"]
        base_id = s.get("stress_of") or s["id"]
        if base_id not in base_spec:
            errors.append(f"{s['id']}: unknown synthetic base {base_id}")
            continue
        data = base_data[base_id]
        base_rec = syn_by_id.get(base_id)
        if base_rec is None:
            errors.append(f"{s['id']}: base record missing")
            continue
        for k in ("gt_text", "gt_lines", "gt_prices", "gt_codes", "gt_units"):
            if base_rec[k] != s[k]:
                errors.append(f"{s['id']}: {k} differs from base {base_id}")
        if "\n".join(data["lines"]) != base_rec["gt_text"] or data["prices"] != base_rec["structured_gt"]["prices"] \
                or data["codes"] != base_rec["structured_gt"]["codes"] or data["units"] != base_rec["structured_gt"]["units"]:
            errors.append(f"{s['id']}: synthetic generator GT mismatch for {base_id}")
        # byte-level re-render check
        if s["stress_of"] is None:
            buf = io.BytesIO()
            data["image"].save(buf, format="PNG", optimize=True)
            if hashlib.sha256(buf.getvalue()).hexdigest() != s["sha256"]:
                errors.append(f"{s['id']}: synthetic base PNG re-render differs")
        else:
            spec = next(x for x in ms.STRESS_SPECS if x["id"] == s["id"])
            bg = tuple(int(x) for x in data["image"].getpixel((2, 2)))
            rng = random.Random(ms.SEED + 900 + int(s["id"].rsplit("_", 1)[1]))
            im, used = ms.apply_ops(data["image"], spec["ops"], data["layout"], bg, rng)
            buf = io.BytesIO()
            if "jpeg" in used:
                im.save(buf, format="JPEG", quality=88, optimize=True)
            else:
                im.save(buf, format="PNG", optimize=True)
            if hashlib.sha256(buf.getvalue()).hexdigest() != s["sha256"]:
                errors.append(f"{s['id']}: synthetic stress re-render differs")
            if used != spec["ops"] and [x[0] for x in spec["ops"]] != used:
                errors.append(f"{s['id']}: stress ops mismatch")
        checked_syn += 1
    check("synthetic_24_rerender_ok", checked_syn == 24 and not any("synthetic" in e for e in errors), checked_syn)

    # ------------------------------------------------------------------ splits / leakage
    doc_splits = collections.defaultdict(set)
    for s in samples:
        doc_splits[s["doc_id"]].add(s["split"])
    bad_docs = {k: sorted(v) for k, v in doc_splits.items() if len(v) > 1}
    check("doc_split_disjoint", not bad_docs, bad_docs)
    # source-level official split alignment
    align = {
        "gnhk": lambda x: x["source_split"] == "test" and x["split"] == "test" or x["source_split"] == "train" and x["split"] in ("train", "dev"),
        "mr3z4": lambda x: {"train": "train", "validation": "dev", "test": "test"}[x["source_split"]] == x["split"],
        "iam": lambda x: {"train": "train", "validation": "dev", "test": "test"}[x["source_split"]] == x["split"],
        "hoda": lambda x: x["split"] == "test",
    }
    for src, fn in align.items():
        if not all(fn(x) for x in samples if x["source"] == src):
            errors.append(f"{src}: source official split mapping broken")
    # duplicate GT text across different splits (report; only error if train vs dev/test)
    text_split = collections.defaultdict(set)
    for s in real_hw:
        text_split[s["gt_text"]].add(s["split"])
    cross = {t[:60]: sorted(v) for t, v in text_split.items() if len(v) > 1}
    if cross:
        warnings.append(f"duplicate real GT text across splits: {len(cross)}")
    # exact duplicate text across different documents (same split ok, expected for digits)
    by_text = collections.defaultdict(set)
    for s in real_hw:
        by_text[s["gt_text"]].add(s["doc_id"])
    dup_text_docs = {t[:40]: len(v) for t, v in by_text.items() if len(v) > 1}
    check("no_gt_text_duplicate_across_docs_non_digit", all(len(v) == 1 for t, v in by_text.items() if not (len(t) == 1 and t in PERSIAN_DIGITS)),
          {k: v for k, v in dup_text_docs.items() if not (len(k) == 1)})
    # GT text duplicate across split groups (all real) check
    check("no_real_text_leak_train_vs_test", not cross, cross)

    # ------------------------------------------------------------------ files on disk
    img_root = ROOT / "images"
    on_disk = {p.relative_to(ROOT).as_posix() for p in img_root.rglob("*") if p.is_file()}
    referenced = {s["image_path"] for s in samples}
    check("no_orphan_images", on_disk == referenced, {"on_disk": len(on_disk), "referenced": len(referenced),
                                                       "orphans": sorted(on_disk - referenced)[:6],
                                                       "missing": sorted(referenced - on_disk)[:6]})
    # licenses present
    check("licenses_recorded", all(s["license"] and s["license_url"] and s["source_url"] for s in samples))
    check("sources_all_present", set(EXPECTED_SOURCE) == {s["source"] for s in samples})

    # ------------------------------------------------------------------ report
    report = {
        "checked_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "manifest": str(manifest_path),
        "manifest_sha256": hashlib.sha256(manifest_bytes).hexdigest(),
        "passed": len(errors) == 0,
        "errors": errors[:100],
        "warnings": warnings,
        "counts": {
            "real_handwritten": len(real_hw), "printed_aux": len(aux), "synthetic_stress": len(syn),
            "total": len(samples), "real_splits": dict(collections.Counter(s["split"] for s in real_hw)),
            "by_source": dict(collections.Counter(s["source"] for s in samples)),
        },
        "gt_reverification": {
            "gnhk": gt_checked["gnhk"], "mr3z4": gt_checked["mr3z4"], "iam": gt_checked["iam"],
            "khatt": gt_checked["khatt"], "hoda": gt_checked["hoda"], "cord": gt_checked["cord"],
            "synthetic": checked_syn,
        },
        "source_image_byte_reverification": dict(sha_checked),
        "checks": checks,
        "gt_duplicate_texts_across_docs": {k: v for k, v in dup_text_docs.items() if len(k) > 1},
        "gt_duplicate_texts_across_splits": cross,
    }
    (ROOT / "verification_report.json").write_text(json.dumps(report, ensure_ascii=False, indent=1), encoding="utf-8")
    print("VERIFY", "PASS" if report["passed"] else "FAIL")
    print("counts:", json.dumps(report["counts"], ensure_ascii=False))
    print("gt reverification:", report["gt_reverification"])
    print("source image bytes verified:", report["source_image_byte_reverification"])
    print("checks passed:", sum(1 for c in checks.values() if c["passed"]), "/", len(checks))
    if warning := warnings:
        print("warnings:", warning)
    if errors:
        print("ERRORS:")
        for e in errors[:30]:
            print(" -", e)
        sys.exit(1)


if __name__ == "__main__":
    main()
