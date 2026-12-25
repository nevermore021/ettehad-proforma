# -*- coding: utf-8 -*-
"""
Independent oracle for T1.3a (golden search queries) over the REAL PL1405-08
catalog. Re-implements the documented search rules in Python (separately from
the Dart code) and emits the expected variant-id sets for 20 golden queries.
The Dart test then only asserts that searchCatalog() agrees with this file.
Output: app/test/fixtures/t1_3a_golden_search.json
"""
import json, io, os, re, sys
ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

SRC = os.path.join(ROOT, "backend", "wordpress-plugin", "data", "catalog.iran-ettehad.PL1405-08.json")
OUT = os.path.join(ROOT, "app", "test", "fixtures", "t1_3a_golden_search.json")

FA = "۰۱۲۳۴۵۶۷۸۹"; AR = "٠١٢٣٤٥٦٧٨٩"
def norm(s):
    out = []
    for ch in s:
        if ch in FA: out.append(str(FA.index(ch)))
        elif ch in AR: out.append(str(AR.index(ch)))
        else: out.append(ch)
    v = "".join(out).lower()
    for a, b in (("ي","ی"),("ى","ی"),("ك","ک"),("ۀ","ه"),("ة","ه"),("أ","ا"),("إ","ا"),("آ","ا"),("ؤ","و"),("ئ","ی"),("\u200c"," ")):
        v = v.replace(a, b)
    v = v.replace("\u200f", "").replace("\u200e", "")
    v = re.sub(r"[\u064B-\u065F\u0670]", "", v)
    v = re.sub(r"\s+", " ", v)
    return v.strip()

def subseq(needle, hay):
    i = 0
    for c in hay:
        if i < len(needle) and c == needle[i]: i += 1
    return i == len(needle)

d = json.load(io.open(SRC, encoding="utf-8"))
cats = d["categories"]

def search(query, category_id=None):
    nq = norm(query)
    toks = [t for t in nq.split(" ") if t]
    res = []
    for c in cats:
        if category_id and category_id != "all" and c["id"] != category_id: continue
        ctext = norm(f'{c["title"]} {c.get("title_en","")} {c.get("group","")} {c.get("description","")}')
        labels = " ".join(col.get("label","") for col in c.get("columns", []))
        for v in c["variants"]:
            hay = norm(f'{c["title"]} {c.get("title_en","")} {c.get("group","")} {v.get("size","")} {v.get("range_from") or ""} {v.get("range_to") or ""} {v["id"].replace("-"," ")} {labels}')
            hc = hay.replace(" ", "")
            if not toks: res.append(v["id"]); continue
            ok = True
            for t in toks:
                tc = t.replace(" ", "")
                if t in hay or tc in hc: s = 3
                elif t in ctext or tc in ctext.replace(" ", ""): s = 2
                elif len(t) > 2 and subseq(t, hc): s = 1
                else: s = 0
                if s == 0: ok = False; break
            if ok: res.append(v["id"])
    return sorted(res)

ALL = sorted(v["id"] for c in cats for v in c["variants"])
# 20 golden queries: (query, category filter or null, expectation descriptor)
Q = [
    ("", None, "empty -> all 167"),
    ("زانو", None, "Persian word hits 2 categories (elbow-45/90/180)"),
    ("سه‌راهی", None, "Persian with ZWNJ -> tee categories"),
    ("سه راهی", None, "ZWNJ replaced by space -> same as above"),
    ("TEE", None, "English uppercase -> tee categories"),
    ("tee", None, "English lowercase"),
    ("Nipple", None, "English -> nipple"),
    ("سردنده", None, "Persian -> nipple + double-nipple"),
    ("کپ", None, "Persian -> cap"),
    ("CAP", None, "English -> cap"),
    (".reducer", None, "subsequence path (dot+letters) -> reducer"),
    ("تبدیل", None, "Persian -> reducer + springer"),
    ("اسپرینگر", None, "Persian -> springer (single variant)"),
    ("elbow 90", None, "two tokens AND"),
    ("زانیو", None, "Persian typo (ی instead of ن) -> likely 0 or subsequence; oracle decides"),
    ("۱۲", None, "Persian digits -> size 12 variants"),
    ("12", None, "Latin digits"),
    ("10\" 2", None, 'two tokens with inch mark'),
    ("qqqq", None, "unknown -> empty (never fabricated)"),
    ("", "cap", "empty query + category filter -> 14"),
]

out = {"source": "catalog.iran-ettehad.PL1405-08.json", "total_variants": len(ALL), "queries": []}
for q, cid, desc in Q:
    ids = search(q, cid)
    out["queries"].append({"query": q, "categoryId": cid, "desc": desc, "expected": ids})
    print(f'{len(ids):>3}  {q!r:<22} cat={cid!s:<5} {desc}')

io.open(OUT, "w", encoding="utf-8", newline="\n").write(json.dumps(out, ensure_ascii=False, indent=1))
print("written", OUT, "queries", len(out["queries"]), "total", len(ALL))
