/** Corps désarticulés : relie le squelette d'un robot détruit aux points de la physique. */
import * as THREE from "three";
import { Physics, type Body, type V3 } from "../core/physics";

type Names = readonly string[];
/** Os du modèle, dans l'ordre des points : bassin, buste, tête, bras gauche (3), bras droit (3), jambe gauche (3), jambe droite (3), puis colonne. */
const RIGS: Names[] = [
  ["Hips", "Chest", "Head", "Left_arm", "Left_elbow", "Left_wrist", "Right_arm", "Right_elbow", "Right_wrist", "Left_leg", "Left_knee", "Left_ankle", "Right_leg", "Right_knee", "Right_ankle", "Spine"],
  ["hips", "chest", "head", "upper_armL", "forearmL", "handL", "upper_armR", "forearmR", "handR", "thighL", "shinL", "footL", "thighR", "shinR", "footR", "spine"],
];
const RODS: [number, number, number?][] = [
  [0, 1], [1, 3], [1, 6], [3, 6], [0, 9], [0, 12], [9, 12], [1, 2], [2, 3, 0.35], [2, 6, 0.35], [0, 3, 0.3], [0, 6, 0.3], [1, 9, 0.3], [1, 12, 0.3], [3, 9, 0.12], [6, 12, 0.12],
  [3, 4], [4, 5], [6, 7], [7, 8], [9, 10], [10, 11], [12, 13], [13, 14], [3, 5, -0.4], [6, 8, -0.4], [9, 11, -0.45], [12, 14, -0.45], [10, 13, -0.75], [11, 14, -0.6], [2, 0, -0.8],
];
const RADII = [0.13, 0.15, 0.1, 0.09, 0.06, 0.06, 0.09, 0.06, 0.06, 0.1, 0.075, 0.07, 0.1, 0.075, 0.07];
const LIMBS: [number, number, number][] = [[3, 4, 1], [4, 5, 3], [6, 7, 1], [7, 8, 6], [9, 10, 0], [10, 11, 9], [12, 13, 0], [13, 14, 12]];
const A = new THREE.Vector3(); const B = new THREE.Vector3(); const C = new THREE.Vector3(); const Q = new THREE.Quaternion(); const P = new THREE.Quaternion(); const M = new THREE.Matrix4();

export class Ragdoll {
  readonly body: Body;
  private readonly bones: THREE.Object3D[];
  private readonly q0: THREE.Quaternion[];
  private readonly d0: THREE.Vector3[] = [];
  private readonly f0: [THREE.Quaternion, THREE.Quaternion];
  private readonly turn = RADII.map(() => new THREE.Quaternion());

  static bones(root: THREE.Object3D): THREE.Object3D[] | null {
    for (const names of RIGS) { const l = names.map((n) => root.getObjectByName(n)); if (l.every((o) => o)) return l as THREE.Object3D[]; }
    return null;
  }
  constructor(bones: THREE.Object3D[], scale: number, v: V3) {
    this.bones = bones;
    this.q0 = bones.map((b) => { b.updateWorldMatrix(true, false); return b.getWorldQuaternion(new THREE.Quaternion()); });
    const at = bones.slice(0, 15).map((b) => b.getWorldPosition(new THREE.Vector3()));
    // Le point « tête » est au milieu du crâne, pas à la nuque.
    at[2]!.add(A.copy(at[2]!).sub(at[1]!).normalize().multiplyScalar(0.1 * scale));
    for (const [i, r] of RADII.entries()) at[i]!.y = Math.max(at[i]!.y, r * scale + 0.005);
    this.body = Physics.body(at.map((p) => [p.x, p.y, p.z] as const), RODS, RADII.map((r) => r * scale), v, { bounce: 0.12, grip: 0.42, weights: [0.8, 1, 1.3, 1, 1.3, 1.5, 1, 1.3, 1.5, 0.9, 1.2, 1.4, 0.9, 1.2, 1.4] });
    for (const [a, b] of LIMBS) this.d0.push(at[b]!.clone().sub(at[a]!).normalize());
    this.d0.push(at[2]!.clone().sub(at[1]!).normalize());
    this.f0 = [this.frame(9, 12, 0, 1), this.frame(3, 6, 0, 1)].map((q) => q.invert()) as [THREE.Quaternion, THREE.Quaternion];
  }
  private p(i: number, o: THREE.Vector3): THREE.Vector3 { const p = this.body.pts[i]!; return o.set(p.x, p.y, p.z); }
  private frame(l: number, r: number, a: number, b: number): THREE.Quaternion {
    const x = this.p(l, new THREE.Vector3()).sub(this.p(r, A)).normalize(); const y = this.p(b, new THREE.Vector3()).sub(this.p(a, A)); const z = C.crossVectors(x, y).normalize(); y.crossVectors(z, x);
    return new THREE.Quaternion().setFromRotationMatrix(M.makeBasis(x, y, z));
  }
  private set(i: number, turn: THREE.Quaternion): void { const b = this.bones[i]!; Q.copy(turn).multiply(this.q0[i]!); b.parent!.updateWorldMatrix(true, false); b.quaternion.copy(b.parent!.getWorldQuaternion(P).invert().multiply(Q)); b.updateMatrix(); b.updateWorldMatrix(false, false); }

  /** Recopie la physique sur les os. */
  apply(): void {
    const t = this.turn; const b = this.bones[0]!;
    t[0]!.copy(this.frame(9, 12, 0, 1)).multiply(this.f0[0]); t[1]!.copy(this.frame(3, 6, 0, 1)).multiply(this.f0[1]);
    b.parent!.updateWorldMatrix(true, false); b.position.copy(b.parent!.worldToLocal(this.p(0, A))); this.set(0, t[0]!);
    this.set(15, t[2]!.copy(t[0]!).slerp(t[1]!, 0.5)); this.set(1, t[1]!);
    const swing = (i: number, a: number, e: number, from: THREE.Quaternion, d: THREE.Vector3): void => {
      B.copy(d).applyQuaternion(from); this.p(e, C).sub(this.p(a, A)).normalize(); t[i]!.setFromUnitVectors(B, C).multiply(from); this.set(i, t[i]!);
    };
    for (const [n, [a, e, from]] of LIMBS.entries()) swing(a, a, e, t[from]!, this.d0[n]!);
    swing(2, 1, 2, t[1]!, this.d0[8]!);
  }
}

/** Place un objet sur sa boîte physique. */
export function follow(o: THREE.Object3D, b: Body): void {
  const p = b.pts; A.set(p[1]!.x - p[0]!.x, p[1]!.y - p[0]!.y, p[1]!.z - p[0]!.z).normalize(); B.set(p[2]!.x - p[0]!.x, p[2]!.y - p[0]!.y, p[2]!.z - p[0]!.z); C.crossVectors(A, B).normalize(); B.crossVectors(C, A);
  o.quaternion.setFromRotationMatrix(M.makeBasis(A, B, C)); o.position.set(0, 0, 0); for (const q of p) { o.position.x += q.x / 8; o.position.y += q.y / 8; o.position.z += q.z / 8; }
}
