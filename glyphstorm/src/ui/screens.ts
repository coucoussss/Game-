/** Écrans : menu, grimoire, défi du jour, mages, réglages, cartes, pause et résultats. */
import type { App } from "../app";
import { GLYPHS, STARTING_GLYPHS, type GlyphId } from "../core/glyphs";
import { Profile, type RunSummary } from "../core/profile";
import type { ModifierId } from "../core/types";
import type { World } from "../core/world";
import { ENEMY_IDS } from "../data/enemies";
import { MAGES, MAGE_IDS } from "../data/mages";
import { ACHIEVEMENTS, GLYPH_UNLOCKS, PAGES, type QuestDef } from "../data/meta";
import { SPELLS } from "../data/spells";
import { STAGES, STAGE_IDS, type StageId } from "../data/stages";
import { FUSIONS, FUSION_IDS, FUSION_LEVEL, PASSIVES, type Card } from "../data/upgrades";
import { button, fusionIcon, glyphIcon, h, hex, icon, PAGE_ICONS, PASSIVE_ICONS, text } from "./dom";
import { descOf, formatNumber, formatTime, mageKey, nameOf, t, type TextKey } from "./i18n";

const BOOK_TABS = ["pages", "spells", "bestiary", "feats"] as const;
type BookTab = (typeof BOOK_TABS)[number];

export class Screens {
  private readonly root = h("div", "screens");
  cardsOpen = false;
  private cardsAt = 0;
  private world: World | null = null;
  private tab: BookTab = "pages";

  constructor(host: HTMLElement, private readonly app: App) {
    host.append(this.root);
    this.root.addEventListener("pointerover", (e) => {
      if (e.pointerType === "mouse" && (e.target as HTMLElement).closest?.("button") && !(e.relatedTarget as HTMLElement | null)?.closest?.("button")) this.app.audio.ui("hover");
    });
  }

  clear(): void {
    this.cardsOpen = false;
    this.root.replaceChildren();
    this.root.className = "screens";
  }

  private open(cls: string, ...kids: (Node | null)[]): void {
    this.cardsOpen = false;
    this.root.className = `screens ${cls}`;
    this.root.replaceChildren(...kids.filter((k): k is Node => k !== null));
  }

  private click = (f: () => void) => (): void => {
    this.app.audio.ui("click");
    f();
  };

  private inkPill(): HTMLElement {
    return h("div", "pill", icon("ink"), text("", formatNumber(this.app.profile.data.ink)));
  }

  /** Panneau standard : titre, contenu défilant, bouton de retour. */
  private panel(title: string, cls: string, body: Node[], back: () => void, extra: Node | null = null): void {
    const x = button("round", icon("close"), this.click(back));
    x.setAttribute("aria-label", t("close"));
    this.open("over", h("section", `panel ${cls}`, h("header", "", h("h2", "", title), extra, x), h("div", "body", ...body)));
  }

  // ───────────────────────────── Menu ─────────────────────────────

  menu(): void {
    const p = this.app.profile;
    const nav = (id: "book" | "storm" | "hat", label: string, badge: number, go: () => void): HTMLElement =>
      button("nav", [icon(id), text("", label), badge > 0 ? h("b", "badge", String(badge)) : null], () => {
        this.app.audio.ui("open");
        go();
      });
    const gear = button("round", icon("gear"), this.click(() => this.settings(() => this.menu())));
    gear.setAttribute("aria-label", t("settings"));
    const canMage = MAGE_IDS.some((m) => !p.data.mages.includes(m) && MAGES[m].cost <= p.data.ink) ? 1 : 0;
    this.open(
      "menu",
      h("div", "left",
        h("h1", "logo", h("span", "", "Glyph"), h("span", "", "storm")),
        h("p", "tag", t("tagline")),
        button("play", t("play"), () => this.app.play()),
        h("nav", "", 
          nav("book", t("grimoire"), p.affordable, () => this.book()),
          nav("storm", t("daily"), (p.data.daily.played ? 0 : 1) + p.claimable, () => this.dailyScreen()),
          nav("hat", t("mage"), canMage, () => this.mages()),
        ),
      ),
      h("div", "top", this.inkPill(), gear),
      this.stagePicker(),
    );
  }

  private stagePicker(): HTMLElement {
    const p = this.app.profile;
    const d = p.data;
    const box = h("div", "stage");
    let shown = d.stage;
    const draw = (): void => {
      const open = p.stageOpen(shown);
      const rec = d.stages[shown];
      const i = STAGE_IDS.indexOf(shown);
      const move = (k: number): void => {
        this.app.audio.ui("click");
        shown = STAGE_IDS[(i + k + STAGE_IDS.length) % STAGE_IDS.length]!;
        if (p.stageOpen(shown)) {
          d.stage = shown;
          d.tier = Math.min(d.tier, p.maxTier(shown));
          this.app.refreshMenu();
        }
        draw();
        this.root.querySelector<HTMLButtonElement>(".btn.play")!.disabled = !p.stageOpen(shown);
      };
      const boss = this.app.portraits.get(STAGES[shown].boss, !open || !rec?.wins);
      const prev = STAGE_IDS[i - 1];
      const max = p.maxTier(shown);
      const tiers = open && max > 0
        ? h("div", "tiers", text("", t("tier")), ...Array.from({ length: max + 1 }, (_, k) => {
            const b = button(`tierb${d.tier === k ? " on" : ""}`, k === 0 ? "0" : String(k), () => {
              this.app.audio.ui("click");
              d.tier = k;
              draw();
            });
            return b;
          }))
        : null;
      box.replaceChildren(
        button("arrow", icon("left"), () => move(-1)),
        h("div", "sinfo",
          h("div", "sart", boss, open ? null : icon("lock")),
          h("div", "stext",
            h("h3", "", nameOf(shown)),
            h("p", "", open ? descOf(shown) : t("unlockStage", nameOf(STAGES[prev as StageId].boss))),
            open ? h("p", "best", rec ? `${t("best")} ${formatTime(rec.bestTime)} · ${t("wins")} ${rec.wins}` : t("notYet")) : null,
            tiers,
          ),
        ),
        button("arrow", icon("right"), () => move(1)),
      );
    };
    draw();
    return box;
  }

  // ───────────────────────────── Grimoire ─────────────────────────────

  book(tab: BookTab = this.tab): void {
    this.tab = tab;
    const labels: Record<BookTab, TextKey> = { pages: "pages", spells: "spells", bestiary: "bestiary", feats: "feats" };
    const tabs = h("div", "tabs", ...BOOK_TABS.map((b) => button(`tab${b === tab ? " on" : ""}`, t(labels[b]), this.click(() => this.book(b)))));
    const body = { pages: () => this.pagesTab(), spells: () => this.spellsTab(), bestiary: () => this.bestiaryTab(), feats: () => this.featsTab() }[tab]();
    this.panel(t("grimoire"), "book", [tabs, body], () => this.menu(), this.inkPill());
  }

  private pagesTab(): HTMLElement {
    const p = this.app.profile;
    return h("div", "grid pages", ...PAGES.map((d) => {
      const level = p.pageLevel(d.id);
      const cost = p.nextCost(d.id);
      const can = cost !== null && cost <= p.data.ink;
      const b = button(`buy${can ? "" : " cant"}`, cost === null ? t("max") : [icon("ink"), text("", formatNumber(cost))], () => {
        if (!p.buyPage(d.id)) return this.app.audio.ui("deny");
        this.app.audio.ui("buy");
        this.app.save();
        const y = this.root.querySelector(".body")!.scrollTop;
        this.book();
        this.root.querySelector(".body")!.scrollTop = y;
      });
      if (cost === null) b.disabled = true;
      return h("article", `leaf${cost === null ? " full" : ""}`, icon(PAGE_ICONS[d.id]),
        h("div", "", h("h4", "", nameOf(`page-${d.id}`)), h("p", "", descOf(`page-${d.id}`)), h("div", "dots", ...Array.from({ length: d.max }, (_, i) => h("b", i < level ? "on" : "")))),
        b);
    }));
  }

  private spellsTab(): HTMLElement {
    const p = this.app.profile;
    const glyphs = GLYPHS.map((g) => {
      const start = STARTING_GLYPHS.includes(g);
      const known = start || p.data.glyphs.includes(g);
      const u = GLYPH_UNLOCKS.find((q) => q.glyph === g);
      const goal = u ? t(u.stat === "kills" ? "goalKills" : u.stat === "seals" ? "goalSeals" : "goalBosses", formatNumber(u.goal)) : "";
      const e = h("article", `spell${known ? "" : " locked"}`, glyphIcon(g, true),
        h("div", "", h("h4", "", nameOf(g)), h("p", "", descOf(g)),
          known || !u ? null : h("p", "goal", icon("lock"), text("", `${goal} · ${formatNumber(Math.min(u.goal, p.total(u.stat)))}/${formatNumber(u.goal)}`))));
      return e;
    });
    const fusions = FUSION_IDS.map((f) => {
      const [a, b] = FUSIONS[f];
      return h("article", "spell", fusionIcon(f), h("div", "", h("h4", "", nameOf(f)), h("p", "", descOf(f)), h("p", "goal", t("requires", nameOf(a), nameOf(b), FUSION_LEVEL))));
    });
    return h("div", "", h("div", "grid two", ...glyphs), h("h3", "sub", t("fusions")), h("div", "grid two dark", ...fusions));
  }

  private bestiaryTab(): HTMLElement {
    const p = this.app.profile;
    return h("div", "grid beasts", ...ENEMY_IDS.map((id) => {
      const n = p.data.bestiary[id] ?? 0;
      return h("article", `beast${n ? "" : " unknown"}`, this.app.portraits.get(id, n === 0), h("h4", "", n ? nameOf(id) : t("unknownFoe")),
        h("p", "", n ? descOf(id) : ""), n ? h("p", "goal", t("discovered", formatNumber(n))) : null);
    }));
  }

  private featsTab(): HTMLElement {
    const p = this.app.profile;
    return h("div", "grid two", ...ACHIEVEMENTS.map((a) => {
      const done = p.data.achievements.includes(a.id);
      const v = Math.min(a.goal, p.total(a.stat));
      const bar = h("i");
      bar.style.width = `${(v / a.goal) * 100}%`;
      return h("article", `feat${done ? " done" : ""}`, icon(done ? "crown" : "star"),
        h("div", "", h("h4", "", nameOf(a.id)), h("p", "", descOf(a.id)), done ? null : h("div", "meter", bar)),
        h("span", "rew", icon("ink"), String(a.ink)));
    }));
  }

  // ───────────────────────────── Défi du jour ─────────────────────────────

  private questText(q: QuestDef): string {
    const n = formatNumber(q.goal);
    switch (q.stat) {
      case "kills": return t("questKills", n);
      case "casts": return t("questCasts", n);
      case "perfects": return t("questPerfects", n);
      case "seals": return t("questSeals", n);
      case "elites": return t("questElites", n);
      case "minutes": return t("questMinutes", n);
      default: return t("questGlyph", n, nameOf(q.stat));
    }
  }

  dailyScreen(): void {
    const p = this.app.profile;
    const d = p.data.daily;
    const c = this.app.dailyConfig();
    const mod = (m: ModifierId): HTMLElement => h("div", "mod", h("h4", "", nameOf(m)), h("p", "", descOf(m)));
    const streak = d.played ? d.streak : d.streak + 1;
    const left = h("div", "dcol",
      h("div", "dhead", this.app.portraits.get(c.mage), h("div", "", h("h3", "", nameOf(c.stage)), h("p", "", nameOf(mageKey(c.mage))))),
      h("p", "", t("dailyDesc")),
      h("div", "mods", ...c.modifiers.map(mod)),
      h("p", "gold", d.played ? t("dailyDone") : t("dailyFirst", Profile.dailyReward(streak))),
      h("p", "", `${t("streak", d.streak)}${d.best > 0 ? ` · ${t("dailyBest", formatTime(d.best))}` : ""}`),
      button("play small", t("startDaily"), () => this.app.playDaily()),
    );
    const right = h("div", "dcol", h("h3", "", t("quests")), ...p.questList().map((q) => {
      const bar = h("i");
      bar.style.width = `${(q.progress / q.def.goal) * 100}%`;
      const ready = !q.claimed && q.progress >= q.def.goal;
      return h("article", `quest${q.claimed ? " done" : ready ? " ready" : ""}`,
        h("div", "", h("h4", "", this.questText(q.def)), h("div", "meter", bar), h("p", "", t("progress", formatNumber(Math.floor(q.progress)), formatNumber(q.def.goal)))),
        ready
          ? button("buy", [icon("ink"), text("", String(q.def.ink))], () => {
              if (!p.claimQuest(q.index)) return;
              this.app.audio.ui("claim");
              this.app.save();
              this.dailyScreen();
            })
          : q.claimed ? icon("check") : h("span", "rew", icon("ink"), String(q.def.ink)));
    }));
    this.panel(t("daily"), "daily", [h("div", "dcols", left, right)], () => this.menu(), this.inkPill());
  }

  // ───────────────────────────── Mages ─────────────────────────────

  mages(): void {
    const p = this.app.profile;
    const list = MAGE_IDS.map((id) => {
      const m = MAGES[id];
      const own = p.data.mages.includes(id);
      const on = p.data.mage === id;
      const can = m.cost <= p.data.ink;
      const b = button(own ? `buy sel${on ? " on" : ""}` : `buy${can ? "" : " cant"}`, own ? t(on ? "selected" : "select") : [icon("ink"), text("", formatNumber(m.cost))], () => {
        if (own) {
          p.data.mage = id;
          this.app.audio.ui("click");
        } else if (p.buyMage(id)) this.app.audio.ui("buy");
        else return this.app.audio.ui("deny");
        this.app.save();
        this.app.refreshMenu();
        this.mages();
      });
      const card = h("article", `mage${on ? " on" : ""}${own ? "" : " locked"}`, this.app.portraits.get(id), h("h3", "", nameOf(mageKey(id))), h("p", "", descOf(mageKey(id))),
        h("ul", "", h("li", "", icon("heart"), String(m.hp)), h("li", "", icon("boots"), m.speed.toFixed(1)), h("li", "", glyphIcon(m.favourite))), b);
      card.style.setProperty("--c", hex(m.robe));
      return card;
    });
    this.panel(t("mage"), "wide", [h("div", "grid mages", ...list)], () => this.menu(), this.inkPill());
  }

  // ───────────────────────────── Réglages ─────────────────────────────

  settings(back: () => void): void {
    const s = this.app.profile.data.settings;
    const apply = (redraw = false): void => {
      this.app.applySettings();
      this.app.save();
      if (redraw) this.settings(back);
    };
    const slider = (k: "music" | "sfx"): HTMLElement => {
      const i = h("input");
      i.type = "range";
      i.min = "0";
      i.max = "1";
      i.step = "0.05";
      i.value = String(s[k]);
      i.setAttribute("aria-label", t(k));
      i.style.setProperty("--v", String(s[k]));
      i.addEventListener("input", () => {
        s[k] = Number(i.value);
        i.style.setProperty("--v", i.value);
        this.app.applySettings();
      });
      i.addEventListener("change", () => {
        this.app.save();
        this.app.audio.ui("click");
      });
      return h("label", "row", text("", t(k)), i);
    };
    const choice = <T extends string | boolean>(label: string, options: readonly (readonly [T, string])[], value: T, set: (v: T) => void): HTMLElement =>
      h("div", "row", text("", label), h("div", "seg", ...options.map(([v, l]) => button(`tab${v === value ? " on" : ""}`, l, this.click(() => {
        set(v);
        apply(true);
      })))));
    const onoff = [[true, t("on")], [false, t("off")]] as const;
    let armed = false;
    const reset = button("ghost danger", t("reset"), () => {
      if (!armed) {
        armed = true;
        reset.textContent = t("resetSure");
        this.app.audio.ui("deny");
        return;
      }
      const keep = this.app.profile.data.settings;
      this.app.profile.data = Profile.parse(null);
      this.app.profile.data.settings = keep;
      this.app.toMenu();
    });
    const inMenu = this.app.state === "menu";
    const keys = this.app.input.touch
      ? null
      : h("div", "ctrls", h("h3", "", t("controls")), ...([[this.app.tutorial.moveKeys, "cMove"], [this.app.lang === "fr" ? "Clic gauche" : "Left mouse", "cDraw"], [this.app.lang === "fr" ? "Espace / clic droit" : "Space / right click", "cDash"], ["P", "cPause"]] as const).map(([k, l]) => h("p", "", h("kbd", "", k), text("", t(l)))));
    this.panel(t("settings"), "narrow", [
      slider("music"), slider("sfx"),
      choice(t("language"), [["en", t("english")], ["fr", t("french")]] as const, this.app.lang, (v) => (s.lang = v)),
      choice(t("quality"), [["auto", t("auto")], ["low", t("low")], ["medium", t("medium")], ["high", t("high")]] as const, s.quality, (v) => (s.quality = v)),
      choice(t("shake"), onoff, s.shake, (v) => (s.shake = v)),
      choice(t("numbers"), onoff, s.numbers, (v) => (s.numbers = v)),
      ...(keys ? [keys] : []),
      ...(inMenu ? [h("div", "foot", button("ghost", t("replayTutorial"), this.click(() => {
        this.app.profile.data.tutorial = false;
        this.app.play();
      })), reset)] : []),
    ], back);
  }

  // ───────────────────────────── Cartes ─────────────────────────────

  cards(w: World): void {
    this.world = w;
    this.cardsAt = performance.now();
    const chest = w.pendingLevelsCount === 0;
    if (!chest) this.app.audio.ui("open");
    const list = w.cards.map((c, i) => this.card(c, i));
    const re = button("ghost reroll", [icon("dice"), text("", t("reroll", w.rerolls))], () => {
      if (!w.reroll()) return;
      this.app.audio.ui("reroll");
      this.cards(w);
    });
    re.disabled = w.rerolls <= 0;
    this.open("levelup", h("h2", chest ? "gold" : "", t(chest ? "chestTitle" : "levelUp")), h("div", "cards", ...list), re);
    this.cardsOpen = true;
  }

  private pick(i: number): void {
    // Court délai de garde : on ne choisit pas une carte par accident en plein combat.
    if (performance.now() - this.cardsAt < 320) return;
    this.app.choose(i);
  }

  private card(c: Card, i: number): HTMLElement {
    let art: HTMLElement;
    let name: string;
    let desc: string;
    let tag = "";
    let color = 0x6a5cf0;
    let kind = c.kind as string;
    let level = 0;
    let max = 0;
    switch (c.kind) {
      case "learn":
        art = glyphIcon(c.glyph, true);
        name = nameOf(c.glyph);
        desc = descOf(c.glyph);
        tag = t("new");
        color = SPELLS[c.glyph].color;
        break;
      case "spell": {
        const s = SPELLS[c.glyph];
        art = glyphIcon(c.glyph, true);
        name = nameOf(c.glyph);
        const up = Math.round((s.damage[c.level - 1]! / s.damage[c.level - 2]! - 1) * 100);
        const cd = Math.round((1 - s.cooldown[c.level - 1]! / s.cooldown[c.level - 2]!) * 100);
        desc = `+${up}% ${t("damage").toLowerCase()} · −${cd}% ${t("recharge").toLowerCase()}`;
        if (c.glyph === "line" && (c.level === 3 || c.level === 5)) desc = `${t("lances", c.level)} · ${desc}`;
        color = s.color;
        level = c.level;
        max = 5;
        break;
      }
      case "passive":
        art = icon(PASSIVE_ICONS[c.passive]);
        name = nameOf(c.passive);
        desc = descOf(c.passive);
        level = c.level;
        max = PASSIVES[c.passive].max;
        break;
      case "fusion":
        art = fusionIcon(c.fusion);
        name = nameOf(c.fusion);
        desc = descOf(c.fusion);
        tag = t("fusion");
        color = 0xffc83a;
        break;
      case "heal":
        art = icon("heart");
        name = nameOf("heal");
        desc = descOf("heal");
        color = 0xff5a8a;
        break;
      case "ink":
        art = icon("ink");
        name = nameOf("inkcard");
        desc = descOf("inkcard");
        kind = "passive";
        break;
    }
    const b = button(`card ${kind}`, [
      tag ? h("span", "ctag", tag) : null, h("div", "art", art), h("h3", "", name), h("p", "", desc),
      max ? h("div", "dots", ...Array.from({ length: max }, (_, k) => h("b", k < level - 1 ? "on" : k === level - 1 ? "next" : ""))) : null,
      this.app.input.touch ? null : h("kbd", "", String(i + 1)),
    ], () => this.pick(i));
    b.style.setProperty("--c", hex(color));
    b.style.setProperty("--i", String(i));
    return b;
  }

  key(code: string): boolean {
    if (!this.cardsOpen) return false;
    const m = /^(?:Digit|Numpad)([1-3])$/.exec(code);
    if (m) this.pick(Number(m[1]) - 1);
    else if (code === "KeyR" && this.world?.reroll()) {
      this.app.audio.ui("reroll");
      this.cards(this.world);
    }
    return true;
  }

  // ───────────────────────────── Pause et fin ─────────────────────────────

  pause(): void {
    const w = this.app.world;
    const p = w.player;
    const build = h("div", "build",
      ...(Object.entries(p.spells) as [GlyphId, number][]).map(([g, l]) => h("div", "chip", glyphIcon(g), text("", String(l)))),
      ...[...p.fusions].map((f) => h("div", "chip gold", fusionIcon(f))),
      ...Object.entries(p.passives).map(([k, l]) => h("div", "chip", icon(PASSIVE_ICONS[k as keyof typeof PASSIVE_ICONS]), text("", String(l)))));
    this.open("over", h("section", "panel small", h("header", "", h("h2", "", t("pause"))), h("div", "body",
      build,
      button("play small", t("resume"), this.click(() => this.app.resume())),
      button("wide", t("settings"), this.click(() => this.settings(() => this.pause()))),
      button("wide", t("restart"), this.click(() => this.app.restart())),
      button("wide", t("quit"), this.click(() => this.app.quit())),
      h("p", "hintline", t("quitHint")),
    )));
  }

  private stats(time: number, kills: number, level: number): HTMLElement {
    const s = (l: string, v: string): HTMLElement => h("div", "", h("strong", "", v), text("", l));
    return h("div", "stats", s(t("time"), formatTime(time)), s(t("kills"), formatNumber(kills)), s(t("level"), String(level)));
  }

  victory(): void {
    const w = this.app.world;
    this.open("over win", h("section", "panel small", h("div", "body",
      h("h2", "bigtitle", t("victory")),
      h("div", "crest", this.app.portraits.get(w.stage.boss)),
      this.stats(w.time, w.stats.kills, w.player.level),
      button("play small", t("finish"), this.click(() => this.app.finish())),
      button("wide", t("keepGoing"), this.click(() => this.app.endless())),
      h("p", "hintline", t("keepGoingHint")),
    )));
  }

  results(s: RunSummary): void {
    const p = this.app.profile;
    const count = text("", "0");
    const items = s.unlocked.map((u) => {
      const [ic, label] =
        u.kind === "glyph" ? [glyphIcon(u.id as GlyphId), t("unlockGlyph", nameOf(u.id))]
        : u.kind === "stage" ? [icon("crown"), t("unlockStageMsg", nameOf(u.id))]
        : u.kind === "tier" ? [icon("skull"), t("unlockTier", u.id)]
        : u.kind === "daily" ? [icon("storm"), t("unlockDaily", u.id)]
        : [icon("star"), t("unlockFeat", nameOf(u.id))];
      return h("li", "", ic as HTMLElement, text("", label as string), u.ink ? h("span", "rew", icon("ink"), `+${u.ink}`) : null);
    });
    this.open(`over${s.won ? " win" : ""}`, h("section", "panel small end", h("div", "body",
      h("h2", "bigtitle", t(s.won ? "victory" : "defeat")),
      s.record ? h("p", "gold", t("newRecord")) : null,
      this.stats(s.time, s.kills, s.level),
      h("div", "earned", text("", t("earned")), h("strong", "", icon("ink"), count)),
      items.length ? h("ul", "unlocks", ...items) : null,
      p.affordable > 0 ? button("wide glow", [icon("book"), text("", t("spend"))], () => {
        this.app.toMenu();
        this.app.audio.ui("open");
        this.book("pages");
      }) : null,
      h("div", "duo", button("", t("menu"), this.click(() => this.app.toMenu())), button("play small", t("again"), this.click(() => void this.app.again()))),
    )));
    // Compteur d'encre qui défile.
    const t0 = performance.now();
    const tick = (): void => {
      const k = Math.min(1, (performance.now() - t0) / 900);
      count.textContent = `+${formatNumber(s.ink * (1 - (1 - k) ** 3))}`;
      if (k < 1 && count.isConnected) requestAnimationFrame(tick);
    };
    tick();
  }

  fatal(msg: string): void {
    this.open("over", h("section", "panel small", h("div", "body", h("p", "", msg), button("play small", t("reload"), () => location.reload()))));
  }
}

