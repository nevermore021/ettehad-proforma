import urllib.request, json, os
from PIL import Image, ImageDraw
root=r"C:\important_mohsen\ettehad-proforma\_work\ocr-data"; out=os.path.join(root,"raw","gnhk"); os.makedirs(out,exist_ok=True)
def getj(u): return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=120))
def dl(u,p):
    with urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=120) as r, open(p,"wb") as f: f.write(r.read())
want=[("test",168),("train",500),("train",151),("train",485),("train",440),("train",193),("train",142),("train",118),("test",156),("train",96),("train",90),("train",509)]
thumbs=[]
for sp,idx in want:
    j=getj(f"https://datasets-server.huggingface.co/rows?dataset=radhakrishnadeshpande%2Fgnhk-pagelevel&config=default&split={sp}&offset={idx}&length=1")
    r=j["rows"][0]["row"]; fn=r["filename"]; tag=f"{sp}_{idx:04d}_{fn}"
    json.dump(r,open(os.path.join(out,tag+".json"),"w",encoding="utf-8"),ensure_ascii=False)
    ip=os.path.join(out,tag+".jpg")
    if not os.path.exists(ip): dl(r["image"]["src"],ip)
    im=Image.open(ip).convert("RGB"); print(tag,im.size,"anns",len(json.loads(r["annotations"])))
    im.thumbnail((360,300)); thumbs.append((tag,im.copy()))
cols=4; cw,ch=390,340; rows=(len(thumbs)+cols-1)//cols
sheet=Image.new("RGB",(cols*cw,rows*ch),(230,230,230)); d=ImageDraw.Draw(sheet)
for i,(tag,im) in enumerate(thumbs):
    x=(i%cols)*cw; y=(i//cols)*ch; sheet.paste(im,(x+5,y+22)); d.text((x+5,y+4),tag[:52],fill=(0,0,0))
sp=os.path.join(root,"raw","gnhk_preview2.jpg"); sheet.save(sp,quality=82); print("SHEET",sp,sheet.size)
