import { Nav } from "./nav";
import { DT, type Input, type World } from "./world";

/** Joueur automatique : sert aux tests d'équilibrage et à la bande-annonce. `skill` de 0 (débutant) à 1 (expert). */
export class Bot {
  readonly input: Input = { mx: 0, mz: 0, yaw: Math.PI / 2, pitch: 0, fire: false, aim: false, sprint: false, jump: false, crouch: false };
  private target = -1;
  private react = 0;
  private side = 1;
  private sideT = 0;
  private wobble = 0;
  private pathT = 0;
  private readonly nav: Nav;
  constructor(private readonly w: World, private readonly skill: number) { this.nav = new Nav(w.level); }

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
      const y = e.def.id === "drone" ? e.y : e.y + e.def.height * 0.7;
      const s = d + (w.level.clear(p.x, w.eyeY, p.z, e.x, y, e.z) ? 0 : 60) - (e.id === this.target ? 4 : 0);
      if (s < bs) { bs = s; best = e; }
    }
    if ((this.sideT -= DT) <= 0) { this.sideT = 0.8 + w.rng.next() * 1.4; this.side = w.rng.next() < 0.5 ? -1 : 1; }
    i.fire = false;
    i.aim = false;
    if (!best) { i.mx = this.side * 0.4; i.mz = 0; i.sprint = false; return; }
    if (best.id !== this.target) { this.target = best.id; this.react = 0.42 - 0.27 * skill; }
    const d = Math.hypot(best.x - p.x, best.z - p.z);
    const see = bs < 60;
    const ty = best.def.id === "drone" ? best.y : best.y + (skill > 0.6 ? best.def.headY : best.def.height * 0.62);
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
      const out = { x: 0, z: 0 };
      if ((this.pathT -= DT) <= 0) { this.pathT = 0.4; this.nav.flood(best.x, best.z); }
      this.nav.dir(p.x, p.z, out);
      if (!out.x && !out.z) { out.x = best.x - p.x; out.z = best.z - p.z; }
      const l = Math.hypot(out.x, out.z) || 1;
      const s = Math.sin(i.yaw);
      const c = Math.cos(i.yaw);
      const wx = out.x / l;
      const wz = out.z / l;
      i.mx = wx * c - wz * s + this.side * 0.1;
      i.mz = wx * s + wz * c;
      i.sprint = false;
    }
    if (d < 6 && w.grenadeCount > 0 && best.def.id === "heavy" && see && skill > 0.4) w.throwGrenade();
  }
}
