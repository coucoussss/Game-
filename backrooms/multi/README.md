# Relais multijoueur (prototype)

Worker Cloudflare + Durable Object par zone. Le serveur ne simule rien : le monde vient de la
graine, seules les positions circulent. Hibernation WebSocket, un joueur relayé à 10 Hz au plus.

```bash
npm install
npm run dev                         # serveur local sur :8787 (workerd)
node loadtest.mjs 40 4 20           # 40 joueurs, 4 Hz, 20 s
npm run deploy                      # nécessite le compte Cloudflare de Léo (non fait)
```

Protocole (JSON, à passer en binaire plus tard) : `/ws?zone=<niveau:cx:cz>` ;
client → `{t:"p",x,y,z,r}` ; serveur → `hello`, `join`, `p`, `leave`.

## Mesures locales (11 déc. 2026)

| Joueurs | Fréquence | Entrants | Sortants (gratuits) |
|---|---|---|---|
| 2 | 4 Hz | 62 | 64 |
| 40 | 4 Hz | 3 160 | 124 800 |

Aucune connexion refusée, aucune perte. Le coût facturable vient des messages **entrants**
(20 pour 1 requête). En régime établi, 4 Hz = 14 400 messages/h = **720 requêtes/h-joueur**, soit
**environ 139 heures-joueur par jour** dans les 100 000 requêtes gratuites. Un joueur immobile
n'envoie rien : le vrai budget dépend du temps passé à bouger.

Limites du prototype : compteurs en mémoire (remis à zéro à l'hibernation), pas de comptes,
pas d'authentification, une seule salle par zone (64 joueurs max). Mesuré en local, pas sur le
réseau Cloudflare : la latence réelle et les limites de durée restent à vérifier après déploiement.

## Client Godot et tests (11 déc. 2026)

- `game/core/NetProtocol.gd` : zones de 192 m, codage et validation des messages, règle d'envoi
  (un joueur immobile n'envoie rien). Testé dans la suite principale (`_t_net_protocol`).
- `game/world/NetClient.gd` : connexion, fantômes interpolés, changement de zone, reconnexion.
  Inactif par défaut ; `--net=ws://hôte:port` ou `BKR_NET` l'active (jamais en capture `--shot`).
- `game/core/NetTest.gd` : test d'intégration à deux joueurs, avec le relais local lancé :
  `godot --headless --path game --script core/NetTest.gd`. Vérifie connexion, identifiants,
  visibilité mutuelle, fantôme qui suit, ~4 Hz, silence d'un joueur immobile, départ à
  au changement de zone.
- Essai avec deux vrais processus du jeu (`BKR_NET=... --level=37`) : 2 connexions, 111 messages
  chacun en 40 s, 0 SCRIPT ERROR.

Limite connue : les joueurs ne se voient qu'au sein d'une même zone de 192 m ; deux joueurs de
part et d'autre d'une frontière ne se voient pas (à traiter avec des salles voisines).
