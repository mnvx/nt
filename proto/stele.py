"""Pictures for the stele in Venyukovo, by the photo on the page of the museum: the letters (stele.png) and the order (order.png).
Run: python proto/stele.py"""
import math, os
from PIL import Image, ImageDraw, ImageFont
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'tex', '')
FONT = next(f for f in ('/usr/share/fonts/truetype/liberation/LiberationSansNarrow-Bold.ttf', '/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/System/Library/Fonts/Supplemental/Arial Narrow Bold.ttf') if os.path.exists(f))
K = 2                                          # drawn twice as big

# 3.7 x 3.2 m of the shield
W, H = 1024 * K, 886 * K; im = Image.new('RGBA', (W, H), (150, 118, 70, 0)); d = ImageDraw.Draw(im)
for text, y, high, wide in (('ПОДВИГ', .03, .2, .74), ('СОВЕТСКОГО', .29, .14, .86), ('НАРОДА', .5, .14, .56), ('БЕССМЕРТЕН', .71, .22, .94)):
    f = ImageFont.truetype(FONT, 400); x = 0; parts = []
    for ch in text: b = f.getbbox(ch); parts.append((ch, b)); x += b[2] - b[0] + 46
    line = Image.new('L', (x, 400), 0); q = ImageDraw.Draw(line); x = 0; cap = f.getbbox('Н')
    for ch, b in parts: q.text((x - b[0], -cap[1]), ch, fill=255, font=f, stroke_width=5); x += b[2] - b[0] + 46
    line = line.crop((0, 0, x - 40, cap[3] - cap[1] + 34)).resize((int(W * wide), int(H * high)), Image.LANCZOS)
    im.paste(Image.new('RGBA', line.size, (150, 118, 70, 255)), (int(W * (1 - wide) / 2), int(H * y)), line)
im.resize((W // K, H // K), Image.LANCZOS).save(OUT + 'stele.png')

# The order of the Patriotic War: golden rays, a red star, a white ring, a hammer and a sickle.
N = 512 * K; im = Image.new('RGBA', (N, N), (120, 90, 40, 0)); d = ImageDraw.Draw(im); c = N / 2
star = lambda n, r0, r1, turn=0.0: [(c + (r0 if i % 2 == 0 else r1) * c * math.sin(math.pi * i / n + turn), c - (r0 if i % 2 == 0 else r1) * c * math.cos(math.pi * i / n + turn)) for i in range(2 * n)]
disc = lambda r, col: d.ellipse([c - r * c, c - r * c, c + r * c, c + r * c], fill=col)
d.polygon(star(5, .93, .5, math.pi / 5), fill=(172, 132, 56, 255))
for i in range(60):
    a = math.pi * i / 30; d.line([(c, c), (c + .88 * c * math.sin(a), c - .88 * c * math.cos(a))], fill=(128, 94, 38, 255) if i % 2 else (190, 150, 70, 255), width=5 * K) if (i % 12) in (4, 5, 6, 7, 8) else None
d.polygon(star(5, .97, .4), fill=(96, 20, 20, 255)); d.polygon(star(5, .91, .375), fill=(158, 26, 28, 255))
disc(.4, (150, 112, 48, 255)); disc(.37, (226, 222, 210, 255)); disc(.26, (150, 112, 48, 255)); disc(.24, (150, 24, 26, 255))
d.arc([c - .15 * c, c - .15 * c, c + .15 * c, c + .15 * c], -100, 130, fill=(196, 156, 76, 255), width=int(.045 * c)); d.line([(c - .13 * c, c + .14 * c), (c + .07 * c, c - .07 * c)], fill=(196, 156, 76, 255), width=int(.05 * c)); d.line([(c - .01 * c, c - .13 * c), (c + .12 * c, c)], fill=(196, 156, 76, 255), width=int(.06 * c))
im.resize((N // K, N // K), Image.LANCZOS).save(OUT + 'order.png')
