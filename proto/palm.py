"""The leaf of a palm for hot cities: game/tex/palm.png. The stem goes along the picture. Run: python proto/palm.py"""
import math, os, random
from PIL import Image, ImageDraw
K, W, H = 3, 512, 192; r = random.Random(8); im = Image.new('RGBA', (W * K, H * K), (92, 116, 52, 0)); d = ImageDraw.Draw(im); mid = H / 2
for i in range(74):
    t = i / 73; x = 14 + t * (W - 60)
    for s in (-1, 1):
        long = (88 * math.sin(math.pi * min(1, t * 0.86 + 0.13)) ** 0.7 + 6) * r.uniform(0.86, 1.04); a = math.radians(58 - 34 * t + r.uniform(-5, 5)); g = r.uniform(0.75, 1.15)
        e = (x + math.cos(a) * long, mid + s * math.sin(a) * long); n = (-math.sin(a) * 2.4, math.cos(a) * 2.4 * s)
        d.polygon([(v[0] * K, v[1] * K) for v in ((x - n[0], mid - n[1]), ((x + e[0]) / 2 - n[0], (mid + e[1]) / 2 - n[1]), e, ((x + e[0]) / 2 + n[0], (mid + e[1]) / 2 + n[1]), (x + n[0], mid + n[1]))], fill=(int(88 * g), int(116 * g), int(50 * g), 255))
d.polygon([(0, (mid - 4) * K), ((W - 24) * K, mid * K), (0, (mid + 4) * K)], fill=(150, 146, 84, 255))
im.resize((W, H), Image.LANCZOS).save(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'game', 'tex', 'palm.png'))
