/** Objets libres du décor : pneus, bidons, caisses… On les bouscule, on tire dedans, les explosions les emportent. */
import * as THREE from "three";
import type { Level } from "../core/collide";
import { Physics, type Body } from "../core/physics";
import { Rng } from "../core/rng";
import type { Yard } from "./yard";
import { follow } from "./ragdoll";

const KINDS: { name: string; n: number; y?: number; flat?: boolean; bounce: number; grip: number }[] = [
  { name: "old_tyre", n: 5, flat: true, bounce: 0.45, grip: 0.5 }, { name: "metal_jerrycan_green", n: 5, bounce: 0.2, grip: 0.4 }, { name: "small_lpg_tank", n: 4, bounce: 0.25, grip: 0.3 },
  { name: "wooden_crate_02", n: 5, bounce: 0.1, grip: 0.55 }, { name: "ammo_box", n: 4, bounce: 0.15, grip: 0.45 }, { name: "trashbag", n: 4, bounce: 0.02, grip: 0.8 },
];
interface Item { o: THREE.Group; b: Body; mats: THREE.MeshStandardMaterial[]; h: THREE.Vector3; loose: number }

export class Debris {
  readonly group = new THREE.Group();
  private readonly items: Item[] = [];
  private readonly loose: Item[] = [];
  shadows = true;

  constructor(props: THREE.Object3D, private readonly yard: Yard, readonly phys: Physics, private readonly level: Level, private readonly clearOf: readonly (readonly [number, number])[]) {
    for (const k of KINDS) {
      const src = props.getObjectByName(k.name); if (!src) continue;
      for (let i = 0; i < k.n; i++) {
        const m = src.clone(true); if (k.flat) { const g = new THREE.Group(); m.rotation.x = Math.PI / 2; g.add(m); this.items.push(this.wrap(g)); } else this.items.push(this.wrap(m));
      }
    }
  }
  private wrap(m: THREE.Object3D): Item {
    const o = new THREE.Group(); const mats: THREE.MeshStandardMaterial[] = []; const seen = new Map<THREE.Material, THREE.MeshStandardMaterial>();
    m.position.set(0, 0, 0); m.updateMatrixWorld(true); const box = new THREE.Box3().setFromObject(m); const c = box.getCenter(new THREE.Vector3()); m.position.sub(c); o.add(m);
    m.traverse((q) => { const k = q as THREE.Mesh; if (!k.isMesh) return; const old = k.material as THREE.MeshStandardMaterial; let n = seen.get(old); if (!n) { n = old.clone(); n.envMap = this.yard.probe; seen.set(old, n); mats.push(n); } k.material = n; k.castShadow = k.receiveShadow = true; });
    const h = box.getSize(new THREE.Vector3()).multiplyScalar(0.5); this.group.add(o);
    return { o, mats, h, b: Physics.box(0, 0, 0, h.x, h.y, h.z, 0), loose: 0 };
  }
  dispose(): void { for (const l of [...this.loose]) this.drop(l); for (const it of this.items) for (const m of it.mats) m.dispose(); this.group.removeFromParent(); }
  /** Repose les objets, chaque fois au même endroit, contre les murs et hors du point de départ. */
  reset(): void {
    this.phys.clear(); for (const l of this.loose) this.group.remove(l.o); this.loose.length = 0;
    const r = new Rng(77); const kinds = KINDS.flatMap((k) => Array.from({ length: k.n }, () => k));
    for (const [i, it] of this.items.entries()) {
      let x = 0; let z = 0; const R = Math.hypot(it.h.x, it.h.z);
      for (let t = 0; t < 120; t++) {
        x = r.range(-this.level.halfX + 2, this.level.halfX - 2); z = r.range(-this.level.halfZ + 2, this.level.halfZ - 2);
        const open = this.level.floor(x, z, R * 1.7, 3) < 0.01 && this.clearOf.every((q) => Math.hypot(x - q[0], z - q[1]) > 2.4); const wall = this.level.floor(x, z, R + 1.5, 9) > 0.5;
        if (open && (wall || t > 90) && this.items.every((q, j) => j >= i || Math.hypot(q.b.pts[0]!.x - x, q.b.pts[0]!.z - z) > 1)) break;
      }
      it.b = this.phys.add(Physics.box(x, it.h.y + 0.02, z, it.h.x, it.h.y, it.h.z, r.range(0, 6.28), [0, 0, 0], kinds[i])); follow(it.o, it.b); this.light(it);
    }
  }
  /** Petit objet jeté (chargeur vide) : disparaît après quelques secondes. */
  toss(m: THREE.Object3D, at: THREE.Vector3, yaw: number, v: THREE.Vector3): void {
    const it = this.wrap(m); it.loose = 12; it.b = this.phys.add(Physics.box(at.x, Math.max(0.1, at.y), at.z, Math.max(0.02, it.h.x), Math.max(0.02, it.h.y), Math.max(0.02, it.h.z), yaw, [v.x, v.y, v.z], { bounce: 0.2, grip: 0.45 })); this.loose.push(it);
    if (this.loose.length > 6) this.drop(this.loose[0]!); this.light(it);
  }
  private drop(it: Item): void { this.phys.remove(it.b); this.group.remove(it.o); for (const m of it.mats) m.dispose(); this.loose.splice(this.loose.indexOf(it), 1); }
  private light(it: Item): void { const p = it.b.pts[0]!; const a = this.yard.ambient(p.x, p.z); for (const m of it.mats) m.envMapIntensity = a; it.o.traverse((o) => { o.castShadow = this.shadows; }); }
  update(dt: number): void {
    for (const l of [...this.loose]) if ((l.loose -= dt) <= 0) this.drop(l);
    for (const it of [...this.items, ...this.loose]) if (!it.b.asleep) { follow(it.o, it.b); this.light(it); }
  }
}
