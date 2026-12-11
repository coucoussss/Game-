# Objectif : Univers Backrooms, niveau par niveau, jusqu'à 9/10 minimum

## But

Chaque niveau joué doit être pris pour une vraie photo ou vidéo de found footage des Backrooms,
fidèle au wiki. On ne s'arrête pas tant qu'un niveau n'atteint pas 9/10 sur **chaque** critère.

## Boucle obligatoire, à chaque amélioration

1. **Mesurer avant.**
   - Plan : `core/PlanMap.gd`, 5×5 chunks.
   - Captures réelles : `--shot`, 3 points de vue par niveau (couloir, grande salle, détail).
   - Noter chaque critère et écrire le défaut le plus visible.
2. **Corriger un seul défaut à la fois**, le plus visible d'abord.
3. **Vérifier.**
   - `core/Tests.gd` : 100 % OK, aucun `SCRIPT ERROR`.
   - Nouvelles captures, prises sous les mêmes angles.
4. **Se renoter sévèrement**, comme un fan du wiki qui cherche la faille.
   - Une note ne monte que si la capture le prouve.
   - Dans le doute, on garde la note la plus basse.
5. **Commit** (petit, en français, à l'impératif) et push. Le tableau des notes ci-dessous est mis à jour.
6. **Recommencer** avec le défaut suivant.

## Grille de notation sur 10, par niveau

| Critère | 10/10 veut dire… | Moins de 6 si… |
|---|---|---|
| **Plan** | Répartition fidèle au wiki, jamais de motif répété visible sur 200 m, rythme salle/couloir crédible | Peigne régulier, grille évidente, zones vides sans raison |
| **Échelle** | Hauteurs de plafond, largeurs de porte et taille du papier peint justes au mètre | Murs trop épais, portes géantes, texture étirée ou répétée à l'œil |
| **Matières** | Textures PBR, usure, taches d'humidité, saleté, variation d'une salle à l'autre | Matière uniforme et propre, tuilage visible |
| **Lumière** | Néons qui grésillent, zones mortes, ombres douces, bonne couleur de lumière | Éclairage plat, tout aussi lumineux, sans ombre |
| **Son** | Bourdonnement 60 Hz, pas sur la moquette, réverbération qui suit le volume | Silence, ou boucle audible |
| **Détails** | Prises, grilles, dalles abîmées, objets cohérents avec le niveau | Murs nus partout |
| **Vie** | Entités du wiki, comportement crédible, rencontres rares mais marquantes | Aucune présence, ou des entités en carton |
| **Technique** | Au moins 60 images/s visées, aucune erreur, aucune poche fermée, aucun mur traversable | Chute d'images, trous, erreurs en console |

La **note du niveau** est le **plus bas** de ses critères, pas la moyenne.

## Ordre de passage

L0 → L1 → L2 → L4 → L5 → L37 (Poolrooms) → L3 → L6 → L8 → L9 → L11 → L21 → L33 → L34 → L188 → L922, puis
le reste des 49 niveaux canon.

## Limites à ne jamais franchir

- Ne jamais toucher la vraie sauvegarde de Léo. Assets CC0 ou crédités uniquement. Pas de téléchargement YouTube.
- Ne pas affaiblir ni contourner l'UAC. UTF-8 sans BOM. Garder `max_clustered_elements=4096`.
- Après un lot d'améliorations notable, livrer une version Windows : `build_windows.sh`, puis le Drive.

## Tableau des notes (à tenir à jour)

| Niveau | Plan | Échelle | Matières | Lumière | Son | Détails | Vie | Technique | **Note** |
|---|---|---|---|---|---|---|---|---|---|
| L0 | 7 | ? | ? | ? | ? | ? | ? | 8 | — |
| L1 | 7 | ? | ? | ? | ? | ? | ? | 8 | — |
| L2 | 6.5 | ? | ? | ? | ? | ? | ? | 8 | — |
| L4 | 6.5 | ? | ? | ? | ? | ? | ? | 8 | — |
| L5 | 7.5 | ? | ? | ? | ? | ? | ? | 8 | — |
| L37 | 7.5 | 7.5 | 8 | 8 | 7.5 | 7.5 | 7.5 | 7.5 | **7.5** |

« ? » veut dire pas encore mesuré sur capture. Ça ne compte pas comme une note.
