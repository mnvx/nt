"""Makes the sounds of the cars: game/sounds/*.wav. Nothing is recorded, everything is computed here.

An engine is a row of explosions in four cylinders that go through a pipe with its own resonances.
A loop holds a whole number of turns and every filter is circular, so it has no seam. Usage: sounds.py
"""
import os, wave
import numpy as np

RATE = 32000
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'sounds')
RPM = (850, 1500, 2500, 3800, 5400)               # the same row is in game/scripts/car_sound.gd
db = lambda v: 10 ** (v / 20)

def save(name, x, peak=None, rms=None):
    x = np.asarray(x, float) - np.mean(x)
    if rms: x = x / np.sqrt(np.mean(x ** 2)) * rms; x = np.tanh(x * 1.1) / 1.1
    if peak: x = x / np.abs(x).max() * peak
    with wave.open(f'{OUT}/{name}.wav', 'wb') as f: f.setnchannels(1); f.setsampwidth(2); f.setframerate(RATE); f.writeframes((np.clip(x, -1, 1) * 32767).astype('<i2').tobytes())

def shape(x, curve, peaks=()):
    """Circular filter: `curve` is [(Hz, dB)], `peaks` are resonances (Hz, width in Hz, dB)."""
    f = np.fft.rfftfreq(len(x), 1 / RATE); g = db(np.interp(np.log(np.maximum(f, 5)), np.log([c[0] for c in curve]), [c[1] for c in curve])).astype(complex)
    r = np.zeros_like(g)
    for hz, w, v in peaks: r += db(v) * (1j * f * w) / (hz * hz - f * f + 1j * f * w)
    return np.fft.irfft(np.fft.rfft(x) * g * (1 + r if len(peaks) else 1), len(x))

def fade(n, a, b):
    """Envelope with an attack of a and a fall of b seconds."""
    t = np.arange(n) / RATE; return np.minimum(1, t / max(a, 1e-4)) * np.exp(-t / b)

CARS = {
    # uneven: how different the cylinders are; jitter: how different the turns are; ticks: the noise of the valves
    'lada': dict(uneven=0.3, jitter=0.12, ticks=0.5, hiss=0.5, top=-5, peaks=[(92, 50, 3), (185, 80, 6), (330, 110, 8), (590, 180, 8), (1100, 300, 6), (2300, 700, 3)]),
    'fusion': dict(uneven=0.16, jitter=0.07, ticks=0.22, hiss=0.36, top=-10, peaks=[(105, 55, 4), (215, 90, 7), (400, 130, 7), (780, 240, 5), (1600, 500, 2)]),
    'creta': dict(uneven=0.1, jitter=0.05, ticks=0.15, hiss=0.3, top=-13, peaks=[(96, 55, 4), (240, 100, 8), (460, 150, 6), (900, 260, 3)]),
}

def engine(car, rpm, load, seed):
    c = CARS[car]; rnd = np.random.default_rng(seed); turn2 = 120 / rpm; cycles = max(8, round(1.6 / turn2)); n = round(cycles * turn2 * RATE); per = n / cycles
    who = np.random.default_rng(len(car) * 7).uniform(-1, 1, 4) * c['uneven']; rough = c['jitter'] * (1.6 if rpm < 1000 else 1.0)
    x, env = np.zeros(n), np.zeros(n)
    def hit(a, at, v): i = int(at) % n; k = at - int(at); a[i] += v * (1 - k); a[(i + 1) % n] += v * k
    for i in range(cycles * 4):
        at = (i / 4 + rnd.normal(0, 0.055 * rough)) * per; hit(x, at % n, 1 + who[i % 4] + rnd.normal(0, rough))
    t = np.arange(n) / RATE; hard = 1.0 if load else 0.45
    pulse = np.exp(-t / (0.0011 if load else 0.0017)) - np.exp(-t / (0.00016 if load else 0.0004)); burst = np.exp(-t / 0.006)
    conv = lambda a, b: np.fft.irfft(np.fft.rfft(a) * np.fft.rfft(b), n)
    bang = conv(x, pulse); gate = conv(np.abs(x), burst); gate /= gate.max()
    air = shape(rnd.normal(0, 1, n), [(60, -20), (200, -6), (700, 0), (2500, -4), (6000, -14), (14000, -34)]) * (0.25 + 0.75 * gate) * c['hiss'] * hard * (0.3 + rpm / 5400) * 0.38
    y = shape(bang / np.std(bang), [(20, -24), (45, -13), (90, -7), (250, -1), (700, 0), (1600, -1 if load else -7), (3500, -9 if load else -19), (7000, -24 if load else -36), (14000, -50)], c['peaks'])
    y = y / np.std(y) * (0.75 + 0.25 * hard)
    y = np.tanh(y * (1.1 if load else 0.7)) + air
    tick = np.zeros(n)                            # valves and chain: eight light knocks in two turns
    for i in range(cycles * 8): hit(tick, ((i + 0.3) / 8 + rnd.normal(0, 0.004)) * per % n, 1 + rnd.normal(0, 0.35) + 0.5 * who[i % 4])
    tick = conv(tick, np.exp(-t / 0.0012) * np.sin(2 * np.pi * 2700 * t) + 0.6 * np.exp(-t / 0.0009) * np.sin(2 * np.pi * 4300 * t))
    y += tick / np.std(tick) * 0.1 * c['ticks'] * (1.3 if rpm < 2000 else 1.0)
    whine = np.zeros(n)                           # gears and the generator
    for k, v in ((11, 0.05), (22, 0.025), (17, 0.02)): whine += v * np.sin(2 * np.pi * round(k * cycles * 2) * np.arange(n) / n + k)
    y += whine * (rpm / 5400) * (1.4 if car == 'lada' else 0.8)
    return shape(y, [(20, -12), (60, 0), (2500, 0), (7000, c['top']), (15000, c['top'] * 2.5)])

# When the engine catches, s, how fast the starter turns it before that, turns a minute, and the teeth of its big gear. CATCH is also in game/scripts/car_sound.gd
CATCH = {'lada': (1.05, 205, 129), 'fusion': (0.8, 245, 135), 'creta': (0.7, 265, 140)}

def starter(car):
    """The relay clicks, the starter turns the engine against its compression, the first uneven explosions, a short roar that falls to idle."""
    c = CARS[car]; catch, crank, teeth = CATCH[car]; rnd = np.random.default_rng(8); n = int((catch + 1.1) * RATE); t = np.arange(n) / RATE; dt = 1 / RATE
    # The speed of the engine. While it is cranked every compression holds it back and then pushes it on.
    ph = np.zeros(n); rpm = np.zeros(n); a, v = 0.35, 0.0            # a counts the compressions, two in a turn
    for i in range(n):
        s = t[i] - catch
        if s < 0: want = crank * (1 + 0.1 * t[i] / catch) * (1 - 0.3 * np.sin(2 * np.pi * a) - 0.1 * np.sin(4 * np.pi * a)); v += (want - v) * dt / (0.03 if t[i] > 0.05 else 0.2) if t[i] > 0.04 else 0
        else: want = (1750 if s < 0.42 else 1000 + 750 * np.exp(-(s - 0.42) / 0.45)); v += (want - v) * dt / 0.13
        a += v / 30 * dt; ph[i] = a; rpm[i] = v
    push = 0.5 + 0.5 * np.sin(2 * np.pi * ph - 0.4)                  # how hard the starter works now
    on = np.clip((t - 0.045) / 0.015, 0, 1) * np.where(t < catch + 0.06, 1, np.exp(-(t - catch - 0.06) / 0.035))
    # Teeth: mostly a grinding noise that follows them, only a little of a clean tone.
    wob = shape(rnd.normal(0, 1, n), [(5, 0), (70, 0), (220, -40), (15000, -90)]); wob /= np.std(wob)
    mesh = 2 * np.pi * np.cumsum(np.minimum(rpm, crank * 1.6) / 60 * teeth) * dt + 0.22 * wob
    raw = rnd.normal(0, 1, n); body = [(330, 160, 5), (780, 260, 8), (1450, 450, 8), (2700, 800, 5)]
    grind = shape(raw * (0.25 + np.maximum(0, np.sin(mesh)) ** 3 * 1.6), [(80, -26), (300, -7), (900, 0), (2600, -2), (5000, -12), (12000, -34)], body)
    tone = sum(q * np.sin(k * mesh + k) for k, q in ((1, 0.5), (2, 1.0), (3, 0.55), (4, 0.4), (5, 0.25))) * (1 + 0.22 * wob)
    y = (grind / np.std(grind) + 0.75 * tone) * (0.3 + 0.7 * push ** 1.3) * on * 0.5
    def knock(at, size, tones, fall):
        k = int(at * RATE); m = min(n - k, RATE // 2); s = np.arange(m) / RATE
        for f, q in tones: y[k:k + m] += size * q * np.sin(2 * np.pi * f * s) * np.exp(-s / fall)
        y[k:k + m] += size * 0.7 * rnd.normal(0, 1, m) * np.exp(-s / (fall * 0.35))
    knock(0.012, 0.9, ((410, 0.8), (1130, 0.7), (2380, 0.5), (3650, 0.3)), 0.009); knock(0.046, 0.7, ((190, 1.0), (870, 0.6), (1900, 0.4)), 0.014)
    # Each compression lets the air out: a dull puff. After the catch the same places are explosions.
    puff, bang = np.zeros(n), np.zeros(n); who = np.random.default_rng(len(car) * 7).uniform(-1, 1, 4) * c['uneven']
    for k in range(1, int(ph[-1])):
        i = min(n - 1, int(np.searchsorted(ph, k + rnd.normal(0, 0.03)))); s = t[i] - catch
        if s < 0: puff[i] += rnd.uniform(0.8, 1.2)
        elif s > 0.2 or k % 4 != 1: bang[i] += (1 + who[k % 4] + rnd.normal(0, c['jitter'] + 0.3 * np.exp(-s / 0.15))) * (1 + 0.7 * np.exp(-s / 0.12))
    q = np.zeros(2 * n); q[:n] = np.exp(-t / 0.024) * np.sin(2 * np.pi * 68 * t); pad = lambda x: np.concatenate([x, np.zeros(n)])
    conv = lambda x, z: np.fft.irfft(np.fft.rfft(pad(x)) * np.fft.rfft(z), 2 * n)[:n]
    y += conv(puff, q) * 0.8; q[:n] = np.exp(-t / 0.022); y += shape(raw, [(60, -10), (180, 0), (600, -5), (2500, -18), (9000, -40)]) * conv(puff, q) * 0.7
    q[:n] = np.exp(-t / 0.0013) - np.exp(-t / 0.00018); e = shape(pad(conv(bang, q)), [(20, -24), (45, -11), (90, -5), (250, 0), (700, 0), (1600, -3), (3500, -11), (7000, -26), (14000, -50)], c['peaks'])[:n]
    q[:n] = np.exp(-t / 0.007); air = shape(rnd.normal(0, 1, n), [(60, -20), (200, -6), (700, 0), (2500, -4), (6000, -14), (14000, -34)]) * conv(bang, q)
    run = t > catch + 0.3; e = e / np.std(e[run]) + air / np.std(air[run]) * 0.35 * c['hiss'] / 0.5
    y = shape(y, [(30, -20), (70, -2), (150, 0), (3500, 0), (7000, c['top']), (15000, c['top'] * 2.5)])
    y = np.tanh(y * 0.75) * 0.3 + np.tanh(e * 0.9) * 0.17
    return y * np.clip((t[-1] - t) / 0.55, 0, 1) ** 0.7                 # the loops of the engine take over here

def horn(car):
    tones = {'lada': (398, 503), 'fusion': (424, 528), 'creta': (442, 556)}[car]; n = RATE; t = np.arange(n) / RATE; y = 0; rnd = np.random.default_rng(3)
    for i, f in enumerate(tones):                 # whole numbers of waves in a second, so the loop has no seam
        buzz = 0
        for k in range(1, 22): buzz = buzz + np.cos(2 * np.pi * f * k * t + rnd.uniform(0, 1.2) * (k > 1)) * k ** -0.55
        y = y + buzz * (1.0, 0.85)[i]
    y = shape(y, [(150, -20), (380, -2), (1200, -3), (2600, 2), (3600, 0), (6000, -14), (12000, -36)], [(1900, 500, 3), (2900, 500, 5)] if car != 'lada' else [(1500, 400, 6), (2500, 500, 4)])
    return np.tanh(y / np.std(y) * 0.9)

def squeal():
    """Rubber on asphalt: several unsteady tones and a rustle, 2 s in a loop."""
    rnd = np.random.default_rng(11); n = 2 * RATE
    def slow(cut): z = shape(rnd.normal(0, 1, n), [(5, 0), (cut, 0), (cut * 3, -50), (15000, -90)]); return z / np.std(z)
    y = 0
    for f, v in ((760, 1.0), (905, 0.8), (1130, 0.55), (1490, 0.3)):
        dev = slow(9) * 0.022 + slow(60) * 0.012; dev -= dev.mean(); w = 2 * np.pi * (np.cumsum(f * (1 + dev)) / RATE); a = np.clip(0.6 + 0.45 * slow(7), 0.05, 1.6)
        y = y + v * a * (np.sin(w) + 0.45 * np.sin(2 * w + 1) + 0.25 * np.sin(3 * w + 2))
    y = y + 0.75 * shape(rnd.normal(0, 1, n), [(100, -25), (500, -6), (1200, 0), (3000, -6), (9000, -22), (15000, -40)])
    return y

def noise(curve, seed, lumps=0.0):
    rnd = np.random.default_rng(seed); n = 3 * RATE; y = shape(rnd.normal(0, 1, n), curve); y /= np.std(y)
    if lumps: z = shape(rnd.normal(0, 1, n), [(5, 0), (18, 0), (60, -40), (15000, -90)]); y *= np.clip(1 + lumps * z / np.std(z), 0.1, 3)
    return y

def crash(big, seed):
    rnd = np.random.default_rng(seed); n = int((2.2 if big else 0.7) * RATE); t = np.arange(n) / RATE
    y = np.sin(2 * np.pi * (46 * t + 34 * 0.05 * (1 - np.exp(-t / 0.05)))) * fade(n, 0.002, 0.13 if big else 0.07) * 2.4
    y += shape(rnd.normal(0, 1, n) * fade(n, 0.0008, 0.09 if big else 0.035), [(40, -6), (150, 0), (900, -2), (3000, -8), (12000, -26)]) * 2.6
    def bend(at, size):                           # a sheet of metal: many tones that do not fit together
        m = n - int(at * RATE); s = np.arange(m) / RATE; z = np.zeros(m)
        for _ in range(26): f = 180 * 24 ** rnd.random(); z += rnd.normal() * np.sin(2 * np.pi * f * s + rnd.uniform(0, 6)) * np.exp(-s / (0.02 + 0.16 * rnd.random() * (500 / f) ** 0.5)) * (300 / f) ** 0.25
        y[-m:] += z * size
    bend(0, 0.34 if big else 0.16)
    if big:
        for _ in range(7): bend(0.02 + 0.3 * rnd.random() ** 1.5, 0.16 * rnd.random() + 0.04)
        for _ in range(70):                       # broken glass
            at = 0.03 + rnd.exponential(0.22); m = n - int(at * RATE)
            if m < 100: continue
            s = np.arange(m) / RATE; f = rnd.uniform(2600, 9500); y[-m:] += np.sin(2 * np.pi * f * s) * np.exp(-s / rnd.uniform(0.008, 0.05)) * rnd.uniform(0.02, 0.17) * np.exp(-at / 0.5)
    y = np.tanh(y * 0.8); y[-1600:] *= np.linspace(1, 0, 1600); return y

def joint():
    """A wheel goes over the edge of a slab: a soft low knock."""
    rnd = np.random.default_rng(5); n = int(0.22 * RATE); s = np.arange(n) / RATE
    y = np.sin(2 * np.pi * (62 * s + 0.6 * (1 - np.exp(-s / 0.02)))) * fade(n, 0.0015, 0.035) + shape(rnd.normal(0, 1, n) * fade(n, 0.0008, 0.012), [(60, 0), (400, -4), (2500, -20), (12000, -50)]) * 1.6
    y[-800:] *= np.linspace(1, 0, 800); return y

def shift():
    """The lever and the gears: two short knocks."""
    rnd = np.random.default_rng(2); n = int(0.26 * RATE); y = np.zeros(n)
    for at, v, f in ((0.0, 0.6, 310), (0.105, 1.0, 215)):
        m = n - int(at * RATE); s = np.arange(m) / RATE
        y[-m:] += v * (np.sin(2 * np.pi * f * s) * np.exp(-s / 0.014) + 0.5 * np.sin(2 * np.pi * f * 3.7 * s) * np.exp(-s / 0.007) + 0.5 * rnd.normal(0, 1, m) * np.exp(-s / 0.006))
    return shape(np.concatenate([y, np.zeros(800)]), [(60, -12), (150, 0), (2000, -3), (6000, -18), (15000, -45)])

if __name__ == '__main__':
    os.makedirs(OUT, exist_ok=True)
    for car in CARS:
        for i, r in enumerate(RPM):
            for load in (0, 1): save(f'{car}_{r}_{"on" if load else "off"}', engine(car, r, load, i * 2 + load), rms=0.2)
        save(f'{car}_start', starter(car)); save(f'{car}_horn', horn(car), rms=0.24)
    save('squeal', squeal(), rms=0.2); save('shift', shift(), peak=0.8)
    save('roll', noise([(30, -14), (80, 0), (250, -2), (800, -7), (2500, -16), (8000, -34), (15000, -50)], 1, 0.12), rms=0.2)
    save('grass', noise([(30, -8), (70, 0), (300, -4), (1500, -6), (5000, -12), (12000, -28)], 4, 0.55), rms=0.2)
    save('gravel', noise([(30, -16), (90, -6), (500, -4), (2200, 0), (5500, -3), (12000, -16)], 7, 0.9), rms=0.2); save('joint', joint(), peak=0.9)
    save('hit', crash(False, 1), peak=0.9); [save(f'crash{i}', crash(True, 20 + i), peak=0.95) for i in (1, 2)]
    print(len(os.listdir(OUT)) - 1, 'sounds')
