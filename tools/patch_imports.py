"""Godot only auto-detects 3D usage for textures referenced by editor materials. Our textures are loaded from
code, so force: VRAM compression + mipmaps for all 3D textures, and the normal-map flag on normal maps."""
import glob, re, sys, os
root = sys.argv[1]
n = 0
for imp in glob.glob(os.path.join(root, "assets", "**", "*.import"), recursive=True):
    base = os.path.basename(imp)
    if not re.search(r"\.(png|jpg|jpeg)\.import$", base):
        continue
    if "/icons/" in imp:  # UI icons: lossless, but mipmapped so they downscale cleanly
        s = open(imp).read()
        s2 = re.sub(r"mipmaps/generate=\w+", "mipmaps/generate=true", s)
        if s2 != s:
            open(imp, "w").write(s2); n += 1
        continue
    s = open(imp).read()
    s2 = re.sub(r"compress/mode=\d", "compress/mode=2", s)
    s2 = re.sub(r"mipmaps/generate=\w+", "mipmaps/generate=true", s2)
    s2 = re.sub(r"detect_3d/compress_to=\d", "detect_3d/compress_to=0", s2)
    if "_nor_gl" in base or base.endswith("_normal.png.import"):
        s2 = re.sub(r"compress/normal_map=\d", "compress/normal_map=1", s2)
    if s2 != s:
        open(imp, "w").write(s2); n += 1
print("patched", n)
