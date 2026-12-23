import type { EnemyId } from "../data/enemies";
import { BOSS_TIME } from "../data/stages";
import type { GlyphId } from "./glyphs";
import type { World } from "./world";

/** Chef d'orchestre des vagues : débit croissant, encerclements, élites scellées, puis boss. */
export class Spawner {
  private budget = 2;
  private nextElite = 70;
  private nextSwarm = 55;
  private eliteCount = 0;
  private bossDone = false;

  constructor(private readonly world: World) {}

  /** Débit de monstres par seconde à l'instant donné. */
  static rate(minutes: number): number {
    return 1.1 + 1.05 * minutes + 0.13 * minutes * minutes;
  }

  update(dt: number): void {
    const w = this.world;
    const min = w.time / 60;
    if (w.boss) return;
    if (!this.bossDone && w.time >= BOSS_TIME) {
      this.bossDone = true;
      w.startBoss();
      return;
    }
    // Courtes accalmies toutes les 45 s, pour que l'action respire.
    const wave = w.time % 45;
    const breath = min > 1 && wave > 39 ? 0.35 : wave < 8 && min > 1 ? 1.5 : 1;
    const opening = w.config.tutorial ? Math.min(1, w.time / 25) : 1;
    this.budget += Spawner.rate(min) * breath * opening * (w.has("swarm") ? 1.5 : 1) * dt;
    const cap = Math.min(250, 26 + min * 34);
    while (this.budget >= 1) {
      this.budget -= 1;
      if (w.enemies.length >= cap) continue;
      const s = this.edgePoint();
      w.spawn(this.pickType(min), s.x, s.z);
    }
    if (w.time >= this.nextSwarm) {
      this.nextSwarm += 62;
      this.swarm(min);
    }
    if (w.time >= this.nextElite && w.time < (w.endless ? Infinity : BOSS_TIME - 25)) {
      this.nextElite += w.has("sealed") ? 32 : 55;
      this.elite(min);
    }
  }

  beginEndless(): void {
    this.budget = 0;
    this.nextElite = this.world.time + 25;
    this.nextSwarm = this.world.time + 40;
  }

  pickType(min: number): EnemyId {
    const open = this.world.stage.roster.filter((r) => min >= r.from && min < r.to);
    return open[this.world.rng.weighted(open.map((r) => r.weight))]!.enemy;
  }

  /** Point au hasard juste hors de l'écran. */
  edgePoint(angle?: number): { x: number; z: number } {
    const w = this.world;
    const a = angle ?? w.rng.range(0, Math.PI * 2);
    const hx = w.view.x + 1.6;
    const hz = w.view.z + 1.8;
    // Rectangle légèrement plus grand que la vue.
    const c = Math.cos(a);
    const s = Math.sin(a);
    const k = Math.min(hx / Math.max(1e-4, Math.abs(c)), hz / Math.max(1e-4, Math.abs(s)));
    return { x: w.player.x + c * k, z: w.player.z + s * k };
  }

  private swarm(min: number): void {
    const w = this.world;
    const n = Math.min(44, Math.round(14 + min * 5));
    const type: EnemyId = w.stage.roster[0]!.enemy;
    for (let i = 0; i < n; i++) {
      const s = this.edgePoint((i / n) * Math.PI * 2);
      w.spawn(type, s.x, s.z);
    }
    w.events.push({ k: "swarm" });
  }

  private elite(min: number): void {
    const w = this.world;
    const s = this.edgePoint();
    const owned = Object.keys(w.player.spells) as GlyphId[];
    const count = Math.min(3, 1 + Math.floor(this.eliteCount / 2));
    const seal: GlyphId[] = [];
    while (seal.length < count) {
      const g = w.rng.pick(owned);
      if (seal[seal.length - 1] !== g || owned.length === 1) seal.push(g);
    }
    this.eliteCount++;
    const open = w.stage.roster.filter((r) => min >= r.from && r.enemy !== "bomber" && r.enemy !== "mite");
    w.spawn(w.rng.pick(open).enemy, s.x, s.z, { elite: true, seal });
  }
}
