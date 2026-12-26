import urllib.request, urllib.parse, json
def get(u):
    return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=90))
ds="Rahvusarhiiv/et_handwriting_recognition"
for o in [0,1234,5000,20000,50000,100000,150000,200000,240000]:
    try:
        j=get(f"https://datasets-server.huggingface.co/rows?dataset={urllib.parse.quote(ds)}&config=default&split=train&offset={o}&length=3")
        for row in j["rows"]:
            r=row["row"]; im=r["image"]
            print(f"@{row['row_idx']} {im.get('width')}x{im.get('height')} doc={r['document']!r} ref={r['AIS_reference']!r} pg={r['page_number']!r} text={r['text']!r}")
    except Exception as e: print("ERR",o,e)
print("--- complete ---")
for ds2 in ["Rahvusarhiiv/et_handwriting_complete"]:
    try:
        j=get(f"https://datasets-server.huggingface.co/first-rows?dataset={urllib.parse.quote(ds2)}&config=default&split=train")
        print("features:", json.dumps(j.get("features"),ensure_ascii=False)[:900])
        for row in j["rows"][:2]:
            r=row["row"]; print({k:str(v)[:200] for k,v in r.items()})
    except Exception as e: print("ERR complete",e)
