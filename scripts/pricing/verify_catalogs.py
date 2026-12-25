# -*- coding: utf-8 -*-
"""Validate the pricing deliverables under backend/wordpress-plugin/data/.

- catalog.json (lead-owned canonical Iran Ettehad list) must be untouched.
- catalog.iran-ettehad.json must be byte-identical to catalog.json.
- brands.json must describe the three canonical brands and agree with the
  catalog files (variant counts, dates, list numbers).
- catalog.azin.json / catalog.newpipe.json must follow the shared schema and
  carry only verified rows: unique ids/codes, integer Toman prices derived
  from the printed Rial amounts, no zero/negative prices, explicit
  verification_status.

Exit code 0 = all checks passed.
"""
from __future__ import annotations

import hashlib
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from pricing_common import DATA_DIR, SOURCES, sha256_file  # noqa: E402

# SHA-256 of the canonical catalog.json when the pricing work started
# (backed up to C:/important_mohsen/_work/pricing/backup-catalog.json).
# NOTE: the lead owns catalog.json and may legitimately extend it (e.g. the
# brand_id / verification_status keys added at 2026-12-24 14:44 local).  We
# therefore verify that every key/content of the start-of-work backup is still
# present and identical, and that catalog.iran-ettehad.json is byte-identical
# to the *current* catalog.json.
CANONICAL_CATALOG_SHA256_AT_START = "c4cce88c2b9596a8ecd40dca892f58fd3643410c80029300c99f82447b08bce0"
BACKUP = r"C:\important_mohsen\_work\pricing\backup-catalog.json"
COMMON_KEYS = ["schema_version", "version", "title", "brand", "supplier", "list_no", "source_date",
               "currency", "notes", "source", "categories"]
CAT_KEYS = ["id", "title", "title_en", "group", "description", "unit", "columns", "variants"]


def load(name):
    with open(os.path.join(DATA_DIR, name), encoding="utf-8") as f:
        return json.load(f)


def main():
    try:
        sys.stdout.reconfigure(encoding="utf-8")
    except Exception:
        pass
    errors = []

    def check(cond, msg):
        if not cond:
            errors.append(msg)
        return cond

    # ------------------------------------------------------------ canonical
    canon_path = os.path.join(DATA_DIR, "catalog.json")
    canon_sha = sha256_file(canon_path)
    canon = load("catalog.json")
    if os.path.exists(BACKUP):
        start = json.load(open(BACKUP, encoding="utf-8"))
        for k, v in start.items():
            if k == "categories":
                continue
            check(canon.get(k) == v, f"catalog.json: pre-existing top-level key {k!r} changed!")
        check(len(canon.get("categories", [])) == len(start["categories"]), "catalog.json: category list size changed")
        for a, b in zip(start["categories"], canon.get("categories", [])):
            check(a == b, f"catalog.json: pre-existing category {a.get('id')} changed!")
        extra = sorted(set(canon) - set(start))
        print(f"OK  catalog.json unchanged since start-of-work backup (sha256 {canon_sha[:12]}…"
              + (f"; lead-added top-level keys: {extra})" if extra else ")"))
    else:
        print(f"--  start-of-work backup not found at {BACKUP}; catalog.json sha256 {canon_sha}")
    copy_path = os.path.join(DATA_DIR, "catalog.iran-ettehad.json")
    check(os.path.exists(copy_path), "catalog.iran-ettehad.json missing")
    if os.path.exists(copy_path):
        check(sha256_file(copy_path) == canon_sha, "catalog.iran-ettehad.json differs from catalog.json")
    canon_variants = sum(len(c["variants"]) for c in canon["categories"])

    # ------------------------------------------------------------ catalogs
    brands = load("brands.json")
    check(isinstance(brands, list) and len(brands) == 3, "brands.json must be an array of 3 brands")
    check([b.get("id") for b in brands] == ["iran-ettehad", "azin", "newpipe"],
          "brands.json ids must be iran-ettehad, azin, newpipe")
    by_id = {b["id"]: b for b in brands}
    required_brand_fields = ["id", "slug", "name", "name_en", "tagline", "description", "website",
                             "logo_hint", "color", "catalog_file", "verification_status", "list_no",
                             "source_date", "variant_count"]
    for b in brands:
        for k in required_brand_fields:
            check(k in b, f"brands.json {b.get('id')}: missing field {k}")

    catalogs = {}
    for bid in ["iran-ettehad", "azin", "newpipe"]:
        b = by_id[bid]
        cf = b["catalog_file"]
        path = os.path.join(DATA_DIR, cf)
        if not check(os.path.exists(path), f"{cf} missing"):
            continue
        cat = load(cf)
        catalogs[bid] = cat
        for k in COMMON_KEYS:
            check(k in cat, f"{cf}: missing top-level key {k}")
        check(cat.get("brand_id") == bid, f"{cf}: brand_id must be {bid!r}")
        check(isinstance(cat["categories"], list) and len(cat["categories"]) > 0, f"{cf}: no categories")
        check(cat["currency"] == "IRT", f"{cf}: currency must be IRT")
        n = 0
        ids, codes = set(), set()
        for c in cat["categories"]:
            for k in CAT_KEYS:
                check(k in c, f"{cf}: category {c.get('id')} missing {k}")
            check(bool(c["title"]), f"{cf}: category {c.get('id')} empty title")
            check(bool(c["columns"]), f"{cf}: category {c.get('id')} has no columns")
            for col in c["columns"]:
                check("key" in col and "label" in col, f"{cf}: bad column in {c['id']}")
            check(len(c["variants"]) > 0, f"{cf}: category {c['id']} has no variants")
            for v in c["variants"]:
                n += 1
                check(bool(v.get("id")), f"{cf}: variant without id in {c['id']}")
                check(bool(v.get("size")), f"{cf}: variant {v.get('id')} without size")
                check(v["id"] not in ids, f"{cf}: duplicate variant id {v['id']}")
                ids.add(v["id"])
                if "code" in v:
                    check(v["code"] not in codes, f"{cf}: duplicate code {v['code']}")
                    codes.add(v["code"])
                prices = v.get("prices")
                if bid == "iran-ettehad":
                    # canonical list uses several price columns per category (light/heavy/...)
                    check(isinstance(prices, dict) and len(prices) > 0, f"{cf}: {v['id']} bad prices")
                    for kk, vv in (prices or {}).items():
                        check(vv is None or (isinstance(vv, int) and vv > 0),
                              f"{cf}: {v['id']} price {kk}={vv!r} invalid")
                    continue
                check(isinstance(prices, dict) and "unit_price" in prices, f"{cf}: {v['id']} bad prices")
                p = prices.get("unit_price")
                if p is not None:
                    check(isinstance(p, int) and p > 0, f"{cf}: {v['id']} non-positive/non-int price {p!r}")
                    check("listed_price_rial" in v, f"{cf}: {v['id']} missing listed_price_rial")
                    rial = v["listed_price_rial"]
                    check(isinstance(rial, int) and rial > 0, f"{cf}: {v['id']} bad rial {rial!r}")
                    if bid == "azin":
                        check(rial % 10 == 0 and p == rial // 10,
                              f"{cf}: {v['id']} Toman {p} is not exact Rial/10 of {rial}")
                    elif bid == "newpipe":
                        expect = rial // 10 if rial % 10 == 0 else (rial + 5) // 10
                        check(p == expect, f"{cf}: {v['id']} Toman {p} != expected {expect} from Rial {rial}")
                        if rial % 10:
                            check(v.get("price_conversion") == "rounded_to_nearest_toman",
                                  f"{cf}: {v['id']} rounded price lacks price_conversion flag")
                        else:
                            check("price_conversion" not in v, f"{cf}: {v['id']} unexpected price_conversion")
        check(n == b["variant_count"], f"{cf}: {n} variants but brands.json says {b['variant_count']}")
        check(len(cat["categories"]) == b.get("category_count", len(cat["categories"])),
              f"{cf}: category_count mismatch in brands.json")
        check(cat["source_date"] == b["source_date"], f"{cf}: source_date mismatch with brands.json")
        check(cat["list_no"] == b["list_no"], f"{cf}: list_no mismatch with brands.json")
        if bid == "iran-ettehad":
            check(cat == canon, "catalog.iran-ettehad.json content differs from catalog.json")
            check(n == canon_variants == 167, f"canonical variant count {canon_variants} != 167")
            check(cat["list_no"] == "PL1405-02" and cat["source_date"] == "1405/02/22", "canonical list/date changed")
        else:
            src = SOURCES[bid]
            check(cat["source"]["sha256"] == src["sha256"], f"{cf}: source sha256 mismatch")
            check(cat["verification_status"] == "verified_official_list", f"{cf}: unexpected verification_status")
            check(cat.get("vat_included_percent") == 10, f"{cf}: vat_included_percent must be 10")
            # original PDF hash, if the original is present on this machine
            pdf = os.path.join(r"C:\important_mohsen\_work\pricing\originals", src["file"])
            if os.path.exists(pdf):
                check(sha256_file(pdf) == src["sha256"], f"{cf}: original PDF hash mismatch for {pdf}")
        print(f"OK  {cf:28s} variants={n:3d} categories={len(cat['categories']):3d} "
              f"list_no={cat['list_no']!r} date={cat['source_date']} status={cat.get('verification_status', '(from brands.json)')}")

    # ------------------------------------------------------------ original PDFs
    for key in ("azin", "newpipe"):
        src = SOURCES[key]
        pdf = os.path.join(r"C:\important_mohsen\_work\pricing\originals", src["file"])
        if os.path.exists(pdf):
            check(sha256_file(pdf) == src["sha256"], f"original {src['file']} hash mismatch")
            print(f"OK  original {src['file']} sha256 verified")
        else:
            print(f"--  original {src['file']} not present at {pdf} (hash recorded in catalog/docs only)")

    # ------------------------------------------- Iran Ettehad PL1405-08 (new list)
    # A second, newer Iran Ettehad list that lives NEXT TO the canonical
    # PL1405-02 file (it does not replace it).  It must be reproducible from the
    # signed-off PDF by scripts/pricing/extract_iran_ettehad.py.
    new_cf = "catalog.iran-ettehad.PL1405-08.json"
    new_path = os.path.join(DATA_DIR, new_cf)
    if not check(os.path.exists(new_path), f"{new_cf} missing"):
        pass
    else:
        new = load(new_cf)
        src = SOURCES["iran-ettehad-new"]
        for k in COMMON_KEYS + ["brand_id", "verification_status", "price_basis"]:
            check(k in new, f"{new_cf}: missing top-level key {k}")
        check(new.get("brand_id") == "iran-ettehad", f"{new_cf}: brand_id must be 'iran-ettehad'")
        check(new.get("list_no") == "PL1405-08" and new.get("source_date") == "1405/09/18",
              f"{new_cf}: list_no/source_date must be PL1405-08 / 1405/09/18")
        check(new.get("currency") == "IRT" and new.get("currency_label") == "تومان", f"{new_cf}: currency")
        check(new.get("verification_status") == "extracted_checksum_verified", f"{new_cf}: verification_status")
        check(new["source"].get("sha256") == src["sha256"], f"{new_cf}: source sha256 mismatch with pricing_common.SOURCES")
        check(new["source"].get("pdf_url") == src["url"], f"{new_cf}: source pdf_url mismatch")
        # same category ids, same column keys, same variant ids as the canonical list
        canon_ids = {c["id"]: [v["id"] for v in c["variants"]] for c in canon["categories"]}
        new_ids = {c["id"]: [v["id"] for v in c["variants"]] for c in new["categories"]}
        check(list(new_ids) == list(canon_ids), f"{new_cf}: category ids/order differ from canonical list")
        for cid in canon_ids:
            check(sorted(new_ids.get(cid, [])) == sorted(canon_ids[cid]),
                  f"{new_cf}: variant ids of {cid} differ from canonical list")
        canon_cols = {c["id"]: [col["key"] for col in c["columns"]] for c in canon["categories"]}
        for c in new["categories"]:
            check([col["key"] for col in c["columns"]] == canon_cols.get(c["id"]),
                  f"{new_cf}: column keys of {c['id']} differ from canonical list")
        n = 0
        for c in new["categories"]:
            price_keys = [col["key"] for col in c["columns"] if col["key"] not in ("bag_count", "length")]
            for v in c["variants"]:
                n += 1
                check(v.get("source_page") in (1, 2), f"{new_cf}: {v['id']} bad source_page")
                check(set(v["prices"]) == set(price_keys), f"{new_cf}: {v['id']} price keys != columns")
                check(set(v.get("listed_price_text", {})) == set(price_keys), f"{new_cf}: {v['id']} listed_price_text keys")
                for kk, vv in v["prices"].items():
                    check(vv is None or (isinstance(vv, int) and vv > 0), f"{new_cf}: {v['id']} price {kk}={vv!r} invalid")
                    txt = v["listed_price_text"][kk]
                    if vv is None:
                        check(txt == "*", f"{new_cf}: {v['id']} {kk} null price but listed text {txt!r}")
                    else:
                        check(txt == f"{vv:,}", f"{new_cf}: {v['id']} {kk} {vv} != listed text {txt!r}")
                if "source_size" in v:
                    check(v["source_size"] != v["size"], f"{new_cf}: {v['id']} source_size redundant")
        check(n == 167, f"{new_cf}: expected 167 variants, got {n}")
        pdf = os.path.join(r"C:\important_mohsen\_work\pricing\originals", src["file"])
        if os.path.exists(pdf):
            check(sha256_file(pdf) == src["sha256"], f"{new_cf}: original PDF hash mismatch for {pdf}")
            # reproducibility: re-run the extractor into a temp file and compare
            import subprocess, tempfile
            with tempfile.TemporaryDirectory() as td:
                tmp = os.path.join(td, "re.json")
                r = subprocess.run([sys.executable, "-X", "utf8", "-W", "ignore",
                                    os.path.join(os.path.dirname(os.path.abspath(__file__)), "extract_iran_ettehad.py"),
                                    "--out", tmp], capture_output=True, text=True, encoding="utf-8")
                check(r.returncode == 0, f"{new_cf}: extractor failed: {(r.stderr or r.stdout)[-400:]}")
                if r.returncode == 0:
                    again = json.load(open(tmp, encoding="utf-8"))
                    again["source"]["extracted_at"] = new["source"]["extracted_at"]
                    check(again == new, f"{new_cf}: not reproducible from PDF (extractor output differs)")
        print(f"OK  {new_cf:40s} variants={n:3d} categories={len(new['categories']):3d} "
              f"list_no={new['list_no']!r} date={new['source_date']} status={new['verification_status']}")

    if errors:
        print("\nFAILED:")
        for e in errors:
            print(" -", e)
        raise SystemExit(1)
    print("\nAll pricing checks passed.")


if __name__ == "__main__":
    main()
