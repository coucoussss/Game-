#!/bin/bash
# Construit le jeu et prépare l'archive à envoyer à CrazyGames.
set -e
cd "$(dirname "$0")/.."
npm run build
mkdir -p release
python3 - <<'P'
import os, zipfile
n = 0
with zipfile.ZipFile("release/glyphstorm.zip", "w", zipfile.ZIP_DEFLATED, compresslevel=9) as z:
    for d, _, files in os.walk("dist"):
        for f in sorted(files):
            p = os.path.join(d, f)
            z.write(p, os.path.relpath(p, "dist")); n += 1
print(n, "fichiers,", round(os.path.getsize("release/glyphstorm.zip") / 1e6, 2), "Mo")
P
