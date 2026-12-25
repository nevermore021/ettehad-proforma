# -*- coding: utf-8 -*-
"""Compare PL1405-08 (new) against PL1405-02 (old) by variant id.
Outputs: counts, matched/new/removed, price changes (pct), star<->price transitions,
and category-level summaries.  Writes markdown + json."""
import json, sys, os, hashlib
from collections import OrderedDict

new_p, old_p, out_md, out_json = sys.argv[1:5]
new = json.load(open(new_p, encoding="utf-8"))
old = json.load(open(old_p, encoding="utf-8"))

def index(cat):
    d = OrderedDict()
    for c in cat["categories"]:
        for v in c["variants"]:
            d[v["id"]] = (c["id"], v)
    return d

ni, oi = index(new), index(old)
new_ids, old_ids = set(ni), set(oi)
matched = sorted(new_ids & old_ids)
added = sorted(new_ids - old_ids)
removed = sorted(old_ids - new_ids)

rows = []
changed = 0
price_pairs = 0
same = 0
trans_star_to_price = 0
trans_price_to_star = 0
trans_none = 0
for vid in matched:
    cnew, vn = ni[vid]
    cold, vo = oi[vid]
    if cnew != cold:
        rows.append((vid, "CATEGORY_CHANGED", cold, cnew, ""))
        continue
    keys = sorted(set(vn.get("prices", {})) | set(vo.get("prices", {})))
    diffs = []
    for k in keys:
        a = vo.get("prices", {}).get(k)
        b = vn.get("prices", {}).get(k)
        if a is None and b is None:
            continue
        if a is None and b is not None:
            trans_star_to_price += 1
            diffs.append(f"{k}: '*' -> {b:,}")
        elif a is not None and b is None:
            trans_price_to_star += 1
            diffs.append(f"{k}: {a:,} -> '*'")
        else:
            price_pairs += 1
            if a != b:
                changed += 1
                pct = (b - a) / a * 100 if a else float("nan")
                diffs.append(f"{k}: {a:,} -> {b:,} ({pct:+.1f}%)")
            else:
                same += 1
    if diffs:
        rows.append((vid, "PRICE", "", "", "; ".join(diffs)))

cat_stats = OrderedDict()
for cid in [c["id"] for c in new["categories"]]:
    n = sum(1 for v in ni.values() if v[0] == cid)
    o = sum(1 for v in oi.values() if v[0] == cid)
    m = sum(1 for vid in matched if ni[vid][0] == cid)
    cat_stats[cid] = dict(new=n, old=o, matched=m, added=sum(1 for x in added if ni[x][0] == cid),
                          removed=sum(1 for x in removed if oi[x][0] == cid))

L = []
L.append("# PL1405-08 vs PL1405-02 — ایران اتصال آسیا (diff by variant id)\n")
L.append(f"- new: `{os.path.basename(new_p)}` `{new['version']}`  sha256=`{hashlib.sha256(open(new_p,'rb').read()).hexdigest()[:16]}…`")
L.append(f"- old: `{os.path.basename(old_p)}` `{old['version']}`  sha256=`{hashlib.sha256(open(old_p,'rb').read()).hexdigest()[:16]}…`")
L.append(f"- variants: old={len(oi)} new={len(ni)} matched={len(matched)} added={len(added)} removed={len(removed)}")
L.append(f"- price cells (matched, both numeric): {price_pairs}  same={same}  changed={changed}")
L.append(f"- transitions: star->price={trans_star_to_price}  price->star={trans_price_to_star}")
L.append("")
L.append("## Per-category\n")
L.append("| category | old | new | matched | added | removed |")
L.append("|---|---:|---:|---:|---:|---:|")
for cid, s in cat_stats.items():
    L.append(f"| {cid} | {s['old']} | {s['new']} | {s['matched']} | {s['added']} | {s['removed']} |")
L.append("")
L.append("## Price changes (matched ids)\n")
if rows:
    L.append("| id | kind | old | new | detail |")
    L.append("|---|---|---|---|---|")
    for r in rows:
        L.append("| " + " | ".join(str(x).replace("|", "\\|") for x in r) + " |")
else:
    L.append("_No price differences among matched variants._")
L.append("")
L.append("## Added (only in PL1405-08)\n")
for vid in added:
    c, v = ni[vid]
    L.append(f"- `{vid}` ({c}) size={v['size']!r} prices={json.dumps(v.get('prices'), ensure_ascii=False)}")
L.append("")
L.append("## Removed (only in PL1405-02)\n")
for vid in removed:
    c, v = oi[vid]
    L.append(f"- `{vid}` ({c}) size={v['size']!r} prices={json.dumps(v.get('prices'), ensure_ascii=False)}")
L.append("")

md = "\n".join(L)
open(out_md, "w", encoding="utf-8").write(md)
json.dump(dict(summary=dict(old=len(oi), new=len(ni), matched=len(matched), added=added, removed=removed,
                           price_pairs=price_pairs, same=same, changed=changed,
                           star_to_price=trans_star_to_price, price_to_star=trans_price_to_star),
               categories=cat_stats, rows=rows),
          open(out_json, "w", encoding="utf-8"), ensure_ascii=False, indent=1)
print(md[:6000])
