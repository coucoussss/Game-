#!/usr/bin/env bash
# Prépare le projet Univers Backrooms dans un conteneur Linux :
# télécharge Godot 4.7.2 (Linux) et les assets (435 Mo) depuis l'archive portable du Drive.
set -euo pipefail
cd "$(dirname "$0")"

GODOT_URL="https://github.com/godotengine/godot-builds/releases/download/4.7.2-stable/Godot_v4.7.2-stable_linux.x86_64.zip"
# Archive portable Windows du 8 déc. 2026 (partage par lien) : contient game/assets
DRIVE_ID="15gstHxzRa-0e5u8jm-Es_hIs0laq4tvP"

mkdir -p tools
if [ ! -x tools/godot ]; then
  echo "Téléchargement de Godot 4.7.2..."
  curl -sSL -o tools/godot.zip "$GODOT_URL"
  unzip -q -o tools/godot.zip -d tools
  mv tools/Godot_v4.7.2-stable_linux.x86_64 tools/godot
  rm tools/godot.zip
fi

if [ ! -d game/assets/audio ]; then
  echo "Téléchargement des assets (531 Mo)..."
  [ -L game/assets ] && rm game/assets
  curl -sSL -o tools/portable.zip \
    "https://drive.usercontent.google.com/download?id=${DRIVE_ID}&export=download&confirm=t"
  unzip -q -o tools/portable.zip 'Backrooms/game/assets/*' -d tools/extract
  mv tools/extract/Backrooms/game/assets game/assets
  rm -rf tools/extract tools/portable.zip
fi

echo "Import du projet..."
tools/godot --headless --path game --import >/dev/null 2>&1 || true
echo "Prêt. Tests : tools/godot --headless --path game --script core/Tests.gd"
