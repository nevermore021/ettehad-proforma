#!/usr/bin/env python
"""Convert a canonical catalog JSON (iran-ettehad shape) into the LONG-format
CSV the WordPress price-version importer accepts
(Azin_Price_Versions::parse_csv_text + map_headers, mode=long).

Why long format: the catalog has 11 categories with different price columns
(light/heavy, sch40/seamless/welded_*, sgp/sch20, unit_price ...).  In wide
mode every price_* header is mandatory for every row, so a single-header wide
CSV cannot express it.  In long mode each row is one (variant, price column)
pair, so each variant lists only the columns its category actually has.

Null prices (rendered as `*` / "on request" in the canonical catalog) are
written as the explicit marker `*`, which the importer stores as null again.

Usage: python catalog_to_import_csv.py <catalog.json> <out.csv>
Prints a JSON summary (rows, numeric cells, star cells, columns, sum).
"""
import csv
import json
import sys

HEADER = [
    "category_id", "category_title", "variant_id", "title", "size", "spec",
    "description", "unit", "bag_count", "price_key", "price_label", "price",
]


def main(src, dst):
    with open(src, encoding="utf-8") as f:
        cat = json.load(f)
    rows = []
    numeric = 0
    stars = 0
    total = 0
    variants = set()
    for c in cat["categories"]:
        labels = {col["key"]: col.get("label", col["key"]) for col in c.get("columns", [])}
        for v in c["variants"]:
            variants.add(v["id"])
            for k, val in (v.get("prices") or {}).items():
                if val is None:
                    price = "*"
                    stars += 1
                else:
                    price = str(int(val))
                    numeric += 1
                    total += int(val)
                rows.append({
                    "category_id": c["id"],
                    "category_title": c["title"],
                    "variant_id": v["id"],
                    "title": v.get("title", ""),
                    "size": v.get("size", ""),
                    "spec": v.get("spec", ""),
                    "description": v.get("description", ""),
                    "unit": c.get("unit", ""),
                    "bag_count": v.get("bag_count", ""),
                    "price_key": k,
                    "price_label": labels.get(k, k),
                    "price": price,
                })
    with open(dst, "w", encoding="utf-8", newline="") as f:
        w = csv.DictWriter(f, fieldnames=HEADER, lineterminator="\n")
        w.writeheader()
        for r in rows:
            w.writerow(r)
    print(json.dumps({
        "src": src, "dst": dst, "format": "long", "rows": len(rows),
        "variants": len(variants), "numeric_price_cells": numeric,
        "star_cells": stars, "sum_numeric": total, "header": HEADER,
    }, ensure_ascii=False))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
