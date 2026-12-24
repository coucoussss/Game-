"""Fabrique la planche sonore : vrais tirs (bibliothèque CC0 « Prepared SFX »), bruitages et musique synthétisés.
Usage : python audio.py <bibliothèque> <dossier de sortie>"""
import json, subprocess, sys, math
import numpy as np
LIB, OUT = sys.argv[1:3]; SR = 44100; R = np.random.default_rng(7)
def load(p): return np.frombuffer(subprocess.run(["ffmpeg", "-v", "error", "-i", f"{LIB}/{p}", "-ac", "1", "-ar", str(SR), "-f", "f32le", "-"], capture_output=True, check=True).stdout, "f4").astype(float)
def fft_filter(x, lo=None, hi=None, w=.3):
    n = len(x); X = np.fft.rfft(x, n * 2); f = np.fft.rfftfreq(n * 2, 1 / SR) + 1e-6; g = np.ones_like(f)
    if lo: g *= 1 / (1 + (lo / f) ** (2 / w))
    if hi: g *= 1 / (1 + (f / hi) ** (2 / w))
    return np.fft.irfft(X * g)[:n]
def onsets(x):
    e = np.convolve(np.abs(x), np.ones(64) / 64, "same"); th = e.max() * .35; out = []; i = 0
    while i < len(x):
        if e[i] > th: out.append(max(0, i - 220)); i += int(SR * .5)
        else: i += 1
    return out
def norm(x, p=.95): return x / (np.abs(x).max() + 1e-9) * p
def fade(x, a=.002, b=.12):
    x = x.copy(); n = int(a * SR); m = min(len(x), int(b * SR)); x[:n] *= np.linspace(0, 1, n); x[-m:] *= np.linspace(1, 0, m) ** 1.6; return x
def pitch(x, k): return np.interp(np.arange(0, len(x) - 1, k), np.arange(len(x)), x)
def T(d): return np.arange(int(d * SR)) / SR
def noise(d): return R.standard_normal(int(d * SR))
def drive(x, k): return np.tanh(x * k) / np.tanh(k)
def shot(p, d, i=0, k=1.0, low=0.0, dr=2.0, at=None):
    x = load(p); o = onsets(x) if at is None else [int(a * SR) for a in at]; s = x[o[i % len(o)]:][:int(d * k * SR)]
    s = pitch(s, k) if k != 1 else s; s = drive(norm(s), dr); t = np.arange(len(s)) / SR
    if low: s = s + low * np.sin(2 * math.pi * (95 * t - 60 * t * t * (t < .5))) * np.exp(-t * 17)
    return fade(norm(s * np.exp(-t * 1.6)), .0005, .3)
def click(f, d=.05, q=.35): t = T(d); return (fft_filter(noise(d), f * .6, f * 1.6) * 1.2 + .6 * np.sin(2 * math.pi * f * t) + .4 * np.sin(2 * math.pi * f * 2.41 * t)) * np.exp(-t / d * 7) * q
def at(L, *ev):
    x = np.zeros(int(L * SR))
    for t, s in ev: i = int(t * SR); n = min(len(s), len(x) - i); x[i:i + n] += s[:n]
    return x
def metal(fs, d, dec): t = T(d); return sum(a * np.sin(2 * math.pi * f * t + p) * np.exp(-t * dc) for f, a, dc, p in ((f, 1 / (i + 1) ** .5, dec * (1 + i * .35), i) for i, f in enumerate(fs)))
def slide_(d, lo, hi): t = T(d); return fft_filter(noise(d), lo, hi) * np.sin(math.pi * t / d) ** 1.5
S = {}
S["ak1"] = shot("AK-47/C_28P.wav", .95, 0, low=.35); S["ak2"] = shot("AK-47/C_28P.wav", .95, 1, k=1.02, low=.35); S["ak3"] = shot("AK-47/C_27P.wav", .95, 0, k=.98, low=.35)
S["pistol"] = shot("Walther PPQ/X_39P.wav", .8, 0, low=.25); S["deagle"] = shot("1911/A_42P.wav", 1.2, 0, k=.82, low=.6, dr=3)
S["shotgun"] = shot("Nova/O_21P.wav", 1.3, 0, k=.94, low=.7, dr=3); S["sniper"] = shot("Mosin Nagant/M_21P.wav", 2.0, 0, k=.92, low=.7, dr=3)
S["m41"] = shot("AR-15/D_24P.wav", .9, 0, low=.3); S["m42"] = shot("AR-15/D_32P.wav", .9, 0, k=1.03, low=.3)
S["pdw"] = shot("PPSh/P_16P.wav", .6, 0, k=1.12, low=.15); S["usp"] = shot("1911/A_34P.wav", .9, 0, k=.95, low=.35); S["revolver"] = shot("Smith & Wesson 642/" + sorted(x for x in __import__("os").listdir(f"{LIB}/Smith & Wesson 642") if x.endswith(".wav"))[0], 1.1, 0, k=.88, low=.55, dr=3)
def hush(p, d, k, hi):  # Arme à silencieux : le corps du tir étouffé, la mécanique bien audible.
    x = shot(p, d, 0, k=k); x = fft_filter(x, 180, hi) * np.exp(-np.arange(len(x)) / SR * 16); m = at(d, (.012, click(1450, .05, .5)), (.045, click(2300, .05, .45))); n = min(len(x), len(m)); return fade(norm(norm(x[:n]) * .8 + m[:n] * .7), .0005, .12)
S["uzi"] = hush("PPSh/P_18P.wav", .3, 1.15, 2300); S["vss"] = hush("SKS/U_14P.wav", .4, .95, 1700)
t = T(.32); S["robot"] = fade(norm(drive(fft_filter(shot("PPSh/P_30P.wav", .32, 0, k=1.25), 250, 6000)[:len(t)] * .7 + .5 * np.sin(2 * math.pi * (900 * t - 1500 * t * t)) * np.exp(-t * 26), 1.6)), .001, .1) if False else None
x = shot("PPSh/P_30P.wav", .4, 0, k=1.18); t = np.arange(len(x)) / SR
S["robot"] = fade(norm(fft_filter(x, 220, 7000) * .8 + .45 * np.sin(2 * math.pi * (760 * t - 900 * t * t)) * np.exp(-t * 24)), .001, .1)
S["dry"] = at(.12, (0, click(2600, .05, .8)))
S["magout"] = at(.4, (0, click(1700, .06, .7)), (.03, slide_(.16, 1200, 5200) * .5), (.17, click(900, .08, .5)))
S["magin"] = at(.35, (0, slide_(.09, 1500, 6000) * .4), (.09, click(760, .11, 1.0)), (.10, click(2300, .05, .8)))
S["bolt"] = at(.4, (0, slide_(.09, 1800, 7000) * .7), (.07, click(1500, .06, .9)), (.17, slide_(.07, 1800, 7000) * .7), (.23, click(1100, .1, 1.1)), (.235, click(3100, .05, .8)))
S["shellin"] = at(.26, (0, slide_(.08, 900, 4200) * .5), (.07, click(980, .08, .9)), (.085, click(2500, .04, .5)))
S["shells"] = norm(at(.6, *((.03 * i * (1 + .4 * (i % 3)), metal((3100 + 410 * i, 5200 + 300 * i), .22, 22) * .5) for i in range(6)))) * .7
S["whoosh"] = fade(norm(slide_(.3, 260, 2400)), .01, .1) * .8
S["cut"] = norm(at(.4, (0, slide_(.12, 1800, 7000) * .7), (.13, click(1700, .06, .9)), (.2, slide_(.14, 500, 2400) * .5)))
S["crate"] = norm(at(.6, (0, click(540, .12, 1.0)), (.03, click(1300, .06, .6)), (.16, slide_(.25, 300, 1800) * .5), (.4, click(700, .1, .6))))
S["swap"] = at(.3, (0, slide_(.16, 400, 2600) * .5), (.13, click(1300, .07, .5)))
for i, k in enumerate((1.0, 1.13, .91)): S[f"clang{i+1}"] = fade(norm(at(.35, (0, metal([k * f for f in (1240, 1893, 2710, 3904, 5230)], .35, 17) * .35), (0, fft_filter(noise(.05), 1800, 9000) * np.exp(-T(.05) * 90)))), .0005, .1)
S["ding"] = fade(norm(metal((2350, 3530, 4710, 7060), .42, 11)), .0005, .15)
S["kill"] = fade(norm(at(.5, (0, metal((620, 931, 1475, 2210), .5, 9) * .5), (0, np.sin(2 * math.pi * 74 * T(.3)) * np.exp(-T(.3) * 15)), (0, fft_filter(noise(.3), 300, 4200) * np.exp(-T(.3) * 16) * .5))), .0005, .2)
def boom(d, f, dec):
    t = T(d); n = noise(d); a = fft_filter(n, None, 900) * np.exp(-t * dec) * 2.4 + fft_filter(noise(d), 500, 7000) * np.exp(-t * dec * 4) * 1.1 + 2.2 * np.sin(2 * math.pi * (f * t - f * .32 * t * t)) * np.exp(-t * dec * 1.1)
    return fade(norm(drive(a, 1.6)), .001, .6)
S["boom"] = boom(2.2, 58, 2.6); S["boomsmall"] = boom(1.1, 84, 5)
S["thud"] = fade(norm(at(.45, (0, fft_filter(noise(.25), 60, 800) * np.exp(-T(.25) * 24) * 2), (0, metal((310, 527, 893, 1410), .4, 14) * .45), (.0, .9 * np.sin(2 * math.pi * 70 * T(.25)) * np.exp(-T(.25) * 18)))), .0005, .12)
t = T(.8); S["door"] = fade(norm(at(.95, (0, fft_filter(np.sign(np.sin(2 * math.pi * (70 * t + 30 * t * t))) * .4 + noise(.8) * .5, 120, 1500) * np.sin(math.pi * t / .8) ** .6), (.74, click(330, .16, 1.4)), (.0, click(700, .08, .7)))), .004, .15) * .8
t = T(1.5); S["powerup"] = fade(norm(fft_filter(np.sign(np.sin(2 * math.pi * (45 * t + 32 * t * t))) , 60, 900) * np.minimum(1, t * 2) * np.exp(-np.maximum(0, t - .9) * 4) + at(1.5, (0, click(260, .2, 2.5)), (.12, click(480, .12, 1.4)))), .002, .4) * .8
S["beep"] = norm(at(.5, *((.13 * i, np.sin(2 * math.pi * (1480 if i < 2 else 1980) * T(.09)) * np.sin(math.pi * T(.09) / .09) ** .4) for i in range(3)))) * .45
def voice(fs, d): t = T(d); f = np.interp(t, np.linspace(0, d, len(fs)), fs); ph = 2 * math.pi * np.cumsum(f) / SR; return fade(norm(fft_filter(np.sign(np.sin(ph)) * (.6 + .4 * np.sin(2 * math.pi * 31 * t)), 300, 2600)), .01, .08) * .5
S["query"] = norm(at(.55, (0, voice((310, 300, 420), .18)), (.23, voice((390, 520, 610), .26)))) * .5; S["alert"] = norm(at(.5, (0, voice((900, 640), .11)), (.13, voice((900, 640), .11)), (.26, voice((1050, 560), .2)))) * .65
for i in range(4): t = T(.2); S[f"step{i+1}"] = fade(norm(fft_filter(noise(.2), 90, 700 + 200 * i) * np.exp(-t * 32) + .35 * fft_filter(noise(.2), 1800, 6500) * np.exp(-((t - .045) / .03) ** 2)), .002, .06) * .7
S["land"] = fade(norm(fft_filter(noise(.3), 50, 600) * np.exp(-T(.3) * 20)), .002, .1); S["slide"] = fade(norm(slide_(.6, 300, 3600)), .02, .25) * .7
S["hurt"] = fade(norm(fft_filter(noise(.3), 60, 1100) * np.exp(-T(.3) * 17) + .8 * np.sin(2 * math.pi * 92 * T(.3)) * np.exp(-T(.3) * 14)), .001, .1)
S["whiz"] = fade(norm(fft_filter(noise(.28), 1500, 5200) * np.exp(-((T(.28) - .1) / .045) ** 2)), .01, .1) * .6
t = T(.5); S["warn"] = fade(norm(sum(np.sin(2 * math.pi * f * t) for f in (880, 1320)) * (np.sin(2 * math.pi * 16 * t) > 0) * np.exp(-t * 6)), .003, .2) * .6
t = T(.35); S["servo"] = fade(norm(fft_filter(np.sign(np.sin(2 * math.pi * (120 * t + 260 * t * t))) , 300, 2400) * np.sin(math.pi * t / .35)), .01, .1) * .5
S["mech"] = fade(norm(at(.3, (0, np.sin(2 * math.pi * 66 * T(.2)) * np.exp(-T(.2) * 26)), (.0, click(420, .1, .5)), (.05, click(1250, .06, .3)))), .001, .1)
S["pickup"] = fade(norm(at(.4, (0, metal((880, 1760), .2, 16)), (.07, metal((1320, 2640), .32, 11)))), .001, .1) * .7
S["ui"] = at(.09, (0, click(1900, .05, .6))); S["uihover"] = at(.05, (0, click(3400, .03, .25)))
S["buy"] = fade(norm(at(.6, (0, click(900, .09, 1)), (.09, click(1500, .08, 1)), (.18, metal((1175, 1760, 2350), .4, 8)))), .001, .2)
S["bounce"] = fade(norm(metal((2100, 3350, 4900), .16, 32)), .0005, .06) * .6; S["shell"] = fade(norm(metal((4300, 6100, 7900), .22, 26)), .0005, .1) * .5
t = T(1.0); S["zap"] = fade(norm(fft_filter(noise(1.0)[:len(t)], 900, 9000) * (R.random(len(t) // 400 + 1).repeat(400)[:len(t)] > .5) * np.exp(-t * 9)), .001, .3) * .8
def horn(fs, d):
    t = T(d); x = sum(np.sign(np.sin(2 * math.pi * f * t * (1 + .002 * np.sin(5 * t)))) for f in fs); return fade(norm(fft_filter(drive(x * .4, 2), 60, 1300) * np.minimum(1, t * 9)), .02, .5)
S["wave"] = norm(at(2.2, (0, horn((73.4, 110, 146.8), 1.5)), (0, boom(2.0, 44, 2.4) * .8)))
S["boss"] = norm(at(3.0, (0, horn((55, 58.3, 82.4), 1.1)), (1.25, horn((55, 58.3, 87.3), 1.6)), (0, boom(2.2, 38, 2) * .8)))
t = T(1.7); S["clear"] = fade(norm(sum(np.sin(2 * math.pi * f * t) * np.exp(-np.maximum(0, t - i * .09) * 3) * (t > i * .09) for i, f in enumerate((293.7, 440, 587.3, 880)))), .003, .5) * .7
t = T(2.4); S["lose"] = fade(norm(fft_filter(sum(np.sign(np.sin(2 * math.pi * f * (t - .05 * t * t))) for f in (110, 130.8, 164.8)), 60, 900) * np.exp(-t * 1.1)), .01, .8) * .8
S["heart"] = fade(norm(at(.6, (0, np.sin(2 * math.pi * 52 * T(.18)) * np.exp(-T(.18) * 22)), (.2, .7 * np.sin(2 * math.pi * 46 * T(.2)) * np.exp(-T(.2) * 20)))), .002, .1)

# ── Musique : boucle industrielle de 16 mesures à 112 BPM, en deux pistes (tension, combat). ──
BPM = 112; B = 60 / BPM; BARS = 12; L = BARS * 4 * B; NL = int(L * SR)
def put(buf, t0, s, g=1.0):
    i = int(t0 * SR) % NL; idx = (np.arange(len(s)) + i) % NL; np.add.at(buf, idx, s * g)
def saw(f, d, cut, det=.006):
    t = T(d); x = sum(2 * ((f * k * t + p) % 1) - 1 for k, p in ((1, 0), (1 + det, .3), (1 - det, .7))); return fft_filter(x, 30, cut)
low = np.zeros(NL); hi = np.zeros(NL); roots = [36.71, 36.71, 43.65, 32.70]
for b in range(BARS):
    f = roots[(b // 1) % 4] if b >= 4 else roots[(b // 2) % 2 * 2]; t0 = b * 4 * B; d = 4 * B + 1.2; t = T(d); env = np.minimum(1, t / .9) * np.minimum(1, (d - t) / 1.2)
    for m, g in ((2, .5), (3, .28), (4, .22), (4.757, .12)): put(low, t0, saw(f * m, d, 420 + 130 * (b % 4)) * env, g * .22)
    put(low, t0, np.sin(2 * math.pi * f * 1 * t) * env, .5)
    for s in range(16):
        st = t0 + s * B / 4; acc = (1, .5, .7, .45)[s % 4]; q = T(.17)
        note = f * (2, 2, 4, 2, 2, 3, 2, 4, 2, 2, 4, 2, 2.378, 2, 3, 2)[s]
        put(hi, st, drive(saw(note, .17, 700 + 900 * acc) * np.exp(-q * 13) * 1.6, 2), .34 * acc)
        put(hi, st, fft_filter(noise(.05), 7000, None) * np.exp(-T(.05) * 90), .10 * acc)
        if s % 2 == 0: put(low, st, fft_filter(noise(.05), 5000, None) * np.exp(-T(.05) * 110), .035)
    kick = lambda: drive(np.sin(2 * math.pi * (48 * T(.35) + 9 * (1 - np.exp(-T(.35) * 38)))) * np.exp(-T(.35) * 9), 2.5)
    for s in ((0, 6, 10) if b % 2 == 0 else (0, 3, 8, 10)): put(hi, t0 + s * B / 4, kick(), .85)
    for s in (4, 12): u = T(.28); put(hi, t0 + s * B / 4, drive((fft_filter(noise(.28), 900, 7500) * np.exp(-u * 18) + .6 * np.sin(2 * math.pi * 185 * u) * np.exp(-u * 24)), 1.6), .55)
    if b % 4 == 3:
        for s in (13, 14, 15): put(hi, t0 + s * B / 4, metal((410, 622, 1310), .4, 12) * .4, .5)
    if b % 4 == 0: put(low, t0, metal((146.8, 220, 349), 3, 1.6), .12); put(low, t0, boom(2.0, 41, 2.2), .3)
S["musicLow"] = np.concatenate([low[-SR // 4:], low, low[:SR // 4]]) / np.abs(low).max() * .8; S["musicHigh"] = np.concatenate([hi[-SR // 4:], hi, hi[:SR // 4]]) / np.abs(hi).max() * .8
# Ambiance de friche : vent et grondement lointain.
n = 12 * SR; X = np.fft.rfft(R.standard_normal(n)); f = np.fft.rfftfreq(n, 1 / SR); w = np.fft.irfft(X * (1 / (1 + (f / 260) ** 2)) * (f > 40)); w = w / np.abs(w).max() * (.65 + .35 * np.sin(2 * math.pi * np.arange(n) / n * 2)); w += .1 * np.roll(w, 999); S["wind"] = np.concatenate([w[-SR // 4:], w, w[:SR // 4]]) * .8

def write(name, keys, br):
    pos = 0; parts = []; m = {}
    for k in keys: x = S[k].astype("f4"); parts += [x, np.zeros(int(.06 * SR), "f4")]; m[k] = [round(pos / SR, 5), round(len(x) / SR, 5)]; pos += len(x) + int(.06 * SR)
    a = np.concatenate(parts); subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "f32le", "-ar", str(SR), "-ac", "1", "-i", "-", "-b:a", br, f"{OUT}/{name}.mp3"], input=a.tobytes(), check=True); return m
MUS = ["musicLow", "musicHigh", "wind"]; S = {k: v for k, v in S.items() if v is not None}
json.dump({"sfx": write("sfx", [k for k in S if k not in MUS], "112k"), "music": write("music", MUS, "96k")}, open(f"{OUT}/audio.json", "w"))
for k, v in S.items(): print(k, round(len(v) / SR, 2), "rms %.3f" % np.sqrt((v ** 2).mean()), end=" | ")
