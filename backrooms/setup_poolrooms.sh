#!/usr/bin/env bash
# Telecharge et installe les assets libres (CC0) des Poolrooms (Level 37) dans game/assets.
# Sources et licences : recherche/poolrooms_assets.md
set -euo pipefail
cd "$(dirname "$0")"
ASSETS="game/assets"
TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$ASSETS/textures/real" "$ASSETS/poolrooms/props"

# --- carrelages ambientCG (CC0 1.0) --------------------------------------------------------
# Tiles107 : carreaux blancs 12,5 cm (murs et plages)  -> pool_white
# Tiles135A : carreaux bleu nuit (Deep End, Zone 4)     -> pool_dark
# Tiles132A : mosaique bleu clair (rare, Zone 5)        -> pool_blue
for pair in Tiles107:pool_white Tiles135A:pool_dark Tiles132A:pool_blue; do
	id="${pair%%:*}"; name="${pair##*:}"
	curl -sfL -o "$TMP/$id.zip" "https://ambientcg.com/get?file=${id}_2K-JPG.zip"
	mkdir -p "$TMP/$id" && unzip -oq "$TMP/$id.zip" -d "$TMP/$id"
	python3 -I tools_pool_convert.py acg "$TMP/$id" "$id" "$ASSETS/textures/real/$name"
done

# --- carrelage mosaique sombre d'Amini Allight (CC0 1.0) : bandeaux decoratifs -> pool_band ---
git clone -q --depth 1 https://github.com/amini-allight/poolrooms-textures "$TMP/amini"
python3 -I tools_pool_convert.py amini "$TMP/amini/img" small-tile "$ASSETS/textures/real/pool_band"

# --- accessoires mint.gg (CC0 1.0, GLB) ----------------------------------------------------
for m in life-buoy-ring lifebuoy-ring weathered-red-lifebuoy foam-pool-noodle pool-lane-rope swim-kickboard swim-starting-block diving-board; do
	curl -sfL -o "$ASSETS/poolrooms/props/$m.glb" "https://mint.gg/free-3d-models/download/$m"
done

# --- echelle de piscine OpenGameArt (CC0, plaggy) ------------------------------------------
curl -sfL -o "$TMP/ladder.zip" "https://opengameart.org/sites/default/files/Pool%20Ladder.zip"
unzip -oq "$TMP/ladder.zip" -d "$TMP/ladder"
cp "$TMP/ladder/Pool Ladder/PoolLadder.obj" "$ASSETS/poolrooms/props/pool_ladder.obj"

echo "Assets Poolrooms installes dans $ASSETS"
