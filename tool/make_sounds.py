"""Genera los sonidos y la música de fondo de los juegos (todo sintetizado, sin derechos de terceros).
Uso: python3 tool/make_sounds.py  → escribe assets/sfx/*.wav
"""
import os
import wave

import numpy as np

SR = 22050
OUT = os.path.join(os.path.dirname(__file__), '..', 'assets', 'sfx')
os.makedirs(OUT, exist_ok=True)
rng = np.random.default_rng(7)


def t(sec):
    return np.arange(int(SR * sec)) / SR


def env(n, a=0.005, r=None, sec=None):
    """Envolvente: ataque lineal y caída exponencial."""
    x = np.arange(n) / SR
    e = np.minimum(1, x / max(a, 1e-4))
    if r:
        e *= np.exp(-x / r)
    return e


def bell(f, sec, decay=0.35, bright=0.4):
    x = t(sec)
    s = np.sin(2 * np.pi * f * x) + bright * np.sin(2 * np.pi * 2 * f * x) * np.exp(-x / (decay / 2)) \
        + 0.15 * np.sin(2 * np.pi * 3.01 * f * x) * np.exp(-x / (decay / 3))
    return s * env(len(x), 0.004, decay)


def pluck(f, sec, decay=0.5):
    x = t(sec)
    s = np.sin(2 * np.pi * f * x) + 0.3 * np.sin(2 * np.pi * 2 * f * x) * np.exp(-x / 0.15)
    return s * env(len(x), 0.01, decay)


def lowpass(x, alpha):
    y = np.empty_like(x)
    acc = 0.0
    for i, v in enumerate(x):
        acc += alpha * (v - acc)
        y[i] = acc
    return y


def noise(sec):
    return rng.uniform(-1, 1, int(SR * sec))


def mix(*parts):
    n = max(len(p) for _, p in parts)
    out = np.zeros(n)
    for start, p in parts:
        s = int(start * SR)
        out[s:s + len(p)] += p[:max(0, n - s)]
    return out


def save(name, x, peak=0.8, fade=True):
    x = x / (np.max(np.abs(x)) + 1e-9) * peak
    # fundido corto al final para que no haga clic
    if fade:
        f = min(len(x), int(0.01 * SR))
        x[-f:] *= np.linspace(1, 0, f)
    data = (x * 32767).astype('<i2').tobytes()
    with wave.open(os.path.join(OUT, name + '.wav'), 'wb') as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(data)


def note(n):  # número MIDI → Hz
    return 440 * 2 ** ((n - 69) / 12)


# ---------- efectos ----------
x = t(0.09)
save('tap', np.sin(2 * np.pi * (900 - 4000 * x) * x) * env(len(x), 0.002, 0.03), 0.55)

x = t(0.16)
tok = np.sin(2 * np.pi * 180 * x) * env(len(x), 0.001, 0.04) + 0.6 * lowpass(noise(0.16), 0.25) * env(len(x), 0.001, 0.012)
save('place', tok, 0.7)

x = t(0.35)
sweep = np.sin(2 * np.pi * np.cumsum(np.linspace(900, 250, len(x))) / SR) * env(len(x), 0.01, 0.12) * 0.4
save('drop', mix((0, sweep), (0.17, tok)), 0.7)

whoosh = lowpass(noise(0.3), 0.08) * np.sin(np.linspace(0, np.pi, int(0.3 * SR))) ** 2
save('capture', mix((0, tok), (0.09, tok * 0.8), (0.05, whoosh * 1.2), (0.12, bell(note(79), 0.4, 0.2) * 0.35)), 0.75)

save('crown', mix(*[(i * 0.08, bell(note(n), 0.7, 0.35) * 0.5) for i, n in enumerate([72, 76, 79, 84, 88])]), 0.7)

sp = noise(0.7)
spl = np.zeros_like(sp)
alphas = np.linspace(0.5, 0.03, len(sp))
acc = 0.0
for i, v in enumerate(sp):
    acc += alphas[i] * (v - acc)
    spl[i] = acc
spl *= env(len(sp), 0.01, 0.18)
drip = mix(*[(0.15 + k * 0.09, bell(note(n), 0.25, 0.06) * 0.25) for k, n in enumerate([91, 86, 93])])
save('splash', mix((0, spl), (0, drip)), 0.6)

x = t(0.9)
boom = lowpass(noise(0.9), 0.06) * env(len(x), 0.002, 0.22) * 2 + np.sin(2 * np.pi * (70 - 30 * x) * x) * env(len(x), 0.002, 0.25)
crack = noise(0.05) * env(int(0.05 * SR), 0.001, 0.01)
save('boom', mix((0, boom), (0, crack * 0.8)), 0.85)

x = t(1.4)
down = np.sin(2 * np.pi * np.cumsum(np.linspace(400, 80, len(x))) / SR) * env(len(x), 0.05, 0.5) * 0.5
bubbles = mix(*[(0.4 + k * 0.12, bell(300 + 90 * k, 0.15, 0.05) * 0.2) for k in range(6)])
save('sunk', mix((0, boom), (0.15, boom * 0.7), (0.3, down), (0, bubbles)), 0.85)

save('good', mix((0, bell(note(88), 0.5, 0.25)), (0.09, bell(note(91), 0.6, 0.3))), 0.6)

x = t(0.4)
tri = lambda f, xx: 2 / np.pi * np.arcsin(np.sin(2 * np.pi * f * xx))
bad = mix((0, tri(220, t(0.18)) * env(int(0.18 * SR), 0.005, 0.08)), (0.15, tri(165, t(0.3)) * env(int(0.3 * SR), 0.005, 0.12)))
save('bad', lowpass(bad, 0.3), 0.55)

fan = [(0, 72), (0.12, 76), (0.24, 79), (0.36, 84)]
chord = sum(bell(note(n), 1.6, 0.8, 0.3) for n in [72, 76, 79, 84, 88]) * 0.35
sparkle = mix(*[(0.5 + k * 0.06, bell(note(96 + (k % 4) * 3), 0.3, 0.1) * 0.12) for k in range(10)])
save('win', mix(*[(s, bell(note(n), 0.5, 0.25) * 0.6) for s, n in fan], (0.5, chord), (0, sparkle)), 0.8)

save('lose', mix((0, pluck(note(67), 0.6, 0.35)), (0.3, pluck(note(63), 0.6, 0.35)), (0.6, pluck(note(60), 1.2, 0.6))), 0.6)
save('draw', mix((0, bell(note(72), 0.6, 0.3)), (0.2, bell(note(72), 0.8, 0.4))), 0.55)

save('start', mix((0, whoosh * 0.7), (0.15, bell(note(79), 0.5, 0.25) * 0.5), (0.25, bell(note(84), 0.8, 0.4) * 0.5)), 0.7)

shake = mix(*[(k * 0.22, tok * 0.8) for k in range(3)], (0.7, bell(note(84), 0.6, 0.3) * 0.6), (0.7, whoosh))
save('shake', shake, 0.7)

# ---------- música de fondo (loop de 25,6 s, 75 bpm) ----------
BAR = 3.2
N = int(SR * BAR * 8)
buf = np.zeros(N)


def add(start, sig):
    s = int(start * SR) % N
    idx = (np.arange(len(sig)) + s) % N
    np.add.at(buf, idx, sig)


prog = [
    [48, 55, 64, 67, 71],  # Cmaj7
    [45, 52, 60, 64, 67],  # Am7
    [41, 48, 57, 60, 64],  # Fmaj7
    [43, 50, 59, 62, 69],  # G6/9
]
for bar in range(8):
    ch = prog[bar % 4]
    st = bar * BAR
    x = t(BAR + 1.6)
    e = np.minimum(1, x / 0.9) * np.where(x > BAR, np.exp(-(x - BAR) / 0.5), 1)
    pad = sum(
        (np.sin(2 * np.pi * note(n) * x) + 0.5 * np.sin(2 * np.pi * note(n) * 1.003 * x)) for n in ch[1:]
    ) * e * 0.10
    add(st, pad)
    bx = t(BAR)
    add(st, np.sin(2 * np.pi * note(ch[0] - 12 if ch[0] > 45 else ch[0]) * bx) * env(len(bx), 0.05, 1.6) * 0.22)
    # arpegio suave en corcheas (pentatónica sobre el acorde)
    pool = ch[2:] + [ch[2] + 12, ch[3] + 12]
    order = [0, 2, 1, 3, 4, 2, 3, 1] if bar < 4 else [4, 3, 2, 0, 1, 3, 5, 2]
    for k in range(8):
        if bar % 2 == 1 and k in (6, 7):
            continue
        n = pool[order[k] % len(pool)]
        add(st + k * BAR / 8, pluck(note(n), 1.2, 0.45) * 0.09)
    # campanita cada dos compases
    if bar % 2 == 0:
        add(st + BAR * 0.75, bell(note(ch[4] + 12), 2.0, 0.9, 0.2) * 0.05)

# eco circular (el final se funde con el principio)
d = int(SR * BAR / 8 * 3)
wet = 0.32 * np.roll(buf, d) + 0.16 * np.roll(buf, 2 * d) + 0.08 * np.roll(buf, 3 * d)
music = lowpass(np.concatenate([buf + wet, buf + wet]), 0.35)[N:]  # filtro circular: sin clic al repetir
save('music', music, 0.7, fade=False)
print('listo:', sorted(os.listdir(OUT)))

# ---------- efectos para los juegos de acción ----------
x = t(0.16)
f = 1400 * np.exp(-x * 18) + 300
save('shoot', np.sin(2 * np.pi * np.cumsum(f) / SR) * env(len(x), 0.001, 0.05) + 0.2 * noise(0.16) * env(len(x), 0.001, 0.01), 0.45)

x = t(0.28)
f = 260 + 900 * x / 0.28
save('jump', np.sin(2 * np.pi * np.cumsum(f) / SR) * env(len(x), 0.005, 0.12), 0.5)

save('coin', mix((0, bell(note(83), 0.12, 0.05) * 0.6), (0.07, bell(note(88), 0.45, 0.18))), 0.55)

save('powerup', mix(*[(k * 0.055, bell(note(n), 0.35, 0.12) * 0.5) for k, n in enumerate([60, 64, 67, 72, 76, 79, 84])]), 0.6)

x = t(0.12)
save('hit', lowpass(noise(0.12), 0.35) * env(len(x), 0.001, 0.03) + np.sin(2 * np.pi * 120 * x) * env(len(x), 0.001, 0.04), 0.6)

x = t(0.5)
eng = sum(np.sign(np.sin(2 * np.pi * (55 + 40 * x / 0.5) * k * x)) / k for k in (1, 2, 3)) * env(len(x), 0.02, 0.3)
save('engine', lowpass(eng, 0.12), 0.45)

# ---------- música de acción (loop, 120 bpm) ----------
BPM = 120
beat = 60 / BPM
bars = 8
N2 = int(SR * beat * 4 * bars)
buf2 = np.zeros(N2)


def add2(start, sig):
    s = int(start * SR) % N2
    idx = (np.arange(len(sig)) + s) % N2
    np.add.at(buf2, idx, sig)


def soft_square(f, sec, decay=0.18):
    x = t(sec)
    s = sum(np.sin(2 * np.pi * f * k * x) / k for k in (1, 3, 5, 7))  # cuadrada suave
    return s * env(len(x), 0.004, decay)


prog2 = [(45, [57, 60, 64]), (41, [53, 57, 60]), (48, [55, 60, 64]), (43, [55, 59, 62])]  # Am F C G
for bar in range(bars):
    root, chord = prog2[bar % 4]
    st = bar * beat * 4
    # bajo saltarín
    for k in range(8):
        n = root if k % 2 == 0 else root + 12
        add2(st + k * beat / 2, soft_square(note(n - 12), beat / 2, 0.09) * 0.16)
    # arpegio
    pat = [0, 1, 2, 1, 0, 2, 1, 2] if bar % 2 == 0 else [2, 1, 0, 1, 2, 0, 1, 0]
    for k in range(8):
        add2(st + k * beat / 2, soft_square(note(chord[pat[k]] + 12), 0.2, 0.07) * 0.07)
    # batería: bombo, tambor y platillo
    for k in range(4):
        x = t(0.18)
        kick = np.sin(2 * np.pi * np.cumsum(120 * np.exp(-x * 25) + 45) / SR) * env(len(x), 0.001, 0.08)
        add2(st + k * beat, kick * 0.5)
        if k % 2 == 1:
            add2(st + k * beat, lowpass(noise(0.15), 0.5) * env(int(0.15 * SR), 0.001, 0.04) * 0.25)
        for h in range(2):
            add2(st + k * beat + h * beat / 2, (noise(0.04) - lowpass(noise(0.04), 0.3)) * env(int(0.04 * SR), 0.001, 0.01) * 0.12)
    # melodía cada dos compases
    if bar % 2 == 1:
        mel = [chord[2] + 12, chord[1] + 12, chord[2] + 12, chord[0] + 24]
        for k, n in enumerate(mel):
            add2(st + k * beat, bell(note(n), 0.5, 0.2, 0.25) * 0.07)
music2 = lowpass(np.concatenate([buf2, buf2]), 0.5)[N2:]
save('music2', music2, 0.7, fade=False)
print('acción listo')
