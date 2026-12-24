import * as THREE from "three";
import { EffectComposer } from "three/examples/jsm/postprocessing/EffectComposer.js";
import { RenderPass } from "three/examples/jsm/postprocessing/RenderPass.js";
import { UnrealBloomPass } from "three/examples/jsm/postprocessing/UnrealBloomPass.js";
import { OutputPass } from "three/examples/jsm/postprocessing/OutputPass.js";
import type { Enemy, Event, World } from "../core/world";
import { ENEMIES, type EnemyId } from "../data/enemies";
import type { WeaponId } from "../data/weapons";
import type { Assets } from "./assets";
import { Fx } from "./fx";
import { Robots } from "./robots";
import { ViewModel } from "./viewmodel";
import { MOODS, Yard, type Mood } from "./yard";

export type Quality = "low" | "medium" | "high";

/** Assemble la scène, suit la simulation et dessine. */
export class Stage {
  readonly renderer: THREE.WebGLRenderer;
  readonly scene = new THREE.Scene();
  readonly camera = new THREE.PerspectiveCamera(74, 1, 0.05, 400);
  readonly yard: Yard;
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
  private composer: EffectComposer | null = null;
  private bloom: UnrealBloomPass | null = null;
  private shake = 0;
  private recoil = 0; private recoilV = 0;
  private roll = 0;
  private time = 0;
  private readonly pickups: THREE.Object3D[] = [];
  private readonly protos: Record<string, THREE.Object3D>;
  private readonly grenades: THREE.Object3D[] = [];
  private readonly a = new THREE.Vector3();
  private readonly b = new THREE.Vector3();
  private eyeY = 1.62;

  constructor(canvas: HTMLCanvasElement, a: Assets) {
    this.renderer = new THREE.WebGLRenderer({ canvas, antialias: true, powerPreference: "high-performance", stencil: false });
    const r = this.renderer;
    r.toneMapping = THREE.ACESFilmicToneMapping; r.toneMappingExposure = 0.92;
    r.shadowMap.enabled = true; r.shadowMap.type = THREE.PCFShadowMap;
    this.scene.fog = new THREE.FogExp2(0x8d8276, 0.0055);
    this.yard = new Yard(a, Math.min(8, r.capabilities.getMaxAnisotropy()));
    this.scene.add(this.yard.group);
    this.fx = new Fx(a.fx);
    this.scene.add(this.fx.group);
    this.robots = new Robots(a, this.yard);
    this.scene.add(this.robots.group);
    this.view = new ViewModel(a.guns);
    this.camera.add(this.view.group);
    this.scene.add(this.camera);
    const get = (n: string): THREE.Object3D => a.props.scene.getObjectByName(n)!;
    this.protos = { health: get("medical_box"), grenade: get("stick_grenade"), ammo: get("ammo_box") };
    this.yard.sun.castShadow = true;
    this.yard.sun.shadow.mapSize.set(2048, 2048);
  }

  /** Capture des reflets et compilation des shaders pendant l'écran de chargement. */
  async warm(): Promise<void> {
    this.renderer.setSize(320, 180, false);
    this.yard.capture(this.renderer, this.scene);
    const p = this.yard.probe!;
    this.fx.setEnv(p); this.view.setEnv(p);
    for (const o of Object.values(this.protos)) o.traverse((q) => { const m = (q as THREE.Mesh).material as THREE.MeshStandardMaterial | undefined; if (m) { m.envMap = p; m.needsUpdate = true; } });
    this.robots.warm();
    this.robots.showAll(true); this.view.showAll(true);
    this.camera.position.set(2, 1.6, 2);
    await this.renderer.compileAsync(this.scene, this.camera);
    this.renderer.render(this.scene, this.camera);
    this.robots.showAll(false); this.view.showAll(false);
  }

  setQuality(q: Quality): void {
    this.quality = q;
    const s = this.yard.sun.shadow;
    const size = q === "high" ? 3072 : q === "medium" ? 2048 : 1536;
    if (s.mapSize.x !== size) { s.mapSize.set(size, size); s.map?.dispose(); s.map = null; }
    this.renderer.shadowMap.autoUpdate = q === "high";
    this.robots.shadows = q === "high";
    this.renderer.shadowMap.needsUpdate = true;
    this.fx.density = q === "high" ? 1 : q === "medium" ? 0.8 : 0.45;
    this.composer?.dispose(); this.composer = null;
    if (q === "high") {
      const rt = new THREE.WebGLRenderTarget(4, 4, { type: THREE.HalfFloatType, samples: 4 });
      this.composer = new EffectComposer(this.renderer, rt);
      this.composer.addPass(new RenderPass(this.scene, this.camera));
      this.bloom = new UnrealBloomPass(new THREE.Vector2(4, 4), 0.15, 0.5, 1.22);
      this.composer.addPass(this.bloom);
      this.composer.addPass(new OutputPass());
    }
    this.resize();
  }

  resize(): void {
    const w = Math.max(1, window.innerWidth); const h = Math.max(1, window.innerHeight);
    const cap = this.quality === "high" ? 1.5 : this.quality === "medium" ? 1.25 : 1;
    // Plafond en pixels : un écran 4K ne doit pas quadrupler le travail.
    const max = this.quality === "high" ? 2560 * 1440 : this.quality === "medium" ? 1920 * 1080 : 1280 * 720;
    const pr = Math.min(cap, devicePixelRatio, Math.sqrt(max / (w * h))) * this.scale;
    this.renderer.setPixelRatio(pr); this.renderer.setSize(w, h, false);
    this.composer?.setPixelRatio(pr); this.composer?.setSize(w, h);
    this.camera.aspect = w / h; this.camera.updateProjectionMatrix();
  }

  private rain = 0;
  mood(k: Mood): void { this.yard.mood(k, this.scene, this.renderer); this.rain = MOODS[k].rain; this.renderer.shadowMap.needsUpdate = true; }
  private weather(dt: number): void {
    if (!this.rain) return;
    const c = this.camera.position;
    const n = 260 * dt * this.fx.density * 2;
    for (let i = 0; i < n; i++) {
      const x = c.x + (Math.random() - 0.5) * 22; const z = c.z + (Math.random() - 0.5) * 22;
      if (x < -13.8 && Math.abs(z) < 11.2) continue;
      this.fx.add({ x, y: c.y + 5, z, vx: 0.8, vy: -15, vz: 0.4, life: 0.42, s0: 0.012, s1: 0.012, cell: 8, r: 0.55, gg: 0.62, b: 0.7, a: 0.3, len: 0.5 });
      if (i % 3 === 0) this.fx.add({ x, y: 0.03, z, vy: 0.5, life: 0.13, s0: 0.03, s1: 0.13, cell: 14, r: 0.5, gg: 0.55, b: 0.6, a: 0.3 });
    }
  }

  /** Présentation d'une arme dans l'armurerie. */
  showcase(id: WeaponId, dt: number): void {
    if (this.cast) { this.cast = null; this.robots.reset(); }
    this.time += dt;
    this.camera.position.set(6.2, 1.5, 2.6); this.camera.rotation.set(0.02, 0.35, 0, "YXZ"); this.camera.fov = 55;
    this.camera.updateProjectionMatrix(); this.camera.updateMatrixWorld(true);
    this.view.group.visible = true; this.view.present(id, this.time, this.camera);
    this.view.ambient(1.15 * this.yard.env);
    this.fx.begin(); this.fx.end(dt, () => 0, () => undefined);
    this.paint(dt);
  }

  private readonly blueShots = new Set<number>();
  reset(w: World): void {
    this.cast = null;
    this.robots.reset(); this.fx.clear();
    for (const o of [...this.pickups, ...this.grenades]) this.scene.remove(o);
    this.pickups.length = this.grenades.length = 0; this.blueShots.clear();
    for (const [i, b] of this.yard.barrels.entries()) b.visible = !w.barrels[i]?.dead;
    this.renderer.shadowMap.needsUpdate = true;
    this.shake = 0; this.recoil = this.recoilV = 0; this.eyeY = w.eyeY;
    this.view.group.visible = true; this.view.hands();
  }

  addShake(k: number): void { this.shake = Math.min(1, this.shake + k * this.shakeScale); }

  event(w: World, e: Event): void {
    switch (e.k) {
      case "shot": {
        const d = w.gun.def;
        this.view.fire(e.last);
        this.recoilV = Math.min(3, this.recoilV + d.kick[0] * 26 * (1 - 0.35 * w.p.aim));
        this.addShake(d.kick[0] * 1.6);
        const m = this.view.point("muzzle", this.camera, this.a);
        this.camera.getWorldDirection(this.b);
        if (!(d.scope && w.p.aim > 0.7)) this.fx.muzzle(m, this.b, d.id === "ak" ? 0.34 : d.id === "pistol" ? 0.24 : 0.52);
        for (const [i, h] of e.hits.entries()) {
          if (i < 6) this.fx.tracer(m, h.x, h.y, h.z);
          if (!h.robot) this.fx.impact(h.x, h.y, h.z, h.nx, h.ny, h.nz);
        }
        if (d.id !== "sniper" && d.id !== "shotgun") {
          const s = this.view.point("eject", this.camera, new THREE.Vector3());
          const right = new THREE.Vector3(1, 0, 0).applyQuaternion(this.camera.quaternion);
          this.fx.shell(s, right.multiplyScalar(1.9 + Math.random()).add(new THREE.Vector3(w.p.vx, 1.8 + Math.random(), w.p.vz)), false);
        }
        break;
      }
      case "reload": this.view.reload(e.time); break;
      case "hit": this.fx.hit(e.x, e.y, e.z, -Math.sin(-w.p.yaw), Math.cos(w.p.yaw), e.head); break;
      case "kill": { const big = e.type === "heavy" ? 2 : e.type === "boss" ? 4 : 1; this.fx.wreck(e.x, e.y + (e.type === "drone" ? 0 : e.head ? 1.55 * (big > 1 ? 1.45 : 1) : 1.1), e.z, big); break; }
      case "enemyShot": this.fx.add({ x: e.x, y: e.y, z: e.z, life: 0.06, s0: e.type === "boss" ? 1.3 : 0.55, s1: 0.2, cell: 4 + ((Math.random() * 3) | 0), r: e.type === "elite" ? 0.8 : 4, gg: 2, b: e.type === "elite" ? 2.4 : 0.9 }); if (e.type === "elite") this.blueShots.add(e.id); break;
      case "spark": this.fx.impact(e.x, e.y, e.z, 0, 0, 0); break;
      case "boom": {
        this.fx.boom(e.x, e.y, e.z, e.r);
        this.addShake(Math.max(0, 1.1 - Math.hypot(e.x - w.p.x, e.z - w.p.z) / 16) * Math.min(1, e.r / 5));
        for (const [i, b] of this.yard.barrels.entries()) if (w.barrels[i]?.dead && b.visible) { b.visible = false; this.renderer.shadowMap.needsUpdate = true; }
        break;
      }
      case "arc": this.fx.arc(e.pts); break;
      case "hurt": this.addShake(0.12 + e.dmg * 0.006); this.roll = Math.max(-0.05, Math.min(0.05, this.roll + Math.sin(e.dir) * 0.03 * this.shakeScale)); break;
      case "land": this.view.landed(e.v); this.recoilV -= Math.min(0.9, e.v * 0.08) * this.shakeScale; break;
      case "throw": this.view.thrown(); break;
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

  /** Une image de jeu. `alpha` : interpolation entre deux pas de simulation. */
  draw(w: World, dt: number, look: { yaw: number; pitch: number }, at: { x: number; z: number } = w.p): void {
    this.time += dt;
    const p = w.p;
    const cam = this.camera;
    this.recoilV += (-this.recoil * 190 - this.recoilV * 19) * Math.min(dt, 0.02); this.recoil += this.recoilV * Math.min(dt, 0.02);
    this.shake = Math.max(0, this.shake - dt * 1.9); this.roll *= Math.exp(-dt * 7);
    const s = this.shake ** 2; const t = this.time * 34;
    this.eyeY += (w.eyeY - this.eyeY) * (1 - Math.exp(-dt * 26));
    const bob = Math.abs(Math.sin(p.bob * 2.45)) * 0.028 * Math.min(1.4, Math.hypot(p.vx, p.vz) / 5) * (1 - 0.7 * p.aim) * this.shakeScale;
    const dead = w.phase === "dead";
    cam.position.set(at.x, dead ? Math.max(0.35, (this.eyeY -= dt * 2.2)) : this.eyeY - bob, at.z);
    cam.rotation.set(look.pitch + this.recoil + Math.sin(t * 1.3) * 0.02 * s, look.yaw + Math.sin(t) * 0.02 * s, this.roll + Math.sin(t * 0.8) * 0.03 * s + (dead ? 0.5 : 0) - (p.slide > 0 ? 0.045 : 0), "YXZ");
    const d = w.gun.def;
    const zoom = 1 + (d.zoom - 1) * p.aim ** (d.scope ? 3 : 1);
    const fov = 2 * Math.atan(Math.tan((this.fov * Math.PI) / 360) / zoom) * (180 / Math.PI) + (p.sprint ? 4 : 0) + (p.slide > 0 ? 5 : 0);
    cam.fov += (fov - cam.fov) * (1 - Math.exp(-dt * 20));
    cam.updateProjectionMatrix(); cam.updateMatrixWorld(true);
    this.fx.begin();
    this.robots.update(w.enemies, dt, cam.position, this.fx);
    this.view.group.visible = !dead && !this.bare;
    this.view.update(w, dt, cam);
    this.view.ambient(this.yard.ambient(p.x, p.z));
    for (const q of w.shots) this.fx.bolt(q.x, q.y, q.z, q.vx, q.vy, q.vz, q.rocket, this.blueShots.has(q.from));
    for (const e of w.enemies) if (e.state === "aim") {
      const h = this.robots.headOf(e.id, this.a);
      const k = 0.5 + e.t;
      if (h) this.fx.glow(h.x + Math.sin(e.yaw) * 0.22, h.y + 0.04, h.z + Math.cos(e.yaw) * 0.22, 0.5 * k * e.def.height / 1.8, e.def.id === "elite" ? 0.8 : 5, 1.1, e.def.id === "elite" ? 3 : 0.4, 0.9);
      else this.fx.glow(e.x + Math.sin(e.yaw) * 0.4, e.y - 0.1, e.z + Math.cos(e.yaw) * 0.4, 0.7 * k, 5, 1.1, 0.4, 0.9);
    }
    this.syncItems(w, dt); this.weather(dt);
    this.fx.end(dt, (x, z) => (x < -14 && Math.abs(z) < 11 ? 0.03 : 0), this.onShell);
    this.paint(dt);
  }

  /** Cadrage du menu : position, lacet, puis robots (type, avant, côté, cap relatif). */
  menu = { x: 8, z: 10, yaw: 1.05, cast: [["elite", 4.6, 1.15, 0.2], ["trooper", 5.6, 2.5, -0.15], ["heavy", 8, 0.85, 0.15], ["trooper", 7.4, 3.9, 0.3], ["drone", 7.5, 2.7, 0]] as [EnemyId, number, number, number][] };
  private cast: Enemy[] | null = null;
  private actors(): Enemy[] {
    if (this.cast) return this.cast;
    const m = this.menu; const fx = -Math.sin(m.yaw); const fz = -Math.cos(m.yaw);
    return (this.cast = m.cast.map(([id, f, r, turn], i) => ({ id: 9000 + i, def: ENEMIES[id], x: m.x + fx * f - fz * r, y: id === "drone" ? 2.7 : 0, z: m.z + fz * f + fx * r, vx: 0, vz: 0, yaw: Math.atan2(-fx, -fz) + turn, hp: 1, max: 1, state: "move" as const, t: 9, shots: 0, cool: 0, flinch: 0, strafe: 0, strafeT: 0, dmg: 0, seen: true, alt: 2.7, phase: i, stun: 0, headHit: false, lost: 0, dirX: 0, dirZ: 0 })));
  }
  /** Vue d'ambiance derrière les menus : une escouade à l'arrêt, caméra qui respire. */
  idle(dt: number, focus: boolean): void {
    if (!this.cast) { this.robots.reset(); this.fx.clear(); for (const b of this.yard.barrels) b.visible = true; this.actors(); }
    this.time += dt;
    const m = this.menu; const t = this.time * 0.22;
    this.view.group.visible = false;
    for (const o of [...this.pickups, ...this.grenades]) o.visible = false;
    this.camera.position.set(m.x + Math.sin(t) * 0.18, 1.32 + Math.sin(t * 0.7) * 0.05, m.z + Math.cos(t * 0.8) * 0.18);
    this.camera.rotation.set(0.05, m.yaw + Math.sin(t * 0.6) * 0.03 + (focus ? 0.12 : 0), 0, "YXZ");
    this.camera.fov = 50; this.camera.updateProjectionMatrix(); this.camera.updateMatrixWorld(true);
    this.fx.begin(); this.robots.update(this.actors(), dt, this.camera.position, this.fx); this.weather(dt); this.fx.end(dt, () => 0, () => undefined);
    this.paint(dt);
  }

  private paint(dt: number): void {
    if (this.composer) this.composer.render(dt);
    else this.renderer.render(this.scene, this.camera);
  }
}
