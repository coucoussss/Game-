import { Nav } from "./nav";
import { DT, type Input, type World } from "./world";

/** Joueur automatique : sert aux tests d'équilibrage et à la bande-annonce. `skill` de 0 (débutant) à 1 (expert). */
export class Bot {
  readonly input: Input = { mx: 0, mz: 0, yaw: Math.PI / 2, pitch: 0, fire: false, aim: false, sprint: false, jump: false, crouch: false, use: false, melee: false };
  private target = -1;
  private react = 0;
  private side = 1;
  private sideT = 0;
  private wobble = 0;
  private pathT = 0;
  private stuck = { x: 0, z: 0, t: 0, free: 0 };
  private readonly nav: Nav;
  constructor(private readonly w: World, private readonly skill: number) { this.nav = new Nav(w.level); }

  private walk(x: number, z: number): void {
    const { w, input: i } = this; const p = w.p; const out = { x: 0, z: 0 };
    if ((this.pathT -= DT) <= 0) { this.pathT = 0.4; this.nav.lock(w.level.doors); this.nav.flood(x, z); }
    this.nav.dir(p.x, p.z, out);
    if (!out.x && !out.z) { out.x = x - p.x; out.z = z - p.z; }
    const l = Math.hypot(out.x, out.z) || 1; const s = Math.sin(i.yaw); const c = Math.cos(i.yaw);
    i.mx = (out.x / l) * c - (out.z / l) * s + this.side * 0.1; i.mz = (out.x / l) * s + (out.z / l) * c; i.sprint = false;
    // Coincé contre un objet : un pas de côté.
    const q = this.stuck; if ((q.t += DT) > 0.6) { if (Math.hypot(p.x - q.x, p.z - q.z) < 0.35) q.free = 0.7; q.x = p.x; q.z = p.z; q.t = 0; }
    if ((q.free -= DT) > 0) { const m = i.mx; i.mx = i.mz * this.side + m * 0.3; i.mz = -m * this.side + i.mz * 0.2; }
  }
  /** Mission : sans ennemi en vue, on va remplir l'objectif. Vrai si la commande est donnée. */
  private errand(best: World["enemies"][number] | null, score: number): boolean {
    const { w, input: i } = this; const p = w.p; const m = w.mission!; const g = m.goal;
    if ((best && score < 45) || !g) return false;
    const hunted = w.enemies.some((e) => e.state !== "dead" && e.mind === "fight" && Math.hypot(e.x - p.x, e.z - p.z) < 16);
    if (hunted && g.k !== "exit") return false;
    if (w.gun.ammo < w.magOf(w.gun) * 0.5) w.reload();
    let to: { x: number; z: number; k: string } | null = null; let bd = Infinity;
    const low = w.guns[0]!.reserve >= 0 && w.guns[0]!.reserve < w.guns[0]!.def.mag * 1.5;
    if (low) for (const c of m.supplies) { const d = Math.hypot(c.x - p.x, c.z - p.z); if (c.t <= 0 && d < bd) { bd = d; to = { x: c.x, z: c.z, k: "ammo" }; } }
    if (!to) for (const t of m.targets) { const d = Math.hypot(t.x - p.x, t.z - p.z); if ((!t.done || g.k === "hold") && t.kind !== "enemy" && t.kind !== "boss" && d < bd) { bd = d; to = { x: t.x, z: t.z, k: t.kind }; } }
    if (!to) return false;
    const act = to.k === "use" || to.k === "hostage" || to.k === "ammo";
    if (g.k === "hold" && to.k === "hold" && bd < 4) { if (best) return false; i.mx = this.side * 0.4; i.mz = 0; return true; }
    const face = act && bd < 2.4 ? Math.atan2(-(to.x - p.x), -(to.z - p.z)) : Math.atan2(-p.vx, -p.vz);
    const dy = Math.atan2(Math.sin(face - i.yaw), Math.cos(face - i.yaw)); if (Math.hypot(p.vx, p.vz) > 1 || act) i.yaw += dy * Math.min(1, DT * 8); i.pitch *= 0.9;
    if (act && bd < 2 && m.prompt) { i.mx = i.mz = 0; i.use = true; return true; }
    this.walk(to.x, to.z);
    if (to.k === "exit" && bd < 1.5) i.mx = i.mz = 0;
    return true;
  }

  update(): void {
    const { w, input: i, skill } = this;
    const p = w.p;
    if (w.phase === "perks") { w.choose(Math.min(w.offers.length - 1, 0)); return; }
    this.wobble += DT;
    let best = null as World["enemies"][number] | null;
    let bs = Infinity;
    for (const e of w.enemies) {
      if (e.state === "dead") continue;
      const d = Math.hypot(e.x - p.x, e.z - p.z);
      const y = e.def.id === "drone" ? e.y : e.def.id === "boss" ? 1.9 : e.y + e.def.height * 0.7;
      const s = d + (w.level.clear(p.x, w.eyeY, p.z, e.x, y, e.z) ? 0 : 60) - (e.id === this.target ? 4 : 0);
      if (s < bs) { bs = s; best = e; }
    }
    if ((this.sideT -= DT) <= 0) { this.sideT = 0.8 + w.rng.next() * 1.4; this.side = w.rng.next() < 0.5 ? -1 : 1; }
    i.fire = false;
    i.aim = false;
    i.use = false;
    if (w.mission && this.errand(best, bs)) return;
    if (!best) { i.mx = this.side * 0.4; i.mz = 0; i.sprint = false; return; }
    if (best.id !== this.target) { this.target = best.id; this.react = 0.42 - 0.27 * skill; }
    const d = Math.hypot(best.x - p.x, best.z - p.z);
    const see = bs < 60;
    const ty = best.def.id === "drone" ? best.y : best.def.id === "boss" ? 1.9 : best.y + (skill > 0.6 ? best.def.headY : best.def.height * 0.62);
    const err = (1 - skill) * 0.05 + 0.006;
    const yaw = Math.atan2(-(best.x + best.vx * 0.05 - p.x), -(best.z + best.vz * 0.05 - p.z)) + Math.sin(this.wobble * 3.1) * err - p.ky * 0.7;
    const pitch = Math.atan2(ty - w.eyeY, d) + Math.sin(this.wobble * 4.3 + 1) * err * 0.6 - p.kp * 0.7;
    const dy = Math.atan2(Math.sin(yaw - i.yaw), Math.cos(yaw - i.yaw));
    const k = Math.min(1, DT * (7 + 9 * skill));
    i.yaw += dy * k;
    i.pitch += (pitch - i.pitch) * k;
    if (see) {
      this.react -= DT;
      i.aim = d > 7;
      if (this.react <= 0 && Math.abs(dy) < 0.09 + 0.5 / d) i.fire = w.gun.def.auto ? true : Math.floor(this.wobble * w.gun.def.rate * 1.6) % 2 === 0;
      i.mx = this.side;
      i.mz = d < 7 ? 1 : p.hp < p.max * 0.45 ? 0.9 : 0;
      i.sprint = false;
    } else {
      this.walk(best.x, best.z);
    }
    if (d < 6 && w.grenadeCount > 0 && best.def.id === "heavy" && see && skill > 0.4) w.throwGrenade();
  }
}
