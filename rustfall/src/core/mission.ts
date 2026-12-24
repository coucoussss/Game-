/** Déroulé d'une mission : objectifs, otages, caches, portes et actions du joueur. */
import type { MissionDef, Objective } from "../data/missions";
import type { Door } from "./collide";
import { DT, type Input, type World } from "./world";

export interface Hostage { id: number; x: number; y: number; z: number; vx: number; vz: number; yaw: number; state: "bound" | "rise" | "follow" | "safe"; t: number; fear: number; hit: number }
export interface Spot { x: number; z: number; yaw: number }
export interface Target { kind: "hostage" | "use" | "exit" | "hold" | "boss" | "enemy"; x: number; y: number; z: number; done: boolean }
export interface Cache { x: number; z: number; yaw: number; taken: boolean }
export interface Fuse { x: number; z: number; t: number }
export type Prompt = { kind: "hostage" | "use" | "cache" | "ammo"; need: number; have: number } | null;

export class Mission {
  index = 0;
  readonly hostages: Hostage[] = [];
  readonly caches: Cache[];
  readonly fuses: Fuse[] = [];
  /** Cibles de l'objectif en cours. */
  targets: Target[] = [];
  hold = 0;
  limit = 0;
  prompt: Prompt = null;
  private useT = 0;
  private useOn = -1;
  private pool = 0;
  private spawnT = 0;
  private quiet = 0;
  private between = 0;
  readonly supplies: { x: number; z: number; yaw: number; t: number }[];

  constructor(private readonly w: World, readonly def: MissionDef) {
    this.caches = def.caches.map((n) => ({ ...w.spot(`${n}_cache`), taken: false }));
    this.supplies = Object.keys(w.data.spots).filter((n) => n.startsWith("ammo")).map((n) => ({ ...w.spot(n), t: 0 }));
    for (const g of def.guards) {
      const c = w.spot(g.at);
      const route = g.route?.map((n) => w.spot(n));
      g.team.forEach((id, i) => {
        const a = (i / g.team.length) * 6.28 + c.x; const r = g.team.length > 1 ? 1.6 + 0.5 * i : 0;
        const q = w.nav.center(w.nav.nearest(c.x + Math.cos(a) * r, c.z + Math.sin(a) * r));
        w.post(id, q.x, q.z, route ?? null, i);
      });
    }
    // Les otages sont là dès le début : on peut les apercevoir avant d'avoir à les libérer.
    let id = 1;
    for (const o of def.goals) if (o.k === "rescue") for (const n of o.at) { const s = w.spot(`${n}_hostage`); this.hostages.push({ id: id++, ...s, y: 0, vx: 0, vz: 0, state: "bound", t: 0, fear: 0, hit: 0 }); }
    this.begin();
  }

  get goal(): Objective | null { return this.def.goals[this.index] ?? null; }
  get found(): number { return this.caches.filter((c) => c.taken).length; }
  /** Avancement affiché : fait, total. */
  get progress(): [number, number] {
    const g = this.goal;
    if (!g) return [0, 0];
    if (g.k === "clear") return [this.w.waveKilled, this.w.waveTotal];
    if (g.k === "hold") return [Math.floor(this.hold), g.time];
    return [this.targets.filter((t) => t.done).length, this.targets.length];
  }

  private begin(): void {
    const { w } = this; const g = this.goal;
    this.targets = []; this.hold = 0; this.limit = 0; this.useT = 0; this.useOn = -1; this.quiet = 0;
    if (!g) return;
    const at = (n: string, kind: Target["kind"]): Target => { const s = w.spot(kind === "use" ? `${n}_use` : n); return { kind, x: s.x, y: 1.2, z: s.z, done: false }; };
    if (g.k === "rescue") { const first = this.def.goals.slice(0, this.index).reduce((n, o) => n + (o.k === "rescue" ? o.at.length : 0), 0); this.targets = g.at.map((_, i) => { const h = this.hostages[first + i]!; return { kind: "hostage", x: h.x, y: 1.1, z: h.z, done: false }; }); }
    else if (g.k === "use") this.targets = g.at.map((n) => at(n, "use"));
    else if (g.k === "hold") { this.targets = [at(g.at, "hold")]; this.spawnT = 1; }
    else if (g.k === "exit") { this.targets = [at(g.at, "exit")]; this.limit = g.limit ?? 0; }
    else if (g.k === "boss") { const s = w.spot(g.at); const b = w.spawn("boss", s.x, s.z); w.boss = b; this.targets = [{ kind: "boss", x: s.x, y: 3, z: s.z, done: false }]; w.events.push({ k: "boss" }); }
    if (g.send?.length) { w.toSpawn.push(...g.send); w.waveTotal += g.send.length; if (this.index) w.events.push({ k: "alarm" }); }
    w.events.push({ k: "goal", n: this.index });
  }

  private finish(): void {
    const { w } = this; const g = this.goal!;
    for (const id of g.opens ?? []) { for (const d of w.level.doors) if (d.id.startsWith(id)) { d.locked = false; w.events.push({ k: "unlock", x: d.box.x, z: d.box.z }); } }
    if (g.opens) w.nav.lock(w.level.doors);
    w.score += 400; w.scrap += 25 + 5 * this.index;
    w.events.push({ k: "goalDone", n: this.index });
    if (g.k === "boss") w.boss = null;
    this.index++;
    this.between = 1.1;
    for (const t of this.targets) t.done = true;
    if (!this.goal) { w.win(); return; }
    if (g.perk) w.offer();
  }

  step(i: Input): void {
    const { w } = this; const p = w.p; const g = this.goal;
    if (!g) return;
    this.interact(i);
    for (const h of this.hostages) this.hostage(h);
    let n = 0;
    for (const f of this.fuses) { f.t -= DT; if (f.t <= 0) w.explode(f.x, 0.8, f.z, 6.5, 420, true); else this.fuses[n++] = f; }
    this.fuses.length = n;
    if (this.between > 0) { this.between -= DT; if (this.between <= 0) this.begin(); return; }
    if (g.k === "clear") {
      const live = w.enemies.filter((e) => e.state !== "dead");
      if (!live.length && !w.toSpawn.length) { this.finish(); return; }
      // Les derniers robots sont signalés, puis viennent d'eux-mêmes : on ne cherche jamais indéfiniment.
      this.quiet = live.some((e) => e.mind === "fight" && e.lost < 4) ? 0 : this.quiet + DT;
      const show = live.length <= 3 || this.quiet > 25;
      this.targets = show ? live.sort((a, b) => Math.hypot(a.x - p.x, a.z - p.z) - Math.hypot(b.x - p.x, b.z - p.z)).slice(0, 3).map((e) => ({ kind: "enemy", x: e.x, y: e.y + e.def.height * 0.6, z: e.z, done: false })) : [];
      if (this.quiet > 45 && live.length <= 4) for (const e of live) { e.mind = "fight"; e.hunter = true; }
    } else if (g.k === "hold") {
      const t = this.targets[0]!; const d = Math.hypot(p.x - t.x, p.z - t.z);
      const inside = d < g.r;
      if (inside) this.hold += DT;
      t.done = inside;
      if ((this.spawnT -= DT) <= 0 && w.alive + w.toSpawn.length < 5 + w.config.tier * 0.35) { w.toSpawn.push(g.pool[this.pool++ % g.pool.length]!); w.waveTotal++; this.spawnT = Math.max(1.5, 3.6 - w.config.tier * 0.12); }
      if (this.hold >= g.time) { w.toSpawn.length = 0; this.finish(); }
    } else if (g.k === "boss") {
      const b = w.boss; const t = this.targets[0]!;
      if (!b || b.state === "dead") { this.finish(); return; }
      t.x = b.x; t.z = b.z; t.y = b.def.height;
    } else if (g.k === "exit") {
      const t = this.targets[0]!;
      if (this.limit > 0 && (this.limit -= DT) <= 0) { w.fail("time"); return; }
      const here = Math.hypot(p.x - t.x, p.z - t.z) < 2.6;
      for (const h of this.hostages) if (h.state === "follow" && Math.hypot(h.x - t.x, h.z - t.z) < (here ? 7 : 4.5)) { h.state = "safe"; h.t = 0; }
      if (here && this.hostages.every((h) => h.state === "safe")) this.finish();
    }
  }

  /** Action en cours : la cible la plus proche, devant soi, tant que la touche est tenue. */
  private interact(i: Input): void {
    const { w } = this; const p = w.p; const g = this.goal; const fx = -Math.sin(p.yaw); const fz = -Math.cos(p.yaw);
    let best = -1; let bd = 2.3; let prompt: Prompt = null; let act: (() => void) | null = null;
    const see = (x: number, z: number, id: number, make: () => void, kind: NonNullable<Prompt>["kind"], need: number): void => {
      const dx = x - p.x; const dz = z - p.z; const d = Math.hypot(dx, dz);
      if (d >= bd || (d > 0.7 && (dx * fx + dz * fz) / d < 0.25)) return;
      bd = d; best = id; act = make; prompt = { kind, need, have: 0 };
    };
    this.caches.forEach((c, k) => { if (!c.taken) see(c.x, c.z, 100 + k, () => { c.taken = true; w.scrap += 45 + 6 * w.config.tier; w.score += 200; w.events.push({ k: "cache", n: this.found }); }, "cache", 0.7); });
    this.supplies.forEach((c, k) => { c.t -= DT; if (c.t <= 0 && w.wantsAmmo) see(c.x, c.z, 200 + k, () => { c.t = 45; w.refill(); w.events.push({ k: "pickup", kind: "ammo" }); }, "ammo", 0.5); });
    if (g && this.between <= 0 && (g.k === "rescue" || g.k === "use")) this.targets.forEach((t, k) => {
      if (t.done) return;
      see(t.x, t.z, k, () => {
        t.done = true;
        if (g.k === "rescue") { const h = this.hostages.find((q) => q.state === "bound" && Math.hypot(q.x - t.x, q.z - t.z) < 0.1); if (h) { h.state = "rise"; h.t = 0; } w.events.push({ k: "freed", n: this.targets.filter((q) => q.done).length }); }
        else { w.events.push({ k: "used", what: g.what, x: t.x, z: t.z }); if (g.what === "bomb") this.fuses.push({ x: t.x, z: t.z, t: 5 }); }
        w.noise(t.x, t.z, 14);
        if (this.targets.every((q) => q.done)) this.finish();
      }, g.k === "rescue" ? "hostage" : "use", g.k === "use" ? g.time : 1.6);
    });
    const now = prompt as Prompt;
    if (best < 0 || !now) { this.useOn = -1; this.useT = 0; this.prompt = null; return; }
    if (best !== this.useOn || !i.use || i.fire) this.useT = 0;
    this.useOn = best;
    if (i.use && !i.fire) { this.useT += DT; if (this.useT >= now.need) { this.useT = 0; this.useOn = -1; this.prompt = null; (act as unknown as () => void)(); return; } }
    now.have = this.useT; this.prompt = now;
  }

  private out = { x: 0, z: 0 };
  private hostage(h: Hostage): void {
    const { w } = this; const p = w.p; h.t += DT; h.hit = Math.max(0, h.hit - DT);
    const near = w.enemies.some((e) => e.state !== "dead" && e.mind === "fight" && Math.hypot(e.x - h.x, e.z - h.z) < 14);
    h.fear += ((near || h.hit > 0 ? 1 : 0) - h.fear) * Math.min(1, DT * 3);
    if (h.state === "rise" && h.t > 1.5) { h.state = "follow"; h.t = 0; }
    let mx = 0; let mz = 0; let speed = 0;
    if (h.state === "follow") {
      const dx = p.x - h.x; const dz = p.z - h.z; const d = Math.hypot(dx, dz); const gap = 2 + h.id * 0.75;
      if (d > gap) { speed = Math.min(5.7, 2 + (d - gap) * 1.6) * (h.fear > 0.5 && d < 7 ? 0.7 : 1); w.nav.dir(h.x, h.z, this.out); mx = this.out.x; mz = this.out.z; if (!mx && !mz) { mx = dx / d; mz = dz / d; } }
      // Trop loin derrière : l'otage rattrape son retard hors de vue, sans rester coincé.
      if (d > 30 && !w.level.clear(h.x, 1.5, h.z, p.x, w.eyeY, p.z) && w.nav.dist[w.nav.cell(h.x, h.z)]! > 60) { const q = w.nav.center(w.nav.nearest(p.x - Math.sin(-p.yaw) * 0 + Math.sin(p.yaw) * 6, p.z + Math.cos(p.yaw) * 6)); if (!w.level.clear(q.x, 1.5, q.z, p.x, w.eyeY, p.z)) { h.x = q.x; h.z = q.z; } }
      if (d < 0.75) { mx = -dx / (d || 1); mz = -dz / (d || 1); speed = 2; }
    }
    for (const o of this.hostages) if (o !== h && o.state !== "bound") { const dx = h.x - o.x; const dz = h.z - o.z; const d = Math.hypot(dx, dz); if (d < 0.9 && d > 1e-3) { mx += dx / d * 0.6; mz += dz / d * 0.6; speed = Math.max(speed, 1.2); } }
    const a = Math.min(1, DT * 7);
    h.vx += (mx * speed - h.vx) * a; h.vz += (mz * speed - h.vz) * a;
    if (h.state === "bound") return;
    h.x += h.vx * DT; h.z += h.vz * DT; w.level.push(h, 0, 0.3, 1.7, 0.28);
    const v = Math.hypot(h.vx, h.vz); const want = v > 0.5 ? Math.atan2(h.vx, h.vz) : Math.atan2(p.x - h.x, p.z - h.z);
    const da = want - h.yaw; h.yaw += Math.atan2(Math.sin(da), Math.cos(da)) * Math.min(1, DT * 8);
  }
}
/** Portes coulissantes : elles s'ouvrent devant quiconque s'approche, sauf verrouillage. */
export function stepDoors(w: World): void {
  for (const d of w.level.doors) {
    const near = (x: number, z: number, r: number): boolean => Math.hypot(x - d.box.x, z - d.box.z) < r;
    const open = !d.locked && (near(w.p.x, w.p.z, 2.7) || w.enemies.some((e) => e.state !== "dead" && near(e.x, e.z, 1.9)) || !!w.mission?.hostages.some((h) => h.state === "follow" && near(h.x, h.z, 2)));
    move(w, d, open);
  }
}
function move(w: World, d: Door, open: boolean): void {
  const was = d.want; d.want = open;
  if (was !== open && (open || d.open > 0.9)) w.events.push({ k: "door", x: d.box.x, z: d.box.z, open });
  d.open = Math.max(0, Math.min(1, d.open + (open ? 1 : -1) * DT * 2.6));
  d.box.on = d.open < 0.7;
}
