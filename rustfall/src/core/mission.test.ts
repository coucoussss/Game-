import { describe, expect, it } from "vitest";
import { existsSync, readFileSync } from "node:fs";
import { MISSIONS, tierOf, type MapId } from "../data/missions";
import { Bot } from "./bot";
import { Level } from "./collide";
import { Nav } from "./nav";
import { DT, World, type LevelData, type RunConfig } from "./world";

const maps = new Map<MapId, { data: LevelData; level: Level; nav: Nav }>();
const map = (id: MapId): { data: LevelData; level: Level; nav: Nav } => {
  let m = maps.get(id);
  if (!m) { const data = JSON.parse(readFileSync(`public/assets/${id}.json`, "utf8")) as LevelData; const level = new Level(data.boxes, data.half[0], data.half[1], data.doors); m = { data, level, nav: new Nav(level) }; maps.set(id, m); }
  return m;
};
export const mission = (n: number, o: Partial<RunConfig> = {}): World => {
  const def = MISSIONS[n]!; const m = map(def.map);
  return new World({ mode: "mission", mission: def, tier: tierOf(n, false), seed: 3, main: "ak", side: "pistol", levels: {}, bonusHp: 0, bonusGrenades: 0, bonusArmor: 0, ...o }, m.data, m);
};
const idle = { mx: 0, mz: 0, yaw: 0, pitch: 0, fire: false, aim: false, sprint: false, jump: false, crouch: false, use: false, melee: false };

describe.skipIf(!existsSync("public/assets/bunker.json"))("cartes et missions", () => {
  it.each(MISSIONS.map((m, n) => [m.id, n] as const))("%s : tous les repères existent et sont accessibles", (_, n) => {
    const def = MISSIONS[n]!; const { data, nav } = map(def.map); const w = mission(n);
    const names = [def.start, ...def.guards.flatMap((g) => [g.at, ...(g.route ?? [])]), ...def.caches.map((c) => `${c}_cache`), ...def.goals.flatMap((g) => ("at" in g ? (Array.isArray(g.at) ? g.at.map((a) => (g.k === "use" ? `${a}_use` : g.k === "rescue" ? `${a}_hostage` : a)) : [g.at as string]) : []))];
    nav.lock([]); nav.flood(w.p.x, w.p.z);
    const bad: string[] = [];
    for (const s of names) {
      const base = s.replace(/_(use|cache|hostage)$/, "");
      if (!data.spots[base]) { bad.push(`${s} absent`); continue; }
      const q = w.spot(s); const c = nav.nearest(q.x, q.z); const k = nav.center(c); const d = Math.hypot(k.x - q.x, k.z - q.z);
      if (d > (s === base ? 0.8 : 1.6)) bad.push(`${s} à ${d.toFixed(1)} m du sol libre`);
      if (!Number.isFinite(nav.dist[c]!)) bad.push(`${s} isolé`);
    }
    for (const o of def.goals) for (const id of o.opens ?? []) if (!data.doors.some((d) => d.id === id)) bad.push(`porte ${id}`);
    expect(bad).toEqual([]);
    for (const e of w.enemies) expect(Number.isFinite(nav.dist[nav.nearest(e.x, e.z)]!)).toBe(true);
  });
});

describe("mécaniques", () => {
  it("un robot de dos ne voit pas le joueur, un robot de face donne l'alerte", () => {
    const w = mission(0); w.enemies.length = 0;
    const p = w.p; const e = w.spawn("trooper", p.x - 6, p.z); e.mind = "calm"; e.state = "move"; e.alert = 0;
    e.yaw = Math.atan2(p.x - e.x, p.z - e.z) + Math.PI; e.home = { x: e.x, z: e.z, yaw: e.yaw };
    for (let i = 0; i < 40; i++) w.step(idle);
    expect(e.mind).toBe("calm");
    e.yaw += Math.PI; e.home.yaw = e.yaw;
    for (let i = 0; i < 120 && e.mind === "calm"; i++) w.step(idle);
    expect(e.mind).toBe("fight");
  });
  it("un coup de crosse par surprise détruit le robot sans alerter", () => {
    const w = mission(0); w.enemies.length = 0; const p = w.p;
    const e = w.spawn("trooper", p.x - Math.sin(p.yaw) * 1.3, p.z - Math.cos(p.yaw) * 1.3); e.mind = "calm"; e.state = "move"; e.alert = 0; e.yaw = Math.atan2(-Math.sin(p.yaw), -Math.cos(p.yaw)); e.home = { x: e.x, z: e.z, yaw: e.yaw };
    for (let i = 0; i < 30; i++) w.step({ ...idle, yaw: p.yaw, melee: true });
    expect(e.state).toBe("dead");
  });
  it("le fusil à pompe se recharge cartouche par cartouche et s'interrompt", () => {
    const w = mission(0, { main: "shotgun", mode: "endless", mission: null }); w.breakT = 99; w.gun.ammo = 1; w.reload();
    for (let i = 0; i < 75; i++) w.step({ ...idle, yaw: w.p.yaw });
    const n = w.gun.ammo; expect(n).toBeGreaterThan(1); expect(n).toBeLessThan(7);
    for (let i = 0; i < 40; i++) w.step({ ...idle, yaw: w.p.yaw, fire: i > 30 || i < 25 });
    expect(w.gun.reload).toBeLessThanOrEqual(0.7);
  });
  it("une porte s'ouvre à l'approche, une porte verrouillée reste close", () => {
    const w = mission(5); w.enemies.length = 0;
    const d = w.level.doors.find((q) => q.id === "d_lift")!; const b = w.level.doors.find((q) => q.id === "blast")!;
    w.p.x = d.box.x - 1.5; w.p.z = d.box.z; for (let i = 0; i < 40; i++) w.step(idle); expect(d.box.on).toBe(false);
    w.p.x = b.box.x - 1.5; w.p.z = b.box.z; for (let i = 0; i < 40; i++) w.step(idle); expect(b.box.on).toBe(true); expect(d.box.on).toBe(true);
  });
});

/** Un expert automatique doit pouvoir finir chaque mission : la preuve qu'aucune n'est bloquée. */
describe("chaque mission peut être gagnée", () => {
  it.each(MISSIONS.map((m, n) => [m.id, n] as const))("%s", (_, n) => {
    let last: World | null = null;
    for (let seed = 1; seed <= 4; seed++) {
      const w = mission(n, { seed, levels: { ak: Math.min(8, 2 + n) }, bonusHp: 40 + n * 25, bonusArmor: Math.min(0.5, n * 0.06) }); const b = new Bot(w, 0.9);
      for (let t = 0; t < 900 && w.phase !== "dead" && w.phase !== "won"; t += DT) { b.update(); w.step(b.input); w.events.length = 0; }
      last = w; if (w.phase === "won") break;
      console.log(MISSIONS[n]!.id, seed, w.phase, "objectif", w.mission!.index, Math.round(w.time), "s", w.kills, "/", w.waveTotal, [w.p.x.toFixed(1), w.p.z.toFixed(1)], w.mission!.targets.slice(0, 3));
    }
    console.log("✔", MISSIONS[n]!.id, last!.phase, Math.round(last!.time), "s, par", MISSIONS[n]!.par, "score", last!.score, "pièces", last!.scrap, "hp", Math.round(last!.p.hp));
    expect(last!.phase).toBe("won");
  }, 60000);
});
