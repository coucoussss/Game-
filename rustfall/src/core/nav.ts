import type { Door, Level } from "./collide";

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
    this.came = new Int32Array(n);
    this.mark = new Int32Array(n);
    this.cost = new Float32Array(n);
    this.inq = new Uint8Array(n);
    this.shut = new Uint8Array(n);
    const was = level.doors.map((d) => d.box.on);
    for (const d of level.doors) d.box.on = false;
    this.ox = -level.halfX;
    this.oz = -level.halfZ;
    for (let j = 0; j < this.h; j++)
      for (let i = 0; i < this.w; i++) {
        const p = { x: this.ox + (i + 0.5) * NAV, z: this.oz + (j + 0.5) * NAV };
        const edge = Math.abs(p.x) > level.halfX - radius || Math.abs(p.z) > level.halfZ - radius;
        this.open[j * this.w + i] = !edge && !level.push(p, 0, radius, 1.7, 0.3) ? 1 : 0;
      }
    level.doors.forEach((d, i) => { d.box.on = was[i]!; });
    this.reach();
  }
  /** Cases barrées par une porte verrouillée. */
  private readonly shut: Uint8Array;
  lock(doors: readonly Door[]): void {
    this.shut.fill(0);
    for (const d of doors) if (d.locked) {
      const b = d.box; const r = b.r + 0.6;
      for (let x = b.x - r; x <= b.x + r; x += NAV / 2) for (let z = b.z - r; z <= b.z + r; z += NAV / 2) {
        const dx = x - b.x; const dz = z - b.z;
        if (Math.abs(dx * b.c - dz * b.s) < b.hx + 0.3 && Math.abs(dx * b.s + dz * b.c) < b.hz + 0.4) this.shut[this.cell(x, z)] = 1;
      }
    }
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
    if (!this.open[q] || this.shut[q]) return -1;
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

  private readonly came: Int32Array;
  private readonly mark: Int32Array;
  private turn = 0;
  /** Chemin court entre deux points (A*), redressé en quelques étapes. */
  path(x0: number, z0: number, x1: number, z1: number): { x: number; z: number }[] {
    const a = this.nearest(x0, z0); const b = this.nearest(x1, z1); const st = ++this.turn; const g = this.cost;
    const bi = b % this.w; const bj = Math.floor(b / this.w);
    const guess = (c: number): number => { const i = Math.abs((c % this.w) - bi); const j = Math.abs(Math.floor(c / this.w) - bj); return Math.max(i, j) + 0.42 * Math.min(i, j); };
    // Tas binaire : [priorité, case].
    const heap: [number, number][] = [[guess(a), a]];
    this.mark[a] = st; g[a] = 0; this.came[a] = -1; let found = false; let guard = 9000;
    while (heap.length && guard-- > 0) {
      const top = heap[0]!; const last = heap.pop()!;
      if (heap.length) { let i = 0; for (;;) { let k = 2 * i + 1; if (k >= heap.length) break; if (k + 1 < heap.length && heap[k + 1]![0] < heap[k]![0]) k++; if (heap[k]![0] >= last[0]) break; heap[i] = heap[k]!; i = k; } heap[i] = last; }
      const c = top[1];
      if (c === b) { found = true; break; }
      if (top[0] > g[c]! + guess(c) + 1e-3) continue;
      for (const [dx, dz, w] of DIRS) {
        const q = this.step(c, dx, dz);
        if (q < 0) continue;
        const n = g[c]! + w;
        if (this.mark[q] === st && n >= g[q]! - 1e-4) continue;
        this.mark[q] = st; g[q] = n; this.came[q] = c;
        const e: [number, number] = [n + guess(q), q]; let i = heap.push(e) - 1;
        while (i > 0) { const k = (i - 1) >> 1; if (heap[k]![0] <= e[0]) break; heap[i] = heap[k]!; i = k; }
        heap[i] = e;
      }
    }
    if (!found) return [];
    const cells: number[] = []; for (let c = b; c >= 0; c = this.came[c]!) cells.push(c);
    cells.reverse();
    const out: { x: number; z: number }[] = []; let i = 0;
    while (i < cells.length - 1) { let k = Math.min(cells.length - 1, i + 14); while (k > i + 1 && !this.line(cells[i]!, cells[k]!)) k--; out.push(this.center(cells[k]!)); i = k; }
    return out;
  }
  private readonly cost: Float32Array;
  /** Ligne droite praticable entre deux cases. */
  private line(a: number, b: number): boolean {
    const x0 = a % this.w; const y0 = Math.floor(a / this.w); const x1 = b % this.w; const y1 = Math.floor(b / this.w); const n = Math.max(Math.abs(x1 - x0), Math.abs(y1 - y0)) * 2;
    for (let k = 0; k <= n; k++) { const x = x0 + ((x1 - x0) * k) / n; const y = y0 + ((y1 - y0) * k) / n; if (!this.open[Math.floor(y) * this.w + Math.floor(x)] || !this.open[Math.ceil(y) * this.w + Math.ceil(x)]) return false; }
    return true;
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
