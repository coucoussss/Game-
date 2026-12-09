# Convertit un jeu de textures PBR vers le format du jeu : <nom>_albedo.jpg, <nom>_normal.jpg (OpenGL),
# <nom>_orm.jpg (R = occlusion, G = rugosite, B = metal). Usage :
#   python3 -I tools_pool_convert.py acg <dossier> <id ambientCG> <sortie sans suffixe>
#   python3 -I tools_pool_convert.py amini <dossier img> <small-tile|big-tile> <sortie sans suffixe>
import glob
import os
import sys

from PIL import Image


def first(pattern):
    found = sorted(glob.glob(pattern))
    if not found:
        raise SystemExit("fichier introuvable : " + pattern)
    return found[0]


def main():
    kind, src, ident, out = sys.argv[1:5]
    if kind == "acg":
        alb = Image.open(first(os.path.join(src, "*_Color.jpg"))).convert("RGB")
        nrm = Image.open(first(os.path.join(src, "*_NormalGL.jpg"))).convert("RGB")
        rough = Image.open(first(os.path.join(src, "*_Roughness.jpg"))).convert("L")
        ao_files = glob.glob(os.path.join(src, "*_AmbientOcclusion.jpg"))
        ao = Image.open(ao_files[0]).convert("L") if ao_files else Image.new("L", alb.size, 255)
        metal = Image.new("L", alb.size, 0)
    else:
        alb = Image.open(os.path.join(src, ident + "-albedo.png")).convert("RGB")
        nrm = Image.open(os.path.join(src, ident + "-normal.png")).convert("RGB")
        rough = Image.open(os.path.join(src, ident + "-roughness.png")).convert("L")
        metal = Image.open(os.path.join(src, ident + "-metalness.png")).convert("L")
        ao = Image.new("L", alb.size, 255)
    size = alb.size
    rough = rough.resize(size)
    ao = ao.resize(size)
    metal = metal.resize(size)
    orm = Image.merge("RGB", (ao, rough, metal))
    alb.save(out + "_albedo.jpg", quality=92)
    nrm.resize(size).save(out + "_normal.jpg", quality=95)
    orm.save(out + "_orm.jpg", quality=92)


if __name__ == "__main__":
    main()
