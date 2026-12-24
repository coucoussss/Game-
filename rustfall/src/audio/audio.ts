import { url } from "../render/assets";

type Map2 = Record<string, [number, number]>;
/** Sons et musique : deux planches MP3, spatialisation simple, réverbération de cour et musique à deux couches. */
export class AudioBox {
  private ctx: AudioContext | null = null;
  private sfx: AudioBuffer | null = null;
  private music: AudioBuffer | null = null;
  private map: { sfx: Map2; music: Map2 } | null = null;
  private raw: Promise<[ArrayBuffer, ArrayBuffer, { sfx: Map2; music: Map2 }]> | null = null;
  private master!: GainNode; private bus!: GainNode; private mus!: GainNode; private lowG!: GainNode; private highG!: GainNode; private windG!: GainNode; private wet!: GainNode; private lp!: BiquadFilterNode;
  private started = false;
  private vol = { sfx: 0.9, music: 0.6 };
  private muted = false;
  private readonly last = new Map<string, number>();
  readonly ear = { x: 0, y: 1.6, z: 0, yaw: 0 };

  preload(): void {
    this.raw = Promise.all([fetch(url("sfx.mp3")).then((r) => r.arrayBuffer()), fetch(url("music.mp3")).then((r) => r.arrayBuffer()), fetch(url("audio.json")).then((r) => r.json() as Promise<{ sfx: Map2; music: Map2 }>)]);
    this.raw.catch(() => undefined);
  }
  /** À appeler dans un geste du joueur : les navigateurs bloquent le son avant. */
  async unlock(): Promise<void> {
    if (this.ctx) { if (this.ctx.state !== "running") await this.ctx.resume().catch(() => undefined); return; }
    const C = window.AudioContext ?? (window as unknown as { webkitAudioContext: typeof AudioContext }).webkitAudioContext;
    if (!C || !this.raw) return;
    const c = (this.ctx = new C());
    this.master = c.createGain(); this.lp = c.createBiquadFilter(); this.lp.type = "lowpass"; this.lp.frequency.value = 20000;
    const comp = c.createDynamicsCompressor(); comp.threshold.value = -16; comp.ratio.value = 5; comp.attack.value = 0.002; comp.release.value = 0.16;
    this.bus = c.createGain(); this.mus = c.createGain(); this.lowG = c.createGain(); this.highG = c.createGain(); this.windG = c.createGain(); this.wet = c.createGain();
    this.bus.connect(this.lp).connect(comp).connect(this.master).connect(c.destination);
    this.mus.connect(this.master); this.lowG.connect(this.mus); this.highG.connect(this.mus); this.windG.connect(this.bus);
    this.lowG.gain.value = 0; this.highG.gain.value = 0; this.windG.gain.value = 0.35;
    const n = Math.floor(c.sampleRate * 1.5); const ir = c.createBuffer(2, n, c.sampleRate);
    for (let ch = 0; ch < 2; ch++) { const d = ir.getChannelData(ch); for (let i = 0; i < n; i++) { const t = i / c.sampleRate; d[i] = (Math.random() * 2 - 1) * Math.exp(-t * 4.2) * (t < 0.03 ? 0.2 : 1); } }
    const cv = c.createConvolver(); cv.buffer = ir; this.wet.gain.value = 0.16; this.wet.connect(cv).connect(comp);
    this.apply();
    try {
      const [s, m, j] = await this.raw;
      [this.sfx, this.music] = await Promise.all([c.decodeAudioData(s.slice(0)), c.decodeAudioData(m.slice(0))]);
      this.map = j; this.loops();
    } catch { /* sans son, le jeu reste jouable */ }
  }
  private loops(): void {
    if (this.started || !this.ctx || !this.music || !this.map) return;
    this.started = true;
    const t = this.ctx.currentTime + 0.05;
    for (const [k, g] of [["musicLow", this.lowG], ["musicHigh", this.highG], ["wind", this.windG]] as const) {
      const [o, d] = this.map.music[k]!; const s = this.ctx.createBufferSource();
      s.buffer = this.music; s.loop = true; s.loopStart = o + 0.125; s.loopEnd = o + d - 0.375; s.connect(g); s.start(t, s.loopStart);
    }
  }
  volumes(sfx: number, music: number): void { this.vol = { sfx, music }; this.apply(); }
  mute(m: boolean): void { this.muted = m; this.apply(); }
  private apply(): void {
    if (!this.ctx) return;
    const t = this.ctx.currentTime;
    this.master.gain.setTargetAtTime(this.muted ? 0 : 1, t, 0.03); this.bus.gain.setTargetAtTime(this.vol.sfx, t, 0.05); this.mus.gain.setTargetAtTime(this.vol.music * 0.5, t, 0.1);
  }
  /** Tension musicale : 0 = menu, 1 = accalmie, 2 = combat, 3 = boss. */
  mood(k: 0 | 1 | 2 | 3): void {
    if (!this.ctx) return;
    const t = this.ctx.currentTime;
    this.lowG.gain.setTargetAtTime([0.75, 0.6, 0.6, 0.8][k]!, t, 0.8); this.highG.gain.setTargetAtTime([0, 0.12, 0.7, 1][k]!, t, k > 1 ? 0.5 : 1.4);
  }
  /** Assourdit le monde (vie basse, pause). */
  muffle(on: boolean): void { if (this.ctx) this.lp.frequency.setTargetAtTime(on ? 900 : 20000, this.ctx.currentTime, 0.12); }
  play(name: string, o: { v?: number; rate?: number; vary?: number; x?: number; y?: number; z?: number; gap?: number; wet?: number } = {}): void {
    const c = this.ctx; const m = this.map?.sfx[name];
    if (!c || !this.sfx || !m || this.muted || c.state !== "running") return;
    const now = c.currentTime;
    if (o.gap && now - (this.last.get(name) ?? -9) < o.gap) return;
    this.last.set(name, now);
    let v = o.v ?? 1; let pan = 0;
    if (o.x !== undefined) {
      const dx = o.x - this.ear.x; const dz = (o.z ?? 0) - this.ear.z; const d = Math.hypot(dx, dz, (o.y ?? 1.6) - this.ear.y);
      v *= 1 / (1 + (d / 7) ** 1.5);
      if (v < 0.012) return;
      pan = Math.max(-0.85, Math.min(0.85, (dx * Math.cos(this.ear.yaw) - dz * Math.sin(this.ear.yaw)) / (d + 1.5)));
    }
    const s = c.createBufferSource(); s.buffer = this.sfx;
    s.playbackRate.value = (o.rate ?? 1) * (1 + (Math.random() - 0.5) * (o.vary ?? 0.06));
    const g = c.createGain(); g.gain.value = v; const p = c.createStereoPanner(); p.pan.value = pan;
    s.connect(g).connect(p).connect(this.bus); if (o.wet !== 0) { const w = c.createGain(); w.gain.value = o.wet ?? 1; p.connect(w).connect(this.wet); }
    s.start(now, m[0], m[1]);
    s.onended = () => { p.disconnect(); g.disconnect(); };
  }
}
