import urllib.request, sys, re
for ds in sys.argv[1:]:
    print("##########", ds)
    try:
        req=urllib.request.Request(f"https://huggingface.co/datasets/{ds}/raw/main/README.md", headers={"User-Agent":"dsh-ocr-data/1.0"})
        txt=urllib.request.urlopen(req, timeout=40).read().decode("utf-8","replace")
        # print frontmatter and first 1800 chars
        print(txt[:2600].replace("\r",""))
    except Exception as e:
        print("ERR", e)
