/** Application : relie la simulation, la vue, les entrées, le son, l'interface et la plateforme. */
import { GameAudio } from "./audio/audio";
import { AVERAGE, Bot, EXPERT, NOVICE, type BotSkill } from "./core/bot";
import { STARTING_GLYPHS, type GlyphId } from "./core/glyphs";
import { dayOf, Profile, SAVE_KEY, type RunSummary } from "./core/profile";
import { recognize } from "./core/recognizer";
import { NO_BONUSES, type CastAim, type GameEvent, type RunConfig } from "./core/types";
import { DT, World } from "./core/world";
import { Input, type Stroke } from "./input";
import { Platform } from "./platform/sdk";
import { GameView, type Quality } from "./render/view";
import { Portraits } from "./render/portraits";
import { Hud } from "./ui/hud";
import { currentLang, nameOf, setLang, t } from "./ui/i18n";
import { Screens } from "./ui/screens";
import { Tutorial } from "./ui/tutorial";

type State = "menu" | "run" | "ending" | "victory" | "results";

export class App {
  readonly profile: Profile;
  readonly audio = new GameAudio();
  readonly view: GameView;
  readonly input: Input;
  readonly hud: Hud;
  readonly screens: Screens;
  readonly tutorial: Tutorial;
  readonly portraits: Portraits;
  world: World;
  state: State = "menu";
  paused = false;
  daily = false;
  private bot: Bot | null = null;
  private acc = 0;
  private last = 0;
  /** Réserve de ralenti pendant le tracé, en secondes réelles. */
  focusLeft = 2.6;
  private focus = 0;
  private hitStop = 0;
  private endTimer = 0;
  private hint: GlyphId | null = null;
  private hintTimer = 0;
  private queued: { glyph: GlyphId; accuracy: number; aim: CastAim } | null = null;
  private day = dayOf(new Date());
  private saveTimer = 0;
  private hidden = false;
  private ad = false;
  private frames = 0;
  private frameTime = 0;
  private slow = 0;
  private scale = 1;
  /** Vitesse d'essai (outils de développement). */
  speed = 1;
  errors = 0;

  constructor(readonly canvas: HTMLCanvasElement, surface: HTMLElement, ui: HTMLElement, readonly platform: Platform, preserve: boolean) {
    this.profile = new Profile(platform.read(SAVE_KEY));
    this.profile.refreshDay(this.day);
    setLang(this.profile.data.settings.lang, platform.locale);
    this.view = new GameView(canvas, "Lilita One", preserve);
    this.portraits = new Portraits(this.view.renderer);
    this.input = new Input(surface);
    this.input.touch = platform.device ? platform.device !== "desktop" : matchMedia("(pointer: coarse)").matches;
    this.hud = new Hud(ui, this);
    this.tutorial = new Tutorial(ui, this);
    this.screens = new Screens(ui, this);
    this.world = this.attract();
    this.input.onGesture = () => this.audio.unlock();
    this.input.onMode = () => this.applyMode();
    this.input.onDash = () => {
      if (this.active) this.world.dash();
    };
    this.input.onRelease = (s) => this.releaseStroke(s);
    this.input.onKey = (c) => this.key(c);
    this.applyMode();
    this.applySettings();
    platform.onMute = (m) => this.audio.setMuted(m);
    this.audio.setMuted(platform.muted);
    window.addEventListener("resize", () => this.resize());
    document.addEventListener("visibilitychange", () => this.visibility());
    window.addEventListener("pagehide", () => this.autosave());
    this.resize();
  }

  private applyMode(): void {
    document.documentElement.classList.toggle("touch", this.input.touch);
  }

  get active(): boolean {
    return this.state === "run" && !this.paused && this.world.phase === "play";
  }

  // ───────────────────────────── Réglages et sauvegarde ─────────────────────────────

  applySettings(): void {
    const s = this.profile.data.settings;
    this.audio.setVolumes(s.music, s.sfx);
    this.view.reducedMotion = !s.shake;
    this.view.showNumbers = s.numbers;
    setLang(s.lang, this.platform.locale);
    const q: Quality = s.quality === "auto" ? (this.input.touch ? 1 : 2) : s.quality === "high" ? 2 : s.quality === "medium" ? 1 : 0;
    this.scale = 1;
    this.slow = 0;
    if (q !== this.view.currentQuality) this.view.setQuality(q);
    else this.view.setQuality(q, 1);
  }

  save(): void {
    this.platform.write(SAVE_KEY, this.profile.serialize());
  }

  /** Enregistre la partie en cours comme si elle s'arrêtait là : fermer l'onglet ne fait rien perdre. */
  private autosave(): void {
    if (this.state !== "run" && this.state !== "ending" && this.state !== "victory") return;
    if (this.bot || this.world.time < 5) return;
    const copy = new Profile(this.profile.serialize());
    copy.finishRun(this.world, this.daily, this.day);
    copy.data.tutorial = this.profile.data.tutorial || this.tutorial.done;
    this.platform.write(SAVE_KEY, copy.serialize());
  }

  private visibility(): void {
    this.hidden = document.hidden;
    this.audio.suspend(this.hidden || this.ad);
    if (this.hidden) {
      this.input.release();
      this.autosave();
      if (this.state === "run") this.pause();
    }
    this.last = 0;
  }

  resize(): void {
    this.view.resize(window.innerWidth, window.innerHeight);
  }

  // ───────────────────────────── Navigation ─────────────────────────────

  /** Le menu montre une partie jouée toute seule, en arrière-plan. */
  private attract(): World {
    const d = this.profile.data;
    const w = new World({
      stage: d.stage, seed: 7 + Math.floor(Math.random() * 1000), mage: d.mage, tier: 0, bonuses: { ...NO_BONUSES, hp: 80, power: 6 }, pool: ["vee", "spiral", "star"], modifiers: [], tutorial: false,
    });
    w.time = 50;
    this.bot = new Bot(w, { ...AVERAGE, castEvery: 1.8 }, 3);
    this.view.setStage(d.stage);
    return w;
  }

  /** Relance le décor du menu quand le monde ou le mage choisi change. */
  refreshMenu(): void {
    if (this.state === "menu") this.world = this.attract();
  }

  toMenu(): void {
    this.day = dayOf(new Date());
    this.profile.refreshDay(this.day);
    this.save();
    this.state = "menu";
    this.paused = false;
    this.input.enabled = false;
    this.input.release();
    this.platform.gameplay(false);
    this.hud.show(false);
    this.tutorial.stop();
    this.world = this.attract();
    this.audio.setSong("menu");
    this.audio.stroke(false);
    this.screens.menu();
  }

  start(config: RunConfig, daily = false, bot: BotSkill | null = null): void {
    this.world = new World(config);
    this.daily = daily;
    this.bot = bot ? new Bot(this.world, bot, config.seed) : null;
    this.state = "run";
    this.paused = false;
    this.acc = 0;
    this.focusLeft = this.world.focusDuration;
    this.hitStop = 0;
    this.queued = null;
    this.saveTimer = 0;
    this.view.setStage(config.stage);
    this.view.clearEffects();
    this.input.release();
    this.input.enabled = true;
    this.screens.clear();
    this.hud.begin(this.world);
    this.hud.show(true);
    this.audio.setSong(config.stage);
    this.audio.jingle("start");
    this.tutorial.begin(this.world);
    this.platform.gameplay(true);
    if (!config.tutorial) this.hud.banner(nameOf(config.stage), daily ? t("daily") : config.tier > 0 ? `${t("tier")} ${config.tier}` : "", "world");
  }

  play(): void {
    this.start(this.profile.runConfig((Math.random() * 2 ** 31) | 0));
  }
  playDaily(): void {
    this.start(Profile.dailyConfig(this.day, this.profile.bonuses()), true);
  }
  dailyConfig(): RunConfig {
    return Profile.dailyConfig(this.day, this.profile.bonuses());
  }

  /** Nouvelle partie depuis l'écran de résultats : seul endroit où une publicité peut passer. */
  async again(): Promise<void> {
    const daily = this.daily;
    this.ad = true;
    await this.platform.midgameAd(() => this.audio.suspend(true));
    this.ad = false;
    this.audio.suspend(this.hidden);
    if (daily) this.playDaily();
    else this.play();
  }

  pause(): void {
    if (this.state !== "run" || this.paused || this.world.phase !== "play") return;
    this.paused = true;
    this.input.release();
    this.input.enabled = false;
    this.view.strokes.setLive(null, null);
    this.audio.stroke(false);
    this.platform.gameplay(false);
    this.screens.pause();
  }

  resume(): void {
    if (!this.paused) return;
    this.paused = false;
    this.input.enabled = true;
    this.screens.clear();
    this.platform.gameplay(true);
  }

  /** Abandon volontaire : la partie est comptée et l'encre conservée. */
  quit(): void {
    this.paused = false;
    this.finish();
  }

  restart(): void {
    if (!this.bot && this.world.time > 5) {
      this.profile.finishRun(this.world, this.daily, this.day);
      this.save();
    }
    if (this.daily) this.playDaily();
    else this.play();
  }

  finish(): void {
    const s: RunSummary = this.profile.finishRun(this.world, this.daily, this.day);
    this.save();
    this.state = "results";
    this.input.enabled = false;
    this.input.release();
    this.platform.gameplay(false);
    this.hud.show(false);
    this.tutorial.stop();
    this.audio.stroke(false);
    this.screens.results(s);
  }

  endless(): void {
    this.world.continueEndless();
    this.state = "run";
    this.input.enabled = true;
    this.screens.clear();
    this.hud.show(true);
    this.hud.banner(t("endless"), "", "world");
    this.platform.gameplay(true);
  }

  private key(code: string): void {
    if (this.screens.key(code)) return;
    if (code === "KeyP") {
      if (this.paused) this.resume();
      else this.pause();
    }
  }

  choose(i: number): void {
    if (!this.world.choose(i)) return;
    this.audio.ui("card");
    this.screens.clear();
    this.input.enabled = true;
    this.hud.spells();
    const q = this.queued;
    this.queued = null;
    if (q && this.world.phase === "play") this.world.cast(q.glyph, q.accuracy, q.aim);
  }

  // ───────────────────────────── Tracé ─────────────────────────────

  private owned(): GlyphId[] {
    return Object.keys(this.world.player.spells) as GlyphId[];
  }

  private releaseStroke(s: Stroke): void {
    this.audio.stroke(false);
    this.view.strokes.setLive(null, null);
    if (this.state !== "run" || this.paused) return;
    const w = this.world;
    const c = s.points.reduce((a, p) => ({ x: a.x + p.x / s.points.length, y: a.y + p.y / s.points.length }), { x: 0, y: 0 });
    const r = recognize(s.points, this.owned());
    if (!r) {
      if (s.length < 40) return;
      this.view.strokes.release(s.points, null, false, false);
      this.audio.feedback("fizzle");
      this.hud.pop(c.x, c.y, t("unknown"), "miss");
      return;
    }
    const aim = this.aim(s, r.glyph);
    if (w.phase === "levelup") {
      // Le niveau est monté pendant le tracé : le sort partira juste après le choix de la carte.
      this.queued = { glyph: r.glyph, accuracy: r.accuracy, aim };
      this.view.strokes.release(s.points, r.glyph, r.accuracy >= 0.9, true);
      return;
    }
    this.cast(r.glyph, r.accuracy, aim, c, s);
  }

  private cast(glyph: GlyphId, accuracy: number, aim: CastAim, at: { x: number; y: number }, s: Stroke | null): void {
    const res = this.world.cast(glyph, accuracy, aim);
    if (res === "locked") return;
    const ok = res !== "cooldown";
    const perfect = accuracy >= 0.9;
    if (s) this.view.strokes.release(s.points, glyph, perfect, ok);
    if (!ok) {
      this.audio.feedback("cooldown");
      this.hud.pop(at.x, at.y, t("recharging"), "miss");
      this.hud.nudge(glyph);
      return;
    }
    this.tutorial.onCast(glyph);
    if (res === "seal") return;
    if (perfect) {
      this.audio.feedback("perfect");
      this.hitStop = Math.max(this.hitStop, 0.06);
    } else if (accuracy > 0.6) this.audio.feedback("good");
    this.hud.pop(at.x, at.y, t(perfect ? "perfect" : accuracy > 0.72 ? "great" : accuracy > 0.45 ? "good" : "sloppy"), perfect ? "perfect" : accuracy > 0.45 ? "ok" : "miss", nameOf(glyph), glyph);
  }

  /** Visée. À la souris, le sort naît là où l'on dessine ; au doigt, il vise tout seul le groupe le plus dense. */
  private aim(s: Stroke, glyph: GlyphId): CastAim {
    const a = this.view.aimFrom(s.points, glyph);
    const p = this.world.player;
    if (!s.touch) {
      if (glyph === "line") {
        const g = this.view.toGround(s.points[0]!.x, s.points[0]!.y);
        // Léger recul : la lance est déjà lancée quand elle atteint le début du trait.
        a.fromX = g.x - a.dx * 1.2;
        a.fromZ = g.z - a.dz * 1.2;
      }
      return a;
    }
    const near = this.world.enemies.filter((e) => e.alive && Math.hypot(e.x - p.x, e.z - p.z) < 11);
    if (glyph === "line" || glyph === "vee") {
      // Aide à la visée : la direction s'aligne sur le meilleur couloir proche du trait.
      const base = Math.atan2(a.dx, a.dz);
      let best = -1;
      let pick = base;
      for (let i = -6; i <= 6; i++) {
        const b = base + i * 0.07;
        const dx = Math.sin(b);
        const dz = Math.cos(b);
        let n = -Math.abs(i) * 0.12;
        for (const e of near) {
          const along = (e.x - p.x) * dx + (e.z - p.z) * dz;
          const off = Math.abs((e.x - p.x) * dz - (e.z - p.z) * dx);
          if (along > 0 && off < e.radius + 0.7) n += e.elite || e === this.world.boss ? 4 : 1;
        }
        if (n > best) {
          best = n;
          pick = b;
        }
      }
      return { ...a, dx: Math.sin(pick), dz: Math.cos(pick) };
    }
    let best = 0;
    let x = p.x + p.dashX * 3;
    let z = p.z + p.dashZ * 3;
    for (const e of near) {
      let n = 0;
      for (const o of near) if (Math.hypot(o.x - e.x, o.z - e.z) < 2.8) n += o === this.world.boss ? 12 : o.elite ? 4 : 1;
      n *= 1.15 - Math.hypot(e.x - p.x, e.z - p.z) * 0.03;
      if (n > best) {
        best = n;
        x = e.x;
        z = e.z;
      }
    }
    return { x, z, dx: a.dx, dz: a.dz, radius: 2.8 };
  }

  // ───────────────────────────── Boucle ─────────────────────────────

  run(): void {
    const loop = (now: number): void => {
      requestAnimationFrame(loop);
      if (this.hidden) return;
      const dt = this.last ? Math.min(0.1, (now - this.last) / 1000) : 1 / 60;
      this.last = now;
      try {
        this.frame(dt);
      } catch (e) {
        // Une erreur isolée ne doit pas figer le jeu ; répétée, on propose de recharger.
        console.error(e);
        if (++this.errors === 30) {
          this.autosave();
          this.screens.fatal(t("crash"));
        }
      }
    };
    requestAnimationFrame(loop);
  }

  frame(dt: number): void {
    const w = this.world;
    const s = this.input.stroke;
    const drawing = s !== null && s.length > 12 && this.state === "run" && !this.paused;
    // Concentration : le temps ralentit tant qu'il reste de la réserve.
    const max = w.focusDuration;
    if (drawing) this.focusLeft = Math.max(0, this.focusLeft - dt);
    else this.focusLeft = Math.min(max, this.focusLeft + dt * 1.1);
    const want = drawing ? (this.focusLeft > 0 ? 1 : 0.35) : 0;
    this.focus += (want - this.focus) * Math.min(1, dt * (drawing ? 22 : 12));
    let scale = 1 - this.focus * (1 - w.focusScale);
    if (this.hitStop > 0) {
      this.hitStop -= dt;
      scale *= 0.12;
    }
    let gdt = 0;
    if (this.state === "menu" || (this.state === "run" && !this.paused)) {
      if (w.phase === "play") gdt = dt * scale;
      else if (w.phase === "levelup") gdt = dt * 0.02;
    }
    if (this.state === "ending") gdt = dt * (w.phase === "won" ? 0.4 : 0.5);
    if (this.state === "victory" || this.state === "results") gdt = dt * 0.3;

    if (this.state === "run" && !this.bot) {
      const a = this.input.axis();
      w.move.x = a.x;
      w.move.z = a.z;
    }
    if (w.phase === "play" && !this.paused) {
      this.acc += gdt * this.speed;
      let n = Math.max(8, this.speed * 7);
      while (this.acc >= DT && n-- > 0 && w.phase === "play") {
        this.acc -= DT;
        if (this.bot) this.driveBot(w);
        w.step();
      }
      if (this.acc >= DT) this.acc = 0;
    } else if (this.bot && w.phase === "levelup") this.driveBot(w);

    if (this.state === "run" && !this.paused) this.tutorial.update(dt, w);
    this.flushEvents(w);
    this.view.frame(w, Math.min(1, this.acc / DT), dt, gdt, this.focus);

    if (s && this.state === "run" && !this.paused) this.liveStroke(s, dt);
    if (this.state !== "menu") this.hud.update(dt);
    this.transitions(w, dt);
    this.updateMusic(w);
    this.measure(dt);
  }

  private driveBot(w: World): void {
    const c = this.bot!.update(DT);
    if (!c) return;
    if (this.state === "run") this.cast(c.glyph, c.accuracy, c.aim, this.view.toScreen(c.aim.x, 0, c.aim.z), null);
    else w.cast(c.glyph, c.accuracy, c.aim);
    if (this.state === "menu" && w.time > 100) w.time = 50;
  }

  private liveStroke(s: Stroke, dt: number): void {
    this.hintTimer -= dt;
    if (s.points.length < 3) this.hint = null;
    else if (this.hintTimer <= 0) {
      this.hintTimer = 0.07;
      this.hint = s.length > 70 ? (recognize(s.points, this.owned())?.glyph ?? null) : null;
    }
    this.view.strokes.setLive(s.points, this.hint);
    this.hud.hint(this.hint);
    const last = s.points[s.points.length - 1]!;
    this.audio.stroke(s.length > 12, last.y / window.innerHeight, s.length / Math.max(0.05, (performance.now() - s.start) / 1000));
  }

  private flushEvents(w: World): void {
    const list = w.events;
    if (list.length === 0) return;
    w.events = [];
    const run = this.state !== "menu";
    for (const e of list) {
      this.view.handle(e, w);
      if (!run) continue;
      this.audio.event(e, w.player.x);
      this.hud.event(e);
      this.tutorial.event(e);
      this.react(e);
    }
  }

  private react(e: GameEvent): void {
    if (e.k === "kill" && e.elite) this.hitStop = Math.max(this.hitStop, 0.07);
    else if (e.k === "hurt") this.hitStop = Math.max(this.hitStop, 0.05);
    else if (e.k === "seal") this.hitStop = Math.max(this.hitStop, 0.09);
    else if (e.k === "bossDown") {
      this.platform.happy();
      this.audio.jingle("victory");
    } else if (e.k === "dead") this.audio.jingle("defeat");
  }

  private transitions(w: World, dt: number): void {
    if (this.state === "menu") {
      if (w.phase === "dead" || w.phase === "won") this.world = this.attract();
      return;
    }
    if (this.state === "run") {
      if (w.phase === "levelup" && !this.input.stroke && !this.bot && !this.screens.cardsOpen) {
        this.input.enabled = false;
        this.input.release();
        this.screens.cards(w);
      }
      if (w.phase === "won" || w.phase === "dead") {
        this.state = "ending";
        this.endTimer = w.phase === "won" ? 2.6 : 1.9;
        this.input.enabled = false;
        this.input.release();
        this.view.strokes.setLive(null, null);
        this.audio.stroke(false);
      }
      this.saveTimer += dt;
      if (this.saveTimer > 20) {
        this.saveTimer = 0;
        this.autosave();
      }
    } else if (this.state === "ending") {
      this.endTimer -= dt;
      if (this.endTimer > 0) return;
      if (w.phase === "won") {
        this.state = "victory";
        this.platform.gameplay(false);
        this.hud.show(false);
        this.screens.victory();
      } else this.finish();
    }
  }

  private updateMusic(w: World): void {
    if (this.state === "menu") this.audio.setIntensity(0.3, false);
    else if (this.state === "run") {
      const m = w.time / 60;
      const crowd = Math.min(1, w.enemies.length / 90);
      this.audio.setIntensity(this.paused ? 0.1 : Math.min(1, 0.32 + m * 0.07 + crowd * 0.35), w.boss !== null && !this.paused);
    } else this.audio.setIntensity(0.1, false);
    this.audio.setFocus(this.paused || this.screens.cardsOpen ? 0.85 : this.focus * 0.9);
  }

  /** Qualité automatique : on baisse d'un cran quand la cadence reste trop basse. */
  private measure(dt: number): void {
    if (this.profile.data.settings.quality !== "auto" || dt >= 0.1) return;
    this.frames++;
    this.frameTime += dt;
    if (this.frameTime < 2) return;
    const fps = this.frames / this.frameTime;
    this.frames = 0;
    this.frameTime = 0;
    this.slow = fps < 48 ? this.slow + (fps < 32 ? 2 : 1) : 0;
    if (this.slow < 2) return;
    this.slow = 0;
    const q = this.view.currentQuality;
    if (q > 0) this.view.setQuality((q - 1) as Quality, this.scale);
    else if (this.scale > 0.55) {
      this.scale = Math.max(0.55, this.scale * 0.8);
      this.view.setQuality(0, this.scale);
    }
  }

  get lang(): "en" | "fr" {
    return currentLang();
  }
}

/** Paramètres d'URL réservés aux essais : ?auto=expert&stage=ember&time=300&speed=4&seed=1 */
export function devStart(app: App, q: URLSearchParams): boolean {
  const auto = q.get("auto");
  if (!auto && !q.has("stage") && !q.has("time")) return false;
  const skill = auto === "novice" ? NOVICE : auto === "average" ? AVERAGE : auto ? EXPERT : null;
  const stage = q.get("stage") ?? "meadow";
  app.start({
    stage: stage === "ember" || stage === "library" ? stage : "meadow", seed: Number(q.get("seed") ?? 1), mage: (q.get("mage") as never) ?? "quill", tier: 0,
    bonuses: { ...NO_BONUSES, hp: Number(q.get("hp") ?? 4), power: Number(q.get("power") ?? 5) }, pool: ["vee", "spiral", "heart", "star"], modifiers: [], tutorial: q.has("tutorial"),
  }, false, skill);
  app.speed = Number(q.get("speed") ?? 1);
  const skip = Number(q.get("time") ?? 0);
  if (skip > 0) {
    const w = app.world;
    for (const g of STARTING_GLYPHS) w.player.spells[g] = Math.min(5, 1 + Math.floor(skip / 100));
    w.player.spells.vee = 3;
    w.player.spells.spiral = 3;
    w.player.spells.star = 3;
    w.player.level = 1 + Math.floor(skip / 25);
    w.player.passives = { multibolt: 2, power: 3 };
    w.time = skip;
    app.hud.spells();
  }
  return true;
}
