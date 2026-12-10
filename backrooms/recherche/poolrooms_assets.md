# Poolrooms (Level 37) : textures et accessoires

Recherche du 9 déc. 2026. Installation : `./setup_poolrooms.sh`.

## Il n'existe pas de « textures officielles »

Le niveau n'a pas de jeu de textures officiel :
- Les images d'origine sont des rendus 3D de Jared Pike (série *Dream Pools*, Blender + LuxCoreRender).
  Elles sont protégées par le droit d'auteur, et Jared Pike n'en distribue pas les textures.
- Les 4 visuels du Wikidot (Poolrooms-1 à 4) sont des rendus de u/AnarkyMusic, sous CC-BY-SA.
  Ce sont des références visuelles, pas des textures réutilisables.

Les Poolrooms reposent donc partout sur du carrelage générique. Nous utilisons uniquement des sources
CC0, choisies pour coller aux règles du rapport : carreaux de 10 à 15 cm, blanc #EAECEB–#F2F4F3,
joints gris clair, propreté clinique.

## Textures retenues (CC0 1.0)

| Fichier du jeu | Source | Usage |
|---|---|---|
| `pool_white_*` | [ambientCG Tiles107](https://ambientcg.com/view?id=Tiles107) | Murs, sols, plafonds : carreaux blancs de 12,5 cm (Zones 1, 2, 3) |
| `pool_dark_*` | [ambientCG Tiles135A](https://ambientcg.com/view?id=Tiles135A) | Deep End (Zone 4) : carreaux bleu nuit |
| `pool_blue_*` | [ambientCG Tiles132A](https://ambientcg.com/view?id=Tiles132A) | Bassins rares à petits carreaux bleus (Zone 5, façon Anemoiapolis) |
| `pool_band_*` | [Amini Allight, poolrooms-textures](https://github.com/amini-allight/poolrooms-textures) (small-tile) | Bandeaux de mosaïque sombre : lignes de nage, frises, ceintures de colonnes |
| `pool_tiles_*` | ambientCG Tiles133A (déjà en place) | Ancien carrelage, gardé pour les autres niveaux carrelés |

Également repérés, mais non retenus :
- [Backrooms PBR texture pack, OpenGameArt](https://opengameart.org/content/backrooms-pbr-texture-pack) (CC0) :
  ses carreaux de 25 cm à joints larges sont trop gros pour l'échelle d'une piscine.
- [Blue Pool Tiles, OpenGameArt](https://opengameart.org/content/blue-pool-tiles) (CC0) et
  [ShareTextures Pool Tiles](https://www.sharetextures.com/textures/floor/pool-tiles) (CC0) : bleus et saturés,
  ce qui contredit le canon (« l'albédo reste clair, c'est l'eau qui colore »).

## Accessoires (bouées, etc.)

D'après le rapport, le canon Wikidot ne contient **aucun objet** : les bouées sont un ajout de fan.
Elles restent donc des objets isolés, dans moins de 1 % des salles.

| Fichier | Source | Licence |
|---|---|---|
| `life-buoy-ring.glb` | [mint.gg Life Buoy Ring](https://mint.gg/free-3d-models/life-buoy-ring) | CC0 1.0 |
| `lifebuoy-ring.glb` | [mint.gg Lifebuoy Ring](https://mint.gg/free-3d-models/lifebuoy-ring) | CC0 1.0 |
| `weathered-red-lifebuoy.glb` | [mint.gg Weathered Red Lifebuoy](https://mint.gg/free-3d-models/weathered-red-lifebuoy) | CC0 1.0 |
| `foam-pool-noodle.glb` | [mint.gg Foam Pool Noodle](https://mint.gg/free-3d-models/foam-pool-noodle) | CC0 1.0 |
| `pool-lane-rope.glb` | [mint.gg Pool Lane Rope](https://mint.gg/free-3d-models/pool-lane-rope) | CC0 1.0 |
| `swim-kickboard.glb` | [mint.gg Swim Kickboard](https://mint.gg/free-3d-models/swim-kickboard) | CC0 1.0 |
| `swim-starting-block.glb` | [mint.gg Swim Starting Block](https://mint.gg/free-3d-models/swim-starting-block) | CC0 1.0 |
| `diving-board.glb` | [mint.gg Diving Board](https://mint.gg/free-3d-models/diving-board) | CC0 1.0 |
| `pool_ladder.obj` | [OpenGameArt Pool Ladder (plaggy)](https://opengameart.org/content/pool-ladder) | CC0 |

Les bouées gonflables colorées (anneau rayé) et le ballon de plage sont générés en code
(tore et sphère à quartiers) : aucun modèle CC0 fiable n'a été trouvé. Ceux de Sketchfab et de CGTrader
sont sous CC-BY, sous licence commerciale ou payants.

## Modèles Poly Haven (CC0)

Téléchargés en glTF 1k par `tools_polyhaven.py` (API publique, sans compte) dans `game/assets/furniture/`.

| Modèle | Usage |
|---|---|
| `WetFloorSign_01` | panneau « sol glissant » sur les plages |
| `plastic_monobloc_chair_01`, `metal_trash_can` | chaises et poubelle de plage |
| `lifebuoy` | bouée murale |
| `rubber_duck_toy` | canard géant de 1,2 m (R47) |
| `gothic_statue`, `marble_bust_01` | statues du diorama surréaliste (R47) |
| `industrial_wall_sconce`, `caged_hanging_light`, `flood_lights` (projecteur mural) | luminaires « sconce », « cage » et « flood » |
| `painted_wooden_bench` | bancs des vestiaires (R28) |
| `power_box_01`, `steel_frame_shelves_01`, `modular_industrial_pipes_01` | local de filtration (R32) |

Quand un fichier rassemble plusieurs variantes côte à côte, un filtre de nœud (`chemin#préfixe!exclu`)
n'en garde qu'une.

## Corps du joueur (Quaternius, CC0)

`player_body.glb` réunit deux packs : le corps « Universal Base Characters » (Superhero_Male) et
11 animations de l'« Universal Animation Library » (marche, petite foulée, sprint, accroupi, nage, saut).
Les deux utilisent le même squelette de 65 os. Les packs viennent d'itch.io, récupérés en navigateur
headless par `tools_itch_download.js`, puis assemblés par `core/BuildPlayerBody.gd`.

## Sons

Les aperçus Freesound (MP3 de haute qualité) se téléchargent sans compte. `setup_poolrooms.sh` les
convertit en WAV 16 bits dans `game/assets/audio/real/`.

| Fichier | Source | Licence | Usage |
|---|---|---|---|
| `pool_underwater_dcsfx.wav` | [Freesound 366159, DCSFX, « Underwater [Loop] AMB »](https://freesound.org/s/366159/) | CC0 | boucle tête sous l'eau |
| `pool_underwater_fission9.wav` | [Freesound 504641, Fission9, « Underwater Ambience »](https://freesound.org/s/504641/) | CC0 | réserve |
| `pool_hvac_sadiquecat.wav` | [Freesound 810873, Sadiquecat, « Dehumidifier (Long version) »](https://freesound.org/s/810873/) | CC0 | souffle des annexes sèches et des locaux techniques (180 premières secondes) |
| `pool_splash_lwdickens.wav` | [Freesound 269003, lwdickens, « water-splash-2 »](https://freesound.org/s/269003/) | **CC BY 4.0** : créditer « lwdickens » | éclaboussure |

Le reste du son des Poolrooms reste synthétisé en code (`BkrAudioSynth`) : gouttes, clapotis et
bourdonnement de pompe à 50–120 Hz. La réverbération passe par les 6 bus du rapport 2 (voir
`poolrooms_gemini2.md`).
