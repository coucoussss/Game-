/** Otages : corps humains animés, liés puis libérés, qui suivent le joueur en courant et se baissent sous les tirs. */
import * as THREE from "three";
import { clone } from "three/examples/jsm/utils/SkeletonUtils.js";
import type { GLTF } from "three/examples/jsm/loaders/GLTFLoader.js";
import type { Hostage } from "../core/mission";
import type { Yard } from "./yard";

interface Person { root: THREE.Group; mixer: THREE.AnimationMixer; acts: Record<string, THREE.AnimationAction>; cur: string; mats: THREE.MeshStandardMaterial[]; arms: THREE.Object3D[]; ties: THREE.Mesh; head: THREE.Object3D | null; rise: number; keep: THREE.Quaternion[] }
const PACE = { walk: 1.35, jog: 3.4, run: 5.6, sneak: 1.1 };

export class People {
  readonly group = new THREE.Group();
  private readonly list: Person[] = [];
  private readonly v = new THREE.Vector3(); private readonly q = new THREE.Quaternion();
  private readonly tie = new THREE.MeshStandardMaterial({ color: 0x15171a, roughness: 0.6 });
  private readonly tieGeo = new THREE.TorusGeometry(0.052, 0.011, 8, 20);

  constructor(src: readonly GLTF[]) {
    for (const g of src) {
      const m = clone(g.scene); const root = new THREE.Group(); root.add(m); root.visible = false; const mats: THREE.MeshStandardMaterial[] = [];
      m.traverse((o) => {
        const k = o as THREE.Mesh; if (!k.isMesh) return; k.castShadow = k.receiveShadow = true; k.frustumCulled = false; const a = k.material as THREE.MeshStandardMaterial;
        // Cheveux, cils et sourcils : découpe nette plutôt que transparence, qui se trierait mal.
        if (/hair|short|pony|brow|lash/i.test(a.name)) { a.transparent = false; a.alphaTest = /lash|brow/i.test(a.name) ? 0.3 : 0.45; a.alphaToCoverage = true; a.side = THREE.DoubleSide; a.depthWrite = true; }
        else { a.transparent = false; a.alphaTest = 0; a.depthWrite = true; }
        a.metalness = 0; a.roughness = /body/i.test(a.name) ? 0.52 : /low-poly/i.test(a.name) ? 0.12 : Math.max(0.65, a.roughness); if (!mats.includes(a)) mats.push(a);
      });
      const mixer = new THREE.AnimationMixer(m); const acts: Person["acts"] = {}; for (const c of g.animations) acts[c.name] = mixer.clipAction(c);
      const get = (n: string): THREE.Object3D | null => m.getObjectByName(n) ?? null; const ties = new THREE.Mesh(this.tieGeo, this.tie); root.add(ties);
      this.group.add(root); this.list.push({ root, mixer, acts, cur: "", mats, arms: ["upperarm_l", "lowerarm_l", "upperarm_r", "lowerarm_r"].map(get).filter((o): o is THREE.Object3D => !!o), ties, head: get("head"), rise: 0, keep: [] });
    }
  }
  setEnv(t: THREE.Texture | null): void { for (const p of this.list) for (const m of p.mats) { m.envMap = t; m.needsUpdate = true; } }
  hide(): void { for (const p of this.list) { p.root.visible = false; p.cur = ""; p.mixer.stopAllAction(); } }
  showAll(on: boolean, at: readonly [number, number, number]): void { for (const p of this.list) { p.root.visible = on; p.root.position.set(at[0], at[1] - 1.2, at[2]); } }
  private play(p: Person, n: string, fade: number): void { if (p.cur === n || !p.acts[n]) return; const a = p.acts[n]!; a.reset().setEffectiveWeight(1).play(); a.time = Math.random() * a.getClip().duration; const o = p.acts[p.cur]; if (o) a.crossFadeFrom(o, fade, false); p.cur = n; }
  /** Oriente un os dans l'espace de la scène, quelle que soit sa pose. */
  private aim(bone: THREE.Object3D, child: THREE.Object3D, dir: THREE.Vector3): void {
    bone.updateWorldMatrix(true, false); child.updateWorldMatrix(true, false);
    const a = new THREE.Vector3().setFromMatrixPosition(bone.matrixWorld); const b = new THREE.Vector3().setFromMatrixPosition(child.matrixWorld).sub(a).normalize();
    const w = bone.getWorldQuaternion(new THREE.Quaternion()); this.q.setFromUnitVectors(b, dir).multiply(w); bone.parent!.getWorldQuaternion(w).invert(); bone.quaternion.copy(w.multiply(this.q)); bone.updateMatrixWorld(true);
  }

  update(list: readonly Hostage[], dt: number, eye: THREE.Vector3, yard: Yard): void {
    for (const [i, p] of this.list.entries()) {
      const h = list[i]; p.root.visible = !!h && !(h.state === "safe" && h.t > 1.2); if (!h) continue;
      const v = Math.hypot(h.vx, h.vz); const bound = h.state === "bound";
      p.root.position.set(h.x, h.y, h.z); p.root.rotation.y = h.yaw;
      if (bound) this.play(p, "bound", 0.2);
      else if (h.state === "rise") this.play(p, h.t < 0.5 ? "bound" : "idle", 0.9);
      else if (v < 0.4) this.play(p, h.fear > 0.5 ? "fear" : "idle", 0.35);
      else this.play(p, h.fear > 0.6 && v < 2 ? "sneak" : v > 4.3 ? "run" : v > 2 ? "jog" : "walk", 0.25);
      const a = p.acts[p.cur]; if (a) a.timeScale = p.cur in PACE ? v / PACE[p.cur as keyof typeof PACE] : bound ? 0.4 : 1;
      // Le mélangeur n'écrit un os que si sa valeur change : on lui rend sa pose, sinon nos rotations s'additionnent.
      const own = p.head ? [...p.arms, p.head] : p.arms; for (const [k, q] of p.keep.entries()) own[k]!.quaternion.copy(q);
      p.mixer.update(dt); p.keep = own.map((o) => o.quaternion.clone());
      p.rise = bound ? 0 : Math.min(1, p.rise + dt * 1.4); p.ties.visible = bound;
      // Mains liées dans le dos tant que personne n'est venu.
      if (p.rise < 1 && p.arms.length === 4) {
        const y = h.yaw; const f = { x: Math.sin(y), z: Math.cos(y) }; const w: THREE.Vector3[] = [];
        for (const [k, s] of [[0, 1], [2, -1]] as const) {
          const up = p.arms[k]!; const lo = p.arms[k + 1]!; const hand = lo.children.find((c) => /hand/.test(c.name)); if (!hand) continue; const q1 = up.quaternion.clone(); const q2 = lo.quaternion.clone();
          this.aim(up, lo, this.v.set(f.x * -0.42 + f.z * 0.16 * s, -0.9, f.z * -0.42 - f.x * 0.16 * s).normalize());
          this.aim(lo, hand, this.v.set(f.x * -0.3 - f.z * 0.62 * s, -0.55, f.z * -0.3 + f.x * 0.62 * s).normalize());
          up.quaternion.slerp(q1, p.rise); lo.quaternion.slerp(q2, p.rise); up.updateMatrixWorld(true); w.push(new THREE.Vector3().setFromMatrixPosition(hand.matrixWorld));
        }
        if (w.length === 2) { p.ties.position.copy(p.root.worldToLocal(w[0]!.add(w[1]!).multiplyScalar(0.5))); p.ties.rotation.set(1.2, 0, 0); p.ties.scale.set(1.35, 1, 1); }
      }
      // Il suit le joueur du regard.
      if (p.head && v < 1) {
        const d = Math.atan2(eye.x - h.x, eye.z - h.z) - h.yaw; const turn = Math.max(-0.9, Math.min(0.9, Math.atan2(Math.sin(d), Math.cos(d)))); const far = Math.hypot(eye.x - h.x, eye.z - h.z);
        if (far < 9) { p.head.getWorldQuaternion(this.q).invert(); p.head.rotateOnAxis(this.v.set(0, 1, 0).applyQuaternion(this.q).normalize(), turn * 0.7); }
      }
      const amb = yard.ambient(h.x, h.z); for (const m of p.mats) m.envMapIntensity = amb;
    }
  }
}
