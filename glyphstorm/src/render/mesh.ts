/** Constructeur de modèles low-poly : des primitives colorées fusionnées en une seule géométrie animable. */
import * as THREE from "three";

/** Type d'articulation, interprété par le shader des entités. */
export const Bone = {
  body: 0, legA: 1, legB: 2, wingL: 3, wingR: 4, head: 5, spin: 6, sway: 7, jaw: 8, cast: 9, cloth: 10, float: 11,
} as const;
export type BoneKind = (typeof Bone)[keyof typeof Bone];

export interface PartOptions {
  color: number;
  /** Couleur du haut de la pièce : crée un dégradé vertical. */
  top?: number;
  at?: readonly [number, number, number];
  rot?: readonly [number, number, number];
  scale?: number | readonly [number, number, number];
  /** Intensité lumineuse propre (0 = mat). */
  glow?: number;
  bone?: BoneKind;
  pivot?: readonly [number, number, number];
}

const tmpColor = new THREE.Color();
const tmpColor2 = new THREE.Color();

export class MeshBuilder {
  private readonly pos: number[] = [];
  private readonly nor: number[] = [];
  private readonly col: number[] = [];
  private readonly bone: number[] = [];
  private readonly idx: number[] = [];

  add(geo: THREE.BufferGeometry, o: PartOptions): this {
    const g = geo;
    g.computeBoundingBox();
    const box = g.boundingBox!;
    const h = box.max.y - box.min.y || 1;
    const s = o.scale ?? 1;
    const sv = typeof s === "number" ? new THREE.Vector3(s, s, s) : new THREE.Vector3(...s);
    const m = new THREE.Matrix4().compose(
      new THREE.Vector3(...(o.at ?? [0, 0, 0])),
      new THREE.Quaternion().setFromEuler(new THREE.Euler(...(o.rot ?? [0, 0, 0]))),
      sv,
    );
    const nm = new THREE.Matrix3().getNormalMatrix(m);
    const p = g.getAttribute("position");
    const n = g.getAttribute("normal");
    const base = this.pos.length / 3;
    const v = new THREE.Vector3();
    const pivot = o.pivot ?? o.at ?? [0, 0, 0];
    tmpColor.set(o.color);
    tmpColor2.set(o.top ?? o.color);
    for (let i = 0; i < p.count; i++) {
      const t = (p.getY(i) - box.min.y) / h;
      v.fromBufferAttribute(p, i).applyMatrix4(m);
      this.pos.push(v.x, v.y, v.z);
      v.fromBufferAttribute(n, i).applyMatrix3(nm).normalize();
      this.nor.push(v.x, v.y, v.z);
      this.col.push(
        tmpColor.r + (tmpColor2.r - tmpColor.r) * t,
        tmpColor.g + (tmpColor2.g - tmpColor.g) * t,
        tmpColor.b + (tmpColor2.b - tmpColor.b) * t,
        o.glow ?? 0,
      );
      this.bone.push(pivot[0], pivot[1], pivot[2], o.bone ?? Bone.body);
    }
    if (g.index) for (let i = 0; i < g.index.count; i++) this.idx.push(base + g.index.getX(i));
    else for (let i = 0; i < p.count; i++) this.idx.push(base + i);
    g.dispose();
    return this;
  }

  ball(r: number, o: PartOptions, detail = 12): this {
    return this.add(new THREE.SphereGeometry(r, detail, Math.max(6, Math.round(detail * 0.7))), o);
  }
  box(w: number, h: number, d: number, o: PartOptions): this {
    return this.add(roundedBox(w, h, d), o);
  }
  cone(r: number, h: number, o: PartOptions, seg = 10): this {
    return this.add(new THREE.ConeGeometry(r, h, seg, 2), o);
  }
  tube(rTop: number, rBottom: number, h: number, o: PartOptions, seg = 10): this {
    return this.add(new THREE.CylinderGeometry(rTop, rBottom, h, seg, 1), o);
  }
  capsule(r: number, h: number, o: PartOptions): this {
    return this.add(new THREE.CapsuleGeometry(r, h, 4, 8), o);
  }
  torus(r: number, t: number, o: PartOptions, arc = Math.PI * 2): this {
    return this.add(new THREE.TorusGeometry(r, t, 6, 18, arc), o);
  }
  gem(r: number, o: PartOptions): this {
    return this.add(new THREE.OctahedronGeometry(r, 0), o);
  }
  rock(r: number, o: PartOptions, seed = 1): this {
    const g = new THREE.IcosahedronGeometry(r, 1);
    const p = g.getAttribute("position");
    // Bosselage cohérent : deux sommets superposés bougent ensemble.
    for (let i = 0; i < p.count; i++) {
      const x = p.getX(i);
      const y = p.getY(i);
      const z = p.getZ(i);
      const k = 1 + 0.16 * Math.sin(x * 5.1 + seed * 3.7) * Math.cos(z * 4.3 + seed) + 0.1 * Math.sin(y * 7 + seed * 1.9);
      p.setXYZ(i, x * k, y * k, z * k);
    }
    g.computeVertexNormals();
    return this.add(g, o);
  }
  /** Solide de révolution, à partir d'un profil [rayon, hauteur]. */
  lathe(profile: readonly (readonly [number, number])[], o: PartOptions, seg = 14): this {
    return this.add(new THREE.LatheGeometry(profile.map(([r, y]) => new THREE.Vector2(r, y)), seg), o);
  }
  /** Tube suivant une courbe, avec un rayon qui varie. */
  bend(points: readonly (readonly [number, number, number])[], r0: number, r1: number, o: PartOptions, seg = 10): this {
    const curve = new THREE.CatmullRomCurve3(points.map((q) => new THREE.Vector3(...q)));
    const g = new THREE.TubeGeometry(curve, seg, 1, 7, false);
    const p = g.getAttribute("position");
    const c = new THREE.Vector3();
    for (let i = 0; i <= seg; i++) {
      curve.getPointAt(i / seg, c);
      const r = r0 + (r1 - r0) * (i / seg);
      for (let j = 0; j <= 7; j++) {
        const k = i * 8 + j;
        p.setXYZ(k, c.x + (p.getX(k) - c.x) * r, c.y + (p.getY(k) - c.y) * r, c.z + (p.getZ(k) - c.z) * r);
      }
    }
    return this.add(g, o);
  }
  /** Paire symétrique (gauche / droite). */
  pair(make: (side: 1 | -1) => void): this {
    make(1);
    make(-1);
    return this;
  }
  /** Œil : globe clair, pupille sombre, reflet. */
  eye(x: number, y: number, z: number, r: number, white = 0xffffff, pupil = 0x140a26, glow = 0.35, bone: BoneKind = Bone.body, pivot?: [number, number, number]): this {
    const pv = pivot ?? [0, 0, 0];
    this.ball(r, { color: white, at: [x, y, z], glow, scale: [1, 1.15, 0.7], bone, pivot: pv }, 10);
    this.ball(r * 0.55, { color: pupil, at: [x, y, z + r * 0.42], scale: [1, 1.2, 0.7], bone, pivot: pv }, 8);
    return this.ball(r * 0.18, { color: 0xffffff, at: [x + r * 0.22, y + r * 0.34, z + r * 0.8], glow: 1, bone, pivot: pv }, 5);
  }

  build(): THREE.InstancedBufferGeometry {
    const g = new THREE.InstancedBufferGeometry();
    g.setAttribute("position", new THREE.Float32BufferAttribute(this.pos, 3));
    g.setAttribute("normal", new THREE.Float32BufferAttribute(this.nor, 3));
    g.setAttribute("aColor", new THREE.Float32BufferAttribute(this.col, 4));
    g.setAttribute("aBone", new THREE.Float32BufferAttribute(this.bone, 4));
    g.setIndex(this.idx);
    return g;
  }
}

function roundedBox(w: number, h: number, d: number): THREE.BufferGeometry {
  // Boîte dont les arêtes sont adoucies en rapprochant les normales du centre.
  const g = new THREE.BoxGeometry(w, h, d, 3, 3, 3);
  const p = g.getAttribute("position");
  const n = g.getAttribute("normal");
  const r = Math.min(w, h, d) * 0.22;
  const v = new THREE.Vector3();
  const c = new THREE.Vector3();
  for (let i = 0; i < p.count; i++) {
    v.fromBufferAttribute(p, i);
    c.set(
      THREE.MathUtils.clamp(v.x, -w / 2 + r, w / 2 - r),
      THREE.MathUtils.clamp(v.y, -h / 2 + r, h / 2 - r),
      THREE.MathUtils.clamp(v.z, -d / 2 + r, d / 2 - r),
    );
    v.sub(c);
    if (v.lengthSq() > 1e-9) {
      v.normalize();
      n.setXYZ(i, v.x, v.y, v.z);
      c.addScaledVector(v, r);
      p.setXYZ(i, c.x, c.y, c.z);
    }
  }
  return g;
}
