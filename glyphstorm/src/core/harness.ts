/** Banc d'essai d'équilibrage : fait jouer des parties entières au joueur automatique. */
import type { StageId } from "../data/stages";
import { Bot, type BotSkill } from "./bot";
import { NO_BONUSES, type MetaBonuses } from "./types";
import { DT, World } from "./world";

export interface Result {
  time: number;
  won: boolean;
  level: number;
  kills: number;
  peak: number;
  bossTime: number;
  ink: number;
  hpAtBoss: number;
}

export function run(stage: StageId, skill: BotSkill, seed: number, bonuses: MetaBonuses = NO_BONUSES, pool = ["vee"]): Result {
  const w = new World({ stage, seed, mage: "quill", tier: 0, bonuses, pool: pool as never, modifiers: [], tutorial: false });
  const bot = new Bot(w, skill, seed + 1);
  let peak = 0;
  let bossAt = 0;
  let hpAtBoss = 0;
  while (w.phase !== "dead" && w.phase !== "won" && w.time < 640) {
    const c = bot.update(DT);
    if (c) w.cast(c.glyph, c.accuracy, c.aim);
    w.step();
    w.events.length = 0;
    peak = Math.max(peak, w.enemies.length);
    if (w.boss && !bossAt) {
      bossAt = w.time;
      hpAtBoss = w.player.hp / w.player.maxHp;
    }
  }
  return {
    time: w.time, won: w.phase === "won", level: w.player.level, kills: w.stats.kills, peak,
    bossTime: bossAt ? w.time - bossAt : 0, ink: w.inkTotal, hpAtBoss,
  };
}

export const show = (label: string, rs: Result[]): void =>
  console.log(
    label.padEnd(26),
    rs.map((r) => `${r.won ? "GAGNE" : "perd "} ${Math.floor(r.time / 60)}:${String(Math.floor(r.time % 60)).padStart(2, "0")} n${r.level} k${r.kills} max${r.peak} b${r.bossTime.toFixed(0)} e${r.ink}`).join(" | "),
  );

export const MID: MetaBonuses = { ...NO_BONUSES, hp: 4, power: 4, speed: 2, haste: 3, regen: 2, armor: 2, revives: 1 };
export const HIGH: MetaBonuses = { ...NO_BONUSES, hp: 8, power: 8, speed: 4, haste: 6, regen: 4, armor: 4, revives: 1 };
export const ALL = ["vee", "spiral", "heart", "star"];

export const SEEDS = [11, 22, 33];
export const wins = (r: Result[]): number => r.filter((q) => q.won).length;
export const meanTime = (r: Result[]): number => r.reduce((a, q) => a + q.time, 0) / r.length;
