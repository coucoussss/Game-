/** Lots d'entités instanciées : un appel de dessin par modèle, animation dans le shader. */
import * as THREE from "three";
import { LIGHTING, shared } from "./shaders";

export interface AnimSpec {
  /** Cadence de marche (cycles par seconde × 2π). */
  readonly speed: number;
  /** Amplitude des pattes, en radians. */
  readonly stride: number;
  /** Hauteur des bonds. */
  readonly hop: number;
  /** Écrasement du corps au rythme de la marche. */
  readonly squash: number;
  /** Battement d'ailes. */
  readonly flap?: number;
  readonly flapSpeed?: number;
  /** Brillance spéculaire (corps gélatineux). */
  readonly gloss?: number;
  readonly rim?: number;
}

const VERT = /* glsl */ `
attribute vec4 aColor, aBone, iPos, iA, iB;
uniform vec4 uAnim; // cadence, foulée, bond, écrasement
uniform vec2 uFlap;
uniform float uWind;
varying vec3 vN, vP, vCol, vV;
varying vec4 vFx;
varying float vGlow, vFade;
uniform vec3 uFocus;
uniform float uTime;

mat2 rot(float a) { float c = cos(a), s = sin(a); return mat2(c, s, -s, c); }

void main() {
  float ph = iA.y + uTime * uWind;
  float scale = iA.x, phase = ph * uAnim.x;
  vec3 p = position, n = normal;
  float k = aBone.w;
  vec3 pv = aBone.xyz;
  float w = sin(phase);
  if (k > 0.5) {
    p -= pv;
    if (k < 1.5) { mat2 r = rot(w * uAnim.y); p.yz = r * p.yz; n.yz = r * n.yz; }
    else if (k < 2.5) { mat2 r = rot(-w * uAnim.y); p.yz = r * p.yz; n.yz = r * n.yz; }
    else if (k < 3.5) { mat2 r = rot(sin(ph * uFlap.y) * uFlap.x); p.xy = r * p.xy; n.xy = r * n.xy; }
    else if (k < 4.5) { mat2 r = rot(-sin(ph * uFlap.y) * uFlap.x); p.xy = r * p.xy; n.xy = r * n.xy; }
    else if (k < 5.5) { mat2 r = rot(w * 0.09); p.xy = r * p.xy; n.xy = r * n.xy; p.y += abs(cos(phase)) * 0.05; }
    else if (k < 6.5) { mat2 r = rot(ph * 1.7); p.xz = r * p.xz; n.xz = r * n.xz; }
    else if (k < 7.5) { mat2 r = rot(sin(ph * 2.3 + pv.x * 3.0 + pv.z * 2.0) * 0.28); p.xy = r * p.xy; n.xy = r * n.xy; }
    else if (k < 8.5) { mat2 r = rot(0.12 + iB.x * 0.75 + sin(ph * 3.0) * 0.08); p.yz = r * p.yz; n.yz = r * n.yz; }
    else if (k < 9.5) { mat2 r = rot(-iB.x * 1.25 + w * uAnim.y * 0.35 * (1.0 - iB.x)); p.yz = r * p.yz; n.yz = r * n.yz; }
    else if (k < 10.5) { float h = clamp(-p.y, 0.0, 1.5); p.z -= h * (0.1 + iB.y * 0.42) + sin(ph * 5.0 + p.x * 3.0) * 0.05 * h; p.x += sin(phase + p.y * 2.0) * 0.06 * h; }
    else { p.y += sin(ph * 2.0 + pv.x * 5.0 + pv.z * 3.0) * 0.14; }
    p += pv;
  }
  // Bond et écrasement du corps entier.
  float hop = abs(sin(phase * 0.5));
  float sq = 1.0 + (hop - 0.5) * uAnim.w;
  sq *= 1.0 + iB.w;
  p.y *= sq;
  p.xz *= 1.0 / sqrt(max(sq, 0.2));
  p.y += hop * uAnim.z;
  p.z += p.y * iB.y * 0.12; // inclinaison dans la course
  float c = cos(iPos.w), s = sin(iPos.w);
  p = vec3(c * p.x + s * p.z, p.y, -s * p.x + c * p.z) * scale;
  n = normalize(vec3(c * n.x + s * n.z, n.y / max(sq, 0.2), -s * n.x + c * n.z));
  vec3 P = p + iPos.xyz;
  vP = P; vN = n; vCol = aColor.rgb; vGlow = aColor.a;
  vFx = vec4(iA.z, iA.w, iB.z, 0.0);
  vV = cameraPosition - P;
  // Un décor placé entre la caméra et le joueur devient translucide.
  vec2 off = iPos.xz - uFocus.xz;
  vFade = 1.0 - smoothstep(0.2, 0.6, off.y) * (1.0 - smoothstep(3.2, 4.4, off.y)) * (1.0 - smoothstep(1.2, 2.2, abs(off.x)));
  gl_Position = projectionMatrix * viewMatrix * vec4(P, 1.0);
}`;

const FRAG = /* glsl */ `
varying vec3 vN, vP, vCol, vV;
varying vec4 vFx;
varying float vGlow, vFade;
uniform vec3 uRim, uTint;
uniform float uGloss, uRimAmt, uTime;
${LIGHTING}
void main() {
  #ifdef FADES
  // Tramage 4×4 : évite le tri des objets transparents.
  vec2 q = mod(floor(gl_FragCoord.xy), 4.0);
  float th = (mod(q.x + q.y * 2.0, 4.0) * 4.0 + mod(q.x * 2.0 + q.y, 4.0)) / 16.0;
  if (th > mix(0.3, 1.0, vFade)) discard;
  #endif
  vec3 N = normalize(vN), V = normalize(vV);
  vec3 base = vCol * uTint;
  float frost = clamp(vFx.y, 0.0, 1.0);
  base = mix(base, vec3(0.42, 0.72, 1.0) * (0.55 + 0.6 * dot(base, vec3(0.4))), frost * 0.78);
  vec3 c = lit(base, N, vP);
  float fr = pow(1.0 - clamp(dot(N, V), 0.0, 1.0), 2.6);
  c += uRim * fr * uRimAmt * (0.55 + 0.45 * N.y);
  vec3 H = normalize(uMoonDir + V);
  c += vec3(0.8, 0.88, 1.0) * pow(max(dot(N, H), 0.0), 48.0) * (uGloss + frost * 0.6);
  c += base * vGlow * (2.1 - frost);
  c += vec3(1.0, 0.36, 0.08) * vFx.z * (0.25 + 0.75 * fr) * (0.8 + 0.2 * sin(uTime * 19.0 + vP.y * 7.0));
  c = mix(c, vec3(1.7), clamp(vFx.x, 0.0, 1.0) * 0.72);
  gl_FragColor = vec4(fogged(c, vP), 1.0);
}`;

export class EntityBatch {
  readonly mesh: THREE.Mesh;
  private readonly geo: THREE.InstancedBufferGeometry;
  private readonly pos: THREE.InstancedBufferAttribute;
  private readonly a: THREE.InstancedBufferAttribute;
  private readonly b: THREE.InstancedBufferAttribute;
  readonly material: THREE.ShaderMaterial;
  private n = 0;

  constructor(geo: THREE.InstancedBufferGeometry, readonly capacity: number, anim: AnimSpec, rim: number, fades = false) {
    this.geo = geo;
    const make = (name: string): THREE.InstancedBufferAttribute => {
      const at = new THREE.InstancedBufferAttribute(new Float32Array(capacity * 4), 4);
      at.setUsage(THREE.DynamicDrawUsage);
      geo.setAttribute(name, at);
      return at;
    };
    this.pos = make("iPos");
    this.a = make("iA");
    this.b = make("iB");
    this.material = new THREE.ShaderMaterial({
      vertexShader: VERT,
      fragmentShader: FRAG,
      defines: fades ? { FADES: 1 } : {},
      uniforms: {
        ...shared,
        uAnim: { value: new THREE.Vector4(anim.speed, anim.stride, anim.hop, anim.squash) },
        uFlap: { value: new THREE.Vector2(anim.flap ?? 0, anim.flapSpeed ?? 0) },
        uRim: { value: new THREE.Color(rim) },
        uTint: { value: new THREE.Color(1, 1, 1) },
        uGloss: { value: anim.gloss ?? 0 },
        uWind: { value: fades || anim.speed === 0 ? 1 : 0 },
        uRimAmt: { value: anim.rim ?? 1 },
      },
    });
    this.mesh = new THREE.Mesh(geo, this.material);
    this.mesh.frustumCulled = false;
    geo.instanceCount = 0;
  }

  begin(): void {
    this.n = 0;
  }

  /**
   * @param act   action (bras levé, mâchoire), 0..1
   * @param lean  inclinaison de course
   * @param burn  embrasement
   * @param puff  gonflement (>0) ou écrasement (<0)
   */
  push(x: number, y: number, z: number, yaw: number, scale: number, phase = 0, flash = 0, frost = 0, act = 0, lean = 0, burn = 0, puff = 0): void {
    if (this.n >= this.capacity) return;
    const i = this.n++ * 4;
    const p = this.pos.array;
    const a = this.a.array;
    const b = this.b.array;
    p[i] = x;
    p[i + 1] = y;
    p[i + 2] = z;
    p[i + 3] = yaw;
    a[i] = scale;
    a[i + 1] = phase;
    a[i + 2] = flash;
    a[i + 3] = frost;
    b[i] = act;
    b[i + 1] = lean;
    b[i + 2] = burn;
    b[i + 3] = puff;
  }

  end(): void {
    this.geo.instanceCount = this.n;
    this.mesh.visible = this.n > 0;
    if (this.n === 0) return;
    for (const at of [this.pos, this.a, this.b]) {
      at.clearUpdateRanges();
      at.addUpdateRange(0, this.n * 4);
      at.needsUpdate = true;
    }
  }

  dispose(): void {
    this.geo.dispose();
    this.material.dispose();
  }
}
