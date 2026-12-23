import type { EnemyDef, EnemyId } from "../data/enemies";
import type { Element } from "../data/spells";
import type { FusionId, PassiveId } from "../data/upgrades";
import type { StageId } from "../data/stages";
import type { GlyphId } from "./glyphs";

export interface Enemy {
  alive: boolean;
  id: number;
  def: EnemyDef;
  type: EnemyId;
  x: number;
  z: number;
  px: number;
  pz: number;
  yaw: number;
  hp: number;
  maxHp: number;
  damage: number;
  scale: number;
  radius: number;
  speed: number;
  kx: number;
  kz: number;
  flash: number;
  freeze: number;
  stun: number;
  burn: number;
  burnDps: number;
  /** Temps écoulé depuis l'apparition. */
  age: number;
  /** Décalage d'animation. */
  phase: number;
  timer: number;
  state: number;
  dirX: number;
  dirZ: number;
  elite: boolean;
  /** Glyphes qui protègent encore ce monstre, dans l'ordre où il faut les dessiner. */
  seal: GlyphId[];
  sealTotal: number;
  /** Dernier projectile perçant à l'avoir touché (évite les dégâts répétés). */
  lastHit: number;
}

export interface Bullet {
  alive: boolean;
  x: number;
  z: number;
  px: number;
  pz: number;
  vx: number;
  vz: number;
  r: number;
  damage: number;
  life: number;
  curve: number;
  accel: number;
  color: number;
}

export interface Bolt {
  alive: boolean;
  x: number;
  z: number;
  px: number;
  pz: number;
  vx: number;
  vz: number;
  life: number;
  damage: number;
  pierce: number;
  target: Enemy | null;
  hitId: number;
}

export interface Lance {
  alive: boolean;
  id: number;
  x: number;
  z: number;
  px: number;
  pz: number;
  dx: number;
  dz: number;
  life: number;
  damage: number;
  width: number;
}

export type ZoneKind = "fire" | "vortex" | "telegraph" | "beam" | "star";

export interface Zone {
  alive: boolean;
  kind: ZoneKind;
  x: number;
  z: number;
  r: number;
  t: number;
  duration: number;
  tick: number;
  damage: number;
  /** Faisceau : direction et longueur. */
  dx: number;
  dz: number;
  len: number;
  spin: number;
  owner: Enemy | null;
  fused: boolean;
}

export type PickupKind = "xp" | "heart" | "magnet" | "bomb" | "chest" | "ink";

export interface Pickup {
  alive: boolean;
  kind: PickupKind;
  x: number;
  z: number;
  px: number;
  pz: number;
  value: number;
  /** Vitesse d'attraction ; 0 tant que l'objet n'est pas aspiré. */
  pull: number;
  age: number;
}

export interface CastAim {
  /** Centre du tracé projeté au sol. */
  x: number;
  z: number;
  /** Direction du tracé au sol (normalisée). */
  dx: number;
  dz: number;
  /** Rayon du tracé au sol. */
  radius: number;
  /** Départ du trait au sol : la lance suit exactement la ligne dessinée. Absent : elle part du mage. */
  fromX?: number;
  fromZ?: number;
}

export type GameEvent =
  | { readonly k: "hit"; x: number; z: number; amount: number; crit: boolean; element: Element | "bolt" }
  | { readonly k: "kill"; x: number; z: number; type: EnemyId; scale: number; elite: boolean }
  | { readonly k: "cast"; glyph: GlyphId; x: number; z: number; accuracy: number; radius: number; dx: number; dz: number; echo: boolean }
  | { readonly k: "chain"; points: { x: number; z: number }[]; color: number }
  | { readonly k: "explode"; x: number; z: number; r: number; color: number; big: boolean }
  | { readonly k: "nova"; x: number; z: number; r: number; color: number }
  | { readonly k: "bolt"; x: number; z: number }
  | { readonly k: "pickup"; kind: PickupKind; x: number; z: number; value: number }
  | { readonly k: "levelup"; level: number }
  | { readonly k: "hurt"; amount: number; x: number; z: number }
  | { readonly k: "block"; x: number; z: number }
  | { readonly k: "heal"; amount: number }
  | { readonly k: "dash"; x: number; z: number; dx: number; dz: number }
  | { readonly k: "seal"; x: number; z: number; glyph: GlyphId; left: number; boss: boolean }
  | { readonly k: "elite"; x: number; z: number }
  | { readonly k: "swarm" }
  | { readonly k: "bossIn"; type: EnemyId; x: number; z: number }
  | { readonly k: "bossPhase"; phase: number; x: number; z: number }
  | { readonly k: "bossDown"; type: EnemyId; x: number; z: number }
  | { readonly k: "shoot"; x: number; z: number }
  | { readonly k: "slam"; x: number; z: number; r: number }
  | { readonly k: "splat"; x: number; z: number; r: number; color: number }
  | { readonly k: "chest"; x: number; z: number }
  | { readonly k: "revive" }
  | { readonly k: "dead" };

export type MageId = "quill" | "ember" | "volt" | "luna";

export type ModifierId = "swarm" | "glass" | "swift" | "giants" | "drought" | "sealed" | "bounty";

/** Bonus permanents issus du grimoire (niveau de chaque page). */
export interface MetaBonuses {
  readonly hp: number;
  readonly power: number;
  readonly speed: number;
  readonly haste: number;
  readonly magnet: number;
  readonly greed: number;
  readonly armor: number;
  readonly regen: number;
  readonly wisdom: number;
  readonly rerolls: number;
  readonly revives: number;
}

export const NO_BONUSES: MetaBonuses = {
  hp: 0, power: 0, speed: 0, haste: 0, magnet: 0, greed: 0, armor: 0, regen: 0, wisdom: 0, rerolls: 0, revives: 0,
};

export interface RunConfig {
  readonly stage: StageId;
  readonly seed: number;
  readonly mage: MageId;
  readonly tier: number;
  readonly bonuses: MetaBonuses;
  /** Glyphes pouvant être appris pendant la partie (en plus des quatre de départ). */
  readonly pool: readonly GlyphId[];
  readonly modifiers: readonly ModifierId[];
  readonly tutorial: boolean;
}

export interface RunStats {
  kills: number;
  elites: number;
  casts: number;
  perfects: number;
  ink: number;
  damage: number;
  maxFlow: number;
  sealsBroken: number;
  castsBy: Record<GlyphId, number>;
  killsBy: Partial<Record<EnemyId, number>>;
}

export interface Player {
  x: number;
  z: number;
  px: number;
  pz: number;
  vx: number;
  vz: number;
  yaw: number;
  hp: number;
  maxHp: number;
  invuln: number;
  shield: number;
  shieldTime: number;
  dash: number;
  dashCd: number;
  dashX: number;
  dashZ: number;
  level: number;
  xp: number;
  need: number;
  castTime: number;
  spells: Partial<Record<GlyphId, number>>;
  cooldowns: Partial<Record<GlyphId, number>>;
  passives: Partial<Record<PassiveId, number>>;
  fusions: Set<FusionId>;
}
