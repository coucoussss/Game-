import type { GlyphId } from "../core/glyphs";
import type { MageId } from "../core/types";

export interface MageDef {
  readonly id: MageId;
  readonly cost: number;
  /** Glyphe favori : il démarre au niveau 2 et fait 20 % de dégâts en plus. */
  readonly favourite: GlyphId;
  readonly hp: number;
  readonly speed: number;
  readonly hat: number;
  readonly robe: number;
  readonly trim: number;
  readonly hair: number;
}

export const MAGES: Record<MageId, MageDef> = {
  quill: { id: "quill", cost: 0, favourite: "line", hp: 100, speed: 4.7, hat: 0x5a49d8, robe: 0x6a5cf0, trim: 0xffd76a, hair: 0xf2e6ff },
  ember: { id: "ember", cost: 400, favourite: "triangle", hp: 120, speed: 4.4, hat: 0xc8382e, robe: 0xe0523a, trim: 0xffc24a, hair: 0x3a1d1a },
  volt: { id: "volt", cost: 900, favourite: "zigzag", hp: 80, speed: 5.4, hat: 0x1f7f9c, robe: 0x2aa3b8, trim: 0xf7ff7a, hair: 0xffe08a },
  luna: { id: "luna", cost: 1600, favourite: "circle", hp: 105, speed: 4.7, hat: 0xe9e4ff, robe: 0xb9aef2, trim: 0x7af0ff, hair: 0x4a3a86 },
};
export const MAGE_IDS = Object.keys(MAGES) as MageId[];
