"""Pictures for the inside of the shop at Vilisa Latsisa 44: goods, signs and the floor. Writes game/tex/shop.png and shop_floor.png.
All goods are invented, no real packages."""
import math, os, random
from PIL import Image, ImageDraw, ImageFont, ImageFilter

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'game/tex/')
PLACES = ('/usr/share/fonts/truetype/liberation/LiberationSans-%s.ttf', '/System/Library/Fonts/Supplemental/Arial %s.ttf')
FONT = next(p for p in PLACES if os.path.exists(p % 'Bold')) % 'Bold'
font = lambda s: ImageFont.truetype(FONT, s)
rnd = random.Random(44)
im = Image.new('RGB', (2048, 2048), (40, 42, 44)); d = ImageDraw.Draw(im)

def text(at, s, size, col='white', on=d): on.text(at, s, font=font(size), fill=col, anchor='mm')

# 32 goods, 256 px each. The first 8 are for the fridge: meat and sausages in a clear film.
WORDS = ['СЫР', 'ХЛЕБЦЫ', 'ЧАЙ', 'КОФЕ', 'РИС', 'МУКА', 'САХАР', 'СОЛЬ', 'СОК', 'ГРЕЧКА', 'ПЕЧЕНЬЕ', 'ВАФЛИ', 'СУП', 'КАША', 'ХЛОПЬЯ', 'СУШКИ', 'МОЛОКО', 'КЕФИР', 'ТВОРОГ', 'СМЕТАНА', 'ЙОГУРТ', 'МАСЛО', 'СЛИВКИ', 'РЯЖЕНКА']
COLS = [(196, 30, 34), (238, 176, 24), (28, 98, 172), (36, 138, 62), (232, 226, 212), (120, 52, 24), (236, 112, 28), (92, 44, 120), (18, 128, 140), (206, 60, 104)]
for i in range(32):
    x, y = i % 8 * 256, i // 8 * 256; c = ImageDraw.Draw(im)
    if i < 8:
        d.rectangle([x, y, x + 255, y + 255], fill=(150, 70, 56)); meat = rnd.choice([(196, 92, 74), (172, 62, 54), (214, 128, 98), (150, 58, 40)])
        for k in range(6): yy = y + 12 + k * 40; d.rounded_rectangle([x + 10, yy, x + 246, yy + 34], 17, fill=tuple(int(v * rnd.uniform(.88, 1.1)) for v in meat)); d.line([(x + 26, yy + 9), (x + 226, yy + 9)], fill=tuple(min(255, v + 45) for v in meat), width=4)
        lab = [(246, 206, 30), (200, 28, 34), (245, 245, 240), (246, 206, 30)][i % 4]; d.rounded_rectangle([x + 58, y + 74, x + 198, y + 186], 12, fill=lab); text((x + 128, y + 112), ['МЯСНАЯ', 'СОСИСКИ', 'ВЕТЧИНА', 'КОЛБАСА'][i % 4], 27, 'white' if i % 4 == 1 else (150, 20, 24)); text((x + 128, y + 152), str(rnd.randint(300, 600)) + ' г', 26, 'white' if i % 4 == 1 else (60, 40, 30))
        continue
    dairy = i >= 24; a = (240, 242, 244) if dairy else rnd.choice(COLS); b = rnd.choice([q for q in COLS if q != a])
    if dairy: b = [(30, 110, 190), (60, 150, 60), (40, 90, 170), (210, 50, 60)][i % 4]
    for k in range(256): f = 1 - .22 * k / 255; d.line([(x, y + k), (x + 255, y + k)], fill=tuple(int(v * f) for v in a))
    kind = rnd.randrange(3)
    if kind == 0: d.rectangle([x, y + 150, x + 255, y + 215], fill=b)
    elif kind == 1: d.ellipse([x + 38, y + 96, x + 218, y + 246], fill=b)
    else: d.polygon([(x, y + 255), (x, y + 170), (x + 255, y + 110), (x + 255, y + 255)], fill=b)
    d.rounded_rectangle([x + 16, y + 30, x + 240, y + 92], 10, fill=b if kind else (250, 250, 246)); w = WORDS[(i - 8) % 24]; text((x + 128, y + 61), w, min(48, 330 // len(w)), 'white' if kind and sum(b) < 600 else (30, 30, 34))
    for k in range(5): q = rnd.uniform(14, 26); u, v = x + rnd.uniform(70, 186), y + rnd.uniform(140, 210); d.ellipse([u - q, v - q, u + q, v + q], fill=tuple(int(t * rnd.uniform(.7, 1.15)) % 256 for t in rnd.choice(COLS)))
    d.rectangle([x, y, x + 5, y + 255], fill=tuple(int(v * .6) for v in a)); d.rectangle([x + 250, y, x + 255, y + 255], fill=tuple(int(v * .6) for v in a))

def sign(x, y, w, h, back, s, size, col='white'): d.rectangle([x, y, x + w - 1, y + h - 1], fill=back); text((x + w / 2, y + h / 2), s, size, col)
sign(0, 1024, 1024, 128, (34, 37, 40), 'ГОРЯЧИЙ ХЛЕБ', 104)
sign(1024, 1024, 1024, 128, (34, 37, 40), 'МОЛОКО', 104)
sign(0, 1152, 512, 128, (66, 152, 40), 'КАССА', 92)
sign(512, 1152, 512, 128, (34, 37, 40), 'ФРУКТЫ', 92)
sign(1024, 1152, 1024, 128, (24, 104, 62), 'Спасибо за покупку!', 80)
# the red poster
poster = Image.new('RGB', (1024, 640), (188, 22, 38)); c = ImageDraw.Draw(poster)
for k in range(26): a = k * math.pi / 13; c.polygon([(512, 280), (512 + 900 * math.cos(a), 280 + 900 * math.sin(a)), (512 + 900 * math.cos(a + .12), 280 + 900 * math.sin(a + .12))], fill=(204, 32, 48))
im.paste(poster, (0, 1280))
d.ellipse([40, 1310, 170, 1440], outline='white', width=11); text((105, 1375), '5', 100); text((560, 1410), 'СКИДКИ НЕДЕЛИ', 88); text((512, 1620), '−36%', 270, (248, 208, 90)); text((512, 1830), 'НА ЛЮБИМЫЕ ПРОДУКТЫ', 62)
# round and oval signs
d.rectangle([1024, 1280, 1279, 1535], fill=(248, 206, 40)); text((1152, 1390), 'СКИДКА', 56, (40, 36, 30)); text((1152, 1450), 'дня', 44, (40, 36, 30))
d.rectangle([1280, 1280, 1535, 1535], fill=(222, 186, 134)); text((1408, 1360), 'ЕДА', 66, (90, 56, 26)); text((1408, 1430), 'С СОБОЙ', 48, (90, 56, 26))
d.rectangle([1536, 1280, 1791, 1535], fill=(250, 250, 248)); text((1664, 1390), '39', 150, (30, 30, 30)); text((1664, 1490), 'ЦЕНА НЕДЕЛИ', 28, (190, 30, 40))
# price labels for the edges of shelves: 16 on 2048 px
d.rectangle([0, 1920, 2047, 1983], fill=(196, 200, 204))
for k in range(16):
    x = k * 128 + 22; red = k % 5 == 2; d.rectangle([x, 1924, x + 84, 1980], fill=(250, 214, 50) if red else (250, 250, 250)); text((x + 42, 1952), str(rnd.choice([39, 49, 59, 79, 89, 99, 129, 159, 199])), 40, (30, 30, 30))
im.save(OUT + 'shop.png')

# The floor, 1.2 m: white tiles with grey slanted stripes, every second tile is a mirror image.
F = 1024; fl = Image.new('RGB', (F, F), (206, 204, 198)); t = F // 4
for i in range(4):
    for j in range(4):
        cell = Image.new('RGB', (t * 4, t * 4), (208, 206, 200)); c = ImageDraw.Draw(cell); n = t * 4
        for k in range(-4, 5):
            a = k * n / 2.0; c.polygon([(a, 0), (a + n / 4, 0), (a + n / 4 + n * .9, n), (a + n * .9, n)], fill=(104, 106, 106))
        if (i + j) % 2: cell = cell.transpose(Image.FLIP_LEFT_RIGHT)
        cell = cell.resize((t, t), Image.LANCZOS); fl.paste(cell, (i * t, j * t))
g = ImageDraw.Draw(fl)
for k in range(5): g.line([(k * t, 0), (k * t, F)], fill=(150, 148, 143), width=4); g.line([(0, k * t), (F, k * t)], fill=(150, 148, 143), width=4)
fl.save(OUT + 'shop_floor.png')

# A red line on the floor with soft clear edges. A bare thin strip would flicker from afar.
ln = Image.new('RGBA', (64, 256), (178, 34, 28, 0)); ImageDraw.Draw(ln).rectangle([0, 112, 63, 143], fill=(178, 34, 28, 255)); ln.save(OUT + 'shop_line.png')
