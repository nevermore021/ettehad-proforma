import urllib.request, json, sys
ds = sys.argv[1]
def get(url):
    req = urllib.request.Request(url, headers={"User-Agent":"dsh-ocr-data/1.0"})
    with urllib.request.urlopen(req, timeout=40) as r:
        return json.load(r)
print("DATASET", ds)
for ep in ["splits", "parquet"]:
    try:
        j = get(f"https://datasets-server.huggingface.co/{ep}?dataset={urllib.parse.quote(ds)}")
        if ep == "splits":
            print("splits:", j.get("splits"))
        else:
            for p in j.get("parquet_files", [])[:12]:
                print("parquet:", p.get("config"), p.get("split"), p.get("size"), p.get("url")[:140])
    except Exception as e:
        print(ep, "ERR", e)
try:
    j = get(f"https://datasets-server.huggingface.co/first-rows?dataset={urllib.parse.quote(ds)}&config=default&split=train")
    print("features:", json.dumps(j.get("features"), ensure_ascii=False)[:800])
    for row in j.get("rows", [])[:2]:
        r = row.get("row", {})
        print("ROW:", json.dumps({k:(str(v)[:220]) for k,v in r.items()}, ensure_ascii=False)[:900])
except Exception as e:
    print("first-rows ERR", e)
