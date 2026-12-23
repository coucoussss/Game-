import type { GlyphId } from "../core/glyphs";
import type { MetaBonuses, ModifierId } from "../core/types";

export type PageId = keyof MetaBonuses;

/** Page du grimoire : amélioration permanente achetée avec de l'encre. */
export interface PageDef {
  readonly id: PageId;
  readonly max: number;
  readonly cost: number;
  readonly growth: number;
}

export const PAGES: readonly PageDef[] = [
  { id: "power", max: 10, cost: 50, growth: 1.42 },
  { id: "hp", max: 8, cost: 40, growth: 1.42 },
  { id: "haste", max: 6, cost: 70, growth: 1.5 },
  { id: "regen", max: 4, cost: 60, growth: 1.7 },
  { id: "armor", max: 4, cost: 80, growth: 1.7 },
  { id: "speed", max: 4, cost: 60, growth: 1.65 },
  { id: "magnet", max: 4, cost: 40, growth: 1.6 },
  { id: "wisdom", max: 5, cost: 70, growth: 1.6 },
  { id: "greed", max: 5, cost: 90, growth: 1.6 },
  { id: "rerolls", max: 3, cost: 120, growth: 2 },
  { id: "revives", max: 1, cost: 600, growth: 1 },
];

export const pageCost = (p: PageDef, level: number): number => Math.round((p.cost * p.growth ** level) / 5) * 5;

/** Glyphes avancés : débloqués par des exploits, puis proposés dans les cartes pendant la partie. */
export interface GlyphUnlock {
  readonly glyph: GlyphId;
  readonly stat: "kills" | "seals" | "bosses";
  readonly goal: number;
}
export const GLYPH_UNLOCKS: readonly GlyphUnlock[] = [
  { glyph: "spiral", stat: "kills", goal: 1500 },
  { glyph: "heart", stat: "seals", goal: 12 },
  { glyph: "star", stat: "bosses", goal: 1 },
];

export type TotalKey = "kills" | "seals" | "bosses" | "runs" | "casts" | "perfects" | "elites" | "minutes" | "daily" | "fusions" | "bestTime" | "bestLevel" | "bestFlow" | "tier";

export interface AchievementDef {
  readonly id: string;
  readonly stat: TotalKey;
  readonly goal: number;
  readonly ink: number;
}

export const ACHIEVEMENTS: readonly AchievementDef[] = [
  { id: "kills1", stat: "kills", goal: 500, ink: 40 },
  { id: "kills2", stat: "kills", goal: 5000, ink: 120 },
  { id: "kills3", stat: "kills", goal: 50000, ink: 500 },
  { id: "perfects1", stat: "perfects", goal: 10, ink: 40 },
  { id: "perfects2", stat: "perfects", goal: 150, ink: 150 },
  { id: "perfects3", stat: "perfects", goal: 1000, ink: 400 },
  { id: "seals1", stat: "seals", goal: 5, ink: 40 },
  { id: "seals2", stat: "seals", goal: 60, ink: 150 },
  { id: "bosses1", stat: "bosses", goal: 1, ink: 150 },
  { id: "bosses2", stat: "bosses", goal: 10, ink: 400 },
  { id: "time1", stat: "bestTime", goal: 180, ink: 40 },
  { id: "time2", stat: "bestTime", goal: 420, ink: 100 },
  { id: "time3", stat: "bestTime", goal: 720, ink: 250 },
  { id: "flow1", stat: "bestFlow", goal: 5, ink: 50 },
  { id: "fusion1", stat: "fusions", goal: 1, ink: 80 },
  { id: "fusion2", stat: "fusions", goal: 15, ink: 250 },
  { id: "daily1", stat: "daily", goal: 1, ink: 60 },
  { id: "daily2", stat: "daily", goal: 7, ink: 300 },
  { id: "level1", stat: "bestLevel", goal: 20, ink: 60 },
  { id: "tier1", stat: "tier", goal: 3, ink: 300 },
];

export type QuestStat = "kills" | "casts" | "perfects" | "seals" | "elites" | "minutes" | "line" | "circle" | "zigzag" | "triangle";
export interface QuestDef {
  readonly stat: QuestStat;
  readonly goal: number;
  readonly ink: number;
}
export const QUESTS: readonly QuestDef[] = [
  { stat: "kills", goal: 800, ink: 50 },
  { stat: "kills", goal: 2000, ink: 80 },
  { stat: "casts", goal: 60, ink: 50 },
  { stat: "perfects", goal: 12, ink: 60 },
  { stat: "perfects", goal: 25, ink: 80 },
  { stat: "seals", goal: 4, ink: 60 },
  { stat: "elites", goal: 4, ink: 60 },
  { stat: "minutes", goal: 8, ink: 50 },
  { stat: "line", goal: 25, ink: 50 },
  { stat: "circle", goal: 8, ink: 50 },
  { stat: "zigzag", goal: 20, ink: 50 },
  { stat: "triangle", goal: 18, ink: 50 },
];

export const MODIFIERS: readonly ModifierId[] = ["swarm", "glass", "swift", "giants", "drought", "sealed", "bounty"];
export const MAX_TIER = 5;
