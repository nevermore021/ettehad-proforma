import json, os
root=r"C:\important_mohsen\ettehad-proforma\_work\ocr-data\raw\gnhk"
for tag in ["train_0063_eng_AF_094.jpg","train_0122_eng_AS_055.jpg","train_0062_eng_AF_093.jpg"]:
    r=json.load(open(os.path.join(root,tag+".json"),encoding="utf-8"))
    anns=json.loads(r["annotations"])
    print("####",tag,"anns",len(anns),"types",set(a["type"] for a in anns))
    # group line_idx, polygon center y
    lines={}
    for a in anns:
        if a["type"]!="H": continue
        p=a["polygon"]; cy=(p["y0"]+p["y1"]+p["y2"]+p["y3"])/4; cx=(p["x0"]+p["x1"]+p["x2"]+p["x3"])/4
        lines.setdefault(a["line_idx"],[]).append((cx,cy,a["text"],a["polygon"]))
    for li in sorted(lines)[:14]:
        items=sorted(lines[li])
        print(f"L{li}:", " | ".join(f"{t}@{int(x)},{int(y)}" for x,y,t,p in items))
