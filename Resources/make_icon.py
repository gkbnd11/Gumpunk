# Bikin AppIcon.icns dari logo.png: kotak putih bersudut bulat ala ikon macOS.
import sys, subprocess, pathlib, tempfile
from PIL import Image, ImageDraw

here = pathlib.Path(__file__).parent
logo = Image.open(here / "logo.png").convert("RGBA")

# Hapus tanda "×" biru kecil di tengah (sisa penanda dari aplikasi desain).
px = logo.load()
w, h = logo.size
for y in range(h):
    for x in range(w):
        r, g, b, a = px[x, y]
        if b > 150 and b - r > 60 and b - g > 40:
            px[x, y] = (255, 255, 255, 255)

S = 1024
inset = 100                       # grid ikon macOS: konten 824px di kanvas 1024
size = S - 2 * inset
canvas = Image.new("RGBA", (S, S), (0, 0, 0, 0))
mask = Image.new("L", (S, S), 0)
ImageDraw.Draw(mask).rounded_rectangle([inset, inset, S - inset, S - inset], radius=185, fill=255)
bg = Image.new("RGBA", (S, S), (255, 255, 255, 255))
bg.paste(logo.resize((size, size), Image.LANCZOS), (inset, inset), logo.resize((size, size), Image.LANCZOS))
canvas.paste(bg, (0, 0), mask)
canvas.save(here / "AppIcon-1024.png")

with tempfile.TemporaryDirectory() as d:
    iconset = pathlib.Path(d) / "AppIcon.iconset"
    iconset.mkdir()
    for s in [16, 32, 128, 256, 512]:
        canvas.resize((s, s), Image.LANCZOS).save(iconset / f"icon_{s}x{s}.png")
        canvas.resize((s * 2, s * 2), Image.LANCZOS).save(iconset / f"icon_{s}x{s}@2x.png")
    subprocess.run(["iconutil", "-c", "icns", str(iconset), "-o", str(here / "AppIcon.icns")], check=True)
print("OK")

# Ikon menu bar (template: hitam + transparan, macOS otomatis menyesuaikan mode terang/gelap).
src = logo.convert("L")
bbox = Image.eval(src, lambda v: 255 - v).getbbox()      # potong margin putih
crop = logo.crop(bbox)
side = max(crop.size)
sq = Image.new("RGBA", (side, side), (255, 255, 255, 255))
sq.paste(crop, ((side - crop.width) // 2, (side - crop.height) // 2))
for px_size, name in [(18, "MenuBarIcon.png"), (36, "MenuBarIcon@2x.png")]:
    g = sq.convert("L").resize((px_size, px_size), Image.LANCZOS)
    alpha = Image.eval(g, lambda v: min(255, int((255 - v) * 1.4)))
    out = Image.new("RGBA", (px_size, px_size), (0, 0, 0, 0))
    out.putalpha(alpha)
    out.save(here / name)
print("menubar OK")
