export type EnemyId =
  | "blot" | "skitter" | "wisp" | "spitter" | "brute" | "bomber" | "shell" | "splitter" | "mite" | "lancer"
  | "inkking" | "cinder" | "tome";

export type Behaviour = "chase" | "weave" | "ranged" | "bomber" | "charge" | "boss";

export interface EnemyDef {
  readonly id: EnemyId;
  readonly hp: number;
  readonly speed: number;
  readonly radius: number;
  readonly damage: number;
  readonly xp: number;
  /** Résistance au recul : 1 = léger, 0 = immobile. */
  readonly push: number;
  readonly flying: boolean;
  readonly behaviour: Behaviour;
  readonly color: number;
}

export const ENEMIES: Record<EnemyId, EnemyDef> = {
  blot: { id: "blot", hp: 11, speed: 2.1, radius: 0.45, damage: 8, xp: 1, push: 1, flying: false, behaviour: "chase", color: 0x4fd6a0 },
  skitter: { id: "skitter", hp: 8, speed: 3.7, radius: 0.38, damage: 6, xp: 1, push: 1.2, flying: false, behaviour: "chase", color: 0xff5d7a },
  wisp: { id: "wisp", hp: 15, speed: 2.7, radius: 0.42, damage: 8, xp: 2, push: 1, flying: true, behaviour: "weave", color: 0x8fb4ff },
  spitter: { id: "spitter", hp: 24, speed: 1.7, radius: 0.5, damage: 8, xp: 3, push: 0.8, flying: false, behaviour: "ranged", color: 0xc774ff },
  brute: { id: "brute", hp: 95, speed: 1.45, radius: 0.85, damage: 18, xp: 7, push: 0.25, flying: false, behaviour: "chase", color: 0x6d8cff },
  bomber: { id: "bomber", hp: 20, speed: 2.9, radius: 0.5, damage: 22, xp: 3, push: 0.9, flying: false, behaviour: "bomber", color: 0xff8a2a },
  shell: { id: "shell", hp: 48, speed: 1.9, radius: 0.6, damage: 12, xp: 4, push: 0.4, flying: false, behaviour: "chase", color: 0x37c4d6 },
  splitter: { id: "splitter", hp: 42, speed: 1.8, radius: 0.7, damage: 12, xp: 3, push: 0.6, flying: false, behaviour: "chase", color: 0xb7e04a },
  mite: { id: "mite", hp: 9, speed: 3, radius: 0.32, damage: 6, xp: 1, push: 1.3, flying: false, behaviour: "chase", color: 0xb7e04a },
  lancer: { id: "lancer", hp: 38, speed: 2, radius: 0.55, damage: 16, xp: 4, push: 0.5, flying: false, behaviour: "charge", color: 0xffc94d },
  inkking: { id: "inkking", hp: 38000, speed: 1.6, radius: 1.9, damage: 22, xp: 0, push: 0, flying: false, behaviour: "boss", color: 0x5b6dff },
  cinder: { id: "cinder", hp: 52000, speed: 1.8, radius: 1.7, damage: 24, xp: 0, push: 0, flying: true, behaviour: "boss", color: 0xff6a2a },
  tome: { id: "tome", hp: 66000, speed: 1.8, radius: 1.8, damage: 26, xp: 0, push: 0, flying: true, behaviour: "boss", color: 0xd38bff },
};

export const ENEMY_IDS = Object.keys(ENEMIES) as EnemyId[];
export const BOSS_IDS: readonly EnemyId[] = ["inkking", "cinder", "tome"];
