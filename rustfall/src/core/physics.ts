/** Physique des corps libres : points reliés par des tiges (Verlet, façon « position-based dynamics »).
 *  Un objet rigide est une boîte de 8 points, un robot détruit un squelette de 15 points. Purement visuel : la partie n'en dépend pas. */
import type { Level } from "./collide";

export interface Point { x: number; y: number; z: number; px: number; py: number; pz: number; r: number; w: number }
interface Rod { a: number; b: number; l: number; k: number; min: boolean }
export interface Body { pts: Point[]; rods: Rod[]; still: number; asleep: boolean; age: number; bounce: number; grip: number; hit: number }
export type V3 = readonly [number, number, number];

const G = 13.5; const H = 1 / 90;

export class Physics {
  readonly bodies: Body[] = [];
  /** Choc audible : position et vitesse. */
  onKnock: (x: number, y: number, z: number, v: number) => void = () => undefined;
  private acc = 0;
  constructor(private readonly level: Level) {}

  add(b: Body): Body { this.bodies.push(b); return b; }
  remove(b: Body): void { const i = this.bodies.indexOf(b); if (i >= 0) this.bodies.splice(i, 1); }
  clear(): void { this.bodies.length = 0; this.acc = 0; }

  static body(at: readonly V3[], rods: readonly [number, number, number?][], r: number | readonly number[], v: V3 = [0, 0, 0], o: { bounce?: number; grip?: number; weights?: readonly number[] } = {}): Body {
    const pts = at.map(([x, y, z], i) => ({ x, y, z, px: x - v[0] * H, py: y - v[1] * H, pz: z - v[2] * H, r: typeof r === "number" ? r : r[i]!, w: o.weights?.[i] ?? 1 }));
    const l = (a: number, b: number): number => Math.hypot(pts[a]!.x - pts[b]!.x, pts[a]!.y - pts[b]!.y, pts[a]!.z - pts[b]!.z);
    return { pts, rods: rods.map(([a, b, k]) => ({ a, b, l: l(a, b), k: Math.abs(k ?? 1), min: (k ?? 1) < 0 })), still: 0, asleep: false, age: 0, bounce: o.bounce ?? 0.25, grip: o.grip ?? 0.55, hit: 0 };
  }
  /** Boîte rigide centrée en (x, y, z), tournée de `yaw`. */
  static box(x: number, y: number, z: number, hx: number, hy: number, hz: number, yaw: number, v: V3 = [0, 0, 0], o: { bounce?: number; grip?: number } = {}): Body {
    const r = Math.min(hx, hy, hz) * 0.35; const c = Math.cos(yaw); const s = Math.sin(yaw); const at: V3[] = []; const rods: [number, number][] = [];
    for (let i = 0; i < 8; i++) { const a = (i & 1 ? 1 : -1) * (hx - r); const b = (i & 2 ? 1 : -1) * (hy - r); const d = (i & 4 ? 1 : -1) * (hz - r); at.push([x + a * c + d * s, y + b, z - a * s + d * c]); for (let j = 0; j < i; j++) rods.push([j, i]); }
    return Physics.body(at, rods, r, v, o);
  }

  wake(b: Body): void { b.asleep = false; b.still = 0; }
  push(b: Body, x: number, y: number, z: number, r: number, vx: number, vy: number, vz: number): void {
    this.wake(b);
    for (const p of b.pts) { const k = Math.max(0, 1 - Math.hypot(p.x - x, p.y - y, p.z - z) / r) * p.w; p.px -= vx * H * k; p.py -= vy * H * k; p.pz -= vz * H * k; }
  }
  /** Souffle d'une explosion. */
  blast(x: number, y: number, z: number, r: number, v: number): void {
    for (const b of this.bodies) for (const p of b.pts) {
      const dx = p.x - x; const dy = p.y - y + 0.5; const dz = p.z - z; const d = Math.hypot(dx, dy, dz) || 1; if (d > r) continue;
      const k = (1 - d / r) * v * p.w * H / d; this.wake(b); p.px -= dx * k; p.py -= dy * k + (1 - d / r) * v * 0.35 * H; p.pz -= dz * k;
    }
  }
  /** Premier corps touché par une balle, qui le pousse au point d'impact. */
  shoot(ox: number, oy: number, oz: number, dx: number, dy: number, dz: number, max: number, v: number): { b: Body; t: number } | null {
    let best: { b: Body; t: number } | null = null;
    for (const b of this.bodies) {
      let cx = 0; let cy = 0; let cz = 0; for (const p of b.pts) { cx += p.x; cy += p.y; cz += p.z; } const n = b.pts.length; cx /= n; cy /= n; cz /= n;
      if (Math.hypot(...cross(cx - ox, cy - oy, cz - oz, dx, dy, dz)) > 1.6) continue;
      const box = n === 8; const rr = box ? Math.hypot(b.pts[0]!.x - cx, b.pts[0]!.y - cy, b.pts[0]!.z - cz) * 0.72 : 0.13;
      for (const p of box ? [{ x: cx, y: cy, z: cz }] : b.pts) { const t = (p.x - ox) * dx + (p.y - oy) * dy + (p.z - oz) * dz; if (t < 0.2 || t > max + 0.3 || (best && t > best.t)) continue; if (Math.hypot(ox + dx * t - p.x, oy + dy * t - p.y, oz + dz * t - p.z) < rr) best = { b, t }; }
    }
    if (best) this.push(best.b, ox + dx * best.t, oy + dy * best.t, oz + dz * best.t, 0.55, dx * v, dy * v + v * 0.25, dz * v);
    return best;
  }
  /** Un marcheur bouscule ce qui traîne sur son passage. */
  walk(x: number, y: number, z: number, r: number, h: number, vx: number, vz: number): void {
    const v = Math.hypot(vx, vz);
    for (const b of this.bodies) for (const p of b.pts) {
      const dx = p.x - x; const dz = p.z - z; if (Math.abs(dx) > r + 0.3 || Math.abs(dz) > r + 0.3 || p.y < y - 0.1 || p.y > y + h) continue;
      const d = Math.hypot(dx, dz); const q = r + p.r; if (d >= q || d < 1e-4) continue;
      if (b.asleep && v < 0.3) continue;
      this.wake(b); const k = Math.min(0.03, (q - d) * 0.35) / d; p.x += dx * k; p.z += dz * k;
    }
  }

  step(dt: number): void {
    this.acc = Math.min(this.acc + dt, H * 6);
    while (this.acc >= H) { this.acc -= H; for (const b of this.bodies) if (!b.asleep) this.tick(b); }
  }
  private readonly q = { x: 0, y: 0, z: 0, nx: 0, ny: 0, nz: 0 };
  private tick(b: Body): void {
    b.age += H; b.hit = Math.max(0, b.hit - H);
    let move = 0;
    for (const p of b.pts) {
      let vx = (p.x - p.px) * 0.9985; let vy = (p.y - p.py) * 0.9985; let vz = (p.z - p.pz) * 0.9985;
      const s = Math.hypot(vx, vy, vz); const top = 16 * H; if (s > top) { vx *= top / s; vy *= top / s; vz *= top / s; }
      move = Math.max(move, s); p.px = p.x; p.py = p.y; p.pz = p.z; p.x += vx; p.y += vy - G * H * H; p.z += vz;
    }
    for (let i = 0; i < 7; i++) {
      const last = i === 6;
      for (const r of b.rods) {
        const p = b.pts[r.a]!; const q = b.pts[r.b]!; const dx = q.x - p.x; const dy = q.y - p.y; const dz = q.z - p.z; const d = Math.hypot(dx, dy, dz) || 1e-6;
        // Tige « minimum » : une butée qui empêche une articulation de se replier entièrement.
        if (r.min && d > r.l * r.k) continue;
        const k = r.min ? ((d - r.l * r.k) / d) * 0.25 : ((d - r.l) / d) * 0.5 * r.k;
        p.x += dx * k; p.y += dy * k; p.z += dz * k; q.x -= dx * k; q.y -= dy * k; q.z -= dz * k;
      }
      if (i % 2 === 0) for (const p of b.pts) this.collide(b, p, last);
    }
    // Endormi une fois posé : un objet au repos ne coûte plus rien.
    b.still = move < 0.0021 ? b.still + H : 0; if (b.still > 0.5 && b.age > 0.6) { b.asleep = true; for (const p of b.pts) { p.px = p.x; p.py = p.y; p.pz = p.z; } }
  }
  private collide(b: Body, p: Point, last: boolean): void {
    const q = this.q; q.x = p.x; q.y = p.y; q.z = p.z;
    if (!this.level.pushPoint(q, p.r)) return;
    const vx = p.x - p.px; const vy = p.y - p.py; const vz = p.z - p.pz; const n = vx * q.nx + vy * q.ny + vz * q.nz;
    p.x = q.x; p.y = q.y; p.z = q.z;
    if (!last) return;
    if (n < 0) { const v = -n / H; if (v > 1.6 && b.hit <= 0) { b.hit = 0.16; this.onKnock(p.x, p.y, p.z, v); } }
    const tx = vx - n * q.nx; const ty = vy - n * q.ny; const tz = vz - n * q.nz; const f = 1 - b.grip; const e = n < -1.2 * H ? -n * b.bounce : 0;
    p.px = p.x - tx * f - q.nx * e; p.py = p.y - ty * f - q.ny * e; p.pz = p.z - tz * f - q.nz * e;
  }
}
const cross = (ax: number, ay: number, az: number, bx: number, by: number, bz: number): V3 => [ay * bz - az * by, az * bx - ax * bz, ax * by - ay * bx];
