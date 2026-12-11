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
