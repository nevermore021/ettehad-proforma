# -*- coding: utf-8 -*-
"""Outlier check: within each category+column the new/old price ratio should be
tight (a list is re-priced roughly uniformly).  Flag cells whose ratio deviates
from the category median by more than 35% relative."""
import json, statistics, sys
o = json.load(open(r"C:\important_mohsen\ettehad-proforma\backend\wordpress-plugin\data\catalog.iran-ettehad.json", encoding="utf-8"))
n = json.load(open(r"C:\important_mohsen\_work\v2-audit\ie\catalog.ie.PL1405-08.draft.json", encoding="utf-8"))
def idx(c):
    return {v["id"]: (cat["id"], v) for cat in c["categories"] for v in cat["variants"]}
oi, ni = idx(o), idx(n)
groups = {}
for vid, (cid, vo) in oi.items():
    vn = ni[vid][1]
    for k, a in vo["prices"].items():
        b = vn["prices"].get(k)
        if a and b:
            groups.setdefault((cid, k), []).append((vid, a, b, b / a))
print(f"{'category':14s} {'column':13s} {'n':>3s} {'median':>7s} {'min':>7s} {'max':>7s}  outliers")
flagged = []
for (cid, k), rows in sorted(groups.items()):
    rs = [r[3] for r in rows]
    med = statistics.median(rs)
    outl = [r for r in rows if abs(r[3] / med - 1) > 0.35]
    print(f"{cid:14s} {k:13s} {len(rs):3d} {med:7.3f} {min(rs):7.3f} {max(rs):7.3f}  " +
          ("; ".join(f"{r[0]} {r[1]:,}->{r[2]:,} x{r[3]:.2f}" for r in outl) if outl else "-"))
    flagged += outl
print()
print("flagged cells:", len(flagged))
json.dump([dict(id=r[0], old=r[1], new=r[2], ratio=round(r[3], 4)) for r in flagged],
          open(r"C:\important_mohsen\_work\v2-audit\ie\PL1405-08_ratio_outliers.json", "w", encoding="utf-8"), ensure_ascii=False, indent=1)
