import urllib.request, urllib.parse, json
qs = ["cheque","bank check","handwritten table","ledger","accounting handwriting","invoice handwritten","handwritten form","form ocr","Persian OCR","Persian handwritten words","persian letters handwritten","Arabic OCR","arabic handwritten words","urdu handwriting","handwritten math","handwritten notes","historical handwriting"]
seen=set()
for q in qs:
    params=urllib.parse.urlencode({"search":q,"limit":16,"sort":"downloads","direction":-1})
    try:
        with urllib.request.urlopen("https://huggingface.co/api/datasets?"+params, timeout=30) as r: data=json.load(r)
    except Exception as e:
        print("ERR",q,e); continue
    print("====",q)
    for d in data:
        i=d["id"]
        if i in seen: continue
        seen.add(i)
        lic=",".join(t for t in d.get("tags",[]) if t.startswith("license:"))
        print(f'{i} | gated={d.get("gated")} | dl={d.get("downloads")} | {lic}')
