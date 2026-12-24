/** Simulation d'une partie : aucun rendu ici, seulement l'état et une file d'événements. */
import { ENEMIES, ROSTER, type EnemyDef, type EnemyId } from "../data/enemies";
import { PERKS, type PerkId } from "../data/perks";
import type { MissionDef, UseKind } from "../data/missions";
import { WEAPONS, levelled, type WeaponDef, type WeaponId } from "../data/weapons";
import { Level, type BoxTuple, type DoorDef } from "./collide";
import { Mission, stepDoors, type Spot } from "./mission";
import { Nav } from "./nav";
import { Rng } from "./rng";
import { cover, follow, look, seek, wake, wander } from "./senses";

export const DT = 1 / 60;
export const EYE = 1.62;
const GRAVITY = 17;

export interface LevelData { half: [number, number]; boxes: BoxTuple[]; barrels: [number, number, number][]; sun: number[]; skyRotation: number; lamps: number[][];
  /** Repères nommés [x, z, lacet] ; portes ; hauteur de plafond (0 = ciel ouvert). */
  spots: Record<string, readonly number[]>; doors: DoorDef[]; roof: number }
export interface Input { mx: number; mz: number; yaw: number; pitch: number; fire: boolean; aim: boolean; sprint: boolean; jump: boolean; crouch: boolean; use: boolean; melee: boolean }
export interface RunConfig {
  mode: "mission" | "endless";
  mission: MissionDef | null;
  /** Rang de difficulté : 1 pour la première mission. */
  tier: number;
  seed: number;
  main: WeaponId;
  side: WeaponId;
  levels: Partial<Record<WeaponId, number>>;
  bonusHp: number;
  bonusGrenades: number;
  bonusArmor: number;
}
export interface Gun { def: WeaponDef; ammo: number; reserve: number; cool: number; reload: number }
export type EnemyState = "spawn" | "move" | "aim" | "fire" | "melee" | "cover" | "dead";
export interface Enemy {
  id: number; def: EnemyDef; x: number; y: number; z: number; vx: number; vz: number; yaw: number;
  hp: number; max: number; state: EnemyState; t: number; shots: number; cool: number; flinch: number; strafe: number; strafeT: number;
  dmg: number; seen: boolean; alt: number; phase: number; stun: number; headHit: boolean; lost: number; dirX: number; dirZ: number;
  /** Conscience : au calme, en recherche ou au combat ; `alert` monte de 0 à 1. Un chasseur sait toujours où est le joueur. */
  mind: "calm" | "search" | "fight"; alert: number; hunter: boolean; crouch: number;
  home: Spot; route: Spot[] | null; leg: number; path: { x: number; z: number }[] | null; step: number; wait: number; gx: number; gz: number;
}
export interface Shot { x: number; y: number; z: number; vx: number; vy: number; vz: number; life: number; dmg: number; from: number; rocket: boolean; passed: boolean }
export interface Grenade { x: number; y: number; z: number; vx: number; vy: number; vz: number; t: number }
export interface Pickup { kind: "health" | "ammo" | "grenade"; x: number; z: number; y: number; t: number }
export interface Barrel { x: number; y: number; z: number; hp: number; dead: boolean }

export type Event =
  | { k: "shot"; weapon: WeaponId; hits: { x: number; y: number; z: number; nx: number; ny: number; nz: number; robot: boolean }[]; last: boolean }
  | { k: "empty" } | { k: "reload"; time: number } | { k: "reloaded" } | { k: "swap" }
  | { k: "hit"; head: boolean; kill: boolean; dmg: number; x: number; y: number; z: number; crit: boolean; id: number; dx: number; dz: number; push: number }
  | { k: "kill"; id: number; type: EnemyId; head: boolean; score: number; x: number; y: number; z: number; streak: number; dx: number; dz: number }
  | { k: "enemyShot"; id: number; type: EnemyId; x: number; y: number; z: number } | { k: "warn"; id: number }
  | { k: "swipe"; id: number } | { k: "spawn"; id: number; x: number; y: number; z: number }
  | { k: "spark"; x: number; y: number; z: number } | { k: "whiz"; x: number; y: number; z: number }
  | { k: "hurt"; dmg: number; dir: number } | { k: "boom"; x: number; y: number; z: number; r: number } | { k: "throw" } | { k: "bounce"; x: number; y: number; z: number }
  | { k: "arc"; pts: [number, number, number][] }
  | { k: "wave"; n: number; boss: boolean } | { k: "clear"; n: number } | { k: "perks" } | { k: "boss" } | { k: "bossPhase"; n: number }
  | { k: "pickup"; kind: Pickup["kind"] } | { k: "step"; sprint: boolean } | { k: "jump" } | { k: "land"; v: number } | { k: "slide" }
  | { k: "melee"; hit: boolean } | { k: "shell"; n: number } | { k: "suspect"; id: number } | { k: "spotted"; id: number } | { k: "alarm" } | { k: "goal"; n: number } | { k: "goalDone"; n: number }
  | { k: "cache"; n: number } | { k: "freed"; n: number } | { k: "used"; what: UseKind; x: number; z: number } | { k: "door"; x: number; z: number; open: boolean } | { k: "unlock"; x: number; z: number } | { k: "friendly"; id: number; x: number; y: number; z: number } | { k: "fail"; why: "time" }
  | { k: "dead" } | { k: "win" } | { k: "streak"; n: number };

export class World {
  readonly level: Level;
  readonly nav: Nav;
  /** Passages assez larges pour le colosse : il ne se faufile pas par les portes. */
  private wide: Nav | null = null;
  readonly rng: Rng;
  readonly events: Event[] = [];
  readonly enemies: Enemy[] = [];
  readonly shots: Shot[] = [];
  readonly grenades: Grenade[] = [];
  readonly pickups: Pickup[] = [];
  readonly barrels: Barrel[];
  readonly perks = new Map<PerkId, number>();
  readonly p = { x: 0, y: 0, z: 0, vx: 0, vy: 0, vz: 0, yaw: 0, pitch: 0, hp: 100, max: 100, armor: 0, ground: true, crouch: 0, sprint: false, slide: 0, slideCool: 0, aim: 0, bob: 0, hurt: 99, bloom: 0, kp: 0, ky: 0 };
  /** Recul visé : les balles suivent la caméra, il faut donc retenir l'arme. */
  private kick = { p: 0, y: 0, n: 0, t: 9 };
  readonly guns: Gun[];
  slot = 0;
  swapT = 0;
  grenadeCount: number;
  grenadeCool = 0;
  time = 0;
  phase: "play" | "perks" | "dead" | "won" = "play";
  wave = 0;
  breakT = 2.2;
  toSpawn: EnemyId[] = [];
  waveTotal = 0;
  waveKilled = 0;
  private spawnT = 0;
  score = 0;
  scrap = 0;
  kills = 0;
  heads = 0;
  fired = 0;
  landed = 0;
  streak = 0;
  streakT = 0;
  best = 0;
  boss: Enemy | null = null;
  offers: PerkId[] = [];
  rerolls = 1;
  revived = false;
  private nextId = 1;
  private floodT = 0;
  private stepT = 0;
  private wasFire = false;
  private wasJump = false;
  private buffered = 0;
  private queue = 0;
  private d = { x: 0, z: 0 };

  readonly mission: Mission | null = null;
  meleeT = 0;
  /** Visibilité du joueur selon l'ambiance, et vigilance des robots. */
  light = 1;
  failed: "time" | null = null;

  constructor(readonly config: RunConfig, readonly data: LevelData, shared?: { level: Level; nav: Nav }) {
    this.level = shared?.level ?? new Level(data.boxes, data.half[0], data.half[1], data.doors);
    this.level.resetDoors(config.mode === "endless");
    this.nav = shared?.nav ?? new Nav(this.level);
    this.nav.lock(this.level.doors);
    this.rng = new Rng(config.seed);
    this.barrels = data.barrels.map(([x, y, z]) => ({ x, y, z, hp: 20, dead: false }));
    const gun = (id: WeaponId): Gun => {
      const def = levelled(WEAPONS[id], config.levels[id] ?? 1);
      return { def, ammo: def.mag, reserve: def.reserve * def.mag, cool: 0, reload: 0 };
    };
    this.guns = [gun(config.main), gun(config.side)];
    this.p.max = this.p.hp = 100 + config.bonusHp;
    this.p.armor = config.bonusArmor;
    this.grenadeCount = 2 + config.bonusGrenades;
    const s = this.spot(config.mission?.start ?? "start");
    this.p.x = s.x; this.p.z = s.z; this.p.yaw = s.yaw;
    this.nav.flood(this.p.x, this.p.z);
    if (config.mission) {
      this.light = { night: 0.68, storm: 0.75, ember: 0.88, alert: 0.85, under: 0.9 }[config.mission.mood as string] ?? 1;
      this.mission = new Mission(this, config.mission);
      this.waveTotal = this.enemies.length + this.toSpawn.length;
    }
  }

  lvl(p: PerkId): number { return this.perks.get(p) ?? 0; }
  get gun(): Gun { return this.guns[this.slot]!; }
  /** Vigilance : les premières missions pardonnent davantage. */
  get wary(): number { return Math.min(1.5, 0.75 + this.config.tier * 0.06); }
  spot(name: string): Spot { const s = this.data.spots[name] ?? this.data.spots[name.replace(/_(use|cache|hostage)$/, "")] ?? this.data.spots["start"] ?? [10, 12, 1.05]; return { x: s[0]!, z: s[1]!, yaw: s[2] ?? 0 }; }
  get difficulty(): number { return this.config.mode === "endless" ? 1 + (this.wave - 1) * 0.115 : 1 + (this.config.tier - 1) * 0.12; }
  /** Dégâts des robots : doux au premier contrat, sévères ensuite. */
  get threat(): number { return Math.min(1.9, this.config.mode === "endless" ? 0.55 + 0.055 * (this.wave - 1) : 0.5 + 0.068 * (this.config.tier - 1)); }
  /** Nombre de robots autorisés à tirer en même temps. */
  get shooters(): number { return Math.min(5, 2 + Math.floor((this.config.mode === "endless" ? this.wave : this.config.tier) / 3)); }
  magOf(g: Gun): number { return Math.round(g.def.mag * (1 + 0.25 * this.lvl("mag"))); }
  get alive(): number { let n = 0; for (const e of this.enemies) if (e.state !== "dead") n++; return n; }
  get remaining(): number { return this.waveTotal - this.waveKilled; }

  // ───────────── Boucle ─────────────
  step(inp: Input): void {
    if (this.phase !== "play") return;
    this.time += DT;
    this.player(inp);
    this.weapon(inp);
    this.strike(inp);
    if ((this.floodT -= DT) <= 0) { this.floodT = 0.25; this.nav.flood(this.p.x, this.p.z); if (this.boss) (this.wide ??= new Nav(this.level, 1.6)).flood(this.p.x, this.p.z); }
    for (const e of this.enemies) this.enemy(e);
    this.moveShots();
    this.moveGrenades();
    this.items();
    stepDoors(this);
    if (this.mission) { this.pump(6 + this.config.tier * 0.5); this.mission.step(inp); }
    else this.waves_();
    if (this.streakT > 0 && (this.streakT -= DT) <= 0) this.streak = 0;
    let n = 0; let wrecks = -8;
    for (const e of this.enemies) if (e.state === "dead") wrecks++;
    // Les épaves restent au sol un moment ; les plus anciennes s'effacent d'abord.
    for (const e of this.enemies) if (e.state !== "dead" || (e.t < 14 && !(wrecks > 0 && e.t > 5 && wrecks-- > 0))) this.enemies[n++] = e;
    this.enemies.length = n;
  }

  private player(i: Input): void {
    const p = this.p;
    p.yaw = i.yaw;
    p.pitch = i.pitch;
    const fwd = i.mz < -0.3;
    const wantSprint = i.sprint && fwd && !i.aim && !i.fire && this.gun.reload <= 0;
    p.sprint = wantSprint && p.crouch < 0.5;
    p.slideCool -= DT;
    if (i.crouch && p.sprint && p.ground && p.slide <= 0 && p.slideCool <= 0) {
      p.slide = 0.65; p.slideCool = 1.1;
      const s = Math.hypot(p.vx, p.vz) || 1;
      const k = 10.2 / s;
      p.vx *= k; p.vz *= k;
      this.events.push({ k: "slide" });
    }
    const low = i.crouch || p.slide > 0;
    p.crouch += ((low ? 1 : 0) - p.crouch) * Math.min(1, DT * 13);
    p.aim += ((i.aim && !p.sprint && this.swapT <= 0 && this.gun.reload <= 0 ? 1 : 0) - p.aim) * Math.min(1, DT * 15);
    const len = Math.max(1, Math.hypot(i.mx, i.mz));
    const s = Math.sin(p.yaw);
    const c = Math.cos(p.yaw);
    let speed = 5.1 * this.gun.def.move * (1 + 0.08 * this.lvl("speed"));
    if (p.sprint) speed *= 1.48;
    if (p.crouch > 0.5) speed *= 0.55;
    speed *= 1 - 0.38 * p.aim;
    const tx = ((i.mx * c + i.mz * s) / len) * speed;
    const tz = ((-i.mx * s + i.mz * c) / len) * speed;
    if (p.slide > 0) { p.slide -= DT; p.vx *= 1 - DT * 1.5; p.vz *= 1 - DT * 1.5; }
    else {
      // Appuis : on lance le corps un peu moins vite qu'on ne l'arrête.
      const a = Math.min(1, DT * (p.ground ? (tx * p.vx + tz * p.vz > p.vx * p.vx + p.vz * p.vz ? 9.5 : 13) : 2.2));
      p.vx += (tx - p.vx) * a;
      p.vz += (tz - p.vz) * a;
    }
    this.buffered = i.jump && !this.wasJump ? 0.13 : this.buffered - DT;
    this.wasJump = i.jump;
    if (this.buffered > 0 && p.ground) { p.vy = 5.9; p.ground = false; this.buffered = 0; p.slide = 0; this.events.push({ k: "jump" }); }
    const h = 1.75 - 0.6 * p.crouch;
    // Une forte poussée est découpée en petits pas : on ne traverse jamais un mur.
    const cuts = Math.min(6, 1 + Math.floor(Math.hypot(p.vx, p.vz) * DT / 0.13));
    for (let q = 0; q < cuts; q++) { p.x += p.vx * DT / cuts; p.z += p.vz * DT / cuts; this.level.push(p, p.y, 0.34, h, p.ground ? 0.5 : 0.25); }
    const ex = this.level.halfX - 0.36;
    const ez = this.level.halfZ - 0.36;
    p.x = Math.max(-ex, Math.min(ex, p.x));
    p.z = Math.max(-ez, Math.min(ez, p.z));
    for (const b of this.barrels) if (!b.dead) this.apart(p, b.x, b.z, 0.64, p.y < 0.9);
    for (const e of this.enemies) if (e.state !== "dead" && e.def.id !== "drone") this.apart(p, e.x, e.z, 0.3 + e.def.radius, true);
    const floor = this.level.floor(p.x, p.z, 0.3, p.y + (p.ground ? 0.5 : 0.25));
    if (p.ground) {
      if (floor < p.y - 0.5) p.ground = false;
      else { p.y += (floor - p.y) * Math.min(1, DT * 18); p.vy = 0; }
    }
    if (!p.ground) {
      p.vy -= GRAVITY * DT;
      p.y += p.vy * DT;
      if (p.y <= floor && p.vy <= 0) { this.events.push({ k: "land", v: -p.vy }); p.y = floor; p.vy = 0; p.ground = true; }
    }
    const v = Math.hypot(p.vx, p.vz);
    if (p.ground && p.slide <= 0 && v > 0.8) {
      p.bob += v * DT;
      this.stepT -= v * DT;
      if (this.stepT <= 0) { this.stepT = p.sprint ? 2.5 : 1.95; this.events.push({ k: "step", sprint: p.sprint }); }
    }
    p.hurt += DT;
    const delay = 4.2 - 0.8 * this.lvl("regen");
    if (p.hurt > delay && p.hp < p.max) p.hp = Math.min(p.max, p.hp + DT * (17 + 8 * this.lvl("regen")));
    p.bloom = Math.max(0, p.bloom - DT * 3.4);
  }

  private apart(p: { x: number; z: number }, x: number, z: number, r: number, on: boolean): void {
    if (!on) return;
    const dx = p.x - x;
    const dz = p.z - z;
    const d = Math.hypot(dx, dz);
    if (d < r && d > 1e-4) { p.x += (dx / d) * (r - d); p.z += (dz / d) * (r - d); }
  }

  // ───────────── Arme ─────────────
  private weapon(i: Input): void {
    const g = this.gun;
    // Le recul monte par à-coups, dérive de gauche à droite, puis l'arme redescend dès qu'on relâche.
    const k = this.kick; k.t += DT; const back = Math.exp(-DT * (k.t < 0.16 ? 2.6 : 8.5)); k.p *= back; k.y *= back; if (k.t > 0.35) k.n = 0;
    this.p.kp += (k.p - this.p.kp) * Math.min(1, DT * 38); this.p.ky += (k.y - this.p.ky) * Math.min(1, DT * 38);
    if (this.swapT > 0) this.swapT -= DT;
    for (const o of this.guns) o.cool -= DT;
    this.grenadeCool -= DT;
    if (g.reload > 0) {
      g.reload -= DT;
      if (g.reload <= 0) {
        if (g.def.shells) {
          // Cartouche après cartouche : on peut s'interrompre pour tirer.
          g.ammo++; if (g.reserve > 0) g.reserve--;
          this.events.push({ k: "shell", n: g.ammo });
          if (g.ammo < this.magOf(g) && g.reserve !== 0 && !i.fire) g.reload = this.shellTime(g); else { g.reload = 0; g.cool = Math.max(g.cool, 0.3); this.events.push({ k: "reloaded" }); }
        } else { const n = this.magOf(g) - g.ammo; const take = g.reserve < 0 ? n : Math.min(n, g.reserve); g.ammo += take; if (g.reserve > 0) g.reserve -= take; this.events.push({ k: "reloaded" }); }
      }
    }
    this.queue = i.fire && !this.wasFire ? 0.16 : this.queue - DT;
    const want = g.def.auto ? i.fire : this.queue > 0;
    this.wasFire = i.fire;
    if (!want || g.cool > 0 || this.swapT > 0 || this.meleeT > 0) return;
    if (g.reload > 0) return;
    if (g.ammo <= 0) { this.events.push({ k: "empty" }); this.queue = 0; this.reload(); return; }
    this.queue = 0;
    this.shoot(g);
  }

  reload(): void {
    const g = this.gun;
    if (this.phase !== "play" || g.reload > 0 || g.ammo >= this.magOf(g) || this.swapT > 0 || this.meleeT > 0) return;
    if (g.reserve === 0) { if (g.ammo === 0 && this.guns[1 - this.slot]!.ammo + this.guns[1 - this.slot]!.reserve !== 0) this.swap(); return; }
    g.reload = g.def.shells ? this.shellTime(g) + 0.25 : g.def.reload * (1 - 0.16 * this.lvl("reload"));
    this.events.push({ k: "reload", time: g.reload });
  }

  private shellTime(g: Gun): number { return (g.def.reload / g.def.mag) * (1 - 0.16 * this.lvl("reload")); }
  get wantsAmmo(): boolean { return this.guns.some((g) => g.reserve >= 0 && g.reserve < g.def.reserve * g.def.mag * 0.95) || this.grenadeCount < 2; }
  refill(): void { for (const g of this.guns) if (g.reserve >= 0) g.reserve = Math.max(g.reserve, g.def.reserve * g.def.mag); this.grenadeCount = Math.max(this.grenadeCount, 2 + this.config.bonusGrenades); }

  /** Coup de crosse : bref, silencieux, fatal à un robot qui n'a rien vu. */
  private strike(i: Input): void {
    if (this.meleeT > 0) {
      const was = this.meleeT; this.meleeT -= DT;
      if (was > 0.42 && this.meleeT <= 0.42) {
        const p = this.p; const fx = -Math.sin(p.yaw); const fz = -Math.cos(p.yaw); let hit = false;
        for (const e of this.enemies) {
          const dx = e.x - p.x; const dz = e.z - p.z; const d = Math.hypot(dx, dz);
          if (e.state === "dead" || d > 1.75 + e.def.radius || (dx * fx + dz * fz) / (d || 1) < 0.62 || Math.abs(e.y - p.y) > 2) continue;
          hit = true; const quiet = e.mind !== "fight" && e.def.id !== "boss" && e.def.id !== "heavy";
          e.stun = Math.max(e.stun, e.def.weight > 3 ? 0 : 0.7);
          this.damage(e, quiet ? 9999 : 85 * (1 + 0.13 * this.lvl("damage")), quiet, e.x - fx * 0.3, e.y + (e.def.id === "drone" ? 0 : e.def.height * 0.72), e.z - fz * 0.3, false, fx, fz, 5);
        }
        this.events.push({ k: "melee", hit });
      }
      return;
    }
    if (i.melee && this.swapT <= 0 && this.phase === "play") { this.meleeT = 0.62; this.gun.reload = 0; this.events.push({ k: "melee", hit: false }); }
  }

  /** Bruit : les robots alentour viennent voir. Les murs l'étouffent. */
  noise(x: number, z: number, r: number): void {
    for (const e of this.enemies) {
      if (e.state === "dead" || e.mind === "fight") continue;
      const d = Math.hypot(e.x - x, e.z - z);
      if (d < r * 0.4 || (d < r && this.level.clear(e.x, 2.2, e.z, x, 2.2, z)) || d < r * 0.62) { e.alert = Math.max(e.alert, 0.5); if (e.mind !== "search" || e.wait > 1) seek(this, e, x, z); }
    }
  }

  swap(slot = 1 - this.slot): void {
    if (slot === this.slot || this.phase !== "play" || !this.guns[slot]) return;
    this.gun.reload = 0;
    this.slot = slot;
    this.swapT = 0.42;
    this.events.push({ k: "swap" });
  }

  private aimDir(): [number, number, number] {
    const a = this.p.pitch + this.p.kp; const y = this.p.yaw + this.p.ky; const cp = Math.cos(a);
    return [-Math.sin(y) * cp, Math.sin(a), -Math.cos(y) * cp];
  }
  get eyeY(): number { return this.p.y + EYE - 0.62 * this.p.crouch; }

  /** Dispersion courante, reprise par le réticule. */
  get spread(): number {
    const d = this.gun.def;
    const v = Math.hypot(this.p.vx, this.p.vz);
    const hip = d.hip * (1 + 0.12 * v + (this.p.ground ? 0 : 0.8) - 0.3 * this.p.crouch) + this.p.bloom * 0.012;
    return hip + (d.aim + this.p.bloom * 0.003 - hip) * this.p.aim;
  }

  private shoot(g: Gun): void {
    const d = g.def;
    g.ammo--;
    g.cool = 1 / (d.rate * (1 + 0.12 * this.lvl("rate")));
    this.fired++;
    const spread = this.spread;
    this.p.bloom = Math.min(1.6, this.p.bloom + (d.auto ? 0.16 : 0.5));
    const [ax, ay, az] = this.aimDir();
    // Base orthonormée autour de l'axe de tir.
    const rl = Math.hypot(ax, az) || 1;
    const rx = -az / rl;
    const rz = ax / rl;
    const ux = -rz * ay;
    const uy = rz * ax - rx * az;
    const uz = rx * ay;
    const hits: Extract<Event, { k: "shot" }>["hits"] = [];
    let landed = false;
    const total = new Map<Enemy, { dmg: number; head: boolean; crit: boolean; x: number; y: number; z: number }>();
    const oy = this.eyeY;
    for (let k = 0; k < d.pellets; k++) {
      const a = this.rng.next() * Math.PI * 2;
      const r = Math.sqrt(this.rng.next()) * spread;
      let dx = ax + (rx * Math.cos(a) + ux * Math.sin(a)) * r;
      let dy = ay + uy * Math.sin(a) * r;
      let dz = az + (rz * Math.cos(a) + uz * Math.sin(a)) * r;
      const l = Math.hypot(dx, dy, dz);
      dx /= l; dy /= l; dz /= l;
      const wall = this.level.ray(this.p.x, oy, this.p.z, dx, dy, dz, d.range);
      let stop = wall?.t ?? d.range;
      let barrel: Barrel | null = null;
      for (const b of this.barrels) {
        if (b.dead) continue;
        const t = cylinder(this.p.x - b.x, oy, this.p.z - b.z, dx, dy, dz, 0.31, b.y, b.y + 0.9);
        if (t !== null && t < stop) { stop = t; barrel = b; }
      }
      const inLine: { e: Enemy; t: number; head: boolean }[] = [];
      for (const e of this.enemies) {
        if (e.state === "dead") continue;
        const h = this.hitTest(e, this.p.x, oy, this.p.z, dx, dy, dz, stop);
        if (h) inLine.push({ e, ...h });
      }
      inLine.sort((a1, b1) => a1.t - b1.t);
      const max = d.pierce + this.lvl("pierce");
      const taken = inLine.slice(0, max);
      const end = taken.length === max ? taken[max - 1]!.t : stop;
      for (const [n, h] of taken.entries()) {
        const x = this.p.x + dx * h.t;
        const y = oy + dy * h.t;
        const z = this.p.z + dz * h.t;
        hits.push({ x, y, z, nx: -dx, ny: -dy, nz: -dz, robot: true });
        const crit = this.rng.next() < 0.08 * this.lvl("crit");
        const fall = d.pellets > 1 ? Math.max(0.35, 1 - Math.max(0, h.t - 9) / 26) : 1;
        const dmg = d.damage * (1 + 0.13 * this.lvl("damage")) * (h.head ? d.head * (1 + 0.2 * this.lvl("head")) : 1) * (crit ? 2 : 1) * fall * 0.8 ** n;
        const o = total.get(h.e);
        if (o) { o.dmg += dmg; o.head ||= h.head; o.crit ||= crit; }
        else total.set(h.e, { dmg, head: h.head, crit, x, y, z });
        landed = true;
      }
      if (end === stop && taken.length < max) {
        const x = this.p.x + dx * stop;
        const y = oy + dy * stop;
        const z = this.p.z + dz * stop;
        if (barrel) { hits.push({ x, y, z, nx: -dx, ny: 0, nz: -dz, robot: true }); this.hurtBarrel(barrel, d.damage); }
        else if (wall) hits.push({ x, y, z, nx: wall.nx, ny: wall.ny, nz: wall.nz, robot: false });
        else hits.push({ x, y, z, nx: 0, ny: 0, nz: 0, robot: false });
      }
    }
    if (landed) this.landed++;
    this.noise(this.p.x, this.p.z, d.loud);
    // Un otage dans la ligne de tir : la balle le frôle, il se couche, et la prime en souffre.
    if (this.mission) for (const h of this.mission.hostages) {
      if (h.hit > 0 || h.state === "safe") continue;
      const t = cylinder(this.p.x - h.x, oy, this.p.z - h.z, ax, ay, az, 0.3, 0, 1.7);
      if (t !== null && t < (hits[0] ? Math.hypot(hits[0].x - this.p.x, hits[0].z - this.p.z) : 90)) { h.hit = 2.5; this.score = Math.max(0, this.score - 250); this.scrap = Math.max(0, this.scrap - 15); this.events.push({ k: "friendly", id: h.id, x: h.x, y: 1.9, z: h.z }); }
    }
    const hold = (1 - 0.3 * this.p.aim) * (1 - 0.22 * this.p.crouch); const q = this.kick; q.t = 0; q.n++;
    q.p += d.kick[0] * hold * (q.n < 3 ? 1.15 : 0.95); q.y += d.kick[1] * hold * (Math.sin(q.n * 0.62 + 0.8) * 1.3 + this.rng.range(-0.45, 0.45));
    this.events.push({ k: "shot", weapon: d.id, hits, last: g.ammo === 0 });
    for (const [e, h] of total) {
      this.damage(e, h.dmg, h.head, h.x, h.y, h.z, h.crit, ax, az, d.push);
      if (this.lvl("shock") && this.rng.next() < 0.12 * this.lvl("shock")) this.arc(e);
      if (this.lvl("blast") && this.rng.next() < 0.05 * this.lvl("blast") * Math.max(1, 3 / d.rate)) this.explode(h.x, h.y, h.z, 2.6, 45 + d.damage * 0.5, false);
    }
    if (g.ammo === 0) this.reload();
  }

  private hitTest(e: Enemy, ox: number, oy: number, oz: number, dx: number, dy: number, dz: number, max: number): { t: number; head: boolean } | null {
    const d = e.def;
    const s = 1;
    let best: { t: number; head: boolean } | null = null;
    if (d.id === "drone") {
      const t = sphere(ox - e.x, oy - e.y, oz - e.z, dx, dy, dz, d.radius + 0.1);
      return t !== null && t < max ? { t, head: false } : null;
    }
    const lean = e.def.id === "runner" ? 0.34 : 0.12;
    const hx = e.x + Math.sin(e.yaw) * lean;
    const hz = e.z + Math.cos(e.yaw) * lean;
    const th = sphere(ox - hx, oy - (e.y + d.headY - 0.55 * e.crouch), oz - hz, dx, dy, dz, d.headR * s * 1.18);
    if (th !== null && th < max) best = { t: th, head: true };
    const tb = cylinder(ox - e.x, oy, oz - e.z, dx, dy, dz, d.radius * 1.05, e.y, e.y + d.headY - d.headR * 0.8 - 0.55 * e.crouch);
    if (tb !== null && tb < max && !(best && best.t < tb + 0.35)) best = { t: tb, head: false };
    return best;
  }

  damage(e: Enemy, dmg: number, head: boolean, x: number, y: number, z: number, crit: boolean, px: number, pz: number, push: number): void {
    if (e.state === "dead") return;
    if (e.state === "spawn" && e.def.id === "boss") dmg *= 0.2;
    e.hp -= dmg;
    e.flinch = Math.min(1, e.flinch + (dmg / e.max) * 2.2 + (head ? 0.4 : 0));
    e.seen = true; if (e.mind !== "fight" && e.hp > 0) wake(this, e, true);
    e.vx += (px * push) / e.def.weight;
    e.vz += (pz * push) / e.def.weight;
    const kill = e.hp <= 0;
    this.events.push({ k: "hit", head, kill, dmg, x, y, z, crit, id: e.id, dx: px, dz: pz, push });
    if (e.def.id === "boss") {
      const ph = e.hp < e.max * 0.33 ? 2 : e.hp < e.max * 0.66 ? 1 : 0;
      if (ph > e.phase && !kill) {
        e.phase = ph; e.stun = 2; e.state = "move"; e.t = 0; e.cool = 2.2;
        this.events.push({ k: "bossPhase", n: ph });
        this.toSpawn.push(...(["runner", "runner", "trooper", "drone", "trooper", "runner"] as const).slice(0, 4 + ph));
        this.waveTotal += 4 + ph;
        this.drop("health", e.x + 3, e.z);
      }
    }
    if (!kill) return;
    e.state = "dead"; e.t = 0; e.headHit = head; e.dirX = px; e.dirZ = pz;
    this.kills++;
    this.waveKilled++;
    if (head) this.heads++;
    this.streak++;
    this.streakT = 3.2;
    this.best = Math.max(this.best, this.streak);
    const mult = 1 + Math.min(9, this.streak - 1) * 0.1;
    const score = Math.round((e.def.score * (head ? 1.5 : 1) * mult) / 5) * 5;
    this.score += score;
    this.scrap += Math.round(e.def.scrap * (1 + 0.25 * this.lvl("scrap")) * (head ? 1.25 : 1));
    // Un corps qui tombe attire ceux qui l'ont vu.
    for (const o of this.enemies) if (o.state !== "dead" && o.mind === "calm" && Math.hypot(o.x - e.x, o.z - e.z) < 13 && this.level.clear(o.x, 1.4, o.z, e.x, 1.2, e.z)) seek(this, o, e.x, e.z);
    this.events.push({ k: "kill", id: e.id, type: e.def.id, head, score, x: e.x, y: e.y, z: e.z, streak: this.streak, dx: px, dz: pz });
    if (this.lvl("vamp")) this.p.hp = Math.min(this.p.max, this.p.hp + 3 * this.lvl("vamp"));
    const roll = this.rng.next();
    if (roll < 0.05) this.drop("health", e.x, e.z);
    else if (this.mission && roll < 0.24 && this.wantsAmmo) this.drop("ammo", e.x, e.z);
    else if (roll < (this.mission ? 0.28 : 0.085) || (e.def.id === "heavy" && roll < 0.6)) this.drop("grenade", e.x, e.z);
    if (e === this.boss) {
      for (const o of this.enemies) if (o.state !== "dead") { o.hp = 0; o.state = "dead"; o.t = 0; o.dirX = 0; o.dirZ = 1; this.events.push({ k: "boom", x: o.x, y: o.y + 1, z: o.z, r: 2 }); }
      this.toSpawn.length = 0;
      this.shots.length = 0;
      this.waveKilled = this.waveTotal;
      this.events.push({ k: "boom", x: e.x, y: 2, z: e.z, r: 7 });
    }
  }

  private arc(from: Enemy): void {
    const pts: [number, number, number][] = [[from.x, from.y + from.def.height * 0.6, from.z]];
    const near = this.enemies.filter((e) => e !== from && e.state !== "dead" && Math.hypot(e.x - from.x, e.z - from.z) < 7).sort((a, b) => Math.hypot(a.x - from.x, a.z - from.z) - Math.hypot(b.x - from.x, b.z - from.z)).slice(0, 3);
    if (!near.length) return;
    for (const e of near) pts.push([e.x, e.y + (e.def.id === "drone" ? 0 : e.def.height * 0.6), e.z]);
    this.events.push({ k: "arc", pts });
    for (const e of near) { e.stun = Math.max(e.stun, 0.5); this.damage(e, 34 + 10 * this.wave, false, e.x, e.y + 1, e.z, false, 0, 0, 0); }
  }

  private hurtBarrel(b: Barrel, dmg: number): void {
    if (b.dead) return;
    b.hp -= dmg;
    if (b.hp <= 0) { b.dead = true; this.explode(b.x, b.y + 0.5, b.z, 5.2, 260, true); }
  }

  explode(x: number, y: number, z: number, r: number, dmg: number, self: boolean): void {
    this.noise(x, z, 32);
    this.events.push({ k: "boom", x, y, z, r });
    for (const e of this.enemies) {
      if (e.state === "dead") continue;
      const cy = e.y + (e.def.id === "drone" ? 0 : e.def.height * 0.5);
      const d = Math.max(0, Math.hypot(e.x - x, cy - y, e.z - z) - e.def.radius);
      if (d > r || !this.level.clear(x, y + 0.3, z, e.x, cy + 0.3, e.z)) continue;
      const l = Math.hypot(e.x - x, e.z - z) || 1;
      this.damage(e, dmg * (1 - (d / r) * 0.65), false, e.x, cy, e.z, false, (e.x - x) / l, (e.z - z) / l, 9);
    }
    for (const b of this.barrels) if (!b.dead && Math.hypot(b.x - x, b.z - z) < r * 0.75) this.hurtBarrel(b, 50);
    if (self) {
      const d = Math.hypot(this.p.x - x, this.p.y + 0.9 - y, this.p.z - z);
      if (d < r * 0.85 && this.level.clear(x, y + 0.4, z, this.p.x, this.eyeY, this.p.z)) this.hurt(34 * (1 - d / r) + 6, x, z);
    }
  }

  hurt(dmg: number, x: number, z: number): void {
    const p = this.p;
    if (this.phase !== "play") return;
    dmg *= 1 - Math.min(0.55, 0.1 * this.lvl("armor") + p.armor);
    p.hp -= dmg;
    p.hurt = 0;
    const a = Math.atan2(-(x - p.x), -(z - p.z)) - p.yaw;
    this.events.push({ k: "hurt", dmg, dir: a });
    if (p.hp <= 0) { p.hp = 0; this.phase = "dead"; this.events.push({ k: "dead" }); }
  }

  revive(): void {
    if (this.phase !== "dead" || this.revived) return;
    this.revived = true;
    this.phase = "play";
    this.p.hp = this.p.max;
    this.p.hurt = 99;
    this.shots.length = 0;
    const { x, z } = this.p;
    this.explode(x, 1, z, 9, 400, false);
    for (const g of this.guns) { g.reload = 0; g.ammo = this.magOf(g); }
  }

  throwGrenade(): void {
    if (this.grenadeCount <= 0 || this.grenadeCool > 0 || this.phase !== "play") return;
    this.grenadeCount--;
    this.grenadeCool = 0.7;
    const [dx, dy, dz] = this.aimDir();
    const v = 15;
    this.grenades.push({ x: this.p.x + dx * 0.5, y: this.eyeY - 0.1, z: this.p.z + dz * 0.5, vx: dx * v + this.p.vx * 0.5, vy: dy * v + 3.4, vz: dz * v + this.p.vz * 0.5, t: 1.5 });
    this.events.push({ k: "throw" });
  }

  private moveGrenades(): void {
    let n = 0;
    for (const g of this.grenades) {
      g.t -= DT;
      g.vy -= GRAVITY * DT;
      const l = Math.hypot(g.vx, g.vy, g.vz);
      const step = l * DT;
      const hit = l > 0.01 ? this.level.ray(g.x, Math.max(0.05, g.y), g.z, g.vx / l, g.vy / l, g.vz / l, step + 0.06) : null;
      if (hit) {
        const dot = g.vx * hit.nx + g.vy * hit.ny + g.vz * hit.nz;
        g.vx = (g.vx - 1.45 * dot * hit.nx) * 0.62;
        g.vy = (g.vy - 1.45 * dot * hit.ny) * 0.62;
        g.vz = (g.vz - 1.45 * dot * hit.nz) * 0.62;
        if (l > 2.5) this.events.push({ k: "bounce", x: g.x, y: g.y, z: g.z });
      } else { g.x += g.vx * DT; g.y += g.vy * DT; g.z += g.vz * DT; }
      g.y = Math.max(0.05, g.y);
      const near = this.enemies.some((e) => e.state !== "dead" && Math.hypot(e.x - g.x, e.z - g.z) < e.def.radius + 0.25 && g.y < e.y + e.def.height && g.y > e.y - 0.5);
      if (g.t <= 0 || near) this.explode(g.x, g.y + 0.1, g.z, 5.4 + 0.6 * this.lvl("grenade"), 230 * (1 + 0.35 * this.lvl("grenade")) * (1 + 0.04 * this.wave), true);
      else this.grenades[n++] = g;
    }
    this.grenades.length = n;
  }

  // ───────────── Robots ─────────────
  spawn(id: EnemyId, x: number, z: number): Enemy {
    const def = ENEMIES[id];
    const k = this.difficulty;
    const hp = id === "boss" ? def.hp * ((this.mission ? 0.26 + 0.07 * Math.min(18, this.config.tier) : 0.3 + 0.095 * this.config.tier) + (this.config.mode === "endless" ? this.wave * 0.09 : 0)) : def.hp * k;
    const e: Enemy = {
      id: this.nextId++, def, x, z, y: 0, vx: 0, vz: 0, yaw: Math.atan2(this.p.x - x, this.p.z - z), hp, max: hp, state: "spawn", t: 0, shots: 0,
      cool: this.rng.range(0.3, 1.1), flinch: 0, strafe: this.rng.next() < 0.5 ? -1 : 1, strafeT: 1, dmg: def.damage * this.threat, seen: false, alt: id === "drone" ? this.rng.range(3, 4.6) : 0, phase: 0, stun: 0, headHit: false, lost: 0, dirX: 0, dirZ: 0,
      mind: "fight", alert: 1, hunter: true, crouch: 0, home: { x, z, yaw: 0 }, route: null, leg: 0, path: null, step: 0, wait: 0, gx: x, gz: z,
    };
    if (id === "drone") { if (this.data.roof) e.alt = Math.min(e.alt, this.data.roof - 0.9); e.y = this.data.roof ? e.alt : 9; }
    this.enemies.push(e);
    this.events.push({ k: "spawn", id: e.id, x, y: e.y, z });
    return e;
  }

  /** Sentinelle : posée d'avance, au calme, avec ou sans ronde. */
  post(id: EnemyId, x: number, z: number, route: Spot[] | null, i: number): Enemy {
    const e = this.spawn(id, x, z); this.events.pop();
    e.state = "move"; e.mind = "calm"; e.alert = 0; e.hunter = false; e.route = route; e.leg = i % 2; e.home.yaw = this.rng.range(-3.14, 3.14); e.yaw = e.home.yaw; e.wait = this.rng.range(0, 3);
    if (id === "drone") { e.alt = Math.min(e.alt, 3); e.y = e.alt; }
    return e;
  }

  /** Point d'apparition : à bonne distance du joueur et hors de sa vue si possible. */
  spawnPoint(): { x: number; z: number } {
    let best = { x: 0, z: 0 };
    let bs = -Infinity;
    for (let i = 0; i < 26; i++) {
      const c = this.nav.nearest(this.rng.range(-this.level.halfX + 1, this.level.halfX - 1), this.rng.range(-this.level.halfZ + 1, this.level.halfZ - 1));
      const q = this.nav.center(c);
      const d = Math.hypot(q.x - this.p.x, q.z - this.p.z);
      const vis = this.level.clear(q.x, 1.4, q.z, this.p.x, this.eyeY, this.p.z);
      const crowd = this.enemies.reduce((s, e) => s + (Math.hypot(e.x - q.x, e.z - q.z) < 3 ? 6 : 0), 0);
      if (!Number.isFinite(this.nav.dist[c]!)) continue;
      const s = -Math.abs(d - 21) - (d < 12 ? 40 : 0) - (vis ? 16 : 0) - crowd + this.rng.range(0, 7);
      if (s > bs) { bs = s; best = q; }
    }
    return best;
  }

  private enemy(e: Enemy): void {
    e.t += DT;
    e.flinch = Math.max(0, e.flinch - DT * 3.2);
    const p = this.p;
    if (e.state === "dead") { e.vx *= 0.92; e.vz *= 0.92; if (e.def.id === "drone" && e.y > 0.25) e.y = Math.max(0.25, e.y - e.t * 9 * DT); return; }
    const d = e.def;
    const dx = p.x - e.x;
    const dz = p.z - e.z;
    const dist = Math.hypot(dx, dz);
    const fly = d.id === "drone";
    const ey = fly ? e.y : d.id === "boss" ? 2.7 : e.y + d.height * 0.78;
    if (e.state === "spawn") {
      if (fly) e.y += (e.alt - e.y) * DT * 3;
      if (e.t > (d.id === "boss" ? 2.6 : 0.7)) { e.state = "move"; e.t = 0; }
      return;
    }
    if (e.stun > 0) { e.stun -= DT; e.vx *= 0.9; e.vz *= 0.9; this.settle(e, fly); return; }
    const sees = this.level.clear(e.x, ey, e.z, p.x, this.eyeY, p.z);
    if (e.mind !== "fight") {
      look(this, e, sees, dist);
      if ((e.mind as string) !== "fight") {
        const o = this.walk; wander(this, e, o);
        e.state = "move"; e.crouch = 0; const s = d.speed * o.speed; const k = Math.min(1, DT * 6);
        e.vx += (o.x * s - e.vx) * k; e.vz += (o.z * s - e.vz) * k;
        const want = (Math.hypot(o.x, o.z) > 0.1 ? Math.atan2(o.x, o.z) : o.face ?? e.yaw) - e.yaw;
        e.yaw += Math.atan2(Math.sin(want), Math.cos(want)) * Math.min(1, DT * 4);
        this.settle(e, fly); return;
      }
    }
    if (sees) { e.seen = true; e.lost = 0; e.gx = p.x; e.gz = p.z; }
    else if (!e.hunter) { if ((e.lost += DT) > 9 && e.state === "move" && d.id !== "boss") { seek(this, e, e.gx, e.gz); e.lost = 0; return; } }
    // Un robot égaré trop longtemps revient au contact : une vague ne traîne jamais.
    else if ((e.lost += DT) > (d.id === "boss" ? 9 : 13)) { const q = d.id === "boss" && this.data.roof ? this.bossPoint() : this.spawnPoint(); e.x = q.x; e.z = q.z; e.vx = e.vz = 0; e.lost = 0; e.state = "spawn"; e.t = 0; if (fly) e.y = 9; this.events.push({ k: "spawn", id: e.id, x: e.x, y: e.y, z: e.z }); return; }
    if (e.state !== "cover") e.crouch = Math.max(0, e.crouch - DT * 5);
    let mx = 0;
    let mz = 0;
    const face = Math.atan2(dx, dz);
    let turn = 7;
    e.cool -= DT;
    e.strafeT -= DT;
    if (e.strafeT <= 0) { e.strafeT = this.rng.range(0.9, 2.2); e.strafe = this.rng.next() < 0.25 ? 0 : this.rng.next() < 0.5 ? -1 : 1; }
    const path = (): void => {
      if (fly && sees) { mx = dx / (dist || 1); mz = dz / (dist || 1); return; }
      (d.id === "boss" && this.wide ? this.wide : this.nav).dir(e.x, e.z, this.d);
      mx = this.d.x; mz = this.d.z;
      if (!mx && !mz && dist > 0.5) { mx = dx / dist; mz = dz / dist; }
    };
    let speed = d.speed * Math.min(1.25, 0.94 + this.difficulty * 0.06);
    if (e.state === "move") {
      if (d.burst === 0) {
        path();
        if (dist < d.near && sees && e.cool <= 0) { e.state = "melee"; e.t = 0; e.shots = 0; }
      } else {
        const inRange = sees && dist < d.far;
        if (!inRange) path();
        else {
          const nx = dx / (dist || 1);
          const nz = dz / (dist || 1);
          const back = dist < d.near ? -0.9 : dist > (d.near + d.far) / 2 ? 0.55 : 0;
          mx = nx * back - nz * e.strafe * 0.7;
          mz = nz * back + nx * e.strafe * 0.7;
          speed *= 0.62;
          const busy = this.enemies.reduce((n, o) => n + (o.state === "aim" || o.state === "fire" ? 1 : 0), 0);
          if (e.cool <= 0 && busy < this.shooters) { e.state = "aim"; e.t = 0; this.events.push({ k: "warn", id: e.id }); }
        }
      }
    } else if (e.state === "cover") {
      // À couvert : on y court, on s'accroupit, puis on ressort tirer.
      speed *= 1.25; const o = this.walk; o.x = o.z = 0;
      if (follow(e, o)) { e.crouch = Math.min(1, e.crouch + DT * 5); e.wait -= DT; if (e.wait <= 0 || (sees && dist < 4.5)) { e.state = "move"; e.t = 0; e.cool = Math.min(e.cool, 0.25); e.path = null; } }
      else if (e.t > 4) { e.state = "move"; e.t = 0; e.path = null; }
      mx = o.x; mz = o.z;
    } else if (e.state === "aim") {
      turn = 9;
      const wind = d.id === "boss" ? 0.8 : d.id === "heavy" ? 0.75 : 0.46;
      if (!sees && e.t > wind * 0.6) { e.state = "move"; e.t = 0; e.cool = 0.3; }
      else if (e.t > wind) {
        e.state = "fire"; e.t = 0; e.shots = 0;
      }
    } else if (e.state === "fire") {
      turn = d.id === "boss" ? 1.7 : d.id === "heavy" ? 2.4 : 5;
      const rocket = d.id === "boss" && e.phase > 0 && e.strafe === 0;
      const total = rocket ? 3 + e.phase : d.burst;
      const rate = rocket ? 2.6 : d.rate;
      if (e.t >= e.shots / rate) {
        e.shots++;
        this.enemyFire(e, ey, rocket);
      }
      if (e.shots >= total) { e.state = "move"; e.t = 0; e.cool = d.pause * this.rng.range(0.8, 1.35) * (d.id === "boss" ? 1 - 0.22 * e.phase : 1); if ((d.id === "trooper" || d.id === "elite") && this.rng.next() < 0.6) this.hide(e); }
    } else if (e.state === "melee") {
      speed = 0;
      if (e.shots === 0 && e.t > 0.26) {
        e.shots = 1;
        this.events.push({ k: "swipe", id: e.id });
        if (dist < d.near + 0.75 && Math.abs(p.y - e.y) < 1.6) this.hurt(e.dmg, e.x, e.z);
      }
      if (e.t > 0.75) { e.state = "move"; e.t = 0; e.cool = 0.25; }
    }
    // Le boss piétine quand on reste collé à lui.
    if (d.id === "boss" && dist < 4 && e.cool < -0.2 && e.state === "move") { e.cool = 1.8; this.events.push({ k: "boom", x: e.x, y: 0.2, z: e.z, r: 4.5 }); if (p.y < 1) this.hurt(24, e.x, e.z); const l = dist || 1; p.vx += (dx / l) * 13; p.vz += (dz / l) * 13; p.vy = 4; p.ground = false; }
    for (const o of this.enemies) {
      if (o === e || o.state === "dead" || (o.def.id === "drone") !== fly) continue;
      const ox = e.x - o.x;
      const oz = e.z - o.z;
      const q = Math.hypot(ox, oz);
      const r = d.radius + o.def.radius + 0.35;
      if (q < r && q > 1e-3) { const k = ((r - q) / r) * 1.6; mx += (ox / q) * k; mz += (oz / q) * k; }
    }
    const l = Math.hypot(mx, mz);
    if (l > 1) { mx /= l; mz /= l; }
    const a = Math.min(1, DT * (fly ? 2.4 : 7));
    e.vx += (mx * speed - e.vx) * a;
    e.vz += (mz * speed - e.vz) * a;
    const run = d.burst === 0 && l > 0.2 && dist > 3;
    let da = (run ? Math.atan2(e.vx, e.vz) : e.seen && (sees || e.state !== "move") ? face : l > 0.1 ? Math.atan2(mx, mz) : face) - e.yaw;
    da = Math.atan2(Math.sin(da), Math.cos(da));
    e.yaw += da * Math.min(1, DT * turn);
    this.settle(e, fly);
  }

  private walk = { x: 0, z: 0, speed: 0, face: null as number | null };
  private hide(e: Enemy): void {
    const c = cover(this, e); if (!c) return;
    const path = this.nav.path(e.x, e.z, c.x, c.z); if (!path.length || path.length > 6) return;
    e.path = path; e.step = 0; e.state = "cover"; e.t = 0; e.wait = this.rng.range(0.9, 2.2); e.gx = c.x; e.gz = c.z;
  }

  private settle(e: Enemy, fly: boolean): void {
    e.x += e.vx * DT;
    e.z += e.vz * DT;
    if (fly) { e.y += (e.alt + Math.sin(this.time * 1.7 + e.id) * 0.35 - e.y) * DT * 2; this.level.push(e, e.y - 0.3, 0.5, 0.6, 0); }
    else {
      this.level.push(e, 0, e.def.radius, 1.7, 0.28);
      for (const b of this.barrels) if (!b.dead) this.apart(e, b.x, b.z, 0.32 + e.def.radius, true);
    }
    const ex = this.level.halfX - e.def.radius;
    const ez = this.level.halfZ - e.def.radius;
    e.x = Math.max(-ex, Math.min(ex, e.x));
    e.z = Math.max(-ez, Math.min(ez, e.z));
  }

  private enemyFire(e: Enemy, ey: number, rocket: boolean): void {
    const d = e.def;
    const side = d.id === "drone" ? 0 : 0.2 * (d.height / 1.8);
    const f = d.id === "drone" ? 0.45 : 0.62 * (d.height / 1.8);
    const x = e.x + Math.sin(e.yaw) * f - Math.cos(e.yaw) * side;
    const z = e.z + Math.cos(e.yaw) * f + Math.sin(e.yaw) * side;
    const y = ey - 0.08;
    const v = rocket ? 13 : d.bullet;
    const dist = Math.hypot(this.p.x - x, this.p.z - z);
    // Le tir anticipe un peu, jamais parfaitement : se déplacer reste la meilleure défense.
    const lead = (dist / v) * 0.42;
    let dx = this.p.x + this.p.vx * lead - x;
    let dy = this.eyeY - 0.32 - y;
    let dz = this.p.z + this.p.vz * lead - z;
    const l = Math.hypot(dx, dy, dz) || 1;
    const s = d.spread * (e.shots < 2 ? 1.5 : 1);
    dx = dx / l + this.rng.range(-s, s); dy = dy / l + this.rng.range(-s, s) * 0.7; dz = dz / l + this.rng.range(-s, s);
    this.shots.push({ x, y, z, vx: dx * v, vy: dy * v, vz: dz * v, life: 4, dmg: rocket ? 30 : e.dmg, from: e.id, rocket, passed: false });
    this.events.push({ k: "enemyShot", id: e.id, type: d.id, x, y, z });
  }

  private moveShots(): void {
    const p = this.p;
    const top = this.eyeY + 0.14;
    let n = 0;
    for (const s of this.shots) {
      s.life -= DT;
      const v = Math.hypot(s.vx, s.vy, s.vz);
      const len = v * DT;
      const wall = this.level.ray(s.x, s.y, s.z, s.vx / v, s.vy / v, s.vz / v, len);
      const t = cylinder(s.x - p.x, s.y, s.z - p.z, s.vx / v, s.vy / v, s.vz / v, 0.33, p.y, top);
      if (t !== null && t <= len && (!wall || t < wall.t)) {
        if (s.rocket) this.explode(s.x, s.y, s.z, 3.4, 30, true);
        else this.hurt(s.dmg, s.x - s.vx, s.z - s.vz);
        if (this.phase !== "play") return;
        continue;
      }
      const before = Math.hypot(s.x - p.x, s.z - p.z);
      s.x += s.vx * DT; s.y += s.vy * DT; s.z += s.vz * DT;
      const after = Math.hypot(s.x - p.x, s.z - p.z);
      if (!s.passed && before < 1.8 && after > before && !s.rocket) { s.passed = true; this.events.push({ k: "whiz", x: s.x, y: s.y, z: s.z }); }
      if (wall) { if (s.rocket) this.explode(s.x, s.y, s.z, 3.4, 30, true); else this.events.push({ k: "spark", x: s.x, y: s.y, z: s.z }); continue; }
      if (s.life > 0 && Math.abs(s.x) < 60 && Math.abs(s.z) < 60) this.shots[n++] = s;
    }
    this.shots.length = n;
  }

  // ───────────── Vagues ─────────────
  private drop(kind: Pickup["kind"], x: number, z: number): void {
    const c = this.nav.center(this.nav.nearest(x, z));
    this.pickups.push({ kind, x: c.x, z: c.z, y: 0, t: 0 });
  }

  private items(): void {
    let n = 0;
    for (const k of this.pickups) {
      k.t += DT;
      const d = Math.hypot(k.x - this.p.x, k.z - this.p.z);
      const useful = k.kind !== "health" || this.p.hp < this.p.max;
      if (d < 1.3 && useful && k.t > 0.3) {
        if (k.kind === "health") this.p.hp = Math.min(this.p.max, this.p.hp + 45);
        else if (k.kind === "grenade") this.grenadeCount = Math.min(6 + this.config.bonusGrenades, this.grenadeCount + 1);
        else for (const g of this.guns) if (g.reserve >= 0) g.reserve = Math.min(Math.round(g.def.reserve * g.def.mag * 1.4), g.reserve + Math.ceil(g.def.mag * 1.2));
        this.events.push({ k: "pickup", kind: k.kind });
        continue;
      }
      if (k.t < (this.mission ? 120 : 35)) this.pickups[n++] = k;
    }
    this.pickups.length = n;
  }

  /** Composition d'une vague : un budget dépensé en robots de plus en plus variés. */
  compose(n: number): EnemyId[] {
        const tier = n;
    const count = Math.round(Math.min(42, 6 + n * 2.6));
    const open = ROSTER.filter(([, from]) => tier >= from);
    const sum = open.reduce((s, r) => s + r[2], 0);
    const list: EnemyId[] = [];
    let heavies = 0;
    for (let i = 0; i < count; i++) {
      let r = this.rng.next() * sum;
      let pick: EnemyId = "trooper";
      for (const [id, , w] of open) if ((r -= w) <= 0) { pick = id; break; }
      if (pick === "heavy" && ++heavies > 1 + n / 4) pick = "trooper";
      list.push(pick);
    }
    return list;
  }

  private waves_(): void {
    if (this.breakT > 0) {
      this.breakT -= DT;
      if (this.breakT > 0) return;
      this.wave++;
      const last = this.wave % 8 === 0;
      this.waveKilled = 0;
      if (last) {
        this.toSpawn = [];
        const s = this.bossPoint();
        this.boss = this.spawn("boss", s.x, s.z);
        this.waveTotal = 1;
        this.events.push({ k: "boss" });
      } else {
        this.toSpawn = this.compose(this.wave);
        this.waveTotal = this.toSpawn.length;
      }
      this.spawnT = 0.2;
      this.events.push({ k: "wave", n: this.wave, boss: last });
      return;
    }
    const cap = Math.min(15, 5 + this.wave * 1.1);
    this.pump(cap);
    if (this.toSpawn.length === 0 && this.alive === 0) {
      const wasBoss = this.boss !== null;
      this.boss = null;
      this.score += 250 * this.wave;
      this.scrap += Math.round(8 + 4 * this.wave);
      this.events.push({ k: "clear", n: this.wave });
      this.p.hp = Math.min(this.p.max, this.p.hp + this.p.max * 0.4);
      this.grenadeCount = Math.min(6 + this.config.bonusGrenades, this.grenadeCount + 1 + (wasBoss ? 1 : 0));
      this.refill();
      this.offer();
    }
  }

  /** Fait entrer les renforts en attente, un par un, hors de vue. */
  private pump(cap: number): void {
    this.spawnT -= DT;
    if (!this.toSpawn.length || this.spawnT > 0 || (this.alive >= cap && !this.mission) || (this.mission && this.enemies.filter((e) => e.state !== "dead" && e.mind === "fight").length >= cap)) return;
    const s = this.spawnPoint();
    this.spawn(this.toSpawn.shift()!, s.x, s.z);
    this.spawnT = Math.max(0.25, 1.15 - this.wave * 0.07);
  }
  offer(): void { this.roll(); if (!this.offers.length) return; this.phase = "perks"; this.events.push({ k: "perks" }); }
  win(): void { this.phase = "won"; this.events.push({ k: "win" }); }
  fail(why: "time"): void { this.failed = why; this.phase = "dead"; this.revived = true; this.events.push({ k: "fail", why }); }

  private bossPoint(): { x: number; z: number } {
    const spots = Object.entries(this.data.spots).filter(([n]) => n.startsWith("boss")).map(([, s]) => ({ x: s[0]!, z: s[1]! }));
    if (!spots.length) spots.push({ x: 11, z: 1 });
    return spots.map((s) => this.nav.center(this.nav.nearest(s.x, s.z))).sort((a, b) => Math.abs(Math.hypot(a.x - this.p.x, a.z - this.p.z) - 17) - Math.abs(Math.hypot(b.x - this.p.x, b.z - this.p.z) - 17))[0]!;
  }

  private roll(): void {
    const pool = PERKS.filter((k) => this.lvl(k.id) < k.max);
    this.offers = [];
    while (this.offers.length < 3 && pool.length) {
      const rare = this.rng.next() < 0.2 + this.wave * 0.03;
      const from = pool.filter((k) => k.rare === rare);
      const k = this.rng.pick(from.length ? from : pool);
      pool.splice(pool.indexOf(k), 1);
      this.offers.push(k.id);
    }
  }

  reroll(): boolean {
    if (this.phase !== "perks" || this.rerolls <= 0) return false;
    this.rerolls--;
    this.roll();
    return true;
  }

  choose(i: number): boolean {
    const id = this.offers[i];
    if (this.phase !== "perks" || !id) return false;
    this.perks.set(id, this.lvl(id) + 1);
    if (id === "health") { this.p.max += 25; this.p.hp += 25; }
    if (id === "grenade") this.grenadeCount++;
    if (!this.mission) for (const g of this.guns) { g.reload = 0; g.ammo = this.magOf(g); }
    this.phase = "play";
    this.breakT = 2.4;
    return true;
  }
}

/** Intersection rayon / sphère centrée à l'origine. */
export function sphere(ox: number, oy: number, oz: number, dx: number, dy: number, dz: number, r: number): number | null {
  const b = ox * dx + oy * dy + oz * dz;
  const c = ox * ox + oy * oy + oz * oz - r * r;
  const q = b * b - c;
  if (q < 0) return null;
  const t = -b - Math.sqrt(q);
  return t >= 0 ? t : c < 0 ? 0 : null;
}
/** Intersection rayon / cylindre vertical centré à l'origine, entre deux hauteurs. */
export function cylinder(ox: number, oy: number, oz: number, dx: number, dy: number, dz: number, r: number, y0: number, y1: number): number | null {
  const a = dx * dx + dz * dz;
  const b = ox * dx + oz * dz;
  const c = ox * ox + oz * oz - r * r;
  if (a > 1e-9) {
    const q = b * b - a * c;
    if (q < 0) return null;
    const s = Math.sqrt(q);
    const t0 = Math.max(0, (-b - s) / a);
    const t1 = (-b + s) / a;
    if (t1 < 0) return null;
    const ya = oy + dy * t0;
    if (ya >= y0 && ya <= y1) return t0;
    if (Math.abs(dy) < 1e-9) return null;
    const t = ((ya < y0 ? y0 : y1) - oy) / dy;
    return t >= t0 && t <= t1 ? t : null;
  }
  if (c > 0) return null;
  const t = ((dy < 0 ? y1 : y0) - oy) / (dy || 1e-9);
  return t >= 0 ? t : null;
}
