"""Draws the pictures for the entrances of 22 k1, its street sign and the glazed bricks -> game/tex."""
import math, os, sys
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = os.path.dirname(os.path.dirname(os.path.abspath(__file__))) + '/game/tex/'
rng = np.random.default_rng(22)
mix = lambda a, b, t: tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def petal(im, cx, cy, ang, r0, r1, spread, dark, light):
    """One petal: shaded from the dark root to the light, slightly folded edge."""
    n = 14
    for k in range(n):
        t = k / (n - 1); r = r1 - (r1 - r0) * t; pts = []
        for i in range(25):
            a = -1 + i / 12; w = spread * (1 - 0.25 * t); rr = r * (1 - 0.20 * abs(a) ** 3 + 0.03 * math.sin(a * 7 + ang * 3))
            pts.append((cx + math.cos(ang + a * w) * rr, cy + math.sin(ang + a * w) * rr))
        im.polygon(pts + [(cx, cy)], fill=mix(light, dark, min(1, 0.02 + t ** 0.7 * 1.0)) if k else mix(light, (255, 255, 255), 0.35))

def rose(im, cx, cy, size, dark, light):
    for r, n, sp, off in ((1.0, 5, 0.85, 0.2), (0.82, 5, 0.8, 0.8), (0.63, 4, 0.95, 0.1), (0.46, 4, 0.9, 0.9), (0.31, 3, 1.1, 0.4), (0.18, 3, 1.1, 1.3)):
        for i in range(n): petal(im, cx, cy, off + i * math.tau / n, size * r * 0.55, size * r * (1 + 0.05 * math.sin(i * 5)), sp, dark, mix(light, dark, 0.35 * (1 - r)))
    im.ellipse([cx - size * .06, cy - size * .06, cx + size * .06, cy + size * .06], fill=mix(dark, (0, 0, 0), .3))

def sunflower(im, cx, cy, size, dark, light):
    for ring, r in ((0, 1.0), (1, 0.84)):
        for i in range(18): petal(im, cx, cy, (i + ring / 2) * math.tau / 18, size * .3, size * r, 0.17, dark, light)
    for k in range(420):
        r = size * .42 * math.sqrt(k / 420); a = k * 2.39996; d = size * .026; c = mix((60, 32, 14), (120, 70, 25), k / 420)
        im.ellipse([cx + math.cos(a) * r - d, cy + math.sin(a) * r - d, cx + math.cos(a) * r + d, cy + math.sin(a) * r + d], fill=c, outline=(38, 20, 10))

def leaf(im, x, y, ang, size):
    for k in range(8):
        t = k / 7; pts = [(x + math.cos(ang) * size * s + -math.sin(ang) * w * size * (1 - t) * .3 * math.sin(math.pi * s), y + math.sin(ang) * size * s + math.cos(ang) * w * size * (1 - t) * .3 * math.sin(math.pi * s)) for w in (1, -1) for s in (np.linspace(0, 1, 12) if w == 1 else np.linspace(1, 0, 12))]
        im.polygon(pts, fill=mix((18, 62, 28), (92, 150, 58), t))
    tip = (x + math.cos(ang) * size, y + math.sin(ang) * size); im.line([(x, y), tip], fill=(150, 190, 100), width=4)
    for s in np.linspace(.2, .8, 6):
        for w in (1, -1): im.line([(x + math.cos(ang) * size * s, y + math.sin(ang) * size * s), (x + math.cos(ang + w * .55) * size * (s + .16), y + math.sin(ang + w * .55) * size * (s + .16))], fill=(120, 165, 80), width=2)

def mural(name, sky, flower, big, small):
    W, H = 1280, 1024; im = Image.new('RGB', (W, H)); d = ImageDraw.Draw(im)
    for y in range(H): d.line([(0, y), (W, y)], fill=mix(sky[0], sky[1], y / H))
    for a, x, y, s in ((2.6, 480, 760, 460), (0.5, 800, 720, 470), (3.6, 420, 330, 430), (5.6, 800, 300, 420), (1.2, 700, 760, 330), (2.0, 560, 800, 300), (6.1, 860, 520, 400), (3.1, 380, 560, 380)): leaf(d, x, y, a, s)
    flower(d, 175, 190, 215, *small); flower(d, 1100, 215, 225, *small); flower(d, 640, 520, 400, *big)
    for _ in range(26):                                # soap bubbles, like on the photo
        x, y, r = rng.uniform(950, 1270), rng.uniform(560, 1000), rng.uniform(6, 26); d.ellipse([x - r, y - r, x + r, y + r], outline=(205, 225, 235), width=2)
    im = im.filter(ImageFilter.GaussianBlur(1.3)); a = np.asarray(im).astype(float)
    n = np.asarray(Image.fromarray(rng.integers(0, 255, (64, 80), np.uint8)).resize((W, H), Image.BICUBIC)).astype(float) / 255
    a *= (0.86 + 0.16 * n + rng.normal(0, .02, (H, W)))[..., None]
    Image.fromarray(np.clip(a, 0, 255).astype(np.uint8)).resize((640, 512), Image.LANCZOS).save(OUT + name + '.png')

mural('mural_0', ((30, 95, 140), (45, 140, 175)), rose, ((150, 12, 50), (245, 130, 165)), ((105, 5, 22), (225, 50, 75)))
mural('mural_1', ((70, 150, 205), (150, 200, 220)), sunflower, ((200, 105, 8), (252, 205, 40)), ((190, 85, 8), (245, 180, 30)))
mural('mural_2', ((35, 70, 60), (70, 125, 90)), rose, ((190, 80, 20), (255, 215, 130)), ((150, 15, 20), (240, 80, 50)))
mural('mural_3', ((235, 190, 120), (240, 220, 175)), rose, ((70, 35, 130), (185, 160, 240)), ((25, 60, 140), (130, 180, 240)))

FONT = next((f for f in ('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf', '/System/Library/Fonts/Supplemental/Arial Bold.ttf') + tuple(sys.argv[1:]) if os.path.exists(f)), None)
if FONT:
    im = Image.new('RGB', (1024, 192), (22, 52, 140)); d = ImageDraw.Draw(im); f = lambda s: ImageFont.truetype(FONT, s)
    d.rounded_rectangle([8, 8, 1015, 183], 14, outline='white', width=5); d.line([(800, 8), (800, 183)], fill='white', width=5)
    d.text((404, 72), 'ГЕРОЕВ ПАНФИЛОВЦЕВ', font=f(50), fill='white', anchor='mm'); d.text((404, 138), 'УЛИЦА', font=f(32), fill='white', anchor='mm'); d.text((908, 74), '22', font=f(96), fill='white', anchor='mm'); d.text((908, 150), 'корпус 1', font=f(34), fill='white', anchor='mm')
    im.save(OUT + 'sign_22k1.png')
else: print('no font, the street sign is not drawn')

# Glazed bricks: 1 x 1 m, 4 by 13 bricks, light so that the material gives the color.
N = 1024; y, x = np.mgrid[0:N, 0:N] / N; row = np.floor(y * 13); u = (x * 4 + (row % 2) * .5) % 4; v = y * 13 - row; col = np.floor(u); u -= col
e = np.minimum(np.minimum(u, 1 - u) / 4, np.minimum(v, 1 - v) / 13); face = np.clip((e - .0022) / .002, 0, 1)
tone = rng.uniform(.93, 1, (13, 4))[row.astype(int), col.astype(int)]
Image.fromarray((np.clip(face * tone + (1 - face) * .74, 0, 1) * 235).astype(np.uint8)).convert('RGB').save(OUT + 'glazed_brick_albedo.jpg', quality=92)
gy, gx = np.gradient(face * .9); nn = np.stack([-gx, gy, np.full_like(gx, .9)], -1); nn /= np.linalg.norm(nn, axis=-1, keepdims=True)
Image.fromarray(((nn * .5 + .5) * 255).astype(np.uint8)).save(OUT + 'glazed_brick_normal.jpg', quality=92)
Image.fromarray(((.85 - .45 * face) * 255).astype(np.uint8)).convert('RGB').save(OUT + 'glazed_brick_rough.jpg', quality=92)

def surface(name, face, tone, deep):
    """face: 1 on the surface, 0 in a groove. tone: brightness of the surface."""
    Image.fromarray((np.clip(tone * (deep + (1 - deep) * face), 0, 1) * 235).astype(np.uint8)).convert('RGB').save(OUT + name + '_albedo.jpg', quality=92)
    g_y, g_x = np.gradient(np.pad(face, 2, mode='wrap') * 1.2); g_y, g_x = g_y[2:-2, 2:-2], g_x[2:-2, 2:-2]; m = np.stack([-g_x, g_y, np.ones_like(g_x)], -1); m /= np.linalg.norm(m, axis=-1, keepdims=True)
    Image.fromarray(((m * .5 + .5) * 255).astype(np.uint8)).save(OUT + name + '_normal.jpg', quality=92)
    Image.fromarray(((.85 - .35 * face) * 255).astype(np.uint8)).convert('RGB').save(OUT + name + '_rough.jpg', quality=92)
# Tiles on the panels of the P-43 towers: 4 x 2 tiles on 1.2 m. Ribs of the KOPE panels and of the metal on balconies: 8 on 1.2 m.
yy, xx = np.mgrid[0:512, 0:512] / 512; a, b = xx * 4 % 1, yy * 2 % 1; edge = np.minimum(np.minimum(a, 1 - a) / 4, np.minimum(b, 1 - b) / 2)
surface('facade_tile', np.clip((edge - .003) / .003, 0, 1), rng.uniform(.93, 1, (2, 4))[(yy * 2).astype(int), (xx * 4).astype(int)], .62)
rib = xx * 8 % 1; surface('facade_rib', np.clip((np.abs(rib - .5) * 2 - .3) / .25, 0, 1), np.ones_like(xx), .8)

# Stones of an old street: 1 x 1 m, 9 rows by 6 stones, round on top, every one a bit different.
q9 = yy * 9; r9 = np.floor(q9).astype(int); q6 = (xx * 6 + (r9 % 2) * .5) % 6; c6 = np.floor(q6).astype(int); fx, fy = np.abs(q6 - c6 - .5) * 2, np.abs(q9 - r9 - .5) * 2
surface('sett', np.clip((1 - np.maximum(fx ** 5, fy ** 4)) * 1.6, 0, 1) ** .6, np.random.default_rng(9).uniform(.72, 1, (9, 6))[r9, c6], .38)

ITALIC = next((f for f in ('/usr/share/fonts/truetype/liberation/LiberationSans-BoldItalic.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-BoldOblique.ttf', '/System/Library/Fonts/Supplemental/Arial Bold Italic.ttf') if os.path.exists(f)), None)
if ITALIC:                                     # the shop at Vilisa Latsisa 44
    im = Image.new('RGB', (1024, 260), (176, 163, 140)); d = ImageDraw.Draw(im); f = lambda s: ImageFont.truetype(ITALIC, s)
    d.ellipse([40, 38, 224, 222], outline='white', width=14); d.text((130, 130), '5', font=f(150), fill='white', anchor='mm'); d.text((610, 128), 'Пятёрочка', font=f(142), fill='white', anchor='mm')
    im.save(OUT + 'sign_5.png')
