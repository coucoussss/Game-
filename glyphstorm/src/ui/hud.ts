/** Affichage de partie : expérience, vie, recharges, boss, messages. Ne touche au DOM que lorsqu'une valeur change. */
import type { App } from "../app";
import type { GlyphId } from "../core/glyphs";
import type { GameEvent } from "../core/types";
import type { World } from "../core/world";
import { SPELLS } from "../data/spells";
import { button, glyphIcon, h, hex, icon, text } from "./dom";
import { formatNumber, formatTime, nameOf, t } from "./i18n";

interface Slot {
  readonly el: HTMLElement;
  readonly pips: HTMLElement;
  cd: number;
  hint: boolean;
}

export class Hud {
  private readonly root = h("div", "hud");
  private readonly pops = h("div", "pops");
  private readonly marks: HTMLElement[] = [];
  private readonly slots = new Map<GlyphId, Slot>();
  private readonly cache = new Map<HTMLElement, string>();
  private world: World | null = null;
  private hinted: GlyphId | null = null;
  private xp!: HTMLElement;
  private level!: HTMLElement;
  private kills!: HTMLElement;
  private inkEl!: HTMLElement;
  private time!: HTMLElement;
  private bossBox!: HTMLElement;
  private bossFill!: HTMLElement;
  private bossNote!: HTMLElement;
  private bar!: HTMLElement;
  private hp!: HTMLElement;
  private lag!: HTMLElement;
  private focusBar!: HTMLElement;
  private glyphs!: HTMLElement;
  private flow!: HTMLElement;
  private dash!: HTMLElement;
  private bannerEl!: HTMLElement;
  private joy!: HTMLElement;
  private knob!: HTMLElement;
  private lagHp = 1;
  private bannerQueue: { a: string; b: string; kind: string }[] = [];
  private bannerTime = 0;

  constructor(host: HTMLElement, private readonly app: App) {
    host.append(this.root, this.pops);
    this.root.hidden = true;
  }

  show(on: boolean): void {
    this.root.hidden = !on;
    if (!on) this.pops.replaceChildren();
  }

  begin(w: World): void {
    this.world = w;
    this.cache.clear();
    this.slots.clear();
    this.bannerQueue = [];
    this.bannerTime = 0;
    this.lagHp = 1;
    this.xp = h("i");
    this.level = text("lvl", "1");
    this.kills = text("", "0");
    this.inkEl = text("", "0");
    this.time = h("div", "time", "0:00");
    this.bossFill = h("i");
    this.bossNote = h("div", "note");
    this.bossBox = h("div", "boss", h("div", "name"), h("div", "track", this.bossFill, h("b", "tick a"), h("b", "tick b")), this.bossNote);
    this.bossBox.hidden = true;
    this.hp = h("i", "fill");
    this.lag = h("i", "lag");
    this.focusBar = h("i", "focus");
    this.bar = h("div", "vital", h("div", "hp", this.lag, this.hp), h("div", "fc", this.focusBar));
    this.glyphs = h("div", "glyphs");
    this.flow = h("div", "flow", text("", t("flow")), ...Array.from({ length: 5 }, () => h("b")));
    this.dash = h("div", "slot dashslot", icon("dash"));
    this.bannerEl = h("div", "banner");
    this.knob = h("i");
    this.joy = h("div", "joy", this.knob);
    this.joy.hidden = true;
    const pause = button("round pausebtn", icon("pause"), () => this.app.pause());
    pause.setAttribute("aria-label", t("pause"));
    this.root.replaceChildren(
      h("div", "xpbar", this.xp, this.level),
      h("div", "tl", h("div", "stat", icon("skull"), this.kills), h("div", "stat inkc", icon("ink"), this.inkEl)),
      h("div", "tc", this.time, this.bossBox),
      pause,
      h("div", "dock", this.flow, this.glyphs),
      this.bar, this.bannerEl, this.joy,
    );
    this.marks.length = 0;
    for (let i = 0; i < 5; i++) {
      const m = h("div", "mark", h("i"));
      m.hidden = true;
      this.marks.push(m);
      this.root.append(m);
    }
    this.spells();
  }

  /** (Re)construit la barre de glyphes : à appeler quand un sort est appris ou renforcé. */
  spells(): void {
    const w = this.world;
    if (!w) return;
    for (const [g, level] of Object.entries(w.player.spells) as [GlyphId, number][]) {
      let s = this.slots.get(g);
      if (!s) {
        const el = h("div", "slot");
        el.style.setProperty("--c", hex(SPELLS[g].color));
        const pips = h("div", "pips");
        el.append(glyphIcon(g), h("i", "cd"), pips);
        this.glyphs.append(el);
        s = { el, pips, cd: -1, hint: false };
        this.slots.set(g, s);
      }
      s.pips.replaceChildren(...Array.from({ length: level }, () => h("b")));
    }
    this.glyphs.append(this.dash);
  }

  private set(el: HTMLElement, v: string): void {
    if (this.cache.get(el) === v) return;
    this.cache.set(el, v);
    el.textContent = v;
  }
  private size(el: HTMLElement, k: number): void {
    const v = Math.max(0, Math.min(1, k)).toFixed(3);
    if (this.cache.get(el) === v) return;
    this.cache.set(el, v);
    el.style.transform = `scaleX(${v})`;
  }

  hint(g: GlyphId | null): void {
    if (g === this.hinted) return;
    if (this.hinted) this.slots.get(this.hinted)?.el.classList.remove("hint");
    this.hinted = g;
    if (g) this.slots.get(g)?.el.classList.add("hint");
  }

  nudge(g: GlyphId): void {
    const el = this.slots.get(g)?.el;
    if (!el) return;
    el.classList.remove("nudge");
    void el.offsetWidth;
    el.classList.add("nudge");
  }

  update(dt: number): void {
    const w = this.world;
    if (!w || this.root.hidden) return;
    const p = w.player;
    this.size(this.xp, p.xp / p.need);
    this.set(this.level, String(p.level));
    this.set(this.kills, formatNumber(w.stats.kills));
    this.set(this.inkEl, formatNumber(w.inkTotal));
    this.set(this.time, formatTime(w.time));
    if (!this.app.input.stroke) this.hint(null);

    for (const [g, s] of this.slots) {
      const cd = p.cooldowns[g] ?? 0;
      const k = Math.ceil((cd / w.cooldownOf(g)) * 60) / 60;
      if (k !== s.cd) {
        if (k === 0 && s.cd > 0) {
          s.el.classList.remove("ready");
          void s.el.offsetWidth;
          s.el.classList.add("ready");
        }
        s.el.classList.toggle("wait", k > 0);
        s.el.style.setProperty("--k", String(Math.min(1, k)));
        s.cd = k;
      }
    }
    const dk = (Math.ceil((p.dashCd / 2.2) * 40) / 40).toFixed(3);
    if (this.cache.get(this.dash) !== dk) {
      this.cache.set(this.dash, dk);
      this.dash.style.setProperty("--k", dk);
      this.dash.classList.toggle("wait", dk !== "0.000");
    }
    const f = `${w.flow}`;
    if (this.cache.get(this.flow) !== f) {
      this.cache.set(this.flow, f);
      this.flow.dataset.n = f;
      [...this.flow.querySelectorAll("b")].forEach((b, i) => b.classList.toggle("on", i < w.flow));
    }

    // Vie : suit le mage.
    const at = this.app.view.toScreen(p.x, 0, p.z + 0.9);
    this.bar.style.transform = `translate(${at.x.toFixed(1)}px, ${at.y.toFixed(1)}px) translate(-50%, 0)`;
    this.bar.classList.toggle("off", w.phase === "dead");
    const hk = p.hp / p.maxHp;
    this.lagHp = hk > this.lagHp ? hk : this.lagHp + (hk - this.lagHp) * Math.min(1, dt * 4);
    this.size(this.hp, hk);
    this.size(this.lag, this.lagHp);
    this.bar.classList.toggle("low", hk < 0.35);
    const fk = this.app.focusLeft / w.focusDuration;
    this.size(this.focusBar, fk);
    this.bar.classList.toggle("drawing", fk < 0.995);

    this.updateBoss(w);
    this.updateMarks(w);

    const j = this.app.input.joy;
    this.joy.hidden = !j;
    if (j) {
      const r = this.app.input.joyRadius;
      this.joy.style.width = this.joy.style.height = `${r * 2}px`;
      this.joy.style.transform = `translate(${j.ox - r}px, ${j.oy - r}px)`;
      this.knob.style.transform = `translate(${j.x * r}px, ${j.y * r}px)`;
    }

    if (this.bannerTime > 0) this.bannerTime -= dt;
    else if (this.bannerQueue.length) {
      const b = this.bannerQueue.shift()!;
      this.bannerTime = b.kind === "boss" ? 2.6 : 1.7;
      const el = h("div", `bn ${b.kind}`, h("strong", "", b.a), b.b ? h("em", "", b.b) : null);
      this.bannerEl.replaceChildren(el);
    }
  }

  private updateBoss(w: World): void {
    const b = w.boss;
    if (this.bossBox.hidden === !!b) {
      this.bossBox.hidden = !b;
      if (b) this.bossBox.querySelector(".name")!.textContent = nameOf(b.type);
    }
    if (!b) return;
    this.size(this.bossFill, b.hp / b.maxHp);
    const note = b.seal.length ? t("breakSeal") : w.brain?.staggered ? t("staggered") : "";
    this.set(this.bossNote, note);
    this.bossBox.classList.toggle("sealed", b.seal.length > 0);
    this.bossBox.classList.toggle("open", !!w.brain?.staggered);
  }

  /** Flèches au bord de l'écran vers les élites et les pages perdues hors champ. */
  private updateMarks(w: World): void {
    const W = window.innerWidth;
    const H = window.innerHeight;
    let n = 0;
    const put = (x: number, z: number, cls: string): void => {
      if (n >= this.marks.length) return;
      const s = this.app.view.toScreen(x, 0.8, z);
      if (s.x > 20 && s.x < W - 20 && s.y > 30 && s.y < H - 20) return;
      const m = this.marks[n++]!;
      const a = Math.atan2(s.y - H / 2, s.x - W / 2);
      const k = Math.min((W / 2 - 34) / Math.abs(Math.cos(a) || 1e-4), (H / 2 - 52) / Math.abs(Math.sin(a) || 1e-4));
      m.hidden = false;
      if (this.cache.get(m) !== cls) {
        this.cache.set(m, cls);
        m.className = `mark ${cls}`;
      }
      m.style.transform = `translate(${W / 2 + Math.cos(a) * k}px, ${H / 2 + Math.sin(a) * k}px) translate(-50%,-50%) rotate(${a}rad)`;
    };
    for (const e of w.enemies) if (e.alive && (e.elite || e === w.boss)) put(e.x, e.z, "elite");
    for (const k of w.pickups) if (k.alive && k.kind === "chest") put(k.x, k.z, "chest");
    for (let i = n; i < this.marks.length; i++) this.marks[i]!.hidden = true;
  }

  banner(a: string, b = "", kind = ""): void {
    if (this.bannerQueue.length > 2) this.bannerQueue.shift();
    this.bannerQueue.push({ a, b, kind });
  }

  /** Verdict du tracé, affiché là où la main l'a lâché. */
  pop(x: number, y: number, label: string, kind: string, sub = "", glyph: GlyphId | null = null): void {
    const e = h("div", `pop ${kind}`, h("strong", "", label), sub ? h("em", "", sub) : null);
    const W = window.innerWidth;
    e.style.left = `${Math.max(W * 0.12, Math.min(W * 0.88, x))}px`;
    e.style.top = `${Math.max(90, Math.min(window.innerHeight - 70, y))}px`;
    if (glyph) e.style.setProperty("--c", hex(SPELLS[glyph].color));
    e.addEventListener("animationend", (ev) => ev.target === e && e.remove());
    while (this.pops.childElementCount > 3) this.pops.firstElementChild!.remove();
    this.pops.append(e);
  }

  event(e: GameEvent): void {
    if (e.k === "swarm") this.banner(t("swarm"), "", "warn");
    else if (e.k === "elite" && this.app.profile.total("runs") >= 3) this.banner(t("elite"), "", "small");
    else if (e.k === "bossIn") {
      this.bannerQueue = [];
      this.bannerTime = 0;
      this.banner(nameOf(e.type), t("bossIncoming"), "boss");
    } else if (e.k === "seal" && e.left === 0) this.banner(t("sealBroken"), "", "gold");
  }
}
