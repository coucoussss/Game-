/** Collisions contre le décor : boîtes orientées autour de la verticale, rangées dans une grille. */
export interface Hit { t: number; nx: number; ny: number; nz: number }
/** [cx, cy, cz, demi-x, demi-y, demi-z, lacet] */
export type BoxTuple = readonly number[];

export interface Box { on: boolean; x: number; y0: number; y1: number; z: number; hx: number; hz: number; c: number; s: number; r: number; id: number }

/** Porte coulissante : sa boîte ne compte que fermée. `open` va de 0 à 1. */
export interface DoorDef { id: string; box: BoxTuple; locked?: boolean; slide: readonly [number, number, number] }
export interface Door { id: string; box: Box; locked: boolean; start: boolean; open: number; want: boolean; slide: readonly [number, number, number] }

const CELL = 4;
const key = (i: number, j: number): number => (i + 512) * 1024 + (j + 512);

export class Level {
  readonly boxes: Box[];
  private readonly grid = new Map<number, Box[]>();
  private stamp = 0;
  private readonly seen: Int32Array;

  readonly doors: Door[];

  constructor(solid: readonly BoxTuple[], readonly halfX: number, readonly halfZ: number, doors: readonly DoorDef[] = []) {
    const boxes = [...solid, ...doors.map((d) => d.box)];
    this.boxes = boxes.map((b, id) => {
      // Blender tourne autour de Z (haut) ; une fois Z→-Z, le même lacet reste un lacet positif autour de Y.
      const a = b[6]!;
      return { on: true, x: b[0]!, y0: b[1]! - b[4]!, y1: b[1]! + b[4]!, z: b[2]!, hx: b[3]!, hz: b[5]!, c: Math.cos(a), s: Math.sin(a), r: Math.hypot(b[3]!, b[5]!), id };
    });
    this.seen = new Int32Array(this.boxes.length);
    this.doors = doors.map((d, i) => ({ id: d.id, box: this.boxes[solid.length + i]!, locked: !!d.locked, start: !!d.locked, open: 0, want: false, slide: d.slide }));
    for (const b of this.boxes) {
      const ex = Math.abs(b.c) * b.hx + Math.abs(b.s) * b.hz;
      const ez = Math.abs(b.s) * b.hx + Math.abs(b.c) * b.hz;
      for (let i = Math.floor((b.x - ex) / CELL); i <= Math.floor((b.x + ex) / CELL); i++)
        for (let j = Math.floor((b.z - ez) / CELL); j <= Math.floor((b.z + ez) / CELL); j++) {
          const k = key(i, j);
          const l = this.grid.get(k);
          if (l) l.push(b);
          else this.grid.set(k, [b]);
        }
    }
  }

  /** Remet les portes dans leur état de départ ; `free` les déverrouille toutes. */
  resetDoors(free: boolean): void { for (const d of this.doors) { d.locked = d.start && !free; d.open = 0; d.want = false; d.box.on = true; } }

  private *near(x: number, z: number, r: number): Generator<Box> {
    const st = ++this.stamp;
    for (let i = Math.floor((x - r) / CELL); i <= Math.floor((x + r) / CELL); i++)
      for (let j = Math.floor((z - r) / CELL); j <= Math.floor((z + r) / CELL); j++)
        for (const b of this.grid.get(key(i, j)) ?? []) {
          if (this.seen[b.id] === st || !b.on) continue;
          this.seen[b.id] = st;
          yield b;
        }
  }

  /** Hauteur du sol sous un disque, sans dépasser `max` (les objets plus hauts sont des murs). */
  floor(x: number, z: number, r: number, max: number): number {
    let h = 0;
    for (const b of this.near(x, z, r)) {
      if (b.y1 > max || b.y1 <= h) continue;
      const dx = x - b.x;
      const dz = z - b.z;
      const lx = Math.abs(dx * b.c - dz * b.s);
      const lz = Math.abs(dx * b.s + dz * b.c);
      if (lx < b.hx + r * 0.6 && lz < b.hz + r * 0.6) h = b.y1;
    }
    return h;
  }

  /** Repousse un cylindre vertical hors des murs. `y` = pieds, `step` = marche franchissable. */
  push(p: { x: number; z: number }, y: number, r: number, height: number, step: number): boolean {
    let touched = false;
    for (let pass = 0; pass < 3; pass++) {
      let moved = false;
      for (const b of this.near(p.x, p.z, r)) {
        if (b.y1 <= y + step || b.y0 >= y + height) continue;
        const dx = p.x - b.x;
        const dz = p.z - b.z;
        const lx = dx * b.c - dz * b.s;
        const lz = dx * b.s + dz * b.c;
        const qx = Math.max(-b.hx, Math.min(b.hx, lx));
        const qz = Math.max(-b.hz, Math.min(b.hz, lz));
        let ox = lx - qx;
        let oz = lz - qz;
        const d2 = ox * ox + oz * oz;
        if (d2 >= r * r) continue;
        if (d2 > 1e-9) {
          const d = Math.sqrt(d2);
          const k = (r - d) / d;
          ox *= k;
          oz *= k;
        } else {
          // Centre à l'intérieur : on sort par la face la plus proche.
          const px = b.hx - Math.abs(lx);
          const pz = b.hz - Math.abs(lz);
          if (px < pz) { ox = Math.sign(lx || 1) * (px + r); oz = 0; }
          else { oz = Math.sign(lz || 1) * (pz + r); ox = 0; }
        }
        p.x += ox * b.c + oz * b.s;
        p.z += -ox * b.s + oz * b.c;
        moved = touched = true;
      }
      if (!moved) break;
    }
    return touched;
  }

  /** Sort un petit point (rayon r) du décor ou du sol ; `n` reçoit la normale. Vrai s'il y a eu contact. */
  pushPoint(p: { x: number; y: number; z: number; nx: number; ny: number; nz: number }, r: number): boolean {
    let hit = false;
    for (const b of this.near(p.x, p.z, r)) {
      if (p.y - r >= b.y1 || p.y + r <= b.y0) continue;
      const dx = p.x - b.x; const dz = p.z - b.z; const lx = dx * b.c - dz * b.s; const lz = dx * b.s + dz * b.c;
      const ox = b.hx + r - Math.abs(lx); const oz = b.hz + r - Math.abs(lz); if (ox <= 0 || oz <= 0) continue;
      const up = b.y1 + r - p.y; const down = p.y + r - b.y0; hit = true;
      if (up <= ox && up <= oz && up <= down) { p.y += up; p.nx = 0; p.ny = 1; p.nz = 0; continue; }
      if (down < ox && down < oz && b.y0 > r * 2) { p.y -= down; p.nx = 0; p.ny = -1; p.nz = 0; continue; }
      const sx = ox < oz ? Math.sign(lx || 1) : 0; const sz = ox < oz ? 0 : Math.sign(lz || 1); const k = ox < oz ? ox : oz;
      p.nx = sx * b.c + sz * b.s; p.ny = 0; p.nz = -sx * b.s + sz * b.c; p.x += p.nx * k; p.z += p.nz * k;
    }
    const ex = this.halfX - r; const ez = this.halfZ - r;
    if (Math.abs(p.x) > ex) { p.nx = -Math.sign(p.x); p.ny = p.nz = 0; p.x = Math.sign(p.x) * ex; hit = true; }
    if (Math.abs(p.z) > ez) { p.nz = -Math.sign(p.z); p.ny = p.nx = 0; p.z = Math.sign(p.z) * ez; hit = true; }
    if (p.y < r) { p.y = r; p.nx = p.nz = 0; p.ny = 1; hit = true; }
    return hit;
  }

  /** Premier obstacle le long d'un rayon (direction unitaire). Le sol y = 0 compte. */
  ray(ox: number, oy: number, oz: number, dx: number, dy: number, dz: number, max: number): Hit | null {
    let best = max;
    let hit: Hit | null = null;
    if (dy < -1e-6) {
      const t = -oy / dy;
      if (t >= 0 && t < best) { best = t; hit = { t, nx: 0, ny: 1, nz: 0 }; }
    }
    for (const b of this.boxes) {
      if (!b.on) continue;
      // Rejet rapide par le cercle englobant.
      const rx = b.x - ox;
      const rz = b.z - oz;
      const along = rx * dx + rz * dz;
      const flat = dx * dx + dz * dz;
      if (along < 0 && rx * rx + rz * rz > b.r * b.r) continue;
      const cross = rx * dz - rz * dx;
      if (cross * cross > b.r * b.r * flat + 1e-9) continue;
      const lox = -rx * b.c + rz * b.s;
      const loz = -rx * b.s - rz * b.c;
      const ldx = dx * b.c - dz * b.s;
      const ldz = dx * b.s + dz * b.c;
      let t0 = 0;
      let t1 = best;
      let axis = -1;
      const slab = (o: number, d: number, lo: number, hi: number, a: number): boolean => {
        if (Math.abs(d) < 1e-9) return o >= lo && o <= hi;
        let a0 = (lo - o) / d;
        let a1 = (hi - o) / d;
        if (a0 > a1) [a0, a1] = [a1, a0];
        if (a0 > t0) { t0 = a0; axis = a; }
        if (a1 < t1) t1 = a1;
        return t0 <= t1;
      };
      if (!slab(lox, ldx, -b.hx, b.hx, 0) || !slab(oy, dy, b.y0, b.y1, 1) || !slab(loz, ldz, -b.hz, b.hz, 2)) continue;
      if (axis < 0 || t0 >= best) continue;
      best = t0;
      const n = axis === 0 ? -Math.sign(ldx) : axis === 2 ? -Math.sign(ldz) : 0;
      hit = axis === 1
        ? { t: t0, nx: 0, ny: -Math.sign(dy), nz: 0 }
        : axis === 0 ? { t: t0, nx: n * b.c, ny: 0, nz: -n * b.s } : { t: t0, nx: n * b.s, ny: 0, nz: n * b.c };
    }
    return hit;
  }

  /** Vue dégagée entre deux points ? */
  clear(ax: number, ay: number, az: number, bx: number, by: number, bz: number): boolean {
    const dx = bx - ax;
    const dy = by - ay;
    const dz = bz - az;
    const d = Math.hypot(dx, dy, dz);
    return d < 1e-4 || this.ray(ax, ay, az, dx / d, dy / d, dz / d, d - 0.02) === null;
  }
}
