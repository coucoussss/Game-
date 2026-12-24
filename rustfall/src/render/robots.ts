import * as THREE from "three";
import { clone } from "three/examples/jsm/utils/SkeletonUtils.js";
import type { GLTF } from "three/examples/jsm/loaders/GLTFLoader.js";
import type { EnemyId } from "../data/enemies";
import type { Enemy } from "../core/world";
import type { Assets } from "./assets";
import type { Fx } from "./fx";
import type { Yard } from "./yard";
import { Physics, type Body as Phys } from "../core/physics";
import { Ragdoll, follow } from "./ragdoll";

interface Look { model: "shock" | "soldier" | "drone"; scale: number; tint: [number, number, number]; eye: [number, number, number]; show: string[]; stride: number }
const LOOK: Record<EnemyId, Look> = {
  trooper: { model: "shock", scale: 1.14, tint: [0.62, 0.64, 0.5], eye: [2.6, 0.75, 0.2], show: ["smg"], stride: 1 },
  runner: { model: "shock", scale: 1.06, tint: [0.95, 0.24, 0.12], eye: [4, 0.35, 0.12], show: [], stride: 0.95 },
  heavy: { model: "shock", scale: 1.62, tint: [0.85, 0.6, 0.16], eye: [1.15, 0.2, 0.06], show: ["gunHand", "gunBack"], stride: 1.5 },
  elite: { model: "soldier", scale: 1.0, tint: [0.75, 0.82, 0.92], eye: [0.5, 1.7, 3.2], show: ["Body"], stride: 1.1 },
  drone: { model: "drone", scale: 0.85, tint: [1.05, 0.95, 0.75], eye: [5, 0.8, 0.3], show: [], stride: 1 },
  boss: { model: "shock", scale: 2.95, tint: [0.62, 0.16, 0.1], eye: [1.7, 0.17, 0.05], show: ["gunHand", "gunBack"], stride: 2.6 },
};
const SPEED = { walk: 1.35, jog: 3.4, run: 5.6 };

interface Body {
  root: THREE.Object3D; type: EnemyId; mixer: THREE.AnimationMixer | null; acts: Record<string, THREE.AnimationAction>; cur: string;
  mats: THREE.MeshStandardMaterial[]; chest: THREE.Object3D | null; head: THREE.Object3D | null; blob: THREE.Mesh; meshes: THREE.Mesh[]; id: number; used: boolean; flash: number; phase: number;
  bones: THREE.Object3D[] | null; rag: Ragdoll | null; box: Phys | null; hit: { x: number; y: number; z: number; dx: number; dz: number; push: number } | null; chestQ: THREE.Quaternion; lean: number; leanV: number; dirX: number; dirZ: number; twist: number; fired: boolean; reloadT: number;
}
const was = (b: Body, e: Enemy): boolean => b.fired && e.state !== "fire";

/** Peinture industrielle écaillée sur acier : les plaques claires du modèle prennent la teinte, les pièces sombres restent du métal nu. */
function paint(m: THREE.MeshStandardMaterial, c: THREE.Color, kind: 0 | 1 | 2, scale: number): void {
  m.onBeforeCompile = (s) => {
    s.uniforms.uPaint = { value: c };
    s.vertexShader = s.vertexShader.replace("#include <common>", "#include <common>\nvarying vec3 vObj;").replace("#include <begin_vertex>", `#include <begin_vertex>\nvObj = position * ${scale.toFixed(2)};`);
    s.fragmentShader = s.fragmentShader.replace("#include <common>", `#include <common>
varying vec3 vObj; uniform vec3 uPaint; float gBare = 0.0, gGrime = 0.0;
float h3(vec3 p){ p = fract(p * .3183099 + .1); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float n3(vec3 x){ vec3 i = floor(x), f = fract(x); f = f*f*(3.0-2.0*f); return mix(mix(mix(h3(i), h3(i+vec3(1,0,0)), f.x), mix(h3(i+vec3(0,1,0)), h3(i+vec3(1,1,0)), f.x), f.y), mix(mix(h3(i+vec3(0,0,1)), h3(i+vec3(1,0,1)), f.x), mix(h3(i+vec3(0,1,1)), h3(i+vec3(1,1,1)), f.x), f.y), f.z); }`)
      .replace("#include <map_fragment>", `#include <map_fragment>
{ vec3 a = diffuseColor.rgb; float l = dot(a, vec3(.3, .55, .15)); float big = n3(vObj * 9.0) * .6 + n3(vObj * 23.0) * .4, fine = n3(vObj * 95.0), scr = n3(vObj * vec3(26.0, 190.0, 26.0));
  gGrime = smoothstep(.35, .8, big * .75 + fine * .25);
  ${kind === 1 ? "gBare = .8; diffuseColor.rgb = uPaint * (.55 + l * 1.2) * (.75 + .4 * fine);" : kind === 2 ? "float chip = smoothstep(.66, .7, big * .7 + fine * .34); gBare = chip; diffuseColor.rgb = mix(a * uPaint * 2.0, vec3(.42, .4, .38), chip * .8);" : `float plate = smoothstep(.06, .2, l); float chip = smoothstep(.57, .62, big * .62 + fine * .24 + scr * .16) * plate;
  gBare = max(1.0 - plate, chip); vec3 steel = vec3(.40, .385, .36) * (.45 + .8 * fine); vec3 rust = vec3(.23, .095, .04) * (.6 + .8 * fine);
  diffuseColor.rgb = mix(uPaint * (.34 + l * .75), mix(steel * mix(.42, 1.0, plate), rust, smoothstep(.5, .75, n3(vObj * 14.0 + 5.0)) * .7), gBare);`}
  diffuseColor.rgb *= mix(1.0, .5, gGrime * .75); }`)
      .replace("#include <roughnessmap_fragment>", "#include <roughnessmap_fragment>\nroughnessFactor = clamp(mix(.5, .34, gBare) + gGrime * .28 + (n3(vObj * 60.0) - .5) * .16, .2, .95);")
      .replace("#include <metalnessmap_fragment>", "#include <metalnessmap_fragment>\nmetalnessFactor = mix(.18, .92, gBare) * (1.0 - gGrime * .35);");
  };
  m.customProgramCacheKey = () => `robot${kind}${scale}`;
}

/** Corps des robots : un modèle animé par ennemi, recyclé d'une vague à l'autre. */
export class Robots {
  readonly group = new THREE.Group();
  private readonly pool: Body[] = [];
  private readonly byId = new Map<number, Body>();
  shadows = true;
  phys: Physics | null = null;
  private readonly blobMat: THREE.MeshBasicMaterial;
  private readonly tmp = new THREE.Vector3();
  private readonly q = new THREE.Quaternion();

  constructor(private readonly a: Assets, private yard: Yard) {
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
        const [cr, cg, cb] = gun ? [0.34, 0.35, 0.36] as const : l.tint;
        mat.color.setRGB(1, 1, 1); paint(mat, new THREE.Color(cr, cg, cb), gun ? 1 : type === "elite" || type === "drone" ? 2 : 0, l.scale);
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
      if (["melee", "hit", "death", "death2", "reload"].includes(c.name)) { x.setLoop(THREE.LoopOnce, 1); x.clampWhenFinished = true; }
      acts[c.name] = x;
    }
    const blob = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), this.blobMat);
    blob.rotation.x = -Math.PI / 2; blob.position.y = 0.03; blob.scale.setScalar(type === "drone" ? 1.3 : 1.25 * l.scale); blob.renderOrder = 1;
    root.add(blob);
    this.group.add(root);
    return { root, type, mixer, acts, cur: "", mats, chest, head, blob, meshes, id: 0, used: false, flash: 0, phase: Math.random() * 6, bones: Ragdoll.bones(m), rag: null, box: null, hit: null, chestQ: (chest as THREE.Object3D | null)?.quaternion.clone() ?? new THREE.Quaternion(), lean: 0, leanV: 0, dirX: 0, dirZ: 1, twist: 0, fired: false, reloadT: 0 };
  }

  /** Nouvelle carte : nouvelle lumière, nouveaux reflets. */
  move(yard: Yard, phys: Physics): void { this.reset(); this.yard = yard; this.phys = phys; for (const b of this.pool) for (const m of b.mats) { m.envMap = yard.probe; m.needsUpdate = true; } }

  /** Prépare à l'avance quelques corps de chaque type pour ne pas saccader en pleine partie. */
  warm(): void { for (const [t, n] of [["trooper", 5], ["runner", 4], ["drone", 3], ["heavy", 1], ["elite", 3], ["boss", 1]] as const) for (let i = 0; i < n; i++) { const b = this.make(t); b.root.visible = false; this.pool.push(b); } }
  showAll(on: boolean, at: readonly [number, number, number]): void { for (const b of this.pool) if (!b.used) { b.root.visible = on; b.root.position.set(at[0], at[1] - 1, at[2]); } }

  private play(b: Body, name: string, fade: number): void {
    if (b.cur === name || !b.acts[name]) return;
    const next = b.acts[name]!;
    next.reset().setEffectiveWeight(1).play();
    const prev = b.acts[b.cur];
    if (prev) next.crossFadeFrom(prev, fade, false); 
    b.cur = name;
  }
  private free(b: Body): void { b.used = false; b.root.visible = false; if (b.rag) this.phys?.remove(b.rag.body); if (b.box) this.phys?.remove(b.box); b.rag = b.box = b.hit = null; b.lean = b.leanV = b.twist = b.reloadT = 0; }
  reset(): void { for (const b of this.pool) this.free(b); this.byId.clear(); }
  /** Balle ou souffle reçu : fait vaciller le robot, et lance son épave si c'était le coup de grâce. */
  impact(id: number, x: number, y: number, z: number, dx: number, dz: number, push: number): void {
    const b = this.byId.get(id); if (!b) return;
    if (b.rag || b.box) return;
    b.hit = { x, y, z, dx, dz, push }; b.dirX = dx; b.dirZ = dz; b.leanV = Math.min(9, b.leanV + 2.2 + push * 1.1);
  }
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
    for (const [id, b] of this.byId) if (!seen.has(id)) { this.free(b); this.byId.delete(id); }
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
    b.blob.visible = !dead;
    const sink = dead ? Math.max(0, e.t - 12.6) * 0.5 : 0;
    if (dead && this.phys && dt > 0) { this.wreck(b, e, dt, sink, fx); return; }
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
    const melee = e.state === "melee"; const armed = e.def.burst > 0; const calm = e.mind === "calm" && e.state === "move";
    // Vitesse dans le repère du robot : il marche de face, à reculons ou en crabe sans que ses pieds glissent.
    const vf = e.vx * Math.sin(e.yaw) + e.vz * Math.cos(e.yaw); const vs = e.vx * Math.cos(e.yaw) - e.vz * Math.sin(e.yaw);
    const spent = e.shots === 0 && was(b, e) && armed && e.state === "move" && v < 1.4; if (spent) b.reloadT = 1.1;
    b.fired = e.state === "fire"; b.reloadT = e.state === "move" && v < 1.6 && !calm ? Math.max(0, b.reloadT - dt) : 0;
    if (melee) this.play(b, "melee", 0.08);
    else if (v < 0.35 || e.state === "spawn") this.play(b, b.reloadT > 0 ? "reload" : e.crouch > 0.5 ? "crouch" : calm ? "calm" : "idle", 0.2);
    else if (!armed && v > 3) this.play(b, "run", 0.15);
    else if (calm || (e.mind === "search" && v < 2)) this.play(b, calm ? "patrol" : "walk", 0.25);
    else this.play(b, v / st > 2.1 ? "jog" : "walk", 0.18);
    // Les jambes suivent la marche, le buste reste tourné vers la cible.
    const back = vf < -0.35 ? -1 : 1; const turn = v < 0.5 || melee ? 0 : Math.max(-1.05, Math.min(1.05, Math.atan2(vs * back, Math.abs(vf) + 0.01)));
    b.twist += (turn - b.twist) * (1 - Math.exp(-dt * 9)); b.root.rotation.y = e.yaw + b.twist;
    const act = b.acts[b.cur];
    if (act) act.timeScale = b.cur === "walk" || b.cur === "patrol" ? (v / st / SPEED.walk) * back : b.cur === "jog" ? (v / st / SPEED.jog) * back : b.cur === "run" ? v / st / SPEED.run : melee ? 1.35 : b.cur === "reload" ? 1.6 : 1;
    // Le mélangeur n'écrit un os que si sa valeur change : on lui rend sa pose avant, sinon nos rotations s'additionnent.
    if (b.chest) b.chest.quaternion.copy(b.chestQ);
    b.mixer.update(dt);
    if (b.chest) b.chestQ.copy(b.chest.quaternion);
    // Le buste part dans le sens de l'impact puis revient, comme un ressort.
    b.leanV += (-b.lean * 210 - b.leanV * 17) * Math.min(dt, 0.03); b.lean += b.leanV * Math.min(dt, 0.03);
    if (b.chest && Math.abs(b.lean) > 0.004) {
      const c = b.chest; c.updateWorldMatrix(true, false); c.getWorldQuaternion(this.q).invert(); this.tmp.set(b.dirZ, 0, -b.dirX).applyQuaternion(this.q).normalize();
      c.rotateOnAxis(this.tmp, Math.max(-0.5, Math.min(0.9, b.lean * 1.6)) / LOOK[b.type].scale);
    }
    if (b.chest && !melee) {
      // Le buste suit la hauteur de la cible et encaisse les impacts.
      const p = Math.atan2(eye.y - 0.3 - (e.y + e.def.height * 0.75), Math.hypot(e.x - eye.x, e.z - eye.z));
      const aim = !armed || calm ? 0 : p;
      const kick = e.state === "fire" ? Math.sin(e.t * 60) * 0.02 : 0;
      this.tmp.set(1, 0, 0);
      b.chest.rotateOnAxis(this.tmp, -aim * 0.9 - e.flinch * 0.55 + kick);
      // Au calme, le robot balaie les alentours du regard ; au combat, son buste compense la rotation des jambes.
      const scan = v < 0.35 && calm ? Math.sin(e.t * 0.7 + e.id * 2.1) * 0.55 : e.mind === "search" && v < 0.8 ? Math.sin(e.t * 1.9 + e.id) * 0.5 : 0;
      b.chest.rotateOnAxis(this.tmp.set(0, 1, 0), Math.sin(e.id * 7 + e.t * 9) * e.flinch * 0.3 - b.twist * 0.85 + scan);
    }
  }

  /** Épave : la physique prend le relais de l'animation à l'instant de la destruction. */
  private wreck(b: Body, e: Enemy, dt: number, sink: number, fx: Fx): void {
    const phys = this.phys!; const l = LOOK[b.type]; const h = b.hit; const v = [e.vx * 0.8, 0.4, e.vz * 0.8] as const;
    if (!b.rag && !b.box) {
      if (b.type === "drone") { b.root.rotation.set(0, 0, 0); b.root.children[0]!.rotation.set(0, 0, 0); b.box = phys.add(Physics.box(e.x, e.y, e.z, 0.4, 0.26, 0.4, e.yaw, [e.vx, 1.5, e.vz], { bounce: 0.3, grip: 0.4 })); }
      else if (b.bones) { b.rag = new Ragdoll(b.bones, l.scale, v); phys.add(b.rag.body); if (b.head) b.head.scale.setScalar(e.headHit && b.type !== "boss" ? 0.001 : 1); }
      const body = b.rag?.body ?? b.box;
      if (h && body) { const f = Math.min(9, 2.4 + h.push * 0.95) / (b.type === "boss" ? 2.5 : b.type === "heavy" ? 1.5 : 1); phys.push(body, h.x, h.y, h.z, h.push > 7 ? 3 : 0.95 * l.scale, h.dx * f * 1.5, h.push > 7 ? 4 : 1, h.dz * f * 1.5); }
    }
    const body = b.rag?.body ?? b.box; if (!body) return;
    if (sink > 0) { body.asleep = true; b.root.position.y = (b.box ? b.root.position.y : 0) - (b.box ? dt * 0.5 : sink); return; }
    if (b.rag && !body.asleep) b.rag.apply(); else if (b.box) follow(b.root, b.box);
    const p = body.pts[e.t % 0.5 < 0.25 ? 0 : 1]!;
    if (e.t < 3 && Math.random() < dt * 6) for (let i = 0; i < 4; i++) fx.spark(p.x, p.y + 0.1, p.z, 0, 1.5, 0, 2, 0.35);
    if (e.t < 6 && Math.random() < dt * (b.box ? 14 : 5)) fx.add({ x: p.x, y: p.y + 0.1, z: p.z, vy: 0.7, life: 1.4, s0: 0.12, s1: 0.8, cell: (Math.random() * 4) | 0, r: 0.1, gg: 0.1, b: 0.1, a: 0.3, add: 0, spin: 0.5 });
  }
}
