# Glyphstorm : avancement

Survivors où l'on lance ses sorts en les dessinant (Three.js + TypeScript + Vite). Cible : CrazyGames, Basic Launch.

- [x] Reconnaissance des glyphes, simulation, boss, équilibrage par robots
- [x] Profil, grimoire, défi du jour, quêtes, SDK CrazyGames
- [x] Audio synthétisé, textes EN/FR
- [x] Application, entrées souris/clavier/tactile, HUD, menus, tutoriel
- [x] Revue visuelle (3 mondes, 3 boss, effets, 6 tailles d'écran), shaders précompilés
- [x] Tests de bout en bout : victoire dans les 3 mondes, défaite, souris, tactile, sauvegarde, langues, SDK factice
- [x] Build (0,36 Mo compressé), couvertures (3), vidéos (2), textes de soumission (`SUBMISSION.md`)
- [x] README, pointeurs à la racine

## Limites connues

- Testé uniquement dans Chromium, sans carte graphique : la fluidité sur un vrai téléphone, Safari et Firefox restent à vérifier.
- Le son a été contrôlé par mesure (niveaux, spectre), jamais à l'oreille.
- L'équilibrage vient de robots joueurs, pas de vraies personnes.
- L'intégration CrazyGames a été testée avec un SDK factice ; l'outil de prévisualisation du portail reste l'épreuve finale.

## À faire par le propriétaire du jeu

- Jouer une partie complète sur ordinateur et sur téléphone, puis suivre `SUBMISSION.md` (compte CrazyGames, avec un parent).
