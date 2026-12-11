// Relais multijoueur des Backrooms : le serveur ne simule rien, il relaie les positions.
// Le monde est généré par graine chez chaque joueur ; seules les positions circulent.
import { DurableObject } from "cloudflare:workers";

const MAX_PAR_ZONE = 64;       // joueurs par salle
const PAS_MIN_MS = 100;        // un joueur n'est relayé qu'à 10 Hz au plus

export default {
  async fetch(req, env) {
    const url = new URL(req.url);
    if (url.pathname === "/ws") {
      if (req.headers.get("Upgrade") !== "websocket") return new Response("WebSocket attendu", { status: 426 });
      const zone = (url.searchParams.get("zone") || "0:0:0").slice(0, 40);
      return env.ZONE.get(env.ZONE.idFromName(zone)).fetch(req);
    }
    if (url.pathname === "/stats") {
      const zone = (url.searchParams.get("zone") || "0:0:0").slice(0, 40);
      return env.ZONE.get(env.ZONE.idFromName(zone)).fetch(req);
    }
    return new Response("Backrooms multi : ok", { status: 200 });
  },
};

export class ZoneRoom extends DurableObject {
  // compteurs en mémoire (remis à zéro si la salle s'endort)
  stats = { entrants: 0, sortants: 0, connexions: 0 };
  dernier = new Map(); // ws -> date du dernier relais

  async fetch(req) {
    const url = new URL(req.url);
    if (url.pathname === "/stats") {
      return Response.json({ ...this.stats, presents: this.ctx.getWebSockets().length });
    }
    if (this.ctx.getWebSockets().length >= MAX_PAR_ZONE) return new Response("Zone pleine", { status: 503 });
    const [client, serveur] = Object.values(new WebSocketPair());
    const id = crypto.randomUUID().slice(0, 8);
    // l'attachement survit à l'hibernation
    serveur.serializeAttachment({ id });
    this.ctx.acceptWebSocket(serveur);
    this.stats.connexions++;
    serveur.send(JSON.stringify({ t: "hello", id, presents: this.ctx.getWebSockets().length - 1 }));
    this.diffuser(serveur, { t: "join", id });
    return new Response(null, { status: 101, webSocket: client });
  }

  webSocketMessage(ws, message) {
    this.stats.entrants++;
    if (typeof message !== "string" || message.length > 200) return;
    const now = Date.now();
    if (now - (this.dernier.get(ws) || 0) < PAS_MIN_MS) return;   // trop fréquent : ignoré
    this.dernier.set(ws, now);
    let m;
    try { m = JSON.parse(message); } catch { return; }
    if (m.t !== "p") return;
    const att = ws.deserializeAttachment();
    // seules les valeurs numériques sont relayées
    const n = (v) => (Number.isFinite(v) ? Math.round(v * 100) / 100 : 0);
    this.diffuser(ws, { t: "p", id: att.id, x: n(m.x), y: n(m.y), z: n(m.z), r: n(m.r) });
  }

  webSocketClose(ws) {
    this.dernier.delete(ws);
    const att = ws.deserializeAttachment();
    if (att) this.diffuser(ws, { t: "leave", id: att.id });
    try { ws.close(); } catch {}
  }

  webSocketError(ws) { this.webSocketClose(ws); }

  diffuser(source, obj) {
    const s = JSON.stringify(obj);
    for (const ws of this.ctx.getWebSockets()) {
      if (ws === source) continue;
      try { ws.send(s); this.stats.sortants++; } catch {}
    }
  }
}
