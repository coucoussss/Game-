#!/usr/bin/env bash
# Construit la version Windows autonome (exe + pck, sans éditeur ni import au premier lancement)
# puis l'archive zip prête à distribuer. Usage : ./build_windows.sh
set -euo pipefail
cd "$(dirname "$0")"
G=tools/godot
[ -x "$G" ] || { echo "Lance d'abord ./setup.sh"; exit 1; }

# Tous les assets (textures 4K, sons, musique, modèles 3D) sont lus tels quels par le jeu
# (Image.load_from_file, FileAccess, GLTFDocument), comme dans la version PC : on les garde bruts
# (importer "keep") pour qu'ils soient copiés dans le pck sans conversion ni doublon.
find -L game/assets -type f ! -name '*.import' | while read -r f; do printf '[remap]\n\nimporter="keep"\n' > "$f.import"; done

echo "Import des ressources..."
$G --headless --path game --import >/dev/null 2>&1 || true

OUT=build/windows/Univers-Backrooms
rm -rf build/windows
mkdir -p "$OUT"
echo "Export Windows..."
$G --headless --path game --export-release "Windows" "../$OUT/Univers Backrooms.exe" 2>&1 | grep -vE "^\s*$" | tail -5

cat > "$OUT/LIS-MOI.txt" <<'EOF'
UNIVERS BACKROOMS - version Windows 64 bits

Pour jouer : double-clique sur "Univers Backrooms.exe".
Garde les fichiers "Univers Backrooms.pck" et "Univers Backrooms.exe" dans le meme dossier.

Si Windows affiche "Windows a protege votre ordinateur" :
clique "Informations complementaires", puis "Executer quand meme".

En cas de probleme, lance "Univers Backrooms.console.exe" : une fenetre noire affiche
les messages d'erreur (fais-en une capture).

Sauvegarde : %APPDATA%\Godot\app_userdata\Univers Backrooms\
EOF
sed -i "s/$/\r/" "$OUT/LIS-MOI.txt"
(cd build/windows && rm -f ../Univers-Backrooms-Windows.zip && zip -qr ../Univers-Backrooms-Windows.zip Univers-Backrooms)
ls -lh build/Univers-Backrooms-Windows.zip "$OUT"
