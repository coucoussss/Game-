# Rapport Gemini n° 2 : Poolrooms, ce qui est appliqué et où

Texte intégral du rapport : `poolrooms_gemini2.txt`. Données : `game/data/pool_archetypes.json`.

## Génération

| Point du rapport | Mise en œuvre |
|---|---|
| 48 archétypes R01–R48 en 8 familles : dimensions, profondeurs, connecteurs, adjacences, lumière (type, lux, K), RT60 | `pool_archetypes.json`, lu par `BkrPoolGen` |
| Profils Puriste / Étendu (pondérations par famille) | `BkrPoolGen.profile`, option du menu, fichier `user://reglages_poolrooms.cfg` |
| Connecteurs typés DRY / SHW / WAD / DEP / SUB / VRT / SLD / PRT | `BkrPoolGen.wall_ops`, `conn_type`, `_thresholds` |
| 4 règles de continuité hydraulique : un seul plan d'eau, fond fixé au seuil, marches ≤ 17 cm ou pente ≤ 10 %, plage sèche à +6 cm | `_thresholds`, `basin_r`. Le test vérifie les marches et la symétrie des seuils. |
| Matrice d'exclusion : interdictions dures, sas obligatoires, pénalités, délai de R25, plafonds par secteur, pas deux grands halls côte à côte | `weight`, `resolved`, `excluded`, `BkrPoolRooms._sas` |
| Validateur anti-blocage : graphe orienté, Tarjan, accessibilité avec ou sans lampe | `core/PoolValidator.gd`. Test : 0 piège sur 11 × 11 chunks. |
| Constructeurs des 48 salles | `core/PoolRooms.gd` |

## Rendu

| Point du rapport | Mise en œuvre |
|---|---|
| SDFGI anti-fuite : occlusion, `sdfgi_y_scale` à 50 %, rejet des normales SSIL | Fait, puis **remplacé** (10 déc.) : les captures montraient des plafonds marbrés et des salles grises. Les Poolrooms tournent sans SDFGI, avec des omnis de rebond sous les puits et luminaires, plus le VoxelGI des grands halls (`World.gd`, `ChunkView.gd`) |
| Murs de 0,4 à 0,5 m, dalles de plafond de 0,45 m | `PoolGen._walls`, `ChunkView` |
| Brume locale (FogVolume), ReflectionProbe en projection de boîte | `ChunkView._build_pool_extras` |
| OccluderInstance3D sur les murs pleins, occlusion culling activé | `ChunkView._build_occluders`, `project.godot` |
| VisibilityRange des petits objets (45 m, avec fondu) | `ChunkView._apply_visibility_ranges` |
| Carrelage PBR #E6ECEF–#F2F6F7, rugosité 0,08–0,18, joints 0,75–0,90 | `Materials.gd`, `BackroomsPBR.gdshader` |
| Eau : fenêtre de Snell à 48,6°, Fresnel F0 0,02, absorption de Beer-Lambert | `Water.gdshader` |
| Bande VHS en CompositorEffect dans le tampon HDR | `world/VhsCompositor.gd` (option « Bande magnétique VHS ») |

## Son

| Point du rapport | Mise en œuvre |
|---|---|
| 6 bus de réverbération (Dry_Wood, Tunnel, Corridor, Pool, Cathedral, Sublimity_Anomalous) | `BkrAudioEngine.ensure_pool_buses` |
| Un Area3D par salle, bus choisi d'après le RT60 de l'archétype | `ChunkView._build_reverb_areas`, `BkrPoolGen.reverb_bus` |
| `acoustic_mode` Réalisme / Anomalie Sublimity, bascule en direct | option du menu, `BkrAudioEngine.apply_acoustic_mode` |
| Occlusion par 1 à 2 rayons et par source (coupure des aigus) | `BkrAudioEngine._step_occlusion_batch` |
| Voix 3D recyclées au lieu d'un nœud par son | `BkrAudioEngine.play_3d_oneshot` |
| Sous l'eau : passe-bas à 420 Hz sur le Master, boucle sous-marine CC0 | `Player._update_underwater` |
| Sons Freesound : boucle sous-marine (DCSFX), ventilation (Sadiquecat), éclaboussure (lwdickens, CC BY) | `setup_poolrooms.sh`, `poolrooms_assets.md` |

## Monde

| Point du rapport | Mise en œuvre |
|---|---|
| Génération sur un thread de travail (WorkerThreadPool), un chunk par image | `World._bg_poll`. Le test vérifie que le plan est identique à celui du thread principal. |
| Persistance RLE des empreintes mouillées | `SaveStore.rle_encode`, `World.note_wet_print`, `World._restore_wet` |
| Spirale infinie par redirection topologique invisible | R23, portail `pool_spiral` |

| VoxelGI pour les grands halls R14–R20 | `World._update_hall_gi` : calculé à l'entrée d'un hall éclairé de la famille 3 ou d'une salle clé (R10, R12, R41, R44, R46, R47), deux au plus à la fois |
| Portails non euclidiens en SubViewport (caméra hors axe, plan proche oblique), dans des sas secs | `world/Portals.gd` et poches `loop` / `bigger` de `CanonGen` (environ 1 chunk sur 20 au L37) |

## Écart assumé

- **Origine flottante à 1024 m : non faite.** Les agents, la navigation, la mémoire des entités, la
  sauvegarde et le bruit des shaders travaillent en coordonnées monde absolues, à environ 150 endroits.
  Le rapport lui-même place le seuil critique à 32 768 unités. En 32 bits, la précision vaut encore
  0,1 mm à 1 km et 1 mm à 10 km : un recentrage déclenché à 1 km ferait courir le risque de régressions
  partout, sans gain visible. À reprendre si un joueur dépasse une dizaine de kilomètres.
- **MultiMesh :** les petits objets répétés sont peu nombreux dans une salle, donc VisibilityRange suffit.
