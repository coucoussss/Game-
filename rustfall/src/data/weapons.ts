export type WeaponId = "ak" | "m4" | "uzi" | "pdw" | "shotgun" | "vss" | "sniper" | "pistol" | "usp" | "revolver" | "deagle";
export interface WeaponDef {
  readonly id: WeaponId;
  readonly slot: "main" | "side";
  readonly cost: number;
  readonly damage: number;
  readonly head: number;
  readonly pellets: number;
  /** Tirs par seconde. */
  readonly rate: number;
  readonly auto: boolean;
  readonly mag: number;
  readonly reload: number;
  /** Dispersion en radians : à la hanche et en visée. */
  readonly hip: number;
  readonly aim: number;
  /** Recul de la caméra par tir : vertical et horizontal, en radians. */
  readonly kick: readonly [number, number];
  readonly range: number;
  readonly zoom: number;
  readonly scope: boolean;
  readonly push: number;
  /** Nombre de robots traversés par une balle. */
  readonly pierce: number;
  readonly move: number;
  /** Portée du bruit, en mètres ; chargeurs de réserve (négatif = illimité) ; cartouches glissées une à une. */
  readonly loud: number;
  readonly reserve: number;
  readonly shells?: boolean;
  /** Silencieux intégré : ni flamme ni alerte lointaine. */
  readonly quiet?: boolean;
}
export const WEAPONS: Record<WeaponId, WeaponDef> = {
  ak: { id: "ak", slot: "main", cost: 0, damage: 26, head: 2.1, pellets: 1, rate: 10, auto: true, mag: 30, reload: 2.1, hip: 0.021, aim: 0.0035, kick: [0.0105, 0.0042], range: 90, zoom: 1.35, scope: false, push: 1, pierce: 1, move: 0.95, loud: 34, reserve: 5 },
  uzi: { id: "uzi", slot: "main", cost: 700, damage: 17, head: 1.9, pellets: 1, rate: 15, auto: true, mag: 32, reload: 1.75, hip: 0.024, aim: 0.0065, kick: [0.0072, 0.0052], range: 55, zoom: 1.25, scope: false, push: 0.6, pierce: 1, move: 1.08, loud: 9, reserve: 6, quiet: true },
  shotgun: { id: "shotgun", slot: "main", cost: 900, damage: 19, head: 1.6, pellets: 9, rate: 1.35, auto: false, mag: 7, reload: 2.5, hip: 0.052, aim: 0.036, kick: [0.05, 0.012], range: 32, zoom: 1.2, scope: false, push: 5, pierce: 1, move: 1, loud: 34, reserve: 5, shells: true },
  m4: { id: "m4", slot: "main", cost: 1600, damage: 28, head: 2.2, pellets: 1, rate: 12.5, auto: true, mag: 30, reload: 1.95, hip: 0.019, aim: 0.0024, kick: [0.0088, 0.003], range: 100, zoom: 1.45, scope: false, push: 1, pierce: 1, move: 0.97, loud: 34, reserve: 5 },
  pdw: { id: "pdw", slot: "main", cost: 2000, damage: 24, head: 2, pellets: 1, rate: 15.5, auto: true, mag: 40, reload: 2, hip: 0.017, aim: 0.0042, kick: [0.0066, 0.0034], range: 70, zoom: 1.35, scope: false, push: 0.8, pierce: 2, move: 1.05, loud: 30, reserve: 5 },
  vss: { id: "vss", slot: "main", cost: 2800, damage: 66, head: 2.7, pellets: 1, rate: 6.2, auto: true, mag: 12, reload: 2.2, hip: 0.034, aim: 0.0008, kick: [0.02, 0.005], range: 120, zoom: 2.9, scope: true, push: 2, pierce: 2, move: 0.99, loud: 8, reserve: 7, quiet: true },
  sniper: { id: "sniper", slot: "main", cost: 2400, damage: 190, head: 2.6, pellets: 1, rate: 0.95, auto: false, mag: 5, reload: 2.7, hip: 0.045, aim: 0, kick: [0.06, 0.01], range: 140, zoom: 3.6, scope: true, push: 6, pierce: 4, move: 0.94, loud: 40, reserve: 7, shells: true },
  pistol: { id: "pistol", slot: "side", cost: 0, damage: 30, head: 2.2, pellets: 1, rate: 6.5, auto: false, mag: 12, reload: 1.35, hip: 0.013, aim: 0.003, kick: [0.014, 0.004], range: 70, zoom: 1.25, scope: false, push: 1.2, pierce: 1, move: 1.06, loud: 24, reserve: -1 },
  usp: { id: "usp", slot: "side", cost: 500, damage: 37, head: 2.3, pellets: 1, rate: 6, auto: false, mag: 12, reload: 1.4, hip: 0.013, aim: 0.0026, kick: [0.016, 0.004], range: 75, zoom: 1.25, scope: false, push: 1.6, pierce: 1, move: 1.06, loud: 24, reserve: -1 },
  revolver: { id: "revolver", slot: "side", cost: 1000, damage: 62, head: 2.5, pellets: 1, rate: 3.4, auto: false, mag: 6, reload: 2.1, hip: 0.018, aim: 0.0022, kick: [0.032, 0.007], range: 80, zoom: 1.3, scope: false, push: 2.6, pierce: 1, move: 1.05, loud: 32, reserve: -1 },
  deagle: { id: "deagle", slot: "side", cost: 1500, damage: 78, head: 2.4, pellets: 1, rate: 3.2, auto: false, mag: 7, reload: 1.7, hip: 0.02, aim: 0.003, kick: [0.036, 0.009], range: 80, zoom: 1.3, scope: false, push: 3, pierce: 2, move: 1.03, loud: 34, reserve: -1 },
};
export const WEAPON_IDS = Object.keys(WEAPONS) as WeaponId[];
export const MAX_LEVEL = 8;
/** Prix du passage au niveau suivant (niveau 1 = arme de base). */
export const upgradeCost = (level: number): number | null => (level >= MAX_LEVEL ? null : 90 + 70 * level * level);
/** Chaque niveau ajoute dégâts, chargeur et rechargement. */
export const levelled = (d: WeaponDef, level: number): WeaponDef => {
  const k = level - 1;
  return { ...d, damage: d.damage * (1 + 0.09 * k), mag: Math.round(d.mag * (1 + 0.07 * k)), reload: d.reload * (1 - 0.035 * k), aim: d.aim, hip: d.hip * (1 - 0.03 * k) };
};
