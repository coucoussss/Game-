import { describe, expect, it } from "vitest";
import { existsSync, readFileSync } from "node:fs";
import { Level } from "./collide";
import { Nav } from "./nav";
import { Bot } from "./bot";
import { DT, World, type LevelData, type RunConfig } from "./world";

const path = "public/assets/depot.json";
const real: LevelData | null = existsSync(path) ? (JSON.parse(readFileSync(path, "utf8")) as LevelData) : null;
const flat: LevelData = { half: [20, 20], boxes: [[5, 1.3, 0, 1, 1.3, 3, 0], [-6, 1, 6, 2, 1, 0.5, 0.7]], barrels: [[0, 0, -8]], sun: [0, 1, 0], skyRotation: 0, lamps: [], spots: { start: [10, 12, 1] }, doors: [], roof: 0 };
const cfg = (o: Partial<RunConfig> = {}): RunConfig => ({ mode: "endless", mission: null, tier: 1, seed: 5, main: "ak", side: "pistol", levels: {}, bonusHp: 0, bonusGrenades: 0, bonusArmor: 0, ...o });
const shared = real ? (() => { const level = new Level(real.boxes, ...real.half); return { level, nav: new Nav(level) }; })() : undefined;

const play = (c: Partial<RunConfig>, skill: number, minutes = 9): World => {
  const w = new World(cfg(c), real ?? flat, shared);
  const b = new Bot(w, skill);
  for (let t = 0; t < minutes * 60 && w.phase !== "dead" && w.phase !== "won"; t += DT) { b.update(); w.step(b.input); w.events.length = 0; }
  return w;
};

describe("collisions", () => {
  const l = new Level(flat.boxes, 20, 20);
  it("un rayon s'arrête sur la première face", () => {
    const h = l.ray(0, 1, 0, 1, 0, 0, 50)!;
    expect(h.t).toBeCloseTo(4);
    expect(h.nx).toBeCloseTo(-1);
  });
  it("un rayon passe au-dessus et touche le sol", () => {
    expect(l.ray(0, 4, 0, 1, 0, 0, 50)).toBeNull();
    expect(l.ray(0, 2, 0, 0, -1, 0, 50)!.t).toBeCloseTo(2);
  });
  it("un corps est repoussé hors d'une boîte, même tournée", () => {
    for (const [x, z] of [[4.2, 0], [-6, 6], [-5.5, 6.2]]) {
      const p = { x: x!, z: z! };
      l.push(p, 0, 0.35, 1.7, 0.4);
      const q = { ...p };
      l.push(q, 0, 0.349, 1.7, 0.4);
      expect(Math.hypot(q.x - p.x, q.z - p.z)).toBeLessThan(1e-3);
    }
  });
});

describe("partie", () => {
  it("le champ de navigation relie presque toute la carte", () => {
    const w = new World(cfg(), real ?? flat, shared);
    w.nav.flood(w.p.x, w.p.z);
    let open = 0;
    let far = 0;
    for (let i = 0; i < w.nav.open.length; i++) if (w.nav.open[i]) { open++; if (!Number.isFinite(w.nav.dist[i]!)) far++; }
    expect(open).toBeGreaterThan(1500);
    expect(far).toBe(0);
  });
  it("est déterministe pour une même graine", () => {
    const a = play({}, 0.6, 1.5);
    const b = play({}, 0.6, 1.5);
    expect([a.score, a.kills, a.p.hp]).toEqual([b.score, b.kills, b.p.hp]);
  });
  it("tuer fait monter score, ferraille et série", () => {
    const w = new World(cfg(), flat);
    const e = w.spawn("trooper", 3, -6);
    w.damage(e, 999, true, 0, 0, 0, false, 0, 1, 1);
    expect(w.kills).toBe(1);
    expect(w.score).toBeGreaterThan(100);
    expect(w.scrap).toBeGreaterThan(0);
  });
  it("un baril explose et blesse les robots proches", () => {
    const w = new World(cfg(), flat);
    const e = w.spawn("trooper", 1.5, -8);
    w.explode(0, 0.5, -8, 5, 260, true);
    expect(e.state).toBe("dead");
    expect(w.barrels[0]!.dead).toBe(true);
  });
  it("à court de balles, on passe à l'arme de poing, même s'il n'y reste qu'une balle", () => {
    for (const left of [0, 1, 5]) {
      const w = new World(cfg(), flat); const [main, side] = w.guns;
      main!.ammo = 0; main!.reserve = 0; side!.ammo = left; w.reload();
      expect(w.gun).toBe(side);
    }
  });

  it("on ne ressuscite qu'une fois", () => {
    const w = new World(cfg(), flat);
    w.hurt(500, 1, 1); expect(w.phase).toBe("dead");
    w.revive(); expect(w.phase).toBe("play");
    w.hurt(500, 1, 1); w.revive(); expect(w.phase).toBe("dead");
  });
});

describe.skipIf(!real)("équilibrage en survie", () => {
  it("un joueur moyen passe la vague 5, un débutant atteint la vague 3", () => {
    const mid = [1, 2, 3].map((seed) => play({ seed }, 0.7, 7));
    const low = [1, 2, 3].map((seed) => play({ seed }, 0.15, 7));
    console.log("moyen", mid.map((w) => [w.phase, w.wave, w.score, Math.round(w.time), w.kills]), "débutant", low.map((w) => [w.phase, w.wave, w.score, Math.round(w.time), w.kills]));
    expect(mid.filter((w) => w.wave >= 5).length).toBeGreaterThanOrEqual(2);
    expect(low.filter((w) => w.wave >= 3).length).toBeGreaterThanOrEqual(2);
  });
});
