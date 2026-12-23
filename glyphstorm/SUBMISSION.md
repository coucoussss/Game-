# Soumettre Glyphstorm sur CrazyGames

Tout ce qu'il faut envoyer est dans `release/`. Le zip n'est pas versionné : `tools/release.sh` le recrée.

## Étapes

1. Ouvrir <https://developer.crazygames.com> et se connecter. **Mineur : le compte et les paiements doivent être gérés avec un parent.**
2. Créer un jeu, moteur **HTML5**, et envoyer `release/glyphstorm.zip` (`index.html` est à la racine du zip).
3. Cocher **Progress Save** : le jeu enregistre avec le module `data` du SDK. Sans cette case, la progression risque de ne pas suivre le joueur.
4. Envoyer les 3 couvertures et les 2 vidéos.
5. Coller les textes ci-dessous. Orientation : paysage et portrait. Mobile : oui.
6. Dans l'outil de prévisualisation, jouer une partie complète **sur un vrai ordinateur et un vrai téléphone**, puis soumettre en **Basic Launch**.

## Textes (anglais obligatoire)

**Title**: Glyphstorm

**Category**: Action · **Tags**: survivor, magic, drawing, roguelite, bullet hell, 3D, mouse, 1 player

**Description**

> Glyphstorm is a survivor game where you cast spells by drawing them. Trace a line to hurl a lance, a circle to raise a shield, a zigzag to call down lightning, a triangle to set the ground on fire. Time slows down while you draw, and the cleaner your glyph, the stronger the spell.
>
> Survive waves of ink monsters, choose an upgrade at every level, fuse your spells into devastating combos and face the boss waiting at the end of the storm. Then spend your ink in the grimoire to come back stronger.

**Features**

> - Draw 8 glyphs, each with its own spell
> - Fuse spells into powerful combinations
> - 3 worlds, each with its own bullet-hell boss
> - A permanent grimoire and a new daily challenge every day
> - Play with a mouse or on a touch screen, in English or French

**Controls**

> Desktop: WASD / ZQSD / arrow keys to move, hold the left mouse button to draw a glyph, Space or right click to dash, P to pause.
> Mobile: drag on the left side to move, draw on the right side to cast, tap to dash.

## Fichiers

| Fichier | Usage |
|---|---|
| `glyphstorm.zip` | le jeu |
| `cover-1920x1080.png`, `cover-800x1200.png`, `cover-800x800.png` | couvertures paysage, portrait et carrée |
| `video-landscape-1920x1080.mp4`, `video-portrait-1080x1620.mp4` | vidéos de présentation, sans son |

## À savoir

- Basic Launch : la plateforme n'affiche pas de publicité. Le jeu en demande une seule entre deux parties, et repart normalement si elle est refusée.
- L'objectif de CrazyGames se juge sur de vrais joueurs (durée de partie, retour le lendemain). Rien ici ne garantit l'acceptation en Full Launch.
