"""Paints the staircases: floors of terrazzo (1 x 1 m) and small tiles (0.8 x 0.8 m), old paint, scuffs and writings.
Run: python proto/stairs.py"""
import os
import numpy as np
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'tex', '')
rng = np.random.default_rng(33)

# Terrazzo: grey cement with stone chips. Chips over an edge come back on the other side, so the picture repeats.
N, BIG = 1024, 2048
im = Image.new('RGB', (BIG, BIG), (112, 113, 112)); d = ImageDraw.Draw(im)
for i in range(9000):
    x, y = rng.uniform(0, BIG, 2); r = rng.gamma(2.2, 3.2) + 2; a = np.sort(rng.uniform(0, 2 * np.pi, 6)); k = rng.uniform(.6, 1.1, 6) * r
    c = tuple(int(v) for v in np.array([(196, 194, 186), (150, 150, 148), (74, 76, 78), (214, 210, 200), (128, 112, 98)][rng.choice(5, p=[.34, .26, .2, .14, .06])]) + rng.uniform(-10, 10))
    for ox in (-BIG, 0, BIG):
        for oy in (-BIG, 0, BIG):
            if -40 < x + ox < BIG + 40 and -40 < y + oy < BIG + 40: d.polygon([(x + ox + np.cos(t) * q, y + oy + np.sin(t) * q) for t, q in zip(a, k)], fill=c)
im.resize((N, N), Image.LANCZOS).save(OUT + 'terrazzo.png')

# Tiles 10 x 10 cm in a chequer, every tile has its own tone, some are worn.
n, px = 8, 64; im = np.zeros((n * px, n * px, 3)); y, x = np.mgrid[0:px, 0:px]; e = np.minimum(np.minimum(x, px - 1 - x), np.minimum(y, px - 1 - y)); face = np.clip((e - 1) / 1.5, 0, 1)[..., None]
for i in range(n):
    for k in range(n):
        c = np.array((178, 148, 112) if (i + k) % 2 else (92, 44, 32)) * rng.uniform(.86, 1.08) + rng.normal(0, 3, (px, px, 1))
        im[i * px:i * px + px, k * px:k * px + px] = c * face + np.array((60, 52, 46)) * (1 - face)
Image.fromarray(np.clip(im, 0, 255).astype(np.uint8)).save(OUT + 'stair_tile.png')

# --- Traces of life on the walls ---

def noise(n, cells, octaves=4):
    """Smooth noise 0..1 that repeats at the edges."""
    out = np.zeros((n, n)); total = 0
    for o in range(octaves):
        c = cells * 2 ** o; g = rng.random((c, c)); big = np.asarray(Image.fromarray((np.tile(g, (3, 3)) * 255).astype(np.uint8)).resize((n * 3, n * 3), Image.BICUBIC))[n:2 * n, n:2 * n] / 255
        out += big * .5 ** o; total += .5 ** o
    out /= total; return (out - out.min()) / (out.max() - out.min())

# Old paint: pale stains, so that a wall is not one even color.
a = .5 * noise(512, 3) + .3 * noise(512, 9) + .2 * noise(512, 40); a = np.clip(.86 + .16 * a, 0, 1)
Image.fromarray((np.stack([a, a * .995, a * .98], -1) * 255).astype(np.uint8)).save(OUT + 'old_paint.png')

C = 512                                        # one cell of the 4 x 4 sheet stair_marks.png
sheet = Image.new('RGBA', (C * 4, C * 4), (90, 85, 80, 0))
yy, xx = np.mgrid[0:C, 0:C] / C
rim = np.clip(np.minimum(np.minimum(xx, 1 - xx), np.minimum(yy, 1 - yy)) / .06, 0, 1)

def put(k, rgb, alpha):
    im = np.zeros((C, C, 4)); im[..., :3] = rgb; im[..., 3] = np.clip(alpha, 0, 1) * 255; sheet.paste(Image.fromarray(im.astype(np.uint8)), (k % 4 * C, k // 4 * C))

def lines(paint):
    """Draws on a sheet twice as big, returns 0..1."""
    im = Image.new('L', (C * 2, C * 2), 0); paint(ImageDraw.Draw(im)); return np.asarray(im.resize((C, C), Image.LANCZOS)) / 255

for k in (0, 1):                               # black strips from furniture: many thin parallel lines, broken by noise
    def paint(d):
        for group in range(3 + k):
            y = rng.uniform(.25, .75) * C * 2; x0 = rng.uniform(.06, .4) * C * 2; x1 = x0 + rng.uniform(.3, .55) * C * 2; lean = rng.uniform(-.06, .06)
            for i in range(rng.integers(5, 14)):
                o = y + rng.normal(0, 16); s = x0 + rng.uniform(-60, 90); e = min(x1 + rng.uniform(-120, 60), C * 2 * .95)
                d.line([(s, o), ((s + e) / 2, o + lean * (e - s) / 2 + rng.normal(0, 3)), (e, o + lean * (e - s))], fill=int(rng.uniform(60, 210)), width=int(rng.integers(2, 8)))
    m = np.asarray(Image.fromarray((lines(paint) * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(1.1))) / 255
    put(k, (38, 34, 32), m * np.clip(noise(C, 14) * 2.2 - .5, 0, 1) * rim * .8)
for k in (2, 3):                               # scratches down to the plaster
    def paint(d):
        for i in range(5 + 4 * (k - 2)):
            x, y = rng.uniform(.12, .6) * C * 2, rng.uniform(.2, .8) * C * 2; t = rng.normal(0, .35); q = [(x, y)]
            for j in range(rng.integers(3, 9)): t += rng.normal(0, .05); x += np.cos(t) * 55; y += np.sin(t) * 55; q.append((x, y))
            d.line(q, fill=int(rng.uniform(120, 255)), width=int(rng.integers(2, 5)))
    put(k, (205, 200, 188), lines(paint) * np.clip(noise(C, 20) * 2.5 - .5, 0, 1) * rim)

def chips(mask, k):
    """Paint that fell off: light plaster, a dark lower edge and a light upper one."""
    m = np.clip(mask * 9, 0, 1); up = np.roll(m, 3, 0); down = np.roll(m, -3, 0); tone = 168 + 34 * noise(C, 16); dark = np.clip(m - up, 0, 1); pale = np.clip(m - down, 0, 1)
    rgb = np.stack([tone, tone * .97, tone * .9], -1) * (1 - .55 * dark[..., None]) * (1 + .12 * pale[..., None]); put(k, np.clip(rgb, 0, 255), m)
for k in (4, 5, 6):
    r = np.hypot(xx - .5, (yy - .5) * (1, 1.5, .8)[k - 4]); chips(np.clip((noise(C, 6, 5) - .42 - r * (1.05, .9, 1.25)[k - 4]) * 1.4 + .1, 0, 1), k)
chips(np.clip((noise(C, 7, 5) - .34 - (1 - xx) * 1.5 - (1 - np.clip(np.minimum(yy, 1 - yy) / .2, 0, 1)) * .4) * 1.5, 0, 1), 7)      # along the right edge, for corners

# Letters as strokes of a marker, x 0..1, y 0..1 down.
G = {'А': [[(0, 1), (.5, 0), (1, 1)], [(.2, .62), (.8, .62)]], 'Б': [[(.9, 0), (0, 0), (0, 1), (.7, 1), (.9, .75), (.7, .5), (0, .5)]], 'В': [[(0, 1), (0, 0), (.6, 0), (.8, .22), (.6, .46), (0, .46)], [(.6, .46), (.95, .72), (.7, 1), (0, 1)]],
     'Д': [[(.15, .85), (.4, 0), (.8, 0), (.8, .85)], [(0, 1.1), (0, .85), (1, .85), (1, 1.1)]], 'Е': [[(.9, 0), (0, 0), (0, 1), (.9, 1)], [(0, .5), (.7, .5)]], 'Ж': [[(0, 0), (.5, .5), (0, 1)], [(1, 0), (.5, .5), (1, 1)], [(.5, 0), (.5, 1)]],
     'И': [[(0, 0), (0, 1), (.9, 0), (.9, 1)]], 'Й': [[(0, 0), (0, 1), (.9, 0), (.9, 1)], [(.25, -.25), (.45, -.15), (.7, -.27)]], 'К': [[(0, 0), (0, 1)], [(.85, 0), (0, .55), (.9, 1)]], 'Л': [[(0, 1), (.45, 0), (.9, 1)]], 'М': [[(0, 1), (.1, 0), (.5, .7), (.9, 0), (1, 1)]],
     'Н': [[(0, 0), (0, 1)], [(.85, 0), (.85, 1)], [(0, .5), (.85, .5)]], 'О': [[(.5, 0), (.1, .25), (.05, .7), (.45, 1), (.9, .75), (.92, .3), (.5, 0)]], 'П': [[(0, 1), (0, 0), (.85, 0), (.85, 1)]], 'Р': [[(0, 1), (0, 0), (.7, .05), (.85, .28), (.65, .52), (0, .55)]],
     'С': [[(.9, .15), (.5, 0), (.08, .3), (.08, .7), (.5, 1), (.9, .85)]], 'Т': [[(0, 0), (1, 0)], [(.5, 0), (.5, 1)]], 'У': [[(0, 0), (.45, .55)], [(.95, 0), (.2, 1)]], 'Ц': [[(0, 0), (0, .9), (.85, .9), (.85, 0)], [(.85, .9), (1, .9), (1, 1.15)]],
     'Ы': [[(0, 0), (0, 1), (.4, .95), (.5, .7), (.35, .5), (0, .5)], [(.9, 0), (.9, 1)]], 'Я': [[(.85, 1), (.85, 0), (.3, 0), (.1, .25), (.3, .5), (.85, .5)], [(.4, .5), (0, 1)]], '+': [[(.1, .5), (.9, .5)], [(.5, .15), (.5, .85)]], '9': [[(.85, .3), (.5, .5), (.1, .3), (.45, 0), (.85, .25), (.7, 1)]]}
for k, (text, rgb, size) in enumerate([(['ЦОЙ', 'ЖИВ'], (28, 28, 34), 11), (['ТУТ БЫЛ', 'ВАСЯ'], (32, 44, 98), 7), (['ЛЕНА+ДИМА'], (118, 26, 30), 6), (['СПАРТАК'], (128, 24, 26), 12), (['КИНО', '9 Б'], (30, 34, 36), 9)], 8):
    def paint(d):
        n = max(map(len, text)); w = .84 * C * 2 / n; h = min(w * 1.5, .25 * C * 2)
        for row, word in enumerate(text):
            for i, ch in enumerate(word):
                ox = .08 * C * 2 + w * i + rng.normal(0, w * .04); oy = C * 1.08 + (row - len(text) / 2) * h * 1.45 + rng.normal(0, h * .06) + i * 2; tilt = rng.normal(-.06, .06)
                for s in G.get(ch, []):
                    q = [(ox + (x * .72 - y * tilt) * w + rng.normal(0, 2), oy + y * h + rng.normal(0, 2)) for x, y in s]; d.line(q, fill=235, width=size * 2, joint='curve')
                    for x, y in (q[0], q[-1]): d.ellipse([x - size, y - size, x + size, y + size], fill=235)
    ink = lines(paint); wipe = np.clip(noise(C, 3, 3) * 2.4 - .62, .06, 1)        # somebody rubbed it with a wet cloth
    smear = np.asarray(Image.fromarray((ink * 255).astype(np.uint8)).filter(ImageFilter.GaussianBlur(9))) / 255
    put(k, rgb, (ink * wipe * np.clip(noise(C, 40, 2) * 1.8, 0, 1) * .8 + smear * (1 - wipe) * .3) * rim)
r = np.hypot((xx - .5) * 1.1, yy - .5); put(13, (62, 52, 42), np.clip(1 - r * 2.1, 0, 1) ** 1.3 * (.25 + .75 * noise(C, 5)) * .5)         # greasy place
flow = np.clip(noise(C, 6)[:1] * 1.7 - .35, 0, 1); put(14, (132, 106, 62), np.clip(flow * 1.2 - yy, 0, 1) * rim[C // 2][None] * .55 + np.clip(.06 - np.abs(yy - flow * .95), 0, .02) * 6 * rim[C // 2][None] * (yy > .05))   # a leak from above
edge = np.minimum(np.minimum(xx - .16, .84 - xx), np.minimum(yy - .1, .9 - yy)) + (noise(C, 7) - .5) * .3; paper = np.clip(edge * 40, 0, 1) * np.clip((noise(C, 4) - .38) * 25, 0, 1)
text = ((yy * 14 % 1) < .3) & (np.abs(xx - .5) < .27) & (noise(C, 30, 1) > .35); put(15, np.where(text[..., None], (120, 118, 116), (206, 202, 188)) * (.88 + .12 * noise(C, 5))[..., None], paper * .92)      # what is left of an advertisement
sheet.save(OUT + 'stair_marks.png')

# --- stair_words.png: what people write in the entrances of a small town, 4 x 9 cells of 512 x 256. After the words a row of soot from lighters and a row of small scratched letters. ---
rng = np.random.default_rng(52); CW, CH = 512, 256; words = Image.new('RGBA', (CW * 4, CH * 9), (60, 55, 60, 0))
G.update({'Г': [[(0, 1), (0, 0), (.85, 0)]], 'З': [[(.1, .12), (.5, 0), (.85, .22), (.45, .47), (.9, .75), (.5, 1), (.05, .87)]], 'Х': [[(0, 0), (.9, 1)], [(.9, 0), (0, 1)]], 'Ш': [[(0, 0), (0, 1), (1, 1), (1, 0)], [(.5, 0), (.5, 1)]],
          'Ю': [[(0, 0), (0, 1)], [(0, .5), (.35, .5)], [(.65, 0), (.38, .3), (.38, .7), (.65, 1), (.95, .7), (.95, .3), (.65, 0)]], 'Ь': [[(.1, 0), (.1, 1), (.65, 1), (.85, .77), (.65, .52), (.1, .52)]], 'Ч': [[(0, 0), (.05, .5), (.8, .5)], [(.85, 0), (.85, 1)]],
          'Ё': [[(.9, 0), (0, 0), (0, 1), (.9, 1)], [(0, .5), (.7, .5)], [(.25, -.2), (.27, -.17)], [(.65, -.2), (.67, -.17)]], 'Щ': [[(0, 0), (0, 1), (.9, 1), (.9, 0)], [(.45, 0), (.45, 1)], [(.9, 1), (1.05, 1.2)]], 'Ф': [[(.5, -.1), (.5, 1.1)], [(.5, .15), (.1, .3), (.1, .6), (.5, .75), (.9, .6), (.9, .3), (.5, .15)]],
          '=': [[(.1, .35), (.9, .35)], [(.1, .65), (.9, .65)]], '!': [[(.4, 0), (.4, .7)], [(.4, .95), (.42, 1)]], '0': [[(.5, 0), (.1, .3), (.1, .7), (.5, 1), (.9, .7), (.9, .3), (.5, 0)]], '4': [[(.7, 1), (.7, 0), (0, .65), (.95, .65)]], '2': [[(.05, .2), (.45, 0), (.85, .25), (0, 1), (.95, 1)]],
          '<': [[(.5, 1), (0, .45), (.05, .1), (.3, 0), (.5, .25), (.7, 0), (.95, .1), (1, .45), (.5, 1)]]})      # < is a heart
SAY = ['ТУТ БЫЛ|ВОВАН', 'ТУТ БЫЛ|СЕРЫЙ', 'ТУТ БЫЛ ДИМОН', 'ТУТ БЫЛА|НАСТЯ', 'ЗДЕСЬ БЫЛ|ТОЛЯН', 'Я ЛЮБЛЮ|КАТЮ', 'Я ЛЮБЛЮ|ЛЕНУ', 'Я ЛЮБЛЮ СВЕТУ', 'ЛЮБЛЮ|НАТАШКУ <', 'АНЯ Я ТЕБЯ|ЛЮБЛЮ!', 'КОЛЯН КОЗЁЛ', 'САНЯ|КОЗЁЛ', 'ЛЁХА КОЗЁЛ!', 'ВИТЁК|КОЗЁЛ',
       'САША+МАША|=ЛЮБОВЬ', 'РОМА+ОЛЯ|=ЛЮБОВЬ', 'ДИМА+ИРА=|ЛЮБОВЬ', 'ПАША+ЮЛЯ|=ЛЮБОВЬ', 'АНДРЕЙ+ТАНЯ|=ЛЮБОВЬ', 'СЕРЁГА+ЛЕНА|=ЛЮБОВЬ', 'ЦОЙ ЖИВ', 'ЧЕХОВ', 'ВЕНЮКОВО', 'СЕКТОР|ГАЗА', 'ДМБ 2004', 'АРИЯ', 'СВЕТА+<', 'КОСТЯ ЛОХ']
INK = [(14, 14, 18), (14, 14, 18), (16, 22, 70), (14, 14, 18), (138, 22, 26), (24, 84, 48), (214, 210, 200), (52, 38, 34)]      # markers, pens, a nail
def soft(k, cells, octaves=3):
    return noise(512, cells, octaves)[k % 2 * CH:k % 2 * CH + CH]
def cell(k, rgb, alpha):
    im = np.zeros((CH, CW, 4)); im[..., :3] = rgb; im[..., 3] = np.clip(alpha, 0, 1) * 255; words.paste(Image.fromarray(im.astype(np.uint8)), (k % 4 * CW, k // 4 * CH))
wy, wx = np.mgrid[0:CH, 0:CW]; edge_ = np.clip(np.minimum(np.minimum(wx, CW - 1 - wx), np.minimum(wy, CH - 1 - wy)) / 10, 0, 1)
def write(text, size, shake):
    im = Image.new('L', (CW * 2, CH * 2), 0); d = ImageDraw.Draw(im); rows = text.split('|'); n = max(map(len, rows)); w = .88 * CW * 2 / n; h = min(w * 1.55, CH * 2 * (.56 if len(rows) == 1 else .3)); w = min(w, h * .95); lean = rng.uniform(-.18, .1); climb = rng.uniform(-.05, .03)
    for row, word in enumerate(rows):
        x0 = (CW * 2 - w * len(word)) / 2 + rng.uniform(-.3, .3) * w * (len(word) < n)
        for i, ch in enumerate(word):
            ox = x0 + w * i + rng.normal(0, w * .03); oy = CH + (row - len(rows) / 2) * h * 1.5 + h * .25 + rng.normal(0, h * .05) + climb * (ox - CW); z = rng.uniform(.88, 1.1)
            for s in G.get(ch, []):
                q = [(ox + (x * .74 - y * lean) * w * z + rng.normal(0, shake), oy + y * h * z + rng.normal(0, shake)) for x, y in s]; d.line(q, fill=240, width=size * 2, joint='curve')
                for x, y in (q[0], q[-1]): d.ellipse([x - size, y - size, x + size, y + size], fill=240)
    return im
for k, text in enumerate(SAY):
    rgb = INK[rng.integers(len(INK))]; pen = rgb in ((16, 22, 70), (214, 210, 200)); im = write(text, int(rng.integers(4, 6)) if pen else int(rng.integers(8, 13)), 2.2); ink = np.asarray(im.resize((CW, CH), Image.LANCZOS)) / 255
    wipe = np.clip(soft(k, 3) * 2.6 - (.6 if k % 5 == 1 else -.1), .15, 1); smear = np.asarray(im.resize((CW, CH)).filter(ImageFilter.GaussianBlur(8))) / 255
    cell(k, rgb, (ink * wipe * np.clip(soft(k, 40, 2) * 1.9 + .1, 0, 1) * .92 + smear * (1 - wipe) * .3) * edge_)
for k in range(28, 32):                        # a flame held to the whitewash: black in the middle, brown smoke around, or a word written with smoke
    a = np.zeros((CH, CW))
    if k == 31: im = write('ЦОЙ', 17, 5).resize((CW, CH)); a = np.asarray(im.filter(ImageFilter.GaussianBlur(5))) / 255 * 1.0 + np.asarray(im.filter(ImageFilter.GaussianBlur(16))) / 255 * .8
    else:
        for i in range((1, 3, 5)[k - 28]):
            x, y, r_ = rng.uniform(120, CW - 120), rng.uniform(90, CH - 90), rng.uniform(26, 58) * (1.3 if k == 28 else .9); t = rng.uniform(0, 3); u, v = (wx - x) * np.cos(t) + (wy - y) * np.sin(t), (wy - y) * np.cos(t) - (wx - x) * np.sin(t); q = np.hypot(u / r_, v / r_ / rng.uniform(.6, .95))
            a = np.maximum(a, np.clip(1.25 - q, 0, 1) ** 1.2 + .4 * np.clip(1.9 - q, 0, 1) ** 2 * .6)
    a = np.clip(a * (.6 + .6 * soft(k, 9)), 0, 1); core = np.clip(a * 1.3 - .3, 0, 1)[..., None]; cell(k, np.array([46, 34, 24]) * (1 - core) + np.array([12, 11, 11]) * core, a * .93 * edge_)
for k, text in enumerate(['КЛД', 'ИГД', 'СШД', 'КЛД'], 32):      # scratched with a key: pale plaster, a dark edge under every line
    im = write(text, 7, 5); line = np.asarray(im.resize((CW, CH), Image.LANCZOS)) / 255; line = line * np.clip(soft(k, 30, 2) * 2 + .25, 0, 1); shade = np.clip(np.roll(line, (3, 2), (0, 1)) - line, 0, 1)
    cell(k, np.where((line > shade)[..., None], (216, 211, 198), (40, 38, 38)), np.maximum(line, shade * .7) * edge_)
words.save(OUT + 'stair_words.png')
