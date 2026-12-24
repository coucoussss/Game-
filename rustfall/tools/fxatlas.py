"""Planche des effets : fumées, flammes de bouche, impacts, feu, tous dessinés par du bruit fractal déformé.
python3 tools/fxatlas.py sortie.webp"""
import sys, numpy as np
from PIL import Image
N = 512; R = np.random.default_rng(11); Y, X = np.mgrid[0:N, 0:N] / (N - 1) * 2 - 1
def noise(f, s):
    g = np.random.default_rng(s).random((f + 3, f + 3)); x = (X + 1) / 2 * f; y = (Y + 1) / 2 * f; i = x.astype(int); j = y.astype(int); u = x - i; v = y - j; u = u * u * (3 - 2 * u); v = v * v * (3 - 2 * v)
    return (g[j, i] * (1 - u) + g[j, i + 1] * u) * (1 - v) + (g[j + 1, i] * (1 - u) + g[j + 1, i + 1] * u) * v
def fbm(f, s, o=6): return sum(noise(f * 2 ** k, s + k) * .5 ** (k + 1) for k in range(o)) / (1 - .5 ** o)
def samp(a, dx, dy): i = np.clip(((X + dx + 1) / 2 * (N - 1)), 0, N - 1).astype(int); j = np.clip(((Y + dy + 1) / 2 * (N - 1)), 0, N - 1).astype(int); return a[j, i]
def smooth(a, b, x): t = np.clip((x - a) / (b - a), 0, 1); return t * t * (3 - 2 * t)
def cell(rgb, a): return np.dstack([np.broadcast_to(np.asarray(rgb[k], float), (N, N)) for k in range(3)] + [a])
rad = np.hypot(X, Y); ang = np.arctan2(Y, X); edge = 1 - smooth(.8, .97, np.maximum(abs(X), abs(Y))); out = []
for s in range(4):  # Fumées : volutes, éclairées par le dessus.
    a = fbm(3, 100 * s + 1, 4); b = fbm(3, 100 * s + 31, 4); h = samp(fbm(4, 100 * s + 61), (a - .5) * .5, (b - .5) * .5); low = samp(fbm(4, 100 * s + 61, 3), (a - .5) * .5, (b - .5) * .5)
    d = smooth(.0, .55, .98 - rad * 1.12 + (h - .5) * 1.5) * edge * (1 - smooth(.6, .95, rad))
    gy, gx = np.gradient(low * 60 + np.sqrt(np.clip(1 - rad ** 2, 0, 1)) * 22); lit = np.clip(.62 - gy * .5 - gx * .16 + (h - .5) * .35, .25, 1.05); out.append(cell([lit] * 3, d * (.6 + .4 * h)))
def heat(t): return [np.clip(t * 2.6, 0, 1), np.clip(t * 1.75 - .16, 0, 1) ** 1.25, np.clip(t * 1.5 - .5, 0, 1) ** 1.4]
for s in range(3):  # Flammes de bouche : bouffée de gaz déchirée, quelques langues courtes et inégales.
    n = fbm(5, 700 + s * 40); m = fbm(9, 900 + s * 40); lobes = sum(w * np.exp(-((np.angle(np.exp(1j * (ang - c)))) / d) ** 2) for c, w, d in zip(R.uniform(-np.pi, np.pi, 6), R.uniform(.12, .5, 6), R.uniform(.12, .4, 6)))
    r = rad / (.34 + .46 * lobes + (n - .5) * .5); t = np.clip(1.25 - r, 0, 1.2) * (.62 + .75 * m); t = np.clip(t, 0, 1.1) * edge
    out.append(cell(heat(t), smooth(.02, .5, t)))
out.append(cell([1, 1, 1], np.exp(-(rad * 2.7) ** 2) * edge + .10 * np.clip(1 - rad, 0, 1) ** 2))
out.append(cell([1, 1, 1], np.exp(-(Y * 9) ** 2) * np.clip(1 - abs(X) * 1.05, 0, 1) ** 1.3))
for s in range(2):  # Impacts : trou net, métal ou béton éclaté, fissures fines.
    n = fbm(6, 1300 + s * 50); q = rad + (n - .5) * .16; hole = 1 - smooth(.15, .2, q); chip = (1 - smooth(.26, .46, q + (fbm(12, 1400 + s) - .5) * .3)); crack = sum(np.exp(-(np.angle(np.exp(1j * (ang - c - (n - .5) * .9))) * rad * 42) ** 2) for c in R.uniform(-3, 3, 6)) * (1 - smooth(.35, .85, rad)) * smooth(.2, .3, rad)
    gy, gx = np.gradient(n * 40); c = np.clip(.95 - gy * .8 - gx * .4, .3, 1.5) * (1 - hole); dirt = np.clip(1 - rad * 1.15, 0, 1) ** 2 * .35
    a = np.clip(hole + chip * .85 + crack * .55 + dirt, 0, 1); out.append(cell([np.clip(c * np.where(chip > .15, .85, .12), 0, 1)] * 3, a))
n = fbm(5, 1700); streak = fbm(14, 1720); a = np.clip(1.05 - rad * 1.25 + (n - .5) * .7 + (np.sin(ang * 23 + n * 9) * .06 + (streak - .5) * .3) * rad, 0, 1); out.append(cell([.05 + .05 * streak, .046 + .045 * streak, .043 + .04 * streak], smooth(0, .8, a) * .92 * (1 - smooth(.7, .97, rad))))
for s in range(2):  # Boules de feu : cœur blanc, plis sombres, bords déchiquetés.
    a = fbm(3, 2000 + s * 90); b = fbm(3, 2030 + s * 90); h = samp(fbm(5, 2060 + s * 90), (a - .5) * 1.1, (b - .5) * 1.1); t = np.clip(h * 1.75 - rad * .95 + .02, 0, 1.15) * (1 - smooth(.66, .96, rad)); out.append(cell(heat(t * 1.02), smooth(.05, .42, t) * edge))
out.append(cell([1, 1, 1], (np.exp(-((rad - .8) / .09) ** 2) * .5 + np.exp(-((rad - .83) / .025) ** 2) * .5) * edge))
n = fbm(4, 2500, 4); ch = (np.abs(X * .9 + Y * .35) + np.abs(Y * 1.3 - X * .2) + (n - .5) * .5) < .62; gy, gx = np.gradient(n * 60); out.append(cell([np.clip(.7 - gy * .5 - Y * .3, .2, 1)] * 3, ch.astype(float)))
img = np.vstack([np.hstack(out[k:k + 4]) for k in range(0, 16, 4)]); Image.fromarray((np.clip(img, 0, 1) * 255).astype("u1"), "RGBA").save(sys.argv[1], quality=82, method=5)
b = np.full(img.shape[:2] + (3,), .25); al = img[..., 3:]; Image.fromarray(((b * (1 - al) + img[..., :3] * al).clip(0, 1) * 255).astype("u1")).resize((1024, 1024)).save(sys.argv[2]) if len(sys.argv) > 2 else None
