# Univers Backrooms (Godot 4.7.2)

Jeu Backrooms en première personne : simulation infinie, persistante, fidèle au wiki
(49 niveaux canon vérifiés, entités-agents, portails, sauvegarde). Projet Godot dans `game/`.

## Origine

Le projet vivait sur le PC de Léo (`C:\Users\leola\Projets\backrooms-univers-fusion\game`).
Ce code vient de l'archive portable du Drive du 8 déc. 2026 (14h55). Les reprises des plans des
L1, L2, L4 et L5 et la reprise du L0 faites le soir du 8 déc. sur le PC n'y sont **pas** : elles sont à refaire ici.

## Mise en place (conteneur Linux)

```bash
./setup.sh                      # Godot Linux + assets (435 Mo, non versionnés)
tools/godot --headless --path game --script core/Tests.gd          # tests (plusieurs minutes)
tools/godot --headless --path game --script core/PlanMap.gd -- --level=0 --out=plan.png --n=5
```

## Architecture des plans (`core/PlanGen.gd`)

- Chunks de 48 m (`SPAN`), zones = sites de Voronoi (`SITE_P` 56 m, déformés, ancrés au monde),
  macro-secteurs de 280 m (`sector_at`, `sector_category`).
- Style par zone tiré par N-WFC (`_style_of_site`) : block_maze, stagger, pillar_field, jog_rooms,
  void, closets, diagonal, long_corridor, arch_rooms, hole_field.
- Aides : `_irregular_lines`, `_line_in_zone`, `_add`, hachages `h01`/`hr`.
- `core/GrammarGen.gd` : plans propres à certains niveaux (hôtel, couloirs techniques…).

## Poolrooms (L37), d'après les deux rapports Gemini

- Les rapports sont dans `recherche/poolrooms_gemini.txt` et `poolrooms_gemini2.txt`. La synthèse
  « point par point » est dans `recherche/poolrooms_gemini2.md`. Les assets se téléchargent avec
  `./setup_poolrooms.sh`.
- Données : `game/data/pool_archetypes.json` (48 archétypes R01–R48, connecteurs, exclusions, bus de réverbération).
- Code :
  - `core/PoolGen.gd` (`BkrPoolGen`) : choix des salles de 24 m, seuils typés, continuité hydraulique ;
  - `core/PoolRooms.gd` : géométrie de chaque archétype ;
  - `core/PoolValidator.gd` : graphe orienté, Tarjan, zéro piège.
- Réglages joueur : profil Puriste / Étendu et acoustique Réalisme / Sublimity, dans
  `user://reglages_poolrooms.cfg`. Les captures et les playtests les ignorent.
- Test rapide : `BKR_TEST=_t_poolrooms_report` puis `BKR_TEST=_t_poolrooms_runtime`.
- Rendu : un seul processus lavapipe à la fois. Quatre en parallèle saturent la mémoire et sont tués.
  Compter environ 5 min par capture.

## Faits du wiki pour le L0

- Salles à piliers « toujours en grille », colonnes parfaitement espacées, sur des kilomètres
  (rapport Gemini : grille de 6 m), avec une asymétrie occasionnelle.
- Trous groupés en grille. « randomly segmented rooms, hallways, and stairs ».
- Arches : murs pâles, culs-de-sac, moquette épaisse.

## Objectifs en cours

1. Répartition spatiale : grille parfaite de piliers au L0, dédale de cloisons segmentées, casser les
   peignes réguliers (stagger, closets), plans propres à chaque niveau.
2. Graphismes et réalisme de chaque niveau (usure, taches, éclairage varié, échelle du papier peint).
   Auto-notation très sévère, objectif ≥ 9/10 par niveau.
3. Rien ne doit toucher la vraie sauvegarde de Léo. Assets uniquement CC0 ou crédités.

## Objectif permanent

Suivre `OBJECTIF.md` : boucle mesurer → corriger → vérifier → se renoter sévèrement → commit,
jusqu’à 9/10 minimum sur chaque critère de chaque niveau.

## Version web (artefact jouable sur iPhone/iPad)

Leçons du 10 déc. 2026 (plantages en boucle sur iPad, puis « Échec du chargement ») :
- **Son en mode flux** : `audio/general/default_playback_type.web=0`. En mode « échantillon » (défaut
  web depuis Godot 4.3), chaque son 3D crée ses propres nœuds Web Audio : 20 000 nœuds en une minute,
  15 000 vivants, Safari tue la page. En mode flux : 26 nœuds stables.
- **Pas de textures brutes** dans le paquet web : le jeu les lit en priorité et les envoie décompressées
  au GPU. Garder les textures importées, compressées (`compress/mode=2`) avec
  `textures/vram_compression/import_etc2_astc=true` pour iOS ; images réduites à 512 px.
- **Sons bruts obligatoires** (`importer="keep"` pour .wav et .mp3) : `AudioSynth` et le menu ne lisent
  que les fichiers d'origine. Modèles .glb : importés (le décodage brut coûte trop de mémoire).
- Chargeur : le paquet est rempli morceau par morceau dans un seul tampon et confié au système de
  fichiers sans recopie (`window.bkrLoadPck` dans l'index, `canOwn:true` dans index.js).
- Leçon du 11 déc. 2026 (son haché et jeu qui rame sur iPad) : la version web n'a qu'un fil, l'image et le
  mixage audio se le partagent. Sur le web, `BkrAudioEngine.web_light()` coupe les 6 bus de réverbération
  des Poolrooms (seul Room3D réverbère) et limite les voix 3D à 8. `project.godot` porte des réglages
  `.web` : tampon audio de 200 ms, pas de MSAA, ombres réduites, rendu 3D à 70 %.
- Toujours publier d'abord dans un artefact de test, et ne remplacer le vrai qu'après confirmation sur iPad.
