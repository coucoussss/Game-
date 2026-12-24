import type { EnemyId } from "./enemies";

/** Campagne : chaque mission enchaîne des objectifs sur une carte. Les lieux sont des repères nommés, posés avec le décor (`spots` du JSON de la carte). */
export type MapId = "depot" | "town" | "quarry" | "bunker";
export type MoodId = "dusk" | "night" | "storm" | "dawn" | "noon" | "ember" | "under" | "alert";
export type UseKind = "data" | "bomb" | "power" | "antenna";
interface Base {
  /** Renforts envoyés quand l'objectif commence. */
  readonly send?: readonly EnemyId[];
  /** Portes verrouillées ouvertes quand l'objectif est rempli. */
  readonly opens?: readonly string[];
  /** Choix d'une amélioration une fois l'objectif rempli. */
  readonly perk?: boolean;
}
export type Objective =
  | (Base & { readonly k: "clear" })
  | (Base & { readonly k: "rescue"; readonly at: readonly string[] })
  | (Base & { readonly k: "use"; readonly what: UseKind; readonly at: readonly string[]; readonly time: number })
  | (Base & { readonly k: "hold"; readonly at: string; readonly r: number; readonly time: number; readonly pool: readonly EnemyId[] })
  | (Base & { readonly k: "boss"; readonly at: string })
  | (Base & { readonly k: "exit"; readonly at: string; readonly limit?: number });
export interface Guard { readonly at: string; readonly team: readonly EnemyId[]; /** Repères parcourus en boucle. */ readonly route?: readonly string[] }
export interface MissionDef {
  readonly id: string; readonly map: MapId; readonly mood: MoodId;
  readonly start: string; readonly goals: readonly Objective[]; readonly guards: readonly Guard[];
  readonly caches: readonly string[];
  /** Temps visé pour la troisième étoile, en secondes. */
  readonly par: number;
}
const T = "trooper"; const R = "runner"; const E = "elite"; const H = "heavy"; const D = "drone";
export const MISSIONS: readonly MissionDef[] = [
  { id: "contact", map: "depot", mood: "dusk", start: "gate", par: 240, caches: ["loft", "alley", "office"],
    goals: [{ k: "clear", perk: true }, { k: "exit", at: "gate" }],
    guards: [{ at: "yard", team: [T, T], route: ["yard", "alley"] }, { at: "hangar", team: [T, T, R] }, { at: "loft", team: [T, R], route: ["loft", "yard"] }, { at: "office", team: [T, T] }, { at: "alley", team: [T, R] }] },
  { id: "streets", map: "town", mood: "dawn", start: "south", par: 330, caches: ["cafe", "flat", "garage"],
    goals: [{ k: "use", what: "antenna", at: ["cafe"], time: 3, send: [], perk: true }, { k: "clear", send: [R, R, T], perk: true }, { k: "exit", at: "north" }],
    guards: [{ at: "plaza", team: [T, T], route: ["plaza", "market"] }, { at: "market", team: [T, R] }, { at: "cafe", team: [T, T] }, { at: "garage", team: [T, R, R] }, { at: "court", team: [T, T], route: ["court", "plaza"] }, { at: "north", team: [T, D] }] },
  { id: "hostages", map: "town", mood: "ember", start: "west", par: 380, caches: ["school", "court", "market"],
    goals: [{ k: "rescue", at: ["flat", "school"], perk: true }, { k: "exit", at: "south", send: [R, R, T, T, D] }],
    guards: [{ at: "flat", team: [T, T] }, { at: "school", team: [T, T, R] }, { at: "plaza", team: [T, T, D], route: ["plaza", "north"] }, { at: "market", team: [T, R], route: ["market", "south"] }, { at: "court", team: [T, E] }] },
  { id: "sabotage", map: "quarry", mood: "noon", start: "road", par: 400, caches: ["cave", "ridge", "shed"],
    goals: [{ k: "use", what: "bomb", at: ["tanks", "crusher", "camp"], time: 2.2, perk: true }, { k: "exit", at: "road", send: [T, T, R, R, D, D] }],
    guards: [{ at: "tanks", team: [T, T, R] }, { at: "crusher", team: [T, T, E] }, { at: "camp", team: [T, T, D] }, { at: "cave", team: [R, R] }, { at: "ridge", team: [T, D], route: ["ridge", "camp"] }, { at: "bridge", team: [T, T], route: ["bridge", "tanks"] }] },
  { id: "blackbox", map: "depot", mood: "night", start: "back", par: 400, caches: ["loft", "gate", "hangar"],
    goals: [{ k: "use", what: "data", at: ["office"], time: 3.5, perk: true }, { k: "hold", at: "office", r: 9, time: 60, pool: [T, R, T, R, D], perk: true }, { k: "exit", at: "gate" }],
    guards: [{ at: "yard", team: [T, T, H], route: ["yard", "alley"] }, { at: "hangar", team: [T, E, R] }, { at: "office", team: [T, T] }, { at: "alley", team: [R, R, T] }] },
  { id: "descent", map: "bunker", mood: "under", start: "lift", par: 430, caches: ["store", "cells", "lab"],
    goals: [{ k: "use", what: "power", at: ["power"], time: 3, opens: ["blast"], perk: true }, { k: "clear", send: [T, R, R], perk: true }, { k: "exit", at: "lift" }],
    guards: [{ at: "hall", team: [T, T], route: ["hall", "store"] }, { at: "store", team: [T, R] }, { at: "power", team: [T, T, E] }, { at: "lab", team: [T, T, R] }, { at: "servers", team: [T, E], route: ["servers", "lab"] }, { at: "core", team: [H, T, T] }] },
  { id: "nest", map: "quarry", mood: "ember", start: "bridge", par: 460, caches: ["shed", "tanks", "cave"],
    goals: [{ k: "clear", perk: true }, { k: "boss", at: "crusher" }],
    guards: [{ at: "crusher", team: [T, T, H] }, { at: "camp", team: [T, E, E], route: ["camp", "crusher"] }, { at: "cave", team: [R, R, R] }, { at: "ridge", team: [T, T, D] }, { at: "tanks", team: [T, R, D] }] },
  { id: "subjects", map: "bunker", mood: "alert", start: "lift", par: 450, caches: ["store", "servers", "power"],
    goals: [{ k: "use", what: "power", at: ["servers"], time: 3, opens: ["cellA", "blast"], perk: true }, { k: "rescue", at: ["cells", "cells2", "lab"], perk: true }, { k: "exit", at: "lift", send: [T, T, R, R, E, E] }],
    guards: [{ at: "hall", team: [T, T, R] }, { at: "servers", team: [T, E] }, { at: "cells", team: [T, T, E] }, { at: "lab", team: [T, T, R], route: ["lab", "hall"] }, { at: "store", team: [R, R] }, { at: "core", team: [H, E] }] },
  { id: "curfew", map: "town", mood: "night", start: "north", par: 480, caches: ["garage", "school", "flat"],
    goals: [{ k: "use", what: "data", at: ["garage", "school"], time: 3, perk: true }, { k: "use", what: "antenna", at: ["plaza"], time: 2.5 }, { k: "hold", at: "plaza", r: 11, time: 75, pool: [T, R, E, R, D, T], perk: true }, { k: "exit", at: "west" }],
    guards: [{ at: "plaza", team: [E, T, H] }, { at: "garage", team: [T, T, R] }, { at: "school", team: [T, E, R] }, { at: "market", team: [T, D, D], route: ["market", "plaza"] }, { at: "court", team: [T, E], route: ["court", "north"] }] },
  { id: "ambush", map: "depot", mood: "storm", start: "gate", par: 520, caches: ["office", "alley", "back"],
    goals: [{ k: "use", what: "bomb", at: ["yard", "hangar"], time: 2.2, perk: true }, { k: "hold", at: "loft", r: 10, time: 60, pool: [E, R, T, R, D, H], perk: true }, { k: "boss", at: "yard" }],
    guards: [{ at: "yard", team: [E, E, T] }, { at: "hangar", team: [H, T, T] }, { at: "loft", team: [E, D] }, { at: "alley", team: [R, R, R] }, { at: "back", team: [T, E] }] },
  { id: "convoy", map: "quarry", mood: "night", start: "road", par: 520, caches: ["ridge", "camp", "crusher"],
    goals: [{ k: "rescue", at: ["cave", "shed"], perk: true }, { k: "use", what: "bomb", at: ["bridge"], time: 2.2, send: [E, R, R, T] }, { k: "exit", at: "road", limit: 100, send: [R, R, E, D, D] }],
    guards: [{ at: "cave", team: [E, E, R] }, { at: "shed", team: [T, T, H] }, { at: "tanks", team: [T, D, D] }, { at: "camp", team: [E, T, T], route: ["camp", "tanks"] }, { at: "crusher", team: [E, R, R] }, { at: "ridge", team: [E, T] }] },
  { id: "heart", map: "bunker", mood: "alert", start: "lift", par: 600, caches: ["cells", "lab", "store"],
    goals: [{ k: "use", what: "power", at: ["power"], time: 3, opens: ["blast"], perk: true }, { k: "use", what: "bomb", at: ["core", "servers", "lab"], time: 2.2, perk: true }, { k: "boss", at: "core", perk: true }, { k: "exit", at: "lift", limit: 90, send: [R, R, R, E] }],
    guards: [{ at: "hall", team: [E, T] }, { at: "store", team: [R, R, R] }, { at: "power", team: [E, T, T] }, { at: "lab", team: [E, T] }, { at: "servers", team: [E, T] }, { at: "core", team: [H, E] }, { at: "cells", team: [T, R] }] },
];
export const missionById = (id: string): MissionDef | undefined => MISSIONS.find((m) => m.id === id);
/** Rang de difficulté (1 = première mission) ; en « vétéran », tout monte de huit crans. */
export const tierOf = (index: number, hard: boolean): number => 1 + index * 0.75 + (hard ? 8 : 0);
/** Survie : cartes ouvertes au fil de la campagne, avec leur ambiance. */
export const ARENAS: readonly { readonly map: MapId; readonly mood: MoodId; readonly from: number }[] = [
  { map: "depot", mood: "dusk", from: 0 }, { map: "town", mood: "dawn", from: 2 }, { map: "quarry", mood: "noon", from: 4 }, { map: "bunker", mood: "under", from: 6 },
];
