# -*- coding: utf-8 -*-
"""Build the real + auxiliary (printed) part of the Azin Proforma OCR dataset.

Outputs
-------
_work/ocr-data/images/{gnhk,mr3z4,iam,khatt,hoda,cord}/*
_work/ocr-data/manifest_real.json   (real handwritten + printed-aux records)
_work/ocr-data/real_selection.json  (exact selected row keys, for audit)

Run from the repo root:
    python _work/ocr-data/scripts/build_dataset.py

Requires raw assets under _work/ocr-data/raw (downloaded from Hugging Face;
the script re-downloads missing parquet files and the GNHK metadata if absent).
No paid service, no gated dataset, no secrets.
"""
from __future__ import annotations

import collections
import csv
import io
import json
import random
import re
import sys
import time
import urllib.parse
import urllib.request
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
RAW = ROOT / "raw"
IMAGES = ROOT / "images"
sys.path.insert(0, str(ROOT / "pylibs"))
sys.path.insert(0, str(ROOT / "scripts"))

import numpy as np  # noqa: E402
from PIL import Image  # noqa: E402
import pyarrow.parquet as pq  # noqa: E402

from common import (  # noqa: E402
    NUMBER_RE, image_metrics, numeric_fields, privacy_flags, quality_label,
    sha256_file, to_ascii_digits,
)

SEED = 20261224
UA = {"User-Agent": "azin-proforma-ocr-dataset/1.0 (research; contact: local project)"}
DATASETS = {
    "gnhk": "radhakrishnadeshpande/gnhk-pagelevel",
    "mr3z4": "MR3z4/persian-handwriting-ocr",
    "iam": "Teklia/IAM-line",
    "khatt": "ahmedheakl/arocrbench_khatt",
    "hoda": "Azadeh/HodaDataset",
    "cord": "naver-clova-ix/cord-v2",
}

RAW_FILES = {
    "raw/iam/train.parquet": ("https://huggingface.co/datasets/Teklia/IAM-line/resolve/main/data/train.parquet", 167218165),
    "raw/iam/validation.parquet": ("https://huggingface.co/datasets/Teklia/IAM-line/resolve/main/data/validation.parquet", 24747019),
    "raw/iam/test.parquet": ("https://huggingface.co/datasets/Teklia/IAM-line/resolve/main/data/test.parquet", 73604748),
    "raw/khatt/train.parquet": ("https://huggingface.co/datasets/ahmedheakl/arocrbench_khatt/resolve/main/data/train-00000-of-00001.parquet", 5948481),
    "raw/hoda/train.parquet": ("https://huggingface.co/datasets/Azadeh/HodaDataset/resolve/refs%2Fconvert%2Fparquet/default/train/0000.parquet", 19939323),
    "raw/cord/test.parquet": ("https://huggingface.co/datasets/naver-clova-ix/cord-v2/resolve/main/data/test-00000-of-00001-9c204eb3f4e11791.parquet", 234202795),
}

SOURCES = {
    "gnhk": {
        "dataset": "radhakrishnadeshpande/gnhk-pagelevel",
        "upstream": "GNHK: A Dataset for English Handwriting in the Wild (GoodNotes; Lee, Chung & Lee, ICDAR 2021)",
        "source_url": "https://huggingface.co/datasets/radhakrishnadeshpande/gnhk-pagelevel",
        "upstream_url": "https://github.com/GoodNotes/GNHK-dataset",
        "license": "CC-BY-4.0",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "license_note": "Confirmed: upstream GNHK README states CC-BY-4.0; the page-level mirror card is also cc-by-4.0. Attribution required.",
        "language": "en", "script": "Latin", "doc_type": "handwritten_notes_page",
        "layout": "page", "style": "natural_handwriting",
    },
    "mr3z4": {
        "dataset": "MR3z4/persian-handwriting-ocr",
        "upstream": "Persian Handwriting OCR Dataset (MR3z4), 1115 scanned handwritten Persian course-note pages",
        "source_url": "https://huggingface.co/datasets/MR3z4/persian-handwriting-ocr",
        "upstream_url": "https://huggingface.co/datasets/MR3z4/persian-handwriting-ocr",
        "license": "CC-BY-NC-SA-4.0",
        "license_url": "https://creativecommons.org/licenses/by-nc-sa/4.0/",
        "license_note": "Non-commercial only; attribution + share-alike. Internal research/evaluation use only; do not redistribute commercially.",
        "language": "fa", "script": "Arabic (Persian)", "doc_type": "handwritten_notes_page",
        "layout": "page", "style": "natural_handwriting",
    },
    "iam": {
        "dataset": "Teklia/IAM-line",
        "upstream": "IAM Handwriting Database (FKI, Bern); line-level re-packaging by TEKLIA",
        "source_url": "https://huggingface.co/datasets/Teklia/IAM-line",
        "upstream_url": "https://fki.tic.heia-fr.ch/databases/iam-handwriting-database",
        "license": "MIT (Teklia/IAM-line HF card)",
        "license_url": "https://huggingface.co/datasets/Teklia/IAM-line",
        "license_note": "CONFLICT FLAGGED: the Teklia HF card metadata says 'mit', but the upstream IAM database is distributed free of charge for non-commercial research only. Treat as research/non-commercial until clarified; do not redistribute commercially.",
        "language": "en", "script": "Latin", "doc_type": "handwritten_sentence_line",
        "layout": "line", "style": "natural_handwriting",
    },
    "khatt": {
        "dataset": "ahmedheakl/arocrbench_khatt",
        "upstream": "KHATT (KFUPM Handwritten Arabic TexT) via KITAB-Bench / arOCRBench (200-line subset)",
        "source_url": "https://huggingface.co/datasets/ahmedheakl/arocrbench_khatt",
        "upstream_url": "https://khatt.ideas2serve.net/",
        "license": "MIT (arOCRBench HF card)",
        "license_url": "https://huggingface.co/datasets/ahmedheakl/arocrbench_khatt",
        "license_note": "CONFLICT FLAGGED: mirror card says MIT; the original KHATT README says the database is free for academic and research purposes. Treat as research-only; do not redistribute commercially.",
        "language": "ar", "script": "Arabic", "doc_type": "handwritten_paragraph_line",
        "layout": "line", "style": "natural_handwriting",
    },
    "hoda": {
        "dataset": "Azadeh/HodaDataset",
        "upstream": "HODA handwritten Persian digit dataset (80,000 32x32 crops; Hoda_Test_20000 / Hoda_Train_60000 keys)",
        "source_url": "https://huggingface.co/datasets/Azadeh/HodaDataset",
        "upstream_url": "https://huggingface.co/datasets/Azadeh/HodaDataset",
        "license": "MIT (Hugging Face card metadata)",
        "license_url": "https://huggingface.co/datasets/Azadeh/HodaDataset",
        "license_note": "HF dataset card declares MIT; upstream HODA terms were not independently verified (card has no README text). Research/evaluation use; attribute.",
        "language": "fa", "script": "Arabic-Indic digits (Persian)", "doc_type": "isolated_digit",
        "layout": "digit_crop", "style": "isolated_digit",
    },
    "cord": {
        "dataset": "naver-clova-ix/cord-v2",
        "upstream": "CORD: A Consolidated Receipt Dataset for Post-OCR Parsing (Naver CLOVA; ICCV 2019 workshop)",
        "source_url": "https://huggingface.co/datasets/naver-clova-ix/cord-v2",
        "upstream_url": "https://github.com/clovaai/cord",
        "license": "CC-BY-4.0",
        "license_url": "https://creativecommons.org/licenses/by/4.0/",
        "license_note": "HF card declares cc-by-4.0; printed (not handwritten) receipts, kept as a separate auxiliary slice and NOT counted toward the 100 real handwritten images.",
        "language": "ko+en", "script": "Hangul+Latin", "doc_type": "printed_receipt",
        "layout": "receipt", "style": "printed",
    },
}

REVISIONS = {
    "gnhk": "0189a76ad06a7df77f21b1fb6fb1fd12414b00f3",
    "mr3z4": "591b05c9c937d2b63013436d0855ba1802cac880",
    "iam": "fbdad97500ce54635c0d1ba306bf535cb40656cf",
    "khatt": "0535f85e967ee715f1ac01f2af802130d26567ac",
    "hoda": "7e5462738747b3fc9ee5aa5d87aa1c6c1a6f85e6",
    "cord": "7f0115a4b758a71d6473b8d085751692da2fef98",
}


# --------------------------------------------------------------------------- I/O
def http_bytes(url: str, timeout: int = 180, attempts: int = 6, throttle: bool = False) -> bytes:
    last = None
    for a in range(attempts):
        try:
            if throttle and a == 0:
                time.sleep(1.2)
            req = urllib.request.Request(url, headers=UA)
            with urllib.request.urlopen(req, timeout=timeout) as r:
                return r.read()
        except Exception as e:  # noqa: BLE001
            last = e
            code = getattr(e, "code", None)
            if code in (429, 500, 502, 503, 504):
                wait = min(90, 15 * (a + 1))
            else:
                wait = 3 * (a + 1)
            print(f"  retry {a + 1}/{attempts} after {wait}s: {type(e).__name__} {e}", flush=True)
            time.sleep(wait)
    raise RuntimeError(f"download failed: {url}: {last}")


def http_json(url: str, timeout: int = 120, attempts: int = 6):
    return json.loads(http_bytes(url, timeout=timeout, attempts=attempts, throttle=True).decode("utf-8"))


def save_bytes(path: Path, data: bytes):
    path.parent.mkdir(parents=True, exist_ok=True)
    tmp = path.with_suffix(path.suffix + ".part")
    with open(tmp, "wb") as f:
        f.write(data)
    tmp.replace(path)


def ensure_raw():
    """Download raw parquet files if missing; fetch GNHK metadata if missing."""
    for rel, (url, expected) in RAW_FILES.items():
        p = ROOT / rel
        if p.exists() and p.stat().st_size == expected:
            continue
        print(f"downloading {rel} ({expected} bytes) ...", flush=True)
        p.parent.mkdir(parents=True, exist_ok=True)
        data = http_bytes(url, timeout=600, attempts=4)
        if len(data) != expected:
            raise RuntimeError(f"size mismatch {rel}: {len(data)} != {expected}")
        save_bytes(p, data)
    meta_p = RAW / "gnhk_meta" / "gnhk_all_meta.json"
    if not meta_p.exists():
        print("fetching GNHK metadata via datasets-server ...", flush=True)
        meta = []
        for sp, total in (("train", 515), ("test", 172)):
            for off in range(0, total, 50):
                u = "https://datasets-server.huggingface.co/rows?" + urllib.parse.urlencode(
                    {"dataset": DATASETS["gnhk"], "config": "default", "split": sp,
                     "offset": off, "length": min(50, total - off)})
                j = http_json(u)
                for row in j["rows"]:
                    r = row["row"]
                    meta.append({"_split": sp, "_idx": row["row_idx"], "filename": r["filename"],
                                 "text": r["text"], "annotations": r["annotations"]})
                print(f"  {sp} {off} n={len(j['rows'])}", flush=True)
        meta_p.parent.mkdir(parents=True, exist_ok=True)
        meta_p.write_text(json.dumps(meta, ensure_ascii=False), encoding="utf-8")
    if not (RAW / "source_revisions.json").exists():
        (RAW / "source_revisions.json").write_text(json.dumps(REVISIONS, indent=1), encoding="utf-8")


def base_record(source, sample_id, image_rel, width, height, gt_text, split, source_split,
                doc_id, source_item, gt_source, *, extra=None, benchmark_group="real_handwritten",
                counts_toward_real=True, handwritten=True, synthetic=False, stress_tags=None,
                gt_extra_prices=(), gt_extra_codes=(), gt_extra_units=()):
    s = SOURCES[source]
    rm = image_metrics(ROOT / image_rel)
    nf = numeric_fields(gt_text, gt_extra_prices, gt_extra_codes, gt_extra_units)
    rec = {
        "id": sample_id,
        "source": source,
        "dataset": s["dataset"],
        "dataset_revision": REVISIONS[source],
        "source_url": s["source_url"],
        "upstream_url": s["upstream_url"],
        "source_item": source_item,
        "license": s["license"],
        "license_url": s["license_url"],
        "license_note": s["license_note"],
        "language": s["language"],
        "script": s["script"],
        "doc_type": s["doc_type"],
        "layout": s["layout"],
        "style": s["style"],
        "handwritten": bool(handwritten),
        "synthetic": bool(synthetic),
        "split": split,
        "source_split": source_split,
        "doc_id": doc_id,
        "image_path": image_rel,
        "width": width,
        "height": height,
        "sha256": sha256_file(ROOT / image_rel),
        "quality": quality_label(rm, min(width, height), synthetic=synthetic, stress=bool(stress_tags)),
        "quality_metrics": {k: rm[k] for k in ("mean_luma", "contrast_std", "sharpness_lapvar")},
        "gt_text": gt_text,
        "gt_lines": gt_text.split("\n") if gt_text else [],
        "gt_numbers": nf["gt_numbers"],
        "gt_prices": nf["gt_prices"],
        "gt_codes": nf["gt_codes"],
        "gt_units": nf["gt_units"],
        "gt_source": gt_source,
        "gt_source_url": s["source_url"],
        "review": "programmatic",
        "human_review": "none",
        "review_policy": "numeric_gt_v1 (regex + structured fields; see docs/ocr/GROUND_TRUTH.md)",
        "counts_toward_real": bool(counts_toward_real),
        "benchmark_group": benchmark_group,
        "privacy_flags": privacy_flags(gt_text),
        "stress_tags": list(stress_tags or []),
    }
    if extra:
        rec.update(extra)
    return rec


def finish_image(src_bytes: bytes, dest: Path):
    try:
        im = Image.open(io.BytesIO(src_bytes))
        im.load()
        w, h = im.size
    except Exception as e:  # noqa: BLE001
        raise RuntimeError(f"not a decodable image: {dest}: {e}")
    save_bytes(dest, src_bytes)
    return w, h


# --------------------------------------------------------------------------- GNHK
def gnhk_annotation_stats(annotations):
    anns = json.loads(annotations)
    types = collections.Counter(a.get("type") for a in anns)
    special = sum(1 for a in anns if a.get("text") in ("%math%", "%SC%", "%NA%"))
    return len(anns), dict(types), special


def select_gnhk(meta):
    phone = re.compile(r"(?:\d[\s\-()]*){10,}")

    def clean(m):
        t = m["text"] or ""
        if "%math%" in m["annotations"]:
            return False
        if "@" in t or "http" in t.lower() or "www." in t.lower():
            return False
        if phone.search(t):
            return False
        if not (60 <= len(t) <= 1200):
            return False
        if len(t.splitlines()) < 2:
            return False
        return True

    def isnum(m):
        return bool(re.search(r"\d", m["text"]))

    def hasprice(m):
        return bool(numeric_fields(m["text"])["gt_prices"])

    rng = random.Random(SEED)
    # Selection is independent of the local download cache so re-runs are stable.
    # Pool: clean pages (no %math%, no email/URL/10+digit run), 80..1200 chars, >=3 lines.
    def pool(sp):
        return sorted([m for m in meta if m["_split"] == sp and clean(m)
                       and len(m["text"]) >= 80 and len(m["text"].splitlines()) >= 3],
                      key=lambda m: m["_idx"])

    pool_tr, pool_te = pool("train"), pool("test")
    def pick(pool, n_num, n_non, n_price_num, excluded=()):
        """Prioritise price/currency-context pages, then fill numeric + non-numeric slots."""
        avail = [m for m in pool if m not in excluded]
        price = [m for m in avail if isnum(m) and hasprice(m)]
        num = [m for m in avail if isnum(m) and not hasprice(m)]
        non = [m for m in avail if not isnum(m)]
        psel = rng.sample(price, n_price_num)
        nsel = rng.sample(num, n_num - n_price_num)
        nonsel = rng.sample(non, n_non)
        return psel + nsel + nonsel

    # 14 train numeric (4 with price context), 7 train non-numeric
    train = pick(pool_tr, 14, 7, 4)
    # 4 dev numeric (1 with price context), 3 dev non-numeric; disjoint from train
    dev = pick(pool_tr, 4, 3, 1, excluded=train)
    # 8 test numeric (2 with price context), 4 test non-numeric
    test = pick(pool_te, 8, 4, 2)
    train_num = [m for m in train if isnum(m)]
    train_non = [m for m in train if not isnum(m)]
    dev_num = [m for m in dev if isnum(m)]
    dev_non = [m for m in dev if not isnum(m)]
    test_num = [m for m in test if isnum(m)]
    test_non = [m for m in test if not isnum(m)]
    train = train_num + train_non
    dev = dev_num + dev_non
    test = test_num + test_non
    assert len(train) == 21 and len(dev) == 7 and len(test) == 12, (len(train), len(dev), len(test))
    assert len({(m["_split"], m["_idx"]) for m in train + dev + test}) == 40
    out = [("train", m) for m in train] + [("dev", m) for m in dev] + [("test", m) for m in test]
    return out


def build_gnhk(meta):
    samples = []
    selection = []
    for our_split, m in select_gnhk(meta):
        sp, idx, fn = m["_split"], m["_idx"], m["filename"]
        sid = f"gnhk_{sp}_{idx:04d}_{fn[:-4]}"
        rel = f"images/gnhk/{sid}.jpg"
        dest = ROOT / rel
        cache = RAW / "gnhk" / f"{sp}_{idx:04d}_{fn}.jpg"
        if cache.exists() and Image.open(cache).size[0] > 0:
            data = cache.read_bytes()
            w, h = finish_image(data, dest)
        else:
            # fetch the row to obtain a fresh signed image URL; mirror row JSON for audit
            row_cache = RAW / "gnhk_meta" / "rows" / f"{sp}_{idx:04d}.json"
            if row_cache.exists():
                rrow = json.loads(row_cache.read_text(encoding="utf-8"))
            else:
                u = "https://datasets-server.huggingface.co/rows?" + urllib.parse.urlencode(
                    {"dataset": DATASETS["gnhk"], "config": "default", "split": sp,
                     "offset": idx, "length": 1})
                j = http_json(u)
                rrow = j["rows"][0]["row"]
                row_cache.parent.mkdir(parents=True, exist_ok=True)
                row_cache.write_text(json.dumps(rrow, ensure_ascii=False), encoding="utf-8")
            if rrow["filename"] != fn:
                raise RuntimeError(f"GNHK row mismatch {sp}/{idx}: {rrow['filename']} != {fn}")
            data = http_bytes(rrow["image"]["src"], timeout=180)
            (RAW / "gnhk").mkdir(parents=True, exist_ok=True)
            cache.write_bytes(data)
            w, h = finish_image(data, dest)
        n_ann, types, n_special = gnhk_annotation_stats(m["annotations"])
        gt = m["text"]
        assert not privacy_flags(gt), (sid, privacy_flags(gt))
        rec = base_record(
            "gnhk", sid, rel, w, h, gt, our_split, sp, doc_id=fn, source_item=fn,
            gt_source="GNHK word annotations via page-level mirror 'text' column (type-H words in line_idx/x order; %SC%/%NA% removed; %math% pages excluded)",
            extra={
                "source_item_url": "https://www.goodnotes.com/gnhk",
                "gt_text_mirror": gt,
                "annotation_count": n_ann,
                "annotation_types": types,
                "special_tokens_removed": n_special,
                "word_count": len(gt.split()),
                "line_count": len(gt.splitlines()),
                "has_digits": bool(re.search(r"[0-9]", gt)),
            },
        )
        samples.append(rec)
        selection.append({"id": sid, "source": "gnhk", "source_split": sp, "row_idx": idx,
                          "source_item": fn, "our_split": our_split})
    print(f"GNHK: {len(samples)} samples", flush=True)
    return samples, selection


# --------------------------------------------------------------------------- MR3z4
def mr3z4_page_rows(split):
    p = RAW / "mr3z4" / f"data_{split}.csv"
    if not p.exists():
        # canonical copy lives at raw/mr3z4_data_{split}.csv from the HF repo
        alt = RAW / f"mr3z4_data_{split}.csv"
        if alt.exists():
            p = alt
        else:
            url = f"https://huggingface.co/datasets/MR3z4/persian-handwriting-ocr/resolve/main/data/{split}.csv"
            save_bytes(p, http_bytes(url, timeout=300))
    rows = list(csv.DictReader(open(p, encoding="utf-8-sig", newline="")))
    pg = collections.defaultdict(list)
    for r in rows:
        pg[r["page_id"]].append(r)
    return pg


def mr3z4_text(rows):
    """Build page GT with a geometry-validated reading order.

    Only pages whose blocks are vertically stacked (no y-overlap) and whose
    within-line annotation order is mostly right-to-left (x descending) are
    eligible; see select_pool. Order: block top-y -> line top-y -> CSV word order.
    Returns (gt_raw, gt_normalized, order_meta).
    """
    blocks = collections.OrderedDict()
    for r in rows:
        blocks.setdefault(r["block"], []).append(r)
    info = []
    for b, ws in blocks.items():
        ys = [int(w["y"]) for w in ws]
        info.append({"block": b, "y0": min(ys), "y1": max(ys), "words": ws})
        # line order within a block by mean y (ties -> source line id)
    info.sort(key=lambda d: (d["y0"], d["block"]))
    geometry_simple = all(b["y0"] >= a["y1"] - 12 for a, b in zip(info, info[1:]))
    pairs = desc = 0
    raw_lines, norm_lines = [], []
    for d in info:
        lines = collections.defaultdict(list)
        for w in d["words"]:
            lines[w["line"]].append(w)
            pairs += 0  # counted below
        for line in sorted(lines, key=lambda k: (sum(int(x["y"]) for x in lines[k]) / len(lines[k]), int(k))):
            ws = lines[line]  # preserve CSV annotation order inside a line
            for a, b in zip(ws, ws[1:]):
                pairs += 1
                if int(a["x"]) > int(b["x"]):
                    desc += 1
            raw_lines.append(" ".join(w["text_raw"].strip() for w in ws if w["text_raw"].strip()))
            norm_lines.append(" ".join(w["text"].strip() for w in ws if w["text"].strip()))
    consistency = round(desc / pairs, 3) if pairs else 1.0
    meta = {
        "geometry_simple": geometry_simple,
        "word_order_consistency_rtl": consistency,
        "block_count": len(info),
    }
    return "\n".join(raw_lines), "\n".join(norm_lines), meta


def build_mr3z4():
    info = {"train": (12, 8), "validation": (5, 3), "test": (5, 2)}
    rng = random.Random(SEED + 1)
    samples, selection = [], []
    for sp, (n_num, n_non) in info.items():
        pg = mr3z4_page_rows(sp)
        num_pool, price_pool, non_pool = [], [], []
        for pid, rows in pg.items():
            gt, _norm, ometa = mr3z4_text(rows)
            if privacy_flags(gt):
                continue
            if not (15 <= len(rows) <= 220):
                continue
            # reject ambiguous layouts: blocks must be vertically stacked and
            # within-line annotation order must be predominantly RTL
            if not ometa["geometry_simple"] or ometa["word_order_consistency_rtl"] < 0.75:
                continue
            n = sum(1 for r in rows if NUMBER_RE.search(r["text_raw"]))
            if n >= 3:
                num_pool.append(pid)
                if numeric_fields(gt)["gt_prices"]:
                    price_pool.append(pid)
            elif n == 0:
                non_pool.append(pid)
        # prioritise a few pages with price-like numeric context (thousands-grouped / currency)
        price_picks = rng.sample(sorted(price_pool), min(n_num, 2))
        other_num = [p for p in num_pool if p not in price_picks]
        picks = price_picks + rng.sample(sorted(other_num), n_num - len(price_picks)) + rng.sample(sorted(non_pool), n_non)
        for pid in picks:
            rows = pg[pid]
            gt, gt_norm, ometa = mr3z4_text(rows)
            assert not privacy_flags(gt), (pid, privacy_flags(gt))
            url = f"https://huggingface.co/datasets/MR3z4/persian-handwriting-ocr/resolve/main/raw/pages/{pid}.jpg"
            dest = IMAGES / "mr3z4" / f"mr3z4_{pid}.jpg"
            if dest.exists() and dest.stat().st_size > 1000:
                data = dest.read_bytes()
            else:
                data = http_bytes(url, timeout=180)
            w, h = finish_image(data, dest)
            rel = f"images/mr3z4/mr3z4_{pid}.jpg"
            our_split = {"train": "train", "validation": "dev", "test": "test"}[sp]
            rec = base_record(
                "mr3z4", f"mr3z4_{pid}", rel, w, h, gt, our_split, sp, doc_id=pid,
                source_item=f"raw/pages/{pid}.jpg",
                gt_source="MR3z4 data CSV word annotations (text_raw), joined in geometry-validated reading order: blocks by top y (non-overlapping) -> lines by mean y -> CSV word order (RTL)",
                extra={
                    "source_item_url": url,
                    "gt_text_normalized": gt_norm,
                    "word_count": len(rows),
                    "line_count": len(gt.splitlines()),
                    "block_count": ometa["block_count"],
                    "reading_order_meta": ometa,
                    "has_digits": bool(re.search(r"[0-9۰-۹٠-٩]", gt)),
                    "gt_note": "gt_text uses the dataset's text_raw (original annotation); gt_text_normalized is the dataset's hazm-normalized text. Pages with ambiguous multi-column/non-RTL annotation order were excluded from the pool. No manual correction.",
                },
            )
            samples.append(rec)
            selection.append({"id": rec["id"], "source": "mr3z4", "source_split": sp, "source_item": pid,
                              "our_split": our_split})
        print(f"MR3z4 {sp}: {len(picks)} samples", flush=True)
    return samples, selection


# --------------------------------------------------------------------------- IAM-line
def build_iam():
    rng = random.Random(SEED + 2)
    plan = {"train": 12, "validation": 5, "test": 8}
    samples, selection = [], []
    for sp, n in plan.items():
        rows = pq.read_table(RAW / "iam" / f"{sp}.parquet").to_pylist()
        pool = [i for i, r in enumerate(rows) if r.get("text") and 15 <= len(r["text"]) <= 160
                and not privacy_flags(r["text"])]
        picks = sorted(rng.sample(pool, n))
        for idx in picks:
            r = rows[idx]
            gt = r["text"]
            data = r["image"]["bytes"]
            rel = f"images/iam/iam_{sp}_{idx:04d}.jpg"
            w, h = finish_image(data, ROOT / rel)
            our_split = {"train": "train", "validation": "dev", "test": "test"}[sp]
            rec = base_record(
                "iam", f"iam_{sp}_{idx:04d}", rel, w, h, gt, our_split, sp,
                doc_id=f"iam:{sp}:{idx}", source_item=f"{sp}[{idx}]",
                gt_source="Teklia/IAM-line official 'text' label for the row (row_idx recorded); no correction",
                extra={
                    "source_item_url": f"https://huggingface.co/datasets/Teklia/IAM-line/blob/main/data/{sp}.parquet",
                    "word_count": len(gt.split()),
                    "line_count": 1,
                    "has_digits": bool(re.search(r"\d", gt)),
                    "gt_note": "Original IAM line IDs are not exposed by this parquet; row index within the official split is the source key. Images are resized to height 128 by Teklia.",
                },
            )
            samples.append(rec)
            selection.append({"id": rec["id"], "source": "iam", "source_split": sp, "row_idx": idx,
                              "our_split": our_split})
        print(f"IAM {sp}: {len(picks)} samples", flush=True)
    return samples, selection


# --------------------------------------------------------------------------- KHATT
def build_khatt():
    rows = pq.read_table(RAW / "khatt" / "train.parquet").to_pylist()
    rng = random.Random(SEED + 3)

    def prefix_of(p):
        return p.split("_Para")[0]

    cand = []
    for i, r in enumerate(rows):
        path = r["image"]["path"] or ""
        gt = r["text"] or ""
        if not path or not re.search(r"_Para\d+_\d+\.jpg$", path):
            continue
        if not (25 <= len(gt) <= 200) or len(gt.split()) < 4:
            continue
        if privacy_flags(gt):
            continue
        cand.append(i)
    # deterministic shuffle, then take rows with distinct writer/form prefix and paragraph stem
    rng.shuffle(cand)
    picked, seen_prefix, seen_para = [], set(), set()
    for i in cand:
        r = rows[i]
        path = r["image"]["path"]
        pre = prefix_of(path)
        para = path.rsplit("_", 1)[0]
        if pre in seen_prefix or para in seen_para:
            continue
        seen_prefix.add(pre)
        seen_para.add(para)
        picked.append(i)
        if len(picked) == 15:
            break
    assert len(picked) == 15, len(picked)
    split_plan = ["train"] * 8 + ["dev"] * 3 + ["test"] * 4
    samples, selection = [], []
    for idx, our_split in zip(picked, split_plan):
        r = rows[idx]
        gt = r["text"]
        path = r["image"]["path"]
        pre = prefix_of(path)
        rel = f"images/khatt/khatt_{idx:03d}_{pre}.jpg"
        w, h = finish_image(r["image"]["bytes"], ROOT / rel)
        rec = base_record(
            "khatt", f"khatt_{idx:03d}_{pre}", rel, w, h, gt, our_split, "train",
            doc_id=f"khatt:{pre}", source_item=path,
            gt_source="arOCRBench KHATT row 'text' (manually verified KHATT ground truth per upstream); no correction",
            extra={
                "source_item_url": "https://huggingface.co/datasets/ahmedheakl/arocrbench_khatt",
                "khatt_writer_form_prefix": pre,
                "khatt_paragraph_id": path.rsplit("_", 1)[0],
                "word_count": len(gt.split()),
                "line_count": 1,
                "has_digits": bool(re.search(r"[0-9٠-٩]", gt)),
                "gt_note": "KHATT image is a text-line crop. Split was assigned by us at the writer/form filename-prefix level (15 selected rows have 15 distinct prefixes); the source's only split is 'train'.",
            },
        )
        samples.append(rec)
        selection.append({"id": rec["id"], "source": "khatt", "source_split": "train", "row_idx": idx,
                          "source_item": path, "our_split": our_split})
    print(f"KHATT: {len(samples)} samples", flush=True)
    return samples, selection


# --------------------------------------------------------------------------- HODA
PERSIAN_DIGITS = "۰۱۲۳۴۵۶۷۸۹"


def build_hoda():
    rows = pq.read_table(RAW / "hoda" / "train.parquet", columns=["__key__", "png"]).to_pylist()
    by_class = collections.defaultdict(list)
    for i, r in enumerate(rows):
        key = r["__key__"]
        parts = key.split("/")
        if parts[0] == "Hoda_Test_20000" and len(parts) == 3:
            by_class[parts[1]].append(i)
    assert len(rows) == 80000 and all(len(by_class[str(c)]) == 2000 for c in range(10)), {k: len(v) for k, v in by_class.items()}
    samples, selection = [], []
    for c in range(10):
        for pos in (17, 1017):
            idx = by_class[str(c)][pos]
            r = rows[idx]
            key = r["__key__"]
            digit = PERSIAN_DIGITS[c]
            rel = f"images/hoda/hoda_test_{c}_{key.split('/')[2]}.png"
            w, h = finish_image(r["png"]["bytes"], ROOT / rel)
            rec = base_record(
                "hoda", f"hoda_test_{c}_{key.split('/')[2]}", rel, w, h, digit, "test", "test",
                doc_id=key, source_item=key,
                gt_source="class label from HODA-style key path Hoda_Test_20000/<class>/<id>, mapped to the Persian numeral; no correction",
                extra={
                    "source_item_url": "https://huggingface.co/datasets/Azadeh/HodaDataset",
                    "digit_class_ascii": str(c),
                    "word_count": 1,
                    "line_count": 1,
                    "has_digits": True,
                    "gt_note": "Isolated 32x32 handwritten digit crop; class from dataset folder key, not independently human-verified in this task.",
                },
            )
            samples.append(rec)
            selection.append({"id": rec["id"], "source": "hoda", "source_split": "test", "source_item": key,
                              "our_split": "test"})
    print(f"HODA: {len(samples)} samples", flush=True)
    return samples, selection


# --------------------------------------------------------------------------- CORD (printed aux)
def _walk_gt(obj, path, prices, codes, units):
    if isinstance(obj, dict):
        for k, v in obj.items():
            _walk_gt(v, f"{path}.{k}" if path else k, prices, codes, units)
    elif isinstance(obj, list):
        for i, v in enumerate(obj):
            _walk_gt(v, f"{path}[{i}]", prices, codes, units)
    elif isinstance(obj, str):
        s = obj.strip()
        if not s:
            return
        kl = path.lower().rsplit(".", 1)[-1]
        if re.search(r"(price|subtotal|total|tax|discount|change)", kl, re.I) and re.search(r"\d", s):
            # exclude pure count fields such as menuqty_cnt / menutype_cnt
            if not re.search(r"(qty|cnt)", kl, re.I):
                prices.append(s)
        if re.search(r"(^|[._])(num|code|barcode|id)$", path, re.I) and re.search(r"\d", s):
            codes.append(s)
        if re.search(r"(^|[._])unit$", path, re.I):
            units.append(s)


def cord_text_and_struct(row):
    g = json.loads(row["ground_truth"])
    vl = g.get("valid_line", [])
    lines = []
    codes = []
    units = []
    for ln in vl:
        qs = [w["quad"] for w in ln["words"]]
        y = min(min(q["y1"], q["y2"], q["y3"], q["y4"]) for q in qs)
        x = min(min(q["x1"], q["x2"], q["x3"], q["x4"]) for q in qs)
        ws = sorted(ln["words"], key=lambda w: min(w["quad"][k] for k in ("x1", "x2", "x3", "x4")))
        txt = " ".join(w["text"] for w in ws)
        lines.append((y, x, txt))
        cat = (ln.get("category") or "").lower()
        if re.search(r"(\.|^)(num|code|barcode|id)$", cat) or cat.endswith(".num"):
            codes += [w["text"] for w in ws if re.search(r"\d", w["text"])]
        if cat.endswith(".unit") or cat.endswith(".units"):
            units += [w["text"] for w in ws]
    lines.sort(key=lambda t: (round(t[0], 1), t[1]))
    gt = "\n".join(t[2] for t in lines if t[2].strip())
    prices = []
    _walk_gt(g.get("gt_parse", {}), "", prices, codes, units)
    return gt, {"prices": prices, "codes": codes, "units": units}, g


def build_cord():
    rows = pq.read_table(RAW / "cord" / "test.parquet").to_pylist()
    rng = random.Random(SEED + 4)
    cand = []
    for i, r in enumerate(rows):
        gt, st, g = cord_text_and_struct(r)
        if not (60 <= len(gt) <= 1800):
            continue
        if privacy_flags(gt):
            continue
        if not st["prices"]:
            continue
        cand.append(i)
    picks = sorted(rng.sample(cand, 12))
    samples, selection = [], []
    for idx in picks:
        r = rows[idx]
        gt, st, g = cord_text_and_struct(r)
        rel = f"images/cord/cord_test_{idx:03d}.jpg"
        w, h = finish_image(r["image"]["bytes"], ROOT / rel)
        rec = base_record(
            "cord", f"cord_test_{idx:03d}", rel, w, h, gt, "printed_aux", "test",
            doc_id=f"cord:test:{idx}", source_item=f"test[{idx}]",
            gt_source="CORD valid_line words; lines sorted by top-left bbox; prices/codes from gt_parse + valid_line categories (structured)",
            benchmark_group="printed_aux", counts_toward_real=False, handwritten=False,
            gt_extra_prices=st["prices"], gt_extra_codes=st["codes"], gt_extra_units=st["units"],
            extra={
                "source_item_url": "https://huggingface.co/datasets/naver-clova-ix/cord-v2",
                "structured_gt": st,
                "word_count": len(gt.split()),
                "line_count": len(gt.splitlines()),
                "has_digits": True,
                "gt_note": "PRINTED receipt (not handwritten). GT text order is a bbox-sorted reading-order heuristic over CORD valid_line annotations; gt_parse totals/prices are official CORD structured labels.",
            },
        )
        samples.append(rec)
        selection.append({"id": rec["id"], "source": "cord", "source_split": "test", "row_idx": idx,
                          "our_split": "printed_aux", "image_id": g.get("meta", {}).get("image_id")})
    print(f"CORD (printed aux): {len(samples)} samples", flush=True)
    return samples, selection


# --------------------------------------------------------------------------- main
def main():
    ensure_raw()
    for d in ("gnhk", "mr3z4", "iam", "khatt", "hoda", "cord"):
        (IMAGES / d).mkdir(parents=True, exist_ok=True)
    meta = json.loads((RAW / "gnhk_meta" / "gnhk_all_meta.json").read_text(encoding="utf-8"))
    assert len(meta) == 687, len(meta)

    samples, selection = [], []
    for builder in (lambda: build_gnhk(meta), build_mr3z4, build_iam, build_khatt, build_hoda, build_cord):
        s, sel = builder()
        samples += s
        selection += sel

    # sanity: unique ids, unique image paths, unique (sha256) for real/aux
    ids = [s["id"] for s in samples]
    assert len(ids) == len(set(ids)), "duplicate ids"
    hashes = collections.Counter(s["sha256"] for s in samples)
    dups = [h for h, c in hashes.items() if c > 1]
    assert not dups, f"duplicate image bytes: {dups}"

    groups = collections.Counter(s["benchmark_group"] for s in samples)
    splits = collections.Counter(s["split"] for s in samples)
    summary = {
        "schema_version": "1.0",
        "generated_at": datetime.now(timezone.utc).isoformat(timespec="seconds"),
        "note": "Real handwritten and printed-aux part only; synthetic subset is merged by assemble_manifest.py",
        "seed": SEED,
        "counts_by_group": dict(groups),
        "counts_by_split": dict(splits),
        "counts_by_source": dict(collections.Counter(s["source"] for s in samples)),
        "sources": SOURCES,
        "datasets": DATASETS,
        "dataset_revisions": REVISIONS,
        "samples": samples,
    }
    (ROOT / "manifest_real.json").write_text(json.dumps(summary, ensure_ascii=False, indent=1), encoding="utf-8")
    (ROOT / "real_selection.json").write_text(json.dumps(selection, ensure_ascii=False, indent=1), encoding="utf-8")
    print("TOTAL real+aux:", len(samples), dict(groups), dict(splits))
    real = [s for s in samples if s["counts_toward_real"]]
    print("real handwritten:", len(real), dict(collections.Counter(s["split"] for s in real)))


if __name__ == "__main__":
    main()
