import * as THREE from "three";
import { clone } from "three/examples/jsm/utils/SkeletonUtils.js";
import type { GLTF } from "three/examples/jsm/loaders/GLTFLoader.js";
import type { EnemyId } from "../data/enemies";
import type { Enemy } from "../core/world";
import type { Assets } from "./assets";
import type { Fx } from "./fx";
import type { Yard } from "./yard";

interface Look { model: "shock" | "soldier" | "drone"; scale: number; tint: [number, number, number]; eye: [number, number, number]; show: string[]; stride: number }
const LOOK: Record<EnemyId, Look> = {
  trooper: { model: "shock", scale: 1.14, tint: [2.3, 2.1, 1.75], eye: [2.6, 0.75, 0.2], show: ["smg"], stride: 1 },
  runner: { model: "shock", scale: 1.06, tint: [3.4, 1.35, 0.75], eye: [4, 0.35, 0.12], show: [], stride: 0.95 },
  heavy: { model: "shock", scale: 1.62, tint: [1.5, 1.75, 1.5], eye: [1.15, 0.2, 0.06], show: ["gunHand", "gunBack"], stride: 1.5 },
  elite: { model: "soldier", scale: 1.0, tint: [2.2, 2.3, 2.5], eye: [0.5, 1.7, 3.2], show: ["Body"], stride: 1.1 },
  drone: { model: "drone", scale: 0.85, tint: [1.15, 1.1, 1.05], eye: [5, 0.8, 0.3], show: [], stride: 1 },
  boss: { model: "shock", scale: 2.95, tint: [1.9, 1.25, 1.05], eye: [1.7, 0.17, 0.05], show: ["gunHand", "gunBack"], stride: 2.6 },
};
const SPEED = { walk: 1.35, jog: 3.4, run: 5.6 };

interface Body {
  root: THREE.Object3D; type: EnemyId; mixer: THREE.AnimationMixer | null; acts: Record<string, THREE.AnimationAction>; cur: string;
  mats: THREE.MeshStandardMaterial[]; chest: THREE.Object3D | null; head: THREE.Object3D | null; blob: THREE.Mesh; meshes: THREE.Mesh[]; id: number; used: boolean; flash: number; phase: number;
}

/** Corps des robots : un modèle animé par ennemi, recyclé d'une vague à l'autre. */
export class Robots {
  readonly group = new THREE.Group();
  private readonly pool: Body[] = [];
  private readonly byId = new Map<number, Body>();
  shadows = true;
  private readonly blobMat: THREE.MeshBasicMaterial;
  private readonly tmp = new THREE.Vector3();

  constructor(private readonly a: Assets, private readonly yard: Yard) {
    const c = document.createElement("canvas"); c.width = c.height = 64;
    const g = c.getContext("2d")!; const gr = g.createRadialGradient(32, 32, 4, 32, 32, 31);
    gr.addColorStop(0, "rgba(0,0,0,.62)"); gr.addColorStop(0.6, "rgba(0,0,0,.3)"); gr.addColorStop(1, "rgba(0,0,0,0)");
    g.fillStyle = gr; g.fillRect(0, 0, 64, 64);
    this.blobMat = new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(c), transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -3, polygonOffsetUnits: -3 });
  }

  private make(type: EnemyId): Body {
    const l = LOOK[type];
    const src: GLTF = this.a[l.model];
    const root = new THREE.Group();
    const m = clone(src.scene);
    m.scale.setScalar(l.scale);
    root.add(m);
    const mats: THREE.MeshStandardMaterial[] = [];
    const meshes: THREE.Mesh[] = [];
    const cache = new Map<THREE.Material, THREE.MeshStandardMaterial>();
    let chest: THREE.Object3D | null = null;
    let head: THREE.Object3D | null = null;
    m.traverse((o) => {
      if (/^chest$/i.test(o.name)) chest = o;
      if (/^head$/i.test(o.name)) head = o;
      const k = o as THREE.Mesh;
      if (!k.isMesh) return;
      if (l.model === "shock" && ["smg", "gunHand", "gunBack"].includes(o.name) && !l.show.includes(o.name)) { o.visible = false; return; }
      const old = k.material as THREE.MeshStandardMaterial;
      let mat = cache.get(old);
      if (!mat) {
        mat = old.clone();
        const gun = /smg|cannon/.test(old.name);
        const [cr, cg, cb] = gun ? [1.7, 1.7, 1.7] as const : l.tint;
        mat.color.setRGB(cr, cg, cb);
        mat.emissive.setRGB(...l.eye);
        if (gun && !old.emissiveMap) mat.emissive.setRGB(0, 0, 0);
        mat.envMap = this.yard.probe;
        if (type === "drone") mat.metalness = 0.4;
        mat.userData.em = mat.emissive.clone();
        cache.set(old, mat); mats.push(mat);
      }
      k.material = mat; k.frustumCulled = false; meshes.push(k);
      if (!(k as THREE.SkinnedMesh).isSkinnedMesh && type !== "drone") k.frustumCulled = false;
    });
    const mixer = src.animations.length ? new THREE.AnimationMixer(m) : null;
    const acts: Record<string, THREE.AnimationAction> = {};
    if (mixer) for (const c of src.animations) {
      const x = mixer.clipAction(c);
      if (["melee", "hit", "death", "death2"].includes(c.name)) { x.setLoop(THREE.LoopOnce, 1); x.clampWhenFinished = true; }
      acts[c.name] = x;
    }
    const blob = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), this.blobMat);
    blob.rotation.x = -Math.PI / 2; blob.position.y = 0.03; blob.scale.setScalar(type === "drone" ? 1.3 : 1.25 * l.scale); blob.renderOrder = 1;
    root.add(blob);
    this.group.add(root);
    return { root, type, mixer, acts, cur: "", mats, chest, head, blob, meshes, id: 0, used: false, flash: 0, phase: Math.random() * 6 };
  }

  /** Prépare à l'avance quelques corps de chaque type pour ne pas saccader en pleine partie. */
  warm(): void { for (const [t, n] of [["trooper", 5], ["runner", 4], ["drone", 3], ["heavy", 1], ["elite", 3], ["boss", 1]] as const) for (let i = 0; i < n; i++) { const b = this.make(t); b.root.visible = false; this.pool.push(b); } }
  showAll(on: boolean): void { for (const b of this.pool) if (!b.used) { b.root.visible = on; b.root.position.set(8, 0, -2); } }

  private play(b: Body, name: string, fade: number): void {
    if (b.cur === name || !b.acts[name]) return;
    const next = b.acts[name]!;
    next.reset().setEffectiveWeight(1).play();
    const prev = b.acts[b.cur];
    if (prev) next.crossFadeFrom(prev, fade, false); 
    b.cur = name;
  }
  reset(): void { for (const b of this.pool) { b.used = false; b.root.visible = false; } this.byId.clear(); }
  flash(id: number): void { const b = this.byId.get(id); if (b) b.flash = 1; }
  headOf(id: number, out: THREE.Vector3): THREE.Vector3 | null { const b = this.byId.get(id); return b?.head ? b.head.getWorldPosition(out) : null; }

  update(list: readonly Enemy[], dt: number, eye: { x: number; y: number; z: number }, fx: Fx): void {
    const seen = new Set<number>();
    for (const e of list) {
      seen.add(e.id);
      let b = this.byId.get(e.id);
      if (!b) {
        b = this.pool.find((q) => !q.used && q.type === e.def.id);
        if (!b) { b = this.make(e.def.id); this.pool.push(b); }
        b.used = true; b.id = e.id; b.root.visible = true; b.flash = 0; b.cur = "";
        b.mixer?.stopAllAction();
        this.byId.set(e.id, b);
      }
      this.pose(b, e, dt, eye, fx);
    }
    for (const [id, b] of this.byId) if (!seen.has(id)) { b.used = false; b.root.visible = false; this.byId.delete(id); }
  }

  private pose(b: Body, e: Enemy, dt: number, eye: { x: number; y: number; z: number }, fx: Fx): void {
    const dead = e.state === "dead";
    const drone = e.def.id === "drone";
    const amb = this.yard.ambient(e.x, e.z);
    b.flash = Math.max(0, b.flash - dt * 9);
    const charge = e.state === "aim" ? 1 + 0.8 * Math.abs(Math.sin(e.t * 22)) : 1;
    const off = dead ? Math.max(0, 1 - e.t * 2.5) * (Math.random() < 0.7 ? 1 : 0.1) : charge;
    for (const m of b.mats) {
      m.envMapIntensity = amb;
      const em = m.userData.em as THREE.Color;
      m.emissive.copy(em).multiplyScalar(off);
      m.emissiveIntensity = 1;
    }
    for (const m of b.meshes) { m.castShadow = this.shadows; m.receiveShadow = true; }
    b.blob.visible = !dead || e.t < 2;
    const sink = dead ? Math.max(0, e.t - 3.8) * 0.9 : 0;
    let y = e.y;
    if (e.state === "spawn" && !drone) {
      // Atterrissage : les robots tombent du ciel sur leurs pieds.
      const u = Math.min(1, e.t / 0.42);
      y += (1 - u * u) * 9;
      if (u >= 1 && e.t - dt < 0.42) for (let i = 0; i < 7; i++) { const a = i * 0.9; fx.add({ x: e.x, y: 0.15, z: e.z, vx: Math.cos(a) * 2.4, vy: 0.3, vz: Math.sin(a) * 2.4, drag: 3, life: 0.8, s0: 0.3, s1: 1.1 * LOOK[b.type].scale, cell: i & 3, r: 0.6, gg: 0.5, b: 0.4, a: 0.3, add: 0 }); }
    }
    b.root.position.set(e.x, y - sink, e.z);
    b.root.rotation.y = e.yaw;
    if (drone) {
      const s = b.root.children[0]!;
      const vf = e.vx * Math.sin(e.yaw) + e.vz * Math.cos(e.yaw);
      const vr = e.vx * Math.cos(e.yaw) - e.vz * Math.sin(e.yaw);
      s.rotation.x = dead ? s.rotation.x + dt * 5 : vf * 0.09 + Math.max(-0.5, Math.min(0.7, Math.atan2(e.y - eye.y, Math.hypot(e.x - eye.x, e.z - eye.z)))) * 0.8;
      s.rotation.z = dead ? s.rotation.z + dt * 3 : -vr * 0.09;
      if (dead && Math.random() < 0.4) fx.add({ x: e.x, y: e.y, z: e.z, vy: 0.8, life: 0.8, s0: 0.15, s1: 0.7, cell: (Math.random() * 4) | 0, r: 0.1, gg: 0.1, b: 0.1, a: 0.4, add: 0 });
      b.blob.position.y = -y + 0.04;
      return;
    }
    if (!b.mixer) return;
    if (dead) {
      if (!b.cur.startsWith("death")) this.play(b, e.def.id === "boss" || e.id % 2 ? "death" : "death2", 0.08);
      b.mixer.update(dt * 1.25);
      if (b.head) b.head.scale.setScalar(e.headHit && e.def.id !== "boss" ? 0.001 : 1);
      if (e.t < 2.4 && Math.random() < dt * 7) for (let i = 0; i < 4; i++) fx.spark(e.x, 0.35 + Math.random() * 0.3, e.z, 0, 1.5, 0, 2, 0.35);
      return;
    }
    if (b.head) b.head.scale.setScalar(1);
    const v = Math.hypot(e.vx, e.vz);
    const st = LOOK[b.type].stride;
    const melee = e.state === "melee";
    if (melee) this.play(b, "melee", 0.08);
    else if (v < 0.35 || e.state === "spawn") this.play(b, "idle", 0.18);
    else if (e.def.burst === 0 && v > 3) this.play(b, "run", 0.15);
    else this.play(b, v / st > 2.1 ? "jog" : "walk", 0.18);
    const act = b.acts[b.cur];
    if (act) {
      const back = e.vx * Math.sin(e.yaw) + e.vz * Math.cos(e.yaw) < -0.3 ? -1 : 1;
      act.timeScale = b.cur === "walk" ? (v / st / SPEED.walk) * back : b.cur === "jog" ? v / st / SPEED.jog : b.cur === "run" ? v / st / SPEED.run : melee ? 1.35 : 1;
    }
    b.mixer.update(dt);
    if (b.chest && !melee) {
      // Le buste suit la hauteur de la cible et encaisse les impacts.
      const p = Math.atan2(eye.y - 0.3 - (e.y + e.def.height * 0.75), Math.hypot(e.x - eye.x, e.z - eye.z));
      const aim = e.def.burst === 0 ? 0 : p;
      const kick = e.state === "fire" ? Math.sin(e.t * 60) * 0.02 : 0;
      this.tmp.set(1, 0, 0);
      b.chest.rotateOnAxis(this.tmp, -aim * 0.9 - e.flinch * 0.55 + kick);
      b.chest.rotateOnAxis(this.tmp.set(0, 1, 0), Math.sin(e.id * 7 + e.t * 9) * e.flinch * 0.3);
    }
  }
}
