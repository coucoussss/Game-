"""Range les icônes rendues par tools/blender/icons.py dans une planche, avec une ombre douce qui les détache du décor.
python3 tools/iconatlas.py <dossier des rendus> <planche.webp>"""
import re, sys
from PIL import Image, ImageFilter
SRC, OUT = sys.argv[1:3]; N = 160; PAD = 9; LIFT = {"mag": .62, "reload": .7, "head": .72, "robot": .72, "scanner": .85, "crate": .85, "antenna": .8, "grenade": .85}  # Objets sombres : éclaircis pour rester lisibles sur fond noir.
ts = open("src/ui/icons.ts").read(); names = re.search(r'SHEET = "([^"]+)"', ts).group(1).split(" "); cols = int(re.search(r"COLS = (\d+)", ts).group(1)); rows = -(-len(names) // cols)
sheet = Image.new("RGBA", (cols * N, rows * N))
for k, n in enumerate(names):
    im = Image.open(f"{SRC}/{n}.png").convert("RGBA"); im = im.crop(im.getchannel("A").point(lambda a: 255 if a > 12 else 0).getbbox()); s = (N - 2 * PAD) / max(im.size)
    im = im.convert("RGBa").resize((max(1, round(im.width * s)), max(1, round(im.height * s))), Image.LANCZOS).convert("RGBA"); cell = Image.new("RGBA", (N, N)); at = ((N - im.width) // 2, (N - im.height) // 2); cell.paste(im, at)
    if n in LIFT: r, g, b, a = cell.split(); cell = Image.merge("RGBA", (*(c.point(lambda v, k=LIFT[n]: round(255 * (v / 255) ** k)) for c in (r, g, b)), a))
    halo = cell.getchannel("A").filter(ImageFilter.GaussianBlur(3.2)).point(lambda a: min(150, int(a * .8))); base = Image.new("RGBA", (N, N), (4, 6, 8, 255)); base.putalpha(halo); base.alpha_composite(cell); sheet.paste(base, (k % cols * N, k // cols * N))
sheet.save(OUT, quality=84, alpha_quality=88, method=6); print(sheet.size, len(names))
