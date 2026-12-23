/**
 * Simulation complète d'une partie, sans aucune dépendance au rendu ni au navigateur.
 * `step()` avance d'un tick fixe ; ce qui s'est passé est déposé dans `events` pour l'affichage et le son.
 */
import { ENEMIES, type EnemyId } from "../data/enemies";
import { MAGES } from "../data/mages";
import { MAX_SPELL_LEVEL, SPELLS, type Element } from "../data/spells";
import { STAGES, type StageDef } from "../data/stages";
import { FUSIONS, FUSION_IDS, FUSION_LEVEL, PASSIVES, PASSIVE_IDS, type Card, type FusionId, type PassiveId } from "../data/upgrades";
import { BossBrain } from "./boss";
import { GLYPHS, STARTING_GLYPHS, type GlyphId } from "./glyphs";
import { ObstacleMap } from "./obstacles";
import { Rng } from "./rng";
import { Spawner } from "./spawner";
import type {
  Bolt, Bullet, CastAim, Enemy, GameEvent, Lance, ModifierId, Pickup, PickupKind, Player, RunConfig, RunStats, Zone, ZoneKind,
} from "./types";

export const DT = 1 / 60;
export const MAX_ENEMIES = 280;
const GRID = 1.6;
export const ARENA_RADIUS = 13;

export type CastResult = "cast" | "cooldown" | "seal" | "locked";
export type Phase = "play" | "levelup" | "won" | "dead";

export class World {
  readonly config: RunConfig;
  readonly stage: StageDef;
  readonly rng: Rng;
  readonly obstacles: ObstacleMap;
  readonly spawner: Spawner;
  readonly player: Player;
  readonly enemies: Enemy[] = [];
  readonly bullets: Bullet[] = [];
  readonly bolts: Bolt[] = [];
  readonly lances: Lance[] = [];
  readonly zones: Zone[] = [];
  readonly pickups: Pickup[] = [];
  readonly stats: RunStats;
  events: GameEvent[] = [];

  phase: Phase = "play";
  time = 0;
  boss: Enemy | null = null;
  brain: BossBrain | null = null;
  bossDefeated = false;
  endless = false;
  arena: { x: number; z: number; r: number } | null = null;
  /** Enchaînement de glyphes différents : chaque cran renforce tous les sorts. */
  flow = 0;
  flowTime = 0;
  lastGlyph: GlyphId | null = null;
  cards: Card[] = [];
  rerolls: number;
  revives: number;
  /** Demi-dimensions visibles au sol, fournies par le rendu, pour faire naître les monstres hors champ. */
  view = { x: 15, z: 11 };
  move = { x: 0, z: 0 };

  private nextId = 1;
  private boltTimer = 0.5;
  private pendingLevels = 0;
  private chestQueue = 0;
  private regenTimer = 0;
  private starQueue: { t: number; damage: number; fused: boolean; meteor: boolean }[] = [];
  private echoQueue: { t: number; glyph: GlyphId; accuracy: number; aim: CastAim }[] = [];
  private readonly grid = new Map<number, Enemy[]>();
  private readonly cellPool: Enemy[][] = [];

  constructor(config: RunConfig) {
    this.config = config;
    this.stage = STAGES[config.stage];
    this.rng = new Rng(config.seed);
    this.obstacles = new ObstacleMap(config.stage, config.seed);
    this.spawner = new Spawner(this);
    const mage = MAGES[config.mage];
    const b = config.bonuses;
    const maxHp = Math.round((mage.hp + b.hp * 10) * (this.has("glass") ? 0.6 : 1));
    const spells: Player["spells"] = {};
    for (const g of STARTING_GLYPHS) spells[g] = g === mage.favourite ? 2 : 1;
    this.player = {
      x: 0, z: 0, px: 0, pz: 0, vx: 0, vz: 0, yaw: 0, hp: maxHp, maxHp, invuln: 1, shield: 0, shieldTime: 0,
      dash: 0, dashCd: 0, dashX: 0, dashZ: 1, level: 1, xp: 0, need: xpNeed(1), castTime: 0,
      spells, cooldowns: {}, passives: {}, fusions: new Set(),
    };
    this.rerolls = 1 + b.rerolls;
    this.revives = b.revives;
    this.stats = {
      kills: 0, elites: 0, casts: 0, perfects: 0, ink: 0, damage: 0, maxFlow: 0, sealsBroken: 0,
      castsBy: Object.fromEntries(GLYPHS.map((g) => [g, 0])) as Record<GlyphId, number>,
      killsBy: {},
    };
  }

  has(m: ModifierId): boolean {
    return this.config.modifiers.includes(m);
  }

  passive(id: PassiveId): number {
    return this.player.passives[id] ?? 0;
  }

  /** Multiplicateur général des dégâts. */
  get power(): number {
    return (
      (1 + 0.12 * this.passive("power") + 0.05 * this.config.bonuses.power) *
      (1 + 0.07 * this.flow) *
      (this.has("glass") ? 1.7 : 1)
    );
  }

  get critChance(): number {
    return 0.05 + 0.08 * this.passive("crit");
  }

  get moveSpeed(): number {
    return (
      MAGES[this.config.mage].speed * (1 + 0.09 * this.passive("boots") + 0.025 * this.config.bonuses.speed) *
      (this.has("swift") ? 1.15 : 1)
    );
  }

  cooldownOf(glyph: GlyphId): number {
    const level = this.player.spells[glyph] ?? 1;
    const base = SPELLS[glyph].cooldown[level - 1]!;
    return base * (1 - 0.08 * this.passive("haste")) * (1 - 0.02 * this.config.bonuses.haste) * (this.has("drought") ? 1.35 : 1);
  }

  /** Échelle de temps pendant le tracé (plus la concentration est haute, plus le temps ralentit). */
  get focusScale(): number {
    return 0.24 - 0.05 * this.passive("focus");
  }

  get focusDuration(): number {
    return 2.6 + 0.7 * this.passive("focus");
  }

  // ───────────────────────────── Boucle ─────────────────────────────

  step(): void {
    if (this.phase !== "play") return;
    const dt = DT;
    this.time += dt;
    this.updatePlayer(dt);
    this.buildGrid();
    this.spawner.update(dt);
    this.updateEnemies(dt);
    if (this.brain && this.boss?.alive) this.brain.update(dt);
    this.updateBolts(dt);
    this.updateLances(dt);
    this.updateZones(dt);
    this.updateQueues(dt);
    this.updateBullets(dt);
    this.updatePickups(dt);
    this.compact();
    if (this.phase === "play" && (this.pendingLevels > 0 || this.chestQueue > 0)) this.openCards();
  }

  private updatePlayer(dt: number): void {
    const p = this.player;
    p.px = p.x;
    p.pz = p.z;
    p.invuln = Math.max(0, p.invuln - dt);
    p.castTime = Math.max(0, p.castTime - dt);
    p.dashCd = Math.max(0, p.dashCd - dt);
    if (p.shieldTime > 0) {
      p.shieldTime -= dt;
      if (p.shieldTime <= 0) {
        p.shield = 0;
        p.shieldTime = 0;
      }
    }
    for (const g of GLYPHS) {
      const c = p.cooldowns[g];
      if (c) p.cooldowns[g] = Math.max(0, c - dt);
    }
    if (this.flow > 0) {
      this.flowTime -= dt;
      if (this.flowTime <= 0) {
        this.flow = 0;
        this.lastGlyph = null;
      }
    }
    const regen = 0.4 * this.passive("regen") + 0.12 * this.config.bonuses.regen;
    if (regen > 0) {
      this.regenTimer += dt;
      if (this.regenTimer >= 1) {
        this.regenTimer -= 1;
        p.hp = Math.min(p.maxHp, p.hp + regen);
      }
    }
    const len = Math.hypot(this.move.x, this.move.z);
    let tx = 0;
    let tz = 0;
    if (len > 0.05) {
      const k = this.moveSpeed * Math.min(1, len);
      tx = (this.move.x / len) * k;
      tz = (this.move.z / len) * k;
      if (p.dash <= 0) {
        p.dashX = this.move.x / len;
        p.dashZ = this.move.z / len;
      }
      p.yaw = Math.atan2(tx, tz);
    }
    const k = 1 - Math.exp(-14 * dt);
    p.vx += (tx - p.vx) * k;
    p.vz += (tz - p.vz) * k;
    if (p.dash > 0) {
      p.dash -= dt;
      p.vx = p.dashX * 19;
      p.vz = p.dashZ * 19;
      if (p.dash <= 0) {
        p.vx *= 0.3;
        p.vz *= 0.3;
      }
    }
    p.x += p.vx * dt;
    p.z += p.vz * dt;
    this.obstacles.collide(p, 0.4);
    const a = this.arena;
    if (a) {
      const dx = p.x - a.x;
      const dz = p.z - a.z;
      const d = Math.hypot(dx, dz);
      if (d > a.r - 0.5) {
        p.x = a.x + (dx / d) * (a.r - 0.5);
        p.z = a.z + (dz / d) * (a.r - 0.5);
      }
    }
    // Trait automatique de base.
    this.boltTimer -= dt;
    if (this.boltTimer <= 0) {
      const target = this.nearest(p.x, p.z, 12);
      if (target) {
        this.boltTimer = 0.72 * Math.pow(0.86, this.passive("rapid"));
        this.fireBolts(target);
      } else this.boltTimer = 0.1;
    }
  }

  private fireBolts(target: Enemy): void {
    const p = this.player;
    const n = 1 + this.passive("multibolt");
    const base = Math.atan2(target.x - p.x, target.z - p.z);
    for (let i = 0; i < n; i++) {
      const a = base + (i - (n - 1) / 2) * 0.24;
      this.bolts.push({
        alive: true, x: p.x, z: p.z, px: p.x, pz: p.z, vx: Math.sin(a) * 13, vz: Math.cos(a) * 13, life: 1.3,
        damage: (8 + 0.55 * p.level) * this.power, pierce: 0, target, hitId: 0,
      });
    }
    this.events.push({ k: "bolt", x: p.x, z: p.z });
  }

  dash(): boolean {
    const p = this.player;
    if (this.phase !== "play" || p.dashCd > 0 || p.dash > 0) return false;
    p.dash = 0.17;
    p.dashCd = 2.2;
    p.invuln = Math.max(p.invuln, 0.34);
    this.events.push({ k: "dash", x: p.x, z: p.z, dx: p.dashX, dz: p.dashZ });
    return true;
  }

  // ───────────────────────────── Sorts ─────────────────────────────

  /** Multiplicateur lié à la précision du tracé (0,75 bâclé → 1,5 parfait). */
  static precision(accuracy: number): number {
    return accuracy >= 0.9 ? 1.5 : 0.75 + 0.6 * accuracy;
  }

  cast(glyph: GlyphId, accuracy: number, aim: CastAim): CastResult {
    const p = this.player;
    if (this.phase !== "play") return "locked";
    const level = p.spells[glyph];
    if (!level) return "locked";
    const sealed = this.hitSeal(glyph);
    // Tolérance : un sort presque rechargé part quand même.
    if ((p.cooldowns[glyph] ?? 0) > 0.35) {
      if (sealed) p.castTime = 0.4;
      return sealed ? "seal" : "cooldown";
    }
    p.cooldowns[glyph] = this.cooldownOf(glyph);
    p.castTime = 0.4;
    const perfect = accuracy >= 0.9;
    if (glyph !== this.lastGlyph) this.flow = Math.min(5, this.flow + (perfect ? 2 : 1));
    else if (perfect) this.flow = Math.min(5, this.flow + 1);
    this.lastGlyph = glyph;
    this.flowTime = 7;
    this.stats.maxFlow = Math.max(this.stats.maxFlow, this.flow);
    this.stats.casts++;
    this.stats.castsBy[glyph]++;
    if (perfect) this.stats.perfects++;
    this.release(glyph, accuracy, aim, false);
    if (this.rng.chance(0.12 * this.passive("echo"))) this.echoQueue.push({ t: 0.45, glyph, accuracy, aim: { ...aim } });
    return "cast";
  }

  spellDamage(glyph: GlyphId, accuracy: number): number {
    const level = this.player.spells[glyph] ?? 1;
    const fav = MAGES[this.config.mage].favourite === glyph ? 1.2 : 1;
    // La montée en niveau du mage suit celle des monstres.
    return SPELLS[glyph].damage[level - 1]! * World.precision(accuracy) * this.power * fav * (1 + 0.03 * (this.player.level - 1));
  }

  private release(glyph: GlyphId, accuracy: number, aim: CastAim, echo: boolean): void {
    const p = this.player;
    const dmg = this.spellDamage(glyph, accuracy);
    const level = p.spells[glyph] ?? 1;
    let radius = 0;
    let x = p.x;
    let z = p.z;
    switch (glyph) {
      case "line": {
        const n = level >= 5 ? 5 : level >= 3 ? 3 : 1;
        const a = Math.atan2(aim.dx, aim.dz);
        // Toute la volée partage le même numéro : chaque monstre n'est touché qu'une fois.
        const id = this.nextId++;
        const sx = aim.fromX ?? p.x;
        const sz = aim.fromZ ?? p.z;
        for (let i = 0; i < n; i++) {
          const b = a + (i - (n - 1) / 2) * 0.2;
          this.lances.push({
            alive: true, id, x: sx, z: sz, px: sx, pz: sz, dx: Math.sin(b), dz: Math.cos(b), life: 0.62,
            damage: i === (n - 1) / 2 ? dmg : dmg * 0.8, width: 0.85 + 0.1 * level,
          });
        }
        break;
      }
      case "circle": {
        radius = 3 + 0.25 * level;
        p.shield = 2 + Math.floor(level / 2) + (accuracy >= 0.9 ? 1 : 0);
        p.shieldTime = 5 + 0.5 * level;
        this.blast(p.x, p.z, radius, dmg, "ward", 9);
        this.clearBullets(p.x, p.z, radius + 1);
        this.events.push({ k: "nova", x: p.x, z: p.z, r: radius, color: SPELLS.circle.color });
        if (p.fusions.has("infernoring")) {
          this.zone("fire", p.x, p.z, radius, 4, dmg * 0.5);
          for (const e of this.within(p.x, p.z, radius)) this.ignite(e, dmg * 0.4, 4);
        }
        if (p.fusions.has("guardianheart")) this.heal(p.maxHp * 0.05);
        break;
      }
      case "zigzag": {
        x = aim.x;
        z = aim.z;
        this.lightning(x, z, 5 + level * 2, dmg);
        break;
      }
      case "triangle": {
        radius = Math.min(4.4, Math.max(2, aim.radius)) * (1 + 0.05 * level);
        x = aim.x;
        z = aim.z;
        this.blast(x, z, radius, dmg, "fire", 4);
        for (const e of this.within(x, z, radius)) this.ignite(e, dmg * 0.25, 3);
        this.zone("fire", x, z, radius, 2.6 + 0.3 * level, dmg * 0.32);
        this.events.push({ k: "explode", x, z, r: radius, color: SPELLS.triangle.color, big: true });
        break;
      }
      case "vee": {
        radius = 8 + 0.5 * level;
        const half = 0.62;
        for (const e of this.within(p.x, p.z, radius)) {
          const a = Math.atan2(e.x - p.x, e.z - p.z) - Math.atan2(aim.dx, aim.dz);
          const d = Math.hypot(e.x - p.x, e.z - p.z);
          if (d > 1.6 && Math.abs(Math.atan2(Math.sin(a), Math.cos(a))) > half) continue;
          this.freeze(e, 1.8 + 0.25 * level);
          this.damage(e, dmg, "frost", (e.x - p.x) / (d || 1), (e.z - p.z) / (d || 1), 5);
        }
        break;
      }
      case "spiral": {
        radius = 4.2 + 0.3 * level;
        x = aim.x;
        z = aim.z;
        const zone = this.zone("vortex", x, z, radius, 2.8 + 0.2 * level, dmg);
        zone.fused = p.fusions.has("firestorm");
        break;
      }
      case "heart": {
        radius = 5;
        this.heal((16 + 6 * level) * World.precision(accuracy));
        this.blast(p.x, p.z, radius, dmg, "life", 8);
        for (const e of this.within(p.x, p.z, radius)) if (e.def.behaviour !== "boss") e.stun = Math.max(e.stun, 1.6);
        this.events.push({ k: "nova", x: p.x, z: p.z, r: radius, color: SPELLS.heart.color });
        if (p.fusions.has("guardianheart")) {
          p.shield = Math.max(p.shield, 4);
          p.shieldTime = Math.max(p.shieldTime, 7);
        }
        break;
      }
      case "star": {
        const n = 9 + level * 2;
        for (let i = 0; i < n; i++)
          this.starQueue.push({
            t: 0.1 + i * 0.12, damage: dmg, fused: p.fusions.has("supernova"), meteor: p.fusions.has("meteorrain"),
          });
        break;
      }
    }
    this.events.push({ k: "cast", glyph, x, z, accuracy, radius, dx: aim.dx, dz: aim.dz, echo });
  }

  private lightning(x: number, z: number, jumps: number, dmg: number): void {
    const p = this.player;
    const points = [{ x: p.x, z: p.z }];
    const hit = new Set<Enemy>();
    let cx = x;
    let cz = z;
    let reach = 6.5;
    for (let i = 0; i < jumps; i++) {
      let best: Enemy | null = null;
      let bd = reach;
      for (const e of this.within(cx, cz, reach)) {
        if (hit.has(e)) continue;
        const d = Math.hypot(e.x - cx, e.z - cz) - e.radius;
        if (d < bd) {
          bd = d;
          best = e;
        }
      }
      if (!best) {
        // Rien près du tracé : la foudre se rabat sur le monstre le plus proche du mage.
        best = i === 0 ? this.nearest(p.x, p.z, 13) : null;
        if (!best) break;
      }
      hit.add(best);
      points.push({ x: best.x, z: best.z });
      const frozen = best.freeze > 0;
      if (frozen && p.fusions.has("absolutezero")) {
        this.events.push({ k: "explode", x: best.x, z: best.z, r: 2.4, color: SPELLS.vee.color, big: false });
        this.blast(best.x, best.z, 2.4, dmg * 0.7, "frost", 5);
      }
      this.damage(best, dmg * (frozen ? 1.6 : 1), "storm", 0, 0, 0);
      best.stun = best.def.behaviour === "boss" ? best.stun : Math.max(best.stun, 0.35);
      cx = best.x;
      cz = best.z;
      reach = 5;
      dmg *= 0.94;
    }
    if (points.length === 1) points.push({ x, z });
    this.events.push({ k: "chain", points, color: SPELLS.zigzag.color });
  }

  private updateQueues(dt: number): void {
    for (const s of this.starQueue) {
      s.t -= dt;
      if (s.t > 0) continue;
      const p = this.player;
      const inView = this.enemies.filter(
        (e) => e.alive && Math.abs(e.x - p.x) < this.view.x && Math.abs(e.z - p.z) < this.view.z,
      );
      const e = inView.length ? this.rng.pick(inView) : null;
      const x = e ? e.x : p.x + this.rng.range(-7, 7);
      const z = e ? e.z : p.z + this.rng.range(-6, 6);
      const zone = this.zone("star", x, z, 1.7, 0.45, s.damage);
      zone.fused = s.fused;
      zone.spin = s.meteor ? 1 : 0;
    }
    this.starQueue = this.starQueue.filter((s) => s.t > 0);
    for (const e of this.echoQueue) {
      e.t -= dt;
      if (e.t <= 0) this.release(e.glyph, e.accuracy * 0.8, e.aim, true);
    }
    this.echoQueue = this.echoQueue.filter((e) => e.t > 0);
  }

  /** Dessiner le glyphe attendu brise un sceau, même si le sort est en recharge. */
  private hitSeal(glyph: GlyphId): boolean {
    const p = this.player;
    let any = false;
    for (const e of this.enemies) {
      if (!e.alive || e.seal[0] !== glyph) continue;
      if (e !== this.boss && (Math.abs(e.x - p.x) > this.view.x + 1 || Math.abs(e.z - p.z) > this.view.z + 1)) continue;
      any = true;
      e.seal.shift();
      e.flash = 1;
      this.stats.sealsBroken++;
      const boss = e.def.behaviour === "boss";
      this.events.push({ k: "seal", x: e.x, z: e.z, glyph, left: e.seal.length, boss });
      if (e.seal.length === 0) {
        e.sealTotal = 0;
        if (boss) this.brain?.onSealBroken();
        else {
          e.stun = Math.max(e.stun, 2);
          this.damage(e, e.maxHp * 0.45, SPELLS[glyph].element, 0, 0, 0);
          this.blast(e.x, e.z, 3.5, e.maxHp * 0.12, SPELLS[glyph].element, 8);
        }
      }
    }
    return any;
  }

  zone(kind: ZoneKind, x: number, z: number, r: number, duration: number, damage: number): Zone {
    const zone: Zone = {
      alive: true, kind, x, z, r, t: 0, duration, tick: 0, damage, dx: 0, dz: 1, len: 0, spin: 0, owner: null, fused: false,
    };
    this.zones.push(zone);
    return zone;
  }

  private updateZones(dt: number): void {
    const p = this.player;
    for (const z of this.zones) {
      if (!z.alive) continue;
      z.t += dt;
      const done = z.t >= z.duration;
      switch (z.kind) {
        case "fire":
          z.tick -= dt;
          if (z.tick <= 0) {
            z.tick = 0.4;
            for (const e of this.within(z.x, z.z, z.r)) {
              this.ignite(e, z.damage * 0.5, 1.5);
              this.damage(e, z.damage * 0.4, "fire", 0, 0, 0);
            }
          }
          break;
        case "vortex":
          for (const e of this.within(z.x, z.z, z.r * 1.7)) {
            if (e.def.push === 0) continue;
            const dx = z.x - e.x;
            const dz = z.z - e.z;
            const d = Math.hypot(dx, dz);
            if (d < 0.4) continue;
            const f = 6.5 * (0.35 + 0.65 * Math.min(1, e.def.push)) * dt;
            e.x += (dx / d) * Math.min(d, f) - (dz / d) * f * 0.35;
            e.z += (dz / d) * Math.min(d, f) + (dx / d) * f * 0.35;
          }
          z.tick -= dt;
          if (z.tick <= 0) {
            z.tick = 0.3;
            for (const e of this.within(z.x, z.z, z.r)) {
              this.damage(e, z.damage, "void", 0, 0, 0);
              if (z.fused) this.ignite(e, z.damage, 2);
            }
          }
          if (done) {
            const big = z.damage * (z.fused ? 7 : 3.5);
            this.blast(z.x, z.z, z.r, big, z.fused ? "fire" : "void", 10);
            this.events.push({ k: "explode", x: z.x, z: z.z, r: z.r, color: z.fused ? SPELLS.triangle.color : SPELLS.spiral.color, big: true });
          }
          break;
        case "star":
          if (done) {
            this.blast(z.x, z.z, z.r * (z.fused ? 1.5 : 1), z.damage * (z.fused ? 1.35 : 1), "star", 4);
            this.events.push({ k: "explode", x: z.x, z: z.z, r: z.r, color: SPELLS.star.color, big: false });
            if (z.spin > 0) this.zone("fire", z.x, z.z, 1.6, 2, z.damage * 0.25);
          }
          break;
        case "telegraph":
          if (done) {
            this.events.push({ k: "slam", x: z.x, z: z.z, r: z.r });
            if (Math.hypot(p.x - z.x, p.z - z.z) < z.r + 0.25) this.hurt(z.damage);
          }
          break;
        case "beam": {
          if (z.owner && !z.owner.alive) {
            z.alive = false;
            break;
          }
          if (z.owner) {
            z.x = z.owner.x;
            z.z = z.owner.z;
          }
          const warn = z.tick;
          if (z.t > warn) {
            const a = Math.atan2(z.dx, z.dz) + z.spin * dt;
            z.dx = Math.sin(a);
            z.dz = Math.cos(a);
            const along = (p.x - z.x) * z.dx + (p.z - z.z) * z.dz;
            const side = Math.abs((p.x - z.x) * z.dz - (p.z - z.z) * z.dx);
            if (along > 0 && along < z.len && side < z.r + 0.28) this.hurt(z.damage);
          }
          break;
        }
      }
      if (done) z.alive = false;
    }
  }

  private updateLances(dt: number): void {
    const p = this.player;
    for (const l of this.lances) {
      if (!l.alive) continue;
      l.px = l.x;
      l.pz = l.z;
      l.x += l.dx * 34 * dt;
      l.z += l.dz * 34 * dt;
      l.life -= dt;
      if (l.life <= 0) l.alive = false;
      for (const e of this.within((l.x + l.px) / 2, (l.z + l.pz) / 2, l.width + 0.4)) {
        if (e.lastHit === l.id) continue;
        e.lastHit = l.id;
        this.damage(e, l.damage, "arcane", l.dx, l.dz, 7);
        if (p.fusions.has("thunderlance") && this.rng.chance(0.5)) {
          const o = this.within(e.x, e.z, 4).find((q) => q !== e && q.lastHit !== l.id);
          if (o) {
            this.damage(o, l.damage * 0.6, "storm", 0, 0, 0);
            this.events.push({ k: "chain", points: [{ x: e.x, z: e.z }, { x: o.x, z: o.z }], color: SPELLS.zigzag.color });
          }
        }
        if (p.fusions.has("cometspear")) {
          this.freeze(e, 1.6);
          if (this.rng.chance(0.35)) {
            this.blast(e.x, e.z, 1.9, l.damage * 0.45, "frost", 3);
            this.events.push({ k: "explode", x: e.x, z: e.z, r: 1.9, color: SPELLS.vee.color, big: false });
          }
        }
      }
    }
  }

  private updateBolts(dt: number): void {
    for (const b of this.bolts) {
      if (!b.alive) continue;
      b.px = b.x;
      b.pz = b.z;
      b.life -= dt;
      if (b.life <= 0) {
        b.alive = false;
        continue;
      }
      if (b.target?.alive) {
        // Guidage léger : le trait courbe vers sa cible sans jamais faire demi-tour.
        const want = Math.atan2(b.target.x - b.x, b.target.z - b.z);
        const cur = Math.atan2(b.vx, b.vz);
        const d = Math.atan2(Math.sin(want - cur), Math.cos(want - cur));
        const a = cur + Math.max(-5 * dt, Math.min(5 * dt, d));
        b.vx = Math.sin(a) * 13;
        b.vz = Math.cos(a) * 13;
      }
      b.x += b.vx * dt;
      b.z += b.vz * dt;
      for (const e of this.within(b.x, b.z, 0.25)) {
        const sealedOrShell = e.type === "shell" ? 0.5 : 1;
        this.damage(e, b.damage * sealedOrShell, "bolt", b.vx / 13, b.vz / 13, 2.2);
        b.alive = false;
        break;
      }
    }
  }

  // ───────────────────────────── Monstres ─────────────────────────────

  spawn(type: EnemyId, x: number, z: number, opts: { elite?: boolean; seal?: GlyphId[]; hpMul?: number } = {}): Enemy | null {
    const def = ENEMIES[type];
    const boss = def.behaviour === "boss";
    if (!boss && this.enemies.length >= MAX_ENEMIES) return null;
    const min = this.time / 60;
    const tier = 1 + 0.35 * this.config.tier;
    const growth = boss ? 1 : 1 + 0.42 * min + 0.2 * min * min;
    const giant = this.has("giants") && !boss ? 1.7 : 1;
    const eliteHp = opts.elite ? 9 : 1;
    const hp = def.hp * growth * this.stage.hpScale * tier * giant * eliteHp * (opts.hpMul ?? 1);
    const scale = (opts.elite ? 1.65 : 1) * (giant > 1 ? 1.25 : 1);
    const e: Enemy = {
      alive: true, id: this.nextId++, def, type, x, z, px: x, pz: z,
      yaw: Math.atan2(this.player.x - x, this.player.z - z), hp, maxHp: hp,
      damage: def.damage * this.stage.damageScale * (1 + 0.15 * this.config.tier) * (1 + 0.08 * min) * (opts.elite ? 1.4 : 1),
      scale, radius: def.radius * scale,
      speed: def.speed * (opts.elite ? 0.9 : 1) * this.rng.range(0.9, 1.1) * (1 + 0.02 * min) * (this.has("swift") ? 1.25 : 1) * (giant > 1 ? 0.85 : 1),
      kx: 0, kz: 0, flash: 0, freeze: 0, stun: 0, burn: 0, burnDps: 0, age: 0, phase: this.rng.range(0, 10),
      timer: this.rng.range(1, 3), state: 0, dirX: 0, dirZ: 1, elite: !!opts.elite,
      seal: opts.seal ?? [], sealTotal: opts.seal?.length ?? 0, lastHit: 0,
    };
    this.enemies.push(e);
    if (opts.elite) this.events.push({ k: "elite", x, z });
    return e;
  }

  /** Fait entrer le boss : l'arène se referme autour du joueur. */
  startBoss(): void {
    const p = this.player;
    for (const e of this.enemies) {
      if (!e.alive) continue;
      e.alive = false;
      this.events.push({ k: "splat", x: e.x, z: e.z, r: e.radius * 1.4, color: e.def.color });
    }
    this.compact();
    this.arena = { x: p.x, z: p.z, r: ARENA_RADIUS };
    this.obstacles.clearing = { x: p.x, z: p.z, r: ARENA_RADIUS };
    for (const k of this.pickups) if (k.kind === "xp") k.pull = Math.max(k.pull, 6);
    const boss = this.spawn(this.stage.boss, p.x, p.z - 8.5)!;
    this.boss = boss;
    this.brain = new BossBrain(this, boss);
    this.events.push({ k: "bossIn", type: boss.type, x: boss.x, z: boss.z });
  }

  private updateEnemies(dt: number): void {
    const p = this.player;
    for (const e of this.enemies) {
      if (!e.alive) continue;
      e.px = e.x;
      e.pz = e.z;
      e.age += dt;
      e.flash = Math.max(0, e.flash - dt * 6);
      if (e.burn > 0) {
        e.burn -= dt;
        e.state = e.state | 0;
        const tick = Math.floor((e.burn + dt) * 2.5) !== Math.floor(e.burn * 2.5);
        if (tick) this.damage(e, e.burnDps * 0.4, "fire", 0, 0, 0);
        if (!e.alive) continue;
      }
      const boss = e.def.behaviour === "boss";
      let slow = 1;
      if (e.freeze > 0) {
        e.freeze -= dt;
        slow = e.elite || boss ? 0.6 : 0;
      }
      if (e.stun > 0) {
        e.stun -= dt;
        slow = 0;
      }
      // La phase d'animation s'arrête quand le monstre est gelé ou étourdi.
      e.phase += dt * slow;
      const dx = p.x - e.x;
      const dz = p.z - e.z;
      const d = Math.hypot(dx, dz) || 1e-4;
      if (!boss) {
        this.think(e, dt, slow, dx / d, dz / d, d);
        if (!e.alive) continue;
        // Trop loin : le monstre réapparaît devant le joueur plutôt que d'être perdu.
        if (d > this.view.x + 14 && !this.arena) {
          const spot = this.spawner.edgePoint();
          e.x = e.px = spot.x;
          e.z = e.pz = spot.z;
          continue;
        }
      }
      e.x += e.kx * dt;
      e.z += e.kz * dt;
      const f = Math.exp(-7 * dt);
      e.kx *= f;
      e.kz *= f;
      if (!boss) {
        this.separate(e);
        if (!e.def.flying) this.obstacles.collide(e, e.radius * 0.7);
      }
      const reach = e.radius + 0.36;
      const ndx = p.x - e.x;
      const ndz = p.z - e.z;
      if (e.stun <= 0 && (e.freeze <= 0 || boss) && e.age > 0.4 && ndx * ndx + ndz * ndz < reach * reach) {
        const blocked = p.shield > 0;
        if (this.hurt(e.damage) && blocked && p.fusions.has("infernoring")) this.ignite(e, e.maxHp * 0.1 + 20, 3);
      }
    }
  }

  private think(e: Enemy, dt: number, slow: number, nx: number, nz: number, d: number): void {
    const v = e.speed * slow * dt;
    let tx = nx;
    let tz = nz;
    switch (e.def.behaviour) {
      case "weave": {
        const s = Math.sin(e.phase * 3) * 0.9;
        tx = nx - nz * s;
        tz = nz + nx * s;
        break;
      }
      case "ranged": {
        if (slow > 0) e.timer -= dt;
        if (d < 5) {
          tx = -nx;
          tz = -nz;
        } else if (d < 8.5) {
          tx = -nz * 0.6;
          tz = nx * 0.6;
        }
        if (e.timer <= 0 && d < 12) {
          e.timer = this.rng.range(2.6, 3.6);
          e.state = 0.35;
          const n = e.elite ? 5 : 1;
          for (let i = 0; i < n; i++) {
            const a = Math.atan2(nx, nz) + (i - (n - 1) / 2) * 0.28;
            this.shoot(e.x, e.z, a, 5.2, e.damage, 0.24, 0xe08bff);
          }
          this.events.push({ k: "shoot", x: e.x, z: e.z });
        }
        e.state = Math.max(0, e.state - dt);
        break;
      }
      case "bomber": {
        if (e.state > 0) {
          e.state += dt;
          tx = tz = 0;
          if (e.state > 0.85) {
            this.events.push({ k: "explode", x: e.x, z: e.z, r: 2.4 * e.scale, color: 0xff8a2a, big: true });
            if (d < 2.4 * e.scale) this.hurt(e.damage);
            for (const o of this.within(e.x, e.z, 2.4 * e.scale)) if (o !== e) this.damage(o, 40 + o.maxHp * 0.15, "fire", 0, 0, 0);
            this.kill(e, false);
            return;
          }
        } else if (d < 1.7 * e.scale && slow > 0) e.state = 0.01;
        break;
      }
      case "charge": {
        if (slow > 0) e.timer -= dt;
        if (e.state === 0 && e.timer <= 0 && d < 9) {
          e.state = 1;
          e.timer = 0.75;
          e.dirX = nx;
          e.dirZ = nz;
        } else if (e.state === 1) {
          tx = tz = 0;
          if (e.timer > 0.25) {
            e.dirX = nx;
            e.dirZ = nz;
          }
          if (e.timer <= 0) {
            e.state = 2;
            e.timer = 0.75;
          }
        } else if (e.state === 2) {
          e.x += e.dirX * 12.5 * slow * dt;
          e.z += e.dirZ * 12.5 * slow * dt;
          tx = tz = 0;
          if (e.timer <= 0) {
            e.state = 0;
            e.timer = this.rng.range(1.8, 3);
          }
        }
        break;
      }
      default:
        break;
    }
    e.x += tx * v;
    e.z += tz * v;
    if (slow > 0) {
      const fx = e.state > 0 && e.def.behaviour === "charge" ? e.dirX : e.def.behaviour === "ranged" || (tx === 0 && tz === 0) ? nx : tx;
      const fz = e.state > 0 && e.def.behaviour === "charge" ? e.dirZ : e.def.behaviour === "ranged" || (tx === 0 && tz === 0) ? nz : tz;
      const want = Math.atan2(fx, fz);
      const diff = Math.atan2(Math.sin(want - e.yaw), Math.cos(want - e.yaw));
      e.yaw += diff * Math.min(1, 10 * dt);
    }
  }

  shoot(x: number, z: number, angle: number, speed: number, damage: number, r: number, color: number, curve = 0, accel = 0, life = 6): void {
    if (this.bullets.length > 520) return;
    this.bullets.push({
      alive: true, x, z, px: x, pz: z, vx: Math.sin(angle) * speed, vz: Math.cos(angle) * speed, r, damage, life, curve, accel, color,
    });
  }

  private updateBullets(dt: number): void {
    const p = this.player;
    for (const b of this.bullets) {
      if (!b.alive) continue;
      b.px = b.x;
      b.pz = b.z;
      b.life -= dt;
      if (b.curve !== 0) {
        const c = Math.cos(b.curve * dt);
        const s = Math.sin(b.curve * dt);
        const vx = b.vx * c - b.vz * s;
        b.vz = b.vx * s + b.vz * c;
        b.vx = vx;
      }
      if (b.accel !== 0) {
        const k = 1 + b.accel * dt;
        b.vx *= k;
        b.vz *= k;
      }
      b.x += b.vx * dt;
      b.z += b.vz * dt;
      const a = this.arena;
      if (b.life <= 0 || (a && Math.hypot(b.x - a.x, b.z - a.z) > a.r)) {
        b.alive = false;
        continue;
      }
      const dx = b.x - p.x;
      const dz = b.z - p.z;
      const reach = b.r + (p.shield > 0 ? 0.9 : 0.24);
      if (dx * dx + dz * dz < reach * reach && p.dash <= 0) {
        if (this.hurt(b.damage)) b.alive = false;
      }
    }
  }

  clearBullets(x: number, z: number, r: number): void {
    for (const b of this.bullets) if (Math.hypot(b.x - x, b.z - z) < r) b.alive = false;
  }

  /** Dégâts au joueur. Renvoie true si le coup a porté (ou a été absorbé). */
  hurt(amount: number): boolean {
    const p = this.player;
    if (p.invuln > 0 || p.dash > 0 || this.phase !== "play") return false;
    if (p.shield > 0) {
      p.shield--;
      if (p.shield === 0) p.shieldTime = 0;
      p.invuln = 0.45;
      this.events.push({ k: "block", x: p.x, z: p.z });
      this.blast(p.x, p.z, 1.9, 6, "ward", 7);
      return true;
    }
    const reduced = Math.max(1, amount * (1 - 0.08 * this.passive("armor")) * (1 - 0.02 * this.config.bonuses.armor));
    p.hp -= reduced;
    p.invuln = 0.65;
    this.events.push({ k: "hurt", amount: reduced, x: p.x, z: p.z });
    if (p.hp <= 0) {
      if (this.revives > 0) {
        this.revives--;
        p.hp = p.maxHp * 0.5;
        p.invuln = 2.5;
        this.clearBullets(p.x, p.z, 99);
        this.blast(p.x, p.z, 6, 80 * this.power, "life", 14);
        this.events.push({ k: "revive" });
      } else {
        p.hp = 0;
        this.phase = "dead";
        this.events.push({ k: "dead" });
      }
    }
    return true;
  }

  heal(amount: number): void {
    const p = this.player;
    const before = p.hp;
    p.hp = Math.min(p.maxHp, p.hp + amount);
    if (p.hp - before >= 1) this.events.push({ k: "heal", amount: p.hp - before });
  }

  ignite(e: Enemy, dps: number, time: number): void {
    if (dps >= e.burnDps || e.burn <= 0) e.burnDps = dps;
    e.burn = Math.max(e.burn, time);
    if (e.freeze > 0) e.freeze *= 0.5;
  }

  freeze(e: Enemy, time: number): void {
    e.freeze = Math.max(e.freeze, e.def.behaviour === "boss" ? time * 0.4 : time);
  }

  blast(x: number, z: number, r: number, dmg: number, element: Element, push: number): void {
    for (const e of this.within(x, z, r)) {
      const dx = e.x - x;
      const dz = e.z - z;
      const d = Math.hypot(dx, dz) || 1;
      this.damage(e, dmg, element, dx / d, dz / d, push);
    }
  }

  damage(e: Enemy, amount: number, element: Element | "bolt", nx: number, nz: number, push: number): void {
    if (!e.alive || e.age < 0.05) return;
    const crit = this.rng.chance(this.critChance);
    let dmg = amount * (crit ? 2 : 1);
    if (e.seal.length > 0) dmg *= e.def.behaviour === "boss" ? 0 : 0.12;
    else if (e.def.behaviour === "boss" && this.brain?.staggered) dmg *= 1.6;
    // Un boss ne saute jamais une phase : ses points de vie s'arrêtent au seuil jusqu'au sceau suivant.
    if (e === this.boss && this.brain) dmg = Math.min(dmg, Math.max(0, e.hp - this.brain.floor));
    e.hp -= dmg;
    e.flash = Math.min(1, e.flash + (dmg > 0 ? 0.8 : 0.25));
    if (push > 0 && e.def.push > 0) {
      const k = push * e.def.push * (e.elite ? 0.25 : 1);
      e.kx += nx * k;
      e.kz += nz * k;
    }
    this.stats.damage += Math.min(dmg, Math.max(0, e.hp + dmg));
    this.events.push({ k: "hit", x: e.x, z: e.z, amount: dmg, crit, element });
    if (e.hp <= 0) {
      if (e.def.behaviour === "boss") this.bossDown(e);
      else this.kill(e, true);
    }
  }

  private kill(e: Enemy, reward: boolean): void {
    if (!e.alive) return;
    e.alive = false;
    this.events.push({ k: "kill", x: e.x, z: e.z, type: e.type, scale: e.scale, elite: e.elite });
    if (e.type === "splitter")
      for (let i = 0; i < 3; i++) {
        const a = (i / 3) * Math.PI * 2 + e.phase;
        const m = this.spawn("mite", e.x + Math.sin(a) * 0.5, e.z + Math.cos(a) * 0.5);
        if (m) {
          m.kx = Math.sin(a) * 6;
          m.kz = Math.cos(a) * 6;
        }
      }
    if (!reward) return;
    this.stats.kills++;
    this.stats.killsBy[e.type] = (this.stats.killsBy[e.type] ?? 0) + 1;
    if (e.elite) {
      this.stats.elites++;
      this.drop("chest", e.x, e.z, 1);
      return;
    }
    this.drop("xp", e.x, e.z, e.def.xp);
    const luck = this.rng.next();
    const bounty = this.has("bounty") ? 2 : 1;
    if (luck < 0.004) this.drop("heart", e.x, e.z, 22);
    else if (luck < 0.0062) this.drop("magnet", e.x, e.z, 1);
    else if (luck < 0.0082) this.drop("bomb", e.x, e.z, 1);
    else if (luck < 0.0082 + 0.05 * bounty) this.drop("ink", e.x, e.z, 1 + this.rng.int(3));
  }

  private bossDown(e: Enemy): void {
    e.alive = false;
    this.boss = null;
    this.brain = null;
    this.bossDefeated = true;
    for (const b of this.bullets) b.alive = false;
    for (const z of this.zones) if (z.kind === "beam" || z.kind === "telegraph") z.alive = false;
    for (const o of this.enemies) if (o.alive) this.kill(o, true);
    this.stats.kills++;
    this.stats.killsBy[e.type] = (this.stats.killsBy[e.type] ?? 0) + 1;
    this.events.push({ k: "bossDown", type: e.type, x: e.x, z: e.z });
    this.stats.ink += Math.round(120 * this.inkMul);
    this.phase = "won";
  }

  /** Après la victoire, le joueur peut continuer : les vagues reprennent, de plus en plus fortes. */
  continueEndless(): void {
    if (this.phase !== "won") return;
    this.phase = "play";
    this.endless = true;
    this.arena = null;
    this.obstacles.clearing = null;
    this.player.hp = this.player.maxHp;
    this.player.invuln = 2;
    this.spawner.beginEndless();
  }

  get inkMul(): number {
    return (
      this.stage.inkScale * (1 + 0.3 * this.config.tier) * (1 + 0.08 * this.config.bonuses.greed) *
      (this.has("bounty") ? 1.5 : 1) * (1 + 0.15 * this.config.modifiers.length)
    );
  }

  /** Encre gagnée si la partie s'arrêtait maintenant. */
  get inkTotal(): number {
    return Math.round(this.stats.ink + (this.time / 60) * 9 * this.inkMul + this.stats.kills * 0.05 * this.inkMul);
  }

  // ───────────────────────────── Objets et niveaux ─────────────────────────────

  drop(kind: PickupKind, x: number, z: number, value: number): void {
    if (kind === "xp" && this.pickups.length > 420) {
      // Trop de gemmes au sol : on fond la nouvelle dans une gemme existante.
      const k = this.pickups.find((q) => q.kind === "xp" && q.alive);
      if (k) {
        k.value += value;
        return;
      }
    }
    this.pickups.push({ alive: true, kind, x, z, px: x, pz: z, value, pull: 0, age: 0 });
  }

  private updatePickups(dt: number): void {
    const p = this.player;
    const reach = 1.9 * (1 + 0.4 * this.passive("magnet") + 0.12 * this.config.bonuses.magnet);
    for (const k of this.pickups) {
      if (!k.alive) continue;
      k.px = k.x;
      k.pz = k.z;
      k.age += dt;
      const dx = p.x - k.x;
      const dz = p.z - k.z;
      const d = Math.hypot(dx, dz);
      if (k.pull === 0 && d < reach && k.age > 0.25) k.pull = 3;
      if (k.pull > 0) {
        k.pull += 38 * dt;
        const s = Math.min(d, k.pull * dt);
        if (d > 0) {
          k.x += (dx / d) * s;
          k.z += (dz / d) * s;
        }
      }
      if (d < 0.7) {
        k.alive = false;
        this.collect(k);
      }
    }
  }

  private collect(k: Pickup): void {
    const p = this.player;
    this.events.push({ k: "pickup", kind: k.kind, x: k.x, z: k.z, value: k.value });
    switch (k.kind) {
      case "xp":
        this.gainXp(k.value);
        break;
      case "heart":
        this.heal(k.value);
        break;
      case "magnet":
        for (const o of this.pickups) if (o.alive && (o.kind === "xp" || o.kind === "ink")) o.pull = Math.max(o.pull, 8);
        break;
      case "bomb":
        this.events.push({ k: "explode", x: p.x, z: p.z, r: 11, color: 0xffffff, big: true });
        for (const e of this.within(p.x, p.z, 13)) this.damage(e, 60 + e.maxHp * (e.elite || e.def.behaviour === "boss" ? 0.05 : 0.7), "arcane", 0, 0, 0);
        break;
      case "ink":
        this.stats.ink += Math.round(k.value * this.inkMul);
        break;
      case "chest":
        this.chestQueue++;
        this.stats.ink += Math.round(8 * this.inkMul);
        this.events.push({ k: "chest", x: k.x, z: k.z });
        break;
    }
  }

  gainXp(v: number): void {
    const p = this.player;
    p.xp += v * (1 + 0.04 * this.config.bonuses.wisdom);
    while (p.xp >= p.need) {
      p.xp -= p.need;
      p.level++;
      p.need = xpNeed(p.level);
      this.pendingLevels++;
      this.events.push({ k: "levelup", level: p.level });
    }
  }

  private openCards(): void {
    this.cards = this.rollCards();
    this.phase = "levelup";
  }

  /** Nombre de choix encore en attente (niveaux et coffres). */
  get pendingChoices(): number {
    return this.pendingLevels + this.chestQueue;
  }

  /** Niveaux en attente, hors coffres : le titre de l'écran de cartes en dépend. */
  get pendingLevelsCount(): number {
    return this.chestQueue > 0 ? 0 : this.pendingLevels;
  }

  rollCards(): Card[] {
    const p = this.player;
    const pool: { card: Card; w: number }[] = [];
    for (const f of FUSION_IDS) {
      const [a, b] = FUSIONS[f];
      if (!p.fusions.has(f) && (p.spells[a] ?? 0) >= FUSION_LEVEL && (p.spells[b] ?? 0) >= FUSION_LEVEL)
        pool.push({ card: { kind: "fusion", fusion: f }, w: 40 });
    }
    for (const g of GLYPHS) {
      const level = p.spells[g] ?? 0;
      if (level === 0) {
        if (this.config.pool.includes(g)) pool.push({ card: { kind: "learn", glyph: g }, w: 13 });
      } else if (level < MAX_SPELL_LEVEL) pool.push({ card: { kind: "spell", glyph: g, level: level + 1 }, w: 11 });
    }
    for (const id of PASSIVE_IDS) {
      const level = this.passive(id);
      if (level < PASSIVES[id].max) pool.push({ card: { kind: "passive", passive: id, level: level + 1 }, w: PASSIVES[id].weight * 0.75 });
    }
    const out: Card[] = [];
    while (out.length < 3 && pool.length > 0) {
      const i = this.rng.weighted(pool.map((q) => q.w));
      out.push(pool[i]!.card);
      pool.splice(i, 1);
    }
    if (out.length < 3) out.push({ kind: "heal" });
    if (out.length < 3) out.push({ kind: "ink" });
    return out;
  }

  reroll(): boolean {
    if (this.phase !== "levelup" || this.rerolls <= 0) return false;
    this.rerolls--;
    this.cards = this.rollCards();
    return true;
  }

  choose(index: number): boolean {
    const card = this.cards[index];
    if (this.phase !== "levelup" || !card) return false;
    this.apply(card);
    if (this.chestQueue > 0) this.chestQueue--;
    else this.pendingLevels--;
    this.player.invuln = Math.max(this.player.invuln, 0.8);
    this.cards = [];
    this.phase = "play";
    return true;
  }

  apply(card: Card): void {
    const p = this.player;
    switch (card.kind) {
      case "learn":
        p.spells[card.glyph] = 1;
        break;
      case "spell":
        p.spells[card.glyph] = card.level;
        break;
      case "fusion":
        p.fusions.add(card.fusion);
        break;
      case "passive":
        p.passives[card.passive] = card.level;
        if (card.passive === "vitality") {
          p.maxHp += 20;
          this.heal(30);
        }
        break;
      case "heal":
        this.heal(p.maxHp * 0.3);
        break;
      case "ink":
        this.stats.ink += Math.round(20 * this.inkMul);
        break;
    }
  }

  hasFusion(f: FusionId): boolean {
    return this.player.fusions.has(f);
  }

  // ───────────────────────────── Espace ─────────────────────────────

  private key(cx: number, cz: number): number {
    return (cx + 32768) * 65536 + (cz + 32768);
  }

  private buildGrid(): void {
    for (const c of this.grid.values()) {
      c.length = 0;
      this.cellPool.push(c);
    }
    this.grid.clear();
    for (const e of this.enemies) {
      if (!e.alive) continue;
      const k = this.key(Math.floor(e.x / GRID), Math.floor(e.z / GRID));
      let c = this.grid.get(k);
      if (!c) {
        c = this.cellPool.pop() ?? [];
        this.grid.set(k, c);
      }
      c.push(e);
    }
  }

  /** Monstres dont le corps touche le disque donné. */
  within(x: number, z: number, r: number): Enemy[] {
    const out: Enemy[] = [];
    const m = r + 1.4;
    const x0 = Math.floor((x - m) / GRID);
    const x1 = Math.floor((x + m) / GRID);
    const z0 = Math.floor((z - m) / GRID);
    const z1 = Math.floor((z + m) / GRID);
    for (let i = x0; i <= x1; i++)
      for (let j = z0; j <= z1; j++) {
        const c = this.grid.get(this.key(i, j));
        if (!c) continue;
        for (const e of c) {
          if (!e.alive || e === this.boss) continue;
          const reach = r + e.radius;
          if ((e.x - x) ** 2 + (e.z - z) ** 2 < reach * reach) out.push(e);
        }
      }
    const b = this.boss;
    if (b?.alive && (b.x - x) ** 2 + (b.z - z) ** 2 < (r + b.radius) ** 2) out.push(b);
    return out;
  }

  nearest(x: number, z: number, range: number): Enemy | null {
    let best: Enemy | null = null;
    let bd = range;
    for (const e of this.enemies) {
      if (!e.alive) continue;
      const d = Math.hypot(e.x - x, e.z - z) - e.radius + (e.seal.length > 0 ? 6 : 0);
      if (d < bd) {
        bd = d;
        best = e;
      }
    }
    return best;
  }

  private separate(e: Enemy): void {
    const cx = Math.floor(e.x / GRID);
    const cz = Math.floor(e.z / GRID);
    let n = 0;
    for (let i = cx - 1; i <= cx + 1; i++)
      for (let j = cz - 1; j <= cz + 1; j++) {
        const c = this.grid.get(this.key(i, j));
        if (!c) continue;
        for (const o of c) {
          if (o === e || !o.alive) continue;
          const dx = e.x - o.x;
          const dz = e.z - o.z;
          const min = (e.radius + o.radius) * 0.9;
          const d2 = dx * dx + dz * dz;
          if (d2 >= min * min || d2 < 1e-6) continue;
          const d = Math.sqrt(d2);
          const w = o.radius / (e.radius + o.radius);
          const s = ((min - d) / d) * 0.35 * w;
          e.x += dx * s;
          e.z += dz * s;
          if (++n > 7) return;
        }
      }
  }

  private compact(): void {
    sweep(this.enemies);
    sweep(this.bullets);
    sweep(this.bolts);
    sweep(this.lances);
    sweep(this.zones);
    sweep(this.pickups);
  }
}

function sweep<T extends { alive: boolean }>(list: T[]): void {
  let n = 0;
  for (let i = 0; i < list.length; i++) {
    const o = list[i]!;
    if (o.alive) list[n++] = o;
  }
  list.length = n;
}

export function xpNeed(level: number): number {
  return Math.round(4 + level * 4.2 + Math.pow(level, 1.75) * 0.9);
}
