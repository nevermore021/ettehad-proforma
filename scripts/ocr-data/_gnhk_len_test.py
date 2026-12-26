import urllib.request, urllib.error, json
for ln in [100,50,20]:
    u=f"https://datasets-server.huggingface.co/rows?dataset=radhakrishnadeshpande%2Fgnhk-pagelevel&config=default&split=train&offset=0&length={ln}"
    try:
        with urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=120) as r:
            j=json.load(r); print("len",ln,"ok rows",len(j["rows"]),"num_rows_total",j.get("num_rows_total"))
    except urllib.error.HTTPError as e:
        print("len",ln,"ERR",e.code,e.read()[:300])
