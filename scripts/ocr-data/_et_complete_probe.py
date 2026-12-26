import urllib.request, urllib.parse, json
def get(u):
    return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=120))
ds="Rahvusarhiiv/et_handwriting_complete"
print(json.dumps(get(f"https://datasets-server.huggingface.co/size?dataset={urllib.parse.quote(ds)}").get("size",{}).get("dataset",{}))[:300])
print(get(f"https://datasets-server.huggingface.co/splits?dataset={urllib.parse.quote(ds)}").get("splits"))
for o in [0,50,100,200,400,800]:
    try:
        j=get(f"https://datasets-server.huggingface.co/rows?dataset={urllib.parse.quote(ds)}&config=default&split=train&offset={o}&length=2")
        for row in j["rows"]:
            r=row["row"]; im=r["image"]
            print(f"@{row['row_idx']} {im.get('width')}x{im.get('height')} title={r.get('document_title')!r} ref={r.get('AIS_reference')!r} pg={r.get('page_number')!r} altolen={len(r.get('alto') or '')}")
    except Exception as e: print("ERR",o,e)
