/** Progression entre les parties : crédits, rang, armes, améliorations, défis du jour. Aucun accès au navigateur ici. */
import { MAX_LEVEL, WEAPONS, WEAPON_IDS, upgradeCost, type WeaponId } from "../data/weapons";
import { MISSIONS } from "../data/missions";
import { Rng } from "./rng";

export type GearId = "vest" | "plate" | "pouch" | "scanner";
export const GEAR: readonly { id: GearId; max: number; cost: (l: number) => number }[] = [
  { id: "vest", max: 6, cost: (l) => 160 + 170 * l * l },
  { id: "plate", max: 5, cost: (l) => 220 + 230 * l * l },
  { id: "pouch", max: 3, cost: (l) => 300 + 450 * l * l },
  { id: "scanner", max: 5, cost: (l) => 260 + 260 * l * l },
];
export type MissionKind = "kills" | "heads" | "goals" | "caches" | "streak" | "boss" | "runs";
export interface Mission { kind: MissionKind; goal: number; have: number; reward: number; claimed: boolean }
export interface Settings { sens: number; aimSens: number; music: number; sfx: number; quality: "auto" | "low" | "medium" | "high"; fov: number; shake: boolean; numbers: boolean; invert: boolean; autofire: boolean; lang: "auto" | "en" | "fr" }
export interface Profile {
  v: 1; credits: number; xp: number; rank: number;
  weapons: Partial<Record<WeaponId, number>>; main: WeaponId; side: WeaponId;
  gear: Record<GearId, number>;
  /** Missions ouvertes (1 = la première) ; étoiles gagnées par mission, en normal puis en vétéran. */
  contract: number; stars: Record<string, number>; hard: Record<string, number>; bestWave: number; bestScore: number;
  day: number; missions: Mission[]; login: number; loginDay: number; supplyAt: number;
  runs: number; kills: number; heads: number; bosses: number;
  settings: Settings; taught: boolean;
}
export const fresh = (): Profile => ({
  v: 1, credits: 0, xp: 0, rank: 1, weapons: { ak: 1, pistol: 1 }, main: "ak", side: "pistol",
  gear: { vest: 0, plate: 0, pouch: 0, scanner: 0 }, contract: 1, stars: {}, hard: {}, bestWave: 0, bestScore: 0,
  day: -1, missions: [], login: 0, loginDay: -1, supplyAt: 0, runs: 0, kills: 0, heads: 0, bosses: 0,
  settings: { sens: 1, aimSens: 0.7, music: 0.6, sfx: 0.9, quality: "auto", fov: 74, shake: true, numbers: true, invert: false, autofire: true, lang: "auto" }, taught: false,
});

const num = (v: unknown, d: number, lo = 0, hi = 1e9): number => (typeof v === "number" && Number.isFinite(v) ? Math.min(hi, Math.max(lo, v)) : d);
/** Relit une sauvegarde sans jamais lui faire confiance : tout champ absent ou absurde reprend sa valeur de départ. */
export function parse(raw: string | null): Profile {
  const p = fresh();
  if (!raw) return p;
  try {
    const o = JSON.parse(raw) as Partial<Profile>;
    if (!o || o.v !== 1) return p;
    for (const k of ["credits", "xp", "bestWave", "bestScore", "login", "supplyAt", "runs", "kills", "heads", "bosses"] as const) p[k] = num(o[k], p[k], 0, 1e14);
    p.day = num(o.day, -1, -1); p.loginDay = num(o.loginDay, -1, -1);
    p.credits = Math.floor(p.credits); p.rank = Math.floor(num(o.rank, 1, 1, 999)); p.contract = Math.floor(num(o.contract, 1, 1, MISSIONS.length + 1));
    for (const k of ["stars", "hard"] as const) for (const m of MISSIONS) { const v = (o[k] as Record<string, unknown> | undefined)?.[m.id]; if (typeof v === "number" && v > 0) p[k][m.id] = Math.floor(num(v, 0, 0, 7)); }
    for (const id of WEAPON_IDS) { const l = o.weapons?.[id]; if (typeof l === "number") p.weapons[id] = Math.floor(num(l, 1, 1, MAX_LEVEL)); }
    if (o.main && WEAPONS[o.main]?.slot === "main" && p.weapons[o.main]) p.main = o.main;
    if (o.side && WEAPONS[o.side]?.slot === "side" && p.weapons[o.side]) p.side = o.side;
    for (const g of GEAR) p.gear[g.id] = Math.floor(num(o.gear?.[g.id], 0, 0, g.max));
    if (Array.isArray(o.missions)) p.missions = o.missions.filter((m) => m && TASKS.some((d) => d.kind === m.kind)).slice(0, 3).map((m) => ({ kind: m.kind, goal: num(m.goal, 10, 1), have: num(m.have, 0), reward: num(m.reward, 100, 0, 2000), claimed: !!m.claimed }));
    if (p.missions.length < 3) p.day = -1;
    const s = o.settings;
    if (s) {
      const d = p.settings;
      d.sens = num(s.sens, 1, 0.1, 4); d.aimSens = num(s.aimSens, 0.7, 0.1, 2); d.music = num(s.music, 0.6, 0, 1); d.sfx = num(s.sfx, 0.9, 0, 1); d.fov = num(s.fov, 74, 60, 95);
      if (["auto", "low", "medium", "high"].includes(s.quality)) d.quality = s.quality;
      if (["auto", "en", "fr"].includes(s.lang)) d.lang = s.lang;
      for (const k of ["shake", "numbers", "invert", "autofire"] as const) if (typeof s[k] === "boolean") d[k] = s[k];
    }
    p.taught = !!o.taught;
  } catch { return fresh(); }
  return p;
}

const TASKS: readonly { kind: MissionKind; goals: readonly number[]; per: number }[] = [
  { kind: "kills", goals: [60, 90, 140], per: 1.6 }, { kind: "heads", goals: [20, 35, 55], per: 5 }, { kind: "goals", goals: [5, 8, 12], per: 20 }, { kind: "caches", goals: [2, 4, 6], per: 32 },
  { kind: "streak", goals: [8, 12, 18], per: 13 }, { kind: "boss", goals: [1, 2], per: 130 }, { kind: "runs", goals: [2, 3, 5], per: 50 },
];
export const DAY = 86_400_000;
export const dayOf = (now: number, offsetMin: number): number => Math.floor((now - offsetMin * 60_000) / DAY);

/** Renouvelle les défis chaque jour. */
export function refresh(p: Profile, day: number): boolean {
  if (p.day === day) return false;
  p.day = day;
  const r = new Rng(day * 7919 + 13);
  const pool = [...TASKS];
  p.missions = [];
  while (p.missions.length < 3) {
    const [m] = pool.splice(r.int(pool.length), 1);
    const goal = r.pick(m!.goals);
    p.missions.push({ kind: m!.kind, goal, have: 0, reward: Math.round((goal * m!.per) / 10) * 10, claimed: false });
  }
  return true;
}
/** Prime de connexion : une fois par jour, croissante sur une semaine ; un jour manqué ne remet pas à zéro. */
export const loginReward = (p: Profile): number => 60 + 30 * (p.login % 7) + (p.login % 7 === 6 ? 200 : 0);
export function claimLogin(p: Profile, day: number): number {
  if (p.loginDay === day) return 0;
  const g = loginReward(p);
  p.loginDay = day; p.login++; p.credits += g;
  return g;
}
export function claimMission(p: Profile, i: number): number {
  const m = p.missions[i];
  if (!m || m.claimed || m.have < m.goal) return 0;
  m.claimed = true; p.credits += m.reward;
  return m.reward;
}

export function buyWeapon(p: Profile, id: WeaponId): boolean {
  const l = p.weapons[id];
  const cost = l ? upgradeCost(l) : WEAPONS[id].cost;
  if (cost === null || p.credits < cost) return false;
  p.credits -= cost;
  p.weapons[id] = (l ?? 0) + 1;
  if (!l) equip(p, id);
  return true;
}
export function equip(p: Profile, id: WeaponId): boolean {
  if (!p.weapons[id]) return false;
  p[WEAPONS[id].slot] = id;
  return true;
}
export function buyGear(p: Profile, id: GearId): boolean {
  const g = GEAR.find((q) => q.id === id)!;
  const l = p.gear[id];
  if (l >= g.max || p.credits < g.cost(l)) return false;
  p.credits -= g.cost(l); p.gear[id]++;
  return true;
}
/** Un achat est-il à portée ? Sert à signaler l'armurerie dans le menu. */
export const canBuy = (p: Profile): boolean =>
  WEAPON_IDS.some((id) => { const l = p.weapons[id]; const c = l ? upgradeCost(l) : WEAPONS[id].cost; return c !== null && c <= p.credits; }) || GEAR.some((g) => p.gear[g.id] < g.max && g.cost(p.gear[g.id]) <= p.credits);

export const xpFor = (rank: number): number => 300 + 170 * rank;
export interface Summary { won: boolean; endless: boolean; mission: number; hard: boolean; stars: number; tier: number; goals: number; caches: number; wave: number; score: number; scrap: number; kills: number; heads: number; streak: number; bosses: number }
export interface Payout { credits: number; bonus: number; xp: number; ranks: number; rankCredits: number; record: boolean; fresh: number }
/** Étoiles : 1 = mission réussie, 2 = toutes les caches, 4 = dans le temps visé. */
export const starCount = (v: number | undefined): number => ((v ?? 0) & 1) + (((v ?? 0) >> 1) & 1) + (((v ?? 0) >> 2) & 1);
export const totalStars = (p: Profile): number => MISSIONS.reduce((n, m) => n + starCount(p.stars[m.id]) + starCount(p.hard[m.id]), 0);
export function settle(p: Profile, s: Summary): Payout {
  const scan = 1 + 0.08 * p.gear.scanner;
  const def = s.endless ? undefined : MISSIONS[s.mission]; const book = s.hard ? p.hard : p.stars;
  // Chaque étoile inédite rapporte ; rejouer une mission reste utile, mais moins.
  const old = def ? book[def.id] ?? 0 : 0; const now = s.won && def ? old | s.stars : old; const fresh = starCount(now) - starCount(old);
  if (def && now) book[def.id] = now;
  const bonus = s.won && def ? Math.round((old & 1 ? 60 : 120) + 30 * s.tier) + fresh * 60 : 0;
  const credits = Math.round(s.scrap * scan + s.score / 150 + bonus);
  const record = s.endless ? s.wave > p.bestWave : s.score > p.bestScore;
  const xp = Math.round(s.score / 12 + (s.won ? 150 : 0));
  p.credits += credits; p.xp += xp; p.runs++; p.kills += s.kills; p.heads += s.heads; p.bosses += s.bosses;
  p.bestScore = Math.max(p.bestScore, s.score);
  if (s.endless) p.bestWave = Math.max(p.bestWave, s.wave);
  if (s.won && def && s.mission + 1 === p.contract) p.contract++;
  let ranks = 0; let rankCredits = 0;
  while (p.xp >= xpFor(p.rank)) { p.xp -= xpFor(p.rank); p.rank++; ranks++; rankCredits += 60 + 15 * p.rank; }
  p.credits += rankCredits;
  const add: Record<MissionKind, number> = { kills: s.kills, heads: s.heads, goals: s.goals, caches: s.caches, streak: s.streak, boss: s.bosses, runs: 1 };
  for (const m of p.missions) m.have = Math.min(m.goal, m.kind === "streak" ? Math.max(m.have, s.streak) : m.have + add[m.kind]);
  return { credits, bonus, xp, ranks, rankCredits, record, fresh };
}
/** Caisse de ravitaillement (vidéo récompensée) : au plus une toutes les dix minutes. */
export const SUPPLY_EVERY = 600_000;
export const supplyValue = (p: Profile): number => 180 + 15 * Math.min(40, p.rank);
export const reviveCost = (tier: number): number => Math.round(120 + 20 * tier);
