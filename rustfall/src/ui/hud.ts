import * as THREE from "three";
import type { World } from "../core/world";
import type { PerkId } from "../data/perks";
import { icon } from "./icons";
import { fmt, t, type Key } from "./i18n";
import { goalText } from "./menus";
import type { Target } from "../core/mission";

/** Affichage en jeu : n'écrit dans la page que ce qui a changé. */
export class Hud {
  private readonly e: Record<string, HTMLElement> = {};
  private readonly was = new Map<string, string>();
  private hitT = 0; private redT = 0; private tipT = 0; private shown = 0;
  private readonly dirs: { el: HTMLElement; a: number; t: number }[] = [];
  private readonly nums: { el: HTMLElement; p: THREE.Vector3; t: number; vx: number }[] = [];
  private readonly marks: HTMLElement[] = []; private readonly sus: HTMLElement[] = [];
  private readonly v = new THREE.Vector3();
  constructor(root: HTMLElement) {
    root.innerHTML = `<div id="vig"></div><div id="red"></div><div id="scope" hidden></div><div id="nums"></div><div id="marks"></div><div id="dirs"></div>
<div id="cross"><i class="h l"></i><i class="h r"></i><i class="v u"></i><i class="v d"></i><i class="c"></i></div><div id="hitm">${[45, 135, 225, 315].map((a) => `<i style="transform:rotate(${a}deg) translateX(8px);transform-origin:0 50%"></i>`).join("")}</div>
<div id="info"><b></b><span></span><div class="bar" hidden><i></i></div></div><div id="clock" hidden></div><div id="act" hidden><kbd>E</kbd><span></span><div class="bar"><i></i></div></div><div id="sus"></div><div id="bossbar" hidden><span></span><div class="bar"><i></i></div></div><div id="score"><b></b><span></span></div><div id="combo" hidden><span></span><div class="bar"><i></i></div></div>
<div id="life"><div id="perks"></div><div class="n"><b></b></div><div class="bar"><i></i></div></div><div id="ammo"><div class="n"></div><div class="g"></div></div>
<div id="feed"></div><div id="ban"><b></b><span></span></div><div id="hint" hidden><span></span><div class="bar"><i></i></div></div><div id="tip" hidden></div><div id="lockmsg" hidden></div>`;
    for (const el of root.querySelectorAll<HTMLElement>("[id]")) this.e[el.id] = el;
  }
  private set(k: string, sel: string, html: string): void {
    const key = k + sel; if (this.was.get(key) === html) return; this.was.set(key, html);
    (sel ? this.e[k]!.querySelector<HTMLElement>(sel)! : this.e[k]!).innerHTML = html;
  }
  private bar(k: string, v: number): void { const s = v.toFixed(3); const key = `${k}|bar`; if (this.was.get(key) === s) return; this.was.set(key, s); this.e[k]!.querySelector<HTMLElement>(".bar i")!.style.transform = `scaleX(${Math.max(0, Math.min(1, v))})`; }
  private show(k: string, on: boolean): void { if (this.e[k]!.hidden === on) this.e[k]!.hidden = !on; }

  reset(): void { this.was.clear(); this.e.feed!.innerHTML = ""; for (const l of [this.dirs, this.nums]) { for (const d of l) d.el.remove(); l.length = 0; } this.hitT = this.redT = this.tipT = 0; this.shown = 0; this.e.ban!.className = ""; this.show("tip", false); this.lock(false); }
  hit(head: boolean, kill: boolean): void { const h = this.e.hitm!; if (this.hitT > 0.1 && h.className === "kill" && !kill) return; h.className = kill ? "kill" : head ? "head" : ""; this.hitT = kill ? 0.3 : 0.18; }
  number(dmg: number, x: number, y: number, z: number, head: boolean, crit: boolean): void {
    if (this.nums.length > 14) this.nums.shift()!.el.remove();
    const el = document.createElement("div"); el.className = `num${crit ? " cr" : head ? " hd" : ""}`; el.textContent = String(Math.round(dmg)); this.e.nums!.append(el);
    this.nums.push({ el, p: new THREE.Vector3(x + (Math.random() - 0.5) * 0.4, y + 0.15, z), t: 0, vx: (Math.random() - 0.5) * 40 });
  }
  hurt(dir: number, k: number): void {
    this.redT = Math.min(1, this.redT + 0.25 + k * 0.02);
    const old = this.dirs.find((d) => Math.abs(Math.sin((d.a - dir) / 2)) < 0.25);
    if (old) { old.t = 0; old.a = dir; return; }
    const el = document.createElement("div"); el.className = "dir"; this.e.dirs!.append(el); this.dirs.push({ el, a: dir, t: 0 });
  }
  feed(text: string, head: boolean): void { const d = document.createElement("div"); if (head) d.className = "hd"; d.textContent = text; const f = this.e.feed!; f.prepend(d); while (f.children.length > 4) f.lastChild!.remove(); setTimeout(() => d.remove(), 1300); }
  banner(a: string, b = ""): void { const n = this.e.ban!; n.querySelector("b")!.textContent = a; n.querySelector("span")!.textContent = b; n.className = ""; void n.offsetWidth; n.className = "on"; }
  tip(k: Key | null, secs = 5): void { this.tipT = k ? secs : 0; this.show("tip", !!k); if (k) this.e.tip!.textContent = t(k); }
  lock(on: boolean): void { this.show("lockmsg", on); if (on) this.e.lockmsg!.textContent = t("clickResume"); }

  update(w: World, dt: number, cam: THREE.PerspectiveCamera, numbers: boolean): void {
    const p = w.p; const g = w.gun; const W = innerWidth; const H = innerHeight;
    const scoped = g.def.scope && p.aim > 0.72;
    this.show("scope", scoped);
    const ads = p.aim > 0.6;
    const hide = scoped || w.phase !== "play";
    // En visée, il ne reste qu'un point : la mire de l'arme fait le reste.
    for (const q of this.e.cross!.children as unknown as HTMLElement[]) if (!q.classList.contains("c")) q.style.opacity = ads ? "0" : "1";
    this.e.cross!.style.opacity = hide ? "0" : p.sprint ? ".35" : "1";
    const gap = Math.max(4, Math.min(90, (Math.tan(w.spread) / Math.tan((cam.fov * Math.PI) / 360)) * H * 0.5));
    const c = this.e.cross!.children as unknown as HTMLElement[];
    c[0]!.style.left = `${-gap - 9}px`; c[1]!.style.left = `${gap}px`; c[2]!.style.top = `${-gap - 9}px`; c[3]!.style.top = `${gap}px`;
    this.hitT = Math.max(0, this.hitT - dt); this.e.hitm!.style.opacity = String(Math.min(1, this.hitT * 9)); this.e.hitm!.style.transform = `scale(${1 + this.hitT * 1.6})`;
    const low = p.hp / p.max;
    this.redT = Math.max(0, this.redT - dt * 1.3);
    this.e.red!.style.opacity = String(Math.max(this.redT * 0.75, low < 0.4 ? (0.4 - low) * 1.5 + Math.sin(w.time * 6) * 0.05 : 0));
    const boss = w.boss && w.boss.state !== "dead" ? w.boss : null;
    const ms = w.mission;
    if (ms) {
      const g = ms.goal; const [a, b] = ms.progress; const hold = g?.k === "hold";
      this.set("info", "b", g ? goalText(ms.def, g) : ""); this.set("info", "span", !g || boss || b < 2 && !hold ? "" : hold ? `${ms.targets[0]?.done ? "" : `${t("outZone")} `}${Math.max(0, Math.ceil(b - ms.hold))} s` : g.k === "exit" ? "" : `${a}/${b}`);
      const bar = this.e.info!.querySelector<HTMLElement>(".bar")!; if (bar.hidden === hold) bar.hidden = !hold; if (hold) this.bar("info", ms.hold / b);
      this.show("clock", ms.limit > 0); if (ms.limit > 0) { const s = Math.ceil(ms.limit); this.set("clock", "", `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`); this.e.clock!.classList.toggle("low", s <= 20); }
      const q = ms.prompt; this.show("act", !!q && w.phase === "play");
      if (q) { this.set("act", "span", t(q.kind === "use" && g?.k === "use" ? `a_${g.what}` : `a_${q.kind}`)); this.bar("act", q.have / q.need); }
    } else {
      this.show("clock", false); this.show("act", false);
      this.set("info", "b", t("wave", { n: Math.max(1, w.wave) })); this.set("info", "span", w.breakT > 0 ? t("next") : boss ? "" : t("left", { n: w.remaining }));
    }
    this.show("bossbar", !!boss);
    if (boss) { this.set("bossbar", "span", t("boss")); this.bar("bossbar", boss.hp / boss.max); }
    this.shown += (w.score - this.shown) * Math.min(1, dt * 12); if (Math.abs(w.score - this.shown) < 1) this.shown = w.score;
    this.set("score", "b", fmt(this.shown)); this.set("score", "span", `${icon("credit")} ${fmt(w.scrap)}`);
    this.show("combo", w.streak > 1);
    if (w.streak > 1) { this.set("combo", "span", t("streak", { n: w.streak })); this.bar("combo", w.streakT / 3.2); }
    this.set("life", ".n b", String(Math.ceil(p.hp))); this.bar("life", low); this.e.life!.classList.toggle("low", low < 0.35);
    this.set("perks", "", [...w.perks].map(([k, n]) => `<span>${icon(k)}${n > 1 ? n : ""}</span>`).join(""));
    const mag = w.magOf(g); this.set("ammo", ".n", `${g.ammo}<small>/ ${g.reserve < 0 ? "∞" : g.reserve}</small>`); this.e.ammo!.classList.toggle("low", g.ammo <= mag * 0.25);
    this.set("ammo", ".g", `<span>${t(`w_${g.def.id}`)}</span><span>${icon("grenade")} ${w.grenadeCount}</span>`);
    const rel = g.reload > 0;
    this.show("hint", w.phase === "play" && !w.mission?.prompt && (rel || g.ammo <= mag * 0.2));
    if (rel) { this.set("hint", "span", t("reloading")); this.relMax = Math.max(this.relMax, g.reload); this.bar("hint", 1 - g.reload / this.relMax); } else { this.relMax = 0; if (g.ammo <= mag * 0.2) { this.set("hint", "span", t(g.reserve === 0 ? "noAmmo" : g.ammo ? "lowAmmo" : "reload")); this.bar("hint", g.ammo / mag); } }
    if (this.tipT > 0 && (this.tipT -= dt) <= 0) this.show("tip", false);
    for (let i = this.dirs.length - 1; i >= 0; i--) { const d = this.dirs[i]!; d.t += dt; if (d.t > 1) { d.el.remove(); this.dirs.splice(i, 1); continue; } d.el.style.transform = `rotate(${-d.a}rad)`; d.el.style.opacity = String(1 - d.t); }
    for (let i = this.nums.length - 1; i >= 0; i--) {
      const n = this.nums[i]!; n.t += dt; this.v.copy(n.p).project(cam);
      if (n.t > 0.65 || !numbers) { n.el.remove(); this.nums.splice(i, 1); continue; }
      n.el.style.opacity = this.v.z < 1 ? String(Math.min(1, (0.65 - n.t) * 4)) : "0";
      n.el.style.transform = `translate(${((this.v.x + 1) / 2) * W + n.vx * n.t}px,${((1 - this.v.y) / 2) * H - n.t * 70 + n.t * n.t * 60}px) translate(-50%,-50%)`;
    }
    this.markers(w, cam, W, H); this.watchers(w);
  }
  private relMax = 0;
  /** Un arc clair se remplit du côté du robot qui commence à te remarquer. */
  private watchers(w: World): void {
    const list = w.mission && w.phase === "play" ? w.enemies.filter((e) => e.state !== "dead" && e.mind !== "fight" && e.alert > 0.06 && Math.hypot(e.x - w.p.x, e.z - w.p.z) < 34).sort((a, b) => b.alert - a.alert) : [];
    while (this.sus.length < 3) { const m = document.createElement("div"); m.className = "sus"; this.e.sus!.append(m); this.sus.push(m); }
    for (const [i, m] of this.sus.entries()) { const e = list[i]; if (!e) { m.style.opacity = "0"; continue; } m.style.opacity = String(Math.min(1, 0.25 + e.alert)); m.style.transform = `rotate(${-(Math.atan2(-(e.x - w.p.x), -(e.z - w.p.z)) - w.p.yaw)}rad)`; m.classList.toggle("hot", e.alert > 0.6 || e.mind === "search"); }
  }
  /** Repères : objectifs avec leur distance, et derniers robots de la vague. Hors champ, ils glissent au bord de l'écran. */
  private markers(w: World, cam: THREE.PerspectiveCamera, W: number, H: number): void {
    const ms = w.mission; const pad = document.body.classList.contains("isTouch") ? 0.7 : 0.86;
    const list: Target[] = ms ? ms.targets.filter((q) => (!q.done || q.kind === "hold") && !(q.kind === "hold" && q.done)) : w.toSpawn.length === 0 && w.alive <= 4 ? w.enemies.filter((e) => e.state !== "dead").map((e) => ({ kind: "enemy", x: e.x, y: e.y + e.def.height + 0.35, z: e.z, done: false })) : [];
    while (this.marks.length < 4) { const m = document.createElement("div"); m.className = "mark"; m.innerHTML = "<i></i><span></span>"; this.e.marks!.append(m); this.marks.push(m); }
    for (const [i, m] of this.marks.entries()) {
      const e = list[i];
      if (!e || w.phase !== "play") { m.style.display = "none"; continue; }
      const d = Math.hypot(e.x - w.p.x, e.z - w.p.z);
      this.v.set(e.x, e.y + (e.kind === "enemy" || e.kind === "boss" ? 0.4 : 0.6), e.z).applyMatrix4(cam.matrixWorldInverse);
      const back = this.v.z > 0; this.v.applyMatrix4(cam.projectionMatrix);
      let x = this.v.x * (back ? -1 : 1); let y = this.v.y * (back ? -1 : 1);
      const off = back || Math.abs(x) > 0.92 || Math.abs(y) > pad; let rot = Math.PI;
      if (back) y = -Math.abs(y) - 0.4;
      if (off) { const k = Math.max(Math.abs(x) / 0.9, Math.abs(y) / (y < 0 ? 0.5 : 0.72)) || 1; x /= k; y /= k; rot = Math.atan2(x * W, y * H); }
      const cls = `mark ${e.kind}${off ? " off" : ""}`; if (m.className !== cls) m.className = cls;
      const ic = e.kind === "enemy" ? "" : icon(e.kind === "use" && ms?.goal?.k === "use" ? ms.goal.what : ({ hostage: "hostage", exit: "flag", hold: "armor", boss: "target", use: "hand" } as const)[e.kind as "exit"]);
      const html = `${ic}<b>${Math.round(d)} m</b>`; const sp = m.lastElementChild as HTMLElement; if (this.was.get(`mk${i}`) !== html) { this.was.set(`mk${i}`, html); sp.innerHTML = html; }
      m.style.display = ""; m.style.opacity = !off && d < 3 ? "0" : "1"; m.style.transform = `translate(${((x + 1) / 2) * W}px,${((1 - y) / 2) * H}px)`; (m.firstElementChild as HTMLElement).style.transform = `rotate(${rot}rad)`;
    }
  }
  perkName(id: PerkId): string { return t(`p_${id}`); }
}
