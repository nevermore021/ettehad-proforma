import urllib.request, json
def j(u):
    return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=40))
for ds in ["MR3z4/persian-handwriting-ocr","HeOCR/hebrew-handwriting-lines-v1","Rahvusarhiiv/et_handwriting_recognition"]:
    print("####", ds)
    try:
        t=j(f"https://huggingface.co/api/datasets/{ds}/tree/main?recursive=true&expand=false")
        print("files:", len(t))
        for f in t[:25]: print(f.get("path"), f.get("size"), f.get("type"))
    except Exception as e: print("ERR", e)
for ds in ["Rahvusarhiiv/et_handwriting_recognition","radhakrishnadeshpande/gnhk-pagelevel","MR3z4/persian-handwriting-ocr","Mehdinmz/persian-handwritten-digits","HeOCR/hebrew-handwriting-lines-v1","OmarMDiab/Egyptian-Handwriting-Dataset"]:
    try:
        s=j(f"https://datasets-server.huggingface.co/size?dataset={urllib.parse.quote(ds)}")
        print("SIZE", ds, json.dumps(s.get("size",{}).get("dataset",{}))[:200])
    except Exception as e: print("SIZE ERR", ds, e)
