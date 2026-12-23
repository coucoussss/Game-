import type { GlyphId } from "../core/glyphs";

export type PassiveId =
  | "power" | "haste" | "boots" | "magnet" | "vitality" | "regen" | "multibolt" | "rapid"
  | "focus" | "echo" | "crit" | "armor";

export type FusionId =
  | "thunderlance" | "infernoring" | "firestorm" | "absolutezero"
  | "cometspear" | "supernova" | "guardianheart" | "meteorrain";

export interface PassiveDef {
  readonly id: PassiveId;
  readonly max: number;
  readonly weight: number;
}

export const PASSIVES: Record<PassiveId, PassiveDef> = {
  power: { id: "power", max: 5, weight: 10 },
  haste: { id: "haste", max: 5, weight: 9 },
  boots: { id: "boots", max: 3, weight: 7 },
  magnet: { id: "magnet", max: 3, weight: 6 },
  vitality: { id: "vitality", max: 4, weight: 7 },
  regen: { id: "regen", max: 3, weight: 6 },
  multibolt: { id: "multibolt", max: 4, weight: 9 },
  rapid: { id: "rapid", max: 4, weight: 9 },
  focus: { id: "focus", max: 3, weight: 6 },
  echo: { id: "echo", max: 3, weight: 6 },
  crit: { id: "crit", max: 4, weight: 8 },
  armor: { id: "armor", max: 3, weight: 6 },
};

export const PASSIVE_IDS = Object.keys(PASSIVES) as PassiveId[];

/** Une fusion apparaît quand ses deux sorts ont atteint le niveau requis. */
export const FUSION_LEVEL = 3;
export const FUSIONS: Record<FusionId, readonly [GlyphId, GlyphId]> = {
  thunderlance: ["line", "zigzag"],
  infernoring: ["circle", "triangle"],
  firestorm: ["spiral", "triangle"],
  absolutezero: ["vee", "zigzag"],
  cometspear: ["line", "vee"],
  supernova: ["star", "spiral"],
  guardianheart: ["heart", "circle"],
  meteorrain: ["star", "triangle"],
};
export const FUSION_IDS = Object.keys(FUSIONS) as FusionId[];

/** Carte proposée au joueur lors d'une montée de niveau. */
export type Card =
  | { readonly kind: "learn"; readonly glyph: GlyphId }
  | { readonly kind: "spell"; readonly glyph: GlyphId; readonly level: number }
  | { readonly kind: "passive"; readonly passive: PassiveId; readonly level: number }
  | { readonly kind: "fusion"; readonly fusion: FusionId }
  | { readonly kind: "heal" }
  | { readonly kind: "ink" };
