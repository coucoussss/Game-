/** Sol infini : un grand plan qui suit la caméra, texturé dans le repère du monde. */
import * as THREE from "three";
import type { StageId } from "../data/stages";
import { LIGHTING, shared } from "./shaders";

export interface StageLook {
  readonly moon: number;
  readonly sky: number;
  readonly bounce: number;
  readonly fog: number;
  readonly lamp: number;
  readonly ambient: number;
  readonly ambientB: number;
}

export const LOOKS: Record<StageId, StageLook> = {
  meadow: { moon: 0xc2ccf0, sky: 0x46588e, bounce: 0x24443e, fog: 0x0a1630, lamp: 0xffc98a, ambient: 0xbaffd8, ambientB: 0xffe9a0 },
  ember: { moon: 0xf0c4b8, sky: 0x6a4c78, bounce: 0x4a2830, fog: 0x1c0a1e, lamp: 0xffd0a0, ambient: 0xff8a3a, ambientB: 0xffc86a },
  library: { moon: 0xdcccf0, sky: 0x5c5088, bounce: 0x46303c, fog: 0x120c22, lamp: 0xffd6a0, ambient: 0xd8b8ff, ambientB: 0xffe2b0 },
};

const GROUND: Record<StageId, string> = {
  meadow: /* glsl */ `
    float big = n1.a, mid = n2.r, fine = n3.r;
    vec3 c = mix(vec3(0.026, 0.092, 0.082), vec3(0.062, 0.205, 0.118), smoothstep(0.32, 0.68, mid));
    c = mix(c, vec3(0.125, 0.300, 0.130), smoothstep(0.55, 0.8, fine) * 0.55);
    float path = smoothstep(0.035, 0.0, abs(big - 0.5) - 0.018 + (fine - 0.5) * 0.05);
    vec3 dirt = mix(vec3(0.115, 0.095, 0.110), vec3(0.215, 0.170, 0.165), fine);
    float stones = smoothstep(0.12, 0.3, n3.g);
    dirt = mix(dirt * 0.55, dirt * 1.35, stones);
    c = mix(c, dirt, path * 0.9);
    c *= 0.82 + 0.36 * n3.b * (1.0 - path);
    glow = vec3(0.0);`,
  ember: /* glsl */ `
    float mid = n2.r, fine = n3.r;
    vec3 c = mix(vec3(0.046, 0.030, 0.052), vec3(0.108, 0.062, 0.084), smoothstep(0.3, 0.7, mid));
    c = mix(c, vec3(0.150, 0.088, 0.098), smoothstep(0.55, 0.8, fine) * 0.5);
    float plates = smoothstep(0.03, 0.2, n2.g);
    c *= 0.45 + 0.65 * plates;
    c *= 0.85 + 0.3 * n3.b;
    float hot = smoothstep(0.52, 0.72, n1.a) * (1.0 - smoothstep(0.0, 0.13, n2.g));
    float pulse = 0.7 + 0.3 * sin(uTime * 1.6 + P.x * 0.6 + P.z * 0.4);
    glow = vec3(1.35, 0.26, 0.03) * hot * pulse + vec3(0.5, 0.08, 0.01) * smoothstep(0.55, 0.8, n1.a) * (1.0 - plates);`,
  library: /* glsl */ `
    vec2 t = P.xz / 2.0;
    vec2 cell = floor(t), f = fract(t);
    float h = fract(sin(dot(cell, vec2(127.1, 311.7))) * 43758.5);
    float edge = min(min(f.x, 1.0 - f.x), min(f.y, 1.0 - f.y));
    float seam = smoothstep(0.015, 0.05, edge);
    vec2 g = abs(f - 0.5);
    float diamond = smoothstep(0.012, 0.0, abs(g.x + g.y - 0.32) - 0.012);
    vec3 c = mix(vec3(0.098, 0.066, 0.066), vec3(0.158, 0.104, 0.088), h);
    c = mix(c, vec3(0.046, 0.050, 0.086), step(0.5, mod(cell.x + cell.y, 2.0)) * 0.55);
    c = mix(c, vec3(0.260, 0.180, 0.130), diamond * 0.55);
    c *= (0.35 + 0.65 * seam) * (0.75 + 0.5 * n2.r) * (0.9 + 0.2 * n3.b);
    float ink = smoothstep(0.62, 0.66, n1.r + (n3.r - 0.5) * 0.14);
    c = mix(c, vec3(0.022, 0.014, 0.060), ink * 0.85);
    glow = vec3(0.42, 0.18, 0.95) * smoothstep(0.02, 0.0, abs(n1.r + (n3.r - 0.5) * 0.14 - 0.635)) * 0.35
         + vec3(0.9, 0.55, 0.2) * diamond * step(0.93, h) * (0.6 + 0.3 * sin(uTime * 2.0 + h * 40.0));`,
};

export class Ground {
  readonly mesh: THREE.Mesh;
  constructor(stage: StageId) {
    const geo = new THREE.PlaneGeometry(90, 90);
    geo.rotateX(-Math.PI / 2);
    const mat = new THREE.ShaderMaterial({
      uniforms: { ...shared, uArena: { value: new THREE.Vector3(0, 0, 0) } },
      vertexShader: /* glsl */ `varying vec3 vP; void main() { vec4 w = modelMatrix * vec4(position, 1.0); vP = w.xyz; gl_Position = projectionMatrix * viewMatrix * w; }`,
      fragmentShader: /* glsl */ `
        varying vec3 vP;
        uniform sampler2D uNoise; uniform float uTime; uniform vec3 uArena;
        ${LIGHTING}
        void main() {
          vec3 P = vP, glow;
          vec4 n1 = texture2D(uNoise, P.xz * 0.011), n2 = texture2D(uNoise, P.xz * 0.045 + 0.3), n3 = texture2D(uNoise, P.zx * 0.19);
          ${GROUND[stage]}
          // Normale déduite du bruit : donne du relief sous les lumières ponctuelles.
          float e = 0.004;
          float hx = texture2D(uNoise, P.zx * 0.19 + vec2(0.0, e)).r - n3.r, hz = texture2D(uNoise, P.zx * 0.19 + vec2(e, 0.0)).r - n3.r;
          vec3 N = normalize(vec3(-hx * 5.0, 1.0, -hz * 5.0));
          vec3 o = lit(c * 1.5, N, P) + glow;
          if (uArena.z > 0.0) {
            float d = distance(P.xz, uArena.xy);
            o *= mix(1.0, 0.22, smoothstep(uArena.z, uArena.z + 0.6, d));
            float ring = smoothstep(0.1, 0.0, abs(d - uArena.z + 0.9)) + smoothstep(0.04, 0.0, abs(d - uArena.z + 1.5)) * 0.6;
            o += vec3(0.35, 0.3, 1.0) * ring * 0.55;
          }
          gl_FragColor = vec4(fogged(o, P), 1.0);
        }`,
    });
    this.mesh = new THREE.Mesh(geo, mat);
    this.mesh.frustumCulled = false;
    this.mesh.renderOrder = -10;
  }

  setArena(a: { x: number; z: number; r: number } | null): void {
    (this.mesh.material as THREE.ShaderMaterial).uniforms.uArena!.value.set(a?.x ?? 0, a?.z ?? 0, a?.r ?? 0);
  }

  dispose(): void {
    this.mesh.geometry.dispose();
    (this.mesh.material as THREE.ShaderMaterial).dispose();
  }
}
