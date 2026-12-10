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
	curl -sfL --retry 5 --retry-all-errors -o "$TMP/$id.zip" "https://ambientcg.com/get?file=${id}_2K-JPG.zip"
	mkdir -p "$TMP/$id" && unzip -oq "$TMP/$id.zip" -d "$TMP/$id"
	python3 -I tools_pool_convert.py acg "$TMP/$id" "$id" "$ASSETS/textures/real/$name"
done

# --- carrelage mosaique sombre d'Amini Allight (CC0 1.0) : bandeaux decoratifs -> pool_band ---
git clone -q --depth 1 https://github.com/amini-allight/poolrooms-textures "$TMP/amini"
python3 -I tools_pool_convert.py amini "$TMP/amini/img" small-tile "$ASSETS/textures/real/pool_band"

# --- accessoires mint.gg (CC0 1.0, GLB) ----------------------------------------------------
for m in life-buoy-ring lifebuoy-ring weathered-red-lifebuoy foam-pool-noodle pool-lane-rope swim-kickboard swim-starting-block diving-board; do
	curl -sfL --retry 5 --retry-all-errors -o "$ASSETS/poolrooms/props/$m.glb" "https://mint.gg/free-3d-models/download/$m"
done

# --- echelle de piscine OpenGameArt (CC0, plaggy) ------------------------------------------
curl -sfL --retry 5 --retry-all-errors -o "$TMP/ladder.zip" "https://opengameart.org/sites/default/files/Pool%20Ladder.zip"
unzip -oq "$TMP/ladder.zip" -d "$TMP/ladder"
cp "$TMP/ladder/Pool Ladder/PoolLadder.obj" "$ASSETS/poolrooms/props/pool_ladder.obj"

echo "Assets Poolrooms installes dans $ASSETS"

# ============================================================ rapport 2 (archetypes R01-R48)
# --- carrelages et materiaux ambientCG supplementaires (CC0 1.0) ----------------------------
# Tiles108 noir (R39, damier R44) - Tiles072 hexagones noirs (R38/R39) - Tiles032 metro vert (R41)
# Tiles141 beige tache (R42 Polluted Pools) - Tiles036 metro blanc (vestiaires R28-R30)
# Tiles020 mosaique cyan (fonds de bassins, Red Pools teintees) - Metal032 inox (echelles)
# Fence008B grille (R36) - Concrete034 beton clair (R32-R33) - Wood051 bois fonce (R45)
for pair in Tiles108:pool_black Tiles072:pool_hex Tiles032:pool_green Tiles141:pool_stained \
		Tiles036:pool_subway Tiles020:pool_mosaic Metal032:pool_inox Fence008B:pool_grate \
		Concrete034:pool_concrete Wood051:pool_wood_dark; do
	id="${pair%%:*}"; name="${pair##*:}"
	curl -sfL --retry 5 --retry-all-errors -o "$TMP/$id.zip" "https://ambientcg.com/get?file=${id}_2K-JPG.zip"
	mkdir -p "$TMP/$id" && unzip -oq "$TMP/$id.zip" -d "$TMP/$id"
	python3 -I tools_pool_convert.py acg "$TMP/$id" "$id" "$ASSETS/textures/real/$name"
done

# --- Poly Haven (CC0) : tole rouillee (R32-R36), plancher use (sauna R31), damier (R44) -------
for pair in rusty_metal_sheet:pool_rust wood_floor_worn:pool_sauna checkered_pavement_tiles:pool_checker; do
	id="${pair%%:*}"; name="${pair##*:}"
	mkdir -p "$TMP/$id"
	for m in diff:Color nor_gl:NormalGL rough:Roughness ao:AmbientOcclusion; do
		curl -sfL --retry 5 --retry-all-errors -o "$TMP/$id/${id}_${m##*:}.jpg" "https://dl.polyhaven.org/file/ph-assets/Textures/jpg/2k/$id/${id}_${m%%:*}_2k.jpg" || true
	done
	[ -s "$TMP/$id/${id}_AmbientOcclusion.jpg" ] || rm -f "$TMP/$id/${id}_AmbientOcclusion.jpg"
	python3 -I tools_pool_convert.py acg "$TMP/$id" "$id" "$ASSETS/textures/real/$name"
done

# --- sons Freesound (apercus HQ) : boucle sous-marine, ventilation, eclaboussure ------------
mkdir -p "$ASSETS/audio/real"
fs() { # id url sortie duree
	curl -sfL --retry 5 --retry-all-errors -o "$TMP/$1.mp3" "$2"
	ffmpeg -loglevel error -y -i "$TMP/$1.mp3" ${4:+-t $4} -ac 1 -ar 44100 -sample_fmt s16 "$ASSETS/audio/real/$3"
}
fs 366159 https://cdn.freesound.org/previews/366/366159_6725579-hq.mp3 pool_underwater_dcsfx.wav      # CC0, DCSFX
fs 504641 https://cdn.freesound.org/previews/504/504641_9395330-hq.mp3 pool_underwater_fission9.wav   # CC0, Fission9
fs 810873 https://cdn.freesound.org/previews/810/810873_5287430-hq.mp3 pool_hvac_sadiquecat.wav 180  # CC0, Sadiquecat
fs 269003 https://cdn.freesound.org/previews/269/269003_2663250-hq.mp3 pool_splash_lwdickens.wav      # CC BY, lwdickens
# credits (le CC BY de lwdickens impose l'attribution)
if ! grep -q "lwdickens" "$ASSETS/audio/real/CREDITS.txt" 2>/dev/null; then
	cat >> "$ASSETS/audio/real/CREDITS.txt" <<'TXT'
pool_underwater_dcsfx.wav :            DCSFX — "Underwater [Loop] AMB" (CC0) https://freesound.org/s/366159/
pool_underwater_fission9.wav :         Fission9 — "Underwater Ambience" (CC0) https://freesound.org/s/504641/
pool_hvac_sadiquecat.wav :             Sadiquecat — "Dehumidifier (Long version)" (CC0) https://freesound.org/s/810873/
pool_splash_lwdickens.wav :            lwdickens — "water-splash-2" (CC BY 4.0) https://freesound.org/s/269003/
TXT
fi
# --- modeles Poly Haven (CC0) : panneau sol glissant, canard, statues, bouee, luminaires, mobilier ---
python3 -I tools_polyhaven.py "$ASSETS/furniture" sofa_03 WetFloorSign_01 rubber_duck_toy marble_bust_01 \
	gothic_statue lifebuoy industrial_wall_sconce caged_hanging_light plastic_monobloc_chair_01 metal_trash_can \
	modular_industrial_pipes_01 flood_lights painted_wooden_bench steel_frame_shelves_01 power_box_01

# --- corps du joueur : packs CC0 de Quaternius (itch.io, telechargement via Chromium headless) ---
if [ ! -f "$ASSETS/models/player/player_body.glb" ] && command -v node >/dev/null; then
	Q="$TMP/quaternius"; mkdir -p "$Q"
	node tools_itch_download.js https://quaternius.itch.io/universal-base-characters "$Q" Standard
	node tools_itch_download.js https://quaternius.itch.io/universal-animation-library "$Q" Standard
	(cd "$Q" && unzip -qo "Universal Base Characters[Standard].zip" && unzip -qo "Universal Animation Library[Standard].zip")
	tools/godot --headless --path game --script core/BuildPlayerBody.gd -- \
		"--body=$Q/Universal Base Characters[Standard]/Base Characters/Godot - UE/Superhero_Male_FullBody.gltf" \
		"--anims=$Q/Universal Animation Library[Standard]/Unreal-Godot/UAL1_Standard.glb"
fi
# imports « keep » perimes (archive portable) : ResourceLoader croit la ressource importee et
# echoue ; sans eux, GLTFDocument lit directement les fichiers bruts, sans erreur en console
for d in "$ASSETS/furniture/sofa_03" "$ASSETS/models/player"; do
	[ -d "$d" ] && grep -rl 'importer="keep"' --include='*.import' "$d" | xargs -r rm -f
done
echo "Assets du rapport 2 installes"
