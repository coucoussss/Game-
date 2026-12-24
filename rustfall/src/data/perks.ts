export type PerkId = "damage" | "rate" | "mag" | "reload" | "head" | "health" | "regen" | "speed" | "pierce" | "blast" | "vamp" | "grenade" | "scrap" | "crit" | "shock" | "armor";
export interface PerkDef { readonly id: PerkId; readonly max: number; readonly rare: boolean }
export const PERKS: readonly PerkDef[] = [
  { id: "damage", max: 5, rare: false }, { id: "rate", max: 4, rare: false }, { id: "mag", max: 3, rare: false }, { id: "reload", max: 3, rare: false },
  { id: "head", max: 3, rare: false }, { id: "health", max: 4, rare: false }, { id: "regen", max: 3, rare: false }, { id: "speed", max: 3, rare: false },
  { id: "armor", max: 3, rare: false }, { id: "scrap", max: 3, rare: false }, { id: "grenade", max: 3, rare: false }, { id: "crit", max: 4, rare: false },
  { id: "pierce", max: 2, rare: true }, { id: "blast", max: 3, rare: true }, { id: "vamp", max: 3, rare: true }, { id: "shock", max: 3, rare: true },
];
