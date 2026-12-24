import * as THREE from "three";
import { GLTFLoader, type GLTF } from "three/examples/jsm/loaders/GLTFLoader.js";
import { MeshoptDecoder } from "three/examples/jsm/libs/meshopt_decoder.module.js";
import type { LevelData } from "../core/world";

export interface Assets {
  data: LevelData;
  level: GLTF; guns: GLTF; shock: GLTF; soldier: GLTF; drone: GLTF; props: GLTF;
  sky: THREE.Texture; fx: THREE.Texture;
}
export const url = (f: string): string => `${import.meta.env.BASE_URL}assets/${f}`;
const WEIGHT: Record<string, number> = { "level.glb": 10275, "guns.glb": 3631, "shock.glb": 1162, "soldier.glb": 604, "drone.glb": 56, "props.glb": 884, "sky.webp": 214, "fx.webp": 565 };

export async function loadAssets(progress: (p: number) => void): Promise<Assets> {
  const total = Object.values(WEIGHT).reduce((a, b) => a + b, 0);
  const got: Record<string, number> = {};
  const tick = (f: string, k: number): void => {
    got[f] = Math.min(1, k) * WEIGHT[f]!;
    progress(Object.values(got).reduce((a, b) => a + b, 0) / total);
  };
  const gl = new GLTFLoader();
  gl.setMeshoptDecoder(MeshoptDecoder);
  /** Une connexion qui flanche ne doit pas empêcher de jouer : trois essais par fichier. */
  const retry = async <T>(f: () => Promise<T>): Promise<T> => {
    for (let i = 0; ; i++) {
      try { return await f(); }
      catch (e) { if (i >= 2) throw e; await new Promise((r) => setTimeout(r, 700 * (i + 1))); }
    }
  };
  const glb = (f: string): Promise<GLTF> => retry(() => gl.loadAsync(url(f), (e) => tick(f, e.loaded / (WEIGHT[f]! * 1000))).then((g) => { tick(f, 1); return g; }));
  const tex = (f: string): Promise<THREE.Texture> => retry(() => new THREE.TextureLoader().loadAsync(url(f)).then((t) => { tick(f, 1); return t; }));
  const [data, level, guns, shock, soldier, drone, props, sky, fx] = await Promise.all([
    retry(() => fetch(url("level.json")).then((r) => r.json() as Promise<LevelData>)),
    glb("level.glb"), glb("guns.glb"), glb("shock.glb"), glb("soldier.glb"), glb("drone.glb"), glb("props.glb"), tex("sky.webp"), tex("fx.webp"),
  ]);
  return { data, level, guns, shock, soldier, drone, props, sky, fx };
}
