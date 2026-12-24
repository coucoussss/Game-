import type { MapId, MoodId } from "./missions";

/** Poids des décors en Ko (barre de progression). */
export const MAP_VERSION: Record<`${MapId}.glb`, number> = { "depot.glb": 10586, "town.glb": 12794, "quarry.glb": 6438, "bunker.glb": 3803 };
/** Pour chaque carte : sonde de reflets, cadrage du menu (position, lacet) et ambiance par défaut. */
export const MAPS: Record<MapId, { probe: readonly [number, number, number]; menu: readonly [number, number, number]; mood: MoodId; indoor: boolean }> = {
  depot: { probe: [5, 1.9, -3], menu: [8, 10, 1.05], mood: "dusk", indoor: false },
  town: { probe: [3.4, 2.2, -0.6], menu: [-2, -5, 1.75], mood: "dawn", indoor: false },
  quarry: { probe: [6, 2.4, -5.6], menu: [2, 3, -0.9], mood: "noon", indoor: false },
  bunker: { probe: [-4.4, 1.7, 0], menu: [6, 0.4, 1.571], mood: "under", indoor: true },
};
