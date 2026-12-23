/** Entrées : clavier (positions physiques, donc ZQSD comme WASD), souris, et deux pouces sur écran tactile. */
import type { Pt } from "./core/glyphs";
import { pathLength } from "./core/glyphs";

export interface Stroke {
  readonly id: number;
  readonly touch: boolean;
  readonly points: Pt[];
  readonly start: number;
  length: number;
}

const DIRS: Record<string, readonly [number, number]> = {
  KeyW: [0, -1], KeyA: [-1, 0], KeyS: [0, 1], KeyD: [1, 0], ArrowUp: [0, -1], ArrowLeft: [-1, 0], ArrowDown: [0, 1], ArrowRight: [1, 0],
};
/** En dessous de cette longueur, un contact bref est un appui, pas un tracé. */
const TAP = 14;

export class Input {
  /** Les gestes de jeu ne sont pris en compte que pendant une partie. */
  enabled = false;
  touch = false;
  stroke: Stroke | null = null;
  joy: { id: number; ox: number; oy: number; x: number; y: number } | null = null;
  onRelease: (s: Stroke) => void = () => undefined;
  onDash: () => void = () => undefined;
  onKey: (code: string) => void = () => undefined;
  onGesture: () => void = () => undefined;
  onMode: () => void = () => undefined;
  private readonly keys = new Set<string>();

  constructor(private readonly surface: HTMLElement) {
    const opt = { passive: false } as const;
    window.addEventListener("keydown", (e) => {
      if (e.ctrlKey || e.metaKey || e.altKey) return;
      this.onGesture();
      if (e.code in DIRS || e.code === "Space") {
        if (this.enabled) {
          e.preventDefault();
          this.setTouch(false);
        } else if (e.code.startsWith("Arrow")) e.preventDefault();
        if (e.code in DIRS) this.keys.add(e.code);
      }
      if (e.repeat) return;
      if (e.code === "Space" && this.enabled) this.onDash();
      this.onKey(e.code);
    });
    window.addEventListener("keyup", (e) => this.keys.delete(e.code));
    window.addEventListener("blur", () => this.release());
    window.addEventListener("pointerdown", () => this.onGesture(), true);
    window.addEventListener("touchend", () => this.onGesture(), true);
    window.addEventListener("contextmenu", (e) => e.preventDefault());
    // Empêche le zoom et le défilement de la page (iOS ignore user-scalable).
    for (const n of ["gesturestart", "gesturechange"]) document.addEventListener(n, (e) => e.preventDefault(), opt);
    surface.addEventListener("touchstart", (e) => e.preventDefault(), opt);
    surface.addEventListener("pointerdown", (e) => this.down(e));
    surface.addEventListener("pointermove", (e) => this.moved(e));
    surface.addEventListener("pointerup", (e) => this.up(e));
    surface.addEventListener("pointercancel", (e) => this.cancel(e.pointerId));
  }

  private setTouch(on: boolean): void {
    if (this.touch === on) return;
    this.touch = on;
    this.onMode();
  }

  private down(e: PointerEvent): void {
    if (!this.enabled) return;
    const touch = e.pointerType === "touch";
    this.setTouch(touch);
    if (!touch && e.button === 2) {
      this.onDash();
      return;
    }
    if (!touch && e.button !== 0) return;
    try {
      this.surface.setPointerCapture(e.pointerId);
    } catch {
      // Pointeur déjà relâché : sans conséquence.
    }
    if (touch && !this.joy && this.inPad(e.clientX, e.clientY)) {
      this.joy = { id: e.pointerId, ox: e.clientX, oy: e.clientY, x: 0, y: 0 };
      return;
    }
    if (this.stroke) return;
    this.stroke = { id: e.pointerId, touch, points: [{ x: e.clientX, y: e.clientY }], start: performance.now(), length: 0 };
  }

  /** Zone du pouce gauche : la moitié gauche ; en portrait, seulement le bas, pour laisser le reste au tracé. */
  private inPad(x: number, y: number): boolean {
    const W = window.innerWidth;
    const H = window.innerHeight;
    return x < W * 0.45 && (W >= H || y > H * 0.58);
  }

  /** Rayon du joystick, en pixels. */
  get joyRadius(): number {
    return Math.max(38, Math.min(64, Math.min(window.innerWidth, window.innerHeight) * 0.13));
  }

  private moved(e: PointerEvent): void {
    const j = this.joy;
    if (j && j.id === e.pointerId) {
      const r = this.joyRadius;
      let dx = e.clientX - j.ox;
      let dy = e.clientY - j.oy;
      const d = Math.hypot(dx, dy);
      // La base suit le pouce s'il s'éloigne : on ne perd jamais le contrôle.
      if (d > r * 1.35) {
        j.ox += (dx / d) * (d - r * 1.35);
        j.oy += (dy / d) * (d - r * 1.35);
        dx = e.clientX - j.ox;
        dy = e.clientY - j.oy;
      }
      const k = Math.min(1, Math.hypot(dx, dy) / r);
      const l = Math.hypot(dx, dy) || 1;
      j.x = k < 0.16 ? 0 : (dx / l) * k;
      j.y = k < 0.16 ? 0 : (dy / l) * k;
      return;
    }
    const s = this.stroke;
    if (!s || s.id !== e.pointerId) return;
    // Un bouton relâché hors de la fenêtre ne déclenche pas toujours pointerup.
    if (!s.touch && (e.buttons & 1) === 0) {
      this.finish();
      return;
    }
    const list = e.getCoalescedEvents?.() ?? [];
    for (const c of list.length ? list : [e]) {
      const last = s.points[s.points.length - 1]!;
      const d = Math.hypot(c.clientX - last.x, c.clientY - last.y);
      if (d < 2 || s.points.length > 1500) continue;
      s.points.push({ x: c.clientX, y: c.clientY });
      s.length += d;
    }
  }

  private up(e: PointerEvent): void {
    if (this.joy?.id === e.pointerId) this.joy = null;
    else if (this.stroke?.id === e.pointerId) this.finish();
  }

  private cancel(id: number): void {
    if (this.joy?.id === id) this.joy = null;
    if (this.stroke?.id === id) this.stroke = null;
  }

  private finish(): void {
    const s = this.stroke;
    this.stroke = null;
    if (!s) return;
    if (pathLength(s.points) < TAP) {
      if (s.touch && performance.now() - s.start < 280) this.onDash();
      return;
    }
    this.onRelease(s);
  }

  release(): void {
    this.keys.clear();
    this.joy = null;
    this.stroke = null;
  }

  axis(): { x: number; z: number } {
    if (this.joy) return { x: this.joy.x, z: this.joy.y };
    let x = 0;
    let z = 0;
    for (const k of this.keys) {
      const d = DIRS[k]!;
      x += d[0];
      z += d[1];
    }
    const l = Math.hypot(x, z);
    return l > 0 ? { x: x / l, z: z / l } : { x: 0, z: 0 };
  }
}
