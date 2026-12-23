/** Joueur automatique : sert à équilibrer le jeu, à le tester de bout en bout et à filmer la vidéo de présentation. */
import type { GlyphId } from "./glyphs";
import type { CastAim } from "./types";
import type { World } from "./world";
import { Rng } from "./rng";

export interface BotSkill {
  /** Délai moyen entre deux tracés, en secondes de jeu. */
  readonly castEvery: number;
  readonly accuracy: number;
  /** Qualité de l'esquive, de 0 à 1. */
  readonly dodge: number;
}

export const NOVICE: BotSkill = { castEvery: 2.6, accuracy: 0.5, dodge: 0.35 };
export const AVERAGE: BotSkill = { castEvery: 1.4, accuracy: 0.7, dodge: 0.65 };
export const EXPERT: BotSkill = { castEvery: 0.7, accuracy: 0.9, dodge: 1 };

export interface BotCast {
  readonly glyph: GlyphId;
  readonly accuracy: number;
  readonly aim: CastAim;
}

export class Bot {
  private wait = 1;
  private think = 0;
  private dir = { x: 0, z: 1 };
  private readonly rng: Rng;

  constructor(private readonly world: World, private readonly skill: BotSkill, seed = 1) {
    this.rng = new Rng(seed);
  }

  /** Oriente le mage ; renvoie le sort que le bot veut lancer, s'il y en a un. */
  update(dt: number): BotCast | null {
    const w = this.world;
    if (w.phase === "levelup") {
      w.choose(this.pickCard());
      return null;
    }
    if (w.phase !== "play") return null;
    this.think -= dt;
    if (this.think <= 0) {
      this.think = 0.16 - 0.1 * this.skill.dodge;
      this.steer();
    }
    w.move.x = this.dir.x;
    w.move.z = this.dir.z;
    this.wait -= dt;
    if (this.wait > 0) return null;
    const c = this.chooseCast();
    if (c) this.wait = this.skill.castEvery * this.rng.range(0.7, 1.3);
    return c;
  }

  private pickCard(): number {
    const score = (k: string): number => ({ fusion: 10, learn: 6, spell: 5, passive: 3 + this.rng.next() * 3, heal: 1, ink: 1 })[k] ?? 0;
    let best = 0;
    this.world.cards.forEach((c, i) => {
      if (score(c.kind) > score(this.world.cards[best]!.kind)) best = i;
    });
    return best;
  }

  private steer(): void {
    const w = this.world;
    const p = w.player;
    let best = -Infinity;
    let bx = 0;
    let bz = 0;
    const speed = w.moveSpeed;
    for (let i = 0; i <= 16; i++) {
      const a = (i / 16) * Math.PI * 2;
      const mx = i === 16 ? 0 : Math.sin(a);
      const mz = i === 16 ? 0 : Math.cos(a);
      let s = 0;
      for (const t of [0.2, 0.5, 0.9]) {
        const x = p.x + mx * speed * t;
        const z = p.z + mz * speed * t;
        for (const e of w.enemies) {
          const f = e.stun > 0 || e.freeze > 0 ? 0 : t;
          const dx = p.x - e.x;
          const dz = p.z - e.z;
          const l = Math.hypot(dx, dz) || 1;
          const d = Math.hypot(e.x + (dx / l) * e.speed * f - x, e.z + (dz / l) * e.speed * f - z) - e.radius;
          if (d < 4) s -= (4 - d) ** 2 * 0.3 + (d < 0.7 ? 12 : 0);
        }
        for (const b of w.bullets) {
          const d = Math.hypot(b.x + b.vx * t - x, b.z + b.vz * t - z);
          if (d < 1.1) s -= (1.1 - d) * 26 * this.skill.dodge;
        }
        for (const q of w.zones) {
          if (q.kind === "telegraph" && Math.hypot(q.x - x, q.z - z) < q.r + 0.5) s -= 16 * this.skill.dodge;
          if (q.kind === "beam") {
            const an = Math.atan2(q.dx, q.dz) + q.spin * t;
            const along = (x - q.x) * Math.sin(an) + (z - q.z) * Math.cos(an);
            const side = Math.abs((x - q.x) * Math.cos(an) - (z - q.z) * Math.sin(an));
            if (along > 0 && side < q.r + 0.8) s -= 14 * this.skill.dodge;
          }
        }
        if (w.arena) {
          const d = w.arena.r - Math.hypot(x - w.arena.x, z - w.arena.z);
          if (d < 3) s -= (3 - d) * 5;
        }
      }
      let gem = 0;
      for (const k of w.pickups) {
        const dx = k.x - p.x;
        const dz = k.z - p.z;
        const d = Math.hypot(dx, dz);
        if (d > 11 || d < 0.1) continue;
        const v = k.kind === "xp" ? 1 : k.kind === "chest" ? 14 : k.kind === "heart" && p.hp < p.maxHp * 0.7 ? 16 : 3;
        gem += (((dx * mx + dz * mz) / d) * v) / (1 + d);
      }
      s += Math.min(9, gem * 1.5);
      s += (mx * this.dir.x + mz * this.dir.z) * 0.8;
      if (s > best) {
        best = s;
        bx = mx;
        bz = mz;
      }
    }
    this.dir = { x: bx, z: bz };
    if (best < -30 && this.rng.next() < this.skill.dodge * 0.35) w.dash();
  }

  private chooseCast(): BotCast | null {
    const w = this.world;
    const p = w.player;
    const accuracy = Math.max(0.05, Math.min(1, this.skill.accuracy + this.rng.range(-0.25, 0.25)));
    const near = w.enemies.filter((e) => Math.hypot(e.x - p.x, e.z - p.z) < 11);
    const aimAt = (x: number, z: number, radius: number): CastAim => {
      const d = Math.hypot(x - p.x, z - p.z) || 1;
      return { x, z, dx: (x - p.x) / d, dz: (z - p.z) / d, radius };
    };
    // Priorité aux sceaux visibles.
    const sealed = w.enemies.find((e) => e.seal.length > 0 && Math.hypot(e.x - p.x, e.z - p.z) < (e === w.boss ? 30 : 11));
    if (sealed) return { glyph: sealed.seal[0]!, accuracy, aim: aimAt(sealed.x, sealed.z, 2.5) };
    if (near.length === 0) return null;
    const ready = (Object.keys(p.spells) as GlyphId[]).filter((g) => (p.cooldowns[g] ?? 0) <= 0);
    let dense = near[0]!;
    let most = -1;
    for (let i = 0; i < Math.min(14, near.length); i++) {
      const e = this.rng.pick(near);
      const n = near.filter((o) => Math.hypot(o.x - e.x, o.z - e.z) < 2.6).length + (e === w.boss ? 8 : 0);
      if (n > most) {
        most = n;
        dense = e;
      }
    }
    const close = near.filter((e) => Math.hypot(e.x - p.x, e.z - p.z) < 3).length;
    const want = ready.filter((g) => {
      if (g === "circle") return close >= 3 || w.boss !== null || p.hp < p.maxHp * 0.4;
      if (g === "heart") return p.hp < p.maxHp * 0.65;
      if (g === "star" || g === "spiral") return near.length > 9 || w.boss !== null;
      return true;
    });
    if (want.length === 0) return null;
    return { glyph: this.rng.pick(want), accuracy, aim: aimAt(dense.x, dense.z, 3) };
  }
}
