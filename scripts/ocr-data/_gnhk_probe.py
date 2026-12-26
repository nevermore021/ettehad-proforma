import urllib.request, urllib.parse, json
def get(u):
    return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=60))
for ds,cfg,sp,offs in [("radhakrishnadeshpande/gnhk-pagelevel","default","train",[0,20,60,120]),("radhakrishnadeshpande/gnhk-pagelevel","default","test",[0,20,60]),("radhakrishnadeshpande/gnhk-pagelevel","default","train",[200,300])]:
    for o in offs:
        try:
            j=get(f"https://datasets-server.huggingface.co/rows?dataset={urllib.parse.quote(ds)}&config={cfg}&split={sp}&offset={o}&length=4")
            for row in j["rows"]:
                r=row["row"]; ann=json.loads(r["annotations"]) if r.get("annotations") else []
                print(f"{sp}@{row['row_idx']} {r['filename']} anns={len(ann)} textlen={len(r['text'] or '')} :: {(r['text'] or '')[:140]!r}")
        except Exception as e: print("ERR",sp,o,e)
