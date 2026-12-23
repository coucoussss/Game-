/**
 * Reconnaissance des glyphes d'un seul trait.
 *
 * Base : l'algorithme « $1 Unistroke » dans sa variante Protractor (rotation optimale en forme close),
 * enrichi de deux choses que $1 fait mal :
 *  - les formes fermées sont comparées depuis n'importe quel point de départ et dans les deux sens ;
 *  - des indices géométriques (rectitude, fermeture, rotation totale, angles vifs) départagent
 *    les formes voisines (cercle / spirale, triangle / cercle, V / zigzag).
 */
import { GLYPHS, IDEAL, VARIANTS, pathLength, resample, type GlyphId, type Pt } from "./glyphs";

const N = 48;

export interface Recognition {
  glyph: GlyphId;
  /** Ressemblance avec le modèle, de 0 à 1. */
  score: number;
  /** Précision ressentie par le joueur, de 0 à 1 (1 = tracé presque parfait). */
  accuracy: number;
}

export interface Features {
  /** Distance entre les extrémités / longueur du tracé. */
  straightness: number;
  /** Distance entre les extrémités / diagonale de la boîte. */
  gap: number;
  /** Rotation totale signée, en tours. */
  turns: number;
  /** Rotation totale absolue, en tours. */
  absTurns: number;
  /** Nombre d'angles vifs. */
  corners: number;
  /** Écart maximal à la corde / longueur de la corde. */
  bow: number;
  /** Profondeur du plus grand creux sous l'enveloppe convexe / diagonale : le signe distinctif du cœur. */
  dent: number;
}

interface Template {
  glyph: GlyphId;
  vec: Float64Array;
}

const CLOSED: ReadonlySet<GlyphId> = new Set(["circle", "triangle", "heart", "star"]);

function vectorize(points: readonly Pt[]): Float64Array {
  let cx = 0;
  let cy = 0;
  for (const p of points) {
    cx += p.x;
    cy += p.y;
  }
  cx /= points.length;
  cy /= points.length;
  const v = new Float64Array(points.length * 2);
  let mag = 0;
  points.forEach((p, i) => {
    v[i * 2] = p.x - cx;
    v[i * 2 + 1] = p.y - cy;
    mag += (p.x - cx) ** 2 + (p.y - cy) ** 2;
  });
  mag = Math.sqrt(mag) || 1;
  for (let i = 0; i < v.length; i++) v[i]! /= mag;
  return v;
}

function buildTemplates(): Template[] {
  const out: Template[] = [];
  for (const glyph of GLYPHS) {
    for (const variant of VARIANTS[glyph]) {
      const starts: Pt[][] = [];
      if (CLOSED.has(glyph)) {
        const ring = resample(variant, 49).slice(0, 48);
        const step = glyph === "circle" ? 48 : 3;
        for (let s = 0; s < 48; s += step) {
          const r = [...ring.slice(s), ...ring.slice(0, s)];
          starts.push([...r, r[0]!]);
        }
      } else {
        starts.push([...variant]);
      }
      for (const s of starts) {
        out.push({ glyph, vec: vectorize(resample(s, N)) });
        out.push({ glyph, vec: vectorize(resample([...s].reverse(), N)) });
      }
    }
  }
  return out;
}

const TEMPLATES = buildTemplates();

/** Similarité cosinus après la meilleure rotation (Protractor). */
function similarity(a: Float64Array, b: Float64Array): number {
  let dot = 0;
  let cross = 0;
  for (let i = 0; i < a.length; i += 2) {
    dot += a[i]! * b[i]! + a[i + 1]! * b[i + 1]!;
    cross += a[i]! * b[i + 1]! - a[i + 1]! * b[i]!;
  }
  return Math.min(1, Math.hypot(dot, cross));
}

function smooth(points: readonly Pt[], passes: number): Pt[] {
  let p = points.map((q) => ({ ...q }));
  for (let k = 0; k < passes; k++) {
    p = p.map((q, i) => {
      const a = p[i - 1];
      const b = p[i + 1];
      return a && b ? { x: (a.x + 2 * q.x + b.x) / 4, y: (a.y + 2 * q.y + b.y) / 4 } : q;
    });
  }
  return p;
}

/** Simplification de Douglas-Peucker : les sommets restants sont les angles du tracé. */
function simplify(points: readonly Pt[], eps: number): Pt[] {
  if (points.length < 3) return [...points];
  const a = points[0]!;
  const b = points[points.length - 1]!;
  const len = Math.hypot(b.x - a.x, b.y - a.y);
  let best = 0;
  let at = 0;
  for (let i = 1; i < points.length - 1; i++) {
    const p = points[i]!;
    const d =
      len < 1e-6
        ? Math.hypot(p.x - a.x, p.y - a.y)
        : Math.abs((b.x - a.x) * (a.y - p.y) - (a.x - p.x) * (b.y - a.y)) / len;
    if (d > best) {
      best = d;
      at = i;
    }
  }
  if (best <= eps) return [a, b];
  return [...simplify(points.slice(0, at + 1), eps).slice(0, -1), ...simplify(points.slice(at), eps)];
}

/** Plus grande distance entre un point du tracé et son enveloppe convexe. */
function dentDepth(points: readonly Pt[]): number {
  const sorted = [...points].sort((a, b) => a.x - b.x || a.y - b.y);
  const cross = (o: Pt, a: Pt, b: Pt): number => (a.x - o.x) * (b.y - o.y) - (a.y - o.y) * (b.x - o.x);
  const half = (list: readonly Pt[]): Pt[] => {
    const h: Pt[] = [];
    for (const p of list) {
      while (h.length >= 2 && cross(h[h.length - 2]!, h[h.length - 1]!, p) <= 0) h.pop();
      h.push(p);
    }
    h.pop();
    return h;
  };
  const hull = [...half(sorted), ...half(sorted.reverse())];
  let worst = 0;
  for (const p of points) {
    let d = Infinity;
    for (let i = 0; i < hull.length; i++) {
      const a = hull[i]!;
      const b = hull[(i + 1) % hull.length]!;
      const l = Math.hypot(b.x - a.x, b.y - a.y);
      if (l > 0) d = Math.min(d, Math.abs(cross(a, b, p)) / l);
    }
    if (d < Infinity) worst = Math.max(worst, d);
  }
  return worst;
}

export function features(points: readonly Pt[]): Features {
  const p = smooth(resample(points, 64), 2);
  const len = pathLength(p) || 1;
  const a = p[0]!;
  const b = p[p.length - 1]!;
  const ends = Math.hypot(b.x - a.x, b.y - a.y);
  let minX = Infinity;
  let maxX = -Infinity;
  let minY = Infinity;
  let maxY = -Infinity;
  let bow = 0;
  for (const q of p) {
    minX = Math.min(minX, q.x);
    maxX = Math.max(maxX, q.x);
    minY = Math.min(minY, q.y);
    maxY = Math.max(maxY, q.y);
    if (ends > 0) bow = Math.max(bow, Math.abs((b.x - a.x) * (a.y - q.y) - (a.x - q.x) * (b.y - a.y)) / ends);
  }
  const diag = Math.hypot(maxX - minX, maxY - minY) || 1;
  let turns = 0;
  let absTurns = 0;
  for (let i = 4; i < p.length - 2; i += 2) {
    const u = p[i - 2]!;
    const v = p[i]!;
    const w = p[i + 2] ?? p[p.length - 1]!;
    const t = Math.atan2(
      (v.x - u.x) * (w.y - v.y) - (v.y - u.y) * (w.x - v.x),
      (v.x - u.x) * (w.x - v.x) + (v.y - u.y) * (w.y - v.y),
    );
    turns += t;
    absTurns += Math.abs(t);
  }
  const poly = simplify(p, diag * 0.085);
  let corners = 0;
  for (let i = 1; i < poly.length - 1; i++) {
    const u = poly[i - 1]!;
    const v = poly[i]!;
    const w = poly[i + 1]!;
    const t = Math.abs(
      Math.atan2(
        (v.x - u.x) * (w.y - v.y) - (v.y - u.y) * (w.x - v.x),
        (v.x - u.x) * (w.x - v.x) + (v.y - u.y) * (w.y - v.y),
      ),
    );
    if (t > 0.6) corners++;
  }
  return {
    straightness: ends / len,
    gap: ends / diag,
    turns: turns / (Math.PI * 2),
    absTurns: absTurns / (Math.PI * 2),
    corners,
    bow: ends > 0 ? bow / ends : 1,
    dent: dentDepth(p) / diag,
  };
}

/** Étire la forme pour ramener son grand axe et son petit axe à la même longueur. */
function squareUp(points: readonly Pt[]): Pt[] {
  let cx = 0;
  let cy = 0;
  for (const p of points) {
    cx += p.x / points.length;
    cy += p.y / points.length;
  }
  let xx = 0;
  let yy = 0;
  let xy = 0;
  for (const p of points) {
    xx += (p.x - cx) ** 2;
    yy += (p.y - cy) ** 2;
    xy += (p.x - cx) * (p.y - cy);
  }
  const ang = 0.5 * Math.atan2(2 * xy, xx - yy);
  const c = Math.cos(ang);
  const s = Math.sin(ang);
  let u2 = 0;
  let v2 = 0;
  const rot = points.map((p) => {
    const u = (p.x - cx) * c + (p.y - cy) * s;
    const v = -(p.x - cx) * s + (p.y - cy) * c;
    u2 += u * u;
    v2 += v * v;
    return { x: u, y: v };
  });
  // L'étirement est borné : une forme vraiment plate ne doit pas devenir un cercle.
  const k = Math.min(1.9, Math.sqrt(u2 / (v2 || 1e-9)));
  return rot.map((p) => ({ x: p.x * c - p.y * k * s, y: p.x * s + p.y * k * c }));
}

/** Pénalité de vraisemblance d'un glyphe au vu des indices géométriques (0 = plausible). */
function penalty(glyph: GlyphId, f: Features): number {
  const turns = Math.abs(f.turns);
  let p = 0;
  const over = (v: number, max: number, w: number): void => {
    if (v > max) p += (v - max) * w;
  };
  const under = (v: number, min: number, w: number): void => {
    if (v < min) p += (min - v) * w;
  };
  switch (glyph) {
    case "line":
      under(f.straightness, 0.93, 3);
      over(f.bow, 0.12, 2);
      break;
    case "circle":
      over(f.gap, 0.4, 0.8);
      over(turns, 1.25, 0.6);
      under(turns, 0.68, 0.8);
      over(f.absTurns - turns, 0.25, 0.5);
      over(f.dent, 0.065, 1.5);
      break;
    case "triangle":
      over(f.gap, 0.4, 0.8);
      over(turns, 1.12, 0.8);
      over(f.absTurns - turns, 0.25, 0.5);
      over(f.dent, 0.065, 1.5);
      break;
    case "heart":
      over(f.gap, 0.45, 0.8);
      under(f.dent, 0.075, 1.5);
      break;
    case "star":
      over(f.gap, 0.55, 0.6);
      under(f.absTurns, 1.35, 0.8);
      under(f.corners, 4, 0.08);
      break;
    case "spiral":
      under(turns, 1.2, 0.7);
      break;
    case "vee":
      over(f.corners, 1, 0.12);
      over(f.straightness, 0.9, 3);
      under(f.gap, 0.25, 0.8);
      over(Math.abs(turns - f.absTurns), 0.12, 0.7);
      break;
    case "zigzag":
      under(f.corners, 2, 0.12);
      over(turns, 0.4, 0.5);
      under(f.gap, 0.4, 0.5);
      break;
  }
  return p;
}

/** Écart au modèle (norme du résidu) : en dessous du premier, précision 1 ; au-dessus du second, précision 0. */
const RESIDUAL: Record<GlyphId, readonly [number, number]> = {
  line: [0.02, 0.2],
  circle: [0.07, 0.36],
  zigzag: [0.1, 0.42],
  triangle: [0.09, 0.4],
  vee: [0.08, 0.38],
  spiral: [0.16, 0.6],
  heart: [0.1, 0.38],
  star: [0.2, 0.6],
};

export const MIN_STROKE = 28;

/** Reconnaît un tracé parmi les glyphes disponibles. Renvoie null si rien ne ressemble assez. */
export function recognize(raw: readonly Pt[], allowed: readonly GlyphId[] = GLYPHS): Recognition | null {
  if (raw.length < 2 || pathLength(raw) < MIN_STROKE) return null;
  const f = features(raw);
  const base = smooth(resample(raw, N), 1);
  const plain = vectorize(resample(base, N));
  const square = vectorize(resample(squareUp(base), N));
  const best = new Map<GlyphId, number>();
  for (const t of TEMPLATES) {
    if (!allowed.includes(t.glyph)) continue;
    let s = similarity(plain, t.vec);
    // Un joueur écrase souvent ses formes : la version redressée compte aussi, avec un léger malus.
    if (t.glyph !== "line" && t.glyph !== "vee") s = Math.max(s, similarity(square, t.vec) - 0.012);
    if (s > (best.get(t.glyph) ?? 0)) best.set(t.glyph, s);
  }
  let win: GlyphId | null = null;
  let winScore = -Infinity;
  for (const [g, s] of best) {
    const v = s - penalty(g, f);
    if (v > winScore) {
      winScore = v;
      win = g;
    }
  }
  if (!win || winScore < 0.62) return null;
  const [clean, messy] = RESIDUAL[win];
  const residual = Math.sqrt(Math.max(0, 1 - best.get(win)! ** 2));
  const accuracy = Math.max(0, Math.min(1, (messy - residual) / (messy - clean)));
  return { glyph: win, score: winScore, accuracy };
}

/**
 * Pose le tracé idéal d'un glyphe par-dessus le trait du joueur (même centre, même taille, même orientation),
 * avec des points appariés un à un : le trait peut ainsi se métamorphoser en glyphe parfait.
 */
export function fitIdeal(raw: readonly Pt[], glyph: GlyphId, n = 64): { from: Pt[]; to: Pt[] } {
  const from = resample(smooth(resample(raw, n), 1), n);
  let cx = 0;
  let cy = 0;
  for (const p of from) {
    cx += p.x / n;
    cy += p.y / n;
  }
  const base = IDEAL[glyph];
  const candidates: Pt[][] = [];
  if (CLOSED.has(glyph)) {
    const ring = resample(base, n + 1).slice(0, n);
    for (let s = 0; s < n; s += 2) candidates.push([...ring.slice(s), ...ring.slice(0, s), ring[s]!]);
  } else candidates.push([...base]);
  let best: Pt[] = from;
  let bestErr = Infinity;
  for (const c of candidates)
    for (const pts of [c, [...c].reverse()]) {
      const q = resample(pts, n);
      let mx = 0;
      let my = 0;
      for (const p of q) {
        mx += p.x / n;
        my += p.y / n;
      }
      let dot = 0;
      let cross = 0;
      let norm = 0;
      q.forEach((p, i) => {
        const x = p.x - mx;
        const y = p.y - my;
        const u = from[i]!.x - cx;
        const v = from[i]!.y - cy;
        dot += x * u + y * v;
        cross += x * v - y * u;
        norm += x * x + y * y;
      });
      const a = dot / norm;
      const b = cross / norm;
      const fit = q.map((p) => ({ x: cx + (p.x - mx) * a - (p.y - my) * b, y: cy + (p.x - mx) * b + (p.y - my) * a }));
      let err = 0;
      fit.forEach((p, i) => (err += (p.x - from[i]!.x) ** 2 + (p.y - from[i]!.y) ** 2));
      if (err < bestErr) {
        bestErr = err;
        best = fit;
      }
    }
  return { from, to: best };
}
