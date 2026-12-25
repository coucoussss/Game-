import type { Input } from "../core/world";
import type { Settings } from "../core/profile";
import { gunPic, icon } from "./icons";
import { t, type Key } from "./i18n";

export type Action = "reload" | "grenade" | "swap" | "slot0" | "slot1" | "pause" | "pick0" | "pick1" | "pick2";
const HALF = Math.PI / 2 - 0.02;

/** Clavier, souris et tactile, réduits à un même état d'entrée. */
export class Controls {
  readonly state: Input = { mx: 0, mz: 0, yaw: Math.PI / 2, pitch: 0, fire: false, aim: false, sprint: false, jump: false, crouch: false, use: false, melee: false };
  touch = matchMedia("(pointer: coarse)").matches && !matchMedia("(pointer: fine)").matches;
  active = false;
  locked = false;
  /** Certains cadres interdisent la capture de la souris : on joue alors sans elle. */
  free = false;
  onAction: (a: Action) => void = () => undefined;
  onUnlock: () => void = () => undefined;
  onLock: () => void = () => undefined;
  private readonly keys = new Set<string>();
  private mouseFire = false; private mouseAim = false;
  private sx = 0; private sy = 0; private touchFire = false; private touchAim = false; private touchJump = false; private touchCrouch = false; private touchUse = false; private touchMelee = false;
  autoFire = false;
  private readonly parts: { stick?: HTMLElement; knob?: HTMLElement; aim?: HTMLElement; use?: HTMLElement } = {};

  constructor(private readonly canvas: HTMLElement, private readonly layer: HTMLElement, private readonly opts: () => Settings, private readonly aimK: () => number) {
    addEventListener("keydown", (e) => this.key(e, true));
    addEventListener("keyup", (e) => this.key(e, false));
    addEventListener("blur", () => this.release());
    addEventListener("mousemove", (e) => {
      if (!this.active || this.touch || !(this.locked || this.free)) return;
      // Certains navigateurs envoient un saut énorme juste après la capture : on l'ignore.
      if (Math.abs(e.movementX) > 400 || Math.abs(e.movementY) > 400) return;
      this.turn(e.movementX * 0.0022, e.movementY * 0.0022);
    });
    addEventListener("mousedown", (e) => {
      if (!this.active || this.touch) return;
      if (!this.locked && !this.free) { this.lock(); return; }
      if (e.button === 0) this.mouseFire = true;
      if (e.button === 2) this.mouseAim = true;
    });
    addEventListener("mouseup", (e) => { if (e.button === 0) this.mouseFire = false; if (e.button === 2) this.mouseAim = false; });
    addEventListener("contextmenu", (e) => e.preventDefault());
    addEventListener("wheel", (e) => { if (this.active) { e.preventDefault(); this.wheel(e.deltaY); } }, { passive: false });
    document.addEventListener("pointerlockchange", () => {
      const was = this.locked;
      this.locked = document.pointerLockElement === this.canvas;
      if (this.locked) { this.free = false; this.onLock(); } else if (was) { this.release(); this.onUnlock(); }
    });
    document.addEventListener("pointerlockerror", () => { if (!this.locked && this.active) this.fails++; if (this.fails >= 2) { this.free = true; this.onLock(); } });
    addEventListener("touchstart", () => { if (!this.touch) { this.touch = true; this.sync(); } }, { passive: true });
    this.build(); this.sync();
  }
  private fails = 0;
  private lastWheel = 0;
  private wheel(d: number): void { const n = performance.now(); if (Math.abs(d) > 3 && n - this.lastWheel > 220) { this.lastWheel = n; this.onAction("swap"); } }
  sync(): void { document.body.classList.toggle("isTouch", this.touch); this.layer.hidden = !(this.touch && this.active); }

  private turn(dx: number, dy: number): void {
    const s = this.opts(); const st = this.state;
    const k = s.sens * (st.aim ? s.aimSens : 1) * this.aimK();
    st.yaw -= dx * k;
    st.pitch = Math.max(-HALF, Math.min(HALF, st.pitch - dy * k * (s.invert ? -1 : 1)));
  }
  lock(): void {
    if (this.touch || document.pointerLockElement === this.canvas) return;
    try { const p = this.canvas.requestPointerLock?.() as unknown as Promise<void> | undefined; p?.catch?.(() => undefined); } catch { this.free = true; this.onLock(); }
  }
  unlock(): void { this.locked = false; if (document.pointerLockElement) document.exitPointerLock(); this.release(); }
  setActive(on: boolean): void { this.active = on; if (!on) this.release(); this.sync(); }
  release(): void {
    this.keys.clear(); this.mouseFire = this.mouseAim = this.touchFire = this.touchAim = this.touchJump = this.touchCrouch = this.touchUse = this.touchMelee = this.autoFire = false; this.sx = this.sy = 0;
    this.parts.knob?.style.removeProperty("transform"); this.parts.aim?.classList.remove("on");
  }
  private key(e: KeyboardEvent, down: boolean): void {
    if (e.target instanceof HTMLInputElement) return;
    const c = e.code;
    if (down && !e.repeat) {
      if (/^(Digit|Numpad)[123]$/.test(c)) this.onAction(`pick${Number(c.at(-1)) - 1}` as Action);
      if (c === "KeyP" || c === "Escape") this.onAction("pause");
      if (this.active) {
        if (c === "KeyR") this.onAction("reload");
        if (c === "KeyG") this.onAction("grenade");
        if (c === "KeyQ" && !this.azerty(e)) this.onAction("swap");
        if (c === "KeyX") this.onAction("swap");
        if (c === "Digit1") this.onAction("slot0");
        if (c === "Digit2") this.onAction("slot1");
      }
    }
    if (!this.active) return;
    if (["Space", "Tab", "ArrowUp", "ArrowDown", "ArrowLeft", "ArrowRight"].includes(c)) e.preventDefault();
    if (down) this.keys.add(c); else this.keys.delete(c);
  }
  /** `code` désigne la position : ZQSD et WASD marchent sans réglage. */
  private azerty(e: KeyboardEvent): boolean { return e.key.toLowerCase() === "a"; }

  /** À appeler à chaque pas de simulation. */
  sample(): Input {
    const k = this.keys; const s = this.state;
    const has = (...c: string[]): number => (c.some((q) => k.has(q)) ? 1 : 0);
    s.mx = has("KeyD", "ArrowRight") - has("KeyA", "ArrowLeft"); s.mz = has("KeyS", "ArrowDown") - has("KeyW", "ArrowUp");
    if (this.touch && (this.sx || this.sy)) { s.mx = this.sx; s.mz = this.sy; }
    s.fire = this.mouseFire || this.touchFire || this.autoFire; s.aim = this.mouseAim || this.touchAim;
    s.sprint = k.has("ShiftLeft") || k.has("ShiftRight") || (this.touch && this.sy < -0.86 && !this.autoFire);
    s.jump = k.has("Space") || this.touchJump; s.crouch = k.has("KeyC") || this.touchCrouch;
    s.use = k.has("KeyE") || k.has("KeyF") || this.touchUse; s.melee = k.has("KeyV") || this.touchMelee;
    return s;
  }

  /** Un mot sous chaque bouton : on sait ce qu'il fait sans avoir à deviner. */
  relabel(): void { for (const b of this.layer.querySelectorAll<HTMLElement>(".tb")) { const s = t(`b_${b.dataset.a}` as Key); const n = b.querySelector("b"); if (n) n.textContent = s; b.setAttribute("aria-label", s); } }
  private readonly seen: Record<string, string> = {};
  /** Le bouton d'arme montre celle qu'il va donner, celui d'action ce qu'il va faire, celui des grenades combien il en reste. */
  showState(other: string, grenades: number, use: string, low: boolean): void {
    if (!this.touch) return;
    const put = (a: string, key: string, f: (b: HTMLElement) => void): void => { if (this.seen[a] === key) return; this.seen[a] = key; const b = this.layer.querySelector<HTMLElement>(`[data-a="${a}"]`); if (b) f(b); };
    put("swap", other, (b) => { b.querySelector("img")?.remove(); b.insertAdjacentHTML("afterbegin", gunPic(other)); });
    put("grenade", String(grenades), (b) => { b.querySelector("u")!.textContent = String(grenades); b.classList.toggle("none", !grenades); });
    if (use) put("use", use, (b) => { b.querySelector(".i")!.outerHTML = icon(use); });
    put("reload", String(low), (b) => b.classList.toggle("call", low));
  }
  /** Le bouton d'action n'apparaît que lorsqu'il sert. */
  offerUse(on: boolean): void { const b = this.parts.use; if (b && b.hidden === on) { b.hidden = !on; if (!on) { this.touchUse = false; b.classList.remove("on"); } } }
  private build(): void {
    const l = this.layer;
    l.innerHTML = `<div id="pad"></div><div id="look"></div><div id="stick"><i></i></div>` +
      ([["fire", "fire", "right:2em;bottom:5.8em", "big"], ["aim", "aim", "right:9em;bottom:6em", ""], ["jump", "jump", "right:1.4em;bottom:.9em", ""], ["crouch", "crouch", "right:6.4em;bottom:.9em", ""], ["reload", "reload", "right:8.5em;bottom:11.3em", ""], ["grenade", "grenade", "right:2.9em;bottom:13em", ""], ["swap", "", "right:7.7em;bottom:16.6em", ""], ["melee", "melee", "right:14em;bottom:9em", ""], ["use", "hand", "right:14em;bottom:2.6em", "act"], ["pause", "pause", "right:.8em;top:.8em", ""]] as const).map(([a, i, p, c]) => `<div class="tb ${c}" data-a="${a}" style="${p}">${i ? icon(i) : ""}${a === "pause" ? "" : `<b></b>`}${a === "grenade" ? "<u></u>" : ""}</div>`).join("");
    this.relabel();
    const pad = l.querySelector<HTMLElement>("#pad")!; const look = l.querySelector<HTMLElement>("#look")!;
    const stick = (this.parts.stick = l.querySelector<HTMLElement>("#stick")!); const knob = (this.parts.knob = stick.querySelector("i")!);
    this.parts.aim = l.querySelector<HTMLElement>('[data-a="aim"]')!;
    this.parts.use = l.querySelector<HTMLElement>('[data-a="use"]')!; this.parts.use.hidden = true;
    let id = -1; let ox = 0; let oy = 0;
    const R = (): number => stick.offsetWidth * 0.42;
    pad.addEventListener("pointerdown", (e) => { if (id >= 0) return; id = e.pointerId; pad.setPointerCapture(id); const b = stick.getBoundingClientRect(); ox = b.left + b.width / 2; oy = b.top + b.height / 2; if (Math.hypot(e.clientX - ox, e.clientY - oy) > b.width * 0.7) { ox = e.clientX; oy = e.clientY; } move(e); });
    const move = (e: PointerEvent): void => {
      if (e.pointerId !== id) return;
      let x = (e.clientX - ox) / R(); let y = (e.clientY - oy) / R(); const d = Math.hypot(x, y);
      if (d > 1) { x /= d; y /= d; }
      this.sx = Math.abs(x) < 0.12 ? 0 : x; this.sy = Math.abs(y) < 0.12 ? 0 : y;
      knob.style.transform = `translate(${x * R()}px,${y * R()}px)`;
    };
    const up = (e: PointerEvent): void => { if (e.pointerId !== id) return; id = -1; this.sx = this.sy = 0; knob.style.removeProperty("transform"); };
    pad.addEventListener("pointermove", move); pad.addEventListener("pointerup", up); pad.addEventListener("pointercancel", up);
    const drags = new Map<number, [number, number]>();
    const drag = (el: HTMLElement): void => {
      el.addEventListener("pointerdown", (e) => { drags.set(e.pointerId, [e.clientX, e.clientY]); el.setPointerCapture(e.pointerId); });
      el.addEventListener("pointermove", (e) => { const p = drags.get(e.pointerId); if (!p) return; const u = 0.0052 * Math.min(2, 800 / Math.max(420, innerWidth)); this.turn((e.clientX - p[0]) * u, (e.clientY - p[1]) * u); p[0] = e.clientX; p[1] = e.clientY; });
      const end = (e: PointerEvent): void => { drags.delete(e.pointerId); };
      el.addEventListener("pointerup", end); el.addEventListener("pointercancel", end);
    };
    drag(look);
    for (const b of l.querySelectorAll<HTMLElement>(".tb")) {
      const a = b.dataset.a!;
      const set = (on: boolean): void => {
        if (a !== "aim") b.classList.toggle("on", on);
        if (a === "fire") this.touchFire = on; else if (a === "jump") this.touchJump = on; else if (a === "crouch") this.touchCrouch = on; else if (a === "use") this.touchUse = on; else if (a === "melee") this.touchMelee = on;
        else if (on) { if (a === "aim") { this.touchAim = !this.touchAim; b.classList.toggle("on", this.touchAim); } else this.onAction(a as Action); }
      };
      b.addEventListener("pointerdown", () => set(true)); b.addEventListener("pointerup", () => set(false)); b.addEventListener("pointercancel", () => set(false));
      if (a === "fire" || a === "aim") drag(b);
    }
  }
}
