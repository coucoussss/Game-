/** Les huit glyphes du jeu et leur tracé idéal (coordonnées écran : y vers le bas, dans [-1, 1]). */
export interface Pt {
  x: number;
  y: number;
}

export type GlyphId = "line" | "circle" | "zigzag" | "triangle" | "vee" | "spiral" | "heart" | "star";

export const GLYPHS: readonly GlyphId[] = ["line", "circle", "zigzag", "triangle", "vee", "spiral", "heart", "star"];
export const STARTING_GLYPHS: readonly GlyphId[] = ["line", "circle", "zigzag", "triangle"];

const TAU = Math.PI * 2;

export function polyline(points: readonly Pt[], n: number): Pt[] {
  return resample(points, n);
}

/** Rééchantillonne une polyligne en n points régulièrement espacés. */
export function resample(points: readonly Pt[], n: number): Pt[] {
  const total = pathLength(points);
  if (points.length === 0) return [];
  if (total === 0) return Array.from({ length: n }, () => ({ ...points[0]! }));
  const step = total / (n - 1);
  const out: Pt[] = [{ ...points[0]! }];
  let need = step;
  for (let i = 1; i < points.length; i++) {
    const a = points[i - 1]!;
    const b = points[i]!;
    const d = Math.hypot(b.x - a.x, b.y - a.y);
    if (d === 0) continue;
    let used = 0;
    while (d - used >= need && out.length < n) {
      used += need;
      const t = used / d;
      out.push({ x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t });
      need = step;
    }
    need -= d - used;
  }
  while (out.length < n) out.push({ ...points[points.length - 1]! });
  return out;
}

export function pathLength(points: readonly Pt[]): number {
  let total = 0;
  for (let i = 1; i < points.length; i++)
    total += Math.hypot(points[i]!.x - points[i - 1]!.x, points[i]!.y - points[i - 1]!.y);
  return total;
}

function curve(n: number, f: (t: number) => Pt): Pt[] {
  return Array.from({ length: n + 1 }, (_, i) => f(i / n));
}

function heart(): Pt[] {
  return curve(64, (t) => {
    const a = t * TAU;
    return {
      x: (16 * Math.sin(a) ** 3) / 17,
      y: -(13 * Math.cos(a) - 5 * Math.cos(2 * a) - 2 * Math.cos(3 * a) - Math.cos(4 * a)) / 17,
    };
  });
}

function star(): Pt[] {
  return Array.from({ length: 6 }, (_, i) => {
    const a = -Math.PI / 2 + Math.PI + 0.2 * Math.PI + (i * 2 * TAU) / 5;
    return { x: Math.cos(a), y: Math.sin(a) };
  });
}

const spiral = (turns: number): Pt[] =>
  curve(72, (t) => {
    const a = -Math.PI / 2 + t * TAU * turns;
    const r = 0.08 + 0.92 * t;
    return { x: Math.cos(a) * r, y: Math.sin(a) * r };
  });

const zig = (corners: number, amp: number): Pt[] =>
  Array.from({ length: corners + 2 }, (_, i) => ({
    x: i % 2 === 0 ? -amp : amp,
    y: -1 + (2 * i) / (corners + 1),
  }));

/** Tracé de référence, affiché dans l'interface et vers lequel se métamorphose le trait du joueur. */
export const IDEAL: Record<GlyphId, readonly Pt[]> = {
  line: [
    { x: -0.9, y: 0.45 },
    { x: 0.9, y: -0.45 },
  ],
  circle: curve(48, (t) => ({ x: Math.sin(t * TAU) * 0.95, y: -Math.cos(t * TAU) * 0.95 })),
  zigzag: [
    { x: 0.35, y: -1 },
    { x: -0.5, y: 0.12 },
    { x: 0.5, y: -0.12 },
    { x: -0.35, y: 1 },
  ],
  triangle: [
    { x: 0, y: -0.95 },
    { x: 0.95, y: 0.75 },
    { x: -0.95, y: 0.75 },
    { x: 0, y: -0.95 },
  ],
  vee: [
    { x: -0.8, y: -0.8 },
    { x: 0, y: 0.8 },
    { x: 0.8, y: -0.8 },
  ],
  spiral: spiral(2.1),
  heart: heart(),
  star: star(),
};

/** Variantes servant à la reconnaissance : formes ouvertes, proportions et amplitudes différentes. */
export const VARIANTS: Record<GlyphId, readonly (readonly Pt[])[]> = {
  line: [IDEAL.line],
  circle: [IDEAL.circle],
  zigzag: [
    IDEAL.zigzag,
    zig(2, 0.45),
    zig(2, 0.8),
    zig(3, 0.35),
    zig(3, 0.6),
    zig(4, 0.35),
    zig(4, 0.6),
    zig(5, 0.35),
    [
      { x: -0.8, y: -0.8 },
      { x: 0.8, y: -0.8 },
      { x: -0.8, y: 0.8 },
      { x: 0.8, y: 0.8 },
    ],
  ],
  triangle: [
    IDEAL.triangle,
    [
      { x: 0, y: -1 },
      { x: 0.65, y: 0.8 },
      { x: -0.65, y: 0.8 },
      { x: 0, y: -1 },
    ],
    [
      { x: 0, y: -0.6 },
      { x: 1, y: 0.6 },
      { x: -1, y: 0.6 },
      { x: 0, y: -0.6 },
    ],
  ],
  vee: [
    IDEAL.vee,
    [
      { x: -1, y: -0.5 },
      { x: 0, y: 0.5 },
      { x: 1, y: -0.5 },
    ],
    [
      { x: -0.45, y: -1 },
      { x: 0, y: 1 },
      { x: 0.45, y: -1 },
    ],
  ],
  spiral: [spiral(1.6), spiral(2.1), spiral(2.8)],
  heart: [
    IDEAL.heart,
    [
      { x: 0, y: 1 },
      { x: -0.9, y: 0.05 },
      { x: -0.98, y: -0.5 },
      { x: -0.6, y: -0.85 },
      { x: -0.2, y: -0.75 },
      { x: 0, y: -0.35 },
      { x: 0.2, y: -0.75 },
      { x: 0.6, y: -0.85 },
      { x: 0.98, y: -0.5 },
      { x: 0.9, y: 0.05 },
      { x: 0, y: 1 },
    ],
  ],
  star: [IDEAL.star],
};
