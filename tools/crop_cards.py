"""Crop rendered card textures to their alpha bounds (same box for albedo+normal), pad, resize to POT, and dilate colour into transparent texels to avoid dark halos."""
import sys, glob, os
from PIL import Image, ImageFilter
d = sys.argv[1]
for alb in glob.glob(os.path.join(d, "*_albedo.png")):
    nrm = alb.replace("_albedo", "_normal")
    a = Image.open(alb).convert("RGBA"); n = Image.open(nrm).convert("RGBA")
    bbox = a.getchannel("A").point(lambda v: 255 if v > 8 else 0).getbbox()
    if not bbox: continue
    x0, y0, x1, y1 = bbox; pad = 4
    keep_bottom = "side" in alb or "grass" in alb
    box = (max(0, x0 - pad), max(0, y0 - pad), min(a.width, x1 + pad), a.height if keep_bottom else min(a.height, y1 + pad))
    w, h = box[2] - box[0], box[3] - box[1]
    tw = 1024 if w >= h else 512; th = 512 if w >= h else 1024
    if "grass" in alb: tw, th = 2048, 512
    out = []
    for im in (a, n):
        im = im.crop(box).resize((tw, th), Image.LANCZOS)
        # dilate RGB into transparent pixels
        rgb = im.convert("RGB"); alpha = im.getchannel("A")
        filled = rgb.copy()
        for _ in range(6):
            blur = filled.filter(ImageFilter.MaxFilter(5))
            mask = alpha.point(lambda v: 255 if v > 8 else 0)
            filled = Image.composite(rgb, blur, mask)
            rgb = filled
        im = Image.merge("RGBA", (*filled.split(), alpha))
        out.append(im)
    out[0].save(alb); out[1].save(nrm)
    print("cropped", os.path.basename(alb), box, (tw, th))
