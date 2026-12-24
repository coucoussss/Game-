import * as THREE from "three";
import { Post, type Look } from "./post";
import type { Enemy, Event, World } from "../core/world";
import { ENEMIES, type EnemyId } from "../data/enemies";
import type { WeaponId } from "../data/weapons";
import type { GLTF } from "three/examples/jsm/loaders/GLTFLoader.js";
import type { Assets, MapAssets } from "./assets";
import { Level } from "../core/collide";
import { MAPS } from "../data/maps";
import { People } from "./people";
import { Physics } from "../core/physics";
import { Debris } from "./debris";
import { Fx } from "./fx";
import { Robots } from "./robots";
import { ViewModel } from "./viewmodel";
import { MOODS, Yard, type Mood } from "./yard";

export type Quality = "low" | "medium" | "high";

const LOOKS: Record<Quality, Look> = { low: { ao: 0, bloom: 0.035, samples: 2, taps: 0 }, medium: { ao: 0.75, bloom: 0.04, samples: 4, taps: 8 }, high: { ao: 0.85, bloom: 0.04, samples: 4, taps: 14 } };

/** Assemble la scène, suit la simulation et dessine. */
export class Stage {
  readonly renderer: THREE.WebGLRenderer;
  readonly scene = new THREE.Scene();
  readonly camera = new THREE.PerspectiveCamera(74, 1, 0.05, 400);
  yard!: Yard;
  level!: Level;
  people: People | null = null;
  readonly robots: Robots;
  readonly view: ViewModel;
  readonly fx: Fx;
  fov = 74;
  shakeScale = 1;
  /** Sans arme à l'écran (résultats). */
  bare = false;
  quality: Quality = "high";
  scale = 1;
  onShell: () => void = () => undefined;
  phys!: Physics;
  debris!: Debris;
  private kind: Mood = "dusk";
  private readonly caches: THREE.Object3D[] = []; private readonly bombs: THREE.Object3D[] = [];
  private lean = 0; private dip = 0; private dipV = 0; private magT = -1;
  post!: Post;
  private shake = 0;
  private punch = 0;
  private roll = 0;
  private time = 0;
  private readonly pickups: THREE.Object3D[] = [];
  private readonly protos: Record<string, THREE.Object3D> = {};
  private readonly grenades: THREE.Object3D[] = [];
  private readonly a = new THREE.Vector3();
  private readonly b = new THREE.Vector3();
  private eyeY = 1.62;

  constructor(canvas: HTMLCanvasElement, private readonly assets: Assets) {
    const a = assets;
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: false, depth: false, powerPreference: "high-performance", stencil: false });
    const r = this.renderer;
    r.toneMapping = THREE.ACESFilmicToneMapping; r.toneMappingExposure = 0.92;
    r.shadowMap.enabled = true; r.shadowMap.type = THREE.PCFShadowMap;
    this.scene.fog = new THREE.FogExp2(0x8d8276, 0.0055);
    this.fx = new Fx(a.fx);
    this.scene.add(this.fx.group);
    this.build(a.map);
    this.robots = new Robots(a, this.yard); this.robots.phys = this.phys;
    this.scene.add(this.robots.group);
    this.view = new ViewModel(a.guns);
    this.camera.add(this.view.group);
    this.scene.add(this.camera);
    const get = (n: string): THREE.Object3D => a.props.scene.getObjectByName(n)!;
    this.protos = { health: get("medical_box"), grenade: get("stick_grenade"), ammo: get("ammo_box") };
    this.yard.sun.shadow.mapSize.set(2048, 2048);
  }

  get map(): MapAssets { return this.yard.map; }
  /** Décor, collisions, physique et objets libres de la carte. */
  private build(m: MapAssets): void {
    this.level = new Level(m.data.boxes, m.data.half[0], m.data.half[1], m.data.doors);
    this.yard = new Yard(this.assets, m, Math.min(16, this.renderer.capabilities.getMaxAnisotropy()));
    this.scene.add(this.yard.group);
    this.phys = new Physics(this.level); this.phys.onKnock = (x, y, z, v) => this.onKnock(x, y, z, v); this.fx.level = this.level;
    this.debris = new Debris(this.assets.props.scene, this.yard, this.phys, this.level, Object.values(m.data.spots).map((q) => [q[0]!, q[1]!] as const)); this.scene.add(this.debris.group);
    const [x, z, yaw] = MAPS[m.id].menu; this.menu = { ...this.menu, x, z, yaw };
  }
  /** Passe à une autre carte : l'ancienne libère sa mémoire avant l'arrivée de la nouvelle. */
  async enter(m: MapAssets): Promise<void> {
    if (m === this.yard.map) return;
    const size = this.yard.sun.shadow.mapSize.x; this.cast = null; this.fx.clear(); this.robots.reset(); this.debris.dispose(); this.yard.dispose(); this.renderer.renderLists.dispose();
    this.assets.map = m; this.build(m); this.yard.sun.shadow.mapSize.set(size, size); this.debris.shadows = this.quality === "high";
    this.light(); this.robots.move(this.yard, this.phys); this.people?.setEnv(this.yard.probe); this.mood(MAPS[m.id].mood);
    await this.renderer.compileAsync(this.scene, this.camera);
  }
  async addGuns(g: GLTF): Promise<void> { this.view.add(g); this.view.showAll(true); await this.renderer.compileAsync(this.scene, this.camera); this.view.showAll(false); }
  async addPeople(g: readonly GLTF[]): Promise<void> {
    this.people = new People(g); this.people.setEnv(this.yard.probe); this.scene.add(this.people.group);
    const c = this.camera.position; this.people.showAll(true, [c.x - Math.sin(this.camera.rotation.y) * 3, c.y, c.z - Math.cos(this.camera.rotation.y) * 3]); await this.renderer.compileAsync(this.scene, this.camera); this.people.showAll(false, [0, 0, 0]);
  }
  /** Reflets de la carte, donnés à tout ce qui bouge. */
  private light(): void {
    const hide = [this.robots?.group, this.view?.group, this.people?.group].filter((o): o is THREE.Group => !!o); for (const o of hide) o.visible = false;
    const f = this.scene.fog; this.scene.fog = null; this.yard.capture(this.renderer, this.scene); this.scene.fog = f; for (const o of hide) o.visible = true;
    const p = this.yard.probe!; this.fx.setEnv(p); this.view.setEnv(p);
    for (const o of [...Object.values(this.protos), this.debris.group]) o.traverse((q) => { const m = (q as THREE.Mesh).material as THREE.MeshStandardMaterial | undefined; if (m) { m.envMap = p; m.needsUpdate = true; } });
  }

  /** Capture des reflets et compilation des shaders pendant l'écran de chargement. */
  async warm(): Promise<void> {
    this.renderer.setSize(320, 180, false);
    this.light(); this.robots.warm();
    const m = this.menu; const at = [m.x - Math.sin(m.yaw) * 5, 1.6, m.z - Math.cos(m.yaw) * 5] as const;
    this.robots.showAll(true, at); this.view.showAll(true);
    this.camera.position.set(m.x, 1.6, m.z); this.camera.rotation.set(0, m.yaw, 0, "YXZ");
    await this.renderer.compileAsync(this.scene, this.camera);
    this.renderer.render(this.scene, this.camera);
    this.robots.showAll(false, at); this.view.showAll(false);
  }

  setQuality(q: Quality): void {
    this.quality = q;
    const s = this.yard.sun.shadow;
    const size = q === "high" ? 4096 : q === "medium" ? 2048 : 1536;
    if (s.mapSize.x !== size) { s.mapSize.set(size, size); s.map?.dispose(); s.map = null; }
    this.renderer.shadowMap.autoUpdate = q === "high";
    this.robots.shadows = this.debris.shadows = q === "high";
    this.renderer.shadowMap.needsUpdate = true;
    this.fx.density = q === "high" ? 1 : q === "medium" ? 0.8 : 0.45;
    this.yard.detail(q !== "low");
    this.post?.dispose(); this.post = new Post(this.renderer, LOOKS[q]);
    this.resize();
  }

  /** La toile suit l'écran ; la résolution interne suit la puissance de l'appareil. Dans une petite fenêtre, on calcule
   *  plus de pixels que l'écran n'en montre, puis on réduit : les bords et les textures fines restent nets. */
  resize(): void {
    const w = Math.max(1, window.innerWidth); const h = Math.max(1, window.innerHeight);
    const q = this.quality; const dpr = Math.min(devicePixelRatio, 2, Math.sqrt((q === "low" ? 1920 * 1080 : 2560 * 1440) / (w * h)));
    this.renderer.setPixelRatio(dpr); this.renderer.setSize(w, h, false);
    const out = w * h * dpr * dpr; const goal = q === "high" ? 2.5e6 : q === "medium" ? 1.5e6 : 0.85e6;
    const k = Math.max(q === "high" ? 0.8 : 0.66, Math.min(q === "low" ? 1 : 1.5, Math.sqrt(goal / out))) * dpr * this.scale;
    this.post.size(Math.max(2, Math.round(w * k)), Math.max(2, Math.round(h * k)));
    this.camera.aspect = w / h; this.camera.updateProjectionMatrix();
  }

  private rain = 0;
  mood(k: Mood): void { this.kind = k; this.yard.mood(k, this.scene, this.renderer); this.rain = MOODS[k].rain; this.renderer.shadowMap.needsUpdate = true; }
  private weather(dt: number): void {
    const c = this.camera.position;
    // Poussière en suspension : cendres au couchant, sable à midi, particules dans les couloirs.
    const dust = this.kind === "ember" ? 9 : this.kind === "noon" ? 7 : this.yard.indoor ? 6 : 3;
    if (dt > 0 && Math.random() < dust * dt * this.fx.density) { const a = Math.random() * 6.28; const r = 1.5 + Math.random() * 7; const hot = this.kind === "ember" && Math.random() < 0.4; this.fx.add({ x: c.x + Math.cos(a) * r, y: 0.3 + Math.random() * 2.8, z: c.z + Math.sin(a) * r, vx: 0.25 + Math.random() * 0.3, vy: hot ? 0.35 : 0.05, vz: (Math.random() - 0.5) * 0.3, life: 3.5, s0: hot ? 0.014 : 0.01, s1: 0.008, cell: 14, r: hot ? 4 : 0.7, gg: hot ? 1.2 : 0.65, b: hot ? 0.3 : 0.55, a: 0.5 }); }
    if (!this.rain) return;
    const n = 260 * dt * this.fx.density * 2;
    for (let i = 0; i < n; i++) {
      const x = c.x + (Math.random() - 0.5) * 22; const z = c.z + (Math.random() - 0.5) * 22;
      if (this.map.id === "depot" && x < -13.8 && Math.abs(z) < 11.2) continue;
      this.fx.add({ x, y: c.y + 5, z, vx: 0.8, vy: -15, vz: 0.4, life: 0.42, s0: 0.012, s1: 0.012, cell: 8, r: 0.55, gg: 0.62, b: 0.7, a: 0.3, len: 0.5 });
      if (i % 3 === 0) this.fx.add({ x, y: 0.03, z, vy: 0.5, life: 0.13, s0: 0.03, s1: 0.13, cell: 14, r: 0.5, gg: 0.55, b: 0.6, a: 0.3 });
    }
  }

  /** Présentation d'une arme dans l'armurerie. */
  /** Derrière un menu : toute la partie devient floue. */
  soft = false;
  private peekX = 0; private peekY = 0; private px = 0; private py = 0; private turn = 0; private turnV = 0; private tip = 0; private held = 0;
  peek(x: number, y: number): void { this.px = x; this.py = y; }
  spin(x: number, y: number): void { this.turn += x; this.turnV = x * 40; this.tip = Math.max(-0.7, Math.min(0.7, this.tip + y)); this.held = 1.2; }
  showcase(id: WeaponId, dt: number): void {
    if (this.cast) { this.cast = null; this.robots.reset(); }
    this.people?.hide();
    this.time += dt;
    const m = this.menu;
    this.held -= dt; if (this.held < 1.15) { this.turnV *= Math.exp(-dt * 3); this.turn += this.turnV * dt; } if (this.held < 0) { this.turn += dt * 0.28; this.tip *= Math.exp(-dt * 1.5); }
    this.camera.position.set(m.x, 1.5, m.z); this.camera.rotation.set(0.02, m.yaw, 0, "YXZ"); this.camera.fov = 50;
    this.camera.updateProjectionMatrix(); this.camera.updateMatrixWorld(true);
    this.view.group.visible = true; this.view.present(id, this.turn, this.tip, this.camera);
    this.view.ambient(1.5 * this.yard.env); this.post.focus = 0.4; this.post.blur = 1; this.post.gun = 0;
    this.fx.begin(); this.fx.end(dt, () => undefined);
    this.paint(dt);
  }

  private readonly blueShots = new Set<number>();
  reset(w: World): void {
    this.cast = null;
    this.robots.reset(); this.fx.clear(); this.debris.reset(); this.magT = -1; this.lean = this.dip = this.dipV = 0;
    for (const o of [...this.pickups, ...this.grenades]) this.scene.remove(o);
    this.pickups.length = this.grenades.length = 0; this.blueShots.clear();
    for (const [i, b] of this.yard.barrels.entries()) b.visible = !w.barrels[i]?.dead;
    for (const o of [...this.caches, ...this.bombs]) this.scene.remove(o); this.caches.length = this.bombs.length = 0; this.people?.hide();
    for (const c of w.mission?.caches ?? []) { const m = this.protos.ammo!.clone(true); m.scale.setScalar(1.7); m.position.set(c.x, 0, c.z); m.rotation.y = c.yaw + 0.4; m.traverse((q) => { q.castShadow = q.receiveShadow = true; }); this.scene.add(m); this.caches.push(m); }
    this.yard.follow(w.p.x, w.p.z); this.yard.slide(this.level.doors);
    this.renderer.shadowMap.needsUpdate = true;
    this.shake = 0; this.punch = 0; this.eyeY = w.eyeY;
    this.view.group.visible = true; this.view.hands();
  }

  addShake(k: number): void { this.shake = Math.min(1, this.shake + k * this.shakeScale); }

  event(w: World, e: Event): void {
    switch (e.k) {
      case "shot": {
        const d = w.gun.def;
        this.view.fire(e.last);
        this.addShake(d.kick[0] * 2.4); this.punch = Math.min(1, this.punch + d.kick[0] * 9);
        const m = this.view.point("muzzle", this.camera, this.a);
        this.camera.getWorldDirection(this.b);
        if (!(d.scope && w.p.aim > 0.7)) this.fx.muzzle(m, this.b, d.quiet ? 0.09 : this.view.flash);
        const eye = this.camera.position; const force = 3 + d.push * 1.1;
        for (const [i, h] of e.hits.entries()) {
          if (i < 9) {
            const dx = h.x - eye.x; const dy = h.y - eye.y; const dz = h.z - eye.z; const l = Math.hypot(dx, dy, dz) || 1;
            const c = this.phys.shoot(eye.x, eye.y, eye.z, dx / l, dy / l, dz / l, l, force);
            if (c) { const k = c.t / l; this.fx.hit(eye.x + dx * k, eye.y + dy * k, eye.z + dz * k, -dx / l, -dz / l, false); this.onKnock(eye.x + dx * k, eye.y + dy * k, eye.z + dz * k, 5); if (c.t < l - 0.2) { this.fx.tracer(m, eye.x + dx * k, eye.y + dy * k, eye.z + dz * k); continue; } }
          }
          if (i < 6) this.fx.tracer(m, h.x, h.y, h.z);
          if (!h.robot) this.fx.impact(h.x, h.y, h.z, h.nx, h.ny, h.nz);
        }
        if (d.id !== "sniper" && d.id !== "shotgun" && d.id !== "revolver") {
          const s = this.view.point("eject", this.camera, new THREE.Vector3());
          const right = new THREE.Vector3(1, 0, 0).applyQuaternion(this.camera.quaternion);
          this.fx.shell(s, right.multiplyScalar(1.9 + Math.random()).add(new THREE.Vector3(w.p.vx, 1.8 + Math.random(), w.p.vz)), false);
        }
        break;
      }
      case "reload": this.view.reload(e.time); this.magT = w.gun.def.shells || w.gun.def.id === "revolver" ? -1 : e.time * (w.gun.def.slot === "side" ? 0.24 : 0.41); break;
      case "hit": this.robots.impact(e.id, e.x, e.y, e.z, e.dx, e.dz, e.push); this.fx.hit(e.x, e.y, e.z, -Math.sin(-w.p.yaw), Math.cos(w.p.yaw), e.head); break;
      case "kill": { const big = e.type === "heavy" ? 2 : e.type === "boss" ? 4 : 1; this.fx.wreck(e.x, e.y + (e.type === "drone" ? 0 : e.head ? 1.55 * (big > 1 ? 1.45 : 1) : 1.1), e.z, big); break; }
      case "enemyShot": this.fx.add({ x: e.x, y: e.y, z: e.z, life: 0.06, s0: e.type === "boss" ? 1.3 : 0.55, s1: 0.2, cell: 4 + ((Math.random() * 3) | 0), r: e.type === "elite" ? 0.8 : 4, gg: 2, b: e.type === "elite" ? 2.4 : 0.9 }); if (e.type === "elite") this.blueShots.add(e.id); break;
      case "spark": this.fx.impact(e.x, e.y, e.z, 0, 0, 0); break;
      case "boom": {
        this.fx.boom(e.x, e.y, e.z, e.r); this.phys.blast(e.x, e.y, e.z, e.r * 1.15, 3.2 + e.r * 1.5);
        this.addShake(Math.max(0, 1.1 - Math.hypot(e.x - w.p.x, e.z - w.p.z) / 16) * Math.min(1, e.r / 5));
        for (const [i, b] of this.yard.barrels.entries()) if (w.barrels[i]?.dead && b.visible) { b.visible = false; this.renderer.shadowMap.needsUpdate = true; }
        break;
      }
      case "arc": this.fx.arc(e.pts); break;
      case "hurt": this.addShake(0.12 + e.dmg * 0.006); this.roll = Math.max(-0.05, Math.min(0.05, this.roll + Math.sin(e.dir) * 0.03 * this.shakeScale)); break;
      case "land": this.view.landed(e.v); this.dipV -= Math.min(1.5, e.v * 0.17) * this.shakeScale; break;
      case "throw": this.view.thrown(); break;
      case "melee": if (e.hit) { this.addShake(0.32); this.punch = 0.7; } break;
      case "shell": this.view.shell(); break;
      case "used": if (e.what === "bomb") { const g = new THREE.Group(); const m = this.protos.ammo!.clone(true); m.scale.setScalar(0.8); g.add(m); g.position.set(e.x, 0.02, e.z); this.scene.add(g); this.bombs.push(g); } this.fx.spark(e.x, 1.1, e.z, 0, 1, 0, 1.5, 0.4); break;
      case "friendly": this.fx.hit(e.x, e.y, e.z, 0, 0, false); break;
      case "bossPhase": this.addShake(0.6); break;
      default: break;
    }
  }

  private syncItems(w: World, dt: number): void {
    while (this.pickups.length < w.pickups.length) { const g = new THREE.Group(); this.scene.add(g); this.pickups.push(g); }
    for (const [i, o] of this.pickups.entries()) {
      const p = w.pickups[i];
      o.visible = !!p && (p.t < 29 || Math.floor(p.t * 6) % 2 === 0);
      if (!p) continue;
      if (o.userData.kind !== p.kind) { o.clear(); const m = this.protos[p.kind]!.clone(true); m.scale.setScalar(p.kind === "grenade" ? 1.5 : 1.15); o.add(m); o.userData.kind = p.kind; }
      o.position.set(p.x, 0.5 + Math.sin(this.time * 2.4 + i) * 0.07, p.z); o.rotation.y += dt * 1.6;
      const h = p.kind === "health";
      this.fx.glow(p.x, 0.55, p.z, 1.5, h ? 0.2 : 1.1, h ? 1.1 : 0.65, 0.25, 0.5);
    }
    while (this.grenades.length < w.grenades.length) { const m = this.protos.grenade!.clone(true); this.scene.add(m); this.grenades.push(m); }
    for (const [i, o] of this.grenades.entries()) {
      const g = w.grenades[i];
      o.visible = !!g;
      if (g) { o.position.set(g.x, g.y + 0.04, g.z); o.rotation.x += dt * 9; o.rotation.z += dt * 5; if (Math.sin(g.t * 26) > 0) this.fx.glow(g.x, g.y + 0.1, g.z, 0.3, 6, 0.8, 0.3, 1); }
    }
  }

  /** Caches, charges posées, zone de départ et zone à tenir : ce que la mission ajoute au décor. */
  private syncMission(w: World, dt: number): void {
    const m = w.mission; if (!m) return; const beat = 0.6 + 0.4 * Math.sin(this.time * 4);
    for (const [i, c] of m.caches.entries()) { const o = this.caches[i]; if (!o) continue; o.visible = !c.taken; if (!c.taken) this.fx.glow(c.x, 0.32, c.z, 0.55, 0.9 * beat, 0.62 * beat, 0.2 * beat, 0.5); }
    for (const [i, o] of this.bombs.entries()) { const f = m.fuses.find((q) => Math.abs(q.x - o.position.x) + Math.abs(q.z - o.position.z) < 0.01); o.visible = !!f; if (f && Math.sin(f.t * (f.t < 2 ? 40 : 14)) > 0) this.fx.glow(o.position.x, 0.4, o.position.z, 0.45, 7, 0.6, 0.2, 1); void i; }
    const g = m.goal; const t = m.targets[0];
    if (g && t && (g.k === "exit" || g.k === "hold")) {
      const r = g.k === "hold" ? g.r : 2.6; const n = g.k === "hold" ? 44 : 18; const [cr, cg, cb] = g.k === "hold" ? [1.5, 0.75, 0.2] : [0.3, 1.5, 0.6];
      for (let i = 0; i < n; i++) { const a = (i / n) * 6.283 + this.time * 0.12; const x = t.x + Math.cos(a) * r; const z = t.z + Math.sin(a) * r; if (this.level.floor(x, z, 0.1, 9) < 0.3) this.fx.glow(x, 0.07, z, 0.2, cr! * beat, cg! * beat, cb! * beat, 0.7); }
    }
    this.people?.update(m.hostages, dt, this.camera.position, this.yard);
  }

  /** Bruit d'un objet qui tombe ou qu'on touche. */
  onKnock: (x: number, y: number, z: number, v: number) => void = () => undefined;
  /** Le chargeur vide tombe vraiment au sol. */
  private dropMag(w: World, dt: number): void {
    if (this.magT < 0) return;
    if (w.gun.reload <= 0) { this.magT = -1; return; }
    if ((this.magT -= dt) > 0) return;
    this.magT = -1; const m = this.view.mag(); if (!m) return;
    const y = w.p.yaw; const at = this.a.set(w.p.x - Math.sin(y) * 0.42 + Math.cos(y) * 0.02, this.camera.position.y - 0.42, w.p.z - Math.cos(y) * 0.42 - Math.sin(y) * 0.02);
    this.debris.toss(m, at, y, this.b.set(w.p.vx - Math.cos(y) * 0.5, -0.6, w.p.vz + Math.sin(y) * 0.5));
  }

  /** Une image de jeu. `alpha` : interpolation entre deux pas de simulation. */
  draw(w: World, dt: number, look: { yaw: number; pitch: number }, at: { x: number; z: number } = w.p): void {
    this.time += dt;
    const p = w.p;
    const cam = this.camera;
    const h = Math.min(dt, 0.02);
    this.dipV += (-this.dip * 170 - this.dipV * 17) * h; this.dip += this.dipV * h; this.punch *= Math.exp(-dt * 13);
    if (dt > 0) { this.phys.walk(p.x, p.y, p.z, 0.34, 1.5, p.vx, p.vz); for (const e of w.enemies) if (e.state !== "dead" && e.def.id !== "drone") this.phys.walk(e.x, e.y, e.z, e.def.radius, 1.2, e.vx, e.vz); this.phys.step(dt); this.debris.update(dt); this.dropMag(w, dt); }
    this.shake = Math.max(0, this.shake - dt * 1.9); this.roll *= Math.exp(-dt * 7);
    const s = this.shake ** 2; const t = this.time * 34;
    this.eyeY += (w.eyeY - this.eyeY) * (1 - Math.exp(-dt * 26));
    // La tête suit les pas : elle monte, descend et balance d'un pied sur l'autre ; le corps penche dans les pas de côté.
    const stride = Math.min(1.45, Math.hypot(p.vx, p.vz) / 5) * (p.ground && p.slide <= 0 ? 1 : 0) * (1 - 0.72 * p.aim) * this.shakeScale;
    const bob = Math.abs(Math.sin(p.bob * 1.61)) * 0.034 * stride - this.dip * 0.09; const side = Math.cos(p.bob * 1.61) * 0.019 * stride;
    const strafe = p.vx * Math.cos(look.yaw) - p.vz * Math.sin(look.yaw); this.lean += (-strafe * 0.0042 * this.shakeScale * (1 - 0.5 * p.aim) - this.lean) * (1 - Math.exp(-dt * 9));
    const dead = w.phase === "dead";
    cam.position.set(at.x + Math.cos(look.yaw) * side, dead ? Math.max(0.35, (this.eyeY -= dt * 2.2)) : this.eyeY - bob, at.z - Math.sin(look.yaw) * side);
    cam.rotation.set(look.pitch + p.kp + this.dip * 0.05 + Math.sin(t * 1.3) * 0.02 * s, look.yaw + p.ky + Math.sin(t) * 0.02 * s, this.roll + this.lean + side * 0.16 + Math.sin(t * 0.8) * 0.03 * s + (dead ? 0.5 : 0) - (p.slide > 0 ? 0.045 : 0), "YXZ");
    const d = w.gun.def;
    const zoom = 1 + (d.zoom - 1) * p.aim ** (d.scope ? 3 : 1);
    const fov = 2 * Math.atan(Math.tan((this.fov * Math.PI) / 360) / zoom) * (180 / Math.PI) + (p.sprint ? 5 : 0) + (p.slide > 0 ? 6 : 0) - this.punch * 1.6;
    cam.fov += (fov - cam.fov) * (1 - Math.exp(-dt * 20));
    cam.updateProjectionMatrix(); cam.updateMatrixWorld(true);
    this.fx.begin();
    this.robots.update(w.enemies, dt, cam.position, this.fx);
    this.view.group.visible = !dead && !this.bare;
    this.view.update(w, dt, cam, this.level);
    this.view.ambient(this.yard.ambient(p.x, p.z));
    for (const q of w.shots) this.fx.bolt(q.x, q.y, q.z, q.vx, q.vy, q.vz, q.rocket, this.blueShots.has(q.from));
    for (const e of w.enemies) if (e.state === "aim") {
      const h = this.robots.headOf(e.id, this.a);
      const k = 0.5 + e.t;
      if (h) this.fx.glow(h.x + Math.sin(e.yaw) * 0.22, h.y + 0.04, h.z + Math.cos(e.yaw) * 0.22, 0.5 * k * e.def.height / 1.8, e.def.id === "elite" ? 0.8 : 5, 1.1, e.def.id === "elite" ? 3 : 0.4, 0.9);
      else this.fx.glow(e.x + Math.sin(e.yaw) * 0.4, e.y - 0.1, e.z + Math.cos(e.yaw) * 0.4, 0.7 * k, 5, 1.1, 0.4, 0.9);
    }
    if (this.yard.slide(this.level.doors) || this.yard.follow(p.x, p.z)) this.renderer.shadowMap.needsUpdate = true;
    this.syncItems(w, dt); this.syncMission(w, dt); this.weather(dt);
    this.post.focus = this.soft ? 0.4 : 6; this.post.blur = this.soft ? 1 : 0; this.post.gun = this.soft ? 1 : d.scope ? 0 : 0.5 * p.aim;
    this.fx.end(dt, this.onShell);
    this.paint(dt);
  }

  /** Cadrage du menu : position, lacet, puis robots (type, avant, côté, cap relatif). */
  menu = { x: 8, z: 10, yaw: 1.05, cast: [["elite", 4.1, 0.45, 0.1], ["trooper", 5.4, -0.75, 0.3], ["heavy", 7.4, 0.1, 0], ["runner", 8.5, 1.5, 0.1], ["drone", 7.5, -1.2, 0]] as [EnemyId, number, number, number][] };
  private cast: Enemy[] | null = null;
  private actors(): Enemy[] {
    if (this.cast) return this.cast;
    const m = this.menu; const fx = -Math.sin(m.yaw); const fz = -Math.cos(m.yaw);
    return (this.cast = m.cast.map(([id, f, r, turn], i) => ({ id: 9000 + i, def: ENEMIES[id], x: m.x + fx * f - fz * r, y: id === "drone" ? 2.7 : 0, z: m.z + fz * f + fx * r, vx: 0, vz: 0, yaw: Math.atan2(-fx, -fz) + turn, hp: 1, max: 1, state: "move" as const, mind: "search" as const, alert: 0, hunter: false, crouch: 0, home: { x: 0, z: 0, yaw: 0 }, route: null, leg: 0, path: null, step: 0, wait: 0, gx: 0, gz: 0, t: 9, shots: 0, cool: 0, flinch: 0, strafe: 0, strafeT: 0, dmg: 0, seen: true, alt: 2.7, phase: i, stun: 0, headHit: false, lost: 0, dirX: 0, dirZ: 0 })));
  }
  /** Vue d'ambiance derrière les menus : une escouade à l'arrêt, caméra qui respire. */
  idle(dt: number, focus: boolean): void {
    this.people?.hide(); for (const o of [...this.caches, ...this.bombs]) o.visible = false;
    if (!this.cast) { this.robots.reset(); this.yard.follow(this.menu.x, this.menu.z); this.renderer.shadowMap.needsUpdate = true; this.fx.clear(); for (const b of this.yard.barrels) b.visible = true; this.actors(); }
    this.time += dt;
    const m = this.menu; const t = this.time * 0.22;
    this.view.group.visible = false;
    for (const o of [...this.pickups, ...this.grenades]) o.visible = false;
    const e = 1 - Math.exp(-dt * 3); this.peekX += (this.px - this.peekX) * e; this.peekY += (this.py - this.peekY) * e;
    this.post.gun = 0; this.post.focus = focus ? 0.4 : 5.2; this.post.blur = focus ? 1 : 0.9;
    this.camera.position.set(m.x + Math.sin(t) * 0.18 + Math.cos(m.yaw) * this.peekX * 0.5, 1.32 + Math.sin(t * 0.7) * 0.05 - this.peekY * 0.2, m.z + Math.cos(t * 0.8) * 0.18 - Math.sin(m.yaw) * this.peekX * 0.5);
    this.camera.rotation.set(0.05, m.yaw + Math.sin(t * 0.6) * 0.03 + this.peekX * 0.05, 0, "YXZ");
    this.camera.fov = 50; this.camera.updateProjectionMatrix(); this.camera.updateMatrixWorld(true);
    this.fx.begin(); this.robots.update(this.actors(), dt, this.camera.position, this.fx); this.weather(dt); this.fx.end(dt, () => undefined);
    this.paint(dt);
  }

  private paint(dt: number): void {
    this.post.render(this.scene, this.camera, dt);
  }
}
