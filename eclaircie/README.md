# Éclaircie

Repère les applications dont tu n'as pas besoin et les arrête. Un modèle qui tourne **sur ton ordinateur**
te conseille selon ce que tu vas faire.

## Lancer

Il faut [Python](https://www.python.org/downloads/) 3.9 ou plus récent.

- **Windows** : double-clique sur `lancer.bat`.
- **macOS, Linux** : `./lancer.sh`

La fenêtre s'ouvre toute seule. Pour quitter, ferme-la.

## Activer l'assistant

Clique sur « Activer l'assistant ». Éclaircie télécharge une seule fois Ollama et le modèle `llama3.2:3b`,
environ 2 Go en tout (3,8 Go sous Linux). Il n'y a rien à installer à la main. Si Ollama est déjà ouvert
sur ta machine, il est réutilisé.

Sans assistant, les conseils viennent d'une liste d'applis connues (`eclaircie/connaissances.json`).

## Ce qui est garanti

- Rien ne s'arrête sans que tu l'aies coché puis confirmé. Le modèle conseille, il ne peut rien arrêter.
- Les programmes du système et des autres comptes sont protégés et n'apparaissent pas.
- Sous Windows, l'arrêt équivaut à cliquer sur la croix. Forcer demande une seconde confirmation.
  Sous macOS et Linux, l'appli reçoit une demande d'arrêt : enregistre ton travail avant.
- L'étoile d'une appli empêche de l'arrêter.
- La liste de tes applis ne quitte pas ton ordinateur. Internet ne sert qu'à l'installation.

Ne lance pas Éclaircie en administrateur : il verrait aussi des programmes du système.

## Désinstaller

Supprime ce dossier et le dossier `.eclaircie` de ton dossier personnel (réglages, moteur, modèle).

## Développement

`python -m unittest` lance les tests. `python -m eclaircie --sans-fenetre` affiche seulement l'adresse.
