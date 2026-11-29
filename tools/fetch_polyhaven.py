"""Download CC0 assets from Poly Haven (https://polyhaven.com, CC0 licence).
Usage: python fetch_polyhaven.py <out_dir> <type:tex|model|hdri> <res> <asset> [asset...]"""
import json, os, sys, urllib.request
UA = {"User-Agent": "rlr-asset-fetch"}
def get(url):
    return urllib.request.urlopen(urllib.request.Request(url, headers=UA)).read()
def dl(url, path):
    if os.path.exists(path): return
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f: f.write(get(url))
out, kind, res, *assets = sys.argv[1:]
for a in assets:
    files = json.loads(get(f"https://api.polyhaven.com/files/{a}"))
    if kind == "hdri":
        e = files["hdri"][res]["hdr"]; dl(e["url"], f"{out}/{a}_{res}.hdr")
    elif kind == "tex":
        for m in ["Diffuse", "nor_gl", "arm", "Rough", "Displacement"]:
            if m in files and res in files[m]:
                e = files[m][res].get("jpg") or files[m][res].get("png")
                dl(e["url"], f"{out}/{a}/{a}_{m.lower()}_{res}.jpg")
    else:
        g = files["gltf"][res]["gltf"]
        dl(g["url"], f"{out}/{a}/{a}.gltf")
        for rel, e in g.get("include", {}).items():
            dl(e["url"], f"{out}/{a}/{rel}")
    print("ok", a, flush=True)
