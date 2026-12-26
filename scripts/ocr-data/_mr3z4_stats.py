import csv, re, collections, os
root=r"C:\important_mohsen\ettehad-proforma\_work\ocr-data\raw"
rows=[]
for sp in ["train","validation","test"]:
    p=os.path.join(root,f"mr3z4_data_{sp}.csv")
    with open(p,encoding="utf-8-sig",newline="") as f:
        rr=list(csv.DictReader(f))
    print(sp, len(rr), "pages", len(set(r["page_id"] for r in rr)))
    rows += [(sp,r) for r in rr]
from collections import defaultdict
pages=defaultdict(list)
for sp,r in rows: pages[r["page_id"]].append(r)
kw=["تومان","ریال","قیمت","فاکتور","کد","فهرست","جدول","مالیات","هزینه","عدد","درصد","متر","کیلو","دلار","یورو","شماره","تاریخ","فروش","خرید","سبد","محصول","کالا","صورتحساب","جمع","مبلغ"]
for kwd in ["تومان","ریال","قیمت","فاکتور","فهرست","کد","مالیات","هزینه","درصد","متر","کیلو","شماره","تاریخ","فروش","خرید","محصول","کالا","صورتحساب","جمع","مبلغ","جدول"]:
    hits=[(sp,r["page_id"],r["text_raw"]) for sp,r in rows if kwd in (r["text_raw"] or "")]
    print(f"KW {kwd}: {len(hits)} words on {len(set(h[1] for h in hits))} pages")
# counts of digits/latin
for label, pat in [("latin", r"[A-Za-z]{3,}"), ("digit", r"[0-9\u06F0-\u06F9]")]:
    hits=[(sp,r["page_id"]) for sp,r in rows if re.search(pat,r["text_raw"] or "")]
    print(label, "words",len(hits),"pages",len(set(h[1] for h in hits)))
# top pages by latin words and digit words
cnt=collections.Counter()
for sp,r in rows:
    if re.search(r"[A-Za-z]{2,}", r["text_raw"] or ""): cnt[r["page_id"]]+=1
print("top latin pages:", cnt.most_common(15))
cnt2=collections.Counter()
for sp,r in rows:
    if re.search(r"[0-9\u06F0-\u06F9]", r["text_raw"] or ""): cnt2[r["page_id"]]+=1
print("top digit pages:", cnt2.most_common(15))
# sample pages text
for pid in [p for p,_ in cnt.most_common(8)]:
    print("PAGE",pid,"n_words",len(pages[pid]))
    print(" | ".join(r["text_raw"] for r in pages[pid][:30])[:500])
