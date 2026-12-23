/** Morceaux de GLSL partagés : éclairage stylisé, brouillard, bruit. */
import * as THREE from "three";

export const MAX_LIGHTS = 8;

/** Uniformes communs à toutes les matières de la scène (partagés par référence). */
export const shared = {
  uTime: { value: 0 },
  uMoonDir: { value: new THREE.Vector3(-0.45, 0.8, 0.42).normalize() },
  uMoon: { value: new THREE.Color(0xc4cdff) },
  uSky: { value: new THREE.Color(0x6a6fb0) },
  uBounce: { value: new THREE.Color(0x3a4a5a) },
  uFog: { value: new THREE.Color(0x0b1030) },
  uFocus: { value: new THREE.Vector3() },
  uFogRange: { value: new THREE.Vector2(13, 30) },
  uLights: { value: Array.from({ length: MAX_LIGHTS }, () => new THREE.Vector4(0, -50, 0, 1)) },
  uLightCol: { value: Array.from({ length: MAX_LIGHTS }, () => new THREE.Vector3()) },
  uNoise: { value: null as THREE.Texture | null },
};

export const LIGHTING = /* glsl */ `
uniform vec3 uMoonDir, uMoon, uSky, uBounce, uFog, uFocus;
uniform vec2 uFogRange;
uniform vec4 uLights[${MAX_LIGHTS}];
uniform vec3 uLightCol[${MAX_LIGHTS}];

vec3 lit(vec3 albedo, vec3 N, vec3 P) {
  float d = dot(N, uMoonDir);
  float wrap = smoothstep(-0.35, 0.85, d);
  vec3 light = mix(uBounce, uSky, N.y * 0.5 + 0.5) + uMoon * wrap;
  for (int i = 0; i < ${MAX_LIGHTS}; i++) {
    vec3 L = uLights[i].xyz - P;
    float r = uLights[i].w;
    float dist = length(L);
    float a = clamp(1.0 - dist / r, 0.0, 1.0);
    if (a <= 0.0) continue;
    float nl = clamp(dot(N, L / max(dist, 0.001)) * 0.6 + 0.4, 0.0, 1.0);
    light += uLightCol[i] * a * a * nl;
  }
  return albedo * light;
}

vec3 fogged(vec3 c, vec3 P) {
  float f = smoothstep(uFogRange.x, uFogRange.y, distance(P.xz, uFocus.xz));
  return mix(c, uFog, f);
}
`;

/** Texture de bruit répétable : R = nuages, G = arêtes de Voronoï, B = grain, A = nuages larges. */
export function makeNoiseTexture(): THREE.DataTexture {
  const S = 256;
  const data = new Uint8Array(S * S * 4);
  let seed = 1234567;
  const rnd = (): number => {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  };
  const lattice = (n: number): Float32Array => Float32Array.from({ length: n * n }, rnd);
  const sample = (g: Float32Array, n: number, x: number, y: number): number => {
    const fx = (x / S) * n;
    const fy = (y / S) * n;
    const ix = Math.floor(fx);
    const iy = Math.floor(fy);
    const sx = (fx - ix) ** 2 * (3 - 2 * (fx - ix));
    const sy = (fy - iy) ** 2 * (3 - 2 * (fy - iy));
    const at = (a: number, b: number): number => g[(b % n) * n + (a % n)]!;
    return (at(ix, iy) * (1 - sx) + at(ix + 1, iy) * sx) * (1 - sy) + (at(ix, iy + 1) * (1 - sx) + at(ix + 1, iy + 1) * sx) * sy;
  };
  const L4 = lattice(4);
  const L8 = lattice(8);
  const L16 = lattice(16);
  const L32 = lattice(32);
  const L64 = lattice(64);
  const C = 9;
  const cells = Array.from({ length: C * C }, () => [rnd(), rnd()] as const);
  for (let y = 0; y < S; y++)
    for (let x = 0; x < S; x++) {
      const i = (y * S + x) * 4;
      const cloud = sample(L8, 8, x, y) * 0.5 + sample(L16, 16, x, y) * 0.28 + sample(L32, 32, x, y) * 0.15 + sample(L64, 64, x, y) * 0.07;
      const wide = sample(L4, 4, x, y) * 0.65 + sample(L8, 8, y, x) * 0.35;
      const fx = (x / S) * C;
      const fy = (y / S) * C;
      let a = 9;
      let b = 9;
      for (let u = -1; u <= 1; u++)
        for (let v = -1; v <= 1; v++) {
          const cx = Math.floor(fx) + u;
          const cy = Math.floor(fy) + v;
          const c = cells[((cy + C) % C) * C + ((cx + C) % C)]!;
          const d = Math.hypot(cx + c[0] - fx, cy + c[1] - fy);
          if (d < a) {
            b = a;
            a = d;
          } else if (d < b) b = d;
        }
      data[i] = cloud * 255;
      data[i + 1] = Math.min(1, (b - a) * 2.2) * 255;
      data[i + 2] = rnd() * 255;
      data[i + 3] = wide * 255;
    }
  const t = new THREE.DataTexture(data, S, S, THREE.RGBAFormat);
  t.wrapS = t.wrapT = THREE.RepeatWrapping;
  t.minFilter = THREE.LinearMipmapLinearFilter;
  t.magFilter = THREE.LinearFilter;
  t.generateMipmaps = true;
  t.anisotropy = 4;
  t.needsUpdate = true;
  return t;
}
