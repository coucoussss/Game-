import type { GlyphId } from "../core/glyphs";

export type Element = "arcane" | "ward" | "storm" | "fire" | "frost" | "void" | "life" | "star";

export interface SpellDef {
  readonly id: GlyphId;
  readonly element: Element;
  readonly color: number;
  /** Temps de recharge aux cinq niveaux, en secondes. */
  readonly cooldown: readonly number[];
  /** Dégâts de base aux cinq niveaux. */
  readonly damage: readonly number[];
}

export const SPELLS: Record<GlyphId, SpellDef> = {
  line: { id: "line", element: "arcane", color: 0xffd76a, cooldown: [1.5, 1.4, 1.3, 1.15, 1], damage: [34, 46, 60, 78, 100] },
  circle: { id: "circle", element: "ward", color: 0x6af0ff, cooldown: [9, 8.4, 7.8, 7.2, 6.5], damage: [22, 34, 48, 66, 90] },
  zigzag: { id: "zigzag", element: "storm", color: 0xb79bff, cooldown: [3.6, 3.4, 3.1, 2.8, 2.5], damage: [30, 40, 52, 68, 88] },
  triangle: { id: "triangle", element: "fire", color: 0xff8a3c, cooldown: [4.6, 4.3, 4, 3.6, 3.2], damage: [32, 44, 58, 76, 98] },
  vee: { id: "vee", element: "frost", color: 0x9fd8ff, cooldown: [5.2, 4.8, 4.4, 4, 3.5], damage: [26, 36, 48, 62, 80] },
  spiral: { id: "spiral", element: "void", color: 0xe06bff, cooldown: [10, 9.3, 8.6, 7.9, 7], damage: [16, 22, 30, 40, 52] },
  heart: { id: "heart", element: "life", color: 0xff7fa8, cooldown: [20, 18.5, 17, 15.5, 14], damage: [20, 30, 42, 58, 78] },
  star: { id: "star", element: "star", color: 0xfff3b0, cooldown: [15, 14, 13, 12, 10.5], damage: [40, 52, 66, 84, 108] },
};

export const MAX_SPELL_LEVEL = 5;
