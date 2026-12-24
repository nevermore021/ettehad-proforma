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

    if errors:
        print("\nFAILED:")
        for e in errors:
            print(" -", e)
        raise SystemExit(1)
    print("\nAll pricing checks passed.")


if __name__ == "__main__":
    main()
