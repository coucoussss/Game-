/** Robots au calme ou en recherche : ils patrouillent, voient, entendent, puis donnent l'alerte. */
import { DT, type Enemy, type World } from "./world";

const VIEW = 27;
/** Vue : cône de 130°, plus lente de loin, accroupi ou immobile dans le noir. */
export function look(w: World, e: Enemy, sees: boolean, dist: number): void {
  const p = w.p; const range = VIEW * (1 - 0.35 * p.crouch) * w.light;
  let gain = -0.35;
  if (sees && dist < range) {
    const f = (Math.sin(e.yaw) * (p.x - e.x) + Math.cos(e.yaw) * (p.z - e.z)) / (dist || 1);
    if (f > 0.42 || dist < 2) gain = (dist < 7 ? 3 : 0.55 + 1.5 * (1 - dist / range)) * (p.sprint ? 1.5 : 1) * (e.mind === "search" ? 1.7 : 1) * w.wary;
  }
  const before = e.alert; e.alert = Math.max(0, Math.min(1, e.alert + gain * DT));
  if (before < 0.35 && e.alert >= 0.35 && gain > 0) w.events.push({ k: "suspect", id: e.id });
  if (e.alert >= 1) wake(w, e, true);
}
export function wake(w: World, e: Enemy, shout: boolean): void {
  if (e.mind === "fight" || e.state === "dead") return;
  e.mind = "fight"; e.alert = 1; e.seen = true; e.lost = 0; e.path = null; e.cool = Math.max(e.cool, w.rng.range(0.45, 0.95)); e.gx = w.p.x; e.gz = w.p.z;
  if (!shout) return;
  w.events.push({ k: "spotted", id: e.id });
  for (const o of w.enemies) if (o !== e && o.state !== "dead" && o.mind !== "fight" && Math.hypot(o.x - e.x, o.z - e.z) < 12) { o.alert = Math.max(o.alert, 0.55); seek(w, o, w.p.x, w.p.z); }
}
/** Va voir quelque chose de suspect. */
export function seek(w: World, e: Enemy, x: number, z: number): void {
  if (e.mind === "fight" || e.state === "dead") return;
  e.mind = "search"; e.gx = x; e.gz = z; e.path = w.nav.path(e.x, e.z, x, z); e.step = 0; e.wait = 0;
}
/** Avance le long du chemin ; vrai une fois arrivé. */
export function follow(e: Enemy, out: { x: number; z: number }): boolean {
  const t = e.path?.[e.step];
  if (!t) return true;
  const dx = t.x - e.x; const dz = t.z - e.z; const d = Math.hypot(dx, dz);
  if (d < 0.45) { e.step++; return e.step >= e.path!.length; }
  out.x = dx / d; out.z = dz / d;
  return false;
}
/** Déplacement voulu hors combat. */
export function wander(w: World, e: Enemy, out: { x: number; z: number; speed: number; face: number | null }): void {
  out.x = out.z = 0; out.face = null;
  if (e.mind === "search") {
    out.speed = e.def.burst === 0 ? 0.75 : 1;
    if (follow(e, out)) { e.wait += DT; out.face = e.home.yaw + Math.sin(e.wait * 1.5) * 1.5 + e.id; if (e.wait > 5) { e.mind = "calm"; e.path = null; e.wait = 0; e.alert = Math.min(e.alert, 0.3); } }
    return;
  }
  out.speed = 0.42;
  if (e.alert > 0.35) { out.face = Math.atan2(w.p.x - e.x, w.p.z - e.z); return; }
  if (!e.path) {
    if ((e.wait += DT) < (e.route ? 2.2 : 4) + (e.id % 3)) { out.face = e.home.yaw + Math.sin(w.time * 0.35 + e.id * 2.1) * 0.9; return; }
    e.wait = 0;
    let g = e.home as { x: number; z: number };
    if (e.route) { e.leg = (e.leg + 1) % e.route.length; const r = e.route[e.leg]!; g = { x: r.x + ((e.id % 3) - 1) * 1.2, z: r.z + ((e.id % 2) - 0.5) * 1.6 }; }
    else if (Math.hypot(e.x - g.x, e.z - g.z) < 1) g = { x: g.x + w.rng.range(-3, 3), z: g.z + w.rng.range(-3, 3) };
    e.path = w.nav.path(e.x, e.z, g.x, g.z); e.step = 0;
  }
  if (follow(e, out)) e.path = null;
}
/** Abri proche : une case d'où le joueur ne voit pas un robot accroupi. */
export function cover(w: World, e: Enemy): { x: number; z: number } | null {
  let best: { x: number; z: number } | null = null; let bs = 7.5;
  for (let i = 0; i < 14; i++) {
    const a = w.rng.next() * 6.283; const r = 1.5 + w.rng.next() * 5;
    const c = w.nav.cell(e.x + Math.cos(a) * r, e.z + Math.sin(a) * r);
    if (!w.nav.open[c]) continue;
    const q = w.nav.center(c); const d = Math.hypot(q.x - w.p.x, q.z - w.p.z);
    if (d < 5 || w.level.clear(q.x, 1.05, q.z, w.p.x, w.eyeY, w.p.z) || w.enemies.some((o) => o !== e && o.state !== "dead" && Math.hypot(o.gx - q.x, o.gz - q.z) < 1.2)) continue;
    // On préfère un abri dont on peut ressortir pour tirer debout.
    const s = r + (w.level.clear(q.x, 1.6, q.z, w.p.x, w.eyeY, w.p.z) ? -2 : 0);
    if (s < bs) { bs = s; best = q; }
  }
  return best;
}
