import * as THREE from "three";
import type { Assets, MapAssets } from "./assets";
import { MAPS } from "../data/maps";
import type { MoodId } from "../data/missions";
import type { Door } from "../core/collide";

export type Mood = MoodId;
/** Ambiances : la même lumière précalculée, teintée ; le soleil, le ciel et la brume suivent. */
export const MOODS: Record<Mood, { bake: [number, number, number]; sky: [number, number, number]; sun: [number, number, number, number]; fog: number; density: number; env: number; exposure: number; rain: number; wet: number }> = {
  dusk: { bake: [1, 1, 1], sky: [1.1, 1, 0.9], sun: [1, 0.74, 0.48, 7], fog: 0x8d8276, density: 0.0055, env: 1, exposure: 0.92, rain: 0, wet: 1 },
  storm: { bake: [0.74, 0.86, 0.98], sky: [0.42, 0.5, 0.56], sun: [0.8, 0.86, 1, 0.7], fog: 0x5d686f, density: 0.019, env: 0.62, exposure: 1.02, rain: 1, wet: 1 },
  night: { bake: [0.4, 0.5, 0.7], sky: [0.06, 0.1, 0.19], sun: [0.5, 0.68, 1, 1.5], fog: 0x0f1722, density: 0.012, env: 0.32, exposure: 1.32, rain: 0, wet: 0.8 },
  dawn: { bake: [0.94, 0.96, 1.08], sky: [1.0, 0.92, 0.98], sun: [1, 0.8, 0.66, 5.4], fog: 0xa39ba0, density: 0.0105, env: 0.95, exposure: 0.96, rain: 0, wet: 0.7 },
  noon: { bake: [1.12, 1.08, 1.0], sky: [1.05, 1.12, 1.2], sun: [1, 0.93, 0.82, 8.6], fog: 0xb5aa98, density: 0.0045, env: 1.05, exposure: 0.84, rain: 0, wet: 0 },
  ember: { bake: [0.92, 0.68, 0.52], sky: [0.95, 0.52, 0.34], sun: [1, 0.46, 0.2, 5], fog: 0x6b4436, density: 0.013, env: 0.72, exposure: 1.02, rain: 0, wet: 0.35 },
  under: { bake: [2.3, 2.35, 2.4], sky: [0, 0, 0], sun: [0.85, 0.94, 1, 2.6], fog: 0x14181a, density: 0.012, env: 1, exposure: 1.08, rain: 0, wet: 0 },
  alert: { bake: [2.5, 1.5, 1.25], sky: [0, 0, 0], sun: [1, 0.62, 0.5, 2.4], fog: 0x1c1110, density: 0.016, env: 0.9, exposure: 1.1, rain: 0, wet: 0 },
};
const uDetail = { value: 1 };
/** Brume traversée par le soleil : elle s'éclaire quand on regarde vers lui. */
THREE.ShaderChunk.fog_fragment = `#ifdef USE_FOG
 float fogFactor = 1.0 - exp(-fogDensity * fogDensity * vFogDepth * vFogDepth - fogDensity * .06 * vFogDepth);
 vec3 fogTint = fogColor;
 #if defined(STANDARD) && NUM_DIR_LIGHTS > 0
  float toSun = max(0.0, dot(normalize(-vViewPosition), directionalLights[0].direction));
  fogTint += directionalLights[0].color * (.007 * pow(toSun, 3.0) + .03 * pow(toSun, 18.0));
 #endif
 gl_FragColor.rgb = mix(gl_FragColor.rgb, fogTint, fogFactor);
#endif`;
const uWet = { value: 1 };
/** Sous terre, le « soleil » n'éclaire que les robots et les armes : le décor a déjà ses lampes précalculées. */
const uSunK = { value: 1 };
const uBake = { value: new THREE.Color(1, 1, 1) };

/** Découpe un maillage en tuiles partageant les mêmes sommets : seules les tuiles visibles sont dessinées. */
function tiles(m: THREE.Mesh, size: number): THREE.Mesh[] {
  const g = m.geometry; const ix = g.index;
  if (!ix || ix.count < 900) return [m];
  const pos = g.getAttribute("position"); const v = new THREE.Vector3(); const box = new THREE.Box3();
  const cells = new Map<string, number[]>();
  for (let i = 0; i < ix.count; i += 3) {
    v.fromBufferAttribute(pos, ix.getX(i)).applyMatrix4(m.matrixWorld);
    const k = `${Math.floor(v.x / size)},${Math.floor(v.z / size)}`;
    let c = cells.get(k); if (!c) cells.set(k, (c = []));
    c.push(ix.getX(i), ix.getX(i + 1), ix.getX(i + 2));
  }
  return [...cells.values()].map((c) => {
    const q = new THREE.BufferGeometry();
    for (const [n, a] of Object.entries(g.attributes)) q.setAttribute(n, a);
    q.setIndex(pos.count > 65535 ? new THREE.Uint32BufferAttribute(c, 1) : new THREE.Uint16BufferAttribute(c, 1));
    box.makeEmpty(); for (const i of c) box.expandByPoint(v.fromBufferAttribute(pos, i));
    q.boundingBox = box.clone(); q.boundingSphere = box.getBoundingSphere(new THREE.Sphere());
    const o = new THREE.Mesh(q, m.material); o.matrixAutoUpdate = false; o.matrix.copy(m.matrixWorld);
    o.castShadow = m.castShadow; o.receiveShadow = m.receiveShadow; return o;
  });
}

/** Sols : cour du dépôt (flaques et marquage), rue (flaques), carrière (terre sèche). */
type Ground = "" | "yard" | "street" | "sand";
/** Décor : lumière indirecte précalculée par sommet, soleil temps réel, flaques et ciel. */
export const patchLit = (m: THREE.MeshStandardMaterial, kind: Ground): void => {
  const ground = kind !== "";
  m.vertexColors = true;
  m.onBeforeCompile = (s) => {
    s.uniforms.uBake = uBake; s.uniforms.uDetail = uDetail; s.uniforms.uWet = uWet; s.uniforms.uSunK = uSunK;
    s.vertexShader = s.vertexShader.replace("#include <common>", "#include <common>\nvarying vec3 vWp;").replace("#include <project_vertex>", "#include <project_vertex>\nvWp = (modelMatrix * vec4(transformed, 1.0)).xyz;");
    let f = s.fragmentShader
      .replace("#include <common>", `#include <common>
varying vec3 vWp;
uniform vec3 uBake;
uniform float uDetail;
uniform float uWet;
uniform float uSunK;
float h21(vec2 p){ p = fract(p * vec2(123.34, 456.21)); p += dot(p, p + 45.32); return fract(p.x * p.y); }
float vn(vec2 p){ vec2 i = floor(p), f = fract(p); f = f*f*(3.0-2.0*f); return mix(mix(h21(i), h21(i+vec2(1,0)), f.x), mix(h21(i+vec2(0,1)), h21(i+vec2(1,1)), f.x), f.y); }
float fbm(vec2 p){ return vn(p)*.5 + vn(p*2.03+7.1)*.27 + vn(p*4.1+3.7)*.15 + vn(p*8.3)*.08; }
float gWet = 0.0;`)
      // La couleur de sommet porte la lumière, pas la teinte.
      .replace("#include <map_fragment>", `#include <map_fragment>
#if defined(USE_MAP) && !defined(USE_ALPHATEST)
 // Micro-relief : la même photo, bien plus fine, reprend le dessus quand on s'approche.
 float dNear = uDetail * (1.0 - smoothstep(3.0, 11.0, length(vViewPosition)));
 if (dNear > .001) { vec3 dm = texture2D(map, vMapUv * ${ground ? "4.37" : "5.13"} + .31).rgb; vec3 da = textureLod(map, vMapUv, 7.0).rgb + .015; float dl = dot(dm, vec3(.35, .5, .15)) / dot(da, vec3(.35, .5, .15)); diffuseColor.rgb *= mix(1.0, clamp(dl, .45, 1.8), dNear * ${ground ? ".62" : ".42"}); }
#endif`)
      .replace("#include <color_fragment>", ground ? `
float macro = fbm(vWp.xz * .13);
diffuseColor.rgb *= .62 + .75 * macro;
float yard = ${kind === "yard" ? "smoothstep(-14.6, -13.4, vWp.x)" : kind === "street" ? "smoothstep(.12, .2, dot(vColor.rgb, vec3(.333)))" : "0.0"} * uWet;
float n = fbm(vWp.xz * .21 + 11.0);
gWet = smoothstep(.555, .60, n) * yard;
float damp = smoothstep(.47, .58, n) * yard;
diffuseColor.rgb *= mix(1.0, .5, damp);
${kind !== "yard" ? "" : `vec2 q = vWp.xz;
float wear = smoothstep(.28, .62, fbm(q * 1.9));
float line = max(max(step(abs(abs(q.x - 7.0) - 6.0), .07) * step(abs(q.y - 14.0), 5.0), step(abs(q.x - 7.0), .07) * step(abs(q.y - 14.0), 5.0)), step(abs(q.y), .09) * step(.45, fract(q.x * .25)) * step(-12.0, q.x));
diffuseColor.rgb = mix(diffuseColor.rgb, vec3(.62, .55, .40), line * wear * .75 * smoothstep(-14.6, -13.4, q.x));`}` : "")
      .replace("#include <roughnessmap_fragment>", `#include <roughnessmap_fragment>
${ground ? "roughnessFactor = mix(mix(roughnessFactor, .55, damp * .6), .04, gWet);" : ""}`)
      .replace("#include <normal_fragment_maps>", `#include <normal_fragment_maps>
#if defined(USE_NORMALMAP_TANGENTSPACE) && defined(USE_MAP) && !defined(USE_ALPHATEST)
 if (dNear > .001) { vec3 dn = texture2D(normalMap, vNormalMapUv * ${ground ? "4.37" : "5.13"} + .31).xyz * 2.0 - 1.0; normal = normalize(normal + tbn * vec3(dn.xy * normalScale * dNear * ${ground ? ".7" : ".5"}, 0.0)); }
#endif
${ground ? "normal = normalize(mix(normal, nonPerturbedNormal, gWet * .97));" : ""}
// Reflets stables : la rugosité monte là où le relief devient plus fin qu'un pixel (sinon il scintille).
vec3 nx = dFdx(normal), ny = dFdy(normal); roughnessFactor = sqrt(clamp(roughnessFactor * roughnessFactor + min(.32, (dot(nx, nx) + dot(ny, ny)) * .5), 0.0, 1.0));`)
      .replace("#include <lights_fragment_begin>", THREE.ShaderChunk.lights_fragment_begin.replace("getDirectionalLightInfo( directionalLight, directLight );", "getDirectionalLightInfo( directionalLight, directLight ); directLight.color *= uSunK;"))
      .replace("#include <lights_fragment_maps>", `#include <lights_fragment_maps>
vec3 baked = (vColor.rgb * vColor.rgb * 4.0 + vec3(.060, .058, .056)) * uBake;
irradiance = baked * PI;
radiance *= mix(.30, 1.0, smoothstep(.0, .30, dot(vColor.rgb * vColor.rgb * 4.0, vec3(.333))));
${ground ? "radiance = mix(radiance, vec3(dot(radiance, vec3(.3, .5, .2))) * vec3(.92, 1.0, 1.08), .82);" : ""}`);
    if (ground) f = f.replace("#include <metalnessmap_fragment>", "float metalnessFactor = 0.0;");
    s.fragmentShader = f;
  };
  m.customProgramCacheKey = () => `lit${kind}`;
};

export class Yard {
  readonly group = new THREE.Group();
  readonly sun: THREE.DirectionalLight;
  readonly sky: THREE.Mesh;
  probe: THREE.Texture | null = null;
  private readonly lit: THREE.MeshStandardMaterial[] = [];
  private readonly grid: Float32Array;
  private readonly gw: number;
  private readonly gh: number;
  private readonly hx: number;
  private readonly hz: number;
  readonly barrels: THREE.Object3D[] = [];
  readonly half: readonly [number, number];
  /** Panneaux des portes, déplacés selon leur ouverture. */
  private readonly doors = new Map<string, THREE.Group>();
  private readonly own: { dispose(): void }[] = [];
  readonly indoor: boolean;

  constructor(a: Assets, readonly map: MapAssets, aniso: number) {
    this.half = map.data.half; this.indoor = MAPS[map.id].indoor; const level = map.scene;
    const seen = new Set<THREE.Material>();
    level.traverse((o) => {
      const m = o as THREE.Mesh;
      if (!m.isMesh) return;
      m.castShadow = m.receiveShadow = true;
      const mat = m.material as THREE.MeshStandardMaterial;
      if (seen.has(mat)) return;
      seen.add(mat);
      const ground: Ground = !/asphalt/i.test(mat.name) ? "" : /street/.test(mat.name) ? "street" : /sand/.test(mat.name) ? "sand" : "yard";
      for (const t of Object.values(mat)) if (t instanceof THREE.Texture) this.own.push(t);
      this.own.push(mat);
      // Sous terre, sans ciel à refléter, un métal nu serait noir : ce sont ici des tôles peintes.
      if (this.indoor && mat.metalness > 0.5) { mat.metalness = 0.3; const k = /^(navy|steel|green)$/.test(mat.name) ? 2.1 : /^(plate|stain)$/.test(mat.name) ? 1.5 : 1.15; mat.color.multiplyScalar(k); }
      if (/glass/i.test(mat.name)) { mat.transparent = false; mat.roughness = 0.09; mat.metalness = 0; mat.color.set(0x0c1114); mat.envMapIntensity = 1.6; }
      if (mat.alphaTest > 0 || mat.transparent) { mat.transparent = false; mat.alphaTest = 0.4; mat.alphaToCoverage = true; mat.side = THREE.DoubleSide; }
      mat.shadowSide = mat.side === THREE.DoubleSide ? THREE.DoubleSide : THREE.BackSide;
      for (const t of [mat.map, mat.normalMap, mat.roughnessMap]) if (t) t.anisotropy = aniso;
      patchLit(mat, ground);
      this.lit.push(mat);
    });

    // Grille de lumière ambiante : sert à éclairer les robots et l'arme selon l'endroit.
    [this.hx, this.hz] = map.data.half;
    this.gw = Math.ceil(this.hx * 2 / 2); this.gh = Math.ceil(this.hz * 2 / 2);
    const sum = new Float32Array(this.gw * this.gh);
    const cnt = new Float32Array(this.gw * this.gh);
    level.updateMatrixWorld(true);
    const v = new THREE.Vector3();
    level.traverse((o) => {
      const m = o as THREE.Mesh;
      const c = m.isMesh ? m.geometry.getAttribute("color") : null;
      if (!c) return;
      const p = m.geometry.getAttribute("position");
      for (let i = 0; i < p.count; i += 3) {
        v.fromBufferAttribute(p, i).applyMatrix4(m.matrixWorld);
        if (v.y > 2.4 || Math.abs(v.x) >= this.hx || Math.abs(v.z) >= this.hz) continue;
        const k = Math.floor((v.z + this.hz) / 2) * this.gw + Math.floor((v.x + this.hx) / 2);
        const l = (c.getX(i) ** 2 + c.getY(i) ** 2 + c.getZ(i) ** 2) * 1.333;
        if (l > 0.004) { sum[k]! += l; cnt[k]!++; }
      }
    });
    const all: THREE.Mesh[] = [];
    level.traverse((o) => { if ((o as THREE.Mesh).isMesh) all.push(o as THREE.Mesh); });
    for (const m of all) {
      this.own.push(m.geometry);
      let d: THREE.Object3D | null = m; while (d && !d.name.startsWith("door_")) d = d.parent;
      if (!d) { for (const q of tiles(m, 13)) { if (q !== m) this.own.push(q.geometry); this.group.add(q); } continue; }
      const id = d.name.replace(/^door_/, ""); let g = this.doors.get(id); if (!g) { g = new THREE.Group(); this.doors.set(id, g); this.group.add(g); }
      const q = new THREE.Mesh(m.geometry, m.material); q.matrixAutoUpdate = false; q.matrix.copy(m.matrixWorld); q.castShadow = q.receiveShadow = true; g.add(q);
    }
    this.grid = sum.map((s, i) => (cnt[i]! ? s / cnt[i]! : 0.25));

    this.sun = new THREE.DirectionalLight(new THREE.Color(1, 0.74, 0.48), 7);
    const [sx, sy, sz] = map.data.sun as [number, number, number];
    this.sun.position.set(sx, sy, sz).multiplyScalar(60);
    // La carte d'ombres couvre toute la carte si elle est petite ; sinon elle suit le joueur.
    const flat = Math.hypot(...this.half); this.wide = Math.min(38, flat); const sc = this.sun.shadow.camera;
    sc.left = -this.wide; sc.right = this.wide; sc.bottom = -this.wide * 0.72; sc.top = this.wide * 0.72; sc.near = 4; sc.far = 150;
    this.sunAt.copy(this.sun.position); this.sun.castShadow = !this.indoor;
    this.sun.shadow.bias = -0.0004; this.sun.shadow.normalBias = 0.035; this.sun.shadow.radius = 2.2;
    this.group.add(this.sun, this.sun.target);

    a.sky.colorSpace = THREE.NoColorSpace; a.sky.wrapS = THREE.RepeatWrapping; a.sky.minFilter = THREE.LinearFilter; a.sky.generateMipmaps = false;
    this.sky = new THREE.Mesh(new THREE.SphereGeometry(200, 32, 16), new THREE.ShaderMaterial({
      side: THREE.BackSide, depthWrite: false, fog: false,
      uniforms: { t: { value: a.sky }, az: { value: Math.atan2(-sz, sx) }, k: { value: new THREE.Color(1.1, 1, 0.9) } },
      vertexShader: "varying vec3 d; void main(){ d = position; gl_Position = projectionMatrix * vec4(mat3(viewMatrix) * position, 1.0); gl_Position.z = gl_Position.w * .99999; }",
      fragmentShader: `varying vec3 d; uniform sampler2D t; uniform float az; uniform vec3 k;
void main(){ vec3 n = normalize(d); float a = atan(-n.z, n.x); vec2 uv = vec2(fract(.59985 - (a - az) / 6.2831853), asin(clamp(n.y, -1., 1.)) / 3.14159265 + .5);
vec3 c = pow(textureLod(t, uv, 0.).rgb, vec3(2.2)) * 4.0; gl_FragColor = vec4(min(c * k, vec3(1.32, 1.27, 1.2)), 1.0);
#include <tonemapping_fragment>
#include <colorspace_fragment>
}`,
    }));
    this.sky.frustumCulled = false; this.sky.renderOrder = -1;
    this.sky.visible = !this.indoor; this.own.push(this.sky.geometry, this.sky.material as THREE.Material); this.group.add(this.sky);

    const proto = a.props.scene.getObjectByName("barrel_03");
    for (const [x, y, z] of map.data.barrels) {
      if (!proto) break;
      const b = proto.clone(true);
      b.position.set(x, y, z); b.rotation.y = x * 7 + z;
      b.traverse((o) => { const m = o as THREE.Mesh; if (m.isMesh) { m.castShadow = m.receiveShadow = true; const k = m.material as THREE.MeshStandardMaterial; if (!k.userData.red) { k.userData.red = 1; k.color.setRGB(2.6, 0.32, 0.18); k.metalness = 0.2; } } });
      this.barrels.push(b); this.group.add(b);
    }
  }

  private readonly wide: number; private readonly sunAt = new THREE.Vector3(); private cx = 1e9; private cz = 1e9;
  /** Recentre les ombres sur le joueur, par grands pas pour qu'elles ne tremblent pas. Vrai si elles sont à recalculer. */
  follow(x: number, z: number): boolean {
    if (this.indoor) return false;
    if (this.cx < 1e8 && Math.hypot(x - this.cx, z - this.cz) < 7) return false;
    this.cx = Math.round(x / 4) * 4; this.cz = Math.round(z / 4) * 4;
    this.sun.target.position.set(this.cx, 0, this.cz); this.sun.position.copy(this.sunAt).add(this.sun.target.position); this.sun.target.updateMatrixWorld(); return true;
  }
  /** Suit l'ouverture des portes. Vrai si l'une d'elles a bougé. */
  slide(doors: readonly Door[]): boolean {
    let moved = false;
    for (const d of doors) {
      const g = this.doors.get(d.id); if (!g) continue;
      const k = d.open * d.open * (3 - 2 * d.open); const x = d.slide[0] * k; const y = d.slide[1] * k; const z = d.slide[2] * k;
      if (Math.abs(g.position.x - x) + Math.abs(g.position.y - y) + Math.abs(g.position.z - z) > 1e-4) { g.position.set(x, y, z); moved = true; }
    }
    return moved;
  }
  /** Libère la mémoire graphique avant de passer à une autre carte. */
  dispose(): void { for (const o of this.own) o.dispose(); this.probe?.dispose(); this.sun.shadow.map?.dispose(); this.group.removeFromParent(); }

  /** Sonde de reflets prise au milieu de la carte. */
  capture(r: THREE.WebGLRenderer, scene: THREE.Scene): void {
    const rt = new THREE.WebGLCubeRenderTarget(256, { type: THREE.HalfFloatType });
    const cam = new THREE.CubeCamera(0.1, 400, rt);
    cam.position.set(...(MAPS[this.map.id].probe as [number, number, number]));
    scene.add(cam);
    cam.updateMatrixWorld(true); cam.update(r, scene);
    const g = new THREE.PMREMGenerator(r);
    this.probe = g.fromCubemap(rt.texture).texture;
    scene.remove(cam); g.dispose(); rt.dispose();
    for (const m of this.lit) { m.envMap = this.probe; m.needsUpdate = true; }
    for (const b of this.barrels) b.traverse((o) => { const m = (o as THREE.Mesh).material as THREE.MeshStandardMaterial | undefined; if (m) { m.envMap = this.probe; m.needsUpdate = true; } });
  }

  detail(on: boolean): void { uDetail.value = on ? 1 : 0; }
  env = 1;
  private base = new Map<THREE.MeshStandardMaterial, number>();
  mood(k: Mood, scene: THREE.Scene, r: THREE.WebGLRenderer): void {
    const m = MOODS[k];
    uBake.value.setRGB(...m.bake); uWet.value = m.wet; uSunK.value = this.indoor ? 0 : 1;
    (this.sky.material as THREE.ShaderMaterial).uniforms.k!.value.setRGB(...m.sky);
    this.sun.color.setRGB(m.sun[0], m.sun[1], m.sun[2]); this.sun.intensity = m.sun[3];
    const f = scene.fog as THREE.FogExp2; f.color.set(m.fog); f.density = m.density;
    r.toneMappingExposure = m.exposure; this.env = m.env;
    for (const q of this.lit) { if (!this.base.has(q)) this.base.set(q, q.envMapIntensity); q.envMapIntensity = this.base.get(q)! * m.env; }
    for (const b of this.barrels) b.traverse((o) => { const q = (o as THREE.Mesh).material as THREE.MeshStandardMaterial | undefined; if (q) q.envMapIntensity = m.env; });
  }

  /** Lumière ambiante relative à celle de la cour ouverte (1 = plein air). */
  ambient(x: number, z: number): number {
    const i = Math.min(this.gw - 1, Math.max(0, Math.floor((x + this.hx) / 2)));
    const j = Math.min(this.gh - 1, Math.max(0, Math.floor((z + this.hz) / 2)));
    return Math.min(1.3, Math.max(0.34, this.grid[j * this.gw + i]! / 0.3)) * this.env;
  }
}
