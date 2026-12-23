import { describe, expect, it } from "vitest";
import { GLYPHS, IDEAL, STARTING_GLYPHS, VARIANTS, resample, type GlyphId, type Pt } from "./glyphs";
import { recognize } from "./recognizer";
import { Rng } from "./rng";

/** Simule la main d'un joueur : proportions, rotation, tremblement lent, angles arrondis, trait trop court ou trop long. */
export function sloppy(glyph: GlyphId, rng: Rng, mess: number): Pt[] {
  const variant = rng.pick(VARIANTS[glyph]);
  let pts = resample(variant, 60);
  const closed = glyph === "circle" || glyph === "triangle" || glyph === "heart" || glyph === "star";
  if (closed) {
    const s = glyph === "circle" ? rng.int(59) : 0;
    const ring = pts.slice(0, 59);
    const r = [...ring.slice(s), ...ring.slice(0, s)];
    const over = Math.round(rng.range(-6, 6) * mess);
    pts = over >= 0 ? [...r, ...r.slice(0, over + 1)] : r.slice(0, r.length + over);
  }
  if (rng.chance(0.5)) pts.reverse();
  const rot = rng.range(-0.45, 0.45) * mess + (glyph === "line" || glyph === "vee" ? rng.range(0, 6.28) : 0);
  const sx = 1 + rng.range(-0.28, 0.28) * mess;
  const size = rng.range(35, 220);
  const f1 = rng.range(0.6, 1.8);
  const f2 = rng.range(0.6, 1.8);
  const p1 = rng.range(0, 6.28);
  const p2 = rng.range(0, 6.28);
  const wob = 0.085 * mess;
  // Cadence : une souris rapide ne donne que quelques points.
  const count = rng.int(40) + 14;
  const out = resample(pts, 60).map((p, i) => {
    const t = i / 59;
    const x = p.x * sx + Math.sin(t * 6.28 * f1 + p1) * wob;
    const y = p.y / sx + Math.sin(t * 6.28 * f2 + p2) * wob;
    return {
      x: 400 + size * (x * Math.cos(rot) - y * Math.sin(rot)) + rng.range(-1.5, 1.5) * mess,
      y: 300 + size * (x * Math.sin(rot) + y * Math.cos(rot)) + rng.range(-1.5, 1.5) * mess,
    };
  });
  for (let k = 0; k < 2; k++)
    for (let i = 1; i < out.length - 1; i++) {
      out[i] = {
        x: (out[i - 1]!.x + out[i]!.x + out[i + 1]!.x) / 3,
        y: (out[i - 1]!.y + out[i]!.y + out[i + 1]!.y) / 3,
      };
    }
  return resample(out, count);
}

function rate(allowed: readonly GlyphId[], mess: number, n: number): { total: number; detail: string; min: number } {
  const rng = new Rng(7);
  let good = 0;
  let min = 1;
  const lines: string[] = [];
  for (const g of allowed) {
    let ok = 0;
    const wrong: Record<string, number> = {};
    for (let i = 0; i < n; i++) {
      const r = recognize(sloppy(g, rng, mess), allowed);
      if (r?.glyph === g) ok++;
      else wrong[r?.glyph ?? "rien"] = (wrong[r?.glyph ?? "rien"] ?? 0) + 1;
    }
    good += ok;
    min = Math.min(min, ok / n);
    lines.push(`${g} ${((100 * ok) / n).toFixed(1)} % ${JSON.stringify(wrong)}`);
  }
  return { total: good / (n * allowed.length), detail: lines.join("\n"), min };
}

describe("reconnaissance des glyphes", () => {
  it("reconnaît chaque tracé idéal avec une précision quasi parfaite", () => {
    for (const g of GLYPHS) {
      const r = recognize(IDEAL[g].map((p) => ({ x: p.x * 100, y: p.y * 100 })));
      expect(r?.glyph, g).toBe(g);
      expect(r!.accuracy, g).toBeGreaterThan(0.95);
    }
  });

  it("ignore un clic ou un trait minuscule", () => {
    expect(recognize([{ x: 1, y: 1 }])).toBeNull();
    expect(recognize([{ x: 1, y: 1 }, { x: 9, y: 9 }])).toBeNull();
  });

  it("reconnaît ≥ 98 % des tracés courants et ≥ 95 % des tracés bâclés (4 glyphes)", () => {
    const normal = rate(STARTING_GLYPHS, 0.6, 500);
    const messy = rate(STARTING_GLYPHS, 1, 500);
    console.log("4 glyphes, courant\n" + normal.detail + "\n4 glyphes, bâclé\n" + messy.detail);
    expect(normal.total).toBeGreaterThan(0.98);
    expect(messy.total).toBeGreaterThan(0.95);
  });

  it("reconnaît ≥ 97 % des tracés courants et ≥ 95 % des tracés bâclés (8 glyphes)", () => {
    const normal = rate(GLYPHS, 0.6, 500);
    const messy = rate(GLYPHS, 1, 500);
    console.log("8 glyphes, courant\n" + normal.detail + "\n8 glyphes, bâclé\n" + messy.detail);
    expect(normal.total).toBeGreaterThan(0.97);
    expect(messy.total).toBeGreaterThan(0.95);
    expect(messy.min).toBeGreaterThan(0.88);
  });

  it("récompense la précision : un tracé propre vaut mieux qu'un tracé bâclé", () => {
    const mean = (mess: number): number => {
      const rng = new Rng(3);
      let s = 0;
      for (let i = 0; i < 200; i++) s += recognize(sloppy(rng.pick(GLYPHS), rng, mess))?.accuracy ?? 0;
      return s / 200;
    };
    for (const g of GLYPHS)
      console.log(
        g,
        [0.15, 0.4, 0.7, 1]
          .map((m) => {
            const rng = new Rng(5);
            const v = Array.from({ length: 150 }, () => recognize(sloppy(g, rng, m), [g])?.accuracy ?? 0).sort((a, b) => a - b);
            return `${v[30]!.toFixed(2)}/${v[75]!.toFixed(2)}/${v[120]!.toFixed(2)}`;
          })
          .join("  "),
      );
    const clean = mean(0.15);
    const messy = mean(1);
    console.log("précision moyenne", clean.toFixed(2), messy.toFixed(2));
    expect(clean).toBeGreaterThan(messy + 0.2);
  });
});
