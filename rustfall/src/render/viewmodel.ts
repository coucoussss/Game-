import * as THREE from "three";
import type { GLTF } from "three/examples/jsm/loaders/GLTFLoader.js";
import type { WeaponId } from "../data/weapons";
import type { World } from "../core/world";
import type { Level } from "../core/collide";

interface Pose { hip: [number, number, number]; rot: [number, number, number]; sightY: number; sightZ: number; kick: number; rise: number; flash: number; mag: [number, number, number]; bolt: number }
const POSE: Record<WeaponId, Pose> = {
  ak: { hip: [0.105, -0.155, -0.235], rot: [0.012, 0.035, 0.015], sightY: 0.103, sightZ: -0.375, kick: 0.028, rise: 0.02, flash: 0.36, mag: [0.06, -0.075, 0.03], bolt: 0.07 },
  pistol: { hip: [0.085, -0.115, -0.33], rot: [0.02, 0.05, 0.02], sightY: 0.0405, sightZ: -0.45, kick: 0.025, rise: 0.1, flash: 0.26, mag: [0, -0.02, 0], bolt: 0.028 },
  deagle: { hip: [0.085, -0.12, -0.34], rot: [0.02, 0.05, 0.02], sightY: 0.0585, sightZ: -0.44, kick: 0.05, rise: 0.26, flash: 0.48, mag: [0, -0.02, 0], bolt: 0.035 },
  shotgun: { hip: [0.105, -0.13, -0.225], rot: [0.012, 0.035, 0.015], sightY: 0.052, sightZ: -0.3, kick: 0.07, rise: 0.12, flash: 0.62, mag: [0.05, -0.03, 0.12], bolt: 0 },
  sniper: { hip: [0.105, -0.145, -0.225], rot: [0.012, 0.035, 0.015], sightY: 0.078, sightZ: -0.26, kick: 0.08, rise: 0.12, flash: 0.6, mag: [0.05, -0.06, 0.04], bolt: 0.06 },
};
const FOV = 54;
const ease = (x: number): number => { const t = Math.max(0, Math.min(1, x)); return t * t * (3 - 2 * t); };
const bump = (t: number, a: number, b: number, c: number, d: number): number => ease((t - a) / (b - a)) * (1 - ease((t - c) / (d - c)));

class GunModel {
  readonly root: THREE.Object3D;
  readonly part: Record<string, THREE.Object3D> = {};
  readonly rest: Record<string, THREE.Vector3> = {};
  readonly mats = new Set<THREE.MeshStandardMaterial>();
  constructor(g: GLTF, readonly id: WeaponId, uni: { value: number }) {
    this.root = g.scene.getObjectByName(id)!;
    for (const c of this.root.children) { const n = c.name.replace(/_\d+$/, ""); this.part[n] = c; this.rest[n] = c.position.clone(); }
    this.root.traverse((o) => {
      const m = o as THREE.Mesh;
      if (!m.isMesh) return;
      m.frustumCulled = false; m.castShadow = false; m.receiveShadow = true;
      const mat = m.material as THREE.MeshStandardMaterial;
      this.mats.add(mat);
      // Champ de vision propre et profondeur comprimée : l'arme ne traverse jamais les murs.
      mat.onBeforeCompile = (s) => { s.uniforms.uK = uni; s.vertexShader = s.vertexShader.replace("void main() {", "uniform float uK;\nvoid main() {").replace("#include <project_vertex>", "#include <project_vertex>\ngl_Position.xy *= uK; gl_Position.z = gl_Position.z * .08 - gl_Position.w * .9;"); };
      mat.customProgramCacheKey = () => "vm";
    });
  }
}

/** Arme à la première personne : inertie, recul, rechargement, visée. */
export class ViewModel {
  readonly group = new THREE.Group();
  readonly guns = {} as Record<WeaponId, GunModel>;
  readonly k = { value: 1 };
  private cur: GunModel | null = null;
  private shown: WeaponId | null = null;
  private swayX = 0; private swayY = 0; private lastYaw = 0; private lastPitch = 0;
  private back = 0; private backV = 0; private rise = 0; private riseV = 0; private rollK = 0;
  private bolt = 0; private cycle = 9; private land = 0; private sprint = 0; private reloadLen = 1; private throwT = 9; private time = 0;

  constructor(g: GLTF) {
    for (const id of ["ak", "pistol", "deagle", "shotgun", "sniper"] as const) { const m = new GunModel(g, id, this.k); this.guns[id] = m; m.root.visible = false; this.group.add(m.root); }
  }
  setEnv(t: THREE.Texture): void { for (const g of Object.values(this.guns)) for (const m of g.mats) { m.envMap = t; m.needsUpdate = true; } }
  ambient(a: number): void { if (this.cur) for (const m of this.cur.mats) m.envMapIntensity = a; }
  fire(last: boolean): void {
    const p = POSE[this.shown ?? "ak"];
    this.backV += p.kick * 34; this.riseV += p.rise * 30; this.rollK = (Math.random() - 0.5) * p.rise * 0.7;
    this.bolt = 1; this.cycle = 0; this.hold = last && (this.shown === "pistol" || this.shown === "deagle");
  }
  private hold = false;
  reload(t: number): void { this.reloadLen = t; }
  landed(v: number): void { this.land = Math.min(0.09, v * 0.012); }
  thrown(): void { this.throwT = 0; }
  showAll(on: boolean): void { for (const g of Object.values(this.guns)) g.root.visible = on || g === this.cur; }

  /** Position monde du bout du canon, corrigée du champ de vision de l'arme. */
  point(name: "muzzle" | "eject", cam: THREE.PerspectiveCamera, out: THREE.Vector3): THREE.Vector3 {
    const o = this.cur?.part[name];
    if (!o) return out.set(0, 0, -0.5).applyMatrix4(cam.matrixWorld);
    this.group.updateWorldMatrix(true, true);
    o.getWorldPosition(out);
    out.applyMatrix4(cam.matrixWorldInverse); out.x *= this.k.value; out.y *= this.k.value;
    return out.applyMatrix4(cam.matrixWorld);
  }

  /** Arme seule, en rotation lente (armurerie). */
  present(id: WeaponId, t: number, cam: THREE.PerspectiveCamera): void {
    if (this.cur && this.cur !== this.guns[id]) this.cur.root.visible = false;
    const m = (this.cur = this.guns[id]); this.shown = id;
    this.k.value = Math.tan((cam.fov * Math.PI) / 360) / Math.tan((FOV * Math.PI) / 360);
    m.root.visible = true;
    for (const h of ["handL", "handR"]) if (m.part[h]) m.part[h]!.visible = false;
    for (const [n, o] of Object.entries(m.part)) o.position.copy(m.rest[n]!);
    const long = !(id === "pistol" || id === "deagle");
    m.root.rotation.set(0.12 * Math.sin(t * 0.7), Math.PI / 2 + 0.25 + Math.sin(t * 0.5) * 0.55, 0.06, "YXZ");
    const c = new THREE.Vector3(0, 0, long ? (id === "sniper" ? 0.32 : 0.2) : 0.1).applyEuler(m.root.rotation);
    const wide = cam.aspect > 1.2 ? 0.17 : 0;
    m.root.position.set(c.x + (long ? wide * (id === "sniper" ? 1.5 : 1.2) : wide * 0.72), long ? 0.13 : 0.075, -(long ? (id === "sniper" ? 1.5 : 1.15) : 0.55) + c.z);
  }
  hands(): void { for (const g of Object.values(this.guns)) for (const h of ["handL", "handR"]) if (g.part[h]) g.part[h]!.visible = true; this.shown = null; }

  /** Copie du chargeur en place, avec des matériaux ordinaires, pour le laisser tomber au sol. */
  mag(): THREE.Object3D | null {
    const src = this.cur?.part.mag; if (!src) return null;
    const m = src.clone(true); const made = new Map<THREE.Material, THREE.Material>();
    m.traverse((o) => { const k = o as THREE.Mesh; if (!k.isMesh) return; const old = k.material as THREE.Material; let n = made.get(old); if (!n) { n = old.clone(); made.set(old, n); } k.material = n; k.frustumCulled = true; });
    return m;
  }
  private wall = 0; private svx = 0; private svy = 0; private fall = 0; private side = 0;

  update(w: World, dt: number, cam: THREE.PerspectiveCamera, level: Level): void {
    this.time += dt;
    const g = w.gun; const id = g.def.id; const P = POSE[id]; const p = w.p;
    if (w.swapT < 0.21 || !this.shown) if (this.shown !== id) { this.shown = id; if (this.cur) this.cur.root.visible = false; this.cur = this.guns[id]; this.hold = g.ammo === 0 && id !== "ak"; this.cycle = 9; }
    const m = this.cur!;
    this.k.value = Math.tan((cam.fov * Math.PI) / 360) / Math.tan((FOV * Math.PI) / 360);
    const aim = ease(p.aim);
    m.root.visible = !(g.def.scope && p.aim > 0.72);
    let dy = p.yaw - this.lastYaw; dy = Math.atan2(Math.sin(dy), Math.cos(dy));
    const dp = p.pitch - this.lastPitch;
    this.lastYaw = p.yaw; this.lastPitch = p.pitch;
    // L'arme a une masse : elle traîne derrière le regard, puis dépasse un peu avant de se stabiliser.
    const tx = dt > 0 ? Math.max(-0.075, Math.min(0.075, (dy / dt) * 0.0135)) : 0; const ty = dt > 0 ? Math.max(-0.06, Math.min(0.06, (dp / dt) * 0.0135)) : 0;
    const strafe = p.vx * Math.cos(p.yaw) - p.vz * Math.sin(p.yaw); this.side += (strafe * 0.0042 - this.side) * (1 - Math.exp(-dt * 8)); this.fall += (Math.max(-0.05, Math.min(0.05, p.ground ? 0 : p.vy * 0.0085)) - this.fall) * (1 - Math.exp(-dt * 9));
    // Le canon ne traverse pas les murs : on ramène l'arme contre soi.
    const cp = Math.cos(p.pitch); const long = id === "pistol" || id === "deagle" ? 0.72 : 1.02; const hit = level.ray(p.x, w.eyeY, p.z, -Math.sin(p.yaw) * cp, Math.sin(p.pitch), -Math.cos(p.yaw) * cp, long);
    this.wall += ((hit && hit.ny < 0.5 ? Math.min(1, (long - hit.t) / (long * 0.55)) : 0) - this.wall) * (1 - Math.exp(-dt * 12));
    const n = Math.max(1, Math.ceil(dt / 0.008)); const h = dt / n;
    for (let i = 0; i < n; i++) {
      this.backV += (-this.back * 560 - this.backV * 32) * h; this.back += this.backV * h;
      this.svx += ((tx - this.swayX) * 190 - this.svx * 17) * h; this.swayX += this.svx * h; this.svy += ((ty - this.swayY) * 190 - this.svy * 17) * h; this.swayY += this.svy * h;
      this.riseV += (-this.rise * 330 - this.riseV * 24) * h; this.rise += this.riseV * h;
    }
    this.rollK *= Math.exp(-dt * 9); this.land *= Math.exp(-dt * 9);
    this.sprint += ((p.sprint && g.reload <= 0 ? 1 : 0) - this.sprint) * (1 - Math.exp(-dt * 10));
    this.bolt = Math.max(0, this.bolt - dt * 15); this.cycle += dt; this.throwT += dt;
    const sp = this.sprint;
    const v = Math.min(1.6, Math.hypot(p.vx, p.vz) / 5) * (p.ground && p.slide <= 0 ? 1 : 0.1) * (1 - 0.85 * aim);
    const ph = p.bob * 1.61; const wl = ease(this.wall);
    const bx = Math.sin(ph) * 0.0085 * v * (1 + sp * 1.8); const by = -Math.abs(Math.cos(ph)) * 0.0095 * v * (1 + sp * 1.4);
    const br = Math.sin(this.time * 1.5) * 0.0016 * (1 - aim * 0.7);
    const swap = w.swapT > 0 ? Math.sin(Math.PI * (1 - w.swapT / 0.42)) : 0;
    const r = g.reload > 0 ? 1 - g.reload / this.reloadLen : -1;
    const tilt = r >= 0 ? bump(r, 0, 0.16, 0.8, 1) : 0;
    const thr = this.throwT < 0.55 ? Math.sin(Math.PI * this.throwT / 0.55) : 0;
    const px = P.hip[0] * (1 - aim) + bx - this.swayX * 0.5 * (1 - aim * 0.6) - sp * 0.02 + tilt * -0.02 - this.side * 0.35 * (1 - aim * 0.7) - wl * 0.03;
    const py = P.hip[1] * (1 - aim) + -P.sightY * aim + by + br - this.swayY * 0.4 - this.land - p.crouch * 0.006 * (1 - aim) - swap * 0.26 - sp * 0.085 - tilt * 0.03 - thr * 0.09 - this.fall * 0.6 - wl * 0.05;
    const pz = P.hip[2] * (1 - aim) + P.sightZ * aim + this.back * (1 - 0.35 * aim) + sp * 0.03 + thr * 0.05 + wl * 0.17;
    m.root.position.set(px, py, pz);
    const slide = p.slide > 0 ? 1 : 0;
    m.root.rotation.set(
      P.rot[0] * (1 - aim) + this.rise * (1 - aim * 0.62) - this.swayY * 0.9 * (1 - aim * 0.8) - swap * 0.7 - sp * 0.28 + tilt * 0.22 - thr * 0.3 + this.fall * 0.9 + wl * 0.42,
      P.rot[1] * (1 - aim) + this.swayX * 1.1 * (1 - aim * 0.8) + sp * 0.42 + tilt * 0.12 + this.rollK * 0.3 + wl * 0.35,
      P.rot[2] * (1 - aim) + this.rollK + this.swayX * 1.6 * (1 - aim) + sp * 0.12 + bx * 1.5 - tilt * (id === "pistol" || id === "deagle" ? 0.35 : 0.5) - slide * 0.12 * (1 - aim) - this.side * 2.2 * (1 - aim * 0.75), "YXZ");
    this.parts(m, P, r, thr);
    // En visée, la manche droite du fusil à pompe masquerait la cible : elle passe derrière la crosse.
    if (id === "shotgun" && m.part.handR) m.part.handR.visible = aim < 0.55;
  }

  private parts(m: GunModel, P: Pose, r: number, thr: number): void {
    const at = (n: string, x: number, y: number, z: number): void => { const o = m.part[n]; const q = m.rest[n]; if (o && q) o.position.set(q.x + x, q.y + y, q.z + z); };
    const pistol = m.id === "pistol" || m.id === "deagle";
    // Culasse : recule au tir, reste ouverte chargeur vide, est tirée en fin de rechargement.
    let bolt = Math.sin(Math.PI * Math.min(1, this.bolt)) * P.bolt;
    if (this.hold && !(r > 0.86)) bolt = P.bolt;
    if (r > 0.86) this.hold = false;
    let hx = 0; let hy = 0; let hz = 0; let mx = 0; let my = 0; let mz = 0;
    if (m.id === "sniper") { const c = bump(this.cycle, 0.2, 0.38, 0.5, 0.72); bolt = c * P.bolt; const b = m.part.bolt; if (b) b.rotation.z = -bump(this.cycle, 0.14, 0.24, 0.66, 0.8) * 0.9; at("handR", c * 0.012, c * 0.03, c * 0.03); }
    if (r >= 0) {
      const L = m.rest.handL!; const M = m.rest.mag ?? new THREE.Vector3(0, -0.04, -0.1);
      const go = bump(r, 0.04, 0.2, 0.72, 0.9);
      if (pistol) { hx = -0.02 * go; hy = -0.05 * go; hz = 0.03 * go; }
      else if (m.id === "shotgun") { const k = Math.abs(Math.sin(r * Math.PI * 4.5)); hx = 0.03 * go; hy = (-0.035 - 0.05 * k) * go; hz = (0.17 + 0.03 * k) * go; }
      else { hx = (M.x + P.mag[0] - L.x - 0.05) * go * 0.5; hy = (M.y + P.mag[1] - L.y) * go; hz = (M.z + P.mag[2] - L.z + 0.03) * go; }
      if (m.id !== "shotgun") {
        const out = bump(r, 0.2, 0.4, 0.46, 0.68);
        my = -0.24 * out; mz = 0.06 * out; mx = -0.03 * out;
        hy += my; hz += mz; hx += mx;
        if (r > 0.8 && !pistol) bolt = bump(r, 0.8, 0.88, 0.89, 0.93) * P.bolt;
      }
    }
    if (m.id === "shotgun") { const c = bump(this.cycle, 0.16, 0.32, 0.38, 0.56) * 0.085; at("pump", 0, 0, c); if (r < 0) hz += c; }
    hy -= thr * 0.3; hx -= thr * 0.05;
    at("handL", hx, hy, hz); at("mag", mx, my, mz); at("bolt", 0, 0, bolt);
    if (m.id !== "sniper") at("handR", 0, 0, 0);
    at("trigger", 0, 0, this.bolt * 0.004);
      }
}
