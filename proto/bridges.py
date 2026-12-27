"""What holds the bridges: cables and pylons, trusses, arches. The kind of a bridge, its outline and its pylons come from
OpenStreetMap (bridge:structure, man_made=bridge, bridge:support=pylon, height), the rest follows from the length and the width.

build() returns parts: {'kind', 'at': the place that decides the tile, 'quads': [4 points [x, height, y]]} and bodies:
{'poly', 'fill': the deck between the roads, 'free': where the usual columns are not needed, 'y'}.
"""
import math
import numpy as np
import shapely
import shapely.ops
from shapely.geometry import LineString, Point, Polygon
from shapely.ops import unary_union

KINDS = {'cable-stayed': 'stayed', 'suspension': 'hung', 'truss': 'truss', 'arch': 'arch'}
REACH = 1.88                                      # how far the cables go from a pylon, in its heights over the deck

def bar(a, b, r0, r1=None, sides=4, across=None, r2=None):
    """Sides of a straight bar as quads. With `across` it is a box: r0 (r1 at the end) across, r2 along."""
    a, b = np.array(a, float), np.array(b, float); r1 = r0 if r1 is None else r1; d = b - a; d /= max(np.linalg.norm(d), 1e-6)
    if across is not None:
        u = np.array([across[0], 0, across[1]], float); v = np.array([-across[1], 0, across[0]], float); k = r1 / r0
        c = [u * r0 + v * r2, -u * r0 + v * r2, -u * r0 - v * r2, u * r0 - v * r2]; e = [q * k for q in c]
    else:
        u = np.cross(d, [0, 0, 1.0] if abs(d[2]) < 0.9 else [1.0, 0, 0]); u /= np.linalg.norm(u); v = np.cross(d, u); t = [2 * math.pi * (i + 0.5) / sides for i in range(sides)]
        c = [(u * math.cos(q) + v * math.sin(q)) * r0 for q in t]; e = [(u * math.cos(q) + v * math.sin(q)) * r1 for q in t]
    out = [[a + c[i], a + c[(i + 1) % len(c)], b + e[(i + 1) % len(c)], b + e[i]] for i in range(len(c))]
    if len(c) == 4 and r1 > 0.3: out.append([b + q for q in e])
    mid = (a + b) / 2                             # all sides look outside
    for q in out:
        n = np.cross(q[1] - q[0], q[2] - q[0])
        if np.dot(n, sum(q) / 4 - mid) > 0: q.reverse()
    return out

class Body:
    """One bridge: its axis with the height and the half width at every station."""
    def __init__(self, kind, poly, decks, tags):
        self.kind, self.poly, self.decks, self.tags = kind, poly, decks, tags
        ref = max(decks, key=lambda d: d['l'].intersection(poly).length); l = ref['l']; s = np.arange(0, l.length, 4.0); p = shapely.get_coordinates(shapely.line_interpolate_point(l, s)); ok = shapely.contains_xy(poly.buffer(1), p[:, 0], p[:, 1])
        s, p = s[ok], p[ok]; self.good = len(s) > 5
        if not self.good: return
        t = np.gradient(p, axis=0); k = np.ones(9) / 9; t = np.stack([np.convolve(np.pad(t[:, i], 4, mode='edge'), k, 'valid') for i in (0, 1)], 1); t /= np.linalg.norm(t, axis=1)[:, None]; n = np.stack([-t[:, 1], t[:, 0]], 1)
        lo, hi = np.zeros(len(s)), np.zeros(len(s))
        for i in range(len(s)):
            g = LineString([p[i] - n[i] * 45, p[i] + n[i] * 45]).intersection(poly.buffer(0.1)); g = min(getattr(g, 'geoms', [g]), key=lambda q: q.distance(Point(p[i]))) if not g.is_empty else g
            o = [float(np.dot(np.array(q) - p[i], n[i])) for q in g.coords] if g.geom_type == 'LineString' and not g.is_empty else [-ref['hw'], ref['hw']]; lo[i], hi[i] = min(o), max(o)
        med = lambda v: np.median(np.stack([np.pad(v, 4, mode='edge')[j:j + len(v)] for j in range(9)]), 0)
        lo, hi = med(lo), med(hi); c = p + n * ((lo + hi) / 2)[:, None]; self.half = (hi - lo) / 2; self.c, self.n, self.t = c, n, t
        self.s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(c, axis=0).T))]); self.L = float(self.s[-1]); self.line = LineString(c)
        near_ = lambda q: max((float(np.interp(d['l'].project(q), d['s'], d['top'])) for d in decks if d['l'].distance(q) < d['hw'] + 25), default=None)
        y = [near_(Point(q)) for q in c]; good = [i for i, v in enumerate(y) if v is not None]; self.y = np.interp(np.arange(len(y)), good, [y[i] for i in good]) if good else np.zeros(len(y))
    def at(self, s, off=0.0, up=0.0):
        """A point of the bridge: along the axis, to the left of it, over the deck."""
        f = lambda v: float(np.interp(s, self.s, v)); return np.array([f(self.c[:, 0]) + f(self.n[:, 0]) * off, f(self.y) + up, f(self.c[:, 1]) + f(self.n[:, 1]) * off])
    def side(self, s): n = np.array([np.interp(s, self.s, self.n[:, i]) for i in (0, 1)]); return n / np.linalg.norm(n)
    def wide(self, s): return float(np.interp(s, self.s, self.half))
    def lanes(self, s, kind=None):
        """Strips of the decks across the bridge: from, to, is it a road."""
        a, b = self.at(s, -50), self.at(s, 50); l = LineString([(a[0], a[2]), (b[0], b[2])]); out = []
        for d in self.decks:
            g = l.intersection(d['l'])
            for q in getattr(g, 'geoms', [g]):
                if q.geom_type == 'Point' and not q.is_empty: o = l.project(q) - 50; w = d['hw'] + (0.4 if d['car'] else 0.05); out.append((o - w, o + w, d['car']))
        return sorted(out)

def stayed(b, pylons, ground, parts, free):
    pyl = [(b.line.project(Point(p.centroid)), p, h) for p, h in pylons if p.distance(b.poly) < 25]
    main = b.L * (0.5 if len(pyl) else 0.55)
    if not pyl:                                   # not on the map: one in the middle of a short bridge, two on a long one
        pyl = [(b.L * q, None, 0) for q in ((0.5,) if b.L < 220 else (0.24, 0.76))]
    pyl.sort(key=lambda q: q[0])
    for i, (s, shape, height) in enumerate(pyl):
        p = b.at(s); g = ground(p[0], p[2]); left = s - 6 if i == 0 else (s - pyl[i - 1][0]) / 2 - 4; right = b.L - s - 6 if i == len(pyl) - 1 else (pyl[i + 1][0] - s) / 2 - 4
        over = max(height - (p[1] - g), 10) if height else min(max(max(left, right) / REACH, 14), 160); top = p[1] + over; lanes = b.lanes(s); roads = [q for q in lanes if q[2]]; u = b.side(s)
        gap_ = (max([q[1] for q in roads if q[0] + q[1] < 0], default=-b.wide(s)), min([q[0] for q in roads if q[0] + q[1] >= 0], default=b.wide(s)))
        off = float(np.dot([shape.centroid.x - p[0], shape.centroid.y - p[2]], u)) if shape is not None and shape.geom_type != 'LineString' else sum(gap_) / 2
        middle = gap_[1] - gap_[0] > 2.4 and len(roads) > 1 and gap_[0] < off < gap_[1]
        if middle:                                # one needle between the roads
            room = min(off - gap_[0], gap_[1] - off) - 0.15; r = min(max(over * 0.034, 0.9), 7); foot = b.at(s, off); rails = any(q[0] < off + r and q[1] > off - r for q in lanes if not q[2]); fork = p[1] + over * 0.42; q3 = lambda o, y: (foot[0] + u[0] * o, y, foot[2] + u[1] * o)
            if rails and room > 2.5:              # rails go through it, so it stands on two legs
                w = min(room * 0.18, 1.6)
                for sign in (1, -1):
                    parts.append(('concrete', q3(0, g), bar(q3(sign * (room - w), g - 2), q3(sign * (room - w), p[1] + 6), w, w, across=u, r2=w * 3)))
                    parts.append(('concrete', q3(0, g), bar(q3(sign * (room - w), p[1] + 6), q3(sign * w * 0.6, fork + 1), w, w, across=u, r2=w * 3)))
                r1 = w * 2.2; parts.append(('concrete', q3(0, g), bar(q3(0, fork - 3), q3(0, top), r1, 0.55, 14)))
            else: r1 = min(r, room); parts.append(('concrete', q3(0, g), bar(q3(0, g - 2), q3(0, p[1] - 1), max(r, r1), r1, 14))); parts.append(('concrete', q3(0, g), bar(q3(0, p[1] - 1), q3(0, top), r1, 0.55, 14)))
        else:                                     # two columns outside of the roads, tied together
            r = min(max(over * 0.03, 0.8), 2.6); w = b.wide(s) + r + 0.5; lean = 0.75 if over > 45 else 1.0
            for sign in (1, -1): f, m = b.at(s, sign * w), b.at(s, sign * w * lean, over); f[1] = g - 2; parts.append(('concrete', tuple(p), bar(f, m, r * 1.2, r * 0.7, across=u, r2=r * 1.4)))
            for h in (-1.6, over * 0.55, over * 0.96): e = w * (1 - (1 - lean) * max(h, 0) / over); parts.append(('concrete', tuple(p), bar(b.at(s, -e, h), b.at(s, e, h), r * 0.6)))
        for sign, reach in ((-1, left), (1, right)):
            reach = min(reach, over * REACH); count = min(max(round(reach / 18), 3), 22); first = min(reach * 0.12, 22)
            for k in range(count):
                x = s + sign * (first + (reach - first) * (k + 1) / count); h = over * (0.52 + 0.45 * (k + 1) / count)
                for plane in (-1, 1):
                    if middle:
                        ls = [q for q in b.lanes(x) if q[2]]; o = max([q[1] for q in ls if q[0] + q[1] < off * 2], default=off - 1) + 0.25 if plane < 0 else min([q[0] for q in ls if q[0] + q[1] >= off * 2], default=off + 1) - 0.25
                        end = b.at(s, off); end[1] = p[1] + h
                    else: o = plane * (b.wide(x) + 0.2); end = b.at(s, plane * w * (1 - (1 - lean) * h / over), h)
                    a = b.at(x, o, -0.4); parts.append(('cable', tuple(a), bar(a, end, 0.14 if over > 40 else 0.08), bar(a, end, 0.4 if over > 40 else 0.2, sides=3)))
            free.append((s - reach if sign < 0 else s, s if sign < 0 else s + reach))

def hung(b, pylons, ground, parts, free):
    s = sorted(b.line.project(Point(p.centroid)) for p, _ in pylons if p.distance(b.poly) < 25); s = [s[0], s[-1]] if len(s) > 1 else [b.L * 0.2, b.L * 0.8]; main = s[1] - s[0]; high = max(main / 9, 4) + 2; r = min(max(high * 0.045, 0.35), 2.4)
    for x in s:
        p = b.at(x); g = ground(p[0], p[2]); w = b.wide(x) + r + 0.3; u = b.side(x)
        for sign in (1, -1): f, m = b.at(x, sign * w), b.at(x, sign * w, high); f[1] = g - 2; parts.append(('concrete', tuple(p), bar(f, m, r, r * 0.8, across=u, r2=r * 1.3)))
        for h in (-1.4, high * 0.95): parts.append(('concrete', tuple(p), bar(b.at(x, -w, h), b.at(x, w, h), r * 0.7)))
    def rope(x):
        if x < s[0]: return high * x / s[0]
        if x > s[1]: return high * (b.L - x) / max(b.L - s[1], 1)
        return 2 + (high - 2) * ((x - (s[0] + s[1]) / 2) / (main / 2)) ** 2
    st = np.linspace(0, b.L, max(int(b.L / 9), 8) + 1)
    for sign in (1, -1):
        q = [b.at(x, sign * (b.wide(x) + 0.4), rope(x)) for x in st]
        for a, e, x in zip(q, q[1:], st): parts.append(('cable', tuple(a), bar(a, e, 0.22)))
        for x, a in zip(st, q):
            if rope(x) > 1.2: parts.append(('cable', tuple(a), bar(b.at(x, sign * (b.wide(x) + 0.4), -0.4), a, 0.06)))
    free.append((0, b.L))

def supports(b, places, ground, parts, blocked):
    for x in places:
        p = b.at(x); g = ground(p[0], p[2])
        if p[1] - g < 3: continue
        w = b.wide(x); r = min(max(w * 0.13, 0.7), 1.8)
        for o in (-0.6, 0.6) if w > 3 else (0,):
            f, m = b.at(x, o * w), b.at(x, o * w, -1.8); f[1] = ground(f[0], f[2]) - 1
            if not blocked(f[0], f[2]): parts.append(('concrete', tuple(p), bar(f, m, r, sides=10)))
        parts.append(('concrete', tuple(p), bar(b.at(x, -w * 0.85, -1.4), b.at(x, w * 0.85, -1.4), 0.7)))

def truss(b, ground, parts, free, blocked):
    n = max(1, round(b.L / 80)); span = b.L / n; h = min(max(span / 9, 5.6), 10); m = max(2, round(span / (h * 1.05))); step = span / m; thick = 0.3 if span > 40 else 0.18
    for i in range(n):
        x0 = i * span
        for sign in (1, -1):
            low = [b.at(x0 + k * step, sign * (b.wide(x0 + k * step) + thick)) for k in range(m + 1)]; up = [b.at(x0 + k * step, sign * (b.wide(x0 + k * step) + thick), h) for k in range(m + 1)]
            for k in range(m): parts.append(('steel', tuple(low[k]), bar(low[k], low[k + 1], thick)))
            for k in range(1, m - 1): parts.append(('steel', tuple(low[k]), bar(up[k], up[k + 1], thick)))
            for k in range(1, m): parts.append(('steel', tuple(low[k]), bar(low[k], up[k], thick * 0.6)))
            for k in range(m): a, e = (low[k], up[k + 1]) if k < m / 2 and k < m - 1 else (up[k], low[k + 1]); parts.append(('steel', tuple(low[k]), bar(a, e, thick * (1 if k in (0, m - 1) else 0.7))))
        for k in range(1, m): x = x0 + k * step; w = b.wide(x) + thick; parts.append(('steel', tuple(b.at(x)), bar(b.at(x, -w, h), b.at(x, w, h), thick * 0.7)))
    supports(b, [i * span for i in range(1, n)], ground, parts, blocked); free.append((0, b.L))

def arch(b, ground, parts, free, blocked):
    n = max(1, round(b.L / 130)); span = b.L / n
    for i in range(n):
        x0 = i * span; m = b.at(x0 + span / 2); room = m[1] - ground(m[0], m[2]); below = room > span * 0.16 or span < 28
        k_ = max(6, round(span / 7)); st = np.linspace(0, 1, k_ + 1); rib = min(max(span * 0.011, 0.35), 1.3); curve = 4 * st * (1 - st)
        rise = min(room - 1.6, span * 0.4) if below else max(span / 5.5, 7)
        if below and rise < 1: continue
        for sign in (1, -1):
            o = lambda x: sign * (b.wide(x) - rib if below else b.wide(x) + rib)
            q = [b.at(x0 + t * span, o(x0 + t * span), (-1.3 - rise if below else 0) + c * rise) for t, c in zip(st, curve)]
            for a, e in zip(q, q[1:]): parts.append(('concrete' if below else 'steel', tuple(a), bar(a, e, rib)))
            for t, a in list(zip(st, q))[1:-1]:
                d = b.at(x0 + t * span, o(x0 + t * span), -0.6)
                if abs(d[1] - a[1]) > 0.8: parts.append(('concrete', tuple(d), bar(a, d, rib * 0.6)) if below else ('cable', tuple(d), bar(d, a, 0.09)))
        for t, c in zip(st, curve):
            if not below and c * rise > 6.5: x = x0 + t * span; w = b.wide(x); parts.append(('steel', tuple(b.at(x)), bar(b.at(x, -w, c * rise), b.at(x, w, c * rise), rib * 0.6)))
    supports(b, [i * span for i in range(1, n)], ground, parts, blocked); free.append((0, b.L))

def build(elements, loc, area_of, decks, ground, blocked):
    """decks: [{'l', 'hw', 's', 'top', 'car', 't'}]. ground(x, y) -> height, blocked(x, y) -> no column here."""
    meters = lambda t: float(''.join(c for c in str(t.get('height', '')).split()[0] if c in '0123456789.') or 0) if str(t.get('height', '')).strip() else 0
    pylons, outlines = [], []
    for e in elements:
        t = e.get('tags') or {}
        if t.get('bridge:support') == 'pylon' or 'pylon' in t.get('tower:type', '') or 'suspension' in t.get('tower:type', '') and t.get('man_made') == 'tower':
            p = Point(loc(e)) if e['type'] == 'node' else area_of(e) if e['type'] == 'way' else Polygon()
            if not p.is_empty: pylons.append((p, meters(t)))
        elif t.get('man_made') == 'bridge' and e['type'] in ('way', 'relation'):
            p = area_of(e)
            if not p.is_empty and p.area > 60: outlines.append((max(getattr(p, 'geoms', [p]), key=lambda q: q.area), t))
    bodies, parts, used = [], [], set()
    kind_of = lambda d: KINDS.get(d['t'].get('bridge:structure', ''))
    for p, t in outlines:
        big = p.buffer(1.5); shapely.prepare(big); inside = [d for d in decks if d['l'].intersects(big) and d['l'].intersection(big).length > min(0.6 * d['l'].length, 0.5 * p.length / 2)]
        if not inside: continue
        votes = {}
        for d in inside: votes[kind_of(d)] = votes.get(kind_of(d), 0) + d['l'].length      # the roads know better than the outline
        votes.pop(None, 0); kind = max(votes, key=votes.get) if votes else KINDS.get(t.get('bridge:structure', '')); used |= {id(d) for d in inside}
        if len({d['l'].coords[0] for d in inside}): bodies.append(Body(kind, p, inside, t)); bodies[-1].outline = True
    rest = [d for d in decks if id(d) not in used and kind_of(d)]
    while rest:                                   # without an outline: ways of one kind that touch each other
        group = [rest.pop()]; grew = True; zone = lambda d: d['l'].buffer(d['hw'] + 2.5)
        while grew:
            z = unary_union([zone(d) for d in group]); more = [d for d in rest if kind_of(d) == kind_of(group[0]) and zone(d).intersects(z)]; grew = bool(more); group += more; rest = [d for d in rest if not any(d is q for q in more)]
        p = unary_union([d['l'].buffer(d['hw'] + 0.4, cap_style='flat') for d in group]).buffer(3).buffer(-3); p = max(getattr(p, 'geoms', [p]), key=lambda q: q.area); same = any(b.outline and b.kind == kind_of(group[0]) and b.poly.distance(p) < 12 for b in bodies); bodies.append(Body(None if same else kind_of(group[0]), p, group, group[0]['t'])); bodies[-1].outline = False      # the ramps of a bridge do not get pylons of their own
    def level(b):                                 # all its roads are at one height, side by side
        for d in b.decks:
            for q, y in zip(d['l'].coords, d['top']):
                if b.poly.contains(Point(q)) and abs(float(np.interp(b.line.project(Point(q)), b.s, b.y)) - y) > 1.2: return False
        return True
    out = []
    for b in bodies:
        if not b.good: continue
        free = []; before = len(parts)
        if b.kind and b.L > 12:
            if b.kind == 'stayed': stayed(b, pylons, ground, parts, free)
            elif b.kind == 'hung': hung(b, pylons, ground, parts, free)
            elif b.kind == 'truss': truss(b, ground, parts, free, blocked)
            else: arch(b, ground, parts, free, blocked)
        zone = unary_union([shapely.ops.substring(b.line, max(a, 0), min(e, b.L)).buffer(float(b.half.max()) + 2, cap_style='flat') for a, e in free if e - a > 1]) if free else Polygon()
        fill = b.poly.difference(unary_union([d['l'].buffer(d['hw'] + (0.4 if d['car'] else 0.05), cap_style='flat') for d in b.decks])).buffer(-0.15).buffer(0.15) if b.outline and level(b) else Polygon()
        out.append({'poly': b.poly, 'fill': fill, 'free': zone, 'line': b.line, 's': b.s, 'y': b.y, 'kind': b.kind, 'name': b.tags.get('name', ''), 'parts': len(parts) - before, 'L': b.L})
    return [{'kind': q[0], 'at': (float(q[1][0]), float(q[1][2])), 'quads': q[2], 'far': q[-1]} for q in parts], out      # far: thin things are thicker from far away, or they fall into dots
