// Banc de charge : N joueurs virtuels dans une même zone, position à F Hz pendant D secondes.
// usage : node loadtest.mjs [joueurs=10] [hz=4] [secondes=20] [url=ws://127.0.0.1:8787]
import WebSocket from "ws";
const N = +process.argv[2] || 10, HZ = +process.argv[3] || 4, D = +process.argv[4] || 20;
const BASE = process.argv[5] || "ws://127.0.0.1:8787";
const zone = "banc:" + Date.now();
let recus = 0, envoyes = 0, ouverts = 0, refuses = 0;
const clients = [];
for (let i = 0; i < N; i++) {
  const ws = new WebSocket(`${BASE}/ws?zone=${zone}`);
  ws.on("open", () => {
    ouverts++;
    let k = 0;
    ws._t = setInterval(() => {
      ws.send(JSON.stringify({ t: "p", x: Math.sin(k / 9 + i) * 10, y: 1.7, z: Math.cos(k / 9 + i) * 10, r: k / 20 }));
      envoyes++; k++;
    }, 1000 / HZ);
  });
  ws.on("message", () => { recus++; });
  ws.on("unexpected-response", () => { refuses++; });
  ws.on("error", () => {});
  clients.push(ws);
}
await new Promise((r) => setTimeout(r, D * 1000));
clients.forEach((c) => { clearInterval(c._t); try { c.close(); } catch {} });
await new Promise((r) => setTimeout(r, 500));
const http = BASE.replace("ws", "http");
const st = await fetch(`${http}/stats?zone=${zone}`).then((r) => r.json()).catch(() => ({}));
const heures = (N * D) / 3600;
const facturees = (st.entrants || envoyes) / 20 + N;   // 20 messages entrants = 1 requête ; 1 requête par connexion
console.log(JSON.stringify({ joueurs: N, hz: HZ, secondes: D, ouverts, refuses, envoyes, recus, serveur: st }, null, 1));
console.log(`requêtes facturables : ${facturees.toFixed(0)} pour ${heures.toFixed(3)} h-joueur`);
console.log(`=> ${(facturees / heures).toFixed(0)} requêtes par heure-joueur ; budget gratuit 100000/jour = ${(100000 / (facturees / heures)).toFixed(0)} heures-joueur par jour`);
process.exit(0);
