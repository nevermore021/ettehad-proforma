import urllib.request, json, os, time
root=r"C:\important_mohsen\ettehad-proforma\_work\ocr-data"
out=os.path.join(root,"raw","gnhk_meta"); os.makedirs(out,exist_ok=True)
def getj(u):
    for attempt in range(3):
        try:
            return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=180))
        except Exception as e:
            print("retry",attempt,e); time.sleep(2)
    raise
meta=[]
for sp,total in [("train",515),("test",172)]:
    for off in range(0,total,50):
        j=getj(f"https://datasets-server.huggingface.co/rows?dataset=radhakrishnadeshpande%2Fgnhk-pagelevel&config=default&split={sp}&offset={off}&length={min(50,total-off)}")
        for row in j["rows"]:
            r=row["row"]
            meta.append({"_split":sp,"_idx":row["row_idx"],"filename":r["filename"],"text":r["text"],"annotations":r["annotations"]})
        print(sp,off,"n",len(j["rows"]),flush=True)
json.dump(meta,open(os.path.join(out,"gnhk_all_meta.json"),"w",encoding="utf-8"),ensure_ascii=False)
print("saved",len(meta))
kws=["receipt","invoice","total","price","amount","paid","cash","bill","rs ","₦","$","cost","balance","payment","account","form","no.","date","qty","quantity","unit","warranty"]
for kw in kws:
    hits=[(m["_split"],m["_idx"],m["filename"]) for m in meta if kw.lower() in (m["text"] or "").lower()]
    print(f"{kw}: {len(hits)}; {hits[:10]}")
