import urllib.request, urllib.parse, json
qs = ["persian","farsi","arabic handwritten","khatt","ifn enit","hoda","persian digits","handwritten","handwriting","htr","handwritten forms","handwritten invoice","handwritten receipt","handwritten numbers","handwritten digits","cvl","rimes","bentham","parzival","iam"]
seen = {}
for q in qs:
    params = urllib.parse.urlencode({"search": q, "limit": 30, "sort": "downloads", "direction": -1})
    try:
        with urllib.request.urlopen("https://huggingface.co/api/datasets?" + params, timeout=30) as r:
            data = json.load(r)
    except Exception as e:
        print("ERR", q, e); continue
    print("====", q)
    for d in data:
        i = d["id"]
        if i in seen: continue
        seen[i] = 1
        lic = ",".join(t for t in d.get("tags", []) if t.startswith("license:"))
        print(f'{i} | gated={d.get("gated")} | dl={d.get("downloads")} | {lic}')
