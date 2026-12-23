/** Son du jeu, entièrement synthétisé (WebAudio) : aucune ressource à télécharger. */
import type { GlyphId } from "../core/glyphs";
import type { GameEvent } from "../core/types";
import type { StageId } from "../data/stages";

type Ctx = BaseAudioContext;
const midi = (n: number): number => 440 * 2 ** ((n - 69) / 12);
const PENTA = [0, 3, 5, 7, 10, 12, 15, 17, 19, 22, 24];

interface Song {
  readonly root: number;
  readonly bpm: number;
  /** Accords : décalages de demi-tons par rapport à la fondamentale. */
  readonly chords: readonly (readonly number[])[];
  readonly motif: readonly (number | null)[];
  readonly wave: OscillatorType;
}

const SONGS: Record<StageId | "menu", Song> = {
  menu: { root: 50, bpm: 84, chords: [[0, 7, 15], [-4, 3, 12], [3, 10, 19], [-2, 5, 14]], motif: [12, null, 15, null, 19, null, 17, 15, null, null, 14, null, 12, null, null, null], wave: "triangle" },
  meadow: { root: 50, bpm: 118, chords: [[0, 7, 15], [-4, 3, 12], [3, 10, 19], [-2, 5, 14]], motif: [12, null, null, 15, null, 17, 19, null, 22, null, 19, null, 17, null, 15, null], wave: "triangle" },
  ember: { root: 52, bpm: 126, chords: [[0, 7, 15], [1, 8, 13], [-4, 3, 12], [-2, 5, 10]], motif: [12, 12, null, 13, null, 12, null, 8, null, 7, null, 8, 12, null, null, null], wave: "sawtooth" },
  library: { root: 47, bpm: 122, chords: [[0, 7, 15], [5, 12, 20], [-4, 3, 12], [-1, 7, 14]], motif: [19, null, 20, 19, null, 15, null, 12, 14, null, 15, null, 11, null, 12, null], wave: "square" },
};

export class Mixer {
  readonly out: DynamicsCompressorNode;
  readonly sfx: GainNode;
  readonly music: GainNode;
  readonly musicFilter: BiquadFilterNode;
  readonly verb: GainNode;
  readonly master: GainNode;
  readonly noise: AudioBuffer;

  constructor(readonly ctx: Ctx) {
    this.master = ctx.createGain();
    this.out = ctx.createDynamicsCompressor();
    this.out.threshold.value = -14;
    this.out.ratio.value = 8;
    this.out.attack.value = 0.003;
    this.out.release.value = 0.16;
    this.out.connect(this.master);
    this.master.connect(ctx.destination);
    this.sfx = ctx.createGain();
    this.sfx.connect(this.out);
    this.music = ctx.createGain();
    this.musicFilter = ctx.createBiquadFilter();
    this.musicFilter.type = "lowpass";
    this.musicFilter.frequency.value = 18000;
    this.music.connect(this.musicFilter);
    this.musicFilter.connect(this.out);
    this.noise = ctx.createBuffer(1, ctx.sampleRate, ctx.sampleRate);
    const d = this.noise.getChannelData(0);
    for (let i = 0; i < d.length; i++) d[i] = Math.random() * 2 - 1;
    // Réverbération : bruit décroissant.
    const len = Math.floor(ctx.sampleRate * 1.7);
    const ir = ctx.createBuffer(2, len, ctx.sampleRate);
    for (let c = 0; c < 2; c++) {
      const b = ir.getChannelData(c);
      for (let i = 0; i < len; i++) b[i] = (Math.random() * 2 - 1) * (1 - i / len) ** 3.2;
    }
    const conv = ctx.createConvolver();
    conv.buffer = ir;
    this.verb = ctx.createGain();
    this.verb.gain.value = 0.55;
    this.verb.connect(conv);
    conv.connect(this.out);
  }

  tone(t: number, f0: number, f1: number, dur: number, vol: number, wave: OscillatorType = "sine", o: { bus?: AudioNode; attack?: number; send?: number; cut?: number; cutTo?: number; detune?: number; pan?: number } = {}): void {
    const c = this.ctx;
    const osc = c.createOscillator();
    osc.type = wave;
    osc.frequency.setValueAtTime(Math.max(10, f0), t);
    if (f1 !== f0) osc.frequency.exponentialRampToValueAtTime(Math.max(10, f1), t + dur);
    if (o.detune) osc.detune.value = o.detune;
    this.envelope(osc, t, dur, vol, o);
    osc.start(t);
    osc.stop(t + dur + 0.05);
  }

  hiss(t: number, dur: number, vol: number, type: BiquadFilterType, f0: number, f1: number, q = 1, o: { bus?: AudioNode; attack?: number; send?: number; pan?: number } = {}): void {
    const c = this.ctx;
    const src = c.createBufferSource();
    src.buffer = this.noise;
    src.loop = true;
    const f = c.createBiquadFilter();
    f.type = type;
    f.Q.value = q;
    f.frequency.setValueAtTime(f0, t);
    f.frequency.exponentialRampToValueAtTime(Math.max(20, f1), t + dur);
    src.connect(f);
    this.envelope(f, t, dur, vol, o);
    src.start(t, Math.random() * 0.8);
    src.stop(t + dur + 0.05);
  }

  private envelope(node: AudioNode, t: number, dur: number, vol: number, o: { bus?: AudioNode; attack?: number; send?: number; cut?: number; cutTo?: number; pan?: number }): void {
    const c = this.ctx;
    let head = node;
    if (o.cut) {
      const f = c.createBiquadFilter();
      f.type = "lowpass";
      f.Q.value = 3;
      f.frequency.setValueAtTime(o.cut, t);
      if (o.cutTo) f.frequency.exponentialRampToValueAtTime(o.cutTo, t + dur);
      head.connect(f);
      head = f;
    }
    const g = c.createGain();
    const a = Math.min(o.attack ?? 0.004, dur * 0.5);
    g.gain.setValueAtTime(0.0001, t);
    g.gain.exponentialRampToValueAtTime(Math.max(0.0002, vol), t + a);
    g.gain.exponentialRampToValueAtTime(0.0001, t + dur);
    head.connect(g);
    let tail: AudioNode = g;
    if (o.pan && c.createStereoPanner) {
      const p = c.createStereoPanner();
      p.pan.value = Math.max(-1, Math.min(1, o.pan));
      g.connect(p);
      tail = p;
    }
    tail.connect(o.bus ?? this.sfx);
    if (o.send) {
      const s = c.createGain();
      s.gain.value = o.send;
      tail.connect(s);
      s.connect(this.verb);
    }
  }
}

/** Joue un pas (double croche) de la musique : partagé entre le jeu et les tests hors ligne. */
export function playStep(m: Mixer, song: Song, step: number, t: number, level: number, boss: boolean): void {
  const spb = 60 / (song.bpm * (boss ? 1.12 : 1));
  const s16 = spb / 4;
  const bar = Math.floor(step / 16);
  const s = step % 16;
  const chord = song.chords[Math.floor(bar / 2) % song.chords.length]!;
  const bus = m.music;
  const root = song.root + chord[0]!;
  if (s === 0 && bar % 2 === 0) {
    // Nappe tenue sur deux mesures.
    for (const [i, n] of chord.entries())
      for (const det of [-7, 6]) m.tone(t, midi(song.root + 12 + n), midi(song.root + 12 + n), spb * 8.2, 0.034, "sawtooth", { bus, attack: 1, cut: 420 + level * 900, detune: det + i, send: 0.5, pan: det / 12 });
  }
  if (level > 0.12 && (s % 2 === 0 || level > 0.65)) {
    const n = chord[[0, 1, 2, 1, 2, 0, 1, 2][(step >> (level > 0.65 ? 0 : 1)) % 8]!]! + (s >= 8 ? 12 : 0);
    m.tone(t, midi(song.root + 24 + n), midi(song.root + 24 + n), 0.24, 0.05, song.wave, { bus, cut: 1300 + level * 2600, cutTo: 500, send: 0.45, pan: s % 4 < 2 ? -0.35 : 0.35 });
  }
  if (level > 0.28) {
    const on = boss ? s % 2 === 0 : [1, 0, 0, 1, 0, 0, 1, 0, 1, 0, 0, 1, 0, 1, 0, 0][s] === 1;
    if (on) {
      const n = root - 12 + (s === 14 ? 7 : s === 6 && boss ? 12 : 0);
      m.tone(t, midi(n), midi(n), s16 * 1.9, 0.19, "sawtooth", { bus, cut: 260 + level * 520, cutTo: 120 });
      m.tone(t, midi(n - 12), midi(n - 12), s16 * 2, 0.16, "sine", { bus });
    }
  }
  if (level > 0.4) {
    if (s % 4 === 0 && (boss || s % 8 === 0 || level > 0.6)) {
      m.tone(t, 150, 44, 0.2, 0.42, "sine", { bus });
      m.hiss(t, 0.02, 0.1, "highpass", 2500, 2500, 1, { bus });
    }
    if (s % 8 === 4) {
      m.hiss(t, 0.16, 0.13, "bandpass", 1900, 1200, 0.8, { bus, send: 0.3 });
      m.tone(t, 210, 130, 0.1, 0.1, "triangle", { bus });
    }
    if (s % 2 === 0 || boss) m.hiss(t, s % 4 === 2 ? 0.09 : 0.035, s % 4 === 2 ? 0.05 : 0.028, "highpass", 7800, 7800, 1, { bus });
  }
  if (level > 0.55 || (song === SONGS.menu && bar % 4 >= 2)) {
    const n = song.motif[(s + (bar % 2) * 0) % 16];
    if (n !== null && n !== undefined && bar % 4 !== 3) {
      const f = midi(song.root + 12 + n + (chord[0]! > 2 ? 0 : 0));
      m.tone(t, f, f, 0.42, 0.055, "square", { bus, cut: 2400, cutTo: 700, send: 0.7, pan: 0.15 });
      m.tone(t, f * 2, f * 2, 0.3, 0.018, "sine", { bus, send: 0.8 });
    }
  }
}
export { SONGS };

/** Sons de lancement, un par glyphe. */
export function playCast(m: Mixer, g: GlyphId, t: number, accuracy: number): void {
  const p = accuracy >= 0.9 ? 1 : 0.8;
  const o = { send: 0.4 };
  switch (g) {
    case "line":
      m.hiss(t, 0.32, 0.3 * p, "bandpass", 700, 5200, 1.4, o);
      m.tone(t, 980, 240, 0.28, 0.2 * p, "sawtooth", { cut: 5200, cutTo: 700, send: 0.35 });
      m.tone(t, 1960, 1960, 0.4, 0.05, "sine", o);
      break;
    case "circle":
      for (const [i, n] of [0, 7, 12, 19].entries()) m.tone(t + i * 0.03, midi(62 + n), midi(62 + n), 0.85, 0.1 * p, "sine", { attack: 0.03, send: 0.7 });
      m.hiss(t, 0.5, 0.14, "bandpass", 320, 1700, 2, o);
      m.tone(t, 90, 55, 0.35, 0.3, "sine");
      break;
    case "zigzag":
      m.hiss(t, 0.05, 0.6 * p, "highpass", 3200, 1200, 1);
      for (let i = 0; i < 6; i++) m.hiss(t + 0.03 + i * 0.045 + Math.random() * 0.02, 0.06, (0.36 - i * 0.045) * p, "bandpass", 1500 + Math.random() * 4200, 800, 3, { pan: Math.random() - 0.5, send: 0.3 });
      m.tone(t, 120, 40, 0.5, 0.34, "square", { cut: 420, cutTo: 90 });
      break;
    case "triangle":
      m.tone(t, 130, 34, 0.7, 0.5 * p, "sine");
      m.hiss(t, 0.85, 0.42 * p, "lowpass", 2600, 170, 1, o);
      m.hiss(t + 0.06, 1.1, 0.09, "bandpass", 900, 420, 0.7, o);
      break;
    case "vee":
      for (let i = 0; i < 9; i++) {
        const f = midi(86 + PENTA[Math.floor(Math.random() * 8)]!);
        m.tone(t + i * 0.024, f, f * 0.985, 0.5 - i * 0.02, 0.05 * p, "triangle", { pan: Math.random() * 1.4 - 0.7, send: 0.8 });
      }
      m.hiss(t, 0.45, 0.24 * p, "highpass", 2500, 6800, 1, o);
      break;
    case "spiral":
      m.tone(t, 420, 46, 1.2, 0.3 * p, "sawtooth", { cut: 900, cutTo: 110, send: 0.6 });
      m.tone(t, 63, 38, 1.5, 0.36, "sine", { attack: 0.1 });
      m.hiss(t, 1.1, 0.13, "bandpass", 3200, 180, 4, o);
      break;
    case "heart":
      for (const [i, n] of [0, 4, 7, 11, 14].entries()) m.tone(t + i * 0.07, midi(67 + n), midi(67 + n), 0.9, 0.09 * p, "sine", { attack: 0.02, send: 0.9 });
      break;
    case "star":
      for (let i = 0; i < 10; i++) m.tone(t + i * 0.045, midi(96 - i * 2), midi(96 - i * 2), 0.5, 0.045 * p, "sine", { pan: i / 5 - 1, send: 0.9 });
      m.hiss(t, 0.9, 0.12, "bandpass", 6500, 900, 1.5, o);
      break;
  }
}

export class GameAudio {
  private ctx: AudioContext | null = null;
  private mix: Mixer | null = null;
  private musicVol = 0.7;
  private sfxVol = 0.8;
  private muted = false;
  private suspended = false;
  private song: Song = SONGS.menu;
  private level = 0;
  private boss = false;
  private step = 0;
  private nextTime = 0;
  private timer = 0;
  private readonly last = new Map<string, number>();
  private xpChain = 0;
  private xpAt = 0;
  private draw: { osc: OscillatorNode; gain: GainNode; filter: BiquadFilterNode } | null = null;

  /** Crée le contexte au premier geste du joueur (exigence des navigateurs), et le réveille ensuite (iOS). */
  unlock(): void {
    if (!this.ctx) {
      const AC = window.AudioContext ?? (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
      if (!AC) return;
      try {
        this.ctx = new AC({ latencyHint: "interactive" });
      } catch {
        return;
      }
      this.mix = new Mixer(this.ctx);
      this.applyVolumes();
      this.nextTime = this.ctx.currentTime + 0.1;
      this.timer = window.setInterval(() => this.schedule(), 60);
      const osc = this.ctx.createOscillator();
      osc.type = "triangle";
      const filter = this.ctx.createBiquadFilter();
      filter.type = "lowpass";
      filter.frequency.value = 2200;
      const gain = this.ctx.createGain();
      gain.gain.value = 0;
      osc.connect(filter);
      filter.connect(gain);
      gain.connect(this.mix.sfx);
      const send = this.ctx.createGain();
      send.gain.value = 0.8;
      gain.connect(send);
      send.connect(this.mix.verb);
      osc.start();
      this.draw = { osc, gain, filter };
    }
    if (this.ctx.state !== "running" && !this.suspended) void this.ctx.resume().catch(() => undefined);
  }

  setVolumes(music: number, sfx: number): void {
    this.musicVol = music;
    this.sfxVol = sfx;
    this.applyVolumes();
  }
  setMuted(m: boolean): void {
    this.muted = m;
    this.applyVolumes();
  }
  private applyVolumes(): void {
    const m = this.mix;
    if (!m) return;
    const t = m.ctx.currentTime;
    m.master.gain.setTargetAtTime(this.muted ? 0 : 0.9, t, 0.03);
    m.music.gain.setTargetAtTime(this.musicVol ** 1.5 * 1.6, t, 0.05);
    m.sfx.gain.setTargetAtTime(this.sfxVol ** 1.5 * 1.35, t, 0.05);
  }

  /** Coupe tout quand l'onglet est masqué ou pendant une publicité. */
  suspend(on: boolean): void {
    this.suspended = on;
    if (!this.ctx) return;
    if (on) void this.ctx.suspend().catch(() => undefined);
    else void this.ctx.resume().catch(() => undefined);
  }

  setSong(id: StageId | "menu"): void {
    if (this.song === SONGS[id]) return;
    this.song = SONGS[id];
    this.step = 0;
  }
  setIntensity(level: number, boss: boolean): void {
    this.level += (level - this.level) * 0.05;
    if (boss !== this.boss) {
      this.boss = boss;
      this.step -= this.step % 32;
      if (boss) this.level = 1;
    }
  }

  /** Étouffe la musique pendant le tracé : on entend le temps ralentir. */
  setFocus(f: number): void {
    const m = this.mix;
    if (m) m.musicFilter.frequency.setTargetAtTime(18000 * (0.04 + 0.96 * (1 - f)) ** 1.3, m.ctx.currentTime, 0.06);
  }

  private schedule(): void {
    const c = this.ctx;
    const m = this.mix;
    if (!c || !m || c.state !== "running") return;
    if (this.nextTime < c.currentTime - 0.3) this.nextTime = c.currentTime + 0.05;
    while (this.nextTime < c.currentTime + 0.18) {
      if (this.musicVol > 0) playStep(m, this.song, this.step, this.nextTime, this.level, this.boss);
      this.step++;
      this.nextTime += 60 / (this.song.bpm * (this.boss ? 1.12 : 1)) / 4;
    }
  }

  /** Limite la cadence d'un son ; renvoie l'instant de lecture, ou null s'il faut se taire. */
  private gate(key: string, gap: number): number | null {
    const c = this.ctx;
    if (!c || !this.mix || c.state !== "running" || this.sfxVol === 0) return null;
    const t = c.currentTime;
    if (t - (this.last.get(key) ?? -9) < gap) return null;
    this.last.set(key, t);
    return t + 0.002;
  }

  /** Chant du trait : la hauteur suit la main. */
  stroke(active: boolean, height = 0.5, speed = 0): void {
    const d = this.draw;
    if (!d || !this.ctx) return;
    const t = this.ctx.currentTime;
    d.gain.gain.setTargetAtTime(active ? 0.018 + Math.min(0.05, speed * 0.00003) : 0, t, active ? 0.03 : 0.05);
    if (active) d.osc.frequency.setTargetAtTime(midi(62 + PENTA[Math.max(0, Math.min(10, Math.round((1 - height) * 10)))]!), t, 0.025);
  }

  ui(kind: "click" | "hover" | "open" | "buy" | "deny" | "card" | "reroll" | "claim"): void {
    const t = this.gate(`ui-${kind}`, 0.03);
    const m = this.mix;
    if (t === null || !m) return;
    switch (kind) {
      case "click": m.tone(t, 620, 880, 0.09, 0.14, "triangle", { send: 0.2 }); break;
      case "hover": m.tone(t, 900, 900, 0.035, 0.035, "triangle"); break;
      case "open": m.hiss(t, 0.22, 0.12, "bandpass", 700, 3200, 1.2, { send: 0.3 }); m.tone(t, 440, 660, 0.16, 0.08, "sine", { send: 0.4 }); break;
      case "buy": [0, 4, 7, 12].forEach((n, i) => m.tone(t + i * 0.055, midi(74 + n), midi(74 + n), 0.35, 0.11, "triangle", { send: 0.5 })); break;
      case "deny": m.tone(t, 190, 140, 0.16, 0.16, "square", { cut: 800 }); break;
      case "card": m.tone(t, midi(69), midi(69), 0.5, 0.12, "triangle", { send: 0.6 }); m.tone(t + 0.07, midi(76), midi(76), 0.6, 0.12, "triangle", { send: 0.6 }); m.tone(t, 110, 60, 0.2, 0.25, "sine"); break;
      case "reroll": for (let i = 0; i < 5; i++) m.tone(t + i * 0.035, 500 + i * 130, 500 + i * 130, 0.06, 0.09, "triangle"); break;
      case "claim": [0, 7, 12, 16, 19].forEach((n, i) => m.tone(t + i * 0.05, midi(72 + n), midi(72 + n), 0.5, 0.1, "sine", { send: 0.7 })); break;
    }
  }

  feedback(kind: "perfect" | "good" | "fizzle" | "cooldown", ): void {
    const t = this.gate(`fb-${kind}`, 0.08);
    const m = this.mix;
    if (t === null || !m) return;
    if (kind === "perfect") [0, 7, 12, 19, 24].forEach((n, i) => m.tone(t + i * 0.032, midi(79 + n), midi(79 + n), 0.7, 0.07, "sine", { send: 0.9 }));
    else if (kind === "good") m.tone(t, midi(79), midi(79), 0.3, 0.05, "sine", { send: 0.6 });
    else if (kind === "fizzle") {
      m.hiss(t, 0.25, 0.16, "bandpass", 1400, 300, 1.5);
      m.tone(t, 240, 110, 0.22, 0.12, "triangle");
    } else m.tone(t, 330, 300, 0.12, 0.12, "square", { cut: 1100 });
  }

  jingle(kind: "victory" | "defeat" | "start"): void {
    const t = this.gate(`jingle-${kind}`, 0.5);
    const m = this.mix;
    if (t === null || !m) return;
    if (kind === "victory") {
      const seq: [number, number][] = [[62, 0], [66, 0.13], [69, 0.26], [74, 0.39], [78, 0.65], [81, 0.78], [86, 1.04]];
      for (const [n, d] of seq) {
        m.tone(t + d, midi(n), midi(n), 1.1, 0.14, "triangle", { send: 0.8 });
        m.tone(t + d, midi(n + 12), midi(n + 12), 0.6, 0.05, "square", { cut: 3000, send: 0.6 });
      }
      for (const n of [50, 57, 62, 66]) m.tone(t + 1.04, midi(n), midi(n), 2.2, 0.1, "sawtooth", { cut: 1200, cutTo: 300, attack: 0.05, send: 0.7 });
    } else if (kind === "defeat") {
      [62, 60, 58, 53, 50].forEach((n, i) => m.tone(t + i * 0.24, midi(n), midi(n) * 0.99, 1, 0.13, "triangle", { send: 0.9 }));
      m.tone(t, 80, 30, 1.6, 0.4, "sine");
    } else {
      m.hiss(t, 0.8, 0.16, "bandpass", 300, 5000, 1, { attack: 0.5, send: 0.6 });
      [50, 57, 62, 69].forEach((n, i) => m.tone(t + 0.3 + i * 0.06, midi(n), midi(n), 1, 0.09, "triangle", { send: 0.8 }));
    }
  }

  event(e: GameEvent, playerX: number): void {
    const m = this.mix;
    if (!m) return;
    const pan = "x" in e ? Math.max(-0.7, Math.min(0.7, (e.x - playerX) / 14)) : 0;
    switch (e.k) {
      case "bolt": {
        const t = this.gate("bolt", 0.09);
        if (t !== null) m.tone(t, 1250 + Math.random() * 160, 620, 0.08, 0.03, "triangle");
        break;
      }
      case "hit": {
        const t = this.gate("hit", e.crit ? 0.05 : 0.045);
        if (t !== null) m.hiss(t, 0.045, e.crit ? 0.12 : 0.05, "bandpass", e.crit ? 2600 : 1500 + Math.random() * 700, 600, 1.4, { pan });
        break;
      }
      case "kill": {
        const t = this.gate(e.elite ? "elitekill" : "kill", e.elite ? 0 : 0.035);
        if (t === null) break;
        const f = 210 + Math.random() * 170;
        m.tone(t, f * 1.9, f * 0.55, 0.11, 0.13, "sine", { pan });
        m.hiss(t, 0.08, 0.07, "lowpass", 1500, 300, 1, { pan });
        if (e.elite) {
          m.tone(t, 160, 38, 0.6, 0.45, "sine");
          [0, 5, 9, 12].forEach((n, i) => m.tone(t + i * 0.06, midi(74 + n), midi(74 + n), 0.5, 0.09, "triangle", { send: 0.7 }));
        }
        break;
      }
      case "cast": {
        const t = this.gate(`cast-${e.glyph}`, 0.05);
        if (t !== null) playCast(m, e.glyph, t, e.accuracy);
        break;
      }
      case "explode": {
        const t = this.gate("explode", e.big ? 0.06 : 0.07);
        if (t === null) break;
        m.tone(t, e.big ? 110 : 160, 36, e.big ? 0.45 : 0.24, e.big ? 0.34 : 0.17, "sine", { pan });
        m.hiss(t, e.big ? 0.5 : 0.25, e.big ? 0.26 : 0.13, "lowpass", 2200, 160, 1, { pan, send: 0.2 });
        break;
      }
      case "pickup": {
        if (e.kind === "xp") {
          const t = this.gate("xp", 0.04);
          if (t === null) break;
          this.xpChain = t - this.xpAt < 0.5 ? Math.min(20, this.xpChain + 1) : 0;
          this.xpAt = t;
          const n = PENTA[this.xpChain % 11]! + (this.xpChain > 10 ? 12 : 0);
          m.tone(t, midi(79 + Math.min(24, n)), midi(79 + Math.min(24, n)), 0.09, 0.04, "sine", { send: 0.2 });
        } else {
          const t = this.gate("item", 0.05);
          if (t !== null) [0, 7, 12].forEach((n, i) => m.tone(t + i * 0.045, midi(76 + n), midi(76 + n), 0.3, 0.09, "triangle", { send: 0.5 }));
        }
        break;
      }
      case "levelup": {
        const t = this.gate("levelup", 0.2);
        if (t !== null) [0, 4, 7, 12, 16, 19].forEach((n, i) => m.tone(t + i * 0.05, midi(67 + n), midi(67 + n), 0.65, 0.1, "triangle", { send: 0.7 }));
        break;
      }
      case "hurt": {
        const t = this.gate("hurt", 0.1);
        if (t === null) break;
        m.tone(t, 260, 70, 0.26, 0.36, "sawtooth", { cut: 1400, cutTo: 200 });
        m.hiss(t, 0.14, 0.24, "bandpass", 900, 300, 1);
        break;
      }
      case "block": {
        const t = this.gate("block", 0.1);
        if (t === null) break;
        m.tone(t, 1480, 1400, 0.4, 0.13, "triangle", { send: 0.6 });
        m.tone(t, 2230, 2200, 0.3, 0.06, "sine", { send: 0.6 });
        m.hiss(t, 0.09, 0.2, "highpass", 3500, 2500, 1);
        break;
      }
      case "dash": {
        const t = this.gate("dash", 0.1);
        if (t !== null) m.hiss(t, 0.24, 0.24, "bandpass", 600, 3600, 1.2, { send: 0.2 });
        break;
      }
      case "seal": {
        const t = this.gate("seal", 0.03);
        if (t === null) break;
        m.hiss(t, 0.3, 0.26, "highpass", 2200, 5200, 1, { send: 0.5 });
        [0, 6, 12, 18].forEach((n, i) => m.tone(t + i * 0.02, midi(84 + n - i), midi(82 + n - i), 0.55, 0.08, "triangle", { send: 0.8 }));
        if (e.left === 0) m.tone(t, 170, 34, 0.7, 0.5, "sine");
        break;
      }
      case "elite": {
        const t = this.gate("elite", 0.5);
        if (t !== null) [0, 1, 0].forEach((n, i) => m.tone(t + i * 0.16, midi(50 + n), midi(50 + n), 0.26, 0.17, "sawtooth", { cut: 900, send: 0.5 }));
        break;
      }
      case "swarm": {
        const t = this.gate("swarm", 0.5);
        if (t !== null) m.tone(t, 70, 190, 0.9, 0.2, "sawtooth", { cut: 320, cutTo: 1200, attack: 0.5, send: 0.4 });
        break;
      }
      case "bossIn":
      case "bossPhase": {
        const t = this.gate("roar", 0.5);
        if (t === null) break;
        m.tone(t, 110, 42, 1.5, 0.42, "sawtooth", { cut: 900, cutTo: 120, attack: 0.08, send: 0.5 });
        m.tone(t, 116, 45, 1.5, 0.32, "square", { cut: 600, cutTo: 100, attack: 0.08 });
        m.hiss(t, 1.3, 0.3, "lowpass", 1500, 130, 2, { attack: 0.06, send: 0.5 });
        break;
      }
      case "bossDown": {
        const t = this.gate("bossdown", 0.5);
        if (t === null) break;
        m.tone(t, 190, 24, 2.2, 0.6, "sine");
        m.hiss(t, 2.2, 0.5, "lowpass", 4200, 90, 1, { send: 0.8 });
        for (let i = 0; i < 6; i++) m.hiss(t + 0.15 + i * 0.13, 0.3, 0.24, "lowpass", 2400, 200, 1, { pan: Math.random() * 1.4 - 0.7 });
        break;
      }
      case "shoot": {
        const t = this.gate("shoot", 0.09);
        if (t !== null) m.tone(t, 520, 230, 0.13, 0.07, "square", { cut: 1500, pan });
        break;
      }
      case "slam": {
        const t = this.gate("slam", 0.07);
        if (t !== null) m.tone(t, 130, 34, 0.32, 0.36, "sine", { pan });
        break;
      }
      case "revive": {
        const t = this.gate("revive", 0.5);
        if (t !== null) [0, 4, 7, 11, 14, 19].forEach((n, i) => m.tone(t + i * 0.08, midi(62 + n), midi(62 + n), 1.2, 0.12, "sine", { send: 0.9 }));
        break;
      }
      default:
        break;
    }
  }

  dispose(): void {
    window.clearInterval(this.timer);
    void this.ctx?.close();
  }
}
