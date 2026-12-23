import type { EnemyId } from "./enemies";

export type StageId = "meadow" | "ember" | "library";

/** Présence d'un monstre dans la partie : à partir de quelle minute, jusqu'à quand, et avec quel poids. */
export interface RosterEntry {
  readonly enemy: EnemyId;
  readonly from: number;
  readonly to: number;
  readonly weight: number;
}

export interface StageDef {
  readonly id: StageId;
  readonly boss: EnemyId;
  readonly hpScale: number;
  readonly damageScale: number;
  readonly inkScale: number;
  readonly roster: readonly RosterEntry[];
}

export const STAGES: Record<StageId, StageDef> = {
  meadow: {
    id: "meadow", boss: "inkking", hpScale: 1, damageScale: 1, inkScale: 1,
    roster: [
      { enemy: "blot", from: 0, to: 99, weight: 10 },
      { enemy: "skitter", from: 0.7, to: 99, weight: 5 },
      { enemy: "wisp", from: 1.7, to: 99, weight: 4 },
      { enemy: "brute", from: 2.4, to: 99, weight: 1.3 },
      { enemy: "spitter", from: 3, to: 99, weight: 1.6 },
      { enemy: "splitter", from: 3.8, to: 99, weight: 2 },
      { enemy: "bomber", from: 4.6, to: 99, weight: 1.6 },
      { enemy: "shell", from: 5.4, to: 99, weight: 2 },
    ],
  },
  ember: {
    id: "ember", boss: "cinder", hpScale: 1.5, damageScale: 1.25, inkScale: 1.5,
    roster: [
      { enemy: "skitter", from: 0, to: 99, weight: 8 },
      { enemy: "blot", from: 0, to: 4, weight: 6 },
      { enemy: "bomber", from: 0.8, to: 99, weight: 2.4 },
      { enemy: "shell", from: 1.5, to: 99, weight: 3 },
      { enemy: "lancer", from: 2.2, to: 99, weight: 1.8 },
      { enemy: "splitter", from: 3, to: 99, weight: 2.6 },
      { enemy: "brute", from: 3.4, to: 99, weight: 1.6 },
      { enemy: "spitter", from: 4.4, to: 99, weight: 1.8 },
    ],
  },
  library: {
    id: "library", boss: "tome", hpScale: 2.1, damageScale: 1.5, inkScale: 2.1,
    roster: [
      { enemy: "wisp", from: 0, to: 99, weight: 6 },
      { enemy: "mite", from: 0, to: 99, weight: 7 },
      { enemy: "blot", from: 0, to: 3, weight: 5 },
      { enemy: "spitter", from: 0.8, to: 99, weight: 2 },
      { enemy: "lancer", from: 1.6, to: 99, weight: 2.2 },
      { enemy: "splitter", from: 2.4, to: 99, weight: 2.4 },
      { enemy: "shell", from: 3, to: 99, weight: 2.4 },
      { enemy: "bomber", from: 3.6, to: 99, weight: 2 },
      { enemy: "brute", from: 4, to: 99, weight: 2 },
    ],
  },
};

export const STAGE_IDS = Object.keys(STAGES) as StageId[];

/** Durée avant l'arrivée du boss, en secondes. */
export const BOSS_TIME = 420;
