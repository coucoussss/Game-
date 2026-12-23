// Rend la musique et les sorts hors ligne, mesure le niveau et écrit des WAV : node tools/audio.mjs <dossier>
import { createRequire } from "node:module";
import { writeFileSync } from "node:fs";
const { chromium } = createRequire(import.meta.url)("playwright");
const dir = process.argv[2];
const b = await chromium.launch();
const p = await b.newPage();
await p.goto("http://127.0.0.1:5199/viewer.html?set=none");
const jobs = [["menu", 0.3, false], ["meadow", 0.35, false], ["meadow", 0.7, false], ["ember", 0.8, false], ["library", 0.8, false], ["library", 1, true], ["casts", 0, false]];
await Promise.all(jobs.map(async ([id, level, boss]) => {
  const r = await p.evaluate(async ({ id, level, boss }) => {
    const A = await import("/src/audio/audio.ts");
    const sec = 14;
    const ctx = new OfflineAudioContext(2, 32000 * sec, 32000);
    const m = new A.Mixer(ctx);
    m.master.gain.value = 0.9;
    m.music.gain.value = 0.7 ** 1.5 * 0.85; m.sfx.gain.value = 0.8 ** 1.5;
    if (id === "casts") ["line", "circle", "zigzag", "triangle", "vee", "spiral", "heart", "star"].forEach((g, i) => A.playCast(m, g, 0.1 + i * 1.7, 0.95));
    else { const s = A.SONGS[id]; const d = 60 / (s.bpm * (boss ? 1.12 : 1)) / 4; for (let i = 0; i * d < sec - 0.5; i++) A.playStep(m, s, i + 32 * 0, 0.05 + i * d, level, boss); }
    const buf = await ctx.startRendering();
    const L = buf.getChannelData(0), R = buf.getChannelData(1);
    let peak = 0, sum = 0, bad = 0;
    for (let i = 0; i < L.length; i++) { const v = Math.abs(L[i]); if (!Number.isFinite(v)) bad++; peak = Math.max(peak, v, Math.abs(R[i])); sum += L[i] * L[i]; }
    const pcm = new Int16Array(L.length * 2);
    for (let i = 0; i < L.length; i++) { pcm[2 * i] = Math.max(-1, Math.min(1, L[i])) * 32767; pcm[2 * i + 1] = Math.max(-1, Math.min(1, R[i])) * 32767; }
    let s = ""; const u = new Uint8Array(pcm.buffer); for (let i = 0; i < u.length; i += 8192) s += String.fromCharCode(...u.subarray(i, i + 8192));
    return { peak: +peak.toFixed(2), rms: +(20 * Math.log10(Math.sqrt(sum / L.length))).toFixed(1), bad, b64: btoa(s) };
  }, { id, level, boss });
  writeFileSync(`${dir}/audio-${id}-${level}.pcm`, Buffer.from(r.b64, "base64"));
  console.log(id, level, "crête", r.peak, "RMS dB", r.rms, "NaN", r.bad);
}));
await b.close();
