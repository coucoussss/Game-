/** Chef d'orchestre : écrans, boucle de jeu, son, récompenses et publicités. */
import { AudioBox } from "./audio/audio";
import { DT, World, type Event } from "./core/world";
import { Nav } from "./core/nav";
import { MISSIONS } from "./data/missions";
import { MAPS } from "./data/maps";
import { SUPPLY_EVERY, buyGear, buyWeapon, claimLogin, claimMission, dayOf, equip, parse, refresh, reviveCost, settle, supplyValue, type GearId, type Profile, type Settings } from "./core/profile";
import type { WeaponId } from "./data/weapons";
import { Platform } from "./platform/sdk";
import { loadExtra } from "./render/assets";
import { Stage, type Quality } from "./render/stage";
import { Hud } from "./ui/hud";
import { fmt, setLang, t, type Key } from "./ui/i18n";
import { Controls, type Action } from "./ui/input";
import * as M from "./ui/menus";

type Screen = "brief" | "home" | "arm" | "missions" | "settings" | "play" | "pause" | "perks" | "downed" | "end";
const KEY = "rustfall";
const $ = <T extends HTMLElement>(id: string): T => document.getElementById(id) as T;

export class Game {
  screen: Screen = "home";
  profile: Profile;
  world: World | null = null;
  readonly controls: Controls;
  readonly hud = new Hud($("hud"));
  private back: Screen = "home";
  private pick: M.Pick = { mode: "mission", index: 0, arena: 0, hard: false }; private sel: WeaponId = "ak";
  private nav: Nav | null = null; private navOf: unknown = null;
  /** Chargement en cours d'une carte : le décor n'est plus dessiné. */
  private loading = false; private token = 0;
  private acc = 0; private last = 0; private lastX = 0; private lastZ = 0;
  private endT = 0; private info: M.EndInfo | null = null;
  private adBreak = false;
  private busy = false;
  private tips: Key[] = []; private tipT = 0;
  private slowT = 0; private frames = 0; private settleT = 3;
  private heart = 0; private tick = 0; private step = 0;
  private toastT = 0;

  constructor(readonly stage: Stage, readonly sdk: Platform, readonly audio: AudioBox) {
    this.profile = parse(sdk.read(KEY));
    this.controls = new Controls($("view"), $("touch"), () => this.profile.settings, () => stage.camera.fov / this.profile.settings.fov);
    this.controls.onAction = (a) => this.action(a);
    this.controls.onUnlock = () => { if (this.screen === "play") this.pause(); };
    this.controls.onLock = () => this.hud.lock(false);
    this.pick.index = Math.min(MISSIONS.length, this.profile.contract) - 1;
    stage.onShell = () => audio.play("shell", { v: 0.22, vary: 0.3, gap: 0.05 });
    stage.onKnock = (x, y, z, v) => audio.play(v > 4 ? "bounce" : "land", { v: Math.min(0.55, 0.08 + v * 0.05), rate: 0.75, vary: 0.35, gap: 0.05, x, y, z });
    sdk.onMute = () => this.sound();
    this.applySettings(); this.newDay();
    const ui = $("ui");
    ui.addEventListener("click", (e) => { const b = (e.target as HTMLElement).closest<HTMLButtonElement>("[data-act]"); if (b && !b.disabled) void this.act(b.dataset.act!, b.dataset.arg ?? ""); });
    ui.addEventListener("pointerover", (e) => { if (e.pointerType === "mouse" && (e.target as HTMLElement).closest(".btn, .item, .card, .job, .slot, .tabs button")) audio.play("uihover", { v: 0.25, gap: 0.05, wet: 0 }); });
    ui.addEventListener("input", (e) => { const i = e.target as HTMLInputElement; const k = i.dataset.set as "sens" | undefined; if (k) { this.profile.settings[k] = Number(i.value); this.applySettings(false); this.save(); } });
    // Menus : la vue suit légèrement la souris ; dans l'armurerie, on fait tourner l'arme en glissant.
    let drag = -1;
    ui.addEventListener("pointerdown", (e) => { if (this.screen === "arm" && !(e.target as HTMLElement).closest("button, .shelf, .spec, nav")) drag = e.pointerId; });
    addEventListener("pointermove", (e) => { if (this.screen === "play") return; if (e.pointerType === "mouse") stage.peek(e.clientX / innerWidth - 0.5, e.clientY / innerHeight - 0.5); if (drag === e.pointerId) stage.spin(e.movementX * 0.009, e.movementY * 0.006); });
    for (const k of ["pointerup", "pointercancel"] as const) addEventListener(k, (e) => { if (e.pointerId === drag) drag = -1; });
    addEventListener("pointerdown", () => void audio.unlock().then(() => this.moodSound()), { capture: true });
    addEventListener("keydown", () => void audio.unlock(), { capture: true });
    addEventListener("resize", () => stage.resize());
    document.addEventListener("visibilitychange", () => { if (document.hidden && this.screen === "play") this.pause(); this.sound(); });
    addEventListener("blur", () => { if (this.screen === "play") this.pause(); });
    $("view").addEventListener("webglcontextlost", (e) => { e.preventDefault(); this.save(); if (this.screen === "play") this.pause(); this.toast(t("contextLost"), 60); });
    this.show("home");
    requestAnimationFrame((n) => { this.last = n; this.frame(n); });
  }

  // ───────────── Réglages et sauvegarde ─────────────
  save(): void { this.sdk.write(KEY, JSON.stringify(this.profile)); }
  private today(): number { return dayOf(Date.now(), new Date().getTimezoneOffset()); }
  private newDay(): void { if (refresh(this.profile, this.today())) this.save(); }
  private sound(): void { this.audio.mute(this.sdk.muted || this.adBreak || document.hidden); }
  private applySettings(quality = true): void {
    const s = this.profile.settings;
    this.stage.fov = s.fov; this.stage.shakeScale = s.shake ? 1 : 0; this.audio.volumes(s.sfx, s.music);
    if (!quality) return;
    const small = this.controls.touch || this.sdk.device === "mobile" || this.sdk.device === "tablet";
    const q: Quality = s.quality === "auto" ? (small ? "medium" : "high") : s.quality;
    this.stage.scale = 1; this.settleT = 2; this.frames = 0; this.slowT = 0;
    if (q !== this.stage.quality || !this.ready) this.stage.setQuality(q); else this.stage.resize();
    this.ready = true;
    setLang(s.lang === "auto" ? this.sdk.locale : s.lang);
    $("rot").textContent = t("rotate"); this.controls.relabel();
  }
  private ready = false;

  // ───────────── Écrans ─────────────
  private get video(): boolean { return this.sdk.rewardedReady; }
  show(s: Screen): void {
    this.screen = s;
    const p = this.profile; const w = this.world; const ui = $("ui");
    const top = ui.querySelector(".shelf")?.scrollTop ?? 0; const left = ui.querySelector(".jobs")?.scrollLeft ?? -1;
    this.controls.setActive(s === "play");
    this.hud.lock(s === "play" && !this.controls.touch && !this.controls.locked && !this.controls.free);
    $("hud").hidden = s !== "play";
    ui.innerHTML = s === "home" ? M.home(p, this.pick, { video: this.video, day: this.today(), now: Date.now() })
      : s === "brief" ? M.brief(this.pick, p, this.controls.touch) : s === "arm" ? M.armoury(p, this.sel) : s === "missions" ? M.missions(p) : s === "settings" ? M.settings(p, this.controls.touch, !!w && !this.info)
      : s === "pause" ? M.pause() : s === "perks" && w ? M.perks(w, this.controls.touch) : s === "downed" && w ? M.downed(p, w.config.tier, this.video) : s === "end" && w && this.info ? M.results(p, w, this.info) : "";
    const shelf = ui.querySelector(".shelf"); if (shelf) shelf.scrollTop = top;
    const jobs = ui.querySelector<HTMLElement>(".jobs"); if (jobs) { const q = jobs.querySelector<HTMLElement>(".sel"); if (left >= 0 && !this.recenter) jobs.scrollLeft = left; else if (q) jobs.scrollLeft = q.offsetLeft - (jobs.clientWidth - q.offsetWidth) / 2; this.recenter = false; }
    ui.style.pointerEvents = s === "play" ? "none" : "";
    this.sdk.gameplay(s === "play" && !this.adBreak);
    // Derrière les menus : la carte déjà chargée, à l'heure de la mission choisie si c'est la même.
    if (s === "home" || s === "missions" || s === "arm") { const q = M.placeOf(this.pick); this.stage.mood(q.map === this.stage.map.id ? q.mood : MAPS[this.stage.map.id].mood); }
    this.moodSound(); this.audio.muffle(s === "pause" || s === "downed");
  }
  private recenter = true;
  private tension(w: World): 1 | 2 | 3 { return w.boss && w.boss.state !== "dead" ? 3 : w.mission ? (w.enemies.some((e) => e.state !== "dead" && e.mind === "fight" && e.lost < 5) ? 2 : 1) : w.breakT > 0 ? 1 : 2; }
  private moodSound(): void { const w = this.world; this.audio.mood(this.screen === "play" && w ? this.tension(w) : this.screen === "perks" ? 1 : 0); }
  toast(s: string, secs = 2.6): void { const e = $("toast"); e.textContent = s; e.classList.add("on"); this.toastT = secs; }
  private pause(): void { if (this.screen !== "play") return; this.show("pause"); this.controls.unlock(); }
  private resume(): void { this.show("play"); this.controls.lock(); }

  private async act(a: string, arg: string): Promise<void> {
    if (this.busy) return;
    const p = this.profile;
    if (a !== "perk") this.audio.play("ui", { v: 0.5, wet: 0 });
    const inRun = (): boolean => !!this.world && this.world.phase === "play" && !this.info;
    const bought = (ok: boolean): void => { if (ok) { this.audio.play("buy", { v: 0.8, wet: 0 }); this.save(); } else { this.audio.play("dry", { wet: 0 }); this.toast(t("notEnough")); } this.show("arm"); };
    switch (a) {
      case "mode": this.pick.mode = arg as M.Pick["mode"]; this.recenter = true; this.show("home"); break;
      case "pickm": this.pick = { ...this.pick, mode: "mission", index: Math.max(0, Math.min(Math.min(p.contract, MISSIONS.length) - 1, Number(arg) || 0)) }; this.pick.hard &&= !!((p.stars[MISSIONS[this.pick.index]!.id] ?? 0) & 1); this.show("home"); break;
      case "picka": this.pick = { ...this.pick, mode: "endless", arena: Number(arg) }; this.show("home"); break;
      case "hard": this.pick.hard = arg === "1"; this.show("home"); break;
      case "play": await this.deploy(); break;
      case "begin": this.start(); break;
      case "again": {
        const i = this.info; if (i?.won && this.pick.mode === "mission" && this.pick.index + 1 < MISSIONS.length) { this.pick.index++; this.pick.hard &&= !!((p.stars[MISSIONS[this.pick.index]!.id] ?? 0) & 1); this.recenter = true; }
        await this.between(); await this.deploy(); break;
      }
      case "home": if (this.screen === "settings" && inRun()) this.show(this.back); else { this.world = null; this.info = null; this.newDay(); this.show("home"); } break;
      case "arm": this.sel = (arg as WeaponId) || p.main; this.world = null; this.info = null; this.show("arm"); break;
      case "missions": this.world = null; this.info = null; this.show("missions"); break;
      case "settings": this.back = this.screen; this.show("settings"); break;
      case "sel": this.sel = arg as WeaponId; this.show("arm"); break;
      case "buy": bought(buyWeapon(p, arg as WeaponId)); break;
      case "equip": equip(p, arg as WeaponId); this.audio.play("swap", { wet: 0 }); this.save(); this.show("arm"); break;
      case "gear": bought(buyGear(p, arg as GearId)); break;
      case "claim": if (claimMission(p, Number(arg))) { this.audio.play("buy", { wet: 0 }); this.save(); } this.show("missions"); break;
      case "login": if (claimLogin(p, this.today())) { this.audio.play("buy", { wet: 0 }); this.save(); } this.show("home"); break;
      case "set": {
        const [k, v] = arg.split(":") as [keyof Settings, string]; const s = p.settings as unknown as Record<string, unknown>;
        s[k] = k === "quality" || k === "lang" ? v : v === "1"; this.applySettings(k === "quality" || k === "lang"); this.save(); this.show("settings"); break;
      }
      case "resume": this.resume(); break;
      case "quit": this.finish(false); break;
      case "perk": this.perk(Number(arg)); break;
      case "reroll": if (this.world?.reroll()) this.show("perks"); break;
      case "giveUp": this.finish(false); break;
      case "revivePay": { const w = this.world; const c = reviveCost(w?.config.tier ?? 1); if (w && !w.revived && p.credits >= c) { p.credits -= c; this.save(); this.revive(); } break; }
      case "reviveAd": if (await this.reward()) this.revive(); else this.show("downed"); break;
      case "supply": if (p.supplyAt <= Date.now() && await this.reward()) { const g = supplyValue(p); p.credits += g; p.supplyAt = Date.now() + SUPPLY_EVERY; this.save(); this.audio.play("buy", { wet: 0 }); this.toast(t("adThanks", { n: fmt(g) })); } this.show("home"); break;
      case "double": { const i = this.info; if (!i || i.doubled || !i.canDouble) break; if (await this.reward()) { i.doubled = true; p.credits += i.pay.credits; this.save(); this.audio.play("buy", { wet: 0 }); this.toast(t("adThanks", { n: fmt(i.pay.credits) })); } else i.canDouble = this.video; this.show("end"); break; }
      default: break;
    }
  }

  // ───────────── Publicités ─────────────
  private async withAd<T>(f: (onStart: () => void) => Promise<T>): Promise<T> {
    this.busy = true;
    try { return await f(() => { this.adBreak = true; this.sound(); }); }
    finally { this.busy = false; this.adBreak = false; this.sound(); }
  }
  /** Vidéo choisie par le joueur ; la récompense n'est versée que si elle a été vue en entier. */
  private async reward(): Promise<boolean> {
    this.sawVideo = true;
    const ok = await this.withAd((s) => this.sdk.rewarded(s));
    if (!ok) { this.sawVideo = false; this.toast(t("adNone")); }
    return ok;
  }
  private sawVideo = false;
  /** Annonce de transition, sautée si le joueur vient de regarder une vidéo. */
  private async between(): Promise<void> { if (this.sawVideo) { this.sawVideo = false; return; } await this.withAd((s) => this.sdk.midgame(s)); }

  // ───────────── Partie ─────────────
  /** Ce qu'il reste à charger avant de jouer la partie choisie. */
  private needs(): Parameters<typeof loadExtra>[0] {
    const { map } = M.placeOf(this.pick); const p = this.profile; const st = this.stage;
    return { ...(map !== st.map.id && { map }), guns: !st.view.has(p.main) || !st.view.has(p.side), people: !st.people && this.pick.mode === "mission" && MISSIONS[this.pick.index]!.goals.some((g) => g.k === "rescue") };
  }
  /** Prépare la zone, puis lance la partie. Si tout est déjà là, on joue aussitôt. */
  private async deploy(): Promise<void> {
    const n = this.needs(); this.world = null; this.info = null;
    if (!n.map && !n.guns && !n.people) { this.start(); return; }
    const mine = ++this.token; this.show("brief"); this.sdk.loadingStart();
    try {
      const got = await loadExtra(n, (k) => { const e = document.getElementById("loadbar"); if (e) e.style.transform = `scaleX(${(k * 0.92).toFixed(3)})`; });
      await new Promise((r) => setTimeout(r, 30)); this.loading = true;
      if (got.map) await this.stage.enter(got.map);
      if (got.guns) await this.stage.addGuns(got.guns);
      if (got.people) await this.stage.addPeople(got.people);
    } catch (e) { console.error(e); if (mine === this.token) { this.toast(t("failed"), 5); this.show("home"); } return; }
    finally { this.loading = false; this.sdk.loadingStop(); this.settleT = 2; }
    if (mine !== this.token || this.screen !== "brief") return;
    const bar = document.getElementById("loadbar"); if (bar) bar.style.transform = "scaleX(1)";
    const tx = document.getElementById("loadtext"); if (tx) tx.textContent = t("ready");
    // Un geste du joueur est nécessaire pour capturer la souris.
    document.getElementById("go")!.hidden = false; this.stage.mood(M.placeOf(this.pick).mood);
  }
  start(): void {
    const p = this.profile; const k = this.pick; const st = this.stage;
    if (this.navOf !== st.level) { this.nav = new Nav(st.level); this.navOf = st.level; }
    const w = (this.world = new World({
      mode: k.mode, mission: k.mode === "mission" ? MISSIONS[k.index]! : null, tier: M.tierFor(k, p), seed: (Math.random() * 2 ** 31) | 0, main: p.main, side: p.side, levels: p.weapons,
      bonusHp: p.gear.vest * 12, bonusGrenades: p.gear.pouch, bonusArmor: p.gear.plate * 0.04,
    }, st.map.data, { level: st.level, nav: this.nav! }));
    this.info = null; this.endT = 0; this.acc = 0; this.lastX = w.p.x; this.lastZ = w.p.z; this.sawVideo = false;
    Object.assign(this.controls.state, { yaw: w.p.yaw, pitch: 0 });
    this.stage.mood(M.placeOf(k).mood); this.stage.reset(w); this.hud.reset();
    this.tips = p.taught ? [] : this.controls.touch ? ["tt_move", "tt_sprint", "tt_shoot", "t_head", "t_barrel"] : ["t_move", "t_sprint", "t_shoot", "t_head", "t_grenade", "t_barrel"];
    this.tipT = 0.4; this.resume();
  }
  private perk(i: number): void { const w = this.world; if (this.screen !== "perks" || !w?.choose(i)) return; this.audio.play("pickup", { wet: 0 }); this.resume(); }
  private revive(): void { const w = this.world; if (!w || w.phase !== "dead" || w.revived) return; w.revive(); this.endT = 0; this.stage.view.hands(); this.sawVideo = true; this.resume(); }
  private finish(won: boolean): void {
    const w = this.world; if (!w || this.info) return;
    const p = this.profile;
    const before = p.missions.map((m) => m.have >= m.goal);
    const bosses = this.bosses; this.bosses = 0;
    const m = w.mission; const got = won && m ? 1 | (m.found === m.caches.length ? 2 : 0) | (w.time <= m.def.par ? 4 : 0) : 0;
    const pay = settle(p, { won, endless: !m, mission: this.pick.index, hard: this.pick.hard, stars: got, tier: w.config.tier, goals: m ? m.index : Math.max(0, w.wave - 1), caches: m?.found ?? 0, wave: w.wave, score: w.score, scrap: w.scrap, kills: w.kills, heads: w.heads, streak: w.best, bosses });
    if (won || w.wave >= 2 || w.kills > 8) p.taught = true;
    this.info = { won, pick: { ...this.pick }, got, pay, doubled: false, canDouble: this.video && pay.credits >= 20 && !this.sawVideo, missions: p.missions.filter((q, i) => q.have >= q.goal && !before[i]), timeUp: w.failed === "time" };
    this.save(); this.controls.unlock(); this.show("end");
    this.audio.play(won ? "clear" : "lose", { v: 0.9, wet: 0 });
    if (won || pay.ranks) this.sdk.happy();
  }
  private bosses = 0;

  private action(a: Action): void {
    const w = this.world;
    if (a.startsWith("pick")) { if (this.screen === "perks") this.perk(Number(a.at(-1))); return; }
    if (a === "pause") { if (this.screen === "play") this.pause(); else if (this.screen === "pause") this.resume(); return; }
    if (this.screen !== "play" || !w) return;
    if (a === "reload") w.reload(); else if (a === "grenade") w.throwGrenade(); else if (a === "swap") w.swap(); else if (a === "slot0") w.swap(0); else if (a === "slot1") w.swap(1);
  }

  /** Tactile : tire quand le viseur est sur un robot visible, avec un léger rappel vers la cible. */
  private assist(w: World): void {
    const c = this.controls; const s = c.state; const d = w.gun.def;
    if (!c.touch) return;
    let best = 1e9; let on = false; let ax = 0; let ay = 0;
    for (const e of w.enemies) {
      if (e.state === "dead" || e.state === "spawn") continue;
      const dx = e.x - w.p.x; const dz = e.z - w.p.z; const dist = Math.hypot(dx, dz);
      if (dist > Math.min(45, d.range)) continue;
      const cy = e.def.id === "drone" ? e.y : e.y + e.def.height * 0.62;
      const yaw = Math.atan2(-dx, -dz); const pitch = Math.atan2(cy - w.eyeY, dist);
      const da = Math.atan2(Math.sin(yaw - s.yaw), Math.cos(yaw - s.yaw)); const dp = pitch - s.pitch;
      const rx = (e.def.radius + 0.16) / dist; const ry = (e.def.height * 0.5 + 0.12) / dist;
      const m = Math.hypot(da / (rx * 3.2), dp / (ry * 2.2));
      if (m > 1 || m > best || !w.level.clear(w.p.x, w.eyeY, w.p.z, e.x, cy, e.z)) continue;
      best = m; ax = da; ay = Math.abs(dp) > ry * 0.7 ? dp : 0; on = Math.abs(da) < rx && Math.abs(dp) < ry;
    }
    if (best <= 1) { s.yaw += ax * 0.055; s.pitch += ay * 0.05; }
    c.autoFire = this.profile.settings.autofire && on && (d.auto || ++this.step % 2 === 0);
  }

  // ───────────── Boucle ─────────────
  private frame(now: number): void {
    requestAnimationFrame((n) => this.frame(n));
    const real = (now - this.last) / 1000; this.last = now;
    if (document.hidden || this.adBreak) return;
    const dt = Math.min(0.1, Math.max(0, real));
    this.governor(real);
    if (this.toastT > 0 && (this.toastT -= dt) <= 0) $("toast").classList.remove("on");
    if ((this.tick += dt) > 1) { this.tick = 0; this.second(); }
    const w = this.world; const s = this.screen;
    if (this.loading) return;
    if (w && w.data === this.stage.map.data && (s === "play" || s === "pause" || s === "perks" || s === "downed" || s === "end" || (s === "settings" && !this.info))) {
      const live = s === "play" && (this.controls.touch || this.controls.locked || this.controls.free);
      if (live) this.simulate(w, dt);
      const c = this.controls.state; const k = this.acc / DT;
      this.stage.bare = s === "end"; this.stage.soft = s !== "play";
      this.stage.draw(w, s === "play" || s === "end" ? dt : 0, c, { x: this.lastX + (w.p.x - this.lastX) * k, z: this.lastZ + (w.p.z - this.lastZ) * k });
      const q = w.mission?.prompt; const goal = w.mission?.goal; const g = w.gun;
      this.controls.offerUse(!!q);
      this.controls.showState(w.guns[1 - w.slot]!.def.id, w.grenadeCount, !q ? "" : q.kind === "use" ? (goal?.k === "use" ? goal.what : "hand") : ({ hostage: "hostage", cache: "crate", ammo: "rate" } as const)[q.kind], !g.reload && g.reserve !== 0 && g.ammo <= w.magOf(g) * 0.25);
      if (!$("hud").hidden) this.hud.update(w, dt, this.stage.camera, this.profile.settings.numbers);
      Object.assign(this.audio.ear, { x: w.p.x, y: w.eyeY, z: w.p.z, yaw: c.yaw });
    } else if (s === "arm" && this.stage.view.has(this.sel)) this.stage.showcase(this.sel, dt);
    else this.stage.idle(dt, s !== "home");
  }
  private fetching = false;
  /** Les autres armes se chargent en arrière-plan une fois le menu affiché ; sur téléphone, seulement si l'armurerie s'ouvre. */
  private async spare(): Promise<void> {
    if (this.fetching || this.stage.view.has("m4") || this.screen === "play" || this.screen === "brief" || (this.controls.touch && this.screen !== "arm") || this.idleT++ < 2) return;
    this.fetching = true;
    try { const g = await loadExtra({ guns: true, people: false }, () => undefined); const busy = (): boolean => ["play", "brief"].includes(this.screen) || this.loading; while (busy()) await new Promise((r) => setTimeout(r, 400)); if (g.guns && !this.stage.view.has("m4")) { this.loading = true; try { await this.stage.addGuns(g.guns); } finally { this.loading = false; this.settleT = 2; } } } catch { /* on réessaiera au déploiement */ }
    this.fetching = this.stage.view.has("m4");
  }
  private idleT = 0;
  private second(): void {
    void this.spare(); const w = this.world; if (this.screen === "play" && w) { const k = this.tension(w); if (k !== this.lastTension) { this.lastTension = k; this.audio.mood(k); } }
    if (this.screen !== "home") return;
    // Le compte à rebours et l'apparition d'une vidéo se rafraîchissent sans redessiner l'écran.
    const e = document.querySelector<HTMLElement>(".offers"); if (!e) return;
    const h = M.offers(this.profile, { video: this.video, day: this.today(), now: Date.now() });
    if (h !== this.lastOffers) { this.lastOffers = h; e.innerHTML = h; }
  }
  private lastOffers = ""; private lastTension = 0;

  simulate(w: World, dt: number): void {
    this.acc += dt;
    let n = 0;
    while (this.acc >= DT && n++ < 7) {
      this.acc -= DT; this.lastX = w.p.x; this.lastZ = w.p.z;
      this.assist(w); w.step(this.controls.sample());
      this.drain(w);
      if (w.phase !== "play") break;
    }
    if (n > 7) this.acc = 0;
    if (w.phase === "perks") { this.acc = 0; this.show("perks"); this.controls.unlock(); return; }
    if (w.phase === "dead" || w.phase === "won") {
      this.acc = 0; this.lastX = w.p.x; this.lastZ = w.p.z;
      if ((this.endT += dt) > (w.phase === "won" ? 2.4 : 1.3)) {
        const offer = w.phase === "dead" && !w.revived && (w.wave >= 2 || (w.mission && w.time > 25)) && (this.video || this.profile.credits >= reviveCost(w.config.tier));
        if (offer) { this.show("downed"); this.controls.unlock(); } else this.finish(w.phase === "won");
      }
      return;
    }
    const low = w.p.hp / w.p.max < 0.3;
    if (low && (this.heart -= dt) <= 0) { this.heart = 0.95; this.audio.play("heart", { v: 0.8, wet: 0 }); }
    if (this.tips.length && (this.tipT -= dt) <= 0) { this.hud.tip(this.tips.shift()!, 5.5); this.tipT = 8; }
  }

  private drain(w: World): void { for (const e of w.events) { this.stage.event(w, e); this.hear(w, e); this.tell(w, e); } w.events.length = 0; }
  private hear(w: World, e: Event): void {
    const a = this.audio; const at = (id: number): { x: number; y: number; z: number } => { const q = w.enemies.find((o) => o.id === id); return q ? { x: q.x, y: q.y + 1, z: q.z } : { x: w.p.x, y: 1, z: w.p.z }; };
    switch (e.k) {
      case "shot": a.play(e.weapon === "ak" ? `ak${1 + ((Math.random() * 3) | 0)}` : e.weapon === "m4" ? `m4${1 + ((Math.random() * 2) | 0)}` : e.weapon, { v: w.gun.def.quiet ? 0.7 : 1.15, vary: 0.05, wet: w.gun.def.quiet ? 0.35 : this.stage.yard.indoor ? 1.9 : 1 }); if (e.weapon === "sniper") setTimeout(() => a.play("bolt", { v: 0.6 }), 340); if (e.weapon === "shotgun") setTimeout(() => a.play("bolt", { v: 0.55, rate: 1.2 }), 280); break;
      case "empty": a.play("dry", { v: 0.7 }); break;
      case "reload": {
        const g = w.gun; if (g.def.shells) break; const wait = (k: number, f: () => void): void => { setTimeout(() => { if (this.screen === "play" && w.gun === g && g.reload > 0) f(); }, e.time * 1000 * k); };
        if (g.def.id === "revolver") { a.play("magout", { v: 0.6, rate: 1.25 }); wait(0.24, () => a.play("shells", { v: 0.7 })); wait(0.6, () => a.play("magin", { v: 0.7, rate: 1.2 })); wait(0.85, () => a.play("swap", { v: 0.7, rate: 1.4 })); break; }
        wait(0.18, () => a.play("magout", { v: 0.7 })); wait(0.64, () => a.play("magin", { v: 0.85 })); if (g.def.slot === "main") wait(0.82, () => a.play("bolt", { v: 0.6 })); break;
      }
      case "shell": a.play("shellin", { v: 0.75, vary: 0.12, wet: 0.3 }); break;
      case "melee": if (e.hit) a.play("thud", { v: 1 }); else a.play("whoosh", { v: 0.7 }); break;
      case "suspect": a.play("query", { v: 0.75, gap: 0.6, ...at(e.id) }); break;
      case "spotted": a.play("alert", { v: 0.8, gap: 0.5, ...at(e.id) }); break;
      case "alarm": a.play("wave", { v: 0.6, wet: 0 }); break;
      case "boss": a.play("boss", { v: 0.85, wet: 0 }); break;
      case "goalDone": a.play("clear", { v: 0.6, wet: 0 }); break;
      case "cache": a.play("crate", { v: 0.8 }); a.play("buy", { v: 0.4, wet: 0 }); break;
      case "freed": a.play("cut", { v: 0.8 }); break;
      case "used": a.play(e.what === "power" ? "powerup" : "beep", { v: 0.8, x: e.x, y: 1, z: e.z }); break;
      case "door": a.play("door", { v: 0.7, rate: e.open ? 1 : 0.88, x: e.x, y: 1.2, z: e.z, gap: 0.1 }); break;
      case "unlock": a.play("powerup", { v: 0.7, rate: 0.7, gap: 0.5 }); break;
      case "friendly": a.play("hurt", { v: 0.6, rate: 1.25, x: e.x, y: 1.4, z: e.z }); break;
      case "fail": a.play("lose", { v: 0.8, wet: 0 }); break;
      case "reloaded": if (w.gun.def.shells || w.gun.def.slot === "side" && w.gun.def.id !== "revolver") a.play("bolt", { v: 0.6, rate: w.gun.def.slot === "side" ? 1.25 : 1 }); break;
      case "swap": a.play("swap", { v: 0.6 }); break;
      case "hit": a.play(e.head ? "ding" : `clang${1 + ((Math.random() * 3) | 0)}`, { v: e.head ? 0.75 : 0.42, gap: 0.03, wet: 0.3 }); break;
      case "kill": a.play("kill", { v: 0.75, wet: 0.2 }); a.play("boomsmall", { v: 0.8, x: e.x, y: 1, z: e.z }); break;
      case "enemyShot": a.play("robot", { v: 0.85, rate: e.type === "heavy" || e.type === "boss" ? 0.72 : e.type === "elite" ? 1.25 : 1, x: e.x, y: e.y, z: e.z, gap: 0.035 }); break;
      case "warn": a.play("warn", { v: 0.6, gap: 0.12, ...at(e.id) }); break;
      case "swipe": a.play("servo", { v: 1, ...at(e.id) }); break;
      case "spawn": a.play("mech", { v: 0.7, gap: 0.15, x: e.x, y: e.y, z: e.z }); break;
      case "whiz": a.play("whiz", { v: 0.6, gap: 0.08, x: e.x, y: e.y, z: e.z }); break;
      case "hurt": a.play("hurt", { v: Math.min(1, 0.45 + e.dmg / 40), gap: 0.06, wet: 0 }); break;
      case "boom": a.play(e.r < 3 ? "boomsmall" : "boom", { v: 1.5, x: e.x, y: e.y, z: e.z, gap: 0.05 }); break;
      case "throw": a.play("swap", { v: 0.5, rate: 1.3 }); break;
      case "bounce": a.play("bounce", { v: 0.7, x: e.x, y: e.y, z: e.z }); break;
      case "arc": a.play("zap", { v: 0.35, gap: 0.12 }); break;
      case "wave": a.play(e.boss ? "boss" : "wave", { v: 0.75, wet: 0 }); break;
      case "clear": a.play("clear", { v: 0.6, wet: 0 }); break;
      case "bossPhase": a.play("boss", { v: 0.7 }); break;
      case "pickup": a.play("pickup", { v: 0.8, wet: 0 }); break;
      case "step": a.play(`step${1 + ((Math.random() * 4) | 0)}`, { v: e.sprint ? 0.42 : 0.26, vary: 0.2, wet: 0.4 }); break;
      case "land": a.play("land", { v: Math.min(0.8, e.v * 0.1) }); break;
      case "slide": a.play("slide", { v: 0.6 }); break;
      default: break;
    }
  }
  private tell(w: World, e: Event): void {
    const h = this.hud; const m = w.mission;
    switch (e.k) {
      case "hit": h.hit(e.head, e.kill); if (this.profile.settings.numbers) h.number(e.dmg, e.x, e.y, e.z, e.head, e.crit); break;
      case "kill": h.feed(`${w.meleeT > 0 && e.head ? `${t("silent")} ` : e.head ? `${t("headshot")} ` : ""}+${e.score}`, e.head); if (e.type === "boss") { this.bosses++; this.sdk.happy(); } break;
      case "hurt": h.hurt(e.dir, e.dmg); break;
      case "goal": if (m?.goal) h.banner(M.goalText(m.def, m.goal), e.n ? t("newObj") : t("mission", { n: this.pick.index + 1 })); break;
      case "goalDone": h.banner(t("objDone")); break;
      case "boss": if (m) h.banner(t("bossOn")); break;
      case "alarm": h.tip("alarm", 4); break;
      case "cache": this.toast(t("cacheGot", { n: e.n, m: m?.caches.length ?? 0, c: 45 + 6 * Math.round(w.config.tier) })); break;
      case "freed": h.tip("freed", 4); break;
      case "used": if (e.what === "bomb") h.tip("bombSet", 3.5); break;
      case "unlock": h.tip("doorOpen", 4); break;
      case "friendly": this.toast(t("friendlyHit")); break;
      case "wave": h.banner(e.boss ? t("bossIn") : t("wave", { n: e.n })); this.audio.mood(e.boss ? 3 : 2); break;
      case "clear": h.banner(t("cleared")); this.audio.mood(1); break;
      default: break;
    }
  }

  /** Si l'appareil peine, on baisse la définition, puis la qualité. Jamais l'inverse : pas d'aller-retour visible. */
  private governor(real: number): void {
    if (this.profile.settings.quality !== "auto" || real > 6) return;
    if (this.settleT > 0) { this.settleT -= real; return; }
    // Un à-coup isolé (chargement, changement d'onglet) pèse peu : seule une lenteur durable compte.
    this.frames++; this.slowT += Math.min(real, 0.3);
    if (this.slowT < 2.5) return;
    const ms = (this.slowT / this.frames) * 1000; this.frames = 0; this.slowT = 0;
    if (ms < 21.5) return;
    // On coupe d'abord les effets coûteux ; la définition ne baisse qu'un peu, et l'agrandissement reste lissé.
    const st = this.stage;
    if (ms > 90 && st.quality !== "low") { st.scale = 0.77; st.setQuality("low"); }
    else if (st.scale > 0.9 && ms < 30) { st.scale = 0.85; st.resize(); }
    else if (st.quality !== "low") { st.scale = 1; st.setQuality(st.quality === "high" && ms < 45 ? "medium" : "low"); }
    else if (st.scale > 0.78) { st.scale = 0.77; st.resize(); }
    this.settleT = 2;
  }
}
