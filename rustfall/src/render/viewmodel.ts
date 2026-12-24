import * as THREE from "three";
import type { GLTF } from "three/examples/jsm/loaders/GLTFLoader.js";
import { WEAPONS, type WeaponId } from "../data/weapons";
import type { World } from "../core/world";
import type { Level } from "../core/collide";

interface Pose { hip: [number, number, number]; rot: [number, number, number]; sightY: number; sightZ: number; kick: number; rise: number; flash: number; mag: [number, number, number]; bolt: number }
const POSE: Record<WeaponId, Pose> = {
  ak: { hip: [0.105, -0.155, -0.235], rot: [0.012, 0.035, 0.015], sightY: 0.103, sightZ: -0.375, kick: 0.028, rise: 0.02, flash: 0.36, mag: [0, -0.075, 0.04], bolt: 0.07 },
  pistol: { hip: [0.085, -0.115, -0.33], rot: [0.02, 0.05, 0.02], sightY: 0.0405, sightZ: -0.45, kick: 0.025, rise: 0.1, flash: 0.26, mag: [0, -0.02, 0], bolt: 0.028 },
  deagle: { hip: [0.085, -0.12, -0.34], rot: [0.02, 0.05, 0.02], sightY: 0.0585, sightZ: -0.44, kick: 0.05, rise: 0.26, flash: 0.48, mag: [0, -0.02, 0], bolt: 0.035 },
  shotgun: { hip: [0.105, -0.13, -0.225], rot: [0.012, 0.035, 0.015], sightY: 0.052, sightZ: -0.17, kick: 0.07, rise: 0.12, flash: 0.62, mag: [0, -0.16, 0.12], bolt: 0 },
  sniper: { hip: [0.105, -0.145, -0.225], rot: [0.012, 0.035, 0.015], sightY: 0.078, sightZ: -0.26, kick: 0.08, rise: 0.12, flash: 0.6, mag: [0.02, 0.1, 0.1], bolt: 0.06 },
  m4: { hip: [0.105, -0.15, -0.225], rot: [0.012, 0.035, 0.015], sightY: 0.097, sightZ: -0.2, kick: 0.024, rise: 0.016, flash: 0.34, mag: [0, -0.075, 0], bolt: 0.05 },
  uzi: { hip: [0.1, -0.16, -0.27], rot: [0.014, 0.04, 0.02], sightY: 0.113, sightZ: -0.34, kick: 0.02, rise: 0.02, flash: 0.1, mag: [0, -0.02, 0], bolt: 0 },
  pdw: { hip: [0.105, -0.205, -0.3], rot: [0.012, 0.04, 0.015], sightY: 0.168, sightZ: -0.24, kick: 0.018, rise: 0.012, flash: 0.28, mag: [0, -0.05, 0.03], bolt: 0 },
  vss: { hip: [0.105, -0.15, -0.225], rot: [0.012, 0.035, 0.015], sightY: 0.108, sightZ: -0.26, kick: 0.034, rise: 0.035, flash: 0.08, mag: [0, -0.07, 0.02], bolt: 0 },
  usp: { hip: [0.085, -0.12, -0.33], rot: [0.02, 0.05, 0.02], sightY: 0.0475, sightZ: -0.45, kick: 0.027, rise: 0.11, flash: 0.27, mag: [0, -0.02, 0], bolt: 0.028 },
  revolver: { hip: [0.085, -0.115, -0.33], rot: [0.02, 0.05, 0.02], sightY: 0.048, sightZ: -0.45, kick: 0.045, rise: 0.24, flash: 0.42, mag: [0, 0, 0.07], bolt: 0 },
};
const FOV = 54;
const ease = (x: number): number => { const t = Math.max(0, Math.min(1, x)); return t * t * (3 - 2 * t); };
const side = (id: WeaponId): boolean => WEAPONS[id].slot === "side";
const span = (t: number, a: number, b: number): number => ease((t - a) / (b - a));
const bump = (t: number, a: number, b: number, c: number, d: number): number => ease((t - a) / (b - a)) * (1 - ease((t - c) / (d - c)));

class GunModel {
  readonly root: THREE.Object3D;
  readonly part: Record<string, THREE.Object3D> = {};
  readonly rest: Record<string, THREE.Vector3> = {};
  readonly mats = new Set<THREE.MeshStandardMaterial>();
  constructor(g: GLTF, readonly id: WeaponId, uni: { value: number }) {
    this.root = g.scene.getObjectByName(id)!;
    for (const c of this.root.children) { const n = c.name.replace(/_\d+$/, ""); this.part[n] = c; this.rest[n] = c.position.clone(); }
    // Cartouches du revolver : bien enfoncées dans le barillet.
    if (id === "revolver" && this.rest.mag) { this.rest.mag.z -= 0.0165; this.part.mag!.position.copy(this.rest.mag); }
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

  private env: THREE.Texture | null = null;

  constructor(g: GLTF) { this.add(g); }
  /** Ajoute les armes d'un fichier ; les moins courantes arrivent après le premier écran. */
  add(g: GLTF): void {
    for (const id of Object.keys(POSE) as WeaponId[]) {
      if (this.guns[id] || !g.scene.getObjectByName(id)) continue;
      const m = new GunModel(g, id, this.k); this.guns[id] = m; m.root.visible = false; this.spare(m, false); this.group.add(m.root);
      if (this.env) for (const q of m.mats) { q.envMap = this.env; q.needsUpdate = true; }
    }
  }
  get flash(): number { return this.shown ? POSE[this.shown].flash : 0.3; }
  /** Une cartouche de plus est engagée. */
  shell(): void { this.riseV += 0.35; }
  has(id: WeaponId): boolean { return !!this.guns[id]; }
  /** Main du chargeur : visible seulement pendant le rechargement. */
  private spare(m: GunModel, on: boolean): void { if (m.part.handM) m.part.handM.visible = on; if (m.part.handL) m.part.handL.visible = !on; if (WEAPONS[m.id].shells && m.part.mag) m.part.mag.visible = on; }
  setEnv(t: THREE.Texture): void { this.env = t; for (const g of Object.values(this.guns)) for (const m of g.mats) { m.envMap = t; m.needsUpdate = true; } }
  ambient(a: number): void { if (this.cur) for (const m of this.cur.mats) m.envMapIntensity = a; }
  fire(last: boolean): void {
    const p = POSE[this.shown ?? "ak"];
    this.backV += p.kick * 34; this.riseV += p.rise * 30; this.rollK = (Math.random() - 0.5) * p.rise * 0.7;
    this.bolt = 1; this.cycle = 0; this.hold = last && !!this.shown && side(this.shown) && this.shown !== "revolver"; this.drum++;
  }
  private hold = false;
  private drum = 0; private drumA = 0; private lastReload = 0; private use = 0; private idle = 0; private jolt = -1;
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
  present(id: WeaponId, turn: number, tip: number, cam: THREE.PerspectiveCamera): void {
    if (this.cur && this.cur !== this.guns[id]) this.cur.root.visible = false;
    const m = (this.cur = this.guns[id]); this.shown = id;
    this.k.value = Math.tan((cam.fov * Math.PI) / 360) / Math.tan((FOV * Math.PI) / 360);
    m.root.visible = true;
    for (const h of ["handL", "handR", "handM"]) if (m.part[h]) m.part[h]!.visible = false;
    if (WEAPONS[id].shells && m.part.mag) m.part.mag.visible = false;
    for (const [n, o] of Object.entries(m.part)) { o.position.copy(m.rest[n]!); o.rotation.set(0, 0, 0); }
    const long = !side(id);
    m.root.rotation.set(tip, Math.PI / 2 + 0.3 + turn, 0.05, "YXZ");
    const c = new THREE.Vector3(0, 0, long ? (id === "sniper" ? 0.32 : 0.2) : 0.1).applyEuler(m.root.rotation);
    const wide = cam.aspect > 1.2 ? 0.17 : 0;
    m.root.position.set(c.x + (long ? wide * (id === "sniper" ? 1.5 : 1.2) : wide * 0.72), long ? 0.13 : 0.075, -(long ? (id === "sniper" ? 1.5 : 1.15) : 0.55) + c.z);
  }
  hands(): void { for (const g of Object.values(this.guns)) { this.spare(g, false); if (g.part.handR) g.part.handR.visible = true; } this.shown = null; }

  /** Copie du chargeur en place, avec des matériaux ordinaires, pour le laisser tomber au sol. */
  mag(): THREE.Object3D | null {
    const src = this.cur?.part.mag; if (!src) return null;
    const m = src.clone(true); const made = new Map<THREE.Material, THREE.Material>();
    m.traverse((o) => { const k = o as THREE.Mesh; if (!k.isMesh) return; const old = k.material as THREE.Material; let n = made.get(old); if (!n) { n = old.clone(); made.set(old, n); } k.material = n; k.frustumCulled = true; });
    return m;
  }
  private tilt = 0;
  private wall = 0; private svx = 0; private svy = 0; private fall = 0; private side = 0;

  update(w: World, dt: number, cam: THREE.PerspectiveCamera, level: Level): void {
    this.time += dt;
    const g = w.gun; const id = g.def.id; const P = POSE[id]; const p = w.p;
    if (w.swapT < 0.21 || !this.shown) if (this.shown !== id) { this.shown = id; if (this.cur) this.cur.root.visible = false; this.cur = this.guns[id]; this.hold = g.ammo === 0 && side(id) && id !== "revolver"; this.spare(this.cur, false); this.cycle = 9; }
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
    const cp = Math.cos(p.pitch); const long = side(id) ? 0.72 : 1.02; const hit = level.ray(p.x, w.eyeY, p.z, -Math.sin(p.yaw) * cp, Math.sin(p.pitch), -Math.cos(p.yaw) * cp, long);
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
    if (g.reload > this.lastReload + 0.01) this.reloadLen = g.reload;
    this.lastReload = g.reload;
    const r = g.reload > 0 ? 1 - g.reload / this.reloadLen : -1;
    const one = !!g.def.shells; this.tilt += ((r >= 0 && (one || r < 0.84) ? 1 : 0) - this.tilt) * (1 - Math.exp(-dt * (one ? 9 : 11))); const tilt = this.tilt;
    // Coup de crosse : on arme, on frappe en travers, on revient.
    const k = w.meleeT > 0 ? 1 - w.meleeT / 0.62 : -1; const wind = k >= 0 ? bump(k, 0, 0.16, 0.2, 0.34) : 0; const hit2 = k >= 0 ? bump(k, 0.2, 0.36, 0.44, 0.95) : 0;
    // Main occupée à désamorcer, fouiller ou libérer quelqu'un : l'arme s'abaisse.
    this.use += (((w.mission?.prompt?.have ?? 0) > 0 ? 1 : 0) - this.use) * (1 - Math.exp(-dt * 9)); const us = this.use;
    // À l'arrêt depuis un moment, on vérifie son arme.
    this.idle = Math.hypot(p.vx, p.vz) > 0.4 || p.aim > 0.05 || r >= 0 || k >= 0 || this.cycle < 1 || Math.abs(dy) > 0.01 ? 0 : this.idle + dt; const look = bump(this.idle, 9, 10, 12.4, 13.4); if (this.idle > 26) this.idle = 0;
    const thr = this.throwT < 0.55 ? Math.sin(Math.PI * this.throwT / 0.55) : 0;
    const px = P.hip[0] * (1 - aim) + bx - this.swayX * 0.5 * (1 - aim * 0.6) - sp * 0.02 + tilt * -0.02 - this.side * 0.35 * (1 - aim * 0.7) - wl * 0.03 + wind * 0.07 - hit2 * 0.16 - look * 0.03;
    const py = P.hip[1] * (1 - aim) + -P.sightY * aim + by + br - this.swayY * 0.4 - this.land - p.crouch * 0.006 * (1 - aim) - swap * 0.26 - sp * 0.085 - tilt * 0.03 - thr * 0.09 - this.fall * 0.6 - wl * 0.05 + wind * 0.03 + hit2 * 0.045 - us * 0.17 + look * 0.035;
    const pz = P.hip[2] * (1 - aim) + P.sightZ * aim + this.back * (1 - 0.35 * aim) + sp * 0.03 + thr * 0.05 + wl * 0.17 + wind * 0.09 - hit2 * 0.2;
    m.root.position.set(px, py, pz);
    const slide = p.slide > 0 ? 1 : 0;
    m.root.rotation.set(
      P.rot[0] * (1 - aim) + this.rise * (1 - aim * 0.62) - this.swayY * 0.9 * (1 - aim * 0.8) - swap * 0.7 - sp * 0.28 + tilt * 0.22 - thr * 0.3 + this.fall * 0.9 + wl * 0.42 + wind * 0.25 + hit2 * 0.2 - us * 0.5 + look * 0.16,
      P.rot[1] * (1 - aim) + this.swayX * 1.1 * (1 - aim * 0.8) + sp * 0.42 + tilt * 0.12 + this.rollK * 0.3 + wl * 0.35 - wind * 0.35 + hit2 * 1.05 + look * 0.5,
      P.rot[2] * (1 - aim) + this.rollK + this.swayX * 1.6 * (1 - aim) + sp * 0.12 + bx * 1.5 - tilt * (side(id) ? 0.35 : 0.5) - slide * 0.12 * (1 - aim) - this.side * 2.2 * (1 - aim * 0.75) + wind * 0.3 + hit2 * 0.75 + look * Math.sin(this.idle * 1.4) * 0.35, "YXZ");
    this.parts(m, P, r, thr);
    // En visée, la manche droite du fusil à pompe masquerait la cible : elle passe derrière la crosse.
    if (id === "shotgun" && m.part.handR) m.part.handR.visible = aim < 0.55;
  }

  private readonly q = new THREE.Quaternion(); private readonly e = new THREE.Euler(); private readonly v = new THREE.Vector3();
  /** Petit à-coup transmis à toute l'arme (chargeur engagé, culasse relâchée). */
  private knock(at: number, r: number, up: number): void { if (r >= at && this.jolt < at) { this.jolt = at; this.riseV += up; this.backV += up * 0.12; } }

  private parts(m: GunModel, P: Pose, r: number, thr: number): void {
    const at = (n: string, x: number, y: number, z: number): void => { const o = m.part[n]; const q = m.rest[n]; if (o && q) o.position.set(q.x + x, q.y + y, q.z + z); };
    const shells = !!WEAPONS[m.id].shells; const small = side(m.id); const M = m.rest.mag ?? new THREE.Vector3(0, -0.04, -0.1);
    if (r < 0) this.jolt = -1; else if (r < this.jolt - 0.05) this.jolt = -1;
    // Déplace main et chargeur d'un bloc, en pivotant autour du chargeur.
    const carry = (names: string[], x: number, y: number, z: number, rx: number, rz: number): void => {
      this.q.setFromEuler(this.e.set(rx, 0, rz));
      for (const n of names) { const o = m.part[n]; const q = m.rest[n]; if (!o || !q) continue; o.position.copy(this.v.copy(q).sub(M).applyQuaternion(this.q)).add(M); o.position.x += x; o.position.y += y; o.position.z += z; o.quaternion.copy(this.q); }
    };
    let bolt = Math.sin(Math.PI * Math.min(1, this.bolt)) * P.bolt;
    if (this.hold && !(r > 0.88)) bolt = P.bolt;
    if (r > 0.88) this.hold = false;
    let hx = 0; let hy = 0; let hz = 0; let other = false;
    if (m.part.bolt) m.part.bolt.rotation.z = 0;
    if (r < 0) { carry(["mag", "handM"], 0, 0, 0, 0, 0); }
    else if (m.id === "revolver") {
      // Barillet basculé, douilles éjectées canon levé, six cartouches d'un coup, puis on referme.
      const open = span(r, 0.06, 0.18) * (1 - span(r, 0.8, 0.9)); const eject = span(r, 0.22, 0.36); const load = span(r, 0.46, 0.68); other = r > 0.36 && r < 0.86;
      const away = r < 0.42 ? eject : 1 - load;
      carry(["mag"], -0.032 * open, -0.012 * open - (r < 0.42 ? 0.3 * eject * eject : 0.03 * away), 0.09 * away, 0, 0);
      carry(["handM"], -0.032 * open - 0.05 * (1 - load), -0.012 * open - 0.24 * (1 - span(r, 0.38, 0.6)) - 0.3 * span(r, 0.72, 0.86), 0.1 * (1 - load), 0, 0);
      at("bolt", -0.032 * open, -0.012 * open, 0); if (m.part.mag) m.part.mag.visible = r < 0.34 || r > 0.42;
      const u = span(r, 0, 0.1) * (1 - span(r, 0.9, 1)); hx = -0.02 * u; hy = -0.1 * u; hz = 0.05 * u; this.knock(0.68, r, 0.5); this.knock(0.88, r, 0.9);
      bolt = 0;
    } else if (shells) {
      // Une cartouche par cycle : la main remonte du ceinturon, présente, pousse, repart.
      const up = span(r, 0.05, 0.5); const push = span(r, 0.52, 0.74); const gone = span(r, 0.8, 1); other = true;
      const top = m.id === "sniper"; const far = (1 - up) + gone;
      carry(["mag", "handM"], -0.05 * far, (top ? 0.055 : -0.05) * (1 - push) - 0.3 * far, (top ? 0.012 : 0.06) * (1 - push) + 0.08 * far, (top ? 0.35 : -0.3) * (1 - push), 0.3 * far);
      if (m.part.mag) m.part.mag.visible = r < 0.78; this.knock(0.7, r, 0.55);
      if (top) { bolt = P.bolt; this.cycle = 0.5; }
    } else {
      // La main quitte l'arme, saisit le chargeur, l'arrache, revient avec un plein, l'engage d'un coup sec.
      const leave = span(r, 0, 0.1); other = r > 0.1 && r < 0.84; const drop = small ? span(r, 0.12, 0.26) : 0;
      const grab = span(r, 0.1, 0.2); const pull = span(r, 0.22, 0.4); const back = span(r, 0.46, 0.64); const seat = span(r, 0.66, 0.72); const off = span(r, 0.77, 0.88);
      const out = r < 0.43 ? (small ? drop : pull) : 1 - back; const near = r < 0.43 ? 0 : 1 - seat;
      const mx = -0.06 * out; const my = -(small ? 0.42 : 0.34) * out * (r < 0.43 && small ? out : 1) - 0.035 * near; const mz = 0.09 * out + P.mag[2] * out; const rx = (small ? 0 : 0.5) * out + 0.06 * near;
      carry(["mag"], mx, my, mz, rx, 0);
      const lead = small ? (r < 0.43 ? 1 : out) : 1 - grab; const hid = r < 0.43 ? lead : 0;
      if (r < 0.43) carry(["handM"], small ? -0.06 : mx - 0.05 * hid, small ? -0.4 : my - 0.26 * hid, mz + 0.05 * hid, rx, 0); else carry(["handM"], mx - 0.07 * off, my - 0.3 * off, mz + 0.05 * off, rx, 0.3 * off);
      if (m.part.mag) m.part.mag.visible = !(out > 0.96);
      hx = -0.05 * leave; hy = -0.24 * leave; hz = 0.07 * leave;
      if (r >= 0.84) { const c = 1 - span(r, 0.84, 1); hx = -0.05 * c; hy = -0.24 * c; hz = 0.07 * c; }
      this.knock(0.7, r, 1.1); this.knock(0.9, r, 0.6);
      // Culasse du M4 : la main gauche presse l'arrêtoir ; les autres se réarment à la main droite.
      if (r > 0.8 && !small && m.id !== "m4") { const c = bump(r, 0.82, 0.88, 0.89, 0.92) * P.bolt; bolt = c; if (P.bolt) { const g = bump(r, 0.78, 0.84, 0.9, 1); const B = m.rest.bolt; const R = m.rest.handR!; if (B) at("handR", (B.x - R.x + 0.045) * g, (B.y - R.y - 0.005) * g, (B.z - R.z + 0.07) * g + c); } }
    }
    if (m.part.handM && m.part.handM.visible !== other) this.spare(m, other);
    if (r < 0 && m.part.mag) m.part.mag.visible = !shells;
    if (m.id === "sniper") {
      const c = r >= 0 ? 0 : bump(this.cycle, 0.2, 0.38, 0.5, 0.72); if (r < 0) bolt = c * P.bolt;
      if (m.part.bolt) m.part.bolt.rotation.z = r >= 0 ? -0.9 : -bump(this.cycle, 0.14, 0.24, 0.66, 0.8) * 0.9;
      at("handR", c * 0.012, c * 0.03, c * 0.03);
    } else if (r < 0.78 || !P.bolt || small || shells || m.id === "m4") at("handR", 0, 0, 0);
    if (m.id === "shotgun") { const c = bump(this.cycle, 0.16, 0.32, 0.38, 0.56) * 0.085; at("pump", 0, 0, c); if (r < 0) hz += c; }
    if (m.id === "revolver") { this.drumA += (this.drum * Math.PI / 3 - this.drumA) * 0.35; for (const n of ["bolt", "mag"]) if (m.part[n] && (r < 0 || n === "bolt")) m.part[n]!.rotation.z = this.drumA; }
    const u = ease(this.use); hy -= thr * 0.3 - u * 0.12; hx -= thr * 0.05; hz -= u * 0.12;
    at("handL", hx, hy, hz); if (m.id !== "revolver") at("bolt", 0, 0, bolt);
    at("trigger", 0, 0, this.bolt * 0.004);
  }
}
