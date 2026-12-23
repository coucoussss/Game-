/** Profil du joueur : progression permanente, défi du jour, quêtes et réglages. Aucune dépendance au navigateur. */
import {
  ACHIEVEMENTS, GLYPH_UNLOCKS, MODIFIERS, PAGES, QUESTS, pageCost, type AchievementDef, type PageId, type QuestDef, type QuestStat, type TotalKey,
} from "../data/meta";
import type { EnemyId } from "../data/enemies";
import { MAGES, MAGE_IDS } from "../data/mages";
import { STAGE_IDS, type StageId } from "../data/stages";
import type { GlyphId } from "./glyphs";
import { Rng, seedFrom } from "./rng";
import { NO_BONUSES, type MageId, type MetaBonuses, type ModifierId, type RunConfig } from "./types";
import type { World } from "./world";

export const SAVE_KEY = "glyphstorm.save";
export const SAVE_VERSION = 1;

export interface Settings {
  music: number;
  sfx: number;
  shake: boolean;
  numbers: boolean;
  quality: "auto" | "low" | "medium" | "high";
  lang: "auto" | "en" | "fr";
}

export interface StageRecord {
  bestTime: number;
  bestKills: number;
  wins: number;
  /** Plus haut palier vaincu (-1 = aucun). */
  tier: number;
}

export interface ProfileData {
  version: number;
  ink: number;
  pages: Partial<Record<PageId, number>>;
  mages: MageId[];
  mage: MageId;
  stage: StageId;
  tier: number;
  totals: Partial<Record<TotalKey, number>>;
  stages: Partial<Record<StageId, StageRecord>>;
  bestiary: Partial<Record<EnemyId, number>>;
  achievements: string[];
  glyphs: GlyphId[];
  daily: { day: string; best: number; kills: number; won: boolean; played: boolean; streak: number; lastDay: string };
  quests: { day: string; ids: number[]; progress: number[]; claimed: boolean[] };
  tutorial: boolean;
  settings: Settings;
}

export const DEFAULT_SETTINGS: Settings = { music: 0.7, sfx: 0.8, shake: true, numbers: true, quality: "auto", lang: "auto" };

export function freshProfile(): ProfileData {
  return {
    version: SAVE_VERSION, ink: 0, pages: {}, mages: ["quill"], mage: "quill", stage: "meadow", tier: 0, totals: {}, stages: {}, bestiary: {},
    achievements: [], glyphs: ["vee"], daily: { day: "", best: 0, kills: 0, won: false, played: false, streak: 0, lastDay: "" },
    quests: { day: "", ids: [], progress: [], claimed: [] }, tutorial: false, settings: { ...DEFAULT_SETTINGS },
  };
}

/** Jour calendaire local, au format AAAA-MM-JJ. */
export function dayOf(d: Date): string {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-${String(d.getDate()).padStart(2, "0")}`;
}

export function previousDay(day: string): string {
  const [y, m, d] = day.split("-").map(Number) as [number, number, number];
  return dayOf(new Date(y, m - 1, d - 1, 12));
}

const num = (v: unknown, lo: number, hi: number, def: number): number =>
  typeof v === "number" && Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : def;
const obj = (v: unknown): Record<string, unknown> => (v && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : {});
const list = (v: unknown): unknown[] => (Array.isArray(v) ? v : []);

export interface RunSummary {
  readonly time: number;
  readonly kills: number;
  readonly level: number;
  readonly won: boolean;
  readonly ink: number;
  readonly record: boolean;
  readonly unlocked: readonly { readonly kind: "glyph" | "stage" | "tier" | "achievement" | "daily"; readonly id: string; readonly ink?: number }[];
}

export class Profile {
  data: ProfileData;

  constructor(raw: string | null) {
    this.data = Profile.parse(raw);
  }

  /** Lit une sauvegarde sans jamais faire confiance à son contenu : tout champ douteux reprend sa valeur par défaut. */
  static parse(raw: string | null): ProfileData {
    const p = freshProfile();
    if (!raw) return p;
    let o: Record<string, unknown>;
    try {
      o = obj(JSON.parse(raw));
    } catch {
      return p;
    }
    if (o.version !== SAVE_VERSION) return p;
    p.ink = Math.floor(num(o.ink, 0, 1e9, 0));
    const pages = obj(o.pages);
    for (const d of PAGES) p.pages[d.id] = Math.floor(num(pages[d.id], 0, d.max, 0));
    p.mages = MAGE_IDS.filter((m) => m === "quill" || list(o.mages).includes(m));
    p.mage = p.mages.includes(o.mage as MageId) ? (o.mage as MageId) : "quill";
    p.tier = Math.floor(num(o.tier, 0, 5, 0));
    for (const [k, v] of Object.entries(obj(o.totals))) p.totals[k as TotalKey] = num(v, 0, 1e12, 0);
    for (const s of STAGE_IDS) {
      const r = obj(o.stages)[s];
      if (!r) continue;
      const q = obj(r);
      p.stages[s] = { bestTime: num(q.bestTime, 0, 1e6, 0), bestKills: num(q.bestKills, 0, 1e9, 0), wins: num(q.wins, 0, 1e6, 0), tier: Math.floor(num(q.tier, -1, 5, -1)) };
    }
    for (const [k, v] of Object.entries(obj(o.bestiary))) p.bestiary[k as EnemyId] = num(v, 0, 1e12, 0);
    p.achievements = ACHIEVEMENTS.map((a) => a.id).filter((id) => list(o.achievements).includes(id));
    p.glyphs = (["vee", "spiral", "heart", "star"] as const).filter((g) => g === "vee" || list(o.glyphs).includes(g));
    const d = obj(o.daily);
    p.daily = {
      day: typeof d.day === "string" ? d.day : "", best: num(d.best, 0, 1e6, 0), kills: num(d.kills, 0, 1e9, 0), won: d.won === true, played: d.played === true,
      streak: Math.floor(num(d.streak, 0, 1e5, 0)), lastDay: typeof d.lastDay === "string" ? d.lastDay : "",
    };
    const q = obj(o.quests);
    const ids = list(q.ids).filter((i): i is number => typeof i === "number" && Number.isInteger(i) && i >= 0 && i < QUESTS.length);
    if (typeof q.day === "string" && ids.length === 3)
      p.quests = { day: q.day, ids, progress: ids.map((_, i) => num(list(q.progress)[i], 0, 1e9, 0)), claimed: ids.map((_, i) => list(q.claimed)[i] === true) };
    p.tutorial = o.tutorial === true;
    const s = obj(o.settings);
    p.settings = {
      music: num(s.music, 0, 1, 0.7), sfx: num(s.sfx, 0, 1, 0.8), shake: s.shake !== false, numbers: s.numbers !== false,
      quality: (["auto", "low", "medium", "high"] as const).find((v) => v === s.quality) ?? "auto",
      lang: (["auto", "en", "fr"] as const).find((v) => v === s.lang) ?? "auto",
    };
    const self = Object.create(Profile.prototype) as Profile;
    self.data = p;
    p.stage = STAGE_IDS.includes(o.stage as StageId) && self.stageOpen(o.stage as StageId) ? (o.stage as StageId) : "meadow";
    p.tier = Math.min(p.tier, self.maxTier(p.stage));
    return p;
  }

  serialize(): string {
    return JSON.stringify(this.data);
  }

  total(k: TotalKey): number {
    return this.data.totals[k] ?? 0;
  }

  // ───────────────────────────── Grimoire ─────────────────────────────

  pageLevel(id: PageId): number {
    return this.data.pages[id] ?? 0;
  }

  nextCost(id: PageId): number | null {
    const d = PAGES.find((p) => p.id === id)!;
    const l = this.pageLevel(id);
    return l >= d.max ? null : pageCost(d, l);
  }

  buyPage(id: PageId): boolean {
    const c = this.nextCost(id);
    if (c === null || this.data.ink < c) return false;
    this.data.ink -= c;
    this.data.pages[id] = this.pageLevel(id) + 1;
    return true;
  }

  /** Nombre d'achats possibles tout de suite (pastille du menu). */
  get affordable(): number {
    return PAGES.filter((p) => {
      const c = this.nextCost(p.id);
      return c !== null && c <= this.data.ink;
    }).length;
  }

  bonuses(): MetaBonuses {
    const out: Record<string, number> = { ...NO_BONUSES };
    for (const p of PAGES) out[p.id] = this.pageLevel(p.id);
    return out as unknown as MetaBonuses;
  }

  buyMage(id: MageId): boolean {
    const d = MAGES[id];
    if (this.data.mages.includes(id) || this.data.ink < d.cost) return false;
    this.data.ink -= d.cost;
    this.data.mages.push(id);
    this.data.mage = id;
    return true;
  }

  // ───────────────────────────── Mondes ─────────────────────────────

  stageOpen(id: StageId): boolean {
    const i = STAGE_IDS.indexOf(id);
    return i <= 0 || (this.data.stages[STAGE_IDS[i - 1]!]?.wins ?? 0) > 0;
  }

  /** Palier de difficulté le plus haut accessible dans un monde. */
  maxTier(id: StageId): number {
    return Math.min(5, (this.data.stages[id]?.tier ?? -1) + 1);
  }

  runConfig(seed: number): RunConfig {
    const d = this.data;
    return {
      stage: d.stage, seed, mage: d.mage, tier: d.tier, bonuses: this.bonuses(), pool: d.glyphs, modifiers: [], tutorial: !d.tutorial,
    };
  }

  // ───────────────────────────── Défi et quêtes du jour ─────────────────────────────

  static dailyConfig(day: string, bonuses: MetaBonuses): RunConfig {
    const seed = seedFrom(`glyphstorm-${day}`);
    const r = new Rng(seed);
    const mods = [...MODIFIERS];
    const pick = (): ModifierId => mods.splice(r.int(mods.length), 1)[0]!;
    return {
      stage: r.pick(STAGE_IDS), seed, mage: r.pick(MAGE_IDS), tier: 0, bonuses, pool: ["vee", "spiral", "heart", "star"],
      modifiers: [pick(), pick()], tutorial: false,
    };
  }

  /** À appeler au lancement et au retour au menu : renouvelle ce qui dépend du jour. */
  refreshDay(day: string): void {
    const d = this.data;
    if (d.daily.day !== day) d.daily = { ...d.daily, day, best: 0, kills: 0, won: false, played: false };
    if (d.daily.streak > 0 && d.daily.lastDay !== day && d.daily.lastDay !== previousDay(day)) d.daily.streak = 0;
    if (d.quests.day !== day) {
      const r = new Rng(seedFrom(`quests-${day}`));
      const ids: number[] = [];
      while (ids.length < 3) {
        const i = r.int(QUESTS.length);
        if (!ids.some((j) => QUESTS[j]!.stat === QUESTS[i]!.stat)) ids.push(i);
      }
      d.quests = { day, ids, progress: [0, 0, 0], claimed: [false, false, false] };
    }
  }

  questList(): { def: QuestDef; progress: number; claimed: boolean; index: number }[] {
    const q = this.data.quests;
    return q.ids.map((id, i) => ({ def: QUESTS[id]!, progress: Math.min(QUESTS[id]!.goal, q.progress[i] ?? 0), claimed: q.claimed[i] ?? false, index: i }));
  }

  claimQuest(i: number): number {
    const q = this.questList()[i];
    if (!q || q.claimed || q.progress < q.def.goal) return 0;
    this.data.quests.claimed[i] = true;
    this.data.ink += q.def.ink;
    return q.def.ink;
  }

  get claimable(): number {
    return this.questList().filter((q) => !q.claimed && q.progress >= q.def.goal).length;
  }

  static dailyReward(streak: number): number {
    return 100 + 25 * Math.min(6, Math.max(0, streak - 1));
  }

  // ───────────────────────────── Fin de partie ─────────────────────────────

  finishRun(w: World, daily: boolean, day: string): RunSummary {
    const d = this.data;
    const s = w.stats;
    const unlocked: RunSummary["unlocked"][number][] = [];
    const add = (k: TotalKey, v: number): void => {
      d.totals[k] = this.total(k) + v;
    };
    const best = (k: TotalKey, v: number): void => {
      d.totals[k] = Math.max(this.total(k), v);
    };
    add("runs", 1);
    add("kills", s.kills);
    add("seals", s.sealsBroken);
    add("casts", s.casts);
    add("perfects", s.perfects);
    add("elites", s.elites);
    add("minutes", w.time / 60);
    add("bosses", w.bossDefeated ? 1 : 0);
    add("fusions", w.player.fusions.size);
    best("bestTime", Math.floor(w.time));
    best("bestLevel", w.player.level);
    best("bestFlow", s.maxFlow);
    for (const [k, v] of Object.entries(s.killsBy)) d.bestiary[k as EnemyId] = (d.bestiary[k as EnemyId] ?? 0) + (v ?? 0);

    let ink = w.inkTotal;
    let record = false;
    if (daily) {
      const first = !d.daily.played;
      record = w.time > d.daily.best && d.daily.best > 0;
      d.daily.best = Math.max(d.daily.best, w.time);
      d.daily.kills = Math.max(d.daily.kills, s.kills);
      d.daily.won = d.daily.won || w.bossDefeated;
      if (first) {
        d.daily.streak = d.daily.lastDay === previousDay(day) ? d.daily.streak + 1 : 1;
        d.daily.lastDay = day;
        d.daily.played = true;
        add("daily", 1);
        const r = Profile.dailyReward(d.daily.streak);
        ink += r;
        unlocked.push({ kind: "daily", id: String(d.daily.streak), ink: r });
      }
    } else {
      const stage = w.config.stage;
      const r = d.stages[stage] ?? { bestTime: 0, bestKills: 0, wins: 0, tier: -1 };
      record = r.bestTime > 0 && w.time > r.bestTime;
      const next = STAGE_IDS[STAGE_IDS.indexOf(stage) + 1];
      const wasOpen = next ? this.stageOpen(next) : true;
      const oldTier = r.tier;
      r.bestTime = Math.max(r.bestTime, w.time);
      r.bestKills = Math.max(r.bestKills, s.kills);
      if (w.bossDefeated) {
        r.wins++;
        r.tier = Math.max(r.tier, w.config.tier);
      }
      d.stages[stage] = r;
      best("tier", Math.max(0, r.tier));
      if (next && !wasOpen && this.stageOpen(next)) unlocked.push({ kind: "stage", id: next });
      if (r.tier > oldTier && r.tier < 5) unlocked.push({ kind: "tier", id: String(r.tier + 1) });
    }
    for (const u of GLYPH_UNLOCKS)
      if (!d.glyphs.includes(u.glyph) && this.total(u.stat) >= u.goal) {
        d.glyphs.push(u.glyph);
        unlocked.push({ kind: "glyph", id: u.glyph });
      }
    for (const a of this.newAchievements()) {
      d.achievements.push(a.id);
      ink += a.ink;
      unlocked.push({ kind: "achievement", id: a.id, ink: a.ink });
    }
    const gain: Record<QuestStat, number> = {
      kills: s.kills, casts: s.casts, perfects: s.perfects, seals: s.sealsBroken, elites: s.elites, minutes: w.time / 60,
      line: s.castsBy.line, circle: s.castsBy.circle, zigzag: s.castsBy.zigzag, triangle: s.castsBy.triangle,
    };
    d.quests.ids.forEach((id, i) => {
      d.quests.progress[i] = (d.quests.progress[i] ?? 0) + gain[QUESTS[id]!.stat];
    });
    d.ink += ink;
    d.tutorial = true;
    return { time: w.time, kills: s.kills, level: w.player.level, won: w.bossDefeated, ink, record, unlocked };
  }

  private newAchievements(): AchievementDef[] {
    return ACHIEVEMENTS.filter((a) => !this.data.achievements.includes(a.id) && this.total(a.stat) >= a.goal);
  }
}
