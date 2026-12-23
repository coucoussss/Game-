# Glyphstorm

Un *survivors* où l'on lance ses sorts **en les dessinant**. Le temps ralentit pendant le tracé ; plus il est net, plus le sort est fort.
Une partie dure environ huit minutes et finit sur un boss. Destiné à CrazyGames : voir [`SUBMISSION.md`](SUBMISSION.md).

## Lancer

```bash
npm install
npm run dev          # développement
npm run check        # types + tests
npm run build        # dist/
tools/release.sh     # build + release/glyphstorm.zip
```

## Commandes

| | Ordinateur | Mobile |
|---|---|---|
| Bouger | ZQSD, WASD ou flèches | glisser à gauche |
| Dessiner un sort | clic gauche maintenu | tracer à droite |
| Ruée | Espace ou clic droit | toucher |
| Pause | P | bouton |

## Architecture

- `src/core/` : simulation pure et testée, sans affichage (glyphes, reconnaissance, monde, vagues, boss, robots joueurs, profil).
- `src/data/` : sorts, fusions, monstres, mondes, grimoire.
- `src/render/` : rendu Three.js. Modèles, sols, effets et lumières sont créés par le code.
- `src/audio/` : musique et bruitages synthétisés en WebAudio.
- `src/ui/` : interface, tutoriel, textes EN/FR.
- `src/platform/sdk.ts` : passerelle CrazyGames, avec repli sur `localStorage`.
- `src/app.ts` : assemble le tout.

## Outils (`tools/`, serveur de dev lancé sur le port 5199)

| Commande | Rôle |
|---|---|
| `node tools/e2e.mjs mouse\|touch\|save\|run-win\|run-lose` | tests de bout en bout dans un vrai navigateur |
| `node tools/sdk-test.mjs` | intégration CrazyGames avec un SDK factice (sur `vite preview --port 5198`) |
| `node tools/perf.mjs` | coût processeur d'une image en pleine mêlée |
| `node tools/ui.mjs`, `tools/play.mjs` | captures des menus et du jeu |
| `node tools/cover.mjs release`, `tools/video.sh <dossier>` | couvertures et vidéos |

En développement : `?auto=novice|average|expert&stage=meadow|ember|library&time=417&seed=2&speed=4&debug` (sans `debug`, ces paramètres sont ignorés).
