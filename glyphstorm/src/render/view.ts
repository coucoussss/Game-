/** Vue 3D du jeu : lit l'état du monde, l'affiche, et traduit ses événements en effets visuels. */
import * as THREE from "three";
import { ENEMIES, ENEMY_IDS, type EnemyId } from "../data/enemies";
import { MAGES } from "../data/mages";
import { SPELLS } from "../data/spells";
import type { StageId } from "../data/stages";
import type { CastAim, GameEvent, MageId } from "../core/types";
import type { GlyphId, Pt } from "../core/glyphs";
import { CELL } from "../core/obstacles";
import { hash2 } from "../core/rng";
import type { World } from "../core/world";
import { Decal, DecalBatch, NumberBatch, Orb, OrbBatch, ParticleBatch, SegmentBatch, Shape, makeGlyphAtlas } from "./batches";
import { EntityBatch, type AnimSpec } from "./entities";
import { Ground, LOOKS } from "./ground";
import * as Models from "./models";
import { Post } from "./post";
import { MAX_LIGHTS, makeNoiseTexture, shared } from "./shaders";
import { StrokeView } from "./strokes";

export type Quality = 0 | 1 | 2;

const ITEM_ANIM: AnimSpec = { speed: 0, stride: 0, hop: 0, squash: 0, rim: 0.9 };
const DETAIL = 1.5;
const lerp = (a: number, b: number, t: number): number => a + (b - a) * t;
const rnd = (a: number, b: number): number => a + Math.random() * (b - a);

interface Flash {
  x: number;
  y: number;
  z: number;
  r: number;
  color: THREE.Color;
  power: number;
  decay: number;
}

export class GameView {
  readonly renderer: THREE.WebGLRenderer;
  readonly scene = new THREE.Scene();
  readonly camera = new THREE.PerspectiveCamera(34, 1, 1, 90);
  readonly post: Post;
  readonly strokes = new StrokeView();
  private readonly enemies = new Map<EnemyId, EntityBatch>();
  private readonly mages = new Map<MageId, EntityBatch>();
  private props: { batch: EntityBatch; light?: THREE.Color; lightY: number }[] = [];
  private details: EntityBatch[] = [];
  private ground: Ground | null = null;
  private readonly items: Record<"xp" | "heart" | "magnet" | "bomb" | "ink" | "chest", EntityBatch>;
  private readonly shadows: DecalBatch;
  private readonly decals: DecalBatch;
  private readonly segments = new SegmentBatch();
  private readonly orbs: OrbBatch;
  private readonly over: OrbBatch;
  readonly particles = new ParticleBatch(3200);
  readonly numbers: NumberBatch;
  private readonly splats: { x: number; z: number; r: number; color: number; rot: number; seed: number; t: number }[] = [];
  private readonly rings: { x: number; z: number; r: number; color: number; t: number; dur: number }[] = [];
  private readonly circles: { x: number; z: number; r: number; color: number; glyph: number; t: number; follow: boolean }[] = [];
  private readonly cones: { x: number; z: number; r: number; rot: number; t: number }[] = [];
  private readonly arcs: { pts: { x: number; z: number }[]; color: number; t: number; seed: number }[] = [];
  private readonly flashes: Flash[] = [];
  private readonly propLights: { x: number; y: number; z: number; color: THREE.Color }[] = [];
  private stage: StageId | null = null;
  private propKey = "";
  private detailKey = "";
  private quality: Quality = 2;
  private scale = 1;
  private w = 1;
  private h = 1;
  private trauma = 0;
  private readonly look = new THREE.Vector3();
  private readonly camPos = new THREE.Vector3();
  private distance = 23;
  private zoomIn = 0;
  private hurtFx = 0;
  private flashFx = 0;
  private focusFx = 0;
  private shockFx = 0;
  private grayFx = 0;
  private numberBudget = 0;
  private bossIntro = 0;
  private lampColor = new THREE.Color();
  private trail = 0;
  private ambientTimer = 0;
  reducedMotion = false;
  /** Cadrage imposé, pour les illustrations de présentation. */
  cinematic: { x: number; y: number; z: number; tx: number; ty: number; tz: number; fov: number } | null = null;
  showNumbers = true;
  private readonly ray = new THREE.Raycaster();
  private readonly plane = new THREE.Plane(new THREE.Vector3(0, 1, 0), 0);

  constructor(canvas: HTMLCanvasElement, font: string, preserve = false) {
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: false, powerPreference: "high-performance", stencil: false, preserveDrawingBuffer: preserve });
    this.renderer.outputColorSpace = THREE.LinearSRGBColorSpace;
    this.post = new Post(this.renderer, 4);
    shared.uNoise.value = makeNoiseTexture();
    const atlas = makeGlyphAtlas();
    this.shadows = new DecalBatch(atlas, 700, -6);
    this.decals = new DecalBatch(atlas, 400, -4);
    this.orbs = new OrbBatch(atlas, 1100, true, 7);
    this.over = new OrbBatch(atlas, 200, false, 18);
    this.numbers = new NumberBatch(font);
    for (const id of ENEMY_IDS) {
      const m = Models.enemyModel(id);
      const b = new EntityBatch(m.geo, ENEMIES[id].behaviour === "boss" ? 1 : 300, m.anim, m.rim);
      this.enemies.set(id, b);
      this.scene.add(b.mesh);
    }
    for (const id of Object.keys(MAGES) as MageId[]) {
      const b = new EntityBatch(Models.mageModel(id), 1, Models.MAGE_ANIM, 0xbfd0ff);
      this.mages.set(id, b);
      this.scene.add(b.mesh);
    }
    const item = (geo: THREE.InstancedBufferGeometry, n: number, rim: number): EntityBatch => {
      const b = new EntityBatch(geo, n, ITEM_ANIM, rim);
      this.scene.add(b.mesh);
      return b;
    };
    this.items = {
      xp: item(Models.gemModel(), 480, 0xffffff), heart: item(Models.heartModel(), 20, 0xffc0d0), magnet: item(Models.magnetModel(), 20, 0xffc0c0),
      bomb: item(Models.bombModel(), 20, 0xa0c0ff), ink: item(Models.inkModel(), 120, 0xc0a0ff), chest: item(Models.chestModel(), 20, 0xffe0a0),
    };
    for (const b of [this.shadows, this.decals, this.segments, this.orbs, this.over, this.particles, this.numbers]) this.scene.add(b.mesh);
  }

  // ───────────────────────────── Réglages ─────────────────────────────

  setQuality(q: Quality, scale = 1): void {
    this.quality = q;
    this.scale = scale;
    this.post.bloom = q > 0;
    this.post.setSamples(q === 2 ? 4 : 0);
    this.detailKey = "";
    this.resize(this.w, this.h);
  }

  get currentQuality(): Quality {
    return this.quality;
  }

  resize(w: number, h: number): void {
    this.w = Math.max(1, w);
    this.h = Math.max(1, h);
    const max = this.quality === 2 ? 2 : this.quality === 1 ? 1.35 : 1;
    const ratio = Math.min(window.devicePixelRatio || 1, max) * this.scale;
    this.renderer.setPixelRatio(ratio);
    this.renderer.setSize(this.w, this.h, false);
    this.post.setSize(Math.round(this.w * ratio), Math.round(this.h * ratio));
    const aspect = this.w / this.h;
    this.camera.aspect = aspect;
    this.camera.updateProjectionMatrix();
    // En portrait, on recule pour garder une largeur de jeu suffisante.
    this.distance = Math.max(23, 13.5 / (2 * Math.tan(THREE.MathUtils.degToRad(17)) * aspect));
    this.strokes.resize(this.w, this.h);
  }

  /** Prépare le décor d'un monde. */
  setStage(stage: StageId): void {
    this.clearEffects();
    this.propKey = this.detailKey = "";
    if (this.stage === stage) return;
    this.stage = stage;
    if (this.ground) {
      this.scene.remove(this.ground.mesh);
      this.ground.dispose();
    }
    for (const p of this.props) {
      this.scene.remove(p.batch.mesh);
      p.batch.dispose();
    }
    for (const d of this.details) {
      this.scene.remove(d.mesh);
      d.dispose();
    }
    const look = LOOKS[stage];
    shared.uMoon.value.set(look.moon);
    shared.uSky.value.set(look.sky);
    shared.uBounce.value.set(look.bounce);
    shared.uFog.value.set(look.fog);
    this.lampColor.set(look.lamp);
    this.scene.background = new THREE.Color(look.fog);
    this.ground = new Ground(stage);
    this.scene.add(this.ground.mesh);
    this.props = Models.propModels(stage).map((m) => {
      const batch = new EntityBatch(m.geo, 48, m.anim, m.rim, true);
      this.scene.add(batch.mesh);
      return { batch, lightY: m.lightY ?? 1, ...(m.light !== undefined ? { light: new THREE.Color(m.light) } : {}) };
    });
    this.details = Models.detailModels(stage).map((m) => {
      const batch = new EntityBatch(m.geo, 420, m.anim, m.rim);
      this.scene.add(batch.mesh);
      return batch;
    });
    this.post.warm(this.scene, this.camera);
  }

  clearEffects(): void {
    for (const l of [this.splats, this.rings, this.circles, this.cones, this.arcs, this.flashes]) l.length = 0;
    this.numbers.clear();
    this.strokes.clear();
    this.trauma = this.hurtFx = this.flashFx = this.shockFx = this.grayFx = this.zoomIn = this.bossIntro = 0;
  }

  shake(amount: number): void {
    this.trauma = Math.min(1, this.trauma + (this.reducedMotion ? amount * 0.25 : amount));
  }

  // ───────────────────────────── Projection ─────────────────────────────

  toGround(px: number, py: number): { x: number; z: number } {
    this.ray.setFromCamera(new THREE.Vector2((px / this.w) * 2 - 1, 1 - (py / this.h) * 2), this.camera);
    const v = new THREE.Vector3();
    if (!this.ray.ray.intersectPlane(this.plane, v)) return { x: this.look.x, z: this.look.z - 12 };
    return { x: v.x, z: v.z };
  }

  toScreen(x: number, y: number, z: number): { x: number; y: number } {
    const v = new THREE.Vector3(x, y, z).project(this.camera);
    return { x: ((v.x + 1) / 2) * this.w, y: ((1 - v.y) / 2) * this.h };
  }

  /** Traduit un tracé à l'écran en visée au sol. */
  aimFrom(points: readonly Pt[], glyph: GlyphId): CastAim {
    const g = points.map((p) => this.toGround(p.x, p.y));
    let x = 0;
    let z = 0;
    for (const p of g) {
      x += p.x / g.length;
      z += p.z / g.length;
    }
    const a = g[0]!;
    const b = g[g.length - 1]!;
    let dx = b.x - a.x;
    let dz = b.z - a.z;
    if (glyph === "vee") {
      // Le V pointe vers son sommet : le point le plus éloigné de la corde.
      const mx = (a.x + b.x) / 2;
      const mz = (a.z + b.z) / 2;
      let far = -1;
      for (const p of g) {
        const d = Math.hypot(p.x - mx, p.z - mz);
        if (d > far) {
          far = d;
          dx = p.x - mx;
          dz = p.z - mz;
        }
      }
    }
    const l = Math.hypot(dx, dz) || 1;
    let radius = 0;
    for (const p of g) radius += Math.hypot(p.x - x, p.z - z) / g.length;
    return { x, z, dx: dx / l, dz: dz / l, radius: radius * 1.2 };
  }

  // ───────────────────────────── Effets ─────────────────────────────

  private flash(x: number, y: number, z: number, r: number, color: number, power: number, decay: number): void {
    if (this.flashes.length > 24) this.flashes.shift();
    this.flashes.push({ x, y, z, r, color: new THREE.Color(color), power, decay });
  }

  burst(x: number, y: number, z: number, n: number, color: number, speed: number, o: { shape?: number; size?: number; life?: number; gravity?: number; up?: number; drag?: number; glow?: number; spread?: number; grow?: number } = {}): void {
    const count = this.quality === 0 ? Math.ceil(n * 0.4) : this.reducedMotion ? Math.ceil(n * 0.5) : n;
    for (let i = 0; i < count; i++) {
      const a = Math.random() * Math.PI * 2;
      const k = Math.sqrt(Math.random()) * speed;
      const s = o.spread ?? 0.2;
      this.particles.add({
        x: x + rnd(-s, s), y: y + rnd(0, s), z: z + rnd(-s, s), color, shape: o.shape ?? Shape.dot,
        vx: Math.sin(a) * k, vz: Math.cos(a) * k, vy: rnd(0.2, 1) * (o.up ?? speed * 0.7),
        life: (o.life ?? 0.6) * rnd(0.6, 1.3), size: (o.size ?? 0.14) * rnd(0.6, 1.4), gravity: o.gravity ?? -9, drag: o.drag ?? 2,
        glow: o.glow ?? 1.6, grow: o.grow ?? 0.3,
      });
    }
  }

  private splat(x: number, z: number, r: number, color: number): void {
    if (this.splats.length > (this.quality === 0 ? 50 : 130)) this.splats.shift();
    this.splats.push({ x, z, r, color, rot: Math.random() * 6.28, seed: Math.random(), t: 0 });
  }

  handle(e: GameEvent, world: World): void {
    const p = world.player;
    switch (e.k) {
      case "hit": {
        const col = e.element === "bolt" ? 0xfff2c0 : e.element === "fire" ? 0xffa24a : e.element === "storm" ? 0xcbb4ff : e.element === "frost" ? 0xb8e6ff : e.element === "void" ? 0xf0a0ff : e.element === "star" ? 0xfff3b0 : e.element === "life" ? 0xffa8c4 : e.element === "ward" ? 0x9af4ff : 0xffe08a;
        if (this.numberBudget > 0 && this.showNumbers && e.amount >= 1) {
          this.numberBudget -= e.crit ? 0.5 : 1;
          const v = Math.round(e.amount);
          this.numbers.show(e.x + rnd(-0.3, 0.3), 1.2, e.z, v >= 10000 ? `${(v / 1000).toFixed(1)}k` : `${v}${e.crit ? "!" : ""}`, e.crit ? 0xffd23a : col, e.crit ? 0.42 : 0.27);
        }
        if (Math.random() < 0.35) this.burst(e.x, 0.6, e.z, 2, col, 4, { shape: Shape.spark, size: 0.09, life: 0.3 });
        break;
      }
      case "kill": {
        const c = ENEMIES[e.type].color;
        this.burst(e.x, 0.5, e.z, e.elite ? 40 : 9, c, e.elite ? 8 : 4.5, { size: 0.16 * e.scale, life: 0.55, gravity: -14, up: 5 });
        this.burst(e.x, 0.5, e.z, e.elite ? 16 : 3, c, 3, { shape: Shape.smoke, size: 0.5 * e.scale, life: 0.5, gravity: 1, up: 1, grow: 2, glow: 0.7 });
        this.splat(e.x, e.z, ENEMIES[e.type].radius * e.scale * rnd(1.3, 1.9), c);
        if (e.elite) {
          this.shake(0.4);
          this.rings.push({ x: e.x, z: e.z, r: 5, color: 0xffd76a, t: 0, dur: 0.5 });
          this.flash(e.x, 1.5, e.z, 9, 0xffd76a, 5, 4);
        }
        break;
      }
      case "splat":
        this.splat(e.x, e.z, e.r, e.color);
        this.burst(e.x, 0.4, e.z, 5, e.color, 4, { size: 0.16 });
        break;
      case "cast": {
        const c = SPELLS[e.glyph].color;
        const idx = ["line", "circle", "zigzag", "triangle", "vee", "spiral", "heart", "star"].indexOf(e.glyph);
        const perfect = e.accuracy >= 0.9;
        this.circles.push({ x: p.x, z: p.z, r: perfect ? 2 : 1.6, color: c, glyph: idx, t: 0, follow: true });
        if (e.glyph === "triangle" || e.glyph === "spiral") this.circles.push({ x: e.x, z: e.z, r: Math.max(2, e.radius), color: c, glyph: idx, t: 0, follow: false });
        this.flash(p.x, 1.6, p.z, 9, c, perfect ? 2.6 : 1.8, 4);
        this.burst(p.x, 1, p.z, perfect ? 34 : 14, c, 6, { shape: Shape.spark, size: 0.12, life: 0.5, gravity: -3 });
        this.shake(e.glyph === "line" ? 0.16 : 0.24);
        if (perfect) {
          this.flashFx = Math.max(this.flashFx, 0.1);
          this.shockFx = 1;
          this.rings.push({ x: p.x, z: p.z, r: 4.5, color: c, t: 0, dur: 0.35 });
        }
        if (e.glyph === "vee") {
          this.cones.push({ x: p.x, z: p.z, r: e.radius, rot: -Math.atan2(e.dx, -e.dz), t: 0 });
          const a = Math.atan2(e.dx, e.dz);
          for (let i = 0; i < (this.quality === 0 ? 24 : 60); i++) {
            const b = a + rnd(-0.58, 0.58);
            const s = rnd(8, 19);
            this.particles.add({ x: p.x, y: rnd(0.3, 1.1), z: p.z, color: i % 3 ? 0xbfe8ff : 0xffffff, shape: i % 2 ? Shape.shard : Shape.spark, vx: Math.sin(b) * s, vz: Math.cos(b) * s, vy: rnd(0, 2.5), life: rnd(0.4, 0.8), size: rnd(0.08, 0.2), gravity: -4, drag: 1.6, glow: 1.5 });
          }
        }
        if (e.glyph === "heart") for (let i = 0; i < 24; i++) this.particles.add({ x: p.x + rnd(-1.4, 1.4), y: rnd(0, 0.6), z: p.z + rnd(-1.4, 1.4), color: 0xff8fb0, shape: Shape.dot, vx: 0, vy: rnd(1.5, 4), vz: 0, life: rnd(0.6, 1.2), size: rnd(0.12, 0.26), gravity: 0, drag: 1 });
        break;
      }
      case "chain":
        this.arcs.push({ pts: e.points, color: e.color, t: 0, seed: Math.random() * 99 });
        for (const q of e.points.slice(1, 7)) {
          this.flash(q.x, 1, q.z, 5, e.color, 3, 7);
          this.burst(q.x, 0.7, q.z, 5, e.color, 5, { shape: Shape.spark, size: 0.1, life: 0.35 });
        }
        this.shake(e.points.length > 3 ? 0.2 : 0.05);
        break;
      case "explode": {
        this.rings.push({ x: e.x, z: e.z, r: e.r * 1.15, color: e.color, t: 0, dur: 0.42 });
        const n = e.big ? 40 : 16;
        this.burst(e.x, 0.4, e.z, n, e.color, e.r * 3.2, { size: 0.22, life: 0.6, up: 6, gravity: -11, drag: 2.5 });
        this.burst(e.x, 0.5, e.z, e.big ? 12 : 5, e.color, e.r * 1.6, { shape: Shape.smoke, size: 0.9, life: 0.7, grow: 2.2, gravity: 1.5, up: 2, glow: 0.6, spread: e.r * 0.4 });
        this.flash(e.x, 1.2, e.z, e.r * 3 + 2, e.color, e.big ? 6 : 3.5, 4.5);
        this.shake(e.big ? 0.36 : 0.14);
        break;
      }
      case "nova":
        this.rings.push({ x: e.x, z: e.z, r: e.r * 1.1, color: e.color, t: 0, dur: 0.5 });
        this.rings.push({ x: e.x, z: e.z, r: e.r * 0.75, color: 0xffffff, t: 0, dur: 0.32 });
        this.burst(e.x, 0.3, e.z, 30, e.color, e.r * 3, { shape: Shape.spark, size: 0.14, life: 0.5, gravity: 0 });
        this.flash(e.x, 1.2, e.z, e.r * 3, e.color, 5, 4);
        break;
      case "bolt":
        this.burst(p.x, 1.1, p.z, 2, 0xffe6a0, 2, { size: 0.1, life: 0.2 });
        break;
      case "pickup":
        if (e.kind === "xp") this.burst(e.x, 0.7, e.z, 3, 0x7affd8, 2.4, { size: 0.09, life: 0.3, gravity: 0 });
        else {
          const c = e.kind === "heart" ? 0xff7a9a : e.kind === "ink" ? 0xa88aff : e.kind === "chest" ? 0xffd76a : 0x9fd8ff;
          this.burst(e.x, 0.7, e.z, 18, c, 5, { shape: Shape.spark, size: 0.12, life: 0.5 });
          this.rings.push({ x: e.x, z: e.z, r: 1.8, color: c, t: 0, dur: 0.35 });
        }
        if (e.kind === "magnet") this.rings.push({ x: e.x, z: e.z, r: 14, color: 0xff7a8a, t: 0, dur: 0.8 });
        if (e.kind === "bomb") {
          this.flashFx = 0.4;
          this.shake(0.8);
        }
        break;
      case "levelup":
        this.rings.push({ x: p.x, z: p.z, r: 4.5, color: 0xffe27a, t: 0, dur: 0.6 });
        for (let i = 0; i < 40; i++) {
          const a = (i / 40) * 6.28;
          this.particles.add({ x: p.x + Math.sin(a) * 1.1, y: 0.1, z: p.z + Math.cos(a) * 1.1, color: 0xffe27a, shape: Shape.spark, vx: 0, vy: rnd(4, 9), vz: 0, life: rnd(0.5, 1), size: 0.13, gravity: -3, drag: 1 });
        }
        this.flash(p.x, 2, p.z, 10, 0xffe27a, 5, 2.5);
        break;
      case "hurt":
        this.hurtFx = 1;
        this.shake(0.5);
        this.burst(p.x, 0.9, p.z, 14, 0xff4a5a, 5, { size: 0.14, life: 0.4 });
        if (this.showNumbers) this.numbers.show(p.x, 2, p.z, `${Math.round(e.amount)}`, 0xff5a6a, 0.4);
        break;
      case "block":
        this.shake(0.25);
        this.rings.push({ x: p.x, z: p.z, r: 2.4, color: 0x6af0ff, t: 0, dur: 0.3 });
        this.burst(p.x, 0.9, p.z, 20, 0x9af8ff, 7, { shape: Shape.shard, size: 0.12, life: 0.45 });
        this.flash(p.x, 1.4, p.z, 6, 0x6af0ff, 4, 5);
        break;
      case "heal":
        if (this.showNumbers) this.numbers.show(p.x, 2, p.z, `+${Math.round(e.amount)}`, 0x7aff9a, 0.38);
        break;
      case "dash":
        for (let i = 0; i < 12; i++) this.particles.add({ x: e.x + rnd(-0.3, 0.3), y: rnd(0.1, 1.3), z: e.z + rnd(-0.3, 0.3), color: 0xbfd0ff, shape: Shape.spark, vx: e.dx * rnd(4, 12), vy: rnd(0, 0.6), vz: e.dz * rnd(4, 12), life: 0.35, size: 0.12, gravity: 0, drag: 3 });
        break;
      case "seal":
        this.shake(e.boss ? 0.5 : 0.35);
        this.shockFx = 1;
        this.rings.push({ x: e.x, z: e.z, r: 3.2, color: SPELLS[e.glyph].color, t: 0, dur: 0.4 });
        this.burst(e.x, 2, e.z, 30, SPELLS[e.glyph].color, 7, { shape: Shape.shard, size: 0.16, life: 0.7, up: 6 });
        this.flash(e.x, 2, e.z, 8, SPELLS[e.glyph].color, 6, 4);
        if (e.left === 0) this.flashFx = Math.max(this.flashFx, e.boss ? 0.35 : 0.15);
        break;
      case "bossIn":
        this.bossIntro = 1;
        this.shake(0.7);
        this.burst(e.x, 0.3, e.z, 70, ENEMIES[e.type].color, 12, { size: 0.3, life: 1, up: 9 });
        this.flash(e.x, 3, e.z, 16, ENEMIES[e.type].color, 8, 1.4);
        break;
      case "bossPhase":
        this.shake(0.8);
        this.flashFx = 0.25;
        this.rings.push({ x: e.x, z: e.z, r: 12, color: 0xffffff, t: 0, dur: 0.8 });
        break;
      case "bossDown":
        this.shake(1);
        this.flashFx = 0.8;
        this.shockFx = 2;
        for (let i = 0; i < 4; i++) this.rings.push({ x: e.x, z: e.z, r: 5 + i * 4, color: i % 2 ? 0xffffff : ENEMIES[e.type].color, t: -i * 0.12, dur: 0.8 });
        this.burst(e.x, 1.5, e.z, 200, ENEMIES[e.type].color, 16, { size: 0.34, life: 1.4, up: 14 });
        this.burst(e.x, 1.5, e.z, 90, 0xffe27a, 12, { shape: Shape.spark, size: 0.24, life: 1.6, up: 16 });
        this.splat(e.x, e.z, 5.5, ENEMIES[e.type].color);
        this.flash(e.x, 3, e.z, 24, 0xffffff, 12, 1.1);
        break;
      case "slam":
        this.rings.push({ x: e.x, z: e.z, r: e.r * 1.2, color: 0xff6a4a, t: 0, dur: 0.35 });
        this.burst(e.x, 0.2, e.z, 14, 0xff8a5a, e.r * 3, { size: 0.18, life: 0.4 });
        this.shake(0.16);
        break;
      case "revive":
        this.flashFx = 0.7;
        this.shake(0.6);
        this.rings.push({ x: p.x, z: p.z, r: 9, color: 0xff9ac0, t: 0, dur: 0.8 });
        this.burst(p.x, 1, p.z, 80, 0xffb0d0, 10, { size: 0.22, life: 1, up: 8 });
        break;
      case "dead":
        this.shake(0.9);
        this.burst(p.x, 1, p.z, 90, MAGES[world.config.mage].robe, 9, { size: 0.22, life: 1.3, up: 8 });
        this.splat(p.x, p.z, 2.4, 0x3a2a8a);
        break;
      default:
        break;
    }
  }

  // ───────────────────────────── Image ─────────────────────────────

  /**
   * @param alpha  fraction de tick écoulée, pour l'interpolation
   * @param dt     temps réel écoulé
   * @param gdt    temps de jeu écoulé (ralenti pendant le tracé)
   * @param focus  concentration du joueur (0..1)
   */
  frame(world: World, alpha: number, dt: number, gdt: number, focus: number): void {
    const p = world.player;
    const px = lerp(p.px, p.x, alpha);
    const pz = lerp(p.pz, p.z, alpha);
    shared.uTime.value += gdt;
    const t = shared.uTime.value;
    this.numberBudget = Math.min(10, this.numberBudget + dt * 60);

    this.moveCamera(world, px, pz, dt, focus);
    shared.uFocus.value.set(px, 0, pz);
    shared.uFogRange.value.set(this.distance * 0.62, this.distance * 1.25);
    this.updateProps(world, px, pz);

    for (const b of this.enemies.values()) b.begin();
    for (const b of this.mages.values()) b.begin();
    for (const b of Object.values(this.items)) b.begin();
    this.shadows.begin();
    this.decals.begin();
    this.segments.begin();
    this.orbs.begin();
    this.over.begin();

    // Taches d'encre laissées au sol.
    for (const s of this.splats) {
      s.t += gdt;
      const a = Math.min(1, (16 - s.t) / 4);
      const grow = Math.min(1, 0.55 + s.t * 5);
      if (a > 0) this.shadows.push(Decal.splat, s.x, s.z, s.r * grow, s.color, a * 0.85, 0, s.rot, s.seed, 0.015);
    }
    while (this.splats.length && this.splats[0]!.t > 16) this.splats.shift();

    // Mage.
    const dead = world.phase === "dead";
    if (!dead) {
      const run = Math.min(1, Math.hypot(p.vx, p.vz) / world.moveSpeed);
      const blink = p.invuln > 0 && p.dash <= 0 && p.hp < p.maxHp && Math.sin(t * 40) > 0.3 ? 0.55 : 0;
      this.walk += gdt * (0.25 + run * 0.95);
      this.shadows.push(Decal.shadow, px, pz, 0.85, 0, 0.5);
      this.mages.get(world.config.mage)!.push(px, 0, pz, this.turn(p.yaw, dt), 1.12, this.walk, blink, 0, Math.min(1, p.castTime * 4), run + (p.dash > 0 ? 1.4 : 0), 0, 0);
      if (p.shieldTime > 0) {
        const s = p.shieldTime < 1.2 ? 0.55 + 0.45 * Math.sin(t * 18) : 1;
        this.orbs.push(Orb.bubble, px, 0.95, pz, 1.55 + 0.04 * Math.sin(t * 5), 0x6af0ff, s);
        for (let i = 0; i < p.shield; i++) {
          const a = t * 2.2 + (i / p.shield) * 6.283;
          this.orbs.push(Orb.star, px + Math.sin(a) * 1.35, 0.8, pz + Math.cos(a) * 1.35, 0.42, 0x9af8ff, 1, t * 3);
        }
      }
      if (p.dash > 0) this.burst(px, 0.8, pz, 2, MAGES[world.config.mage].robe, 1, { size: 0.35, life: 0.3, gravity: 0, glow: 0.9 });
    } else this.grayFx = Math.min(1, this.grayFx + dt * 1.4);

    this.drawEnemies(world, alpha, t);
    this.drawPickups(world, alpha, t);
    this.drawShots(world, alpha, gdt);
    this.drawZones(world, t, gdt);
    this.drawTransient(dt, gdt, px, pz, t);
    this.ambient(px, pz, gdt);
    this.updateLights(world, px, pz, dt, t);

    for (const b of this.enemies.values()) b.end();
    for (const b of this.mages.values()) b.end();
    for (const b of Object.values(this.items)) b.end();
    this.shadows.end();
    this.decals.end();
    this.segments.end();
    this.orbs.end();
    this.over.end();
    this.particles.flush();
    this.numbers.update(gdt * 0.6 + dt * 0.4);
    this.strokes.update(dt);
    this.ground!.setArena(world.arena);

    this.hurtFx = Math.max(0, this.hurtFx - dt * 2.4);
    this.flashFx = Math.max(0, this.flashFx - dt * 2.6);
    this.shockFx = Math.max(0, this.shockFx - dt * 4);
    this.focusFx += (focus - this.focusFx) * Math.min(1, dt * 12);
    const u = this.post.composite.uniforms;
    const low = dead ? 0 : Math.max(0, 0.35 - p.hp / p.maxHp) * 1.6 * (0.75 + 0.25 * Math.sin(t * 6));
    u.uHurt!.value = Math.min(1, this.hurtFx * 0.8 + low);
    u.uFlash!.value = this.reducedMotion ? this.flashFx * 0.25 : this.flashFx * 0.7;
    u.uFocusFx!.value = this.focusFx;
    u.uShock!.value = this.reducedMotion ? 0 : this.shockFx;
    u.uGray!.value = this.grayFx;
    this.post.render(this.scene, this.camera, this.strokes.scene, this.strokes.camera);
  }

  private walk = 0;
  private yaw = 0;
  private turn(want: number, dt: number): number {
    const d = Math.atan2(Math.sin(want - this.yaw), Math.cos(want - this.yaw));
    this.yaw += d * Math.min(1, dt * 14);
    return this.yaw;
  }

  private moveCamera(world: World, px: number, pz: number, dt: number, focus: number): void {
    const p = world.player;
    let tx = px + p.vx * 0.12;
    let tz = pz + p.vz * 0.12;
    if (world.boss && world.arena) {
      // Pendant le boss, on cadre à la fois le mage, le boss et l'arène.
      tx = lerp(lerp(tx, world.boss.x, 0.32), world.arena.x, 0.2);
      tz = Math.max(pz - 4.2, lerp(lerp(tz, world.boss.z, 0.36), world.arena.z, 0.2) - 1);
    }
    if (this.look.distanceToSquared(new THREE.Vector3(tx, 0, tz)) > 900) this.look.set(tx, 0, tz);
    const k = 1 - Math.exp(-dt * 9);
    this.look.x += (tx - this.look.x) * k;
    this.look.z += (tz - this.look.z) * k;
    this.zoomIn += ((world.phase === "dead" ? 0.34 : focus * 0.035) - (world.boss ? 0.34 : 0) - this.zoomIn) * Math.min(1, dt * 5);
    if (this.bossIntro > 0) this.bossIntro = Math.max(0, this.bossIntro - dt * 0.6);
    const d = this.distance * (1 - this.zoomIn);
    const pitch = 0.98;
    this.trauma = Math.max(0, this.trauma - dt * 1.7);
    const s = this.trauma * this.trauma * 0.75;
    const n = performance.now() * 0.001;
    const sx = Math.sin(n * 61) * s + Math.sin(n * 37 + 1) * s * 0.6;
    const sy = Math.cos(n * 53) * s + Math.sin(n * 43 + 2) * s * 0.6;
    this.camPos.set(this.look.x + sx, Math.sin(pitch) * d + sy * 0.6, this.look.z + Math.cos(pitch) * d + sy);
    this.camera.position.copy(this.camPos);
    this.camera.lookAt(this.look.x + sx * 0.6, 0.4, this.look.z + sy * 0.6);
    const c = this.cinematic;
    if (c) {
      this.camera.fov = c.fov;
      this.camera.updateProjectionMatrix();
      this.camera.position.set(c.x, c.y, c.z);
      this.camera.lookAt(c.tx, c.ty, c.tz);
    }
    this.camera.updateMatrixWorld();
    // Dimensions visibles au sol, pour l'apparition hors champ.
    const far = this.toGround(0, 0);
    const near = this.toGround(this.w, this.h);
    const mid = this.toGround(0, this.h * 0.35);
    world.view.x = Math.min(24, Math.max(6, Math.abs(mid.x - px)));
    world.view.z = Math.min(20, Math.max(7, Math.max(Math.abs(far.z - pz), Math.abs(near.z - pz)) * 0.94));
  }

  private updateProps(world: World, px: number, pz: number): void {
    const cx = Math.floor(px / CELL);
    const cz = Math.floor(pz / CELL);
    const reachX = Math.ceil((world.view.x + 6) / CELL);
    const reachZ = Math.ceil((world.view.z + 7) / CELL);
    const key = `${cx},${cz},${reachX},${reachZ},${world.obstacles.clearing ? 1 : 0},${world.config.seed}`;
    if (key !== this.propKey) {
      this.propKey = key;
      this.propLights.length = 0;
      for (const b of this.props) b.batch.begin();
      for (let i = cx - reachX; i <= cx + reachX; i++)
        for (let j = cz - reachZ; j <= cz + reachZ; j++) {
          const o = world.obstacles.at(i, j);
          if (!o) continue;
          const b = this.props[o.variant]!;
          b.batch.push(o.x, 0, o.z, o.variant === 1 && this.stage === "library" ? Math.sin(o.yaw) * 0.6 : o.yaw, o.scale, o.yaw * 3);
          if (b.light) this.propLights.push({ x: o.x, y: b.lightY * o.scale, z: o.z, color: b.light });
        }
      for (const b of this.props) b.batch.end();
    }
    const dx = Math.floor(px / (DETAIL * 2));
    const dz = Math.floor(pz / (DETAIL * 2));
    const dkey = `${dx},${dz},${Math.round(world.view.x)},${this.quality}`;
    if (dkey !== this.detailKey) {
      this.detailKey = dkey;
      for (const b of this.details) b.begin();
      const rx = Math.ceil((world.view.x + 4) / DETAIL);
      const rz = Math.ceil((world.view.z + 4) / DETAIL);
      const density = (this.stage === "meadow" ? 0.72 : this.stage === "ember" ? 0.4 : 0.26) * (this.quality === 0 ? 0.35 : 1);
      const ox = dx * 2;
      const oz = dz * 2;
      for (let i = ox - rx; i <= ox + rx; i++)
        for (let j = oz - rz; j <= oz + rz; j++) {
          const h = hash2(i, j, 77);
          if (h > density) continue;
          const v = hash2(i, j, 78);
          const kind = v < 0.68 ? 0 : v < 0.86 ? 1 : 2;
          const s = 0.7 + 0.7 * hash2(i, j, 79);
          this.details[this.stage === "library" && kind === 0 && v > 0.4 ? 2 : kind]!.push(
            (i + hash2(i, j, 80)) * DETAIL, 0, (j + hash2(i, j, 81)) * DETAIL, hash2(i, j, 82) * 6.28, s, h * 30);
        }
      for (const b of this.details) b.end();
    }
  }

  private drawEnemies(world: World, alpha: number, t: number): void {
    const p = world.player;
    for (const e of world.enemies) {
      const x = lerp(e.px, e.x, alpha);
      const z = lerp(e.pz, e.z, alpha);
      const boss = e === world.boss;
      const born = Math.min(1, e.age * (boss ? 1.2 : 4));
      const lift = boss ? (world.brain?.height ?? 0) : e.def.flying ? 0.25 : 0;
      const y = boss && e.age < 0.85 ? (1 - born) ** 2 * 14 : lift;
      const scale = boss ? 1 : e.scale * (0.35 + 0.65 * born);
      let puff = 0;
      let act = 0;
      if (e.def.behaviour === "bomber" && e.state > 0) {
        puff = Math.sin(e.state * 34) * 0.12 + e.state * 0.25;
        act = 1;
      }
      if (e.def.behaviour === "ranged") puff = -e.state * 0.7;
      if (e.def.behaviour === "charge" && e.state === 1) puff = -0.12 + Math.sin(t * 50) * 0.03;
      if (boss) act = world.brain && !world.brain.staggered && world.brain.pattern !== "rest" ? 0.6 + 0.4 * Math.sin(t * 7) : 0.1;
      if (boss && world.brain?.staggered) puff = -0.22 + Math.sin(t * 5) * 0.03;
      const flash = Math.max(e.flash, e.def.behaviour === "bomber" && e.state > 0 ? 0.5 + 0.5 * Math.sin(e.state * 40) : 0);
      this.enemies.get(e.type)!.push(x, y, z, e.yaw, scale, e.phase, flash * (boss ? 0.3 : 0.5), Math.min(1, e.freeze * 3), act, 0, Math.min(1, e.burn), puff);
      const sr = e.radius * (boss ? 1.45 : 1.55) * (1 - Math.min(0.6, y * 0.07));
      this.shadows.push(Decal.shadow, x, z, sr, 0, 0.5 * (e.def.flying ? 0.7 : 1));
      if (e.elite) this.decals.push(Decal.ring, x, z, e.radius * 2, 0xffc23a, 0.55, 0.45, 0, 0);
      const top = boss ? (e.type === "inkking" ? 4.4 : 4.6) + y : (e.type === "brute" ? 2.3 : 1.5) * e.scale + 0.7;
      if (e.elite && e.seal.length === 0 && e.hp < e.maxHp) this.over.push(Orb.bar, x, top - 0.35, z, 0.9, 0xff5a6a, 1, e.hp / e.maxHp);
      if (e.seal.length > 0) {
        // Les glyphes à dessiner flottent au-dessus de la tête, le prochain en grand.
        const n = e.seal.length;
        const s = boss ? 0.95 : 0.72;
        let ox = -((n - 1) * s * 1.5) / 2;
        const bob = Math.sin(t * 4) * 0.08;
        for (let i = 0; i < n; i++) {
          const g = e.seal[i]!;
          const near = Math.hypot(x - p.x, z - p.z) < 22;
          if (near) this.over.push(i === 0 ? Orb.sealNext : Orb.seal, x + ox, top + bob, z, s * (i === 0 ? 1.12 + 0.07 * Math.sin(t * 7) : 0.74), SPELLS[g].color, i === 0 ? 1 : 0.8, 0, g);
          ox += s * 1.5;
        }
        this.orbs.push(Orb.bubble, x, e.radius * 0.9 + y, z, e.radius * (boss ? 1.9 : 1.75), boss ? 0xd8c0ff : 0xffd76a, 0.75 + 0.25 * Math.sin(t * 6));
      }
      if (e.stun > 0 && !boss) for (let i = 0; i < 3; i++) this.orbs.push(Orb.star, x + Math.sin(t * 6 + i * 2.09) * e.radius, top - 0.5, z + Math.cos(t * 6 + i * 2.09) * e.radius, 0.28, 0xffe27a, 1, t * 4);
      if (boss && world.brain?.staggered) for (let i = 0; i < 5; i++) this.orbs.push(Orb.star, x + Math.sin(t * 4 + i * 1.257) * 2, 3.6, z + Math.cos(t * 4 + i * 1.257) * 2, 0.6, 0xffe27a, 1, t * 4);
      if (e.burn > 0 && Math.random() < 0.12) this.particles.add({ x: x + rnd(-1, 1) * e.radius, y: rnd(0.2, 1) * e.scale, z: z + rnd(-1, 1) * e.radius, color: 0xff8a2a, shape: Shape.dot, vx: 0, vy: rnd(1, 2.4), vz: 0, life: 0.45, size: 0.2, gravity: 0, drag: 0 });
    }
  }

  private drawPickups(world: World, alpha: number, t: number): void {
    const xp = this.items.xp;
    for (const k of world.pickups) {
      const x = lerp(k.px, k.x, alpha);
      const z = lerp(k.pz, k.z, alpha);
      const born = Math.min(1, k.age * 5);
      const y = Math.sin(born * Math.PI) * 0.7 + (k.kind === "xp" ? 0.04 * Math.sin(t * 4 + k.x * 3) : 0.1 + 0.08 * Math.sin(t * 3 + k.x));
      if (k.kind === "xp") {
        const s = k.value >= 7 ? 1.55 : k.value >= 3 ? 1.2 : 0.92;
        xp.push(x, y, z, k.x * 9, s * born, t * 1.6 + k.x);
        this.orbs.push(Orb.glow, x, 0.35 + y, z, 0.55 * s, k.value >= 7 ? 0xff7ad8 : k.value >= 3 ? 0x7aa8ff : 0x4affc0, 0.75);
      } else {
        const item = this.items[k.kind];
        item.push(x, y, z, 0.3, born * (k.kind === "chest" ? 1.25 : 1.3), t * 1.4 + k.x);
        const c = k.kind === "heart" ? 0xff5a8a : k.kind === "ink" ? 0x8a6aff : k.kind === "chest" ? 0xffc83a : k.kind === "magnet" ? 0xff5a6a : 0x7ab8ff;
        this.orbs.push(Orb.glow, x, 0.6, z, k.kind === "chest" ? 1.8 : 1, c, 0.7);
        if (k.kind === "chest") {
          this.segments.push(x, 0, z, x, 7, z, 0.5, 0.15, 0xffc83a, 0.4 + 0.12 * Math.sin(t * 5));
          this.decals.push(Decal.ring, x, z, 1.3, 0xffd76a, 0.7, (t * 0.7) % 1);
        }
      }
      this.shadows.push(Decal.shadow, x, z, k.kind === "xp" ? 0.24 : 0.5, 0, 0.4);
    }
  }

  private drawShots(world: World, alpha: number, gdt: number): void {
    for (const b of world.bolts) {
      const x = lerp(b.px, b.x, alpha);
      const z = lerp(b.pz, b.z, alpha);
      this.orbs.push(Orb.glow, x, 0.9, z, 0.62, 0xffd98a, 1.4);
      this.segments.push(x, 0.9, z, x - b.vx * 0.055, 0.9, z - b.vz * 0.055, 0.17, 0.02, 0xffd76a, 0.9);
    }
    for (const b of world.bullets) {
      const x = lerp(b.px, b.x, alpha);
      const z = lerp(b.pz, b.z, alpha);
      this.orbs.push(Orb.bullet, x, 0.7, z, b.r * 2, b.color, 1);
      this.shadows.push(Decal.shadow, x, z, b.r * 1.3, 0, 0.35);
    }
    this.trail += gdt;
    const spray = this.trail > 0.012;
    if (spray) this.trail = 0;
    for (const l of world.lances) {
      const x = lerp(l.px, l.x, alpha);
      const z = lerp(l.pz, l.z, alpha);
      const a = Math.min(1, l.life * 6);
      const c = world.hasFusion("cometspear") ? 0xa8e4ff : SPELLS.line.color;
      this.segments.push(x, 0.8, z, x - l.dx * 3.6, 0.8, z - l.dz * 3.6, l.width * 0.62, 0.06, c, a);
      this.segments.push(x + l.dx * 0.9, 0.8, z + l.dz * 0.9, x - l.dx * 0.9, 0.8, z - l.dz * 0.9, 0.08, l.width * 0.5, 0xffffff, a);
      this.decals.push(Decal.glow, x, z, 2.6, c, 0.8 * a);
      if (spray) this.burst(x, 0.7, z, 2, c, 2.6, { shape: Shape.spark, size: 0.11, life: 0.4, gravity: -2 });
    }
  }

  private drawZones(world: World, t: number, gdt: number): void {
    for (const z of world.zones) {
      const fade = Math.min(1, z.t * 5, (z.duration - z.t) * 3);
      switch (z.kind) {
        case "fire":
          this.decals.push(Decal.fire, z.x, z.z, z.r * 1.08, 0xff8a3c, fade);
          if (Math.random() < gdt * 26) {
            const a = Math.random() * 6.28;
            const r = Math.sqrt(Math.random()) * z.r * 0.85;
            this.particles.add({ x: z.x + Math.sin(a) * r, y: 0.1, z: z.z + Math.cos(a) * r, color: Math.random() < 0.5 ? 0xff7a1a : 0xffc04a, shape: Shape.dot, vx: rnd(-0.3, 0.3), vy: rnd(1.4, 3.6), vz: rnd(-0.3, 0.3), life: rnd(0.4, 0.9), size: rnd(0.15, 0.42), gravity: 0, drag: 0.6 });
          }
          break;
        case "vortex": {
          const c = z.fused ? 0xff7a3c : SPELLS.spiral.color;
          this.decals.push(Decal.vortex, z.x, z.z, z.r * (0.75 + 0.25 * fade), c, fade, 0, 0, 0, 0.05);
          this.orbs.push(Orb.glow, z.x, 0.6, z.z, 1.4, c, 0.4 * fade);
          if (Math.random() < gdt * 60) {
            const a = Math.random() * 6.28;
            this.particles.add({ x: z.x + Math.sin(a) * z.r, y: rnd(0.1, 1.2), z: z.z + Math.cos(a) * z.r, color: c, shape: Shape.spark, vx: -Math.sin(a) * z.r * 1.5 + Math.cos(a) * 3, vy: 0.2, vz: -Math.cos(a) * z.r * 1.5 - Math.sin(a) * 3, life: 0.6, size: 0.14, gravity: 0, drag: 0 });
          }
          break;
        }
        case "telegraph":
          this.decals.push(Decal.telegraph, z.x, z.z, z.r, 0xff3a3a, Math.min(1, z.t * 8), z.t / z.duration, 0, 0, 0.04);
          break;
        case "star": {
          const k = z.t / z.duration;
          this.decals.push(Decal.target, z.x, z.z, z.r, SPELLS.star.color, Math.min(1, z.t * 9), k);
          const h = (1 - k) * 13;
          this.segments.push(z.x + h * 0.25, h, z.z, z.x + (h + 4) * 0.25, h + 4, z.z, 0.34, 0.02, SPELLS.star.color, 1);
          this.orbs.push(Orb.star, z.x + h * 0.25, h, z.z, 1.3, 0xfff3b0, 1.2, t * 9);
          break;
        }
        case "beam": {
          const warn = z.t < z.tick;
          const w = warn ? 0.05 + 0.03 * Math.sin(t * 40) : z.r * (1 + 0.14 * Math.sin(t * 34)) * Math.min(1, (z.t - z.tick) * 8, (z.duration - z.t) * 5);
          const len = warn ? z.len * Math.min(1, z.t * 2) : z.len;
          const c = z.owner ? world.boss?.type === "cinder" ? 0xff7a2a : 0xc878ff : 0xff5a5a;
          this.segments.push(z.x + z.dx * 1.2, 0.9, z.z + z.dz * 1.2, z.x + z.dx * len, 0.9, z.z + z.dz * len, w * 1.7, w * 1.7, c, warn ? 0.55 : 1.1);
          if (!warn) for (let i = 1; i < 5; i++) this.decals.push(Decal.glow, z.x + z.dx * i * 2.8, z.z + z.dz * i * 2.8, 1.9, c, 0.5);
          break;
        }
      }
    }
  }

  private drawTransient(dt: number, gdt: number, px: number, pz: number, t: number): void {
    const mid = (dt + gdt) / 2;
    const keep = <T extends { t: number }>(list: T[], alive: (e: T) => boolean): void => {
      let n = 0;
      for (const e of list) if (alive(e)) list[n++] = e;
      list.length = n;
    };
    for (const r of this.rings) {
      r.t += mid;
      const k = r.t / r.dur;
      if (k <= 0 || k >= 1) continue;
      this.decals.push(Decal.ring, r.x, r.z, r.r * (1 - (1 - k) ** 3), r.color, 1.2, k, 0, 0, 0.07);
    }
    keep(this.rings, (r) => r.t < r.dur);
    for (const c of this.circles) {
      c.t += mid;
      const k = c.t / 0.7;
      const grow = 1 - (1 - Math.min(1, k * 3)) ** 3;
      this.decals.push(Decal.magic, c.follow ? px : c.x, c.follow ? pz : c.z, c.r * (0.6 + 0.4 * grow), c.color, Math.max(0, 1 - k) * 1.1, 0, 0, c.glyph, 0.06);
    }
    keep(this.circles, (c) => c.t < 0.7);
    for (const c of this.cones) {
      c.t += mid;
      this.decals.push(Decal.cone, c.x, c.z, c.r, 0x8fd4ff, Math.max(0, 1 - c.t / 0.75) * 1.5, Math.min(1.2, c.t * 4), c.rot, 0, 0.05);
    }
    keep(this.cones, (c) => c.t < 0.75);
    for (const a of this.arcs) {
      a.t += mid;
      const k = a.t / 0.34;
      if (k >= 1) continue;
      const flick = Math.floor(a.t * 34);
      for (let i = 1; i < a.pts.length; i++) {
        const p0 = a.pts[i - 1]!;
        const p1 = a.pts[i]!;
        const len = Math.hypot(p1.x - p0.x, p1.z - p0.z);
        const n = Math.max(2, Math.min(7, Math.round(len * 1.4)));
        let ax = p0.x;
        let ay = i === 1 ? 1.2 : 0.7;
        let az = p0.z;
        for (let s = 1; s <= n; s++) {
          const q = s / n;
          const j = s === n ? 0 : 0.42;
          const h = (m: number): number => hash2(s * 7 + i * 131, m + flick * 17, Math.floor(a.seed * 100)) - 0.5;
          const bx = lerp(p0.x, p1.x, q) + h(1) * j * 2;
          const by = lerp(i === 1 ? 1.2 : 0.7, 0.7, q) + h(2) * j * 2;
          const bz = lerp(p0.z, p1.z, q) + h(3) * j * 2;
          this.segments.push(ax, ay, az, bx, by, bz, 0.26 * (1 - k * 0.5), 0.26 * (1 - k * 0.5), a.color, (1 - k) * 1.3);
          ax = bx;
          ay = by;
          az = bz;
        }
      }
    }
    keep(this.arcs, (a) => a.t < 0.34);
    void t;
  }

  /** Lucioles, braises ou poussières de papier qui flottent dans le décor. */
  private ambient(px: number, pz: number, gdt: number): void {
    if (!this.stage || this.quality === 0) return;
    this.ambientTimer += gdt * (this.stage === "ember" ? 26 : 13) * (this.reducedMotion ? 0.4 : 1);
    const look = LOOKS[this.stage];
    while (this.ambientTimer > 1) {
      this.ambientTimer -= 1;
      const ember = this.stage === "ember";
      const paper = this.stage === "library" && Math.random() < 0.35;
      this.particles.add({
        x: px + rnd(-15, 15), y: ember ? 0.1 : rnd(0.3, 3), z: pz + rnd(-12, 10), color: paper ? 0xffecc8 : Math.random() < 0.5 ? look.ambient : look.ambientB,
        shape: paper ? Shape.leaf : Shape.dot, vx: rnd(-0.6, 0.6), vy: ember ? rnd(0.8, 2.2) : paper ? -0.4 : rnd(-0.1, 0.4), vz: rnd(-0.6, 0.6),
        life: rnd(2, 4.5), size: paper ? 0.14 : rnd(0.05, 0.12), gravity: 0, drag: 0, glow: paper ? 0.7 : 1.5, grow: 1,
      });
    }
  }

  private updateLights(world: World, px: number, pz: number, dt: number, t: number): void {
    type L = { x: number; y: number; z: number; r: number; c: THREE.Color; i: number };
    const list: L[] = [];
    for (const f of this.flashes) {
      f.power -= f.power * f.decay * dt + dt * 0.4;
      if (f.power > 0.05) list.push({ x: f.x, y: f.y, z: f.z, r: f.r, c: f.color, i: f.power });
    }
    let n = 0;
    for (const f of this.flashes) if (f.power > 0.05) this.flashes[n++] = f;
    this.flashes.length = n;
    for (const z of world.zones) {
      if (z.kind === "fire") list.push({ x: z.x, y: 1, z: z.z, r: z.r * 2.4, c: FIRE, i: 1.3 + 0.3 * Math.sin(t * 13 + z.x) });
      if (z.kind === "vortex") list.push({ x: z.x, y: 1, z: z.z, r: z.r * 1.8, c: VOID, i: 0.9 });
    }
    if (world.boss) list.push({ x: world.boss.x, y: 3.5, z: world.boss.z + 1.5, r: 9, c: BOSSLIGHT, i: 1.5 });
    const near = this.propLights
      .map((l) => ({ l, d: Math.hypot(l.x - px, l.z - pz) }))
      .sort((a, b) => a.d - b.d)
      .slice(0, 3);
    for (const { l, d } of near) list.push({ x: l.x, y: l.y + 0.4, z: l.z, r: 5.5, c: l.color, i: 2.1 * Math.max(0, 1 - Math.max(0, d - 9) / 8) * (0.92 + 0.08 * Math.sin(t * 7 + l.x)) });
    list.sort((a, b) => b.i * b.r - a.i * a.r);
    const L = shared.uLights.value;
    const C = shared.uLightCol.value;
    // La lanterne du mage occupe toujours la première place.
    L[0]!.set(px, 2.6, pz + 0.6, 10.5);
    C[0]!.set(this.lampColor.r, this.lampColor.g, this.lampColor.b).multiplyScalar(world.phase === "dead" ? 0.4 : 1.05);
    for (let i = 1; i < MAX_LIGHTS; i++) {
      const s = list[i - 1];
      if (s) {
        L[i]!.set(s.x, s.y, s.z, s.r);
        C[i]!.set(s.c.r, s.c.g, s.c.b).multiplyScalar(s.i);
      } else {
        L[i]!.set(0, -50, 0, 1);
        C[i]!.set(0, 0, 0);
      }
    }
  }
}

const FIRE = new THREE.Color(0xff7a2a);
const VOID = new THREE.Color(0xc050ff);
const BOSSLIGHT = new THREE.Color(0xd0c8ff);
