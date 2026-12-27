"""The pictures for bus stops: game/tex/stop.png and stop_en.png in English, four columns: the sign of a bus, the sign of a tram, a map of routes, a poster. Run: python proto/stops.py"""
import os, random
from PIL import Image, ImageDraw, ImageFont
OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'tex', '')
FONT = next(f for f in ('/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf', '/usr/share/fonts/truetype/liberation/LiberationSans-Bold.ttf', '/System/Library/Fonts/Supplemental/Arial Bold.ttf') if os.path.exists(f))
K = 4; font = lambda s: ImageFont.truetype(FONT, s * K)
for file, routes, one, two in (('stop.png', 'МАРШРУТЫ', 'ГУЛЯЙТЕ', 'ПЕШКОМ'), ('stop_en.png', 'ROUTES', 'TAKE', 'A WALK')):
    rnd = random.Random(4); im = Image.new('RGB', (1024 * K, 512 * K), (20, 70, 165)); d = ImageDraw.Draw(im)
    def R(x0, y0, x1, y1, col, r=0): d.rounded_rectangle([v * K for v in (x0, y0, x1, y1)], r * K, fill=col)
    BLACK, WHITE, BLUE = (16, 16, 18), (238, 238, 236), (20, 70, 165)
    for n in (0, 1):                                  # signs, 256 x 384 each
        o = n * 256; R(o, 0, o + 255, 383, WHITE); R(o + 6, 6, o + 249, 377, BLUE, 14); R(o + 34, 62, o + 221, 322, WHITE, 6)
        if n == 0:                                    # a bus from its side
            R(o + 48, 138, o + 207, 232, BLACK, 10)
            for k in range(4): R(o + 58 + k * 37, 150, o + 87 + k * 37, 182, WHITE, 3)
            for x in (84, 172): d.ellipse([(o + x - 19) * K, 213 * K, (o + x + 19) * K, 251 * K], fill=WHITE); d.ellipse([(o + x - 15) * K, 217 * K, (o + x + 15) * K, 247 * K], fill=BLACK)
        else:                                         # a tram from its front
            R(o + 78, 128, o + 177, 262, BLACK, 14); R(o + 90, 158, o + 165, 204, WHITE, 5); R(o + 100, 138, o + 155, 150, WHITE, 3)
            for x in (97, 158): d.ellipse([(o + x - 8) * K, 226 * K, (o + x + 8) * K, 242 * K], fill=WHITE)
            d.line([(o + 127) * K, 128 * K, (o + 102) * K, 104 * K, (o + 127) * K, 84 * K, (o + 152) * K, 104 * K, (o + 127) * K, 128 * K], fill=BLACK, width=6 * K); R(o + 62, 272, o + 193, 279, BLACK)
    R(512, 0, 767, 383, (232, 232, 226)); R(512, 0, 767, 42, BLUE); d.text((640 * K, 21 * K), routes, font=font(24), fill=WHITE, anchor='mm')
    for k, col in enumerate(((200, 40, 40), (30, 130, 60), (30, 90, 190), (220, 140, 20), (130, 60, 150))):
        x, y = 526, 74 + k * 36; p = [(x * K, y * K)]
        while x < 750: x += rnd.randint(18, 46); y = min(236, max(56, y + rnd.choice((-24, 0, 0, 24)))); p.append((min(x, 754) * K, y * K))
        d.line(p, fill=col, width=5 * K, joint='curve')
        for q in p: d.ellipse([q[0] - 5 * K, q[1] - 5 * K, q[0] + 5 * K, q[1] + 5 * K], fill=WHITE, outline=col, width=2 * K)
    for r in range(9):
        for c in range(7): d.text(((526 + c * 34) * K, (258 + r * 13) * K), '%02d:%02d' % (5 + r * 2 + c // 4, (c * 17 + r * 7) % 60), font=font(9), fill=(50, 50, 55))
    R(768, 0, 1023, 511, (28, 92, 96))                # a poster of nobody: hills, a sun and a line of text
    d.ellipse([850 * K, 90 * K, 960 * K, 200 * K], fill=(246, 196, 84))
    for y, col in ((250, (60, 140, 120)), (310, (38, 112, 92)), (370, (22, 78, 70))): d.polygon([(768 * K, 511 * K)] + [((768 + i * 32) * K, (y + rnd.randint(-22, 22)) * K) for i in range(9)] + [(1023 * K, 511 * K)], fill=col)
    d.text((896 * K, 432 * K), one, font=font(34), fill=WHITE, anchor='mm'); d.text((896 * K, 468 * K), two, font=font(34), fill=WHITE, anchor='mm')
    im.resize((1024, 512), Image.LANCZOS).save(OUT + file)
