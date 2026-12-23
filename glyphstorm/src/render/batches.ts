/**
 * Lots d'effets instanciés : marques au sol, segments lumineux, orbes, particules et chiffres de dégâts.
 * Tous utilisent un mélange « alpha prémultiplié » : alpha 0 = additif, alpha 1 = opaque.
 */
import * as THREE from "three";
import { GLYPHS, IDEAL, type GlyphId } from "../core/glyphs";
import { shared } from "./shaders";

abstract class Batch {
  readonly mesh: THREE.Mesh;
  protected readonly geo: THREE.InstancedBufferGeometry;
  protected readonly attrs: { array: Float32Array; attr: THREE.InstancedBufferAttribute; size: number }[] = [];
  protected n = 0;

  constructor(readonly capacity: number, base: THREE.BufferGeometry, layout: Record<string, number>, vert: string, frag: string, uniforms: Record<string, THREE.IUniform>, depthTest: boolean, order: number) {
    this.geo = new THREE.InstancedBufferGeometry();
    this.geo.setAttribute("position", base.getAttribute("position"));
    if (base.index) this.geo.setIndex(base.index);
    for (const [name, size] of Object.entries(layout)) {
      const array = new Float32Array(capacity * size);
      const attr = new THREE.InstancedBufferAttribute(array, size);
      attr.setUsage(THREE.DynamicDrawUsage);
      this.geo.setAttribute(name, attr);
      this.attrs.push({ array, attr, size });
    }
    const mat = new THREE.ShaderMaterial({
      vertexShader: vert, fragmentShader: frag, uniforms: { ...shared, ...uniforms }, transparent: true, depthWrite: false, depthTest,
      blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor, side: THREE.DoubleSide,
    });
    this.mesh = new THREE.Mesh(this.geo, mat);
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = order;
  }

  begin(): void {
    this.n = 0;
  }

  end(): void {
    this.geo.instanceCount = this.n;
    this.mesh.visible = this.n > 0;
    if (this.n === 0) return;
    for (const a of this.attrs) {
      a.attr.clearUpdateRanges();
      a.attr.addUpdateRange(0, this.n * a.size);
      a.attr.needsUpdate = true;
    }
  }

  dispose(): void {
    this.geo.dispose();
    (this.mesh.material as THREE.Material).dispose();
  }
}

const quad = (): THREE.BufferGeometry => new THREE.PlaneGeometry(2, 2);
const C = new THREE.Color();
const linear = new Map<number, readonly [number, number, number]>();
/** Couleur sRGB → composantes linéaires, mises en cache. */
export function lin(hex: number): readonly [number, number, number] {
  let v = linear.get(hex);
  if (!v) {
    C.set(hex);
    v = [C.r, C.g, C.b];
    linear.set(hex, v);
  }
  return v;
}

export const Decal = {
  shadow: 0, splat: 1, ring: 2, fire: 3, vortex: 4, telegraph: 5, magic: 6, target: 7, glow: 8, cone: 9,
} as const;
type DecalKind = (typeof Decal)[keyof typeof Decal];

/** Atlas des huit glyphes, partagé par les cercles magiques et les sceaux. */
export function makeGlyphAtlas(): THREE.CanvasTexture {
  const S = 128;
  const c = document.createElement("canvas");
  c.width = S * 8;
  c.height = S;
  const x = c.getContext("2d")!;
  x.lineCap = x.lineJoin = "round";
  GLYPHS.forEach((g, i) => {
    const p = IDEAL[g];
    const path = (): void => {
      x.beginPath();
      p.forEach((q, k) => {
        const px = i * S + S / 2 + q.x * S * 0.33;
        const py = S / 2 + q.y * S * 0.33;
        if (k === 0) x.moveTo(px, py);
        else x.lineTo(px, py);
      });
      x.stroke();
    };
    // R = trait net, G = halo.
    x.globalCompositeOperation = "lighter";
    x.strokeStyle = "rgba(0,255,0,0.12)";
    for (let w = 34; w > 8; w -= 4) {
      x.lineWidth = w;
      path();
    }
    x.strokeStyle = "#ff0000";
    x.lineWidth = 11;
    path();
  });
  const t = new THREE.CanvasTexture(c);
  t.generateMipmaps = true;
  t.minFilter = THREE.LinearMipmapLinearFilter;
  t.colorSpace = THREE.NoColorSpace;
  return t;
}

export class DecalBatch extends Batch {
  constructor(atlas: THREE.Texture, capacity = 900, order = -5) {
    super(capacity, quad(), { iPos: 4, iCol: 4, iMeta: 4 }, /* glsl */ `
      attribute vec4 iPos, iCol, iMeta;
      varying vec2 vUv, vW; varying vec4 vCol, vMeta; varying float vFog;
      uniform vec3 uFocus; uniform vec2 uFogRange;
      void main() {
        vUv = position.xy; vCol = iCol; vMeta = iMeta;
        float c = cos(iMeta.z), s = sin(iMeta.z);
        vec2 q = position.xy * iPos.w;
        // Les ombres s'étirent dans la direction opposée à la lune.
        if (iMeta.x < 0.5) q = q * vec2(1.0, 0.72) + vec2(q.x * 0.0 + iPos.w * 0.28, iPos.w * 0.3);
        else q = vec2(c * q.x + s * q.y, -s * q.x + c * q.y);
        vec3 P = vec3(iPos.x + q.x, iPos.y, iPos.z - q.y);
        vW = P.xz;
        vFog = 1.0 - smoothstep(uFogRange.x, uFogRange.y, distance(P.xz, uFocus.xz));
        gl_Position = projectionMatrix * viewMatrix * vec4(P, 1.0);
      }`, /* glsl */ `
      varying vec2 vUv, vW; varying vec4 vCol, vMeta; varying float vFog;
      uniform float uTime; uniform sampler2D uNoise, uAtlas;
      void main() {
        float k = vMeta.x, t = vMeta.y, seed = vMeta.w;
        float r = length(vUv), a = atan(vUv.y, vUv.x);
        vec3 col = vCol.rgb; vec4 o = vec4(0.0);
        if (k < 0.5) { float s = smoothstep(1.0, 0.25, r) * vCol.a; o = vec4(0.0, 0.0, 0.01 * s, s); }
        else if (k < 1.5) {
          float n = texture2D(uNoise, vec2(a * 0.32 + seed, seed)).r, m = texture2D(uNoise, vUv * 0.16 + seed).r;
          float edge = 0.4 + n * 0.75;
          float s = smoothstep(edge, edge - 0.08, r + (m - 0.5) * 0.3) * vCol.a;
          float rim = smoothstep(0.16, 0.0, abs(r + (m - 0.5) * 0.3 - edge + 0.08));
          o = vec4(col * (0.12 + rim * 0.35) * s, s * 0.82);
        } else if (k < 2.5) {
          float w = mix(0.13, 0.03, t);
          float s = smoothstep(w, 0.0, abs(r - 1.0 + w)) * (1.0 - t);
          s += smoothstep(0.3, 1.0, r) * 0.1 * (1.0 - t) * step(r, 1.0);
          o = vec4(col * s * 1.25 * vCol.a, 0.0);
        } else if (k < 3.5) {
          vec2 q = vW * 0.17;
          float n = texture2D(uNoise, q + vec2(uTime * 0.09, uTime * 0.13)).r + texture2D(uNoise, q * 1.9 - vec2(uTime * 0.15, -uTime * 0.21)).r;
          float edge = smoothstep(1.0, 0.72, r + (n - 1.0) * 0.32);
          float f = smoothstep(0.86, 1.42, n + (1.0 - r) * 0.3) * edge * vCol.a;
          float rim = smoothstep(0.1, 0.0, abs(r - 0.93)) * vCol.a;
          o = vec4(mix(vec3(1.25, 0.17, 0.02), vec3(1.7, 0.82, 0.14), f) * (f * 0.9 + rim * 0.55) + vec3(0.30, 0.045, 0.008) * edge * vCol.a, 0.62 * edge * vCol.a);
        } else if (k < 4.5) {
          float sw = sin(a * 3.0 + r * 11.0 - uTime * 9.0) * 0.5 + 0.5;
          float s = smoothstep(1.0, 0.7, r) * vCol.a;
          float core = smoothstep(0.34, 0.1, r);
          o = vec4(col * (sw * sw * 0.45 * smoothstep(0.05, 0.6, r) + smoothstep(0.07, 0.0, abs(r - 0.35)) * 0.8) * s, s * (0.55 + core * 0.45));
          o.rgb *= 1.0 - core * 0.7;
        } else if (k < 5.5) {
          float ring = smoothstep(0.06, 0.0, abs(r - 0.96));
          float fill = step(r, t) * 0.34 + smoothstep(0.07, 0.0, abs(r - t)) * 0.9;
          float s = step(r, 1.0);
          o = vec4(vec3(1.7, 0.16, 0.14) * (ring * 1.4 + (0.14 + fill) * s), 0.32 * s) * vCol.a;
        } else if (k < 6.5) {
          // Cercle magique : anneaux, crans tournants et glyphe au centre.
          float s = smoothstep(0.03, 0.0, abs(r - 0.95)) + smoothstep(0.018, 0.0, abs(r - 0.82)) * 0.8;
          float an = a + uTime * 0.9;
          s += step(0.82, r) * step(r, 0.95) * smoothstep(0.75, 0.95, sin(an * 24.0)) * 0.6;
          vec2 g = vUv * 0.72 * 0.5 + 0.5;
          if (abs(vUv.x) < 0.68 && abs(vUv.y) < 0.68) {
            vec2 u = vUv / 0.68 * 0.5 + 0.5;
            vec4 q = texture2D(uAtlas, vec2((seed + u.x) / 8.0, u.y));
            s += q.r * 1.2 + q.g * 0.4;
          }
          s += smoothstep(1.0, 0.0, r) * 0.12;
          o = vec4(col * s * 2.1 * vCol.a, 0.0);
        } else if (k < 7.5) {
          float s = smoothstep(0.05, 0.0, abs(r - mix(1.4, 0.45, t))) + smoothstep(0.1, 0.0, abs(r - 0.92)) * 0.35;
          float x4 = smoothstep(0.05, 0.0, min(abs(vUv.x), abs(vUv.y))) * step(0.5, r) * step(r, 0.9);
          o = vec4(col * (s + x4) * 1.7 * vCol.a, 0.0);
        } else if (k < 8.5) { float s = pow(max(0.0, 1.0 - r), 2.0); o = vec4(col * s * vCol.a, 0.0); }
        else {
          float half_ = 0.62;
          float d = abs(atan(vUv.x, vUv.y));
          float s = smoothstep(half_ + 0.04, half_ - 0.1, d) * smoothstep(1.0, 0.94, r);
          float n = texture2D(uNoise, vec2(d * 0.7, r * 0.5 - uTime * 0.7)).g;
          float front = smoothstep(0.25, 0.0, abs(r - t));
          o = vec4(col * s * (front * 1.6 + step(r, t) * (0.2 + 0.7 * (1.0 - smoothstep(0.0, 0.16, n)))) * vCol.a, 0.0);
        }
        gl_FragColor = o * vFog;
      }`, { uAtlas: { value: atlas } }, true, order);
  }

  push(kind: DecalKind, x: number, z: number, r: number, color: number, alpha: number, t = 0, rot = 0, seed = 0, y = 0.03): void {
    if (this.n >= this.capacity) return;
    const i = this.n++ * 4;
    const [p, c, m] = this.attrs as [typeof this.attrs[0], typeof this.attrs[0], typeof this.attrs[0]];
    const l = lin(color);
    p.array[i] = x;
    p.array[i + 1] = y;
    p.array[i + 2] = z;
    p.array[i + 3] = r;
    c.array[i] = l[0];
    c.array[i + 1] = l[1];
    c.array[i + 2] = l[2];
    c.array[i + 3] = alpha;
    m.array[i] = kind;
    m.array[i + 1] = t;
    m.array[i + 2] = rot;
    m.array[i + 3] = seed;
  }
}

/** Segments lumineux orientés vers la caméra : éclairs, lances, traînées, faisceaux. */
export class SegmentBatch extends Batch {
  constructor(capacity = 900) {
    super(capacity, quad(), { iA: 4, iB: 4, iCol: 4 }, /* glsl */ `
      attribute vec4 iA, iB, iCol; varying vec2 vUv; varying vec4 vCol; varying float vL;
      void main() {
        vec3 d = iB.xyz - iA.xyz;
        float k = position.y * 0.5 + 0.5;
        vec3 P = mix(iA.xyz, iB.xyz, k);
        vec3 side = normalize(cross(d, cameraPosition - P));
        float w = mix(iA.w, iB.w, k);
        P += side * position.x * w + normalize(d) * position.y * min(iA.w, iB.w) * 0.6;
        vUv = position.xy; vCol = iCol; vL = length(d);
        gl_Position = projectionMatrix * viewMatrix * vec4(P, 1.0);
      }`, /* glsl */ `
      varying vec2 vUv; varying vec4 vCol; varying float vL;
      void main() {
        float x = abs(vUv.x);
        float cap = smoothstep(1.0, 0.86, abs(vUv.y));
        float core = smoothstep(0.34, 0.08, x), halo = pow(max(0.0, 1.0 - x), 2.4);
        gl_FragColor = vec4((vCol.rgb * halo * 1.5 + mix(vCol.rgb, vec3(1.0), 0.75) * core * 2.6) * cap * vCol.a, 0.0);
      }`, {}, true, 6);
  }

  push(ax: number, ay: number, az: number, bx: number, by: number, bz: number, wa: number, wb: number, color: number, alpha: number): void {
    if (this.n >= this.capacity) return;
    const i = this.n++ * 4;
    const [a, b, c] = this.attrs as [typeof this.attrs[0], typeof this.attrs[0], typeof this.attrs[0]];
    const l = lin(color);
    a.array.set([ax, ay, az, wa], i);
    b.array.set([bx, by, bz, wb], i);
    c.array.set([l[0], l[1], l[2], alpha], i);
  }
}

export const Orb = { glow: 0, bullet: 1, seal: 2, sealNext: 3, bubble: 4, bar: 5, star: 6 } as const;

/** Panneaux face caméra : projectiles, halos, sceaux au-dessus des élites, bouclier. */
export class OrbBatch extends Batch {
  constructor(atlas: THREE.Texture, capacity = 900, depthTest = true, order = 7) {
    super(capacity, quad(), { iPos: 4, iCol: 4, iMeta: 4 }, /* glsl */ `
      attribute vec4 iPos, iCol, iMeta; varying vec2 vUv; varying vec4 vCol, vMeta;
      void main() {
        vUv = position.xy; vCol = iCol; vMeta = iMeta;
        vec4 v = viewMatrix * vec4(iPos.xyz, 1.0);
        vec2 q = position.xy * iPos.w;
        if (iMeta.x > 4.5 && iMeta.x < 5.5) q.y *= 0.11;
        v.xy += q;
        gl_Position = projectionMatrix * v;
      }`, /* glsl */ `
      varying vec2 vUv; varying vec4 vCol, vMeta; uniform float uTime; uniform sampler2D uAtlas, uNoise;
      void main() {
        float k = vMeta.x, r = length(vUv); vec3 col = vCol.rgb; vec4 o = vec4(0.0);
        if (k < 0.5) { float s = pow(max(0.0, 1.0 - r), 2.2); o = vec4(col * s * vCol.a, 0.0); }
        else if (k < 1.5) {
          // Projectile ennemi : liseré sombre, anneau coloré, cœur blanc — lisible sur tout fond.
          float dark = smoothstep(0.78, 0.68, r), ring = smoothstep(0.66, 0.56, r), core = smoothstep(0.4, 0.26, r);
          vec3 c = mix(vec3(0.03, 0.0, 0.06), col * 2.2, ring);
          c = mix(c, vec3(2.4), core);
          o = vec4(c * dark + col * pow(max(0.0, 1.0 - r), 1.6) * 0.8, dark);
        } else if (k < 3.5) {
          vec2 u = vUv * 0.5 + 0.5;
          vec4 q = texture2D(uAtlas, vec2((vMeta.w + u.x) / 8.0, u.y));
          float disc = smoothstep(0.98, 0.93, r), ring = smoothstep(0.07, 0.0, abs(r - 0.9));
          float next = step(2.5, k);
          vec3 c = vec3(0.025, 0.012, 0.07) * disc + col * (ring * (0.7 + next * 1.4) + q.r * (0.9 + next * 1.5) + q.g * 0.3 * next);
          o = vec4(c, disc * 0.88) * vCol.a;
        } else if (k < 4.5) {
          // Bulle de protection.
          float f = pow(smoothstep(0.35, 1.0, r), 2.6) * step(r, 1.0);
          float n = texture2D(uNoise, vUv * 0.35 + vec2(uTime * 0.08, -uTime * 0.05)).g;
          float hex = 1.0 - smoothstep(0.0, 0.1, n);
          float hi = smoothstep(0.3, 0.0, length(vUv - vec2(-0.42, 0.5)));
          o = vec4(col * (f * 1.7 + hex * 0.35 * smoothstep(0.2, 0.9, r) * step(r, 0.99) + hi * 0.5) * vCol.a, 0.05 * step(r, 1.0) * vCol.a);
        } else if (k < 5.5) {
          float fillv = step(vUv.x * 0.5 + 0.5, vMeta.y);
          float in_ = step(abs(vUv.x), 0.97) * step(abs(vUv.y), 0.68);
          o = vec4(mix(vec3(0.02, 0.01, 0.05), col * 1.3, fillv * in_), 0.9) * vCol.a;
        } else {
          float an = atan(vUv.y, vUv.x) + vMeta.y;
          float s = pow(max(0.0, 1.0 - r), 3.0) + pow(max(0.0, abs(cos(an * 2.0))), 40.0) * max(0.0, 1.0 - r);
          o = vec4(col * s * 2.0 * vCol.a, 0.0);
        }
        gl_FragColor = o;
      }`, { uAtlas: { value: atlas } }, depthTest, order);
  }

  push(kind: number, x: number, y: number, z: number, r: number, color: number, alpha: number, t = 0, glyph?: GlyphId): void {
    if (this.n >= this.capacity) return;
    const i = this.n++ * 4;
    const [p, c, m] = this.attrs as [typeof this.attrs[0], typeof this.attrs[0], typeof this.attrs[0]];
    const l = lin(color);
    p.array[i] = x;
    p.array[i + 1] = y;
    p.array[i + 2] = z;
    p.array[i + 3] = r;
    c.array[i] = l[0];
    c.array[i + 1] = l[1];
    c.array[i + 2] = l[2];
    c.array[i + 3] = alpha;
    m.array[i] = kind;
    m.array[i + 1] = t;
    m.array[i + 2] = 0;
    m.array[i + 3] = glyph ? GLYPHS.indexOf(glyph) : 0;
  }
}

export const Shape = { dot: 0, spark: 1, smoke: 2, shard: 3, leaf: 4 } as const;

export interface Burst {
  x: number;
  y: number;
  z: number;
  color: number;
  shape: number;
  /** Vitesse initiale, durée de vie et taille. */
  vx: number;
  vy: number;
  vz: number;
  life: number;
  size: number;
  /** Taille finale relative. */
  grow?: number;
  gravity?: number;
  drag?: number;
  glow?: number;
}

/** Particules sans état : tout le mouvement est calculé par le shader à partir de la naissance. */
export class ParticleBatch {
  readonly mesh: THREE.Mesh;
  private readonly geo: THREE.InstancedBufferGeometry;
  private readonly a: THREE.InstancedBufferAttribute[] = [];
  private head = 0;
  private dirtyFrom = -1;
  private dirtyCount = 0;

  constructor(readonly capacity = 3000) {
    this.geo = new THREE.InstancedBufferGeometry();
    const q = quad();
    this.geo.setAttribute("position", q.getAttribute("position"));
    this.geo.setIndex(q.index);
    for (const name of ["iPos", "iVel", "iCol", "iMeta"]) {
      const at = new THREE.InstancedBufferAttribute(new Float32Array(capacity * 4), 4);
      at.setUsage(THREE.DynamicDrawUsage);
      this.geo.setAttribute(name, at);
      this.a.push(at);
    }
    for (let i = 0; i < capacity; i++) this.a[0]!.array[i * 4 + 3] = -1000;
    this.geo.instanceCount = capacity;
    const mat = new THREE.ShaderMaterial({
      uniforms: shared, transparent: true, depthWrite: false, blending: THREE.CustomBlending,
      blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcAlphaFactor,
      // iPos.w = naissance, iVel.w = durée, iCol.w = lueur, iMeta = taille, croissance, gravité + frottement, forme + graine
      vertexShader: /* glsl */ `
        attribute vec4 iPos, iVel, iCol, iMeta; uniform float uTime;
        varying vec2 vUv; varying vec4 vCol; varying float vT, vShape;
        void main() {
          float age = uTime - iPos.w, t = age / iVel.w;
          vUv = position.xy; vCol = iCol; vT = t;
          vShape = floor(iMeta.w); float seed = fract(iMeta.w);
          if (t < 0.0 || t >= 1.0) { gl_Position = vec4(2.0, 2.0, 2.0, 1.0); return; }
          float g = floor(iMeta.z) * 0.1 - 40.0, drag = fract(iMeta.z) * 10.0;
          float e = drag > 0.01 ? (1.0 - exp(-drag * age)) / drag : age;
          vec3 P = iPos.xyz + iVel.xyz * e; P.y += 0.5 * g * age * age;
          if (P.y < 0.05) P.y = 0.05;
          vec3 v = iVel.xyz * exp(-drag * age); v.y += g * age;
          float size = iMeta.x * mix(1.0, iMeta.y, t);
          vec4 mv = viewMatrix * vec4(P, 1.0);
          vec2 q = position.xy;
          if (vShape > 0.5 && vShape < 1.5) {
            vec2 d = (viewMatrix * vec4(v, 0.0)).xy; float l = length(d); d = l > 0.001 ? d / l : vec2(0.0, 1.0);
            q = d * q.y * (1.0 + min(l * 0.32, 5.0)) + vec2(-d.y, d.x) * q.x * 0.5;
          } else {
            float an = seed * 6.28 + age * (seed - 0.5) * (vShape > 2.5 ? 14.0 : 2.0); float c = cos(an), s = sin(an);
            if (vShape > 2.5) q.x *= 0.55 + 0.45 * sin(age * 9.0 + seed * 9.0);
            q = vec2(c * q.x - s * q.y, s * q.x + c * q.y);
          }
          mv.xy += q * size;
          gl_Position = projectionMatrix * mv;
        }`,
      fragmentShader: /* glsl */ `
        varying vec2 vUv; varying vec4 vCol; varying float vT, vShape;
        void main() {
          float r = length(vUv), f = 1.0 - vT; vec3 c = vCol.rgb; vec4 o;
          if (vShape < 0.5) { float s = pow(max(0.0, 1.0 - r), 1.8) * f; o = vec4(mix(c, vec3(1.0), 0.35 * f) * s * vCol.a, 0.0); }
          else if (vShape < 1.5) { float s = max(0.0, 1.0 - abs(vUv.x)) * max(0.0, 1.0 - abs(vUv.y)) * f; o = vec4(mix(c, vec3(1.0), 0.5 * f) * s * s * 3.0 * vCol.a, 0.0); }
          else if (vShape < 2.5) { float s = smoothstep(1.0, 0.1, r) * f * min(1.0, vT * 8.0); o = vec4(c * s * vCol.a * 0.5, s * 0.5); }
          else if (vShape < 3.5) { float s = step(abs(vUv.x) + abs(vUv.y), 1.0); if (s < 0.5) discard; o = vec4(c * (0.6 + 0.6 * step(0.0, vUv.x)) * vCol.a, 1.0) * smoothstep(0.0, 0.25, f); }
          else { float s = step(abs(vUv.x), 0.8 * (1.0 - vUv.y * vUv.y)); if (s < 0.5) discard; o = vec4(c * vCol.a, 1.0) * smoothstep(0.0, 0.25, f) * smoothstep(0.0, 0.1, vT); }
          gl_FragColor = o;
        }`,
    });
    this.mesh = new THREE.Mesh(this.geo, mat);
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = 8;
  }

  add(b: Burst): void {
    const i = this.head * 4;
    if (this.dirtyFrom < 0) this.dirtyFrom = this.head;
    this.dirtyCount++;
    this.head = (this.head + 1) % this.capacity;
    const [p, v, c, m] = this.a as [THREE.InstancedBufferAttribute, THREE.InstancedBufferAttribute, THREE.InstancedBufferAttribute, THREE.InstancedBufferAttribute];
    const l = lin(b.color);
    p.array[i] = b.x;
    p.array[i + 1] = b.y;
    p.array[i + 2] = b.z;
    p.array[i + 3] = shared.uTime.value;
    v.array[i] = b.vx;
    v.array[i + 1] = b.vy;
    v.array[i + 2] = b.vz;
    v.array[i + 3] = b.life;
    c.array[i] = l[0];
    c.array[i + 1] = l[1];
    c.array[i + 2] = l[2];
    c.array[i + 3] = b.glow ?? 1.6;
    m.array[i] = b.size;
    m.array[i + 1] = b.grow ?? 0.3;
    m.array[i + 2] = Math.floor(((b.gravity ?? 0) + 40) * 10) + Math.min(0.99, (b.drag ?? 0) / 10);
    m.array[i + 3] = b.shape + Math.random() * 0.99;
  }

  flush(): void {
    if (this.dirtyFrom < 0) return;
    for (const at of this.a) {
      at.clearUpdateRanges();
      if (this.dirtyCount >= this.capacity) at.addUpdateRange(0, this.capacity * 4);
      else {
        const end = this.dirtyFrom + this.dirtyCount;
        at.addUpdateRange(this.dirtyFrom * 4, Math.min(this.dirtyCount, this.capacity - this.dirtyFrom) * 4);
        if (end > this.capacity) at.addUpdateRange(0, (end - this.capacity) * 4);
      }
      at.needsUpdate = true;
    }
    this.dirtyFrom = -1;
    this.dirtyCount = 0;
  }

  dispose(): void {
    this.geo.dispose();
    (this.mesh.material as THREE.Material).dispose();
  }
}

/** Chiffres de dégâts : un quad par caractère, depuis un petit atlas. */
export class NumberBatch extends Batch {
  private static readonly CHARS = "0123456789+k.!";
  private readonly live: { x: number; y: number; z: number; text: string; color: number; size: number; t: number; dx: number }[] = [];

  constructor(font: string) {
    const c = document.createElement("canvas");
    c.width = 64 * 14;
    c.height = 80;
    const x = c.getContext("2d")!;
    x.font = `62px ${font}`;
    x.textAlign = "center";
    x.textBaseline = "middle";
    x.lineJoin = "round";
    [...NumberBatch.CHARS].forEach((ch, i) => {
      x.lineWidth = 14;
      x.strokeStyle = "#00f";
      x.strokeText(ch, i * 64 + 32, 42);
      x.fillStyle = "#f0f";
      x.fillText(ch, i * 64 + 32, 42);
    });
    const tex = new THREE.CanvasTexture(c);
    tex.colorSpace = THREE.NoColorSpace;
    super(500, quad(), { iPos: 4, iCol: 4, iMeta: 4 }, /* glsl */ `
      attribute vec4 iPos, iCol, iMeta; varying vec2 vUv; varying vec4 vCol; varying float vCh;
      void main() {
        vUv = position.xy * 0.5 + 0.5; vCol = iCol; vCh = iMeta.x;
        vec4 v = viewMatrix * vec4(iPos.xyz, 1.0);
        v.xy += vec2(position.x * 0.8 + iMeta.y, position.y) * iPos.w;
        gl_Position = projectionMatrix * v;
      }`, /* glsl */ `
      varying vec2 vUv; varying vec4 vCol; varying float vCh; uniform sampler2D uTex;
      void main() {
        vec4 t = texture2D(uTex, vec2((vCh + vUv.x) / 14.0, vUv.y));
        float shape = t.b, fill = t.r;
        gl_FragColor = vec4(mix(vec3(0.02, 0.01, 0.06), vCol.rgb * (1.0 + 0.5 * vUv.y), fill) * shape, shape) * vCol.a;
      }`, { uTex: { value: tex } }, false, 20);
  }

  show(x: number, y: number, z: number, text: string, color: number, size: number): void {
    if (this.live.length > 90) this.live.shift();
    this.live.push({ x, y, z, text, color, size, t: 0, dx: (Math.random() - 0.5) * 1.2 });
  }

  update(dt: number): void {
    this.begin();
    const [p, c, m] = this.attrs as [typeof this.attrs[0], typeof this.attrs[0], typeof this.attrs[0]];
    for (const e of this.live) {
      e.t += dt / 0.75;
      if (e.t >= 1) continue;
      const pop = e.t < 0.12 ? 0.5 + (e.t / 0.12) * 0.85 : 1.35 - Math.min(1, (e.t - 0.12) / 0.15) * 0.35;
      const l = lin(e.color);
      for (let i = 0; i < e.text.length; i++) {
        if (this.n >= this.capacity) return;
        const k = this.n++ * 4;
        p.array[k] = e.x + e.dx * e.t;
        p.array[k + 1] = e.y + 1.5 * (1 - (1 - e.t) ** 2);
        p.array[k + 2] = e.z;
        p.array[k + 3] = e.size * pop;
        c.array.set([l[0] * 1.5, l[1] * 1.5, l[2] * 1.5, Math.min(1, (1 - e.t) * 3)], k);
        m.array[k] = NumberBatch.CHARS.indexOf(e.text[i]!);
        m.array[k + 1] = (i - (e.text.length - 1) / 2) * 1.02;
      }
    }
    let n = 0;
    for (const e of this.live) if (e.t < 1) this.live[n++] = e;
    this.live.length = n;
    this.end();
  }

  clear(): void {
    this.live.length = 0;
  }
}
