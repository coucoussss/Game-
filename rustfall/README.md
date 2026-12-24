# Rustfall

Jeu de tir à la première personne pour navigateur (Three.js, TypeScript, Vite). Des robots ont pris un dépôt : on le reprend, vague après vague.

```bash
npm install
npm run dev            # développement
npm run check          # types + tests
bash tools/release.sh  # release/rustfall.zip
```

## Organisation

- `src/core/` : simulation pure à pas fixe (monde, collisions, navigation, progression, robot-joueur de test)
- `src/data/` : armes, robots, améliorations
- `src/render/` : décor, robots, arme en main, effets, qualité
- `src/ui/` : menus, HUD, commandes, textes (anglais et français)
- `src/platform/sdk.ts` : SDK CrazyGames v3 et publicités ; `src/audio/` : son
- `src/game.ts` : écrans, boucle, récompenses
- `tools/` : fabrication des ressources (Blender, compression) et tests en navigateur (serveur de dev sur le port 5311)

## Vidéos récompensées

Trois emplacements, toujours facultatifs : caisse de ravitaillement (toutes les 10 min), une reprise par partie (ou en crédits), doublement des gains. Le bouton n'existe pas si aucune vidéo n'est disponible, et rien n'est versé si elle n'est pas vue en entier.

## Tests

`tools/e2e.mjs` (parties complètes, vidéos, absence de publicité, tactile), `tools/ui.mjs` (débordements, tailles de texte), `tools/balance.ts` (difficulté).
