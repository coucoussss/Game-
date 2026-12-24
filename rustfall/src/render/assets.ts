import * as THREE from "three";
import { GLTFLoader, type GLTF } from "three/examples/jsm/loaders/GLTFLoader.js";
import { MeshoptDecoder } from "three/examples/jsm/libs/meshopt_decoder.module.js";
import type { LevelData } from "../core/world";
import type { MapId } from "../data/missions";
import { MAP_VERSION } from "../data/maps";

export interface MapAssets { id: MapId; data: LevelData; scene: THREE.Group }
export interface Assets {
  map: MapAssets;
  guns: GLTF; shock: GLTF; soldier: GLTF; drone: GLTF; props: GLTF;
  sky: THREE.Texture; fx: THREE.Texture;
}
export const PEOPLE = ["man1", "man2", "woman"] as const;
export const url = (f: string): string => `${import.meta.env.BASE_URL}assets/${f}`;
/** Poids en Ko, pour une barre de progression honnête. */
const WEIGHT: Record<string, number> = { "guns.glb": 1926, "guns2.glb": 5021, "shock.glb": 1189, "soldier.glb": 764, "drone.glb": 56, "props.glb": 668, "sky.webp": 214, "fx.webp": 565, "man1.glb": 964, "man2.glb": 1031, "woman.glb": 1099, ...MAP_VERSION };

const gl = new GLTFLoader(); gl.setMeshoptDecoder(MeshoptDecoder);
/** Une connexion qui flanche ne doit pas empêcher de jouer : trois essais par fichier. */
const retry = async <T>(f: () => Promise<T>): Promise<T> => {
  for (let i = 0; ; i++) {
    try { return await f(); }
    catch (e) { if (i >= 2) throw e; await new Promise((r) => setTimeout(r, 700 * (i + 1))); }
  }
};
/** Téléphones et tablettes : textures à moitié taille, soit quatre fois moins de mémoire vidéo. */
const SMALL = typeof matchMedia === "function" && matchMedia("(pointer: coarse)").matches;
const seen = new WeakSet<object>();
function lighten(g: GLTF): GLTF {
  if (SMALL) g.scene.traverse((o) => {
    const list = (o as THREE.Mesh).material; if (!list) return;
    for (const m of Array.isArray(list) ? list : [list]) for (const t of Object.values(m) as unknown[]) {
      if (!(t instanceof THREE.Texture) || seen.has(t.source)) continue; seen.add(t.source);
      const i = t.image as (CanvasImageSource & { width: number; height: number; close?: () => void }) | null; if (!i || i.width < 512) continue;
      const c = document.createElement("canvas"); c.width = i.width >> 1; c.height = i.height >> 1; const x = c.getContext("2d"); if (!x) continue;
      x.imageSmoothingQuality = "high"; x.drawImage(i, 0, 0, c.width, c.height); t.source.data = c; i.close?.();
    }
  });
  return g;
}
/** Suit l'avancement de plusieurs fichiers à la fois. */
class Load {
  private readonly got: Record<string, number> = {};
  private readonly total: number;
  constructor(files: readonly string[], private readonly progress: (p: number) => void) { this.total = files.reduce((n, f) => n + WEIGHT[f]!, 0) || 1; }
  private tick(f: string, k: number): void { this.got[f] = Math.min(1, k) * WEIGHT[f]!; this.progress(Object.values(this.got).reduce((a, b) => a + b, 0) / this.total); }
  glb(f: string): Promise<GLTF> { return retry(() => gl.loadAsync(url(f), (e) => this.tick(f, e.loaded / (WEIGHT[f]! * 1000))).then((g) => { this.tick(f, 1); return lighten(g); })); }
  tex(f: string): Promise<THREE.Texture> { return retry(() => new THREE.TextureLoader().loadAsync(url(f)).then((t) => { this.tick(f, 1); return t; })); }
  async map(id: MapId): Promise<MapAssets> {
    const [data, g] = await Promise.all([retry(() => fetch(url(`${id}.json`)).then((r) => { if (!r.ok) throw new Error(`${id}.json : ${r.status}`); return r.json() as Promise<LevelData>; })), this.glb(`${id}.glb`)]);
    return { id, data, scene: g.scene };
  }
}

/** Le strict nécessaire pour jouer la première mission. */
export async function loadAssets(first: MapId, progress: (p: number) => void): Promise<Assets> {
  const l = new Load([`${first}.glb`, "guns.glb", "shock.glb", "soldier.glb", "drone.glb", "props.glb", "sky.webp", "fx.webp"], progress);
  const [map, guns, shock, soldier, drone, props, sky, fx] = await Promise.all([l.map(first), l.glb("guns.glb"), l.glb("shock.glb"), l.glb("soldier.glb"), l.glb("drone.glb"), l.glb("props.glb"), l.tex("sky.webp"), l.tex("fx.webp")]);
  return { map, guns, shock, soldier, drone, props, sky, fx };
}
/** Le reste arrive quand on en a besoin : autre carte, armes achetées, otages. */
export async function loadExtra(want: { map?: MapId; guns: boolean; people: boolean }, progress: (p: number) => void): Promise<{ map?: MapAssets; guns?: GLTF; people?: GLTF[] }> {
  const files = [...(want.map ? [`${want.map}.glb`] : []), ...(want.guns ? ["guns2.glb"] : []), ...(want.people ? PEOPLE.map((p) => `${p}.glb`) : [])];
  const l = new Load(files, progress);
  const [map, guns, people] = await Promise.all([want.map ? l.map(want.map) : undefined, want.guns ? l.glb("guns2.glb") : undefined, want.people ? Promise.all(PEOPLE.map((p) => l.glb(`${p}.glb`))) : undefined]);
  return { ...(map && { map }), ...(guns && { guns }), ...(people && { people }) };
}
