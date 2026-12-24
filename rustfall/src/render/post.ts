/** Chaîne d'image : rendu HDR anticrénelé, ombres de contact, halo, profondeur de champ, étalonnage, puis remise à l'échelle nette.
 *  La toile garde toujours la définition de l'écran : seule la résolution interne varie, et la dernière passe l'agrandit proprement. */
import * as THREE from "three";

const VERT = "varying vec2 uv0; void main(){ uv0 = position.xy * .5 + .5; gl_Position = vec4(position.xy, 0., 1.); }";
const AO = `varying vec2 uv0; uniform sampler2D tD; uniform mat4 inv; uniform vec2 px; uniform vec4 proj;
vec3 at(vec2 u){ float d = texture2D(tD, u).x; vec4 p = inv * vec4(vec3(u, d) * 2. - 1., 1.); return p.xyz / p.w; }
void main(){
  float d = texture2D(tD, uv0).x;
  if (d < .1 || d > .99999) { gl_FragColor = vec4(1.); return; }
  vec3 p = at(uv0);
  // Normale reconstruite du côté où la profondeur est continue : pas de liseré aux silhouettes.
  vec3 r = at(uv0 + vec2(px.x, 0.)) - p, l = p - at(uv0 - vec2(px.x, 0.)), u = at(uv0 + vec2(0., px.y)) - p, b = p - at(uv0 - vec2(0., px.y));
  vec3 n = normalize(cross(abs(r.z) < abs(l.z) ? r : l, abs(u.z) < abs(b.z) ? u : b));
  float ign = fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(.06711056, .00583715))));
  float R = .62, o = 0.; vec2 s = proj.xy * R / max(.35, -p.z) * .5; s = min(s, vec2(.16));
  for (int i = 0; i < TAPS; i++) {
    float k = (float(i) + .5 + ign * .5) / float(TAPS); float a = (float(i) + ign) * 2.39996;
    vec3 v = at(uv0 + vec2(cos(a), sin(a)) * k * s) - p; float q = dot(v, v);
    o += max(0., dot(v, n) - .02 + p.z * .0016) / (q + .012) * max(0., 1. - q / (R * R)) * .42;
  }
  gl_FragColor = vec4(clamp(1. - o / float(TAPS) * 2.1, 0., 1.), -p.z, 0., 1.);
}`;
const DOWN = `varying vec2 uv0; uniform sampler2D t; uniform vec2 px; uniform float first;
vec3 g(float x, float y){ vec3 c = texture2D(t, uv0 + vec2(x, y) * px).rgb; return first > .5 ? min(c, vec3(24.)) / (1. + max(c.r, max(c.g, c.b)) * .25) : c; }
void main(){ vec3 c = g(0., 0.) * 4. + g(-1., -1.) + g(1., -1.) + g(-1., 1.) + g(1., 1.); c /= 8.; gl_FragColor = vec4(first > .5 ? c / max(.2, 1. - max(c.r, max(c.g, c.b)) * .25) : c, 1.); }`;
const UP = `varying vec2 uv0; uniform sampler2D t, t2; uniform vec2 px; uniform float k;
void main(){ vec3 c = vec3(0.); c += texture2D(t, uv0 + vec2(-2., 0.) * px).rgb + texture2D(t, uv0 + vec2(2., 0.) * px).rgb + texture2D(t, uv0 + vec2(0., 2.) * px).rgb + texture2D(t, uv0 + vec2(0., -2.) * px).rgb;
 c += 2. * (texture2D(t, uv0 + px).rgb + texture2D(t, uv0 - px).rgb + texture2D(t, uv0 + vec2(px.x, -px.y)).rgb + texture2D(t, uv0 + vec2(-px.x, px.y)).rgb); gl_FragColor = vec4(mix(texture2D(t2, uv0).rgb, c / 12., k), 1.); }`;
const GRADE = `varying vec2 uv0; uniform sampler2D tC, tD, tA, tB, tS; uniform mat4 inv; uniform vec2 apx; uniform float exposure, ao, bloom, focus, blur, gun; uniform vec3 lift, gain;
vec3 aces(vec3 c){ c *= exposure / .6;
  c = mat3(.59719,.07600,.02840,.35458,.90834,.13383,.04823,.01566,.83777) * c;
  c = (c * (c + .0245786) - .000090537) / (c * (.983729 * c + .4329510) + .238081);
  return clamp(mat3(1.60475,-.10208,-.00327,-.53108,1.10813,-.07276,-.07367,-.00605,1.07602) * c, 0., 1.); }
void main(){
  vec3 c = texture2D(tC, uv0).rgb; float d = texture2D(tD, uv0).x;
  vec4 v = inv * vec4(vec3(uv0, d) * 2. - 1., 1.); float z = -v.z / v.w; bool held = d < .1;
  #ifdef USE_AO
  if (!held && d < .99999) { float s = 0., w = 0.;
    for (int y = -1; y <= 1; y++) for (int x = -1; x <= 1; x++) { vec2 a = texture2D(tA, uv0 + vec2(x, y) * apx * 1.1).xy; float k = exp(-abs(a.y - z) * 6. / max(1., z * .25)) + .0001; s += a.x * k; w += k; }
    float o = s / w; float lum = dot(c, vec3(.3, .6, .1)); c *= mix(1., mix(o, 1., clamp(lum * .35, 0., .55)), ao); }
  #endif
  #ifdef USE_BLOOM
  vec3 soft = texture2D(tB, uv0).rgb;
  float coc = held ? gun : clamp((z - focus) / max(focus, .5), 0., 1.) * blur;
  vec3 near = texture2D(tS, uv0).rgb; c = mix(c, near, smoothstep(0., 1., coc));
  c = mix(c, soft, bloom);
  #endif
  c = aces(c);
  // Étalonnage : ombres froides, hautes lumières chaudes, contraste doux.
  float l = dot(c, vec3(.2126, .7152, .0722)); c = mix(vec3(l), c, .93); c = c * mix(lift, gain, smoothstep(0., .7, l));
  c = mix(c, c * c * (3. - 2. * c), .3);
  gl_FragColor = vec4(pow(clamp(c, 0., 1.), vec3(1. / 2.2)), 1.); }`;
const FINAL = `varying vec2 uv0; uniform sampler2D t; uniform vec2 src, dst; uniform float time, sharp;
vec3 T(vec2 u){ return texture2D(t, u).rgb; } float L(vec3 c){ return dot(c, vec3(.299, .587, .114)); }
/* Agrandissement bicubique (Catmull-Rom en 5 lectures) : bords lisses là où un agrandissement simple fait des carrés. */
vec3 cubic(vec2 u){ vec2 p = u * src, c = floor(p - .5) + .5, f = p - c; vec2 w0 = f * (-.5 + f * (1. - .5 * f)), w1 = 1. + f * f * (-2.5 + 1.5 * f), w2 = f * (.5 + f * (2. - 1.5 * f)), w3 = f * f * (-.5 + .5 * f), w = w1 + w2;
  vec2 a = (c - 1.) / src, b = (c + w2 / w) / src, e = (c + 2.) / src; vec4 s = vec4(T(b), 1.) * w.x * w.y + vec4(T(vec2(b.x, a.y)), 1.) * w.x * w0.y + vec4(T(vec2(a.x, b.y)), 1.) * w0.x * w.y + vec4(T(vec2(e.x, b.y)), 1.) * w3.x * w.y + vec4(T(vec2(b.x, e.y)), 1.) * w.x * w3.y; return s.rgb / s.a; }
void main(){ vec2 px = 1. / src;
  float a = L(T(uv0 + vec2(-.75, -.75) * px)), b = L(T(uv0 + vec2(.75, -.75) * px)), c = L(T(uv0 + vec2(-.75, .75) * px)), d = L(T(uv0 + vec2(.75, .75) * px));
  vec3 m = src.x < dst.x * 1.02 ? cubic(uv0) : (T(uv0 + vec2(.25, .1) * px * src / dst) + T(uv0 - vec2(.25, .1) * px * src / dst) + T(uv0 + vec2(-.1, .25) * px * src / dst) + T(uv0 + vec2(.1, -.25) * px * src / dst)) * .25;
  float lm = L(m), lo = min(lm, min(min(a, b), min(c, d))), hi = max(lm, max(max(a, b), max(c, d))), r = hi - lo;
  if (r > max(.045, hi * .13)) { // Lissage des bords encore crénelés, dans leur direction.
    vec2 g = vec2(-((a + b) - (c + d)), (a + c) - (b + d)); g /= min(abs(g.x), abs(g.y)) + max((a + b + c + d) * .03, .008); g = clamp(g, -6., 6.) * px;
    vec3 A = .5 * (T(uv0 - g * .1667) + T(uv0 + g * .1667)), B = A * .5 + .25 * (T(uv0 - g * .5) + T(uv0 + g * .5)); float lb = L(B); m = mix(m, lb < lo || lb > hi ? A : B, .8); }
  else { float e = L(m) * 4. - a - b - c - d; m += clamp(e * sharp, -.05, .05); } // Netteté, sauf sur les bords.
  vec2 q = uv0 - .5; m *= 1. - dot(q, q) * .42;
  float n = fract(52.9829189 * fract(dot(gl_FragCoord.xy + time, vec2(.06711056, .00583715)))) - .5; m += n * (.012 + .018 * (1. - L(m)));
  gl_FragColor = vec4(m, 1.); }`;

export interface Look { ao: number; bloom: number; samples: number; taps: number }

export class Post {
  /** Mise au point : distance nette et force du flou derrière elle ; `gun` floute l'arme tenue (visée). */
  focus = 5; blur = 0; gun = 0;
  readonly lift = new THREE.Color(0.95, 0.99, 1.07); readonly gain = new THREE.Color(1.045, 1.0, 0.95);
  private hdr!: THREE.WebGLRenderTarget; private ldr!: THREE.WebGLRenderTarget; private aoT: THREE.WebGLRenderTarget | null = null;
  private chain: THREE.WebGLRenderTarget[] = []; private ups: THREE.WebGLRenderTarget[] = [];
  private readonly scene = new THREE.Scene(); private readonly cam = new THREE.Camera(); private readonly tri: THREE.Mesh;
  private readonly mats: Record<"ao" | "down" | "up" | "grade" | "final", THREE.ShaderMaterial>;
  private time = 0; private readonly dst = new THREE.Vector2();

  constructor(private readonly r: THREE.WebGLRenderer, readonly look: Look) {
    const g = new THREE.BufferGeometry(); g.setAttribute("position", new THREE.Float32BufferAttribute([-1, -1, 0, 3, -1, 0, -1, 3, 0], 3));
    this.tri = new THREE.Mesh(g); this.tri.frustumCulled = false; this.scene.add(this.tri);
    const mk = (f: string, u: string[], defines: Record<string, unknown> = {}): THREE.ShaderMaterial => new THREE.ShaderMaterial({ vertexShader: VERT, fragmentShader: f, defines, depthTest: false, depthWrite: false, toneMapped: false, uniforms: Object.fromEntries(u.map((k) => [k, { value: null }])) });
    this.mats = {
      ao: mk(AO, ["tD", "inv", "px", "proj"], { TAPS: look.taps || 8 }), down: mk(DOWN, ["t", "px", "first"]), up: mk(UP, ["t", "t2", "px", "k"]),
      grade: mk(GRADE, ["tC", "tD", "tA", "tB", "tS", "inv", "apx", "exposure", "ao", "bloom", "focus", "blur", "gun", "lift", "gain"], { ...(look.ao ? { USE_AO: 1 } : {}), ...(look.bloom ? { USE_BLOOM: 1 } : {}) }),
      final: mk(FINAL, ["t", "src", "dst", "time", "sharp"]),
    };
    this.size(4, 4);
  }

  size(w: number, h: number): void {
    this.free();
    const o = { type: THREE.HalfFloatType, minFilter: THREE.LinearFilter, magFilter: THREE.LinearFilter, depthBuffer: false, generateMipmaps: false } as const;
    const depth = new THREE.DepthTexture(w, h, THREE.UnsignedIntType);
    this.hdr = new THREE.WebGLRenderTarget(w, h, { ...o, depthBuffer: true, samples: this.look.samples, depthTexture: depth });
    this.ldr = new THREE.WebGLRenderTarget(w, h, { ...o, type: THREE.UnsignedByteType });
    if (this.look.ao) this.aoT = new THREE.WebGLRenderTarget(Math.max(1, w >> 1), Math.max(1, h >> 1), { ...o, minFilter: THREE.NearestFilter, magFilter: THREE.LinearFilter });
    if (this.look.bloom) for (let i = 1; i <= 6; i++) { const a = Math.max(2, w >> i); const b = Math.max(2, h >> i); this.chain.push(new THREE.WebGLRenderTarget(a, b, o)); if (i < 6) this.ups.push(new THREE.WebGLRenderTarget(a, b, o)); }
  }
  private free(): void {
    for (const t of [this.hdr, this.ldr, this.aoT, ...this.chain, ...this.ups]) { t?.depthTexture?.dispose(); t?.dispose(); }
    this.aoT = null; this.chain = []; this.ups = [];
  }
  dispose(): void { this.free(); for (const m of Object.values(this.mats)) m.dispose(); this.tri.geometry.dispose(); }

  private pass(m: THREE.ShaderMaterial, u: Record<string, unknown>, to: THREE.WebGLRenderTarget | null): void {
    for (const [k, v] of Object.entries(u)) m.uniforms[k]!.value = v;
    this.tri.material = m; this.r.setRenderTarget(to); this.r.render(this.scene, this.cam);
  }

  render(scene: THREE.Scene, camera: THREE.PerspectiveCamera, dt: number): void {
    const r = this.r; const { hdr, ldr, mats: m } = this; const w = hdr.width; const h = hdr.height; const M = Math.max;
    const tone = r.toneMapping; r.toneMapping = THREE.NoToneMapping; this.time = (this.time + dt * 60) % 64;
    r.setRenderTarget(hdr); r.render(scene, camera);
    const auto = r.shadowMap.autoUpdate; r.shadowMap.autoUpdate = false;
    const inv = camera.projectionMatrixInverse; const e = camera.projectionMatrix.elements;
    if (this.aoT) this.pass(m.ao, { tD: hdr.depthTexture, inv, px: new THREE.Vector2(1 / w, 1 / h), proj: new THREE.Vector4(e[0], e[5], 0, 0) }, this.aoT);
    if (this.chain.length) {
      let from = hdr;
      for (const [i, t] of this.chain.entries()) { this.pass(m.down, { t: from.texture, px: new THREE.Vector2(1 / from.width, 1 / from.height), first: i === 0 ? 1 : 0 }, t); from = t; }
      for (let i = this.ups.length - 1; i >= 0; i--) { this.pass(m.up, { t: from.texture, t2: this.chain[i]!.texture, px: new THREE.Vector2(1 / from.width, 1 / from.height), k: i === 0 ? 0.75 : 0.62 }, this.ups[i]!); from = this.ups[i]!; }
    }
    this.pass(m.grade, { tC: hdr.texture, tD: hdr.depthTexture, tA: this.aoT?.texture ?? null, tB: this.ups[0]?.texture ?? null, tS: (this.focus < 1 ? this.ups[2] : this.chain[1])?.texture ?? null, inv, apx: new THREE.Vector2(2 / w, 2 / h), exposure: r.toneMappingExposure, ao: this.look.ao, bloom: this.look.bloom, focus: M(0.3, this.focus), blur: this.blur, gun: this.gun, lift: this.lift, gain: this.gain }, ldr);
    r.getDrawingBufferSize(this.dst);
    this.pass(m.final, { t: ldr.texture, src: new THREE.Vector2(w, h), dst: this.dst, time: this.time, sharp: w < this.dst.x ? 0.16 : 0.09 }, null);
    r.toneMapping = tone; r.shadowMap.autoUpdate = auto;
  }
}
