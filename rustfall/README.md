# Rustfall

Jeu de tir à la première personne pour navigateur (Three.js, TypeScript, Vite). Des machines ont pris la région : douze missions dans quatre cartes (dépôt, vieille ville, carrière, bunker), et une survie par vagues.

- Objectifs : nettoyer une zone, libérer et escorter des otages, voler des données, poser des charges, tenir une position, abattre un Colosse, fuir avant la fin du temps.
- Discrétion : les robots patrouillent, voient dans un cône, entendent les tirs (moins avec un silencieux), fouillent, préviennent les autres.
- 11 armes, trois étoiles par mission, un mode vétéran, des caches à trouver.
- `?map=bunker` (développement) démarre sur une autre carte.

```bash
npm install
npm run dev            # développement
npm run check          # types + tests
bash tools/release.sh  # release/rustfall.zip
```

## Organisation

- `src/core/` : simulation pure à pas fixe (monde, collisions, navigation, progression, robot-joueur de test) ; `mission.ts` (objectifs, otages, caches) et `senses.ts` (vue et ouïe des robots) ; `physics.ts` : corps libres (épaves désarticulées, objets du décor), purement visuels
- `src/data/` : missions, cartes, armes, robots, améliorations
- `src/render/` : décor, robots, otages, arme en main, effets ; `post.ts` : chaîne d'image (anticrénelage, ombres de contact, halo, flou de profondeur, étalonnage, agrandissement net)
- `src/ui/` : menus, HUD, commandes, textes (anglais et français)
- `src/platform/sdk.ts` : SDK CrazyGames v3 et publicités ; `src/audio/` : son
- `src/game.ts` : écrans, boucle, récompenses
- Le premier écran ne charge que le dépôt et deux armes ; les autres cartes, armes et otages arrivent à la demande (`src/render/assets.ts`)
- `tools/blender/map.py` et `maps/*.py` : une carte décrite en Python, cuite dans Blender, qui donne le `.glb` et ses collisions `.json`
- `tools/` : fabrication des ressources (Blender, compression) et tests en navigateur (serveur de dev sur le port 5311)

## Vidéos récompensées

Trois emplacements, toujours facultatifs : caisse de ravitaillement (toutes les 10 min), une reprise par partie (ou en crédits), doublement des gains. Le bouton n'existe pas si aucune vidéo n'est disponible, et rien n'est versé si elle n'est pas vue en entier.

## Tests

`npm test` fait gagner chacune des douze missions par un robot-joueur. `tools/e2e.mjs` (parties complètes, sauvetage d'otages, vidéos, absence de publicité, tactile), `tools/ui.mjs` (débordements, tailles de texte), `tools/prod.mjs` (version construite), `tools/shot.mjs` (captures image par image), `tools/balance.ts` (difficulté).

Les images des menus (`public/ui/`) se régénèrent avec `node tools/thumbs.mjs`, la planche d'effets avec `python3 tools/fxatlas.py public/assets/fx.webp`.
