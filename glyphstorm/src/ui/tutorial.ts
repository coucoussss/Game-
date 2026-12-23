/** Apprentissage en jouant : une consigne à la fois, une main fantôme qui dessine, et rien qui bloque la partie. */
import type { App } from "../app";
import type { GlyphId } from "../core/glyphs";
import type { GameEvent } from "../core/types";
import type { World } from "../core/world";
import { SPELLS } from "../data/spells";
import { button, glyphPath, h, hex, ICONS, svg } from "./dom";
import { t, type TextKey } from "./i18n";

type Step = "move" | GlyphId | "done";
const STEPS: readonly Step[] = ["move", "line", "circle", "zigzag", "triangle", "done"];
const TEXTS: Partial<Record<Step, readonly [TextKey, TextKey]>> = {
  move: ["tMove", "tMoveTouch"], line: ["tLine", "tLineTouch"], circle: ["tCircle", "tCircle"], zigzag: ["tZigzag", "tZigzag"], triangle: ["tTriangle", "tTriangle"], done: ["tDone", "tDone"],
};

export class Tutorial {
  private readonly root = h("div", "tuto");
  private step = -1;
  private time = 0;
  private walked = 0;
  private from = { x: 0, z: 0 };
  private active = false;
  private tip = 0;
  private seen = { dash: true, seal: true };
  private keys: readonly [string, string, string, string] = ["W", "A", "S", "D"];
  private wait = 0;
  done = false;

  constructor(host: HTMLElement, private readonly app: App) {
    host.append(this.root);
    this.root.hidden = true;
    void this.detectKeys();
  }

  /** Lettres réellement gravées sur les touches de déplacement. */
  private async detectKeys(): Promise<void> {
    const kb = (navigator as unknown as { keyboard?: { getLayoutMap?(): Promise<Map<string, string>> } }).keyboard;
    if (this.app.platform.locale.toLowerCase().startsWith("fr")) this.keys = ["Z", "Q", "S", "D"];
    try {
      const m = await kb?.getLayoutMap?.();
      const k = ["KeyW", "KeyA", "KeyS", "KeyD"].map((c) => m?.get(c)?.toUpperCase());
      if (k.every((x) => x)) this.keys = k as [string, string, string, string];
    } catch {
      // Interdit dans certains cadres : on garde la supposition faite d'après la langue.
    }
  }

  get moveKeys(): string {
    return this.keys.join(" ");
  }

  begin(w: World): void {
    this.stop();
    this.active = w.config.tutorial;
    this.done = !this.active;
    const novice = this.app.profile.total("runs") < 3;
    this.seen = { dash: !novice, seal: !novice };
    this.from = { x: w.player.x, z: w.player.z };
    this.walked = 0;
    if (this.active) this.go(0);
  }

  stop(): void {
    this.active = false;
    this.step = -1;
    this.tip = 0;
    this.root.hidden = true;
    this.root.replaceChildren();
  }

  private go(i: number): void {
    this.step = i;
    this.time = 0;
    this.wait = 0;
    const s = STEPS[i];
    if (!s) {
      this.active = false;
      this.done = true;
      this.app.profile.data.tutorial = true;
      this.app.save();
      this.root.hidden = true;
      return;
    }
    this.draw(s);
    const w = this.app.world;
    // De quoi essayer le sort tout de suite.
    const p = w.player;
    if (s === "line") for (let k = 0; k < 5; k++) w.spawn("blot", p.x + 5 + k * 1.1, p.z - 0.6 + (k % 2) * 0.9);
    if (s === "zigzag") for (let k = 0; k < 7; k++) w.spawn("blot", p.x + Math.cos(k * 0.9) * 7.5, p.z + Math.sin(k * 0.9) * 6);
    if (s === "triangle") for (let k = 0; k < 8; k++) w.spawn("blot", p.x + 6.5 + (k % 3) * 0.9, p.z - 1.5 + Math.floor(k / 3) * 0.9);
  }

  private draw(s: Step): void {
    const touch = this.app.input.touch;
    const label = h("div", "say", t(TEXTS[s]![touch ? 1 : 0]));
    this.root.className = `tuto ${s === "move" ? "tmove" : s === "done" ? "tdone" : "tdraw"}`;
    const skip = button("ghost skip", t("tSkip"), () => {
      this.app.audio.ui("click");
      this.go(STEPS.length);
    });
    let art: HTMLElement | null = null;
    if (s === "move")
      art = touch
        ? h("div", "padghost", h("i"))
        : h("div", "keys", h("kbd", "", this.keys[0]), h("div", "", h("kbd", "", this.keys[1]), h("kbd", "", this.keys[2]), h("kbd", "", this.keys[3])));
    else if (s !== "done") {
      const d = glyphPath(s, 100, 18);
      const c = hex(SPELLS[s].color);
      art = svg(
        `<svg viewBox="0 0 100 100"><path d="${d}" class="gh"/><path d="${d}" pathLength="100" class="gd" stroke="${c}"/><g class="hand"><animateMotion dur="1.9s" repeatCount="indefinite" calcMode="linear" keyPoints="0;0;1;1" keyTimes="0;0.12;0.72;1" path="${d}"/><svg x="-9" y="-3" width="27" height="27" ${ICONS.hand.slice(5)}</g></svg>`,
        "ghostdraw",
      );
    }
    this.root.replaceChildren(...[art, label, skip].filter((x): x is HTMLElement => x !== null));
    this.root.hidden = false;
  }

  onCast(g: GlyphId): void {
    if (this.active && STEPS[this.step] === g && this.wait === 0) this.wait = 0.9;
  }

  update(dt: number, w: World): void {
    const visible = w.phase === "play";
    if (this.root.classList.contains("dim") === visible) this.root.classList.toggle("dim", !visible);
    if (!visible) return;
    if (this.tip > 0) {
      this.tip -= dt;
      if (this.tip <= 0) this.root.hidden = true;
    }
    if (!this.active) {
      if (!this.seen.dash && w.time > 60 && this.tip <= 0) this.showTip("dash");
      return;
    }
    this.time += dt;
    // La consigne s'efface pendant qu'on dessine.
    this.root.classList.toggle("soft", this.app.input.stroke !== null && this.app.input.stroke.length > 20);
    if (this.wait > 0) {
      this.wait -= dt;
      if (this.wait <= 0) this.go(this.step + 1);
      return;
    }
    const s = STEPS[this.step];
    if (s === "move") {
      this.walked = Math.max(this.walked, Math.hypot(w.player.x - this.from.x, w.player.z - this.from.z));
      if (this.walked > 2.4) {
        this.walked = 0;
        this.go(this.step + 1);
      }
    }
    if (this.time > (s === "done" ? 4.5 : 26)) this.go(this.step + 1);
  }

  private showTip(kind: "dash" | "seal"): void {
    this.seen[kind] = true;
    const key: TextKey = kind === "seal" ? "tSeal" : this.app.input.touch ? "tDashTouch" : "tDash";
    this.root.className = "tuto tdone";
    this.root.replaceChildren(h("div", "say", t(key)));
    this.root.hidden = false;
    this.tip = 6;
  }

  event(e: GameEvent): void {
    if (this.active) return;
    if (e.k === "elite" && !this.seen.seal) this.showTip("seal");
    else if (e.k === "hurt" && !this.seen.dash && this.tip <= 0) this.showTip("dash");
    else if (e.k === "seal" && this.tip > 0) this.tip = 0.01;
  }
}
