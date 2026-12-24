export type EnemyId = "trooper" | "runner" | "heavy" | "elite" | "drone" | "boss";
export interface EnemyDef {
  readonly id: EnemyId;
  readonly hp: number;
  readonly speed: number;
  readonly radius: number;
  /** Taille totale ; la tête est à `headY`, de rayon `headR`. */
  readonly height: number;
  readonly headY: number;
  readonly headR: number;
  readonly damage: number;
  /** Rafale : nombre de tirs, cadence, vitesse des projectiles, dispersion ; 0 tir = corps à corps. */
  readonly burst: number;
  readonly rate: number;
  readonly bullet: number;
  readonly spread: number;
  readonly pause: number;
  readonly near: number;
  readonly far: number;
  readonly scrap: number;
  readonly score: number;
  readonly weight: number;
}
export const ENEMIES: Record<EnemyId, EnemyDef> = {
  trooper: { id: "trooper", hp: 100, speed: 3.1, radius: 0.36, height: 1.8, headY: 1.62, headR: 0.2, damage: 8, burst: 3, rate: 7, bullet: 30, spread: 0.035, pause: 1.7, near: 6, far: 20, scrap: 6, score: 100, weight: 1 },
  runner: { id: "runner", hp: 62, speed: 5.6, radius: 0.34, height: 1.7, headY: 1.5, headR: 0.21, damage: 17, burst: 0, rate: 1.1, bullet: 0, spread: 0, pause: 0.9, near: 1.7, far: 1.9, scrap: 5, score: 90, weight: 0.8 },
  elite: { id: "elite", hp: 210, speed: 3.6, radius: 0.38, height: 1.95, headY: 1.78, headR: 0.18, damage: 13, burst: 5, rate: 9, bullet: 36, spread: 0.028, pause: 1.5, near: 9, far: 26, scrap: 14, score: 220, weight: 1.4 },
  heavy: { id: "heavy", hp: 620, speed: 1.75, radius: 0.62, height: 2.6, headY: 2.32, headR: 0.28, damage: 9, burst: 16, rate: 11, bullet: 27, spread: 0.06, pause: 2.2, near: 5, far: 22, scrap: 32, score: 450, weight: 4 },
  drone: { id: "drone", hp: 58, speed: 4.4, radius: 0.42, height: 0.8, headY: 0, headR: 0, damage: 7, burst: 2, rate: 5, bullet: 26, spread: 0.03, pause: 1.6, near: 8, far: 18, scrap: 7, score: 130, weight: 0.7 },
  boss: { id: "boss", hp: 7200, speed: 2.1, radius: 1.15, height: 4.7, headY: 4.15, headR: 0.5, damage: 13, burst: 26, rate: 13, bullet: 26, spread: 0.075, pause: 2.4, near: 8, far: 30, scrap: 220, score: 5000, weight: 40 },
};
/** Robot disponible à partir de cette vague, avec son poids de tirage. */
export const ROSTER: readonly (readonly [EnemyId, number, number])[] = [["trooper", 1, 10], ["runner", 2, 6], ["drone", 3, 4], ["elite", 5, 3.5], ["heavy", 4, 1.1]];
