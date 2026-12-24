import type { Level } from "./collide";

/** Navigation : un champ de distances recalculé depuis le joueur ; chaque robot descend la pente. */
export const NAV = 0.6;
const DIRS = [[1, 0, 1], [-1, 0, 1], [0, 1, 1], [0, -1, 1], [1, 1, 1.42], [1, -1, 1.42], [-1, 1, 1.42], [-1, -1, 1.42]] as const;

export class Nav {
  readonly w: number;
  readonly h: number;
  readonly open: Uint8Array;
  readonly dist: Float32Array;
  private readonly queue: Int32Array;
  private readonly inq: Uint8Array;

  constructor(level: Level, radius = 0.42) {
    this.w = Math.ceil((level.halfX * 2) / NAV);
    this.h = Math.ceil((level.halfZ * 2) / NAV);
    const n = this.w * this.h;
    this.open = new Uint8Array(n);
    this.dist = new Float32Array(n).fill(Infinity);
    this.queue = new Int32Array(n);
    this.inq = new Uint8Array(n);
    this.ox = -level.halfX;
    this.oz = -level.halfZ;
    for (let j = 0; j < this.h; j++)
      for (let i = 0; i < this.w; i++) {
        const p = { x: this.ox + (i + 0.5) * NAV, z: this.oz + (j + 0.5) * NAV };
        const edge = Math.abs(p.x) > level.halfX - radius || Math.abs(p.z) > level.halfZ - radius;
        this.open[j * this.w + i] = !edge && !level.push(p, 0, radius, 1.7, 0.3) ? 1 : 0;
      }
    this.reach();
  }
  private readonly ox: number;
  private readonly oz: number;

  /** Ne garde que la plus grande zone d'un seul tenant : on n'apparaît jamais dans un recoin fermé. */
  private reach(): void {
    const label = new Int32Array(this.open.length);
    let best = 0;
    let size = 0;
    let id = 0;
    for (let s = 0; s < this.open.length; s++) {
      if (!this.open[s] || label[s]) continue;
      id++;
      let head = 0;
      let tail = 0;
      this.queue[tail++] = s;
      label[s] = id;
      while (head < tail) {
        const c = this.queue[head++]!;
        for (const [dx, dz] of DIRS.slice(0, 4)) {
          const q = this.step(c, dx, dz);
          if (q >= 0 && !label[q]) { label[q] = id; this.queue[tail++] = q; }
        }
      }
      if (tail > size) { size = tail; best = id; }
    }
    for (let s = 0; s < this.open.length; s++) if (label[s] !== best) this.open[s] = 0;
  }

  private step(c: number, dx: number, dz: number): number {
    const i = (c % this.w) + dx;
    const j = Math.floor(c / this.w) + dz;
    if (i < 0 || j < 0 || i >= this.w || j >= this.h) return -1;
    const q = j * this.w + i;
    if (!this.open[q]) return -1;
    if (dx && dz && (!this.open[c + dx] || !this.open[c + dz * this.w])) return -1;
    return q;
  }

  cell(x: number, z: number): number {
    const i = Math.max(0, Math.min(this.w - 1, Math.floor((x - this.ox) / NAV)));
    const j = Math.max(0, Math.min(this.h - 1, Math.floor((z - this.oz) / NAV)));
    return j * this.w + i;
  }
  center(c: number): { x: number; z: number } {
    return { x: this.ox + ((c % this.w) + 0.5) * NAV, z: this.oz + (Math.floor(c / this.w) + 0.5) * NAV };
  }

  /** Case libre la plus proche d'un point. */
  nearest(x: number, z: number): number {
    const c = this.cell(x, z);
    if (this.open[c]) return c;
    let best = -1;
    let bd = Infinity;
    const ci = c % this.w;
    const cj = Math.floor(c / this.w);
    for (let r = 1; r < 14 && best < 0; r++)
      for (let j = Math.max(0, cj - r); j <= Math.min(this.h - 1, cj + r); j++)
        for (let i = Math.max(0, ci - r); i <= Math.min(this.w - 1, ci + r); i++) {
          const q = j * this.w + i;
          if (!this.open[q]) continue;
          const d = (i - ci) ** 2 + (j - cj) ** 2;
          if (d < bd) { bd = d; best = q; }
        }
    return best < 0 ? c : best;
  }

  flood(x: number, z: number): void {
    this.dist.fill(Infinity);
    this.inq.fill(0);
    const n = this.queue.length;
    const s = this.nearest(x, z);
    let head = 0;
    let count = 1;
    this.queue[0] = s;
    this.dist[s] = 0;
    while (count > 0) {
      const c = this.queue[head]!;
      head = (head + 1) % n;
      count--;
      this.inq[c] = 0;
      const d = this.dist[c]!;
      for (const [dx, dz, w] of DIRS) {
        const q = this.step(c, dx, dz);
        if (q < 0 || d + w >= this.dist[q]! - 1e-4) continue;
        this.dist[q] = d + w;
        if (!this.inq[q] && count < n) {
          this.inq[q] = 1;
          this.queue[(head + count) % n] = q;
          count++;
        }
      }
    }
  }

  /** Direction à suivre pour rejoindre le joueur. */
  dir(x: number, z: number, out: { x: number; z: number }): number {
    let c = this.cell(x, z);
    if (!this.open[c]) {
      c = this.nearest(x, z);
      const p = this.center(c);
      const l = Math.hypot(p.x - x, p.z - z) || 1;
      out.x = (p.x - x) / l;
      out.z = (p.z - z) / l;
      return this.dist[c]! * NAV;
    }
    let bx = 0;
    let bz = 0;
    const d = this.dist[c]!;
    for (const [dx, dz, w] of DIRS) {
      const q = this.step(c, dx, dz);
      if (q < 0) continue;
      const g = (d - this.dist[q]!) / w;
      if (g > 0 && Number.isFinite(g)) { bx += (dx / w) * g * g; bz += (dz / w) * g * g; }
    }
    const l = Math.hypot(bx, bz);
    out.x = l ? bx / l : 0;
    out.z = l ? bz / l : 0;
    return d * NAV;
  }
}
