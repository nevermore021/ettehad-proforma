import urllib.request, urllib.parse, json, os, io
from PIL import Image
root=r"C:\important_mohsen\ettehad-proforma\_work\ocr-data"
out=os.path.join(root,"raw","gnhk"); os.makedirs(out,exist_ok=True)
def getj(u):
    return json.load(urllib.request.urlopen(urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"}), timeout=120))
def dl(u,p):
    req=urllib.request.Request(u, headers={"User-Agent":"dsh-ocr-data/1.0"})
    with urllib.request.urlopen(req, timeout=120) as r, open(p,"wb") as f: f.write(r.read())
want=[("train",63),("train",122),("train",62),("train",1),("train",123),("train",200),("train",303),("test",0),("test",1),("test",20),("test",21),("test",60),("test",61),("test",63),("test",22),("test",2)]
thumbs=[]
for sp,idx in want:
    j=getj(f"https://datasets-server.huggingface.co/rows?dataset=radhakrishnadeshpande%2Fgnhk-pagelevel&config=default&split={sp}&offset={idx}&length=1")
    row=j["rows"][0]; r=row["row"]; fn=r["filename"]
    tag=f"{sp}_{idx:04d}_{fn}"
    jp=os.path.join(out,tag+".json"); ip=os.path.join(out,tag+".jpg")
    json.dump(r,open(jp,"w",encoding="utf-8"),ensure_ascii=False)
    if not os.path.exists(ip): dl(r["image"]["src"],ip)
    im=Image.open(ip).convert("RGB"); print(sp,idx,fn,im.size,"anns",len(json.loads(r["annotations"])), "text:", (r["text"] or "")[:90].replace("\n"," / "))
    im.thumbnail((360,300)); thumbs.append((tag,im.copy()))
# contact sheet
cols=4; cw,ch=380,340; rows=(len(thumbs)+cols-1)//cols
sheet=Image.new("RGB",(cols*cw,rows*ch),(230,230,230))
from PIL import ImageDraw
d=ImageDraw.Draw(sheet)
for i,(tag,im) in enumerate(thumbs):
    x=(i%cols)*cw; y=(i//cols)*ch
    sheet.paste(im,(x+5,y+22)); d.text((x+5,y+4),tag[:50],fill=(0,0,0))
sp=os.path.join(root,"raw","gnhk_preview_sheet.jpg"); sheet.save(sp,quality=82); print("SHEET",sp,sheet.size)
