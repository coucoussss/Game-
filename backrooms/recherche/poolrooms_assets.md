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

## Sons

Aucun enregistrement de piscine couverte en CC0 vérifié n'est téléchargeable sans compte :
Freesound exige une connexion, et Artlist, Uppbeat et AudioJungle sont sous licence commerciale.
Le son des Poolrooms est donc synthétisé en code (`BkrAudioSynth`) : gouttes, clapotis, bourdonnement
de pompe à 50–120 Hz, et réverbération par bus selon le volume de la salle (règles 18 à 20 du rapport).
