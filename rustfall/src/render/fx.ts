import * as THREE from "three";
import type { Level } from "../core/collide";

export const C = { smoke: 0, flash: 4, glow: 7, streak: 8, hole: 9, scorch: 11, fire: 12, ring: 14, chip: 15 } as const;
interface P { x: number; y: number; z: number; vx: number; vy: number; vz: number; g: number; drag: number; t: number; life: number; s0: number; s1: number; rot: number; spin: number; cell: number; r: number; gg: number; b: number; a: number; add: number; len: number; floor: boolean }
const MAX = 900;

/** Particules, traînées, impacts : un seul appel de dessin pour les particules, un autre pour les impacts. */
export class Fx {
  readonly group = new THREE.Group();
  readonly light = new THREE.PointLight(0xffa040, 0, 16, 1.6);
  readonly boomLight = new THREE.PointLight(0xff8030, 0, 26, 1.4);
  density = 1;
  level: Level | null = null;
  private readonly q = { x: 0, y: 0, z: 0, nx: 0, ny: 0, nz: 0 };
  private readonly live: P[] = [];
  private readonly free: P[] = [];
  private readonly mesh: THREE.Mesh;
  private readonly geo = new THREE.InstancedBufferGeometry();
  private readonly pos: THREE.InstancedBufferAttribute;
  private readonly shape: THREE.InstancedBufferAttribute;
  private readonly axis: THREE.InstancedBufferAttribute;
  private readonly col: THREE.InstancedBufferAttribute;
  private n = 0;
  private readonly decals: THREE.InstancedMesh;
  private readonly dcell: THREE.InstancedBufferAttribute;
  private dn = 0;
  private readonly shells: { m: THREE.Vector3; v: THREE.Vector3; r: number; w: number; t: number; big: boolean; rest: boolean }[] = [];
  private readonly shellMesh: THREE.InstancedMesh;

  constructor(atlas: THREE.Texture) {
    atlas.colorSpace = THREE.SRGBColorSpace; atlas.premultiplyAlpha = false; atlas.flipY = false;
    const quad = new THREE.PlaneGeometry(1, 1);
    this.geo.index = quad.index;
    this.geo.setAttribute("position", quad.getAttribute("position"));
    this.geo.setAttribute("uv", quad.getAttribute("uv"));
    const at = (k: number): THREE.InstancedBufferAttribute => { const b = new THREE.InstancedBufferAttribute(new Float32Array(MAX * k), k); b.setUsage(THREE.DynamicDrawUsage); return b; };
    this.pos = at(4); this.shape = at(4); this.axis = at(3); this.col = at(4);
    this.geo.setAttribute("iPos", this.pos); this.geo.setAttribute("iShape", this.shape); this.geo.setAttribute("iAxis", this.axis); this.geo.setAttribute("iCol", this.col);
    this.mesh = new THREE.Mesh(this.geo, new THREE.ShaderMaterial({
      transparent: true, depthWrite: false, blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
      uniforms: { t: { value: atlas } },
      vertexShader: `attribute vec4 iPos, iShape, iCol; attribute vec3 iAxis; varying vec2 vUv; varying vec4 vC; varying float vAdd;
void main(){ vec4 mv = viewMatrix * vec4(iPos.xyz, 1.0); vec2 p = position.xy; vec2 o;
 if (dot(iAxis, iAxis) > .0001) { vec3 a = mat3(viewMatrix) * iAxis; vec3 side = normalize(cross(a, mv.xyz)); mv.xyz += a * p.x + side * p.y * iPos.w; }
 else { float c = cos(iShape.x), s = sin(iShape.x); o = mat2(c, s, -s, c) * p * iPos.w; mv.xy += o; }
 gl_Position = projectionMatrix * mv; gl_Position.z -= .0004 * gl_Position.w * iShape.w;
 float cell = iShape.y; vUv = (vec2(mod(cell, 4.0), floor(cell / 4.0)) + clamp(vec2(uv.x, 1.0 - uv.y), .008, .992)) / 4.0; vC = iCol; vAdd = iShape.z; }`,
      fragmentShader: `uniform sampler2D t; varying vec2 vUv; varying vec4 vC; varying float vAdd;
void main(){ vec4 c = texture2D(t, vUv); float a = c.a * vC.a; if (a < .003) discard; gl_FragColor = vec4(c.rgb * vC.rgb, 1.0);
#include <tonemapping_fragment>
#include <colorspace_fragment>
gl_FragColor = vec4(gl_FragColor.rgb * a, a * (1.0 - vAdd)); }`,
    }));
    this.mesh.frustumCulled = false; this.mesh.renderOrder = 10;
    // Impacts projetés à plat sur les murs.
    const dg = new THREE.PlaneGeometry(1, 1);
    this.dcell = new THREE.InstancedBufferAttribute(new Float32Array(140), 1);
    dg.setAttribute("iCell", this.dcell);
    this.decals = new THREE.InstancedMesh(dg, new THREE.ShaderMaterial({
      transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -4, polygonOffsetUnits: -4, uniforms: { t: { value: atlas } },
      vertexShader: "attribute float iCell; varying vec2 vUv; void main(){ vUv = (vec2(mod(iCell, 4.0), floor(iCell / 4.0)) + clamp(uv, .01, .99)) / 4.0; gl_Position = projectionMatrix * modelViewMatrix * instanceMatrix * vec4(position, 1.0); }",
      fragmentShader: `uniform sampler2D t; varying vec2 vUv; void main(){ gl_FragColor = texture2D(t, vUv); gl_FragColor.rgb *= .3;
#include <tonemapping_fragment>
#include <colorspace_fragment>
}`,
    }), 140);
    this.decals.count = 0; this.decals.frustumCulled = false; this.decals.renderOrder = 2;
    this.shellMesh = new THREE.InstancedMesh(new THREE.CylinderGeometry(0.0042, 0.0056, 0.036, 12), new THREE.MeshStandardMaterial({ color: 0xd8a24a, metalness: 1, roughness: 0.3 }), 60);
    this.shellMesh.count = 0; this.shellMesh.frustumCulled = false;
    this.group.add(this.mesh, this.decals, this.shellMesh, this.light, this.boomLight);
  }
  setEnv(t: THREE.Texture): void { (this.shellMesh.material as THREE.MeshStandardMaterial).envMap = t; }

  add(o: Partial<P> & { x: number; y: number; z: number }): void {
    if (this.live.length >= MAX - 120) return;
    const p = this.free.pop() ?? ({} as P);
    Object.assign(p, { vx: 0, vy: 0, vz: 0, g: 0, drag: 0, t: 0, life: 0.5, s0: 0.2, s1: 0.2, rot: Math.random() * 6.28, spin: 0, cell: C.glow, r: 1, gg: 1, b: 1, a: 1, add: 1, len: 0, floor: false }, o);
    this.live.push(p);
  }

  /** Dessin immédiat, valable une image (projectiles en vol). */
  private put(x: number, y: number, z: number, size: number, rot: number, cell: number, add: number, r: number, g: number, b: number, a: number, ax = 0, ay = 0, az = 0, bias = 0): void {
    if (this.n >= MAX) return;
    const i = this.n++;
    this.pos.setXYZW(i, x, y, z, size); this.shape.setXYZW(i, rot, cell, add, bias); this.axis.setXYZ(i, ax, ay, az); this.col.setXYZW(i, r, g, b, a);
  }
  bolt(x: number, y: number, z: number, vx: number, vy: number, vz: number, rocket: boolean, blue: boolean): void {
    const l = Math.hypot(vx, vy, vz) || 1;
    const k = (rocket ? 0.7 : 1.5) / l;
    const [r, g, b] = blue ? [1.2, 6, 2.6] : [9, 2.0, 0.5];
    this.put(x, y, z, rocket ? 0.3 : 0.15, 0, C.streak, 1, r!, g!, b!, 1, vx * k, vy * k, vz * k);
    this.put(x, y, z, rocket ? 0.9 : 0.42, 0, C.glow, 1, r! * 0.35, g! * 0.35, b! * 0.35, 0.8);
    if (rocket) this.add({ x, y, z, cell: C.smoke + ((Math.random() * 4) | 0), life: 0.7, s0: 0.2, s1: 0.8, r: 0.5, gg: 0.48, b: 0.46, a: 0.35, add: 0 });
  }
  glow(x: number, y: number, z: number, s: number, r: number, g: number, b: number, a: number): void { this.put(x, y, z, s, 0, C.glow, 1, r, g, b, a, 0, 0, 0, 1); }

  tracer(a: THREE.Vector3, x: number, y: number, z: number): void {
    const dx = x - a.x; const dy = y - a.y; const dz = z - a.z;
    const l = Math.hypot(dx, dy, dz);
    if (l < 2.5) return;
    const v = 210;
    const len = Math.min(5, l * 0.5);
    this.add({ x: a.x + (dx / l) * len, y: a.y + (dy / l) * len, z: a.z + (dz / l) * len, vx: (dx / l) * v, vy: (dy / l) * v, vz: (dz / l) * v, life: Math.max(0.012, (l - len * 1.4) / v), s0: 0.028, s1: 0.028, cell: C.streak, r: 5, gg: 3.2, b: 1.4, a: 0.6, len });
  }
  muzzle(p: THREE.Vector3, d: THREE.Vector3, size: number): void {
    this.add({ x: p.x + d.x * size * 0.2, y: p.y + d.y * size * 0.2, z: p.z + d.z * size * 0.2, life: 0.045, s0: size * 1.25, s1: size * 0.95, cell: C.flash + ((Math.random() * 3) | 0), r: 3.4, gg: 2.6, b: 1.8 });
    this.add({ x: p.x, y: p.y, z: p.z, life: 0.06, s0: size * 2.4, s1: size * 1.4, r: 1.5, gg: 0.7, b: 0.25, a: 0.5 });
    if (Math.random() < 0.6 * this.density) this.add({ x: p.x + d.x * 0.08, y: p.y, z: p.z + d.z * 0.08, vx: d.x * 1.4, vy: 0.35, vz: d.z * 1.4, drag: 3, life: 0.55, s0: 0.05, s1: 0.4, cell: (Math.random() * 4) | 0, r: 0.75, gg: 0.72, b: 0.7, a: 0.12, add: 0, spin: 1 });
    this.light.position.copy(p).addScaledVector(d, 0.3); this.light.intensity = 26 * size;
  }
  /** Faux au bord d'un mur : l'impact y flotterait dans le vide. */
  private backed(x: number, y: number, z: number, nx: number, ny: number, nz: number): boolean {
    if (!this.level) return true;
    const flat = Math.abs(ny) > 0.5; const tx = flat ? 1 : -nz; const tz = flat ? 0 : nx; const q = this.q;
    for (const [a, b] of [[0.04, 0], [-0.04, 0], [0, 0.04], [0, -0.04]] as const) {
      q.x = x - nx * 0.02 + tx * a; q.y = y - ny * 0.02 + (flat ? 0 : b); q.z = z - nz * 0.02 + tz * a + (flat ? b : 0);
      if (!this.level.pushPoint(q, 0.004)) return false;
    }
    return true;
  }
  impact(x: number, y: number, z: number, nx: number, ny: number, nz: number): void {
    if ((nx || ny || nz) && this.backed(x, y, z, nx, ny, nz)) {
      const o = this.decals; const i = this.dn++ % 140;
      const q = new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(0, 0, 1), new THREE.Vector3(nx, ny, nz)).multiply(new THREE.Quaternion().setFromAxisAngle(new THREE.Vector3(0, 0, 1), Math.random() * 6));
      const s = 0.075 + Math.random() * 0.035;
      o.setMatrixAt(i, new THREE.Matrix4().compose(new THREE.Vector3(x + nx * 0.006, y + ny * 0.006, z + nz * 0.006), q, new THREE.Vector3(s, s, s)));
      this.dcell.setX(i, C.hole + (Math.random() < 0.5 ? 0 : 1)); this.dcell.needsUpdate = true; o.instanceMatrix.needsUpdate = true; o.count = Math.min(140, this.dn);
    }
    const k = this.density;
    for (let i = 0; i < 5 * k; i++) this.spark(x, y, z, nx * 3, ny * 3 + 1, nz * 3, 2.6, 0.2);
    for (let i = 0; i < 2 * k; i++) this.add({ x: x + nx * 0.05, y: y + ny * 0.05, z: z + nz * 0.05, vx: nx * (0.7 + Math.random()), vy: ny * 0.8 + 0.5, vz: nz * (0.7 + Math.random()), drag: 3, life: 0.5 + Math.random() * 0.4, s0: 0.07, s1: 0.5, cell: (Math.random() * 4) | 0, r: 0.62, gg: 0.52, b: 0.42, a: 0.3, add: 0, spin: 1 });
    for (let i = 0; i < 3 * k; i++) this.add({ x, y, z, vx: nx * 2 + (Math.random() - 0.5) * 2, vy: ny * 2 + Math.random() * 2.2, vz: nz * 2 + (Math.random() - 0.5) * 2, g: 9.8, life: 0.7, s0: 0.03, s1: 0.02, cell: C.chip, r: 0.3, gg: 0.26, b: 0.22, a: 1, add: 0, spin: 9, floor: true });
  }
  spark(x: number, y: number, z: number, vx: number, vy: number, vz: number, sp: number, life: number): void {
    this.add({ x, y, z, vx: vx + (Math.random() - 0.5) * sp * 2, vy: vy + (Math.random() - 0.4) * sp * 2, vz: vz + (Math.random() - 0.5) * sp * 2, g: 9, drag: 1.2, life: life * (0.6 + Math.random()), s0: 0.022, s1: 0.008, cell: C.streak, r: 8, gg: 3.6, b: 1.0, len: -0.035, floor: true });
  }
  hit(x: number, y: number, z: number, nx: number, nz: number, head: boolean): void {
    const k = (head ? 16 : 8) * this.density;
    for (let i = 0; i < k; i++) this.spark(x, y, z, nx * 3, 1, nz * 3, head ? 4.5 : 3, 0.32);
    this.add({ x, y, z, life: 0.07, s0: head ? 0.55 : 0.32, s1: 0.1, r: 4, gg: 2.2, b: 0.9, a: 0.8 });
    if (Math.random() < 0.5) this.add({ x, y, z, vy: 0.6, life: 0.6, s0: 0.08, s1: 0.45, cell: (Math.random() * 4) | 0, r: 0.12, gg: 0.12, b: 0.12, a: 0.32, add: 0 });
  }
  wreck(x: number, y: number, z: number, size: number): void {
    const k = this.density;
    for (let i = 0; i < 22 * k; i++) this.spark(x, y, z, 0, 2.4, 0, 5, 0.6);
    for (let i = 0; i < 9 * k; i++) this.add({ x, y, z, vx: (Math.random() - 0.5) * 6, vy: 1 + Math.random() * 4, vz: (Math.random() - 0.5) * 6, g: 12, life: 1.3, s0: 0.09 * size, s1: 0.07 * size, cell: C.chip, r: 0.13, gg: 0.13, b: 0.14, a: 1, add: 0, spin: 10, floor: true });
    this.add({ x, y, z, life: 0.16, s0: 0.5 * size, s1: 1.5 * size, cell: C.fire, r: 2, gg: 1.6, b: 1.2, a: 0.85 });
    for (let i = 0; i < 3 * k; i++) this.add({ x, y, z, vx: (Math.random() - 0.5) * 1.2, vy: 0.6 + Math.random(), vz: (Math.random() - 0.5) * 1.2, drag: 1.5, life: 1.3, s0: 0.3, s1: 1.2 * size, cell: i, r: 0.13, gg: 0.125, b: 0.12, a: 0.42, add: 0, spin: 0.7 });
  }
  boom(x: number, y: number, z: number, r: number): void {
    const k = this.density;
    const s = r / 5;
    this.boomLight.position.set(x, y + 0.8, z); this.boomLight.intensity = 260 * s;
    this.add({ x, y: y + 0.3, z, life: 0.11, s0: r * 0.9, s1: r * 1.5, r: 5, gg: 3.4, b: 1.8, a: 0.9 });
    this.add({ x, y: y + 0.2, z, life: 0.32, s0: r * 0.2, s1: r * 2, cell: C.ring, r: 1.2, gg: 1, b: 0.8, a: 0.24 });
    for (let i = 0; i < 9 * k; i++) { const a = Math.random() * 6.28; this.add({ x, y: y + 0.3, z, vx: Math.cos(a) * r * 0.8 * Math.random(), vy: 1 + Math.random() * 3, vz: Math.sin(a) * r * 0.8 * Math.random(), drag: 3.5, life: 0.35 + Math.random() * 0.35, s0: r * 0.3, s1: r * 0.62, cell: C.fire + (i & 1), r: 3.4, gg: 2.7, b: 2.1, a: 0.95, spin: 1.1 }); }
    for (let i = 0; i < 10 * k; i++) { const a = Math.random() * 6.28; this.add({ x, y: y + 0.3, z, vx: Math.cos(a) * r * 0.5, vy: 0.8 + Math.random() * 2, vz: Math.sin(a) * r * 0.5, drag: 1.8, life: 1.6 + Math.random() * 1.4, s0: r * 0.25, s1: r * 0.8, cell: i & 3, t: -0.08 - Math.random() * 0.16, r: 0.17, gg: 0.155, b: 0.145, a: 0.55, add: 0, spin: 0.5 }); }
    for (let i = 0; i < 34 * k; i++) this.spark(x, y + 0.2, z, 0, 4, 0, 9 * s + 3, 0.8);
    if (y < 1.4) this.scorch(x, z, r * 0.75);
  }
  private scorch(x: number, z: number, s: number): void {
    const i = this.dn++ % 140;
    this.decals.setMatrixAt(i, new THREE.Matrix4().compose(new THREE.Vector3(x, 0.02 + (x < -14 ? 0.03 : 0), z), new THREE.Quaternion().setFromEuler(new THREE.Euler(-Math.PI / 2, 0, Math.random() * 6)), new THREE.Vector3(s, s, s)));
    this.dcell.setX(i, C.scorch); this.dcell.needsUpdate = true; this.decals.instanceMatrix.needsUpdate = true; this.decals.count = Math.min(140, this.dn);
  }
  arc(pts: readonly (readonly [number, number, number])[]): void {
    for (let i = 0; i + 1 < pts.length; i++) {
      const a = pts[i]!; const b = pts[i + 1]!;
      let px = a[0]; let py = a[1]; let pz = a[2];
      for (let s = 1; s <= 6; s++) {
        const k = s / 6; const j = s < 6 ? 0.35 : 0;
        const x = a[0] + (b[0] - a[0]) * k + (Math.random() - 0.5) * j; const y = a[1] + (b[1] - a[1]) * k + (Math.random() - 0.5) * j; const z = a[2] + (b[2] - a[2]) * k + (Math.random() - 0.5) * j;
        const l = Math.hypot(x - px, y - py, z - pz);
        this.add({ x: (x + px) / 2, y: (y + py) / 2, z: (z + pz) / 2, vx: (x - px) / l * 0.01, vy: (y - py) / l * 0.01, vz: (z - pz) / l * 0.01, life: 0.16, s0: 0.12, s1: 0.03, cell: C.streak, r: 1.4, gg: 3.4, b: 9, len: l * 1.3 });
        px = x; py = y; pz = z;
      }
    }
  }
  shell(p: THREE.Vector3, v: THREE.Vector3, big: boolean): void {
    if (this.shells.length >= 60) this.shells.shift();
    this.shells.push({ m: p.clone(), v: v.clone(), r: Math.random() * 6, w: 16 + Math.random() * 16, t: 0, big, rest: false });
  }
  clear(): void { this.live.length = 0; this.shells.length = 0; this.dn = 0; this.decals.count = 0; this.light.intensity = this.boomLight.intensity = 0; }

  begin(): void { this.n = 0; }
  end(dt: number, onBounce: () => void): void {
    let k = 0;
    for (const p of this.live) {
      p.t += dt;
      if (p.t >= p.life) { this.free.push(p); continue; }
      this.live[k++] = p;
      const d = Math.max(0, 1 - p.drag * dt);
      p.vx *= d; p.vz *= d; p.vy = p.vy * d - p.g * dt;
      p.x += p.vx * dt; p.y += p.vy * dt; p.z += p.vz * dt; p.rot += p.spin * dt;
      if (p.floor && p.y < 0.02) { p.y = 0.02; p.vy *= -0.35; p.vx *= 0.6; p.vz *= 0.6; p.spin *= 0.4; }
      const u = Math.max(0, p.t) / p.life;
      const s = p.s0 + (p.s1 - p.s0) * (1 - (1 - u) ** 2);
      const a = p.a * (p.add ? 1 - u * u : Math.min(1, (1 - u) * 1.6) * Math.max(0, Math.min(1, p.t * 14)));
      let ax = 0; let ay = 0; let az = 0;
      if (p.len) { const l = Math.hypot(p.vx, p.vy, p.vz) || 1; const m = p.len > 0 ? p.len / l : -p.len; ax = p.vx * m; ay = p.vy * m; az = p.vz * m; }
      this.put(p.x, p.y, p.z, s, p.rot, p.cell, p.add, p.r, p.gg, p.b, a, ax, ay, az);
    }
    this.live.length = k;
    this.geo.instanceCount = this.n;
    for (const b of [this.pos, this.shape, this.axis, this.col]) { b.clearUpdateRanges(); b.addUpdateRange(0, this.n * b.itemSize); b.needsUpdate = true; }
    this.light.intensity *= Math.exp(-dt * 34); this.boomLight.intensity *= Math.exp(-dt * 7);
    const M = new THREE.Matrix4(); const Q = new THREE.Quaternion(); const S = new THREE.Vector3(); const E2 = new THREE.Euler();
    for (const [i, s] of this.shells.entries()) {
      s.t += dt;
      if (!s.rest) {
        s.v.y -= 9.8 * dt; s.m.addScaledVector(s.v, dt); s.r += s.w * dt; const q = this.q; q.x = s.m.x; q.y = s.m.y; q.z = s.m.z;
        if (this.level?.pushPoint(q, 0.008)) {
          s.m.set(q.x, q.y, q.z); const n = s.v.x * q.nx + s.v.y * q.ny + s.v.z * q.nz;
          if (n < -1.1) onBounce();
          if (n < 0) { const e = n < -0.6 ? 1.38 : 1; s.v.x = (s.v.x - e * n * q.nx) * 0.66; s.v.y = (s.v.y - e * n * q.ny) * 0.8; s.v.z = (s.v.z - e * n * q.nz) * 0.66; s.w *= 0.6; }
          if (q.ny > 0.5 && s.v.lengthSq() < 0.05) s.rest = true;
        }
      }
      const c = s.big ? 1.5 : 0.85;
      Q.setFromEuler(E2.set(Math.PI / 2, s.r, s.rest ? 0 : s.r * 0.7)); S.set(c, c, c);
      this.shellMesh.setMatrixAt(i, M.compose(s.m, Q, S));
    }
    this.shellMesh.count = this.shells.length; this.shellMesh.instanceMatrix.needsUpdate = true;
  }
}
