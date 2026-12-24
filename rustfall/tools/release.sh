#!/usr/bin/env bash
# Construit le jeu et l'archive à envoyer : bash tools/release.sh
set -euo pipefail
cd "$(dirname "$0")/.."
npm run check && npx vite build --emptyOutDir
rm -f release/rustfall.zip dist/assets/*.woff
(cd dist && zip -qr -9 ../release/rustfall.zip .)
ls -l release/rustfall.zip; unzip -l release/rustfall.zip | tail -1
