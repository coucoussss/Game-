/** Trait lumineux du joueur, puis métamorphose en glyphe parfait. Dessiné par-dessus l'image, en pixels écran. */
import * as THREE from "three";
import { SPELLS } from "../data/spells";
import { fitIdeal } from "../core/recognizer";
import { resample, type GlyphId, type Pt } from "../core/glyphs";
import { lin } from "./batches";

const MAX = 220;

class Ribbon {
  readonly mesh: THREE.Mesh;
  private readonly pos = new Float32Array(MAX * 2 * 3);
  private readonly uv = new Float32Array(MAX * 2 * 2);
  private readonly geo = new THREE.BufferGeometry();
  readonly mat: THREE.ShaderMaterial;

  constructor() {
    this.geo.setAttribute("position", new THREE.BufferAttribute(this.pos, 3).setUsage(THREE.DynamicDrawUsage));
    this.geo.setAttribute("uv", new THREE.BufferAttribute(this.uv, 2).setUsage(THREE.DynamicDrawUsage));
    const idx: number[] = [];
    for (let i = 0; i < MAX - 1; i++) idx.push(i * 2, i * 2 + 1, i * 2 + 2, i * 2 + 2, i * 2 + 1, i * 2 + 3);
    this.geo.setIndex(idx);
    this.mat = new THREE.ShaderMaterial({
      uniforms: { uCol: { value: new THREE.Vector3(1, 1, 1) }, uA: { value: 1 }, uWhite: { value: 0 }, uT: { value: 0 } },
      transparent: true, depthTest: false, depthWrite: false, side: THREE.DoubleSide,
      blending: THREE.CustomBlending, blendSrc: THREE.OneFactor, blendDst: THREE.OneMinusSrcColorFactor,
      vertexShader: `varying vec2 vUv; void main() { vUv = uv; gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0); }`,
      fragmentShader: `varying vec2 vUv; uniform vec3 uCol; uniform float uA, uWhite, uT;
        void main() {
          float x = abs(vUv.x);
          float core = smoothstep(0.24, 0.12, x), halo = pow(max(0.0, 1.0 - x), 2.6);
          float shimmer = 0.85 + 0.15 * sin(vUv.y * 0.12 - uT * 16.0);
          vec3 c = uCol * halo * shimmer * (0.95 + uWhite) + mix(uCol, vec3(1.0), 0.86) * core;
          gl_FragColor = vec4(min(c, vec3(1.0)) * uA, 1.0);
        }`,
    });
    this.mesh = new THREE.Mesh(this.geo, this.mat);
    this.mesh.frustumCulled = false;
    this.mesh.visible = false;
  }

  set(points: readonly Pt[], width: number, taper: boolean): void {
    const n = Math.min(points.length, MAX);
    if (n < 2) {
      this.mesh.visible = false;
      return;
    }
    this.mesh.visible = true;
    let run = 0;
    for (let i = 0; i < n; i++) {
      const p = points[i]!;
      const a = points[Math.max(0, i - 1)]!;
      const b = points[Math.min(n - 1, i + 1)]!;
      if (i > 0) run += Math.hypot(p.x - a.x, p.y - a.y);
      let nx = -(b.y - a.y);
      let ny = b.x - a.x;
      const l = Math.hypot(nx, ny) || 1;
      nx /= l;
      ny /= l;
      const w = width * (taper ? 0.45 + 0.55 * Math.min(1, (i + 1) / Math.min(18, n)) : 1);
      const k = i * 2;
      this.pos.set([p.x + nx * w, p.y + ny * w, 0, p.x - nx * w, p.y - ny * w, 0], k * 3);
      this.uv.set([1, run, -1, run], k * 2);
    }
    this.geo.setDrawRange(0, (n - 1) * 6);
    this.geo.getAttribute("position").needsUpdate = true;
    this.geo.getAttribute("uv").needsUpdate = true;
  }
}

interface Morph {
  ribbon: Ribbon;
  from: Pt[];
  to: Pt[];
  t: number;
  color: number;
  ok: boolean;
  perfect: boolean;
}

/** Adoucit une ligne brisée (Chaikin) pour que le trait paraisse encré à la main. */
function soften(points: readonly Pt[]): Pt[] {
  if (points.length < 3) return [...points];
  const out: Pt[] = [points[0]!];
  for (let i = 0; i < points.length - 1; i++) {
    const a = points[i]!;
    const b = points[i + 1]!;
    out.push({ x: a.x * 0.75 + b.x * 0.25, y: a.y * 0.75 + b.y * 0.25 }, { x: a.x * 0.25 + b.x * 0.75, y: a.y * 0.25 + b.y * 0.75 });
  }
  out.push(points[points.length - 1]!);
  return out;
}

export class StrokeView {
  readonly scene = new THREE.Scene();
  readonly camera = new THREE.OrthographicCamera(0, 1, 0, 1, -10, 10);
  private readonly live = new Ribbon();
  private readonly pool: Ribbon[] = [];
  private morphs: Morph[] = [];
  private time = 0;
  /** Épaisseur du trait, proportionnelle à l'écran. */
  private width = 16;

  constructor() {
    this.scene.add(this.live.mesh);
    for (let i = 0; i < 4; i++) {
      const r = new Ribbon();
      this.pool.push(r);
      this.scene.add(r.mesh);
    }
  }

  resize(w: number, h: number): void {
    this.camera.right = w;
    this.camera.bottom = h;
    this.camera.updateProjectionMatrix();
    this.width = Math.max(12, Math.min(26, Math.min(w, h) * 0.026));
  }

  /** Trait en cours ; `hint` colore le trait dès que le glyphe est reconnu en cours de route. */
  setLive(points: readonly Pt[] | null, hint: GlyphId | null): void {
    if (!points || points.length < 2) {
      this.live.mesh.visible = false;
      return;
    }
    let p: readonly Pt[] = points;
    if (p.length > 90) p = resample(p, 90);
    this.live.set(soften(p), this.width, true);
    const c = lin(hint ? SPELLS[hint].color : 0xdfe6ff);
    const u = this.live.mat.uniforms.uCol!.value as THREE.Vector3;
    u.lerp(new THREE.Vector3(c[0], c[1], c[2]), 0.25);
  }

  /** Lâche le trait : il devient le glyphe reconnu, ou se dissipe s'il ne l'est pas. */
  release(points: readonly Pt[], glyph: GlyphId | null, perfect: boolean, ok: boolean): void {
    const ribbon = this.pool.shift();
    if (!ribbon) return;
    this.pool.push(ribbon);
    this.morphs = this.morphs.filter((m) => m.ribbon !== ribbon);
    const fit = glyph ? fitIdeal(points, glyph) : null;
    const from = fit?.from ?? resample(points, 64);
    this.morphs.push({ ribbon, from, to: fit?.to ?? from, t: 0, color: glyph && ok ? SPELLS[glyph].color : 0x8a8aa8, ok, perfect });
  }

  update(dt: number): void {
    this.time += dt;
    this.live.mat.uniforms.uT!.value = this.time;
    for (const m of this.morphs) {
      m.t += dt;
      const k = Math.min(1, m.t / 0.13);
      const e = 1 - (1 - k) ** 3;
      const out = Math.max(0, (m.t - 0.13) / (m.perfect ? 0.5 : 0.34));
      let cx = 0;
      let cy = 0;
      for (const p of m.to) {
        cx += p.x / m.to.length;
        cy += p.y / m.to.length;
      }
      const grow = m.ok ? 1 + out * (m.perfect ? 0.4 : 0.18) : 1;
      const shake = m.ok ? 0 : Math.sin(m.t * 60) * 5 * Math.max(0, 1 - m.t * 4);
      const drop = m.ok ? 0 : out * out * 26;
      const pts = m.from.map((p, i) => ({
        x: cx + (p.x + (m.to[i]!.x - p.x) * e - cx) * grow + shake,
        y: cy + (p.y + (m.to[i]!.y - p.y) * e - cy) * grow + drop,
      }));
      m.ribbon.set(pts, this.width * (m.ok ? 1 + 0.5 * k - out * 0.4 : 0.8), false);
      const c = lin(m.color);
      m.ribbon.mat.uniforms.uCol!.value.set(c[0], c[1], c[2]);
      m.ribbon.mat.uniforms.uA!.value = Math.max(0, 1 - out) ** 1.3;
      m.ribbon.mat.uniforms.uWhite!.value = m.ok ? (1 - out) * (m.perfect ? 1.6 : 0.8) : 0;
      m.ribbon.mat.uniforms.uT!.value = this.time;
      if (out >= 1) m.ribbon.mesh.visible = false;
    }
    this.morphs = this.morphs.filter((m) => m.ribbon.mesh.visible);
  }

  clear(): void {
    this.live.mesh.visible = false;
    for (const m of this.morphs) m.ribbon.mesh.visible = false;
    this.morphs = [];
  }
}
