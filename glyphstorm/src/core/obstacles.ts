import type { StageId } from "../data/stages";
import { STAGE_IDS } from "../data/stages";
import { hash2 } from "./rng";

/** Décor solide, placé de façon déterministe par cellule : la simulation et le rendu lisent la même carte. */
export interface Obstacle {
  readonly x: number;
  readonly z: number;
  readonly r: number;
  readonly variant: number;
  readonly yaw: number;
  readonly scale: number;
}

export const CELL = 7;
const VARIANTS = 4;

export class ObstacleMap {
  private readonly cache = new Map<number, Obstacle | null>();
  private readonly seed: number;
  /** Zone dégagée (arène du boss) où le décor s'efface. */
  clearing: { x: number; z: number; r: number } | null = null;

  constructor(stage: StageId, seed: number) {
    this.seed = (seed ^ (STAGE_IDS.indexOf(stage) * 7919)) | 0;
  }

  at(cx: number, cz: number): Obstacle | null {
    const key = (cx + 32768) * 65536 + (cz + 32768);
    let o = this.cache.get(key);
    if (o === undefined) {
      o = this.make(cx, cz);
      if (this.cache.size > 6000) this.cache.clear();
      this.cache.set(key, o);
    }
    if (o && this.clearing && Math.hypot(o.x - this.clearing.x, o.z - this.clearing.z) < this.clearing.r + o.r) return null;
    return o;
  }

  private make(cx: number, cz: number): Obstacle | null {
    const s = this.seed;
    if (hash2(cx, cz, s) > 0.34) return null;
    const scale = 0.8 + 0.5 * hash2(cx, cz, s + 1);
    const variant = Math.floor(hash2(cx, cz, s + 2) * VARIANTS);
    const r = (variant === 0 ? 0.55 : variant === 1 ? 0.95 : variant === 2 ? 0.7 : 0.6) * scale;
    const x = (cx + 0.2 + 0.6 * hash2(cx, cz, s + 3)) * CELL;
    const z = (cz + 0.2 + 0.6 * hash2(cx, cz, s + 4)) * CELL;
    // Le point de départ du joueur reste dégagé.
    if (Math.hypot(x, z) < 5) return null;
    return { x, z, r, variant, yaw: hash2(cx, cz, s + 5) * Math.PI * 2, scale };
  }

  /** Repousse un disque hors du décor ; renvoie true s'il y a eu contact. */
  collide(body: { x: number; z: number }, radius: number): boolean {
    const cx = Math.floor(body.x / CELL);
    const cz = Math.floor(body.z / CELL);
    let touched = false;
    for (let i = cx - 1; i <= cx + 1; i++)
      for (let j = cz - 1; j <= cz + 1; j++) {
        const o = this.at(i, j);
        if (!o) continue;
        const dx = body.x - o.x;
        const dz = body.z - o.z;
        const min = o.r + radius;
        const d2 = dx * dx + dz * dz;
        if (d2 >= min * min) continue;
        const d = Math.sqrt(d2);
        if (d < 1e-4) body.x += min;
        else {
          body.x = o.x + (dx / d) * min;
          body.z = o.z + (dz / d) * min;
        }
        touched = true;
      }
    return touched;
  }
}
