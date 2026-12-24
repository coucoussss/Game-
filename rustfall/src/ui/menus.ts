/** Gabarits des écrans : de simples fonctions état → HTML. Les boutons portent `data-act`. */
import type { World } from "../core/world";
import { wavesOf } from "../core/world";
import { GEAR, SUPPLY_EVERY, canBuy, loginReward, reviveCost, supplyValue, xpFor, type Mission, type Payout, type Profile } from "../core/profile";
import { PERKS } from "../data/perks";
import { WEAPONS, WEAPON_IDS, levelled, upgradeCost, type WeaponId } from "../data/weapons";
import { icon } from "./icons";
import { fmt, t, type Key } from "./i18n";
import type { Mood } from "../render/yard";

export type Mode = "contract" | "endless";
export const moodOf = (mode: Mode, contract: number, runs: number): Mood => (["dusk", "storm", "night"] as const)[mode === "endless" ? runs % 3 : (contract - 1) % 3]!;
const btn = (act: string, body: string, cls = "", arg = "", dis = false): string => `<button class="btn ${cls}" data-act="${act}"${arg !== "" ? ` data-arg="${arg}"` : ""}${dis ? " disabled" : ""}>${body}</button>`;
const bar = (v: number): string => `<div class="bar"><i style="transform:scaleX(${Math.max(0, Math.min(1, v)).toFixed(3)})"></i></div>`;
const price = (n: number): string => `<span class="price">${icon("credit")}${fmt(n)}</span>`;
export const missionText = (m: Mission): string => t(`m_${m.kind}`, { n: m.goal });
const clock = (ms: number): string => { const s = Math.max(0, Math.ceil(ms / 1000)); return `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`; };

const shot = (id: WeaponId): string => `<img class="gunpic" src="ui/w_${id}.webp" alt="" draggable="false">`;
const wallet = (p: Profile): string => `<div class="top"><div class="rank">${t("rank", { n: p.rank })}${bar(p.xp / xpFor(p.rank))}</div><div class="purse" aria-label="${t("credits")}">${icon("credit")}<span>${fmt(p.credits)}</span></div></div>`;
export type Tab = "home" | "arm" | "missions" | "settings";
/** Barre fixe des menus : on passe d'un écran à l'autre sans revenir en arrière. */
export const shell = (p: Profile, tab: Tab): string => {
  const dot: Record<Tab, boolean> = { home: false, arm: canBuy(p), missions: p.missions.some((m) => !m.claimed && m.have >= m.goal), settings: false };
  const names: Record<Tab, string> = { home: t("play"), arm: t("armoury"), missions: t("missions"), settings: t("settings") };
  return `<nav class="shell"><b class="mark-name">Rustfall</b><div class="tabs">${(["home", "arm", "missions", "settings"] as const).map((k) => `<button data-act="${k}" class="${k === tab ? "sel" : ""}${dot[k] ? " dot" : ""}"${k === tab ? ' aria-current="page"' : ""}>${names[k]}</button>`).join("")}</div>${wallet(p)}</nav>`;
};

export function home(p: Profile, mode: Mode, contract: number, o: { video: boolean; day: number; now: number }): string {
  const c = mode === "contract"; const first = Math.max(1, Math.min(contract - 1, p.contract - 1)); const mood = moodOf(mode, contract, p.runs);
  const card = (n: number): string => { const lock = n > p.contract; const m = moodOf("contract", n, 0); return `<button class="job ${c && n === contract ? "sel" : ""}" data-act="pickc" data-arg="${n}"${lock ? " disabled" : ""} style="background-image:url(ui/m_${m}.webp)"><span><b>${t("contract")} ${n}</b><small>${lock ? t("locked") : n < p.contract ? t("replay") : t(`mood_${m}`)}</small></span>${lock ? icon("lock") : n < p.contract ? icon("check") : ""}</button>`; };
  const slot = (id: WeaponId, k: Key): string => `<button class="slot" data-act="arm" data-arg="${id}"><small>${t(k)}</small>${shot(id)}<b>${t(`w_${id}`)}</b><small>${t("level", { n: p.weapons[id] ?? 1 })}</small></button>`;
  return `<section class="screen home">${shell(p, "home")}<div class="stagebox"><div class="hero"><h1>${c ? `${t("contract")} ${contract}` : t("endless")}</h1><p>${c ? `${t("wavesBoss", { n: wavesOf(contract) })}. ${t(`mood_${mood}`)}.` : `${t("endlessSub")} ${p.bestWave ? t("bestWave", { n: p.bestWave }) : t("noRecord")}.`}</p>${btn("play", t("deploy"), "hot deploy")}</div>
<aside><div class="load">${slot(p.main, "main")}${slot(p.side, "side")}</div><div class="offers">${offers(p, o)}</div></aside></div>
<div class="jobs">${[first, first + 1, first + 2].map(card).join("")}<button class="job ${c ? "" : "sel"}" data-act="mode" data-arg="endless" style="background-image:url(ui/m_endless.webp)"><span><b>${t("endless")}</b><small>${p.bestWave ? t("bestWave", { n: p.bestWave }) : t("noRecord")}</small></span>${icon("loop")}</button></div></section>`;
}
export function offers(p: Profile, o: { video: boolean; day: number; now: number }): string {
  const login = p.loginDay !== o.day ? `<div class="offer">${icon("crate")}<div><b>${t("daily")}</b><small>${t("dailyText", { n: (p.login % 7) + 1 })}</small></div>${btn("login", `${icon("credit")}${loginReward(p)}`, "hot")}</div>` : "";
  const left = Math.min(SUPPLY_EVERY, p.supplyAt - o.now);
  // Sans vidéo disponible, l'offre disparaît : aucun bouton sans effet.
  const crate = !o.video ? "" : `<div class="offer">${icon("crate")}<div><b>${t("supply")}</b><small id="crate">${left > 0 ? t("supplyWait", { t: clock(left) }) : t("supplyText", { n: supplyValue(p) })}</small></div>${left > 0 ? "" : btn("supply", icon("video") + t("watch"), "hot")}</div>`;
  return login + crate;
}

const GEAR_ICON = { vest: "health", plate: "armor", pouch: "grenade", scanner: "scrap" } as const;
const STAT_MAX = { damage: 260, rate: 11, mag: 48, range: 1 };
const statsOf = (id: WeaponId, l: number): Record<keyof typeof STAT_MAX, number> => { const d = levelled(WEAPONS[id], l); return { damage: d.damage * d.pellets, rate: d.rate, mag: d.mag, range: Math.max(0.05, 1 - (d.scope ? 0 : d.hip) * 17) }; };
export function armoury(p: Profile, sel: WeaponId): string {
  const row = (id: WeaponId): string => { const l = p.weapons[id]; const eq = p.main === id || p.side === id; return `<button class="item gun ${id === sel ? "sel" : ""}${l ? "" : " no"}" data-act="sel" data-arg="${id}">${shot(id)}<div><b>${t(`w_${id}`)}</b><small>${l ? t("level", { n: l }) + (eq ? `, ${t("equipped").toLowerCase()}` : "") : ""}</small></div>${l ? (eq ? icon("check") : "") : price(WEAPONS[id].cost)}</button>`; };
  const l = p.weapons[sel]; const now = statsOf(sel, l ?? 1); const cost = l ? upgradeCost(l) : WEAPONS[sel].cost;
  const next = l && cost !== null ? statsOf(sel, l + 1) : now;
  const stat = (k: keyof typeof STAT_MAX): string => { const f = (v: number): number => Math.min(1, v / STAT_MAX[k]); return `<div class="stat"><span>${t(`s_${k}`)}</span><div class="bar"><u style="transform:scaleX(${f(next[k])})"></u><i style="transform:scaleX(${f(now[k])})"></i></div><span>${show(k, now[k])}${show(k, next[k]) !== show(k, now[k]) ? `<em>${show(k, next[k])}</em>` : ""}</span></div>`; };
  const show = (k: keyof typeof STAT_MAX, v: number): string => (k === "range" ? String(Math.round(v * 100)) : k === "rate" ? v.toFixed(1) : String(Math.round(v)));
  const eq = p.main === sel || p.side === sel;
  return `<section class="screen page arm">${shell(p, "arm")}<h1 class="sr">${t("armoury")}</h1><div class="body"><div class="shelf">
<h2>${t("main")}</h2>${WEAPON_IDS.filter((i) => WEAPONS[i].slot === "main").map(row).join("")}<h2>${t("side")}</h2>${WEAPON_IDS.filter((i) => WEAPONS[i].slot === "side").map(row).join("")}
<h2>${t("gear")}</h2>${GEAR.map((g) => { const n = p.gear[g.id]; const c = g.cost(n); return `<button class="item" data-act="gear" data-arg="${g.id}">${icon(GEAR_ICON[g.id])}<div><b>${t(`g_${g.id}`)} ${n}/${g.max}</b><small>${t(`gd_${g.id}`)}</small></div>${n >= g.max ? icon("check") : price(c)}</button>`; }).join("")}</div>
<div class="spec"><h2>${t(`w_${sel}`)}</h2>${l ? `<small>${t("level", { n: l })}</small>` : ""}<p>${t(`d_${sel}`)}</p>${stat("damage")}${stat("rate")}${stat("mag")}${stat("range")}<div class="row">${cost === null ? btn("noop", t("max"), "off", "", true) : btn("buy", `${t(l ? "upgrade" : "buy")} ${price(cost)}`, p.credits >= cost ? "hot" : "off", sel)}${l ? (eq ? btn("noop", t("equipped"), "off", "", true) : btn("equip", t("equip"), "", sel)) : ""}</div></div></div></section>`;
}
const missionRow = (m: Mission, i: number, act: boolean): string => `<div class="mission"><b>${missionText(m)}</b><div>${bar(m.have / m.goal)}<small>${Math.min(m.have, m.goal)}/${m.goal}</small></div>${act ? btn("claim", m.claimed ? t("claimed") : `${icon("credit")}${m.reward}`, !m.claimed && m.have >= m.goal ? "hot" : "off", String(i), m.claimed || m.have < m.goal) : ""}</div>`;
export const missions = (p: Profile): string => `<section class="screen page dim">${shell(p, "missions")}<h1>${t("missions")}</h1><div class="list">${p.missions.map((m, i) => missionRow(m, i, true)).join("")}<small>${t("missionsNote")}</small></div></section>`;

export function settings(p: Profile, touch: boolean, inRun: boolean): string {
  const s = p.settings;
  const range = (k: "sens" | "aimSens" | "music" | "sfx" | "fov", a: number, b: number, st: number): string => `<label class="opt"><span>${t(k)}</span><input type="range" data-set="${k}" min="${a}" max="${b}" step="${st}" value="${s[k]}"></label>`;
  const seg = (k: string, vals: [string, string][], cur: string): string => `<div class="seg">${vals.map(([v, l]) => `<button class="${v === cur ? "sel" : ""}" data-act="set" data-arg="${k}:${v}">${l}</button>`).join("")}</div>`;
  const bool = (k: "shake" | "numbers" | "invert" | "autofire"): string => `<div class="opt"><span>${t(k)}</span>${seg(k, [["1", t("on")], ["0", t("off")]], s[k] ? "1" : "0")}</div>`;
  const key = (a: string, b: Key): string => `<div><b>${a}</b><span>${t(b)}</span></div>`;
  return `<section class="screen page dim">${inRun ? `<header>${btn("home", icon("back") + t("back"))}<h1>${t("settings")}</h1></header>` : `${shell(p, "settings")}<h1>${t("settings")}</h1>`}<div class="set">${range("sens", 0.2, 3, 0.05)}${range("music", 0, 1, 0.05)}${range("aimSens", 0.2, 1.6, 0.05)}${range("sfx", 0, 1, 0.05)}${range("fov", 60, 95, 1)}
<div class="opt"><span>${t("quality")}</span>${seg("quality", (["auto", "low", "medium", "high"] as const).map((q) => [q, t(`q_${q}`)]), s.quality)}</div>${bool("shake")}${bool("numbers")}${bool("invert")}${touch ? bool("autofire") : ""}
<div class="opt"><span>${t("lang")}</span>${seg("lang", [["auto", t("q_auto")], ["en", "English"], ["fr", "Français"]], s.lang)}</div>
${touch ? "" : `<div class="keys">${key("WASD / ZQSD", "c_move")}${key(t("mouse"), "c_look")}${key(t("rclick"), "c_aim")}${key("R", "c_reload")}${key("Space", "c_jump")}${key("Shift", "c_sprint")}${key("C", "c_slide")}${key("G", "c_grenade")}${key("X, 1, 2", "c_swap")}${key("P", "c_pause")}</div>`}</div></section>`;
}
export const pause = (): string => `<section class="screen center pause"><h1>${t("paused")}</h1><div class="btns col">${btn("resume", t("resume"), "hot")}${btn("settings", t("settings"))}${btn("quit", t("quit"))}</div></section>`;
export function perks(w: World, touch: boolean): string {
  return `<section class="screen center"><h1>${t("pick")}</h1><div class="cards">${w.offers.map((id, i) => { const n = w.lvl(id); const d = PERKS.find((q) => q.id === id)!; return `<button class="card ${d.rare ? "rare" : ""}" data-act="perk" data-arg="${i}">${icon(id)}<b>${t(`p_${id}`)}</b><span>${t(`pd_${id}`)}</span>${d.rare ? `<em>${t("rare")}</em>` : ""}<small>${n ? `${n}/${d.max}` : ""}</small>${touch ? "" : `<kbd>${i + 1}</kbd>`}</button>`; }).join("")}</div>
<div class="btns">${w.rerolls > 0 ? btn("reroll", icon("reload") + t("reroll")) : ""}</div>${touch ? "" : `<small>${t("pickHint")}</small>`}</section>`;
}
export const downed = (p: Profile, contract: number, video: boolean): string => { const c = reviveCost(contract); return `<section class="screen center"><h1>${t("downed")}</h1><p>${t("reviveText")}</p><div class="btns">${video ? btn("reviveAd", icon("video") + t("reviveAd"), "hot") : ""}${p.credits >= c ? btn("revivePay", icon("credit") + t("revivePay", { n: fmt(c) }), video ? "" : "hot") : ""}${btn("giveUp", t("giveUp"))}</div></section>`; };

export interface EndInfo { won: boolean; mode: Mode; contract: number; pay: Payout; doubled: boolean; canDouble: boolean; missions: Mission[] }
export function results(p: Profile, w: World, e: EndInfo): string {
  const line = (k: Key, v: string): string => `<div class="line"><span>${t(k)}</span><b>${v}</b></div>`;
  const acc = w.fired ? Math.min(100, Math.round((w.landed / w.fired) * 100)) : 0;
  const goal = WEAPON_IDS.filter((i) => !p.weapons[i]).sort((a, b) => WEAPONS[a].cost - WEAPONS[b].cost)[0];
  const total = e.pay.credits * (e.doubled ? 2 : 1);
  return `<section class="screen end ${e.won ? "won" : ""}">${wallet(p)}<div class="left"><h1>${t(e.won ? "won" : "lost")}</h1>${e.pay.record && w.score ? `<div class="rec">${t("record")}</div>` : ""}${line("score", fmt(w.score))}${line("waveReached", `${w.wave}${w.waves === Infinity ? "" : `/${w.waves}`}`)}${line("kills", String(w.kills))}${line("heads", String(w.heads))}${line("accuracy", `${acc} %`)}${line("bestStreak", `x${w.best}`)}${line("time", clock(w.time * 1000))}</div>
<div class="right"><div class="gain"><span>${t("earned")}</span><div class="sum">${icon("credit")}+${fmt(total)}</div>${e.pay.ranks ? `<div class="note">${t("rankUp", { n: fmt(e.pay.rankCredits) })}</div>` : ""}${e.missions.map((m) => `<div class="note">${t("missionDone", { m: missionText(m) })}</div>`).join("")}</div>
${e.doubled ? `<div class="btn off">${icon("check")}${t("doubled")}</div>` : e.canDouble ? btn("double", icon("video") + t("double", { n: fmt(e.pay.credits) }), "hot") : ""}
${goal ? `<div class="aim">${shot(goal)}<div><div class="line"><span>${t("nextGoal", { w: t(`w_${goal}`) })}</span><b>${fmt(Math.min(p.credits, WEAPONS[goal].cost))}/${fmt(WEAPONS[goal].cost)}</b></div>${bar(p.credits / WEAPONS[goal].cost)}</div></div>` : ""}
${btn("again", e.won && e.mode === "contract" ? t("nextContract") : t("again"), e.canDouble && !e.doubled ? "" : "hot")}<div class="two">${btn("arm", icon("gun") + t("armoury"))}${btn("home", t("menu"))}</div></div></section>`;
}
