/**
 * Cerveau des boss : trois phases, des motifs d'esquive façon bullet-hell, et entre deux phases
 * un sceau de glyphes à dessiner pour percer la garde du boss et le laisser à terre quelques secondes.
 */
import type { GlyphId } from "./glyphs";
import type { Enemy } from "./types";
import type { World } from "./world";

type PatternId =
  | "ring" | "spiral" | "fan" | "slams" | "leap" | "summon" | "beams" | "flower" | "rain" | "cross" | "dash" | "wall";

interface BossScript {
  readonly bullet: number;
  readonly phases: readonly (readonly PatternId[])[];
  readonly minion: "blot" | "skitter" | "mite" | "wisp";
}

const SCRIPTS: Record<string, BossScript> = {
  inkking: {
    bullet: 0x7f9bff,
    minion: "blot",
    phases: [
      ["leap", "ring", "fan"],
      ["leap", "spiral", "summon", "slams"],
      ["leap", "flower", "slams", "spiral", "ring"],
    ],
  },
  cinder: {
    bullet: 0xff8a4a,
    minion: "skitter",
    phases: [
      ["fan", "dash", "rain"],
      ["spiral", "dash", "beams", "summon"],
      ["flower", "beams", "dash", "rain", "cross"],
    ],
  },
  tome: {
    bullet: 0xd79bff,
    minion: "mite",
    phases: [
      ["cross", "spiral", "wall"],
      ["beams", "flower", "summon", "rain"],
      ["wall", "beams", "spiral", "cross", "flower"],
    ],
  },
};

export class BossBrain {
  phase = 0;
  /** Temps restant à terre (garde brisée). */
  stagger = 0;
  pattern: PatternId | "intro" | "rest" | "sealed" = "intro";
  private t = 0;
  private tick = 0;
  private n = 0;
  private step = 0;
  private angle = 0;
  private from = { x: 0, z: 0 };
  private to = { x: 0, z: 0 };
  /** Hauteur de saut, lue par le rendu. */
  height = 0;
  private readonly script: BossScript;
  private readonly rage: number;

  constructor(private readonly world: World, readonly boss: Enemy) {
    this.script = SCRIPTS[boss.type]!;
    this.rage = 1 + 0.08 * world.config.tier;
  }

  /** Seuil de points de vie en dessous duquel la phase en cours ne peut pas descendre. */
  get floor(): number {
    return this.phase >= 2 ? 0 : this.boss.maxHp * ((2 - this.phase) / 3) - 1;
  }

  get staggered(): boolean {
    return this.stagger > 0;
  }

  get sealed(): boolean {
    return this.pattern === "sealed";
  }

  update(dt: number): void {
    const w = this.world;
    const b = this.boss;
    const p = w.player;
    this.t += dt;
    if (this.stagger > 0) {
      this.stagger -= dt;
      if (this.stagger <= 0) this.rest(0.6);
      return;
    }
    const nx = p.x - b.x;
    const nz = p.z - b.z;
    const d = Math.hypot(nx, nz) || 1;
    if (this.pattern !== "dash" && this.pattern !== "leap") {
      const want = Math.atan2(nx, nz);
      b.yaw += Math.atan2(Math.sin(want - b.yaw), Math.cos(want - b.yaw)) * Math.min(1, 4 * dt);
    }
    // Passage de phase : le boss se scelle.
    const nextPhase = b.hp < b.maxHp * (1 / 3) ? 2 : b.hp < b.maxHp * (2 / 3) ? 1 : 0;
    if (nextPhase > this.phase && this.pattern !== "sealed" && this.pattern !== "leap" && this.pattern !== "dash") {
      this.phase++;
      this.seal();
      return;
    }
    switch (this.pattern) {
      case "intro":
        if (this.t > 1.8) this.next();
        return;
      case "rest":
        this.drift(dt, nx / d, nz / d, d);
        if (this.t > 0) this.next();
        return;
      case "sealed":
        this.tick -= dt;
        if (this.tick <= 0) {
          this.tick = 1.7 / this.rage;
          this.ring(9 + this.phase * 2, 3.1, w.rng.range(0, 1));
        }
        return;
      default:
        this.run(this.pattern, dt, nx / d, nz / d, d);
    }
  }

  private rest(time: number): void {
    this.pattern = "rest";
    this.t = -time;
  }

  private next(): void {
    const list = this.script.phases[this.phase]!;
    this.pattern = list[this.step % list.length]!;
    this.step++;
    this.t = 0;
    this.tick = 0;
    this.n = 0;
    this.angle = this.world.rng.range(0, Math.PI * 2);
  }

  private seal(): void {
    const w = this.world;
    const owned = Object.keys(w.player.spells) as GlyphId[];
    const seal: GlyphId[] = [];
    const count = this.phase + 2 + (w.config.tier >= 3 ? 1 : 0);
    while (seal.length < count) {
      const g = w.rng.pick(owned);
      if (seal[seal.length - 1] !== g) seal.push(g);
    }
    this.boss.seal = seal;
    this.boss.sealTotal = seal.length;
    this.pattern = "sealed";
    this.t = 0;
    this.tick = 1.6;
    this.step = 0;
    this.height = 0;
    w.clearBullets(this.boss.x, this.boss.z, 99);
    for (const z of w.zones) if (z.kind === "beam" || z.kind === "telegraph") z.alive = false;
    w.events.push({ k: "bossPhase", phase: this.phase, x: this.boss.x, z: this.boss.z });
  }

  onSealBroken(): void {
    this.stagger = 5;
    this.pattern = "rest";
    this.t = -0.5;
    this.world.clearBullets(this.boss.x, this.boss.z, 99);
    this.world.events.push({ k: "explode", x: this.boss.x, z: this.boss.z, r: 5, color: 0xffffff, big: true });
  }

  private drift(dt: number, nx: number, nz: number, d: number): void {
    const b = this.boss;
    const v = b.def.speed * dt * (d > 4 ? 1 : 0.2);
    b.x += nx * v;
    b.z += nz * v;
    this.contain();
  }

  private contain(): void {
    const a = this.world.arena;
    const b = this.boss;
    if (!a) return;
    const dx = b.x - a.x;
    const dz = b.z - a.z;
    const d = Math.hypot(dx, dz);
    const max = a.r - b.radius - 0.5;
    if (d > max) {
      b.x = a.x + (dx / d) * max;
      b.z = a.z + (dz / d) * max;
    }
  }

  private get damage(): number {
    return this.boss.damage * 0.62;
  }

  private ring(n: number, speed: number, offset: number, curve = 0): void {
    const w = this.world;
    for (let i = 0; i < n; i++)
      w.shoot(this.boss.x, this.boss.z, ((i + offset) / n) * Math.PI * 2, speed, this.damage, 0.26, this.script.bullet, curve);
    w.events.push({ k: "shoot", x: this.boss.x, z: this.boss.z });
  }

  private run(id: PatternId, dt: number, nx: number, nz: number, d: number): void {
    const w = this.world;
    const b = this.boss;
    const p = w.player;
    const hard = this.phase;
    this.tick -= dt;
    switch (id) {
      case "ring":
        this.drift(dt, nx, nz, d);
        if (this.tick <= 0 && this.n < 4 + hard) {
          this.tick = 0.72 / this.rage;
          this.ring(16 + hard * 3, 4.1, (this.n % 2) * 0.5);
          this.n++;
        }
        if (this.t > 4.2) this.rest(0.7);
        break;
      case "spiral":
        if (this.t < 4.4 && this.tick <= 0) {
          this.tick = 0.1 / this.rage;
          this.angle += 0.23;
          const arms = 3 + (hard > 1 ? 1 : 0);
          for (let i = 0; i < arms; i++)
            w.shoot(b.x, b.z, this.angle + (i / arms) * Math.PI * 2, 4, this.damage, 0.25, this.script.bullet);
          if (this.n++ % 4 === 0) w.events.push({ k: "shoot", x: b.x, z: b.z });
        }
        if (this.t > 5) this.rest(0.8);
        break;
      case "fan":
        this.drift(dt, nx, nz, d);
        if (this.tick <= 0 && this.n < 4 + hard) {
          this.tick = 0.75 / this.rage;
          const a = Math.atan2(nx, nz);
          const c = 5 + hard * 2;
          for (let i = 0; i < c; i++)
            w.shoot(b.x, b.z, a + (i - (c - 1) / 2) * 0.17, 5.8, this.damage, 0.26, this.script.bullet);
          w.events.push({ k: "shoot", x: b.x, z: b.z });
          this.n++;
        }
        if (this.t > 4) this.rest(0.6);
        break;
      case "slams":
        this.drift(dt, nx, nz, d);
        if (this.tick <= 0 && this.n < 7 + hard * 2) {
          this.tick = 0.42 / this.rage;
          w.zone("telegraph", p.x + w.rng.range(-1.6, 1.6), p.z + w.rng.range(-1.6, 1.6), 1.9, 1, b.damage);
          this.n++;
        }
        if (this.t > 5) this.rest(0.8);
        break;
      case "rain":
        this.drift(dt, nx, nz, d);
        if (this.tick <= 0 && this.n < 12 + hard * 4) {
          this.tick = 0.26 / this.rage;
          const a = w.rng.range(0, Math.PI * 2);
          const r = this.n % 3 === 0 ? 0 : w.rng.range(1.5, 6);
          w.zone("telegraph", p.x + Math.sin(a) * r, p.z + Math.cos(a) * r, 1.6, 1.05, b.damage);
          this.n++;
        }
        if (this.t > 5.4) this.rest(0.7);
        break;
      case "leap": {
        // Saut télégraphié sur la position du joueur, puis onde de choc.
        const wind = 0.55;
        const air = 0.75;
        if (this.n === 0) {
          this.n = 1;
          this.from = { x: b.x, z: b.z };
          this.to = { x: p.x, z: p.z };
          w.zone("telegraph", p.x, p.z, 2.9, wind + air, b.damage * 1.1);
        }
        const k = Math.min(1, Math.max(0, (this.t - wind) / air));
        b.x = this.from.x + (this.to.x - this.from.x) * k;
        b.z = this.from.z + (this.to.z - this.from.z) * k;
        this.height = Math.sin(k * Math.PI) * 5;
        if (k >= 1) {
          this.height = 0;
          this.contain();
          this.ring(14 + hard * 4, 4.4, w.rng.next());
          this.angle++;
          if (this.step % 2 === 1 && hard > 0 && this.tick > -90) {
            // Deuxième saut enchaîné dans les phases avancées.
            this.tick = -100;
            this.n = 0;
            this.t = 0.15;
          } else this.rest(0.9);
        }
        break;
      }
      case "summon":
        if (this.n === 0) {
          this.n = 1;
          const c = 8 + hard * 3;
          for (let i = 0; i < c; i++) {
            const a = (i / c) * Math.PI * 2;
            w.spawn(this.script.minion, b.x + Math.sin(a) * 3.2, b.z + Math.cos(a) * 3.2, { hpMul: 0.7 });
          }
          w.events.push({ k: "nova", x: b.x, z: b.z, r: 3.5, color: b.def.color });
        }
        if (this.t > 1.4) this.rest(0.4);
        break;
      case "beams": {
        if (this.n === 0) {
          this.n = 1;
          const arms = 2 + hard;
          const spin = (w.rng.chance(0.5) ? 1 : -1) * 0.5 * this.rage;
          for (let i = 0; i < arms; i++) {
            const a = this.angle + (i / arms) * Math.PI * 2;
            const z = w.zone("beam", b.x, b.z, 0.42, 4.8, b.damage);
            z.dx = Math.sin(a);
            z.dz = Math.cos(a);
            z.len = 27;
            z.spin = spin;
            z.owner = b;
            z.tick = 1.1;
          }
        }
        if (this.t > 1.4 && this.tick <= 0 && this.t < 4.6) {
          this.tick = 1.05;
          this.ring(8, 3.2, w.rng.next());
        }
        if (this.t > 5) this.rest(0.8);
        break;
      }
      case "flower":
        if (this.t < 4.2 && this.tick <= 0) {
          this.tick = 0.62 / this.rage;
          this.ring(9 + hard, 4.4, this.n * 0.13, 0.55);
          this.ring(9 + hard, 4.4, this.n * 0.13 + 0.5, -0.55);
          this.n++;
        }
        if (this.t > 5) this.rest(0.8);
        break;
      case "cross":
        this.drift(dt, nx, nz, d);
        if (this.t < 4 && this.tick <= 0) {
          this.tick = 0.17 / this.rage;
          this.angle += 0.055;
          for (let i = 0; i < 4; i++)
            w.shoot(b.x, b.z, this.angle + (i * Math.PI) / 2, 5.2, this.damage, 0.27, this.script.bullet);
          if (this.n++ % 3 === 0) w.events.push({ k: "shoot", x: b.x, z: b.z });
        }
        if (this.t > 4.6) this.rest(0.7);
        break;
      case "wall": {
        const a = w.arena;
        if (a && this.tick <= 0 && this.n < 4 + hard) {
          this.tick = 1.15 / this.rage;
          // Rideau de projectiles avec une brèche à trouver.
          const dir = this.n % 4;
          const ang = [0, Math.PI, Math.PI / 2, -Math.PI / 2][dir]!;
          const gap = w.rng.range(-6, 6);
          for (let s = -11.5; s <= 11.5; s += 1.05) {
            if (Math.abs(s - gap) < 1.75) continue;
            const depth = Math.sqrt(Math.max(0, (a.r - 0.3) ** 2 - s * s));
            const x = a.x + Math.cos(ang) * s - Math.sin(ang) * depth;
            const z = a.z - Math.sin(ang) * s - Math.cos(ang) * depth;
            w.shoot(x, z, ang, 4.3, this.damage, 0.27, this.script.bullet);
          }
          w.events.push({ k: "shoot", x: b.x, z: b.z });
          this.n++;
        }
        if (this.t > 6) this.rest(0.6);
        break;
      }
      case "dash": {
        // Trois ruées en ligne droite, annoncées par une traînée au sol.
        const cycle = 1.25 / this.rage;
        const k = this.t - this.n * cycle;
        if (k >= 0 && this.angle !== -1 - this.n) {
          this.angle = -1 - this.n;
          const len = Math.min(d + 3.5, 12);
          this.from = { x: b.x, z: b.z };
          this.to = { x: b.x + nx * len, z: b.z + nz * len };
          b.yaw = Math.atan2(nx, nz);
          for (let i = 1; i <= 5; i++)
            w.zone("telegraph", b.x + (nx * len * i) / 5, b.z + (nz * len * i) / 5, 1.35, 0.68 + i * 0.05, b.damage);
        }
        const q = Math.min(1, Math.max(0, (k - 0.68) / 0.28));
        if (q > 0) {
          b.x = this.from.x + (this.to.x - this.from.x) * q;
          b.z = this.from.z + (this.to.z - this.from.z) * q;
          this.contain();
        }
        if (k >= cycle - 0.02) {
          this.ring(10 + hard * 3, 4, w.rng.next());
          this.n++;
          if (this.n >= 3) this.rest(1);
        }
        break;
      }
    }
  }
}
