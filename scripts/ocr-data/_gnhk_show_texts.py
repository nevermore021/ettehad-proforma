import json, os
root=r"C:\important_mohsen\ettehad-proforma\_work\ocr-data"
meta=json.load(open(os.path.join(root,"raw","gnhk_meta","gnhk_all_meta.json"),encoding="utf-8"))
want=[("train",118),("test",168),("train",142),("train",500),("train",151),("train",214),("test",135),("train",193),("train",90),("train",96),("train",509),("test",29),("test",134),("train",116),("train",410),("train",440),("train",462),("test",156),("train",485),("train",55),("train",149)]
for sp,idx in want:
    m=next(x for x in meta if x["_split"]==sp and x["_idx"]==idx)
    print(f"#### {sp} {idx} {m['filename']}\n{(m['text'] or '')[:700]}\n")
