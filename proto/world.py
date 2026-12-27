"""Prototype of the city generator for the whole map: open data and corrections -> game/data/<city>.

Run proto/fetch.py first. The Go tool `citygen` may replace both later.
World axes in the output: X east, Y up, Z south, meters from the center of the city in game/cities/<city>.json.
Usage: world.py [--city name] [--only ix,iy;ix,iy] [--radius m]
"""
from collections import defaultdict
import heapq, json, math, os, random, re, shutil, struct, sys, time, zlib
from multiprocessing import get_all_start_methods, get_context
import numpy as np
import shapely
from PIL import Image, ImageDraw
from shapely import affinity
from shapely.geometry import LineString, Point, Polygon, box
from shapely.geometry.polygon import orient
from shapely.ops import polygonize, unary_union
from shapely.strtree import STRtree
import bridges
from city import CACHE as C, CITY, DATA, FIX as fix, LAT as LAT0, LON as LON0, ROOT, SPEC, arg

T0 = time.time()
OUT = DATA + '/tiles'
RADIUS = float(arg('--radius', SPEC['radius']))
KX, KY = 111320 * math.cos(math.radians(LAT0)), 111132
CELL, TILE, HALF, CURB = 4, 200, 5200, 0.15
SUB = TILE * 2                                    # raster cells of 0.5 m per tile
say = lambda *a: __name__ == '__main__' and print('%5.1f s' % (time.time() - T0), *a, flush=True)
loc = lambda q: ((q['lon'] - LON0) * KX, (q['lat'] - LAT0) * KY)
load = lambda k: json.load(open(f'{C}/osm5_{k}.json'))['elements']
STYLE = SPEC.get('style', 'soviet'); MODERN = STYLE != 'soviet'; DESERT = STYLE == 'desert'; NEW = 'style' in SPEC       # NEW: made by proto/newcity.py
HAND = -1 if SPEC.get('left') else 1              # the side of the road where cars drive
TOWN = fix.get('town', False)                     # a small town, see its corrections
S = fix.get('px_to_m')                             # the scale of a picture where the author marked places
px = lambda q: (S['x0'] + q[0] * S['scale'], S['y0'] - q[1] * S['scale'])

def polys(g):
    if g.is_empty: return []
    return [p for p in getattr(g, 'geoms', [g]) if p.geom_type == 'Polygon' and p.area > 1e-4]

def area_of(e):
    """Polygon of a closed way or of a multipolygon relation."""
    if e['type'] == 'way':
        c = [loc(q) for q in e['geometry'] if q]
        return shapely.make_valid(Polygon(c)) if len(c) > 3 and c[0] == c[-1] else Polygon()
    r = {'outer': [], 'inner': []}
    for m in e.get('members', []):
        if m['type'] == 'way' and 'geometry' in m and m.get('role') in r:
            c = [loc(q) for q in m['geometry'] if q]
            if len(c) > 1: r[m['role']].append(LineString(c))
    o, i = [unary_union(list(polygonize(unary_union(r[k])))) if r[k] else Polygon() for k in ('outer', 'inner')]
    return o.difference(i)

# --- Read the map -----------------------------------------------------------
roads = [e for e in load('roads') if len([q for q in e['geometry'] if q]) > 1 and e.get('tags', {}).get('area') != 'yes']
STREETS = {'motorway': 14, 'trunk': 13, 'primary': 13, 'secondary': 12, 'tertiary': 9.2, 'residential': 7, 'unclassified': 7, 'living_street': 6,
           'motorway_link': 6.5, 'trunk_link': 6.5, 'primary_link': 6, 'secondary_link': 6, 'tertiary_link': 6}
def width(t):
    h = t['highway']
    if h == 'service': return 4.5 if t.get('service') == 'driveway' else 5.8
    try: n = int(t.get('lanes', 0))
    except ValueError: n = 0
    w = STREETS[h]
    if n: w = max(n * 3.6 + 1.0, 5.5)
    elif t.get('oneway') == 'yes' and h in ('primary', 'secondary', 'tertiary'): w *= 0.75
    return max(w, 9.2) if h == 'tertiary' and t.get('oneway') != 'yes' else w
PAVES = {'soil': 'dirt ground earth mud grass sand soil unpaved', 'gravel': 'gravel fine_gravel compacted pebblestone', 'slabs': 'concrete concrete:plates concrete:lanes concrete:tiles', 'sett': 'sett cobblestone cobblestone:flattened unhewn_cobblestone paving_stones'}
def pave(t):
    """What a road is made of: soil, gravel, slabs, sett, or '' for asphalt."""
    s = t.get('surface', '').split(';')[0].strip(); good = t.get('tracktype') in ('grade1', 'grade2'); k = next((k for k, v in PAVES.items() if s in v.split()), '')
    if s == 'unpaved' and good or not s and t['highway'] == 'track' and good: return 'gravel'
    if not s and t['highway'] == 'track': return 'soil'
    return '' if k in ('soil', 'gravel') and t['highway'].split('_')[0] in ('motorway', 'trunk', 'primary', 'secondary') else k
ARCHES = {i for s in fix.get('series', {}).values() for i in s['arches']}     # passages through houses
W = []                                            # all ways: tags, line, half width, class
for e in roads:
    t = e['tags']; h = t['highway']; l = LineString([loc(q) for q in e['geometry'] if q])
    under = e['id'] not in ARCHES and t.get('tunnel') in ('yes', 'culvert') or t.get('covered') == 'yes' and h != 'service' or t.get('indoor') == 'yes'
    if under or h in ('construction', 'proposed', 'corridor', 'elevator', 'platform', 'raceway', 'bus_stop', 'razed', 'abandoned'): continue
    if h in STREETS or h == 'service': k = 'car'
    elif h in ('footway', 'cycleway', 'pedestrian'): k = 'foot'
    elif h == 'steps': k = 'foot'
    elif h in ('path', 'track', 'bridleway'): k = 'dirt'
    else: continue
    W.append({'id': e['id'], 't': t, 'l': l, 'k': k, 'pave': pave(t) if k == 'car' or h == 'track' else '', 'hw': width(t) / 2 if k == 'car' else 1.6 if h == 'track' else {'foot': 1.15, 'dirt': 0.8}[k], 'n': e.get('nodes'),
              'bridge': t.get('bridge', 'no') not in ('no', '') , 'layer': int(t.get('layer', 1 if t.get('bridge') else 0)) if str(t.get('layer', 0)).lstrip('-').isdigit() else 0})
B, ent = [], []
for e in load('buildings'):
    if e['type'] == 'node': ent.append(Point(loc(e))); continue
    if e['tags'].get('building') in ('roof', 'no', 'construction', 'ruins') or e['tags'].get('location') == 'underground': continue
    for p in polys(area_of(e)):
        if p.area > 8: B.append({'id': e['id'], 't': e['tags'], 'p': p, 'corners': [loc(q) for q in e['geometry']][:-1] if e['type'] == 'way' else None})
for e in fix.get('extra_buildings', []):           # houses that OSM does not have: a line on the map, then [along, to the left of it] in meters
    a, z = np.array(e['line'], float); u = (z - a) / np.linalg.norm(z - a); c = [tuple(a + u * q[0] + np.array([-u[1], u[0]]) * q[1]) for q in e['shape']]
    B.append({'id': e['id'], 't': {'building': 'yes'}, 'p': orient(Polygon(c), 1.0), 'corners': c, 'extra': e})
RAVINE = {r['river']: r for r in fix.get('ravines', [])}
def meters(t, *keys):
    for k in keys:
        m = re.match(r"\s*(\d+(?:[.,]\d+)?)\s*(ft|')?", str(t.get(k, '')))
        if m: return float(m[1].replace(',', '.')) * (0.3048 if m[2] else 1)
    return 0.0
if NEW:                                           # towers of several parts: every part has its own outline, bottom and top
    whole = STRtree([b['p'] for b in B])
    for e in load('extra'):
        t = e.get('tags', {})
        if 'building:part' not in t: continue
        for p in polys(area_of(e)):
            c = p.representative_point(); own_ = [k for k in whole.query(c, predicate='intersects')]
            low = meters(t, 'min_height') or meters(t, 'building:min_level') * 3.6; top_ = meters(t, 'height') or (meters(t, 'building:levels') * 3.6)
            if p.area > 4 and own_: B[min(own_, key=lambda k: B[k]['p'].area)].setdefault('parts', []).append({'p': p, 'low': low, 'top': top_, 't': t})
    for b in B:
        if 'parts' not in b: continue
        g = unary_union([q['p'] for q in b['parts'] if q['low'] < 4]).intersection(b['p'])
        if g.area < 0.5 * b['p'].area: b['rest'] = True      # the parts only stand on the outline
        else: b['foot'] = g                                  # the rest of the outline is ground
wood, water, parks, play, pitch, barrier, streams, rails = [], [], [], [], [], [], [], []; tracks = []
barrier += [(f['kind'], LineString(f['line'])) for f in fix.get('fences', [])]
for e in load('areas'):
    t = e.get('tags', {})
    if t.get('barrier') in ('fence', 'wall') and e['type'] == 'way' and e['id'] not in fix.get('drop_fences', []): barrier.append((fix.get('fence_kinds', {}).get(str(e['id']), t['barrier']), LineString([loc(q) for q in e['geometry'] if q])))
    if t.get('waterway') and t.get('tunnel') in (None, 'no') and e['type'] == 'way': streams.append(LineString([loc(q) for q in e['geometry'] if q]).buffer(RAVINE[e['id']]['stream'] if e['id'] in RAVINE else 4 if t['waterway'] == 'river' else 1.2))
    if e['id'] in RAVINE: RAVINE[e['id']]['l'] = LineString([loc(q) for q in e['geometry'] if q])
    if t.get('railway') and t.get('tunnel') in (None, 'no') and e['type'] == 'way':
        l = LineString([loc(q) for q in e['geometry'] if q]); rails.append(l)
        tracks.append({'id': e['id'], 't': t, 'l': shapely.segmentize(l, 12.0), 'k': 'rail', 'hw': 1.9, 'tram': t['railway'] == 'tram', 'wood': 'service' in t, 'bridge': t.get('bridge', 'no') not in ('no', '')})
    dst = wood if t.get('natural') in ('wood', 'scrub') or t.get('landuse') == 'forest' else water if t.get('natural') == 'water' else parks if t.get('amenity') == 'parking' and t.get('parking') not in ('underground', 'multi-storey', 'rooftop') else play if t.get('leisure') in ('playground', 'fitness_station') else pitch if t.get('leisure') == 'pitch' else None
    if dst is not None: dst += polys(area_of(e))
SEA = []
def make_sea():
    """The coast is drawn so that the water is on its right."""
    coast = [LineString([loc(q) for q in e['geometry'] if q]) for e in load('extra') if e.get('tags', {}).get('natural') == 'coastline']
    if not coast: return
    frame = box(-HALF, -HALF, HALF, HALF); faces = list(polygonize(unary_union([l.intersection(frame) for l in coast] + [frame.exterior]))); votes = [0.0] * len(faces); st = STRtree(faces)
    for l in coast:
        c = list(l.coords)
        for a, z in zip(c, c[1:]):
            d = math.dist(a, z)
            if d < 0.5: continue
            for s in (1, -1):
                q = Point((a[0] + z[0]) / 2 + (z[1] - a[1]) / d * 0.2 * s, (a[1] + z[1]) / 2 - (z[0] - a[0]) / d * 0.2 * s)
                for k in st.query(q, predicate='intersects'): votes[k] += d * s
    sea = shapely.make_valid(unary_union([f for f, v in zip(faces, votes) if v > 0])); shapely.prepare(sea)
    for x in range(-HALF, HALF, 400):             # small pieces: one shape of the whole sea is slow to work with
        for y in range(-HALF, HALF, 400): SEA.extend(polys(box(x, y, x + 400, y + 400).intersection(sea)))
if NEW: make_sea()
say('ways', len(W), 'buildings', len(B), 'woods', len(wood), 'water', len(water), 'parking', len(parks))

# --- Terrain ----------------------------------------------------------------
Z = 14; NT = 2 ** Z * 256
def lon_px(lon): return (lon + 180) / 360 * NT
def lat_px(lat): r = np.radians(lat); return (1 - np.arcsinh(np.tan(r)) / math.pi) / 2 * NT
files = [tuple(map(int, f[:-4].split('_')[2:])) for f in os.listdir(C) if f.startswith(f'dem_{Z}_')]
tx0, ty0 = min(f[0] for f in files), min(f[1] for f in files); tx1, ty1 = max(f[0] for f in files), max(f[1] for f in files)
mos = np.zeros(((ty1 - ty0 + 1) * 256, (tx1 - tx0 + 1) * 256), np.float32)
for x, y in files:
    a = np.asarray(Image.open(f'{C}/dem_{Z}_{x}_{y}.png').convert('RGB')).astype(np.float32)
    mos[(y-ty0)*256:(y-ty0)*256+256, (x-tx0)*256:(x-tx0)*256+256] = a[..., 0] * 256 + a[..., 1] + a[..., 2] / 256 - 32768
for y, x in zip(*np.nonzero(np.abs(mos - np.median(mos)) > 300)) if fix.get('mend_heights') else ():     # broken points of the height map: thousands of meters below the ground
    row = mos[y, max(0, x - 6):x + 7]; mos[y, x] = np.median(row[np.abs(row - np.median(mos)) <= 300])
mpp = 156543.03 * math.cos(math.radians(LAT0)) / 2 ** Z
if SEA: mos = np.maximum(mos, -5)                 # the height map also knows the bottom of the sea
if NEW:                                           # the height map feels tall houses as hills: cut everything narrower than 170 m
    n_ = int(85 / mpp); slide = lambda a, f: f(np.lib.stride_tricks.sliding_window_view(np.pad(a, ((n_, n_), (0, 0)), mode='edge'), 2 * n_ + 1, axis=0), axis=-1)
    for f in (np.min, np.max): mos = slide(slide(mos, f).T, f).T
k = np.exp(-0.5 * (np.arange(-24, 25) / (40 / mpp)) ** 2).astype(np.float32); k /= k.sum()
def blur(a):
    p = np.pad(a, ((24, 24), (0, 0)), mode='edge'); o = np.zeros_like(a)
    for i, c in enumerate(k): o += c * p[i:i + a.shape[0]]
    return o
sm = blur(blur(mos).T).T
N = 2 * HALF // CELL + 1
ax = np.arange(N) * CELL - HALF
u = lon_px(LON0 + ax / KX) - tx0 * 256 - 0.5; v = lat_px(LAT0 + ax / KY) - ty0 * 256 - 0.5
u = np.clip(u, 0, sm.shape[1] - 1.01); v = np.clip(v, 0, sm.shape[0] - 1.01)
iu, iv = u.astype(int), v.astype(int); fu, fv = (u - iu)[None, :], (v - iv)[:, None]
g = lambda a, b: sm[np.ix_(iv + a, iu + b)]
H = ((g(0, 0) * (1-fu) + g(0, 1) * fu) * (1-fv) + (g(1, 0) * (1-fu) + g(1, 1) * fu) * fv).astype(np.float32)
def bil(h, x, y):
    a = np.clip((np.asarray(x, float) + HALF) / CELL, 0, N - 1.001); b = np.clip((np.asarray(y, float) + HALF) / CELL, 0, N - 1.001)
    i, j = a.astype(int), b.astype(int); a, b = a - i, b - j
    return (h[j, i]*(1-a) + h[j, i+1]*a)*(1-b) + (h[j+1, i]*(1-a) + h[j+1, i+1]*a)*b
ZERO = float(bil(H, 0, 0)); H -= ZERO; raw = H.copy()
pin = np.zeros(H.shape, bool)
def cells(geom, grow=0.0):
    """Grid points within `grow` meters of a shape."""
    x0, y0, x1, y1 = geom.bounds
    i0, i1 = max(0, int((x0 - grow + HALF) // CELL)), min(N - 1, int((x1 + grow + HALF) // CELL) + 1); j0, j1 = max(0, int((y0 - grow + HALF) // CELL)), min(N - 1, int((y1 + grow + HALF) // CELL) + 1)
    if i1 < i0 or j1 < j0: return np.zeros(0, int), np.zeros(0, int)
    X, Y = np.meshgrid(ax[i0:i1+1], ax[j0:j1+1]); shapely.prepare(geom)
    j, i = np.nonzero(shapely.dwithin(geom, shapely.points(X, Y), max(grow, 0.01))); return j + j0, i + i0
for b in B:
    c = np.array(b['p'].exterior.coords); b['y'] = float(bil(raw, c[:, 0], c[:, 1]).mean())
    if 'extra' in b: continue
    if b['p'].area > 60:
        j, i = cells(b['p'], 3.5 if b['p'].area > 400 else 1.5); H[j, i] = b['y']; pin[j, i] = True
for b in B:                                       # a building in a slope: its roof is level with the yard of another house, or 'above' meters higher
    if 'extra' not in b: continue
    b['top'] = float(np.mean([o['y'] for o in B if o['id'] == b['extra']['level_with']])) + 0.15
    j, i = cells(b['p'].buffer(-2.5)); H[j, i] = b['top'] - 0.4; b['top'] += b['extra'].get('above', 0); pin[j, i] = True
for p in water:
    c = np.array(p.exterior.coords); lvl = float(np.percentile(bil(raw, c[:, 0], c[:, 1]), 15)) - 0.7
    j, i = cells(p, 1.0); H[j, i] = lvl; pin[j, i] = True
for p in SEA:
    j, i = cells(p); H[j, i] = -ZERO - 1.2; pin[j, i] = True
water += SEA
free = raw
def relax(h, pin, free, n, keep):
    for _ in range(n):
        m = h.copy(); m[1:-1, 1:-1] = (h[:-2, 1:-1] + h[2:, 1:-1] + h[1:-1, :-2] + h[1:-1, 2:]) * 0.25
        m *= keep; m += free * (1 - keep); h = np.where(pin, h, m)
    return h
H = relax(H, pin, free, 260, 0.985)
def plateau(H, r):
    """Closes the shallow valley of the height map around a river. The ravine itself is cut later by gorge(), finer than the grid."""
    l = r['l']; far_ = 75.0; x0, y0, x1, y1 = l.bounds; i0, i1 = [int((v + HALF) // CELL) for v in (x0 - 120, x1 + 120)]; j0, j1 = [int((v + HALF) // CELL) for v in (y0 - 120, y1 + 120)]
    X, Y = np.meshgrid(ax[i0:i1], ax[j0:j1]); zone = box(x0 - 120, y0 - 120, x1 + 120, y1 + 120); h = H[j0:j1, i0:i1]; hold = pin[j0:j1, i0:i1] | (shapely.distance(l, shapely.points(X, Y)) > far_); P = h.copy()
    for _ in range(1500): m = P.copy(); m[1:-1, 1:-1] = (P[:-2, 1:-1] + P[2:, 1:-1] + P[1:-1, :-2] + P[1:-1, 2:]) * 0.25; P = np.where(hold, h, m)
    k = np.arange(0, l.length, 5.0); c = np.array([l.interpolate(v).coords[0] for v in k]); t = np.gradient(c, axis=0); t /= np.linalg.norm(t, axis=1)[:, None]
    env = np.minimum.accumulate(np.min([bil(raw, c[:, 0] - t[:, 1] * o, c[:, 1] + t[:, 0] * o) for o in range(-25, 26, 5)], 0))
    H = H.copy(); H[j0:j1, i0:i1] = P; rim = bil(H, c[:, 0], c[:, 1]); bed = np.minimum.accumulate(np.maximum(np.minimum(env - 1, rim - r['depth']), env - 7))
    g = np.exp(-0.5 * (np.arange(-20, 21) / 8.0) ** 2); r['k'], r['bed'] = k, np.convolve(np.pad(bed, 20, mode='edge'), g / g.sum(), 'valid')
    r['near'] = unary_union([b['p'] for b in B if b['p'].area > 15 and b['p'].intersects(zone)] + [w['l'].intersection(zone).buffer(w['hw'] + 1.5) for w in W if w['k'] == 'car' and w['l'].intersects(zone)]); r['area'] = l.buffer(18)
    for q in (l, r['near'], r['area']): shapely.prepare(q)
    say('ravine %.0f m, depth %.1f .. %.1f m' % (l.length, *np.percentile(rim - r['bed'], [5, 95]))); return H
for r in RAVINE.values(): H = plateau(H, r)
for b in B:
    if 'extra' in b: a, z = np.array(b['extra']['line'], float); b['y'] = float(bil(H, *np.linspace(a, z, 9).T).min())
say('terrain %.0f .. %.0f m' % (H.min(), H.max()))

# --- Bridges: every bridge lifts the roads around it, so that ramps have a drivable slope
cars = [w for w in W if w['k'] == 'car']
big_tree = STRtree([w['l'] for w in cars if w['t']['highway'].split('_')[0] in ('motorway', 'trunk', 'primary', 'secondary')] or [Point(1e7, 1e7)])
def decay(w):
    """How broken the asphalt of a road is, 0..1, only in Russian towns: big roads are whole, small ones far from them are the worst."""
    if MODERN or w['pave'] or w['bridge'] or w['k'] != 'car': return 0.0
    base = {'service': .5, 'unclassified': .5, 'track': .6, 'residential': .3, 'living_street': .3, 'tertiary': .05}.get(w['t']['highway'], 0.0)
    if not base: return 0.0
    m = w['l'].interpolate(0.5, normalized=True); far = m.distance(big_tree.geometries[big_tree.nearest(m)])
    return min(1.0, base + min(far, 1500) / 1500 * .45) * (1.0 if TOWN else .6)      # Moscow keeps its yards better than a small town
tree = STRtree([w['l'] for w in cars]); rtree = STRtree(rails)
for w in W: w['l'] = shapely.segmentize(w['l'], 12.0) if w['k'] == 'car' else w['l']
graph, lift = {}, {}
key = lambda c: (round(c[0], 1), round(c[1], 1))
for w in cars:
    c = [key(q) for q in w['l'].coords]
    for a, b in zip(c, c[1:]): d = math.dist(a, b); graph.setdefault(a, []).append((b, d)); graph.setdefault(b, []).append((a, d))
def reach(w, far=140):
    """Points that a car reaches from a bridge within some meters."""
    near_, hp = {}, [(0.0, key(w['l'].coords[0])), (0.0, key(w['l'].coords[-1]))]
    while hp:
        d, q = heapq.heappop(hp)
        if q in near_: continue
        near_[q] = d; [heapq.heappush(hp, (d + e, o)) for o, e in graph.get(q, []) if d + e < far and o not in near_]
    return near_
def across(a, b):
    """One road goes across the other, not along it."""
    m = b.project(a.interpolate(0.5, normalized=True)); p, q = b.interpolate(max(m - 5, 0)), b.interpolate(min(m + 5, b.length)); u, v = a.coords[0], a.coords[-1]
    x, y, k, l = v[0] - u[0], v[1] - u[1], q.x - p.x, q.y - p.y; return abs(x * l - y * k) > 0.6 * math.hypot(x, y) * math.hypot(k, l)
small = []
for w in cars:                                    # a small bridge that lies under a big one of the same layer: there is no room for both, it becomes a road on the ground
    if not w['bridge'] or w['l'].length > 40: continue
    body = w['l'].buffer(w['hw'], cap_style='flat'); near_ = None
    for o in (cars[q] for q in tree.query(body.buffer(14), predicate='intersects')):
        if o is w or not o['bridge'] or o['layer'] != w['layer'] or not across(w['l'], o['l']) or o['l'].length < 2 * w['l'].length or o['l'].buffer(o['hw'], cap_style='flat').intersection(body).area < 10: continue
        near_ = near_ or reach(w, 60)
        if not any(key(q) in near_ for q in o['l'].coords): small.append(w); break
for w in small: w['bridge'], w['layer'] = False, 0
say('small bridges under big ones', len(small))
sea_ = STRtree(water)
def over_water(w):
    """The water under a bridge and how high over it the bridge is. Wide rivers have ships."""
    hit = [water[q] for q in sea_.query(w['l'], predicate='intersects')]; g = w['l'].intersection(unary_union(hit)) if hit else None
    w['sail'] = (g, min(1.5 + g.length * 0.03, 12) + (3 if w['t'].get('bridge:structure') in ('cable-stayed', 'suspension') else 0)) if g is not None and g.length > 25 else None
    return [w['sail']] if w['sail'] else []
seeds = {}
for w in cars:
    if not w['bridge']: continue
    cross = over_water(w)
    for q in tree.query(w['l'], predicate='crosses'):
        o = cars[q]
        if o['layer'] < w['layer'] and not (o['bridge'] and o['layer'] >= w['layer']): cross.append((w['l'].intersection(o['l']), 5.8 * (w['layer'] - max(o['layer'], 0)) + 5.8 * max(max(o['layer'], 0), 0)))
    under = w['l'].buffer(w['hw'] + 1, cap_style='flat'); along = [o for o in (cars[q] for q in tree.query(under, predicate='intersects')) if o is not w and not o['bridge'] and o['layer'] < w['layer'] and not o['l'].crosses(w['l'])]
    if along:                                     # a road that goes under the bridge along it, unless one is the ramp of the other
        near_ = reach(w)
        for o in along:
            part = o['l'].intersection(under)
            if part.length > 1 and not any(key(q) in near_ for q in o['l'].coords if part.distance(Point(q)) < 13): cross.append((part, 5.4))
    cross += [(w['l'].intersection(rails[q]), 7.0) for q in rtree.query(w['l'], predicate='crosses')]
    for q in w['l'].coords:
        r = max([h - 0.03 * c.distance(Point(q)) for c, h in cross], default=0.6)
        if r > 0: seeds[key(q)] = max(seeds.get(key(q), 0), min(r, 13))
heap = [(-h, q) for q, h in seeds.items()]; heapq.heapify(heap)
while heap:
    h, q = heapq.heappop(heap); h = -h
    if lift.get(q, 0) >= h: continue
    lift[q] = h
    for o, d in graph.get(q, []):
        if h - 0.05 * d > max(lift.get(o, 0), 0.05): heapq.heappush(heap, (-(h - 0.05 * d), o))
# A railway over a road is lifted in the same way, but its slope is gentle.
seeds, rgraph, rlift = {}, {}, {}
for w in tracks:
    c = [key(q) for q in w['l'].coords]
    for a, b in zip(c, c[1:]): d = math.dist(a, b); rgraph.setdefault(a, []).append((b, d)); rgraph.setdefault(b, []).append((a, d))
    if not w['bridge']: continue
    cross = [w['l'].intersection(cars[q]['l']) for q in tree.query(w['l'], predicate='crosses') if not cars[q]['bridge']]; cross = [(c, 6.3) for c in cross] + over_water(w)
    for q in w['l'].coords: seeds[key(q)] = max(max([h - 0.02 * c.distance(Point(q)) for c, h in cross], default=0.6), 0)
heap = [(-h, q) for q, h in seeds.items()]; heapq.heapify(heap)
while heap:
    h, q = heapq.heappop(heap); h = -h
    if rlift.get(q, 0) >= h: continue
    rlift[q] = h
    for o, d in rgraph.get(q, []):
        if h - 0.025 * d > max(rlift.get(o, 0), 0.05): heapq.heappush(heap, (-(h - 0.025 * d), o))
D = np.zeros_like(H); dp = pin.copy(); low = np.zeros_like(pin); nb = 0
for w in cars + tracks:
    c = list(w['l'].coords); r = [(rlift if w['k'] == 'rail' else lift).get(key(q), 0) for q in c]; w['r'] = r
    if w['bridge']: nb += 1; continue
    for (a, b, ra, rb) in zip(c, c[1:], r, r[1:]):
        s = LineString([a, b])
        if s.length < 0.01: continue
        if max(ra, rb) > 0.05:
            j, i = cells(s, w['hw'] + 3)
            if len(j): f = shapely.line_locate_point(s, shapely.points(ax[i], ax[j]), normalized=True); D[j, i] = np.maximum(D[j, i], ra + (rb - ra) * f); dp[j, i] = True
for w in cars + tracks:                           # a road below a bridge stays where it is
    if w['bridge'] or max(w['r']) > 0.3: continue
    x0, y0, x1, y1 = w['l'].bounds
    j, i = cells(w['l'], w['hw'] + 1.5); hit = D[j, i] > 0
    if hit.any(): D[j[hit], i[hit]] = 0
    dp[j, i] = True
D[pin] = 0
for w in cars + tracks:                           # the ramp itself wins over everything next to it
    if w['bridge'] or max(w['r']) <= 0.3: continue
    c = list(w['l'].coords)
    for a, b, ra, rb in zip(c, c[1:], w['r'], w['r'][1:]):
        s = LineString([a, b])
        if s.length < 0.01 or max(ra, rb) < 0.05: continue
        j, i = cells(s, w['hw'] + 1.5)
        if len(j): f = shapely.line_locate_point(s, shapely.points(ax[i], ax[j]), normalized=True); D[j, i] = np.maximum(D[j, i], ra + (rb - ra) * f)
D = relax(D, dp, np.zeros_like(D), 24, 0.93); H = (H + D).astype(np.float32)
# --- Roads are level from side to side: cells near a road take the height of its center line
def level_roads(H, grow=2.6):
    up, wt = np.zeros(H.shape), np.zeros(H.shape)
    for w in cars + tracks:
        if w['bridge']: continue
        c = np.array(w['l'].coords); s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(c, axis=0).T))]); at_ = np.append(np.arange(0, s[-1], 6.0), s[-1])
        h = bil(H, np.interp(at_, s, c[:, 0]), np.interp(at_, s, c[:, 1])); m = np.pad(h, 1, mode='edge'); h[1:-1] = (m[:-2] + 2 * h + m[2:])[1:-1] / 4
        j, i = cells(w['l'], w['hw'] + grow)
        if not len(j): continue
        p = shapely.points(ax[i], ax[j]); q = w['hw'] / (shapely.distance(w['l'], p) + 1.0) ** 2; np.add.at(up, (j, i), np.interp(shapely.line_locate_point(w['l'], p), at_, h) * q); np.add.at(wt, (j, i), q)
    on = (wt > 0) & ~pin; new = H.copy(); new[on] = (up[on] / wt[on]).astype(np.float32)
    return relax(new, on | pin, H, 12, 0.8).astype(np.float32)
flat = H
for _ in range(2): flat = level_roads(flat)
H0, H = H, flat
raw_h = H0 - D                                    # the ground without embankments, bridges stand on it
ground_ends = {key(q) for w in cars + tracks if not w['bridge'] for q in w['l'].coords}
for w in cars + tracks:                           # deck heights, both ends meet the road exactly
    if not w['bridge']: continue
    c = np.array(w['l'].coords); s = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(c, axis=0).T))]); y = bil(raw_h, c[:, 0], c[:, 1]) + np.array(w['r'])
    fix_ = [float(bil(H, *c[k])) - y[k] if key(c[k]) in ground_ends else 0.0 for k in (0, -1)]
    w['s'], w['y'] = s, y + fix_[0] * np.clip(1 - s / 40, 0, 1) * (1 - s / s[-1]) + fix_[1] * np.clip(1 - (s[-1] - s) / 40, 0, 1) * (s / s[-1])
ctree = STRtree([w['l'] for w in cars]); DECKS = [w for w in cars if w['bridge']]; dtree = STRtree([w['l'] for w in DECKS]); railtree = STRtree([w['l'] for w in tracks]); deck_y = lambda w, x, y: np.interp(shapely.line_locate_point(w['l'], shapely.points(x, y)), w['s'], w['y'])
def join_decks(last):
    """One smooth surface out of all bridges that split, meet or continue each other: level where they touch, on the ground
    at the ends, not below the real ground, not steeper than a ramp or than the hill under them, with room for cars where one
    goes over another. Least squares over the heights of all points, for each group of bridges."""
    global H
    if not DECKS: return
    first, n = [], 0
    for w in DECKS: w['c'] = np.array(w['l'].coords); w.setdefault('y0', w['y']); first.append(n); n += len(w['c'])
    Y = np.concatenate([w['y0'] for w in DECKS]); group = list(range(len(DECKS))); rows = []      # a row: points, factors, target, weight
    def root(k):
        while group[k] != k: k = group[k]
        return k
    least, held = [], {}                          # least: points, factors, the smallest value
    for i, w in enumerate(DECKS):
        f, c, s = first[i], w['c'], w['s']; m = len(c)
        rows += [((f + k,), (1.0,), Y[f + k], 0.05) for k in range(m)]
        side = np.gradient(c, axis=0); side /= np.maximum(np.linalg.norm(side, axis=1), 1e-6)[:, None]; side = np.stack([-side[:, 1], side[:, 0]], 1) * w['hw']; hill = bil(raw_h, *c.T)
        least += [((f + k,), (1.0,), y) for k, y in enumerate(np.max([bil(raw_h, *(c + side * o).T) for o in (-1, 0, 1)], 0) + 0.05)]
        for k in range(m - 1): d = max(s[k + 1] - s[k], 0.5); top = max(0.09 * d, abs(hill[k + 1] - hill[k])); least += [((f + k, f + k + 1), (1.0, -1.0), -top), ((f + k, f + k + 1), (-1.0, 1.0), -top)]
        for k in range(1, m - 1): d0, d1 = max(s[k] - s[k - 1], 0.5), max(s[k + 1] - s[k], 0.5); rows.append(((f + k - 1, f + k, f + k + 1), (10 / d0, -10 / d0 - 10 / d1, 10 / d1), 0.0, 0.7))
        for k in (0, m - 1):
            if key(c[k]) in ground_ends: rows.append(((f + k,), (1.0,), float(bil(H, *c[k])), 30.0))
            q = held.setdefault(key(c[k]), (f + k, i))
            if q[0] != f + k: rows.append(((f + k, q[0]), (1.0, -1.0), 0.0, 30.0)); group[root(i)] = root(q[1])
        P = shapely.points(c)
        if w['sail']: least += [((f + int(k),), (1.0,), float(hill[k]) + 0.8 * w['sail'][1]) for k in np.flatnonzero(shapely.distance(w['sail'][0], P) < 1)]
        for o in (cars[q] for q in ctree.query(w['l'].buffer(w['hw'] + 8))):      # a road below, also one that goes along the bridge
            if o['bridge'] or o['layer'] >= w['layer'] or max(o['r']) > 0.3: continue
            for k in np.flatnonzero(shapely.distance(o['l'], P) < w['hw'] + o['hw']): g = float(bil(H, *c[k])); least.append(((f + int(k),), (1.0,), g + min(4.9, max(w['y0'][k] - g, 0.05))))
        for j in dtree.query(w['l'].buffer(w['hw'] + 16)):
            o = DECKS[j]
            if o is w: continue
            if o['layer'] != w['layer'] and o['l'].crosses(w['l']):
                if o['layer'] < w['layer']: continue
                x = o['l'].intersection(w['l'])
                for q in getattr(x, 'geoms', [x]):
                    q = q.centroid; ks, fs = [], []
                    for v, b, sign in ((o, first[j], 1.0), (w, f, -1.0)): a = v['l'].project(q); e = min(max(int(np.searchsorted(v['s'], a)) - 1, 0), len(v['s']) - 2); t = (a - v['s'][e]) / max(v['s'][e + 1] - v['s'][e], 1e-6); ks += [b + e, b + e + 1]; fs += [sign * (1 - t), sign * t]
                    least.append((tuple(ks), tuple(fs), 5.4)); group[root(i)] = root(j)
                continue
            on = (shapely.distance(o['l'], P) < w['hw'] + o['hw'] + 0.5) & (np.abs(deck_y(o, *c.T) - w['y']) < 2.8)
            if not on.any(): continue
            group[root(i)] = root(j); at_ = shapely.line_locate_point(o['l'], P)
            for k in np.flatnonzero(on): e = min(max(int(np.searchsorted(o['s'], at_[k])) - 1, 0), len(o['s']) - 2); t = (at_[k] - o['s'][e]) / max(o['s'][e + 1] - o['s'][e], 1e-6); rows.append(((f + k, first[j] + e, first[j] + e + 1), (1.0, t - 1, -t), 0.0, 6.0))
    owner = np.concatenate([[root(i)] * len(w['c']) for i, w in enumerate(DECKS)]); mine_, limits = defaultdict(list), defaultdict(list)
    for r in rows: mine_[owner[r[0][0]]].append(r)
    for r in least: limits[owner[r[0][0]]].append(r)
    for g, rs in mine_.items():
        at_ = np.flatnonzero(owner == g); idx = {q: k for k, q in enumerate(at_)}; A, B_ = np.zeros((len(at_), len(at_))), np.zeros(len(at_))
        for q, f, y, v in rs:
            q = [idx[k] for k in q]
            for k, fk in zip(q, f):
                B_[k] += v * v * fk * y
                for l, fl_ in zip(q, f): A[k, l] += v * v * fk * fl_
        y = np.linalg.solve(A, B_); ls = limits[g]; ks = np.zeros((len(ls), 4), int); fs = np.zeros((len(ls), 4)); v = np.array([l[2] for l in ls]); todo = np.ones(len(ls), bool)
        for n_, (q, f, _) in enumerate(ls): ks[n_, :len(q)] = [idx[k] for k in q]; fs[n_, :len(f)] = f
        for turn in range(16):                    # the limits that are broken join the equations
            bad = todo & ((y[ks] * fs).sum(1) < v - 0.03)
            if not bad.any(): break
            q, f = ks[bad], fs[bad]; np.add.at(B_, q, 25 * f * v[bad][:, None]); np.add.at(A, (q[:, :, None], q[:, None, :]), 25 * f[:, :, None] * f[:, None, :])
            todo &= ~bad; y = np.linalg.solve(A, B_)
        Y[at_] = y
    for i, w in enumerate(DECKS): w['y'] = Y[first[i]:first[i] + len(w['c'])]
    if not last: return
    top = np.full(H.shape, np.inf)      # embankments are cut off where they stick through the asphalt of a bridge
    for w in DECKS:
        j, i = cells(w['l'], w['hw'] + 3.5)
        if len(j): d = shapely.line_locate_point(w['l'], shapely.points(ax[i], ax[j])); top[j, i] = np.minimum(top[j, i], np.interp(d, w['s'], w['y']) - 0.02 - 0.13 * np.clip(np.minimum(d, w['s'][-1] - d) / 8, 0, 1))
    under = np.zeros(H.shape, bool)               # the asphalt of the bridges themselves
    for w in DECKS: under[cells(w['l'], w['hw'] * 0.9)] = True
    ways = [w for w in cars + tracks if not w['bridge']]; lines = np.array([w['l'] for w in ways])
    for w in (ways[k] for k in np.unique(dtree.query(lines, predicate='dwithin', distance=22)[0])):      # but not the roads that go up to it
        z = w['l'].buffer(w['hw'] + 2, cap_style='flat'); j, i = cells(w['l'], w['hw'] + 2); on = shapely.contains_xy(z, ax[i], ax[j]); top[j[on], i[on]] = np.inf
    for a, b in zip(*dtree.query(lines, predicate='crosses')):      # a road under a bridge is not buried by the embankments of the bridge
        w, o = ways[a], DECKS[b]
        if w['k'] == 'car' and o['layer'] > w['layer']:
            x = o['l'].intersection(w['l'])
            for q in getattr(x, 'geoms', [x]):
                q = q.centroid; h = float(deck_y(o, q.x, q.y)) - 4.9
                if float(bil(H, q.x, q.y)) <= h: continue
                j, i = cells(w['l'], w['hw'] + 2.5); P = shapely.points(ax[i], ax[j]); d = np.maximum(np.abs(shapely.line_locate_point(w['l'], P) - w['l'].project(q)) - o['hw'] - 2, 0); top[j, i] = np.minimum(top[j, i], h + 0.09 * d)
    for w in (ways[k] for k in np.unique(dtree.query(lines, predicate='dwithin', distance=22)[0])):      # and does not undermine the ramps
        if max(w['r']) <= 0.3: continue
        z = w['l'].buffer(w['hw'] + 1, cap_style='flat'); j, i = cells(w['l'], w['hw'] + 1); g = shapely.line_locate_point(w['l'], shapely.points(ax[i], ax[j])); c = np.array(w['l'].coords)
        on = shapely.contains_xy(z, ax[i], ax[j]) & (np.interp(g, np.r_[0, np.cumsum(np.hypot(*np.diff(c, axis=0).T))], w['r']) > 0.3) & ~under[j, i]; top[j[on], i[on]] = np.inf
    top[pin] = np.inf; H = np.where(top < H, np.maximum(top, np.minimum(raw_h - 0.15, H)), H).astype(np.float32)      # never deeper than the real ground
join_decks(False); join_decks(True)                # the first turn brings together bridges that were far from each other
for w in tracks:                                  # rails on a bridge of a street lie on its level
    if not w['bridge'] or not DECKS: continue
    c = np.array(w['l'].coords); P = shapely.points(c); top = np.full(len(c), np.nan)
    for o in (DECKS[q] for q in dtree.query(w['l'].buffer(12))):
        q = shapely.line_locate_point(o['l'], P); d = shapely.get_coordinates(shapely.line_interpolate_point(o['l'], q + 2)) - shapely.get_coordinates(shapely.line_interpolate_point(o['l'], np.maximum(q - 2, 0)))
        t = np.gradient(c, axis=0); same = np.abs((d * t).sum(1)) > 0.85 * np.hypot(*d.T) * np.hypot(*t.T)      # not a bridge that goes across, over or under the rails
        on = (shapely.distance(o['l'], P) < o['hw'] + w['hw'] + 4) & same; y = deck_y(o, *c.T); top[on] = np.fmax(top[on], y[on])
    ok = ~np.isnan(top)
    if ok.mean() < 0.7: continue
    s = w['s']; y = np.interp(s, s[ok], top[ok])
    for k, d in ((0, s), (-1, s[-1] - s)):
        if key(c[k]) in ground_ends: y = y + (float(bil(H, *c[k])) - y[k]) * np.clip(1 - d / 60, 0, 1)
    w['y'] = y
def deck_zone(area, over, grow=0.8):
    """Where bridges hang lower than this over the ground."""
    out = []
    for w in (DECKS[q] for q in dtree.query(area.buffer(14))) if DECKS else []:
        g = w['y'] - bil(H, *w['c'].T); c = w['c']
        out += [LineString([c[k], c[k + 1]]).buffer(w['hw'] + 0.4 + grow, cap_style='flat') for k in range(len(c) - 1) if min(g[k], g[k + 1]) < over]
    return unary_union(out) if out else Polygon()
def quads(w):
    """Pieces of a bridge as they are drawn, with their heights."""
    if 'quads' not in w:
        c, hw = w['c'], w['hw'] + 0.4; t = np.gradient(c, axis=0); t /= np.maximum(np.linalg.norm(t, axis=1), 1e-6)[:, None]; n = np.stack([t[:, 1], -t[:, 0]], 1) * hw; w['edge'] = n
        w['quads'] = [(shapely.make_valid(Polygon([c[k] + n[k], c[k + 1] + n[k + 1], c[k + 1] - n[k + 1], c[k] - n[k]])), (w['y'][k] + w['y'][k + 1]) / 2) for k in range(len(c) - 1)]
    return w['quads']
def deck_parts(w):
    """The walls of a bridge without the places where another road joins it, its columns, not on the roads below,
    and the triangles of asphalt that close the gaps between bridges that split."""
    c, s, y = w['c'], w['s'], w['y']; hw = w['hw'] + 0.4; walls_, piers, patch = [], [], []; zone = w['l'].buffer(hw + 1); own = unary_union([q for q, _ in quads(w)])
    others = [o for o in (DECKS[q] for q in dtree.query(zone.buffer(20))) if o is not w]
    level = [(q, o) for o in others for q, h in quads(o) if q.distance(own) < 16 and abs(float(deck_y(w, *q.centroid.coords[0])) - h) < (1.7 if q.distance(own) < 0.01 else 0.8)]
    ground = [cars[q] for q in ctree.query(zone.buffer(14)) if not cars[q]['bridge']]; ground = unary_union([o['l'].buffer(o['hw'] - 0.2) for o in ground]) if ground else Polygon()
    all_ = unary_union([own] + [q for q, _ in level]); shut = all_.buffer(1.5, join_style='mitre').buffer(-1.5, join_style='mitre').union(all_); inner = shut.buffer(-0.3); shapely.prepare(inner)
    def wall(x, z, h, open_, at_, keep, side):
        k = 0
        while k < len(at_):
            if open_[k]: k += 1; continue
            e = k
            while e + 1 < len(at_) and not open_[e + 1]: e += 1
            if at_[e] - at_[k] > 0.9: walls_.append([(float(x[i]), float(h[i]), float(z[i])) for i in range(k, e + 1) if i in (k, e) or keep[i]][::side])
            k = e + 1
    low_ = lambda x, z, h: shapely.contains_xy(ground, x, z) & (np.abs(bil(H, x, z) - h) < 1.3)
    for side in (1, -1):
        edge = c + w['edge'] * side; at_ = np.unique(np.concatenate([np.arange(0, s[-1], 1.0), s])); x, z = np.interp(at_, s, edge[:, 0]), np.interp(at_, s, edge[:, 1]); h = np.interp(at_, s, y)
        wall(x, z, h, low_(x, z, h) | shapely.contains_xy(inner, x, z), at_, np.abs(s[:, None] - at_[None, :]).min(0) < 1e-6, side)
    pieces_ = [(q, w) for q, _ in quads(w)] + level
    def gap_y(x, z):                              # the height of the bridge that the point touches
        o = min(pieces_, key=lambda q: q[0].distance(Point(x, z)))[1]; return float(deck_y(o, x, z))
    for g in polys(shut.difference(all_).buffer(-0.03, join_style='mitre').buffer(0.04, join_style='mitre')):        # both bridges beside a gap close it, in the same way
        if g.area < 0.05 or g.distance(own) > 0.05: continue
        for t in shapely.constrained_delaunay_triangles(g).geoms: patch.append([(float(a), gap_y(a, b), float(b)) for a, b in orient(t, 1.0).exterior.coords[:3]])
        rim = g.boundary.intersection(shut.boundary.buffer(0.05)).difference(all_.buffer(-0.1))
        rim = shapely.line_merge(rim) if rim.geom_type == 'MultiLineString' else rim
        for l in getattr(rim, 'geoms', [rim]):
            if l.geom_type != 'LineString' or l.length < 0.9: continue
            at_ = np.unique(np.r_[np.arange(0, l.length, 1.0), l.length]); q = shapely.get_coordinates(shapely.line_interpolate_point(l, at_)); h = np.array([gap_y(*v) for v in q]); m = l.interpolate(l.length / 2); e = l.interpolate(l.length / 2 + 0.1)
            left = shut.buffer(-0.02).contains(Point(m.x - (e.y - m.y) * 2, m.y + (e.x - m.x) * 2)); wall(q[:, 0], q[:, 1], h, low_(*q.T, h), at_, np.ones(len(at_), bool), 1 if left else -1)
    below = unary_union([o['l'].buffer(o['hw'] + 1.2) for o in (cars[q] for q in ctree.query(zone.buffer(14))) if not o['bridge']] + [o['l'].buffer(o['hw'] + 1.2) for o in others] + [tracks[q]['l'].buffer(3) for q in railtree.query(zone)] if len(c) > 2 else [])
    for k in range(1, len(c) - 1, 2):
        g = float(bil(H, *c[k]))
        if y[k] - g > 3.5 and not below.contains(Point(c[k])) and not SPANS.contains(Point(c[k])): piers.append((float(c[k][0]), float(c[k][1]), float(y[k]), g))
    return walls_, piers, patch
say('bridges', nb, 'highest %.1f m' % max(lift.values(), default=0))

# --- Railways: a bed of gravel, sleepers, two rails. On a crossing the rails go down to the asphalt and the road has a gentle hump
BED, RAIL = 0.12, 0.31                            # over the grass: the gravel, the heads of the rails
LOW = 0.05                                        # the heads of the rails over the asphalt of a crossing
ftree = STRtree([w['l'] for w in W if w['k'] != 'car']); feet = [w for w in W if w['k'] != 'car']
def pieces(l, zone):
    """Parts of a line inside a zone, as distances along it."""
    out = []
    for g in getattr(l.intersection(zone), 'geoms', [l.intersection(zone)]):
        if g.geom_type == 'LineString' and g.length > 0.05: a, b = sorted(l.project(Point(g.coords[k])) for k in (0, -1)); out.append((a, b))
    return sorted(out)
humps = []
for w in tracks: w['road'], w['foot'], w['in'] = [], [], None
for w in tracks:                                  # a tram that crosses a river on the bridge of a street lies in its asphalt
    if not w['bridge']: continue
    m = w['l'].interpolate(0.5, normalized=True); o = next((cars[q] for q in ctree.query(m.buffer(12)) if cars[q]['bridge'] and cars[q]['l'].distance(m) < cars[q]['hw'] + 1.5), None)
    if not o: continue
    w['in'] = o; w['road'] = [(0, w['l'].length)]
    for v in tracks:
        if v['bridge']: continue
        for k, s in ((0, 0.0), (-1, v['l'].length)):
            if key(v['l'].coords[k]) in (key(w['l'].coords[0]), key(w['l'].coords[-1])): v['road'].append((s, s))
for w in tracks:
    l = w['l']
    if w['bridge']: continue
    near = [cars[q] for q in ctree.query(l.buffer(12)) if not cars[q]['bridge']]
    if near: w['road'] += pieces(l, unary_union([o['l'].buffer(o['hw'] + 0.9, cap_style='flat') for o in near]))
    near = [feet[q] for q in ftree.query(l, predicate='crosses') if not feet[q]['bridge']]
    w['foot'] = [(a, b) for a, b in pieces(l, unary_union([o['l'].buffer(max(o['hw'], 1.2) + 0.2) for o in near])) if b - a < 12] if near else []
    if not w['tram']: humps += [l.interpolate((a + b) / 2) for a, b in w['road'] if 0 < b - a < 30]
up = np.zeros(H.shape)
for p in humps:
    j, i = cells(p, 15)
    if len(j): up[j, i] = np.maximum(up[j, i], 0.22 * np.exp(-((ax[i] - p.x) ** 2 + (ax[j] - p.y) ** 2) / 49))
up[pin] = 0; H = (H + up).astype(np.float32)
# --- What holds the bridges: cables, trusses, arches
_low = unary_union([w['l'].buffer(w['hw'] + 2) for w in cars if not w['bridge'] and len(dtree.query(w['l'].buffer(30)))]) if DECKS else Polygon(); shapely.prepare(_low)
HOLD, BODIES = bridges.build(load('bridges') if os.path.exists(f'{C}/osm5_bridges.json') else [], loc, area_of,
    [{'l': w['l'], 'hw': w['hw'], 's': w['s'], 'top': w['y'] + (0 if w['k'] == 'car' else CURB + BED), 'car': w['k'] == 'car', 't': w['t']} for w in DECKS + [w for w in tracks if w['bridge'] and not w['in']]],
    lambda x, y: float(bil(H, x, y)), lambda x, y: _low.contains(Point(x, y)))
SPANS = unary_union([b['free'] for b in BODIES]) if BODIES else Polygon(); shapely.prepare(SPANS)
holds = defaultdict(list)
for q in HOLD: holds[(math.floor(q['at'][0] / TILE), math.floor(q['at'][1] / TILE))].append(q)
say('bridges with a structure', ', '.join('%s %s %.0f m' % (b['kind'], b['name'], b['L']) for b in BODIES if b['parts']) or 'none')
def sunk(w, s):
    """1 on a crossing with a road, 0 on the open track, smooth between them."""
    s = np.asarray(s, float); d = np.full(s.shape, 99.0)
    for a, b in w['road']: d = np.minimum(d, np.maximum(np.maximum(a - s, s - b), 0))
    f = np.clip(1 - d / 13, 0, 1); return f * f * (3 - 2 * f)
ttree = STRtree([w['l'] for w in tracks]); rail_segments, sleepers = {}, {}
for n, w in enumerate(tracks):
    l = w['l']; at_ = [float(v) for v in np.arange(0, l.length, 4.0)] + [l.length] + [l.project(Point(q)) for q in l.simplify(0.05).coords] + [v for z in w['road'] + w['foot'] for v in z]
    at_ = sorted(at_); at_ = np.array([v for k, v in enumerate(at_) if k == 0 or v - at_[k - 1] > 0.02]); c = np.array([l.interpolate(v).coords[0] for v in at_]); f = sunk(w, at_)
    if len(at_) < 2: continue
    y = np.interp(shapely.line_locate_point(w['in']['l'], shapely.points(c)), w['in']['s'], w['in']['y']) + 0.03 if w['in'] else np.interp(at_, w['s'], w['y']) if w['bridge'] else bil(H, c[:, 0], c[:, 1]); head = y + (CURB + RAIL) * (1 - f) + LOW * f
    d = np.array([(lambda a, b: (b[0] - a[0], b[1] - a[1]))(l.interpolate(max(v - 0.5, 0)).coords[0], l.interpolate(min(v + 0.5, l.length)).coords[0]) for v in at_]); d /= np.linalg.norm(d, axis=1)[:, None]
    for k in range(len(at_) - 1):
        m = (at_[k] + at_[k + 1]) / 2; kind = 3 if w['in'] else next((1 if b - a < 30 else 3 for a, b in w['road'] if a <= m <= b), 0) or (2 if any(a <= m <= b for a, b in w['foot']) else 0)
        x_, y_ = (c[k] + c[k + 1]) / 2; rail_segments.setdefault((math.floor(x_ / TILE), math.floor(y_ / TILE)), []).append((*c[k], head[k], *c[k + 1], head[k + 1], *d[k], *d[k + 1], kind))
    s = np.arange(0.3, l.length, 0.6); s = s[(sunk(w, s) < 0.93) & ~np.any([(s > a - .2) & (s < b + .2) for a, b in w['road']] or [np.zeros(len(s), bool)], 0) & ~np.any([(s > a - .2) & (s < b + .2) for a, b in w['foot']] or [np.zeros(len(s), bool)], 0)]
    if not len(s): continue
    p = shapely.line_interpolate_point(l, s); X, Y = shapely.get_x(p), shapely.get_y(p); ok = np.ones(len(s), bool)
    for q in ttree.query(l.buffer(1.4)):          # at a switch the sleepers of the first track are enough
        if q < n: o = tracks[q]['l']; v = shapely.line_locate_point(o, p); ok &= ~((shapely.distance(o, p) < 1.4) & (v > 0.3) & (v < o.length - 0.3))
    h = np.interp(s, at_, head) - (RAIL - BED) * (1 - sunk(w, s)) + 0.03; dx, dy = np.interp(s, at_, d[:, 0]), np.interp(s, at_, d[:, 1]); t = np.gradient(np.interp(s, at_, head), s) if len(s) > 1 else np.zeros(1)
    for q in zip(X[ok], Y[ok], h[ok], dx[ok], dy[ok], t[ok]): sleepers.setdefault((math.floor(q[0] / TILE), math.floor(q[1] / TILE)), []).append((*q, float(w['wood'])))
say('railways', len(tracks), 'crossings', len(humps), 'sleepers', sum(map(len, sleepers.values())))
def nearest_track(x, y, bridges=False):
    """For points: the distance to the nearest track on the ground, how sunk it is there, is it in the street along its way."""
    p = shapely.points(np.asarray(x, float), np.asarray(y, float)); d = np.full(len(p), 99.0); f = np.zeros(len(p))
    if not len(p): return d, f
    x0, y0, x1, y1 = shapely.total_bounds(p)
    for q in ttree.query(box(x0 - 3, y0 - 3, x1 + 3, y1 + 3)):
        w = tracks[q]
        if w['bridge']: continue
        e = shapely.distance(w['l'], p); near = e < d
        if near.any(): d[near] = e[near]; f[near] = sunk(w, shapely.line_locate_point(w['l'], p[near]))
    return d, f
def bed_up(x, y):
    d, f = nearest_track(x, y); k = np.clip(2.6 - d, 0, 1); return CURB + (BED * (1 - f) - CURB * f) * k

# --- Retaining walls: a step in the ground that the 4 m grid cannot hold
walls = []
for r in fix.get('retaining_walls', []):
    a, b = np.array(r['from'], float), np.array(r['to'], float); L = float(np.linalg.norm(b - a)); d = (b - a) / L; inn = np.array([d[1], -d[0]])
    walls.append({**r, 'a': a, 'b': b, 'L': L, 'd': d, 'in': inn, 'box': LineString([a, b]).buffer(r['back'] + 3).bounds})
def wall_top(w, s):
    s = np.asarray(s, float); h = np.zeros_like(s)
    for at_, up in w['steps']: h = np.where(s >= at_, up, h)
    return bil(H, w['a'][0] + w['d'][0] * s, w['a'][1] + w['d'][1] * s) + CURB + h
def bump(x, y):
    x, y = np.asarray(x, float), np.asarray(y, float); o = np.zeros(np.broadcast(x, y).shape)
    for w in walls:
        rx, ry = x - w['a'][0], y - w['a'][1]; s = rx * w['d'][0] + ry * w['d'][1]; t = rx * w['in'][0] + ry * w['in'][1]
        ok = (s > 0) & (s < w['L']) & (t > 0) & (t < w['back'])
        if not np.any(ok): continue
        # The grass follows the wall smoothly, it does not copy its steps.
        sm_ = np.mean([wall_top(w, np.clip(s + e, 0, w['L'] - .01)) for e in (-1.2, -.4, .4, 1.2)], 0)
        f = np.clip(t / w['back'], 0, 1); f = 1 - f * f * (3 - 2 * f)
        o = np.maximum(o, np.where(ok, np.maximum(0, sm_ - 0.25 - CURB - bil(H, x, y)) * f * np.clip(s / 2, 0, 1), 0))
    return o
near_wall = lambda b: any(b[0] < w['box'][2] and b[2] > w['box'][0] and b[1] < w['box'][3] and b[3] > w['box'][1] for w in walls)
def gorge(x, y):
    """How deep a ravine is here. The banks rise from the stream at 45 degrees up to the level ground, houses and roads stay in place."""
    x, y = np.broadcast_arrays(np.asarray(x, float), np.asarray(y, float)); o = np.zeros(x.shape)
    for r in RAVINE.values():
        p = shapely.points(x, y); on = shapely.intersects(r['area'], p)
        if not np.any(on): continue
        p, l = np.atleast_1d(p)[np.atleast_1d(on)], r['l']; d = shapely.distance(l, p); s = shapely.line_locate_point(l, p); X, Y = shapely.get_x(p), shapely.get_y(p); top = bil(H, X, Y)
        slope = 1.08 + 0.13 * np.sin(s / 17 + np.sin(X / 9)) + 0.1 * np.sin(s / 6.1); flat_ = r['stream'] + 0.6
        cut_ = top - np.interp(s, r['k'], r['bed']) - np.maximum(d - flat_, 0) * slope; cut_ = 0.5 * (cut_ + np.sqrt(cut_ ** 2 + 0.6)) - 0.05     # the edge is a bit round
        cut_ = np.minimum(cut_, np.maximum(shapely.distance(r['near'], p) - 0.5, 0) * 1.6); cut_ = np.minimum(cut_, np.minimum(s, l.length - s) * 1.2 + 0.5) * np.clip((18 - d) / 3, 0, 1)
        o[on] = np.clip(cut_, 0, 12.7)
    return o
near_gorge = lambda b: any(box(*b).intersects(r['area']) for r in RAVINE.values())
hy = lambda x, y: bil(H, x, y) + bump(x, y) - gorge(x, y)

# --- Long panel houses: section, front side
btree = STRtree([b['p'] for b in B]); etree = STRtree(ent)
drive_tree = STRtree([w['l'] for w in cars])
def number(s, d):
    try: return int(float(str(s).split(';')[0]))
    except ValueError: return d
# Floors of a house without them on the map: the median of similar houses around, 200 m or 400 m, that have them. Without them the floors follow the area
# Similar: the area differs less than twice, a villa goes with villas, a block of flats with blocks. On 400 houses of Dedinje
# with floors this is right within one floor for 83 of 100, the old guess by the area for 62
def group(k): return 'house' if k in ('house', 'detached', 'villa', 'semidetached_house', 'terrace', 'bungalow') else 'flat' if k in ('apartments', 'residential', 'dormitory') else 'yes' if k == 'yes' else 'other'
if NEW:
    known = [(b['p'].area, group(b['t'].get('building')), number(b['t'].get('building:levels', 0), 0) or round(meters(b['t'], 'height') / 3.3)) for b in B]
    has = [i for i, k in enumerate(known) if k[2] > 0]; ktree = STRtree([B[i]['p'].centroid for i in has])
    for i, b in enumerate(B):
        if known[i][2] or 'parts' in b: continue
        a, g = known[i][0], known[i][1]
        for r in (200, 400):
            near = [known[has[j]][2] for j in ktree.query(b['p'].centroid.buffer(r)) if 0.5 < known[has[j]][0] / max(a, 1) < 2 and (g == 'yes' or known[has[j]][1] in (g, 'yes'))]
            if len(near) >= 3: b['guess'] = max(1, round(float(np.median(near)))); break
for b in B:
    t, p = b['t'], b['p']; r = p.minimum_rotated_rectangle; b['lv'] = number(t.get('building:levels', 0), 0)
    if r.geom_type != 'Polygon': continue
    c = list(r.exterior.coords)[:4]; e = [math.dist(c[i], c[(i + 1) % 4]) for i in range(4)]
    b['mrr'] = (max(e), min(e)); kind = t.get('building')
    if NEW:
        m = meters(t, 'height') or b['lv'] * (3.3 if kind in ('apartments', 'residential') else 3.7)
        if not m and 'guess' in b: m = 3.6 * b['guess']
        if not m and MODERN and kind in ('apartments', 'residential'): m = 3.6 * (2 if p.area < 120 else 3 if p.area < 300 else 4 if p.area < 600 else 5 if p.area < 1200 else 6)     # a small house has few floors
        if not m and MODERN: m = 3.6 * ({'apartments': 6, 'residential': 5, 'office': 6, 'commercial': 4, 'hotel': 8, 'house': 2, 'villa': 2}.get(kind) or (2 if p.area < 700 else 3 if p.area < 1500 else 4 if p.area < 4000 else 3))
        if not b['lv'] and (MODERN or m): b['lv'] = max(1, round(m / 3.6))
        for q in b.get('parts', []): q['top'] = max(q['top'] or m or 8.0, q['low'] + 1.0)
        if 'parts' in b or m >= 22 and (MODERN or b['lv'] > 25): b['tall'] = m
        if MODERN or 'tall' in b: continue
    if TOWN and kind == 'yes' and 'addr:housenumber' in t and b['lv'] >= 3 and not {'shop', 'amenity', 'office', 'leisure'} & set(t): kind = 'apartments'
    if not b['lv']: b['lv'] = {'apartments': 9, 'residential': 5, 'dormitory': 5, 'school': 3, 'hospital': 5, 'university': 4, 'college': 4, 'office': 4, 'hotel': 9}.get(kind, 0)
    if kind not in ('apartments', 'residential', 'dormitory') or not (3 if TOWN else 4) <= b['lv'] <= 17 or str(b['id']) in fix.get('houses', {}) or max(e) < 34 or not 9 <= min(e) <= 18 or p.area < 0.82 * r.area: continue
    sides = sorted([LineString([c[i], c[(i + 1) % 4]]) for i in range(4)], key=lambda s: -s.length)[:2]
    mine = [ent[q] for q in etree.query(p.buffer(2))]
    if mine: f = min(sides, key=lambda s: sum(s.distance(q) for q in mine))
    else: f = min(sides, key=lambda s: min([s.interpolate(0.5, normalized=True).distance(drive_tree.geometries[q]) for q in drive_tree.query(s.buffer(45))], default=99))
    m, o = f.interpolate(0.5, normalized=True), r.centroid; d = np.array([m.x - o.x, m.y - o.y]); d /= np.linalg.norm(d)
    ref = t.get('design:ref', ''); ref = ref if isinstance(ref, str) else ''
    kit = fix['kits'][str(b['id'])] if str(b['id']) in fix.get('kits', {}) else ('k4' if b['lv'] <= 4 else 'k335' if b['lv'] == 5 else 'p9') if TOWN else '1605' if ref.startswith('1605') else 'p47' if ref.startswith('П47') else 'k5' if b['lv'] <= 5 else ('p47', '1605', 'p9')[b['id'] % 3]
    b['front'] = (d, f, o, kit)
# --- Old European houses: older than 1941 by the map, or without a year they stand wall to wall and have 2 to 7 floors.
# On 540 houses of Belgrade with a year this guess is right for 9 of 10 houses that it calls old
def year_of(t):
    m = re.search(r'\d{4}', str(t.get('start_date', ''))) or re.search(r'C(\d\d)', str(t.get('start_date', '')))
    return 0 if not m else int(m[0]) if len(m[0]) == 4 else int(m[1]) * 100 - 50
OLD = ('apartments', 'yes', 'residential', 'office', 'commercial', 'hotel', 'retail', 'house', 'terrace', 'civic', 'government', 'public')
if STYLE == 'world':
    for b in B:
        t, p = b['t'], b['p']; y = year_of(t)
        if 'tall' in b or p.geom_type != 'Polygon' or t.get('building') not in OLD: continue
        if y: b['classic'] = y < 1941 and b['lv'] <= 9; continue
        if not 2 <= b['lv'] <= 7 or not 80 < p.area < 2500: continue
        near = [B[i]['p'] for i in btree.query(p.buffer(0.6)) if B[i] is not b]
        b['classic'] = bool(near) and p.exterior.intersection(unary_union(near).buffer(0.6)).length > 0.12 * p.exterior.length
# --- Bent panel houses from corrections: entrances, passages, bays along every wall
for b in B:
    s = fix.get('series', {}).get(str(b['id']))
    if not s: continue
    c = [np.array(q) for q in b['corners']]; hw = s['arch_width'] / 2; b['walls'], b['pass'], b['open'], b['solid'], b['doors'] = [], [], [], [], []
    lines = {k: [(c[i], c[j]) for i, j in s[k]] for k in ('front', 'back', 'ends')}; gates = {k: [] for k in lines}
    for a in s['arches']:
        w = np.array(next(w for w in W if w['id'] == a)['l'].coords); q = {}
        for k in ('front', 'back'):               # the passage starts and ends on the walls
            n, e = min(((i, e) for i in range(len(lines[k])) for e in (w[0], w[-1])), key=lambda v: LineString(lines[k][v[0]]).distance(Point(v[1])))
            A, Z = lines[k][n]; u = (Z - A) / np.linalg.norm(Z - A); at_ = float((e - A) @ u); gates[k].append((n, at_)); q[k] = (A + u * at_, u)
        (F, u), (K_, _) = q['front'], q['back']; ax_ = (K_ - F) / np.linalg.norm(K_ - F) * 1.5
        b['open'].append(Polygon([F - u * hw, F + u * hw, K_ + u * hw, K_ - u * hw])); b['pass'].append(Polygon([F - u * hw - ax_, F + u * hw - ax_, K_ + u * hw + ax_, K_ - u * hw + ax_]))
        b['solid'] += [(F - u * hw, K_ - u * hw, 0), (K_ + u * hw, F + u * hw, 0)]
    for k in lines:
        for n, (A, Z) in enumerate(lines[k]):
            L = float(np.linalg.norm(Z - A)); u = (Z - A) / L; nrm = np.array([u[1], -u[0]]); f = [(at_, hw * 2 + 1.8, 'arch') for i, at_ in gates[k] if i == n]
            if k == 'front':
                for q in ent:
                    if LineString([A, Z]).distance(q) < 0.5: at_ = float((np.array([q.x, q.y]) - A) @ u); f.append((at_, 3.6, 'st')); b['doors'].append((A + u * at_, nrm))
            bays, x, left = [], 0.0, ''
            for at_, wd_, kind in sorted(f) + [(L, 0, '')]:
                g = at_ - wd_ / 2 - x; m = max(1, round(g / 3.4))
                for i in range(m):
                    if k == 'ends' or g < 1.6: t_ = 'x'
                    elif k == 'front': t_ = 'mural' if i == 0 and left == 'st' else ('w2', 'w3')[(i if i < m / 2 else m - 1 - i) % 2]
                    else: t_ = ('w2', 'l', 'w2', 'w3', 'w2', 'l', 'w2')[i % 7]
                    if g > 0.05: bays.append([t_, round(g / m, 3)])
                if wd_: bays.append([kind, wd_])
                x, left = at_ + wd_ / 2, kind
            b['walls'].append((A, Z, bays, k)); x = 0.0
            for at_ in sorted(at_ for i, at_ in gates[k] if i == n):
                b['solid'] += [(A + u * x, A + u * (at_ - hw), 0), (A + u * (at_ - hw), A + u * (at_ + hw), s['arch_height'])]; x = at_ + hw
            b['solid'].append((A + u * x, Z, 0))
say('long houses', sum('front' in b for b in B))

# --- Lamps and dashes along the streets, given to tiles by place
lamps, dashes = defaultdict(list), defaultdict(list)
tid = lambda x, y: (math.floor(x / TILE), math.floor(y / TILE))
lg = defaultdict(list)
for w in cars:
    h, l = w['t']['highway'], w['l']
    if w['bridge'] or l.length < 40 or h.startswith('motorway') or h == 'service' and w['pave'] in ('soil', 'gravel'): continue
    big = h != 'service'; off, step = w['hw'] + 1.0, (34 if big else 32)
    side = l.parallel_offset(off, 'right'); side = max(getattr(side, 'geoms', [side]), key=lambda s: s.length)
    d = 12
    while d < side.length:
        q = side.interpolate(d); d += step; c = (int(q.x // 20), int(q.y // 20))
        if any(math.dist((q.x, q.y), o) < 19 for i in (-1, 0, 1) for j in (-1, 0, 1) for o in lg[c[0]+i, c[1]+j]): continue
        lg[c].append((q.x, q.y)); n = l.interpolate(l.project(q)); lamps[tid(q.x, q.y)].append((q.x, q.y, math.atan2(n.x - q.x, -(n.y - q.y)), 8.5 if big else 6.0, w['hw']))
for x, y in fix.get('path_lamps', []):             # lamps by a footpath, turned to it
    l = min((w['l'] for w in W if w['k'] == 'foot'), key=lambda l: l.distance(Point(x, y))); n = l.interpolate(l.project(Point(x, y))); lamps[tid(x, y)].append((x, y, math.atan2(n.x - x, -(n.y - y)), 6.0, 1))
for w in cars:
    h, l = w['t']['highway'], w['l']
    if h in ('service', 'residential', 'living_street', 'unclassified') or h.endswith('_link') or w['pave']: continue
    one = w['t'].get('oneway') == 'yes'; n = max(2, round((2 * w['hw'] - 1) / 3.6)); offs = [(i - n / 2) * 3.6 for i in range(1, n)]
    for o in offs:
        s = l if abs(o) < 0.1 else l.parallel_offset(abs(o), 'left' if o > 0 else 'right')
        for s in getattr(s, 'geoms', [s]):
            d = 1.0
            while d + 3 < s.length:
                a, b = s.interpolate(d), s.interpolate(d + 3); d += 9
                lift_ = 0
                if w['bridge']: lift_ = np.interp([l.project(a), l.project(b)], w['s'], w['y'])
                dashes[tid(a.x, a.y)].append((a.x, a.y, b.x, b.y, lift_, w['bridge']))
# --- Traffic lights: the map has points on the roads, a post stands to the right of the road before each of them
signals = defaultdict(list)                       # tile -> posts
def make_signals():
    N = {e['id']: e for e in load('signals') if e['tags'].get('crossing:signals') != 'no' or e['tags'].get('highway') == 'traffic_signals'}
    pos = {n: loc(q) for e in roads for n, q in zip(e.get('nodes', []), e['geometry']) if q}; nb = defaultdict(list)
    for w in cars:
        o = w['t'].get('oneway', 'yes' if w['t'].get('junction') == 'roundabout' or w['t']['highway'] == 'motorway' else 'no')
        for a, b in zip(w['n'] or [], (w['n'] or [])[1:]): nb[a].append((b, w, o != '-1', o not in ('yes', '1', 'true'), 1)); nb[b].append((a, w, o not in ('yes', '1', 'true'), o != '-1', -1))
    def way(a, b): d = math.dist(pos[a], pos[b]) or 1; return (pos[b][0] - pos[a][0]) / d, (pos[b][1] - pos[a][1]) / d
    arms = lambda n: len({q[0] for q in nb[n] if q[1]['t']['highway'] != 'service'})
    def back(n, prev, far):
        """Nodes against the traffic: (node, distance from n), straight on where the road splits."""
        out, d = [(n, 0.0)], 0.0
        while True:
            d += math.dist(pos[n], pos[prev]); out.append((prev, d))
            if d > far: return out
            u = way(prev, n); c = [(sum(p * q for p, q in zip(way(q[0], prev), u)), q[0]) for q in nb[prev] if q[3] and q[0] != n]; c = max(c, default=(0, 0))
            if c[0] < 0.5: return out
            n, prev = prev, c[1]
    def near_junction(n, prev, far): return next((m for m, d in back(n, prev, far)[1:] if d <= far and arms(m) > 2), None)
    on = {n for n in N if n in nb and not all(q[1]['bridge'] for q in nb[n])}
    # lights that stand close belong to one crossroads and switch together
    group = {n: n for n in on}
    def root(n):
        while group[n] != n: n = group[n]
        return n
    ids = sorted(on); st = STRtree([Point(pos[n]) for n in ids])
    for n in ids:
        for q in st.query(Point(pos[n]).buffer(45), predicate='intersects'): group[root(ids[q])] = root(n)
    size = defaultdict(int)
    for n in ids: size[root(n)] += 1
    come = {}                                     # (node, node before it) -> way: where cars must stop
    for n in ids:
        t = N[n]['tags']; light = t.get('highway') == 'traffic_signals'; said = t.get('traffic_signals:direction')
        c = [q for q in nb[n] if q[3] and (q[1]['t']['highway'] != 'service' or arms(n) < 2)]
        if light and arms(n) < 3:
            # q[4] is 1 when the road was drawn from n to the neighbour, so cars from there go backward
            if said in ('forward', 'backward'): c = [q for q in c if (q[4] == -1) == (said == 'forward')]
            elif len(c) > 1:
                k = [q for q in c if any(o[2] and o[0] != q[0] and near_junction(n, o[0], 40) for o in nb[n])]      # a crossroads is ahead
                c = k or c
        elif not light: c = [q for q in c if size[root(n)] < 3 or not near_junction(n, q[0], 32)]                    # cars that leave the crossroads
        for q in c: come[n, q[0]] = q[1]
    posts = []; axis = {}
    for (n, prev), w in come.items():
        r = root(n); k = (w['hw'], -n)
        if r not in axis or k > axis[r][0]: u = way(prev, n); axis[r] = k, math.atan2(u[1], u[0])
    def side_of(n, u): return int(abs(math.cos(math.atan2(u[1], u[0]) - axis[root(n)][1])) < 0.7071) if root(n) in axis else 0
    def put(n, u, w, d, side, veh, man):
        x, y = pos[n][0] - u[0] * d, pos[n][1] - u[1] * d; one = not any(q[1] is w and q[3] and q[2] for q in nb[n]); wide = w['hw'] >= (4.4 if one else 6.4)
        posts.append((x, y, u[0], u[1], side * HAND, w['hw'], veh, (w['hw'] * (1.0 if one else 0.5)) if veh and side > 0 and wide and HAND > 0 else 0, man, side_of(n, u), root(n) * 7 % 60))
    stops = {}
    for (n, prev), w in come.items():
        b = back(n, prev, 45); hit = False
        for (m, d), (p, _) in zip(b[1:], b[2:]):
            if d > 45: break
            if (m, p) in come: hit = True; break
            if arms(m) > 2 and size[root(n)] > 2 and any(root(o) == root(n) for o in ids if o == m): hit = True; break
        if hit: continue                          # there is a light before this one
        if N[n]['tags'].get('highway') == 'crossing': d = 3.0
        elif arms(n) > 2: d = max([q[1]['hw'] for q in nb[n] if q[1] is not w and abs(sum(a * b for a, b in zip(way(n, q[0]), way(n, prev)))) < 0.8] + [3]) + 2.5
        else: d = 0.5
        if N[n]['tags'].get('highway') != 'crossing' and d > math.dist(pos[n], pos[prev]): d = math.dist(pos[n], pos[prev]) * 0.9
        stops[n, prev] = d
    for n in ids:
        if N[n]['tags'].get('highway') != 'crossing' and N[n]['tags'].get('crossing') != 'traffic_signals': continue
        c = [q for q in nb[n] if q[1]['t']['highway'] != 'service'] or nb[n]
        if not c: continue
        # two posts, each on the side from which cars come
        q = next((q for q in c if q[3]), c[0]); u = way(q[0], n); two = any(o[2] and o[3] for o in c); w = q[1]
        put(n, u, w, 3.0, 1, (n, q[0]) in stops, 1); o = next((o for o in c if o[3] and o[0] != q[0]), None) if two else None
        if o: v = way(o[0], n); put(n, v, o[1], 3.0, 1, (n, o[0]) in stops, 1)
        else: put(n, u, w, 3.0, -1, (n, q[0]) in stops and w['hw'] >= 4.4, 1)
        for k in ((n, q[0]), (n, o[0]) if o else None): stops.pop(k, None)
    for (n, prev), d in stops.items(): put(n, way(prev, n), come[n, prev], d, 1, True, 0)
    for p in posts: signals[tid(p[0], p[1])].append(p)
    say('traffic lights', len(posts), 'posts,', sum(p[6] for p in posts), 'for cars,', sum(p[8] for p in posts), 'for people, crossroads', len(size))
make_signals()
# --- Bus and tram stops. A stop has an edge point on its road, the direction out of the road and the direction of the traffic there
STOPS = []
def make_stops():
    E = load('stops'); routes = defaultdict(set); lines_ = []; pts = []; roofs = []
    for e in E:
        t = e['tags']
        if 'route' in t:
            if not t.get('ref'): continue
            for m in e['members']:
                if m['type'] == 'node' and ('platform' in m['role'] or 'stop' in m['role']): routes[m['ref']].add(t['ref'])
            for m in e['members']:
                if m['type'] == 'way' and len([q for q in m.get('geometry', []) if q]) > 1: lines_.append((t['ref'], t['route'], LineString([loc(q) for q in m['geometry'] if q])))
            continue
        if e['type'] == 'node': p = loc(e)
        elif 'bounds' in e: b = e['bounds']; p = loc({'lon': (b['minlon'] + b['maxlon']) / 2, 'lat': (b['minlat'] + b['maxlat']) / 2})
        else: continue
        if t.get('amenity') == 'shelter': roofs.append(p); continue
        if any(k.startswith('disused') or k.startswith('abandoned') for k in t) or t.get('highway') == 'disused' or (t.get('train') == 'yes' or t.get('subway') == 'yes' or t.get('railway') == 'platform') and t.get('bus') != 'yes' and t.get('tram') != 'yes': continue
        rank = (t.get('railway') == 'tram_stop') * 2 + (e['type'] != 'node') + (t.get('highway') != 'bus_stop') * 0.5
        pts.append((rank, e['id'], p, t))
    lt = STRtree([q[2] for q in lines_]); near = {}
    for rank, id_, p, t in sorted(pts, key=lambda q: q[:2]):
        tram = t.get('railway') == 'tram_stop' or t.get('tram') == 'yes' and t.get('bus') != 'yes' and t.get('highway') != 'bus_stop'; at = Point(p); name = MODERN and (t.get('name:en') or t.get('int_name')) or t.get('name', '')
        # the same stop drawn twice: a platform and a point, or a point on the rails
        same = [s for s in STOPS if math.dist(s['p'], p) < (45 if rank >= 2 else 25 if rank >= 1 else 9) and (rank < 2 or s['name'] == name or math.dist(s['p'], p) < 20)]
        if same:
            for s in same[:1]: s['refs'] |= routes[id_]; s['name'] = s['name'] or name
            continue
        c = [(l.distance(at) + (9 if w['t']['highway'] == 'service' else 0) + (6 if w['t']['highway'].endswith('_link') else 0), k) for k in ctree.query(at.buffer(32)) for w in [cars[k]] for l in [w['l']] if not w['bridge'] and not w['t']['highway'].startswith('motorway')]
        if tram: c += [(tracks[k]['l'].distance(at) - 1, -1 - k) for k in ttree.query(at.buffer(12)) if tracks[k]['tram'] and not tracks[k]['bridge']]
        if not c or min(c)[0] > 40: near['no road'] = near.get('no road', 0) + 1; continue
        k = min(c)[1]; w = cars[k] if k >= 0 else tracks[-1 - k]; l = w['l']; s = min(max(l.project(at), 0.5), max(l.length - 0.5, 0.5)); q = l.interpolate(s); a, b = l.interpolate(max(s - 1.5, 0)), l.interpolate(min(s + 1.5, l.length)); d = math.dist(a.coords[0], b.coords[0])
        if d < 0.1: continue
        u = ((b.x - a.x) / d, (b.y - a.y) / d); side = u[0] * (p[1] - q.y) - u[1] * (p[0] - q.x)          # above zero: to the left of the line
        if abs(side) < 1.2: side = 1 if any(s_['name'] == name and s_['w'] is w and s_['side'] < 0 and math.dist(s_['p'], p) < 90 for s_ in STOPS) else -HAND     # drawn on the road itself
        n = (-u[1], u[0]) if side > 0 else (u[1], -u[0]); o = w['t'].get('oneway')
        go = u if o in ('yes', '1') else (-u[0], -u[1]) if o == '-1' or side * HAND > 0 else u
        refs = set(routes[id_])
        if not refs: refs = {lines_[k][0] for k in lt.query(q.buffer(9), predicate='intersects') if (lines_[k][1] == 'tram') == tram}
        roof = t.get('shelter') == 'yes' or t.get('covered') == 'yes' or 'shelter' not in t and t.get('bench') == 'yes' or any(math.dist(r, p) < 20 for r in roofs)
        STOPS.append({'id': id_, 'p': p, 'q': (q.x, q.y), 'n': n, 'u': go, 'hw': w['hw'], 'w': w, 'side': side, 'name': name, 'refs': refs, 'roof': roof, 'bench': t.get('bench') == 'yes', 'tram': tram})
    say('stops', len(STOPS), 'with a roof', sum(s['roof'] for s in STOPS), 'with a name', sum(bool(s['name']) for s in STOPS), 'with routes', sum(bool(s['refs']) for s in STOPS), 'trams', sum(s['tram'] for s in STOPS), near)
make_stops(); stopt = STRtree([Point(s['q']) for s in STOPS])
def choose_start():
    """A straight quiet street near the center: three cars by its edge, the player beside them. Written into the file of the city."""
    best = None; busy = unary_union([w['l'].buffer(w['hw']) for w in cars if w['bridge'] and w['l'].distance(Point(0, 0)) < 2500])
    kinds = {'residential': 0, 'unclassified': 0, 'living_street': 60, 'tertiary': 60, 'secondary': 250, 'service': 300, 'primary': 500}
    for span, far_ in ((90, 1200), (60, 2500), (35, 5000)):
        for w in cars:
            cost0 = kinds.get(w['t']['highway'])
            if cost0 is None or w['bridge'] or w['t'].get('access') in ('private', 'no') or w['l'].distance(Point(0, 0)) > far_: continue
            for s in np.arange(4, w['l'].length - span - 4, 12.0):
                a, m, z = [np.array(w['l'].interpolate(s + span * k).coords[0]) for k in (0, 0.5, 1)]; u = (z - a) / (np.linalg.norm(z - a) or 1); cost = cost0 + float(np.linalg.norm(a))
                if np.linalg.norm(z - a) < span * 0.997 or best and cost >= best[0]: continue
                if w['t'].get('oneway') == '-1': a, u = z, -u
                l = LineString([a, a + u * span]); right = np.array([u[1], -u[0]]) * HAND; spots = LineString([a + u * 6 + right * w['hw'], a + u * 26 + right * w['hw']]).buffer(2.0)
                if abs(float(hy(*(a + u * 26)) - hy(*a))) > 1.5 or l.buffer(25).intersects(busy) or any(B[k]['p'].distance(l) < w['hw'] + 1.5 for k in btree.query(l.buffer(w['hw'] + 2))) or stopt.query(spots.buffer(8)).size: continue
                if any(v is not w and spots.intersects(v['l'].buffer(v['hw'])) for v in (cars[k] for k in ctree.query(spots.buffer(8)))) or any(p.intersects(spots) for p in water if p.distance(Point(a)) < 60): continue
                best = (cost, a, u, right, w, span)
        if best: break
    if not best: raise SystemExit('No street for the start near the center, choose another place')
    _, a, u, right, w, span = best; lane = 0 if w['t'].get('oneway') in ('yes', '1', '-1') else w['hw'] / 2; turn = round(math.atan2(u[0], -u[1]), 4); pt = lambda f, r_: [round(float(v), 2) for v in a + u * f + right * r_]
    SPEC['cars'] = [{'kind': k, 'at': pt(20 - 7 * i, w['hw'] - 1.15), 'turn': turn} for i, k in enumerate(('fusion', 'creta', 'lada') if MODERN else ('lada', 'fusion', 'creta'))]
    posts_ = [q[:2] for k in lamps for q in lamps[k]]; free_ = lambda f: min([math.dist(pt(f, w['hw'] + 1.0), q) for q in posts_], default=9) > 2      # not into a lamp post
    SPEC['walker'] = {'at': pt(max((15.5, 13.5, 17.5, 11.5, 19.5), key=lambda f: (free_(f), -abs(f - 15.5))), w['hw'] + 1.0), 'turn': round((turn + math.pi) % math.tau, 4)}; SPEC['street'] = {'at': pt(min(30, span * 0.4), lane), 'to': pt(span, lane)}
    file = f'{ROOT}/game/cities/{CITY}.json'
    with open(file + '.tmp', 'w', encoding='utf-8') as f: json.dump(SPEC, f, ensure_ascii=False, indent='\t')
    os.replace(file + '.tmp', file)
    say('start:', w['t'].get('name:en') or w['t'].get('name', 'a street without a name'), w['t']['highway'], 'at', SPEC['walker']['at'])
if 'cars' not in SPEC and __name__ == '__main__': choose_start()
order = lambda r: sorted(r, key=lambda s: (int(''.join(c for c in s if c.isdigit()) or 9999), s))
def place_stops(tile, solid, foot):
    """Finds a free place for every stop close to this tile: [(stop, middle of the place, shelter or not, sign)] and the pavements."""
    out, pads = [], []
    for k in stopt.query(tile.buffer(22)):
        s = STOPS[k]; (x, y), n, u = s['q'], s['n'], s['u']; found = None
        # x_ along the traffic, y_ out of the road
        rect = lambda a0, a1, b0, b1: Polygon([(x + u[0] * a + n[0] * b, y + u[1] * a + n[1] * b) for a, b in ((a0, b0), (a1, b0), (a1, b1), (a0, b1))])
        spots = sorted((abs(d) * 0.35 + o + (0.01 if d > 0 else 0), d, s['hw'] + o) for d in (0, 3, -3, 6, -6, 9, -9, 13, -13, 18, -18) for o in np.arange(0.2, 9, 0.6))
        if s['roof']:
            best = 99
            for cost, d, o in spots:
                if cost >= best: break
                if solid.intersects(rect(d - 3.3, d + 3.3, o + 0.1, o + 3.3)): continue
                cost += 0.5 * rect(d - 2.3, d + 2.3, o + 1.5, o + 3.1).intersection(foot).area / 7 * 3
                if cost < best: best, found = cost, (d, o, True)
        if not found: found = next(((d, o, False) for cost, d, o in spots if not solid.intersects(rect(d - 1.7, d + 1.7, o + 0.1, o + 1.8))), None)
        if not found: continue
        d, o, roof = found; L, deep = (3.6, 3.4) if roof else (2.6, 1.9); pads.append(rect(d - L, d + L, o - 3.0, o + deep))
        at = lambda a, b: (x + u[0] * (d + a) + n[0] * (o + b), y + u[1] * (d + a) + n[1] * (o + b)); out.append((s, at(0, 2.3 if roof else 1.35), roof, at(2.9 if roof else 1.3, 0.55), rect(d - 2.4, d + 2.4, o + 1.2, o + 3.3) if roof else rect(d - 1, d + 1.6, o + 0.3, o + 1.8)))
    return out, pads

wtree = STRtree([w['l'] for w in W]); ptree = STRtree(parks); woodt = STRtree(wood); watert = STRtree(water); playt = STRtree(play); pitcht = STRtree(pitch); streamt = STRtree(streams); bart = STRtree([b[1] for b in barrier]); railt = STRtree(rails)
own = [Polygon(p['polygon'] if 'polygon' in p else [px(q) for q in p['polygon_px']]).buffer(0.8).buffer(-0.8) for p in fix.get('parking', [])]
strips = [g for i, (p, g) in enumerate(zip(fix.get('parking', []), own)) if i > 1 or p.get('strip')]
ways_by_id = {w['id']: w for w in W}
def own_parking():
    ex = []
    for p, g in zip(fix.get('parking', []), own):
        ex.append(g)
        if 'to_way' in p:
            l = ways_by_id[p['to_way']]['l']; near = [l.interpolate(l.project(Point(c))) for c in g.exterior.coords]
            ex.append(unary_union([g, LineString(near)]).convex_hull if p['id'] != 'layby_street' else Polygon([px(q) for q in p['polygon_px']] + [(q.x, q.y) for q in near[::-1]]).buffer(0))
    return ex
OWN = own_parking()
mid = unary_union([LineString([px(q) for q in l]).buffer(2.7) for l in fix.get('lanes_px', [])])      # lanes between parked cars

# --- Cars on the soil by the houses of a town: patches of mud, two ruts under every place
MUD, RUTS, PADS = [], [], defaultdict(list)
def mud():
    busy = STRtree([w['l'].buffer(w['hw'] + 0.4) for w in W]); lawn = STRtree(play + pitch + parks + water + own + [Point(m['at']).buffer(m['clear']) for m in fix.get('monuments', [])])
    taken = STRtree([]); got = []
    for b in B:
        if 'front' not in b: continue
        d, f, o, _ = b['front']; r = random.Random(b['id']); f0 = np.array(f.interpolate(0.5, normalized=True).coords[0]); ways = [cars[q] for q in drive_tree.query(f.buffer(26)) if cars[q]['t']['highway'] in ('service', 'residential', 'living_street') and not cars[q]['bridge']]
        for w in ways:
            l = w['l']; s = r.uniform(0, 6); run = 0
            while s < l.length - 3:
                q = np.array(l.interpolate(s).coords[0]); e = np.array(l.interpolate(s + 0.5).coords[0]) - q; e /= np.linalg.norm(e); n = np.array([-e[1], e[0]]); n = n if n @ d > 0 else -n
                if run == 0: run = r.choice((2, 3, 3, 4, 5, 6)); s += r.uniform(3, 14); continue
                s += 2.75; run -= 1
                if n @ d < 0.75 or (q - f0) @ d < 3 or f.distance(Point(q)) > 24: run = 0; continue        # only along the house, on the side without the pavement
                deep = r.uniform(4.6, 5.6); at_ = lambda x, y: q + e * x + n * (w['hw'] + y); pad = Polygon([at_(-1.4, -.6), at_(1.4, -.6), at_(1.4 + r.uniform(-.2, .3), deep), at_(-1.4 - r.uniform(-.2, .3), deep + r.uniform(-.4, .4))])
                core = Polygon([at_(-1.3, .5), at_(1.3, .5), at_(1.3, deep), at_(-1.3, deep)])
                if any(core.intersects(busy.geometries[i]) for i in busy.query(core)) or any(core.distance(lawn.geometries[i]) < 1 for i in lawn.query(core.buffer(1))) or any(B[i]['p'].distance(core) < 2 for i in btree.query(core.buffer(2))) or any(core.distance(g) < .05 for g in got[-40:]): run = 0; continue
                got.append(core.buffer(-.1)); MUD.append(pad.buffer(0.7).buffer(-0.45)); lean = r.uniform(-.25, .25)
                for x in (-.68, .68):
                    line = LineString([at_(x + lean * 1.6, -.5), at_(x + lean * .6, 1.0), at_(x, 2.4), at_(x + r.uniform(-.08, .08), deep - r.uniform(.2, .8))]); RUTS.append(line.buffer(r.uniform(.13, .19)))
                    if r.random() < .4: RUTS.append(LineString([at_(x + lean * 2.6 + .3, -.4), at_(x + .35, 1.6), at_(x + .22, 3.2)]).buffer(.11))      # somebody turned here
                if r.random() < .55: c = at_(0, 2.45 + r.uniform(-.1, .2)); PADS[tid(*c)].append((c, math.atan2(-n[0], n[1]) + r.uniform(-.05, .05)))
    say('places on the soil', len(MUD))
if TOWN: mud()
mudt, rutt = STRtree(MUD), STRtree(RUTS)

# --- Roads of soil have ruts here and there, roads of slabs have joints
def ruts(w):
    """Pieces of a soil road with ruts: [from, to] along it. The same in every tile."""
    r = random.Random(w['id']); L = w['l'].length; out = []; s = r.uniform(4, 30)
    while s + 6 < L: e = min(s + r.uniform(10, 34), L - 1); out.append((s, e)); s = e + r.uniform(14, 55)
    return out
def rut_shapes(w, a, e):
    """Two wavy strips under the wheels and a few holes between them."""
    r = random.Random(w['id'] * 31 + int(a)); l = w['l']; n = max(int((e - a) / 1.5), 3); out = []; x = np.linspace(a, e, n + 1); f = r.uniform(0, 6)
    p = shapely.get_coordinates(shapely.line_interpolate_point(l, x)); d = shapely.get_coordinates(shapely.line_interpolate_point(l, np.minimum(x + 1, l.length))) - shapely.get_coordinates(shapely.line_interpolate_point(l, np.maximum(x - 1, 0))); d /= np.maximum(np.hypot(*d.T), 1e-6)[:, None]; m = np.stack([-d[:, 1], d[:, 0]], 1)
    for side in (-0.72, 0.72):
        o = side + 0.14 * np.sin(x * 0.31 + f) + np.array([r.uniform(-.05, .05) for _ in x]); q = p + m * o[:, None]; out += [LineString(q[k:k + 2]).buffer(r.uniform(.15, .27), quad_segs=2) for k in range(n)]
    for k in range(n + 1):
        if r.random() < .16: out.append(shapely.affinity.rotate(shapely.affinity.scale(Point(p[k] + m[k] * r.uniform(-1.1, 1.1)).buffer(1, quad_segs=3), r.uniform(.3, .7), r.uniform(.25, .45)), r.uniform(0, 180)))
    return out

# --- One tile ---------------------------------------------------------------
R256 = lambda a: np.round(np.asarray(a, np.float64) * 256) / 256
def slab_joints(w):
    """The joints across a road of slabs: the distance along it, the middle, the direction across. Slabs of 6 m or of 3 m."""
    l = w['l']; step = 6.0 if w['t'].get('surface') == 'concrete' else 3.0
    for s in np.arange(step / 2, l.length - .3, step):
        a, b = np.array(l.interpolate(s - .2).coords[0]), np.array(l.interpolate(s + .2).coords[0]); n = np.array([a[1] - b[1], b[0] - a[0]]); n /= max(np.linalg.norm(n), 1e-6)
        yield s, (a + b) / 2, n, step

def wear(rough, tile, G):
    """Old slabs: (wide joints that grow grass, pieces broken out of the corners and edges). Every joint has its own random numbers,
    so a tile and its neighbour break the same corners."""
    seams, chips = [], []; near = tile.buffer(20)
    for w in rough:
        if w['pave'] != 'slabs' or not w['l'].intersects(near): continue
        hw = w['hw'] + .7
        if w['hw'] > 1.4: seams.append(w['l'].intersection(near).buffer(.03 + (w['id'] % 7) * .015, cap_style='flat'))     # two slabs side by side
        for k, (s, m, n, step) in enumerate(slab_joints(w)):
            if not near.contains(Point(m)): continue
            r = np.random.default_rng((w['id'] * 7919 + k) % 2 ** 32); t = np.array([-n[1], n[0]]); wd = r.uniform(.03, .22)
            if wd > .08: seams.append(LineString([m - n * hw, m + n * hw]).buffer(wd / 2, cap_style='flat'))
            for _ in range(3):
                hit, u, v, size = r.random(), r.uniform(-1, 1), r.uniform(-.4, .4), r.uniform(.2, .7) * (2.2 if r.random() < .12 else 1)
                if hit < .33:
                    o = m + n * u * w['hw'] + t * v; a_ = np.sort(r.uniform(0, 2 * np.pi, 7)); rad = size * r.uniform(.45, 1, 7)
                    chips.append(Polygon(o + np.stack([np.cos(a_) * rad, np.sin(a_) * rad], 1)).buffer(0))
    return shapely.union_all(seams, **G) if seams else Polygon(), shapely.union_all(chips, **G) if chips else Polygon()

def broken(ws, tile, G):
    """Old asphalt: (potholes, bites of the edges where the asphalt became earth). Every 4 m of a road has its own random numbers."""
    holes, bites = [], []; near = tile.buffer(20)
    def blob(o, size, r):
        a_ = np.sort(r.uniform(0, 2 * np.pi, 8)); rad = size * r.uniform(.5, 1, 8)
        return Polygon(o + np.stack([np.cos(a_) * rad, np.sin(a_) * rad], 1)).buffer(0)
    for w in ws:
        k = decay(w)
        if k < .3 or not w['l'].intersects(near): continue
        l = w['l']
        for j, s in enumerate(np.arange(2.0, l.length - 1.0, 4.0)):
            a, b = np.array(l.interpolate(s - .2).coords[0]), np.array(l.interpolate(s + .2).coords[0]); m = (a + b) / 2
            if not near.contains(Point(m)): continue
            n = np.array([a[1] - b[1], b[0] - a[0]]); n /= max(np.linalg.norm(n), 1e-6); t = np.array([-n[1], n[0]]); r = np.random.default_rng((w['id'] * 104729 + j) % 2 ** 32)
            hit, u, v, size = r.random(), r.uniform(-.75, .75), r.uniform(-1.5, 1.5), r.uniform(.3, .8) * (1 + k)
            if hit < (k - .25) * .45: holes.append(blob(m + n * u * w['hw'] + t * v, size, r))
            for side in (-1, 1):
                hit, v, size = r.random(), r.uniform(-1.5, 1.5), r.uniform(.4, 1.1) * k * 1.6
                if hit < (k - .2) * .7: bites.append(blob(m + n * side * w['hw'] + t * v, size, r))
    return shapely.union_all(holes, **G) if holes else Polygon(), shapely.union_all(bites, **G) if bites else Polygon()

def cracks(rough):
    """Thin broken lines over the slabs, from a joint into the slab."""
    out = []
    for w in rough:
        if w['pave'] != 'slabs': continue
        for k, (s, m, n, step) in enumerate(slab_joints(w)):
            r = np.random.default_rng((w['id'] * 6007 + k) % 2 ** 32)
            if r.random() > .45: continue
            t = np.array([-n[1], n[0]]) * (1 if r.random() < .5 else -1); p = m + n * r.uniform(-.9, .9) * w['hw']; pts = [p]; d = t
            for _ in range(r.integers(2, 5)):
                ang = r.uniform(-.7, .7); d = np.array([d[0] * np.cos(ang) - d[1] * np.sin(ang), d[0] * np.sin(ang) + d[1] * np.cos(ang)]); p = p + d * r.uniform(.3, .9); pts.append(p)
            out.append(LineString(pts))
    return out

def polys_l(g):
    return [q for q in getattr(g, 'geoms', [g]) if q.geom_type == 'LineString' and not q.is_empty]

def drape(g, up, ox, oy):
    """Cuts a region by the terrain grid and triangulates it, so all layers share one surface."""
    vs, ix, seen = [], [], {}; parts = polys(g)
    if not parts: return None
    tr = STRtree(parts); shapely.prepare(parts)
    def put(x, y):
        q = (round(x, 3), round(y, 3))
        if q not in seen: seen[q] = len(vs); vs.append(q)
        return seen[q]
    sizes = [(ox + i * CELL, oy + j * CELL, CELL) for i in range(TILE // CELL) for j in range(TILE // CELL)]
    if near_wall((ox, oy, ox + TILE, oy + TILE)):
        sizes = [(x + i, y + j, 1) for x, y, s in sizes for i in range(4) for j in range(4) if near_wall((x, y, x + 4, y + 4))] + [s for s in sizes if not near_wall((s[0], s[1], s[0] + 4, s[1] + 4))]
    if near_gorge((ox, oy, ox + TILE, oy + TILE)):
        fine = [near_gorge((x, y, x + z, y + z)) for x, y, z in sizes]; sizes = [(x + i, y + j, 1) for (x, y, z), f in zip(sizes, fine) if f for i in range(z) for j in range(z)] + [q for q, f in zip(sizes, fine) if not f]
    a = np.array(sizes, float); cs = shapely.box(a[:, 0], a[:, 1], a[:, 0] + a[:, 2], a[:, 1] + a[:, 2])
    full = np.zeros(len(cs), bool); ci, pi = tr.query(cs, predicate='covered_by'); full[ci] = True
    for m in np.nonzero(full)[0]:
        x, y, s = sizes[m]; p = [put(x, y), put(x + s, y), put(x + s, y + s), put(x, y + s)]; ix.extend((p[0], p[2], p[1], p[0], p[3], p[2]))
    ci, pi = tr.query(cs, predicate='intersects')
    rest = ~full[ci]; ci, pi = ci[rest], pi[rest]
    for piece in shapely.intersection(cs[ci], np.array(parts, dtype=object)[pi]) if len(ci) else []:
        for p in polys(piece):
            n = len(p.exterior.coords)
            for s in ([p] if n == 4 and not p.interiors else shapely.constrained_delaunay_triangles(p).geoms):
                s = list(s.exterior.coords)[:3]; ar = (s[1][0]-s[0][0])*(s[2][1]-s[0][1]) - (s[2][0]-s[0][0])*(s[1][1]-s[0][1])
                if abs(ar) < 1e-5: continue
                if ar < 0: s = [s[0], s[2], s[1]]
                ix.extend(put(*q) for q in (s[0], s[2], s[1]))
    if not ix: return None
    va = np.array(vs); y = hy(va[:, 0], va[:, 1]) + (up(va[:, 0], va[:, 1]) if callable(up) else up); e = 1.0
    hn = (lambda x, y: bil(H, x, y) - gorge(x, y)) if near_gorge((ox, oy, ox + TILE, oy + TILE)) else lambda x, y: bil(H, x, y)
    nx = (hn(va[:, 0]-e, va[:, 1]) - hn(va[:, 0]+e, va[:, 1])) / (2*e); ny = (hn(va[:, 0], va[:, 1]-e) - hn(va[:, 0], va[:, 1]+e)) / (2*e)
    nn = np.stack([nx, np.ones_like(nx), -ny], 1); nn /= np.linalg.norm(nn, axis=1)[:, None]
    return np.stack([va[:, 0] - ox, y, -(va[:, 1] - oy)], 1), nn, np.array(ix)

class Pack:
    def __init__(s): s.parts, s.at, s.idx = [], 0, {}
    def add(s, name, a, ty):
        if ty == '<f4': a = R256(a)
        b = np.asarray(a).astype(ty).tobytes(); s.idx[name] = [s.at, len(b)]; s.parts.append(b); s.at += len(b)
    def save(s, path, info):
        info['arrays'] = s.idx; j = json.dumps(info, ensure_ascii=False, separators=(',', ':')).encode()
        body = struct.pack('<I', len(j)) + j + b''.join(s.parts); open(path, 'wb').write(struct.pack('<I', len(body)) + zlib.compress(body, 6))

def custom_house(b, ox, oy, by):
    """A house described in the corrections: every part has its height, color and walls."""
    s = fix['houses'][str(b['id'])]; c = b['corners'][::-1] if s.get('reverse') else b['corners']; out = []; vol = []; pt = lambda k: [round(c[k][0] - ox, 2), round(c[k][1] - oy, 2)]
    for p in s['parts']:
        k = p['corners']; given = {(w[0], w[1]): w[2] for w in p['walls']}; skip = set(); walls_ = []
        for (a, z), bays in given.items():
            walls_.append({'a': pt(a), 'b': pt(z), 'bays': bays}); i, n = k.index(a), len(k)
            while k[i] != z: skip.add((k[i], k[i - 1])); i = (i - 1) % n
        for i in range(len(k)):
            e = (k[i], k[i - 1])
            if e in skip or abs(k[i] - k[i - 1]) not in (1, len(c) - 1): continue      # inner edges are hidden
            L = math.dist(c[e[0]], c[e[1]]); bays, x, n = [], 0, 0
            while x + s['default'][n % len(s['default'])][1] <= L + 1: q = s['default'][n % len(s['default'])]; bays.append(q); x += q[1]; n += 1
            walls_.append({'a': pt(e[0]), 'b': pt(e[1]), 'bays': bays or [['x', L]]})
        g = orient(Polygon([c[i] for i in k]), 1.0); roof = [[round(v, 2) for v in (x - ox, y - oy)] for t in shapely.constrained_delaunay_triangles(g).geoms for x, y in list(orient(t, 1.0).exterior.coords)[:3]]
        out.append({'levels': p['levels'], 'color': p['color'], 'walls': walls_, 'roof': roof}); vol.append((g, by - 3, by + s['ground'] + p['levels'] * s['level'] + 0.6, tuple(int(v * 255) for v in p['color'])))
    if 'gallery' not in s: return {'ground': s['ground'], 'level': s['level'], 'parts': out, 'look': s['look'], 'porches': [pt(a) + pt(z) + [t] for a, z, t in s['porches']]}, [], vol
    blocks = []; g = s['gallery']; line = [c[i] for i in g['line']]; ww = [0.97, 0.97, 0.95]
    body = b['p']; path = LineString(line).parallel_offset(g['depth'] - 0.3, 'left' if not body.contains(LineString(line).parallel_offset(1.0, 'left').interpolate(0.5, normalized=True)) else 'right', join_style='mitre'); pc = list(path.coords)
    for a, z in zip(pc, pc[1:]):
        L = math.dist(a, z); u = ((z[0] - a[0]) / L, (z[1] - a[1]) / L); yaw = round(math.atan2(u[1], u[0]), 4); m = ((a[0] + z[0]) / 2, (a[1] + z[1]) / 2)
        q = LineString(line).interpolate(LineString(line).project(Point(m))); r = math.dist(m, (q.x, q.y)); inn = ((q.x - m[0]) / r, (q.y - m[1]) / r)
        roof = (m[0] + inn[0] * (r / 2 - 0.15), m[1] + inn[1] * (r / 2 - 0.15)); h = g['top'] - g['bottom']
        blocks.append([round(roof[0] - ox, 2), round(by + g['bottom'] + h / 2, 2), round(oy - roof[1], 2), yaw, round(L, 2), h, round(r + 0.3, 2), 'granite']); n = max(1, round(L / g['step']))
        for i in range(n + 1): x, y = a[0] + (z[0] - a[0]) * i / n, a[1] + (z[1] - a[1]) * i / n; low = float(hy(x, y)) - 0.4; blocks.append([round(x - ox, 2), round((by + g['bottom'] + low) / 2, 2), round(oy - y, 2), yaw, 0.55, round(by + g['bottom'] - low, 2), 0.55, 'granite'])
    return {'ground': s['ground'], 'level': s['level'], 'parts': out}, blocks, vol

LOOKS = {'p43': (1.1, 2.8, (150, 190, 168)), 'kope': (1.1, 2.8, (168, 172, 162)), 'green': (4.0, 2.95, (196, 206, 190)), 'brick': (0, 3.3, (74, 42, 36)), 'shop': (1.5, 5.1, (184, 189, 194))}     # ground floor, level, color from afar
def look_house(b, p, s):
    """A house made by a photo. Bays come from the corrections, or from the length and the direction of a wall."""
    c = b['corners'] or list(p.exterior.coords)[:-1]; n = len(c); look = s['look']; at_ = {}
    if Polygon(c).exterior.is_ccw: ring = list(range(n))
    else: ring = list(range(n))[::-1]
    skip, out = set(), []
    for w in s.get('walls', []):
        a, z = w[0], w[1]; out.append((a, z, w[2], '')); i = ring.index(a)
        while ring[i] != z: skip.add(ring[i]); i = (i + 1) % n
    r = p.minimum_rotated_rectangle; q = list(r.exterior.coords); e = max(((np.array(q[i + 1]) - q[i]) for i in range(4)), key=np.linalg.norm); e = e / np.linalg.norm(e)
    def fill(pat, L):
        o, x, i = [], 0.0, 0
        while x + pat[i % len(pat)][1] * 0.6 < L: o.append(pat[i % len(pat)]); x += pat[i % len(pat)][1]; i += 1
        return o or [['x', L]]
    for i, a in enumerate(ring):
        if a in skip: continue
        z = ring[(i + 1) % n]; v = np.array(c[z]) - c[a]; L = float(np.linalg.norm(v)); side = abs(float(v @ e)) / L > 0.7; k = min(a, z) if abs(a - z) == 1 else n - 1; col = ''
        if look == 'p43': bays = [['x', L]]; col = 'end'
        elif look == 'kope':
            half = [['x', 4.4], ['w2', 2.9], ['sl', 1.3], ['bk', 3.6], ['w3', 3.4], ['bk', 3.6]]; bays = [['x', 4.2], ['ds', 5.4], ['x', 3.8]] if not side and L > 9 else [['x', L]] if L < 4 else [['w2', 2.8], ['sl', 1.2]] if L < 7 else fill(half, L / 2) + fill(half, L / 2)[::-1] if L > 20 else fill([['bk', 3.6], ['w2', 3.1], ['w3', 3.4], ['bk', 3.6]], L)
        elif look == 'green':
            g = k in s['green']; col = 'green' if g else 'white'
            if L < 3: bays = [['x', L]]; col = 'white' if side else 'sage'
            elif not side and L > 9: bays = [['x', L * .3], ['w1', L * .2], ['w1', L * .2], ['x', L * .3]]
            elif g: bays = fill([['wa', 4.5]], L) if L > 9 else fill([['wa', 3.4], ['dg', 2.6]], L)
            elif s.get('glass'): bays = fill([['dg', 2.9], ['w1', 2.5]], L)
            elif L > 12: bays = [['wa', 2.8], ['dg', 3.6], ['wa', 2.8], ['op', 5.0]]
            else: bays = [['wa', 3], ['dg', 3.8], ['wa', 3]] if L > 8 else [['op', 3.4], ['wa', 3]] if L > 6 else [['op', L]]
        else: bays = [['x', L]] if L < 25 or not side else [['x', 3.0]] + [['bw', 3.0]] * round((L - 6) / 3) + [['x', 3.0]]
        out.append((a, z, bays, col))
    doors = []
    for q in ent:
        if p.exterior.distance(q) > 1.2: continue
        a, z, *_ = min((w for w in out if math.dist(c[w[0]], c[w[1]]) > 2.5), key=lambda w: LineString([c[w[0]], c[w[1]]]).distance(q)); A = np.array(c[a]); v = np.array(c[z]) - A; L = float(np.linalg.norm(v)); v /= L
        doors.append((A + v * min(max(float((np.array([q.x, q.y]) - A) @ v), 1.6), L - 1.6), np.array([v[1], -v[0]])))
    return [(c[a], c[z], bays, col) for a, z, bays, col in out], doors

def stairs_fit(p, at_, n):
    """How to put a staircase behind a door: [mirrored, left wing, right wing, lift] of the landings, or None if the house is too narrow.
    lift: the shaft of a lift fits behind the landings, game/scripts/lift.gd.
    The numbers repeat game/scripts/stairs.gd: the lane from the door, the flights to the right of it, the landings with doors behind them."""
    u = np.array([-n[1], n[0]]); room = p.buffer(0.1, join_style='mitre')
    if not room.contains(Point(at_ - n * 0.3)): return None
    rect = lambda x0, x1, z0, z1: Polygon([at_ + u * x - n * z for x, z in ((x0, z0), (x1, z0), (x1, z1), (x0, z1))])
    for left, right in ((1, 1), (1, 0), (0, 1), (0, 0)):
        for flip in (0, 1):
            k = -1 if flip else 1
            if room.contains(unary_union([rect(-0.85 * k, 2.25 * k, 0.0, 4.3), rect((-0.85 - 1.2 * left) * k, (2.25 + 1.2 * right) * k, 4.2, 6.9)])): return [flip, left, right, int(room.contains(rect(-0.75 * k, 0.95 * k, 6.8, 8.8)))]
    return None

def near_ent(p):
    return [ent[i] for i in etree.query(p.buffer(1.2)) if p.exterior.distance(ent[i]) < 1.2]

def road_gap(a, z):
    """How far the middle of a wall is from the nearest road for cars, at most 99 m."""
    m = Point((a[0] + z[0]) / 2, (a[1] + z[1]) / 2)
    return min([m.distance(drive_tree.geometries[k]) for k in drive_tree.query(m.buffer(60))], default=99)

def neighbours(b, q):
    """The houses that stand close: no door and no window goes into their walls."""
    near = [B[i]['p'] for i in btree.query(q.buffer(0.8)) if B[i] is not b]
    return unary_union(near).buffer(0.6) if near else Polygon()

def tower_doors(b, q, near, avoid=None, street=False):
    """Doors of a house that has no description: at the entrances of the map, or one in the middle of a long wall.
    avoid: a door never looks into it. street: without entrances on the map the door is on the wall nearest to a road."""
    c = list(q.exterior.coords); walls = []
    for a, z in zip(c, c[1:]):
        L = math.dist(a, z)
        if L > 4.5: v = (np.array(z) - a) / L; walls.append((np.array(a), v, np.array([v[1], -v[0]]), L))
    out, taken = [], []
    def put(w, x):
        a, v, n, L = w
        for d in (0, 1, -1, 2, -2, 3, -3, 4.5, -4.5, 6, -6):
            if not 1.7 <= x + d <= L - 1.7: continue
            at_ = a + v * (x + d); f = stairs_fit(q, at_, n)
            if f and (avoid is None or avoid.is_empty or not avoid.contains(Point(at_ + n * 1.5))) and q.exterior.distance(Point(at_ + n * 1.5)) > 1.4 and all(math.dist(at_, t) > 9 for t in taken): taken.append(at_); out.append((at_, n, f)); return
    if not walls: return out
    for e in near:
        if any(math.dist((e.x, e.y), t) < 7 for t in taken): continue
        w = min(walls, key=lambda w: LineString([w[0], w[0] + w[1] * w[3]]).distance(e)); put(w, float((np.array([e.x, e.y]) - w[0]) @ w[1]))
    for w in sorted(walls, key=lambda w: road_gap(w[0], w[0] + w[1] * w[3]) - w[3] * 0.2 if street else -w[3]):
        if out: break
        put(w, w[3] / 2)
    return out

FLATS = ('apartments', 'residential', 'dormitory', 'yes', 'house', 'detached', 'semidetached_house', 'terrace', None)
def entry(b, q, st, lv, ox, oy):
    """Doors of a house by its outline. A house of flats gets a staircase behind them, any other house a closed door with a porch."""
    if st in ('hall', 'garage'): return {}
    pt = lambda v: [round(float(v[0]) - ox, 2), round(float(v[1]) - oy, 2)]; nb = neighbours(b, q)
    if st == 'tower' or st in ('public', 'shop') and lv >= 2 and b['t'].get('building') in FLATS:
        ds = tower_doors(b, q, near_ent(q), nb, st != 'tower')
        if ds or st == 'tower': return {'doors': [pt(v) + [round(float(n[0]), 4), round(float(n[1]), 4)] + f for v, n, f in ds], 'level': HEIGHT[st]}
    # one door: at an entrance of the map, or in the middle of the open wall nearest to a road
    c = list(q.exterior.coords); best = None
    for a, z in zip(c, c[1:]):
        L = math.dist(a, z); v = (np.array(z) - a) / max(L, 1e-6); n = np.array([v[1], -v[0]]); m = np.array(a) + v * L / 2
        if L < 2.6 or not nb.is_empty and nb.contains(Point(m + n * 1.2)): continue
        e = [p for p in near_ent(q) if LineString([a, z]).distance(p) < 1.2]
        if e: m = np.array(a) + v * min(max(float((np.array([e[0].x, e[0].y]) - a) @ v), 1.0), L - 1.0)
        key = -1000 if e else road_gap(a, z) - min(L, 12) * 0.3
        if best is None or key < best[0]: best = (key, m, n)
    return {'porch_doors': [pt(best[1]) + [round(float(best[2][0]), 4), round(float(best[2][1]), 4)]]} if best else {}

def style_of(b):
    t, p, lv, kind = b['t'], b['p'], b['lv'], b['t'].get('building')
    if b.get('classic'): return 'classic', max(2, min(lv, 9))
    if MODERN:                                    # tall houses do not come here
        if kind in ('industrial', 'warehouse', 'hangar', 'manufacture', 'garages', 'garage'): return ('hall', 3) if p.area > 700 else ('garage', 1)
        if kind in ('supermarket', 'retail'): return 'shop', max(1, min(lv, 5))
        return ('cottage', min(lv, 3)) if p.area < 700 and lv <= 3 else ('public', min(lv, 7))
    if lv >= 6: return 'tower', min(lv, 45)
    if kind in ('industrial', 'warehouse', 'hangar', 'manufacture', 'garages', 'garage', 'supermarket', 'retail') or t.get('landuse') == 'garages':
        if kind in ('garages', 'garage'): return ('hall', max(3, lv)) if p.area > 2200 else ('garage', max(1, lv))
        if kind in ('supermarket', 'retail'): return 'shop', max(1, min(lv or 2, 5))
        return ('hall', 3) if p.area > 2200 else ('garage', max(1, min(lv, 3)))
    if kind in ('kindergarten', 'school', 'college', 'university', 'public', 'hospital', 'office', 'commercial', 'apartments', 'residential', 'dormitory', 'hotel', 'civic', 'government'): return 'public', lv or 2
    if kind in ('house', 'detached', 'semidetached_house', 'cabin', 'bungalow', 'terrace', 'allotment_house'): return 'cottage', min(lv or 1, 3)
    if TOWN and kind == 'yes':
        if 'shop' in t: return 'shop', max(1, min(lv, 3))
        if lv >= 4: return 'public', lv
        if p.area < 260: return 'cottage', min(lv or (2 if p.area > 110 and b['id'] % 3 == 0 else 1), 3)
    if p.area > 900: return 'public', lv or 2
    return ('small', max(1, min(lv, 3)))
GLASS = [(98, 122, 140), (74, 92, 108), (112, 132, 134), (88, 110, 128), (120, 116, 104), (62, 78, 90)]
PLASTER = [(206, 190, 160), (222, 214, 198), (190, 172, 146), (214, 206, 194), (176, 164, 150)] if DESERT else [(196, 190, 180), (170, 120, 96), (214, 208, 196), (150, 146, 142), (186, 164, 130)]
def tall_look(b, t):
    """0: a wall of glass, 1: bands of glass between the floors, 2: a wall with windows; and its color."""
    kind = t.get('building:part') if t.get('building:part') not in (None, 'yes') else b['t'].get('building'); i = b['id'] // 7; stuff = t.get('building:material', b['t'].get('building:material', ''))
    look = 0 if stuff in ('glass', 'mirror') else (2, 2, 2, 1)[i % 4] if kind in ('apartments', 'residential', 'hotel') else (0, 0, 1)[i % 3] if kind in ('office', 'commercial') else (0, 2, 1, 2, 0)[i % 5]
    col = re.fullmatch('#([0-9a-fA-F]{6})', t.get('building:colour', b['t'].get('building:colour', '')))
    return look, tuple(int(col[1][k:k + 2], 16) for k in (0, 2, 4)) if col else GLASS[i % 6] if look < 2 else PLASTER[i % 5]
def volumes(b):
    """What a tall house consists of: (outline, bottom, top above the ground, look, color)."""
    out = [(q['p'], q['low'], q['top'], *tall_look(b, q['t'])) for q in b.get('parts', [])]
    if not out or 'rest' in b: out.append((b['p'], 0.0, b['tall'] if not out else min(b['tall'], min([q['low'] for q in b['parts'] if q['low'] >= 4], default=b['tall'])), *tall_look(b, b['t'])))
    return out
def pitched(b, q, ox, oy):
    """The ridge of the roof of a village house: along its longer side, with gables or without them."""
    r = q.minimum_rotated_rectangle; c = list(r.exterior.coords)
    if len(q.interiors) or q.area < 0.7 * r.area: return {}
    a, z = (c[0], c[1]) if math.dist(c[0], c[1]) > math.dist(c[1], c[2]) else (c[1], c[2]); L = math.dist(a, z); D = r.area / L; gable = b['id'] % 7 < 5 and len(q.exterior.coords) == 5; k = (L / 2 if gable else max(L - D, 0.4) / 2) / L; o = r.centroid
    v = ((z[0] - a[0]) * k, (z[1] - a[1]) * k)
    return {'pitch': [round(o.x - v[0] - ox, 2), round(o.y - v[1] - oy, 2), round(o.x + v[0] - ox, 2), round(o.y + v[1] - oy, 2), round(min(max(D * (0.42 if gable else 0.34), 0.7), 4.0), 2), int(gable)]}
HEIGHT = {'tower': 2.8, 'public': 3.3, 'hall': 3.5, 'shop': 4.0}
CLASSIC = (4.6, 3.5)                              # an old house: the plinth with the floor of shops, one floor above
def classic_parts(b, q, ox, oy):
    """Walls against the neighbours are blind. The roof goes up from the other walls to a flat top, a mansard."""
    nb = neighbours(b, q); pt = lambda v: [round(float(v[0]) - ox, 2), round(float(v[1]) - oy, 2)]
    blind = [[int(not nb.is_empty and LineString([a, z]).intersection(nb).length > 0.6 * math.dist(a, z)) for a, z in zip(r.coords, r.coords[1:])] for r in [q.exterior] + list(q.interiors)]
    out = {'blind': blind, 'ground': CLASSIC[0], 'level': CLASSIC[1], 'doors': [pt(v) + [round(float(n[0]), 4), round(float(n[1]), 4)] + f for v, n, f in tower_doors(b, q, near_ent(q), nb, True)]}
    c = [np.array(v) for v in list(q.exterior.coords)[:-1]]; m = len(c); dirs = [(c[(i + 1) % m] - c[i]) / max(np.linalg.norm(c[(i + 1) % m] - c[i]), 1e-6) for i in range(m)]
    if q.interiors or all(blind[0]): return out
    for d in (2.4, 1.4):
        # every open wall moves inwards by d, the new corners are where the moved walls cross
        lines = [(c[i] + np.array([-v[1], v[0]]) * (0 if blind[0][i] else d), v) for i, v in enumerate(dirs)]; pts = []
        for i in range(m):
            (p1, v1), (p2, v2) = lines[i - 1], lines[i]; den = v1[0] * v2[1] - v1[1] * v2[0]
            pts.append(p2 if abs(den) < 0.05 else p1 + v1 * (((p2 - p1)[0] * v2[1] - (p2 - p1)[1] * v2[0]) / den))
        inner = Polygon(pts)
        if inner.is_valid and inner.area > 0.3 * q.area and q.buffer(0.05).contains(inner) and all((pts[(i + 1) % m] - pts[i]) @ dirs[i] > 0.3 for i in range(m)):
            return {**out, 'skirt': [pt(v) for v in pts], 'skirt_h': round(d * 1.05, 2), 'skirt_roof': [pt(v) for s in shapely.constrained_delaunay_triangles(inner).geoms for v in list(orient(s, 1.0).exterior.coords)[:3]]}
    return out

SOIL = (172, 150, 116, 255) if DESERT else (84, 98, 50, 255)      # the ground far away

def make_tile(key, snap=False):
    ix_, iy_ = key; ox, oy = ix_ * TILE, iy_ * TILE; rnd = random.Random(ix_ * 7919 + iy_ * 104729 + 33)
    tile = box(ox, oy, ox + TILE, oy + TILE); big = tile.buffer(32, join_style='mitre'); mine = lambda x, y: ox <= x < ox + TILE and oy <= y < oy + TILE
    info = {}; pk = Pack()
    # Water owns its area, then buildings, then roads, then the rest.
    bs = [B[q] for q in btree.query(big)]; allb = unary_union([b.get('foot', b['p']) for b in bs])
    holes = [g for b in bs for g in b.get('open', [])]; through = unary_union([g for b in bs for g in b.get('pass', [])])
    if holes: allb = allb.difference(unary_union(holes))
    wat = unary_union([water[q] for q in watert.query(big)] + [streams[q] for q in streamt.query(big)]).intersection(big)
    ws = [W[q] for q in wtree.query(tile.buffer(45))]
    lines = [tracks[q]['l'] for q in ttree.query(big) if not tracks[q]['bridge']]; BAL = CORE = Polygon()
    if lines:
        near = tile.buffer(60); level_ = unary_union([w['l'].intersection(near).buffer(w['hw']) for w in ws if w['k'] == 'car' and not w['bridge']] + [allb.buffer(0.3)]); lines = [l.intersection(near) for l in lines]
        BAL = unary_union([l.buffer(2.6) for l in lines]).difference(level_).buffer(-0.7).buffer(0.7).difference(level_).intersection(big); wat = wat.difference(BAL)
    street, drive, foot, dirt, deck = [], [], [], [], []
    for w in ws:
        l, h = w['l'], w['hw']
        if w['bridge'] and w['k'] == 'car': deck.append(w); continue
        l = l.intersection(tile.buffer(60))
        if l.is_empty: continue
        if w['k'] == 'car': (drive if w['t']['highway'] == 'service' else street).append(l.buffer(h))
        elif w['k'] == 'foot': foot.append(l.buffer(h))
        elif w['t']['highway'] == 'track' and not w['bridge']: drive.append(l.buffer(h))
        else: dirt.append(l.buffer(h))
    dirt += [LineString(p['line']).buffer(p['width'] / 2, cap_style='flat') for p in fix.get('worn', [])]
    pk_near = [parks[q] for q in ptree.query(big)]; ours = [g for g in OWN if g.intersects(big)]; own_near = [g for g in own if g.intersects(big)]
    STREET = unary_union(street).buffer(5).buffer(-5); road = unary_union(street + drive).buffer(3.5).buffer(-3.5)
    road = unary_union([road] + pk_near + ours).buffer(0.9).buffer(-0.9).buffer(-0.4).buffer(0.4).difference(allb.buffer(0.8).difference(through)).difference(wat).intersection(big)
    if not BAL.is_empty: road = road.difference(BAL).buffer(-0.2).buffer(0.2)
    for b in bs:
        if 'front' in b:
            d, f, _, _ = b['front']; c = list(f.coords); foot.append(road.buffer(1.9).intersection(Polygon(c + [(q[0] + d[0] * 9, q[1] + d[1] * 9) for q in c[::-1]]).buffer(0)))
        for A, Z, _, k in b.get('walls', []):
            if k == 'front': u = (Z - A) / np.linalg.norm(Z - A); o = np.array([u[1], -u[0]]) * 9; foot.append(road.buffer(1.9).intersection(Polygon([A, Z, Z + o, A + o])))
        for q, o in b.get('doors', []):           # pavement from every entrance to the road
            u = np.array([-o[1], o[0]]); foot.append(Polygon([q - u * 2, q + u * 5.4, q + u * 5.4 + o * 5, q - u * 2 + o * 5]))
    for p in fix.get('paths', []): foot.append(LineString(p['line']).buffer(p['width'] / 2))
    if snap: FOOT = shapely.MultiPolygon(polys(shapely.difference(shapely.union_all(foot, grid_size=0.01), shapely.union_all([shapely.MultiPolygon(polys(g)) for g in (road, allb.buffer(0.3), wat)], grid_size=0.01), grid_size=0.01))).intersection(big).buffer(-0.15).buffer(0.15)
    else: FOOT = unary_union(foot).difference(road).difference(allb.buffer(0.3)).difference(wat).intersection(big).buffer(-0.15).buffer(0.15)
    if not BAL.is_empty: FOOT = FOOT.difference(BAL)
    pl = unary_union([play[q] for q in playt.query(big)]).difference(unary_union([road, allb.buffer(.5), wat])).intersection(big)
    pi = unary_union([pitch[q] for q in pitcht.query(big)]).difference(unary_union([road, allb, wat, pl])).intersection(big)
    FOOT = FOOT.difference(pl); DIRT = unary_union(dirt + [r['l'].buffer(r['stream'] + 2.6).intersection(big) for r in RAVINE.values() if r['l'].intersects(big)]).difference(unary_union([road, FOOT, pl, pi, allb, wat])).intersection(big)
    if not BAL.is_empty: BAL = BAL.difference(unary_union([road, pl, pi])); pl, pi, DIRT = pl.difference(BAL), pi.difference(BAL), DIRT.difference(BAL)
    solid = unary_union([road.buffer(0.05), wat, allb.buffer(0.6), pl, pi, BAL] + [Point(m['at']).buffer(m['clear']) for m in fix.get('monuments', [])] + [LineString([w['a'], w['b']]).buffer(0.5) for w in walls] + [deck_zone(tile, 4.5)]); shapely.prepare(solid)
    halts, pads = place_stops(tile, solid, FOOT)
    if pads: FOOT = unary_union([FOOT, unary_union(pads).difference(unary_union([road, solid])).intersection(big).buffer(-0.05).buffer(0.05).difference(road)]); DIRT = DIRT.difference(FOOT)
    MUDS = RUT = Polygon(); G = {'grid_size': 0.01}; flat_ = lambda g: shapely.MultiPolygon(polys(g))         # many small shapes that touch each other need a grid
    if len(mudt.query(big)):
        MUDS = flat_(shapely.intersection(flat_(shapely.difference(shapely.union_all([MUD[q] for q in mudt.query(big)], **G), shapely.union_all([flat_(g) for g in (road, FOOT, pl, pi, allb.buffer(.5), wat)], **G), **G)), big, **G))
        RUT = flat_(shapely.intersection(shapely.union_all([RUTS[q] for q in rutt.query(big)], **G), MUDS, **G)); DIRT = flat_(shapely.difference(flat_(DIRT), MUDS, **G))
    cut = [LineString([w['a'], w['b'], w['b'] + w['in'] * w['return']]).buffer(0.2, cap_style='flat', join_style='mitre') for w in walls]
    if snap: STREET, road, FOOT, pl, pi, DIRT, wat, allb, MUDS, RUT, BAL = [unary_union(polys(shapely.set_precision(unary_union(polys(shapely.make_valid(g))), 0.001))) for g in (STREET, road, FOOT, pl, pi, DIRT, wat, allb, MUDS, RUT, BAL)]
    if not BAL.is_empty: CORE = unary_union([l.buffer(1.6) for l in lines])
    # what the roads are made of: asphalt wins where they meet
    PV = {k: Polygon() for k in PAVES}; HOLES = ZONE = SEAM = SLABS = Polygon(); rough = [w for w in ws if w['pave'] and not (w['bridge'] and w['k'] == 'car')]; G = {'grid_size': 0.01}; flat_ = lambda g: shapely.MultiPolygon([p for p in polys(g) if p.area > .02])
    if rough:
        road_ = flat_(shapely.set_precision(road, 0.01)); wide = tile.buffer(60); used = shapely.union_all([w['l'].intersection(wide).buffer(w['hw']) for w in ws if not w['pave'] and not w['bridge'] and (w['k'] == 'car' or w['t']['highway'] == 'track')], **G)
        for k in ('slabs', 'sett', 'gravel', 'soil'):
            g = shapely.union_all([w['l'].intersection(wide).buffer(w['hw'] + .7) for w in rough if w['pave'] == k], **G)
            if g.is_empty: continue
            PV[k] = flat_(shapely.intersection(shapely.difference(g, used, **G), road_, **G)); used = shapely.union(used, g, **G)
        # narrow rests of asphalt in the corners go to the road next to them
        left = flat_(shapely.difference(road_, used, **G)); thin = [p for p in polys(shapely.difference(left, left.buffer(-.9).buffer(1.0), **G)) if p.area > .02] if not left.is_empty else []
        for k in PV:
            add = [p for p in thin if not PV[k].is_empty and p.distance(PV[k]) < .03]
            if add: PV[k] = flat_(shapely.union_all([PV[k], *add], **G)); thin = [p for p in thin if not any(p is q for q in add)]
        zone, holes_ = [], []
        for w in rough if not PV['soil'].is_empty else []:
            for a, e in ruts(w) if w['pave'] == 'soil' else []:
                z = shapely.ops.substring(w['l'], a, e).buffer(w['hw'] + .7, cap_style='flat')
                if z.intersects(big): zone.append(z); holes_ += rut_shapes(w, a, e)
        if zone: ZONE = flat_(shapely.intersection(shapely.union_all(zone, **G), PV['soil'], **G)); HOLES = flat_(shapely.intersection(shapely.union_all(holes_, **G), PV['soil'], **G)); PV['soil'] = flat_(shapely.difference(PV['soil'], HOLES, **G))
        road_ = flat_(shapely.difference(road_, shapely.union_all([*PV.values(), HOLES], **G), **G))
        SLABS = PV['slabs']                       # with the grass in the joints and the broken corners: wheels feel the joints there too
        if not PV['slabs'].is_empty:              # old slabs: wide joints with grass, broken corners, cracks
            SEAM, chip = wear(rough, tile, G); SEAM, chip = flat_(SEAM), flat_(chip); SEAM = flat_(shapely.intersection(SEAM, PV['slabs'], **G)); chip = flat_(shapely.intersection(chip, PV['slabs'], **G))
            PV['slabs'] = flat_(shapely.difference(PV['slabs'], flat_(shapely.union_all([SEAM, chip], **G)), **G)); PV['gravel'] = flat_(shapely.union_all([PV['gravel'], chip], **G))
    else: road_ = road
    PIT = Polygon()                               # potholes in old asphalt
    if not MODERN:
        pit, bite = broken(ws, tile, G); road_ = flat_(shapely.set_precision(road_, 0.01))
        if not bite.is_empty: bite = flat_(shapely.intersection(flat_(bite), road_, **G)); road_ = flat_(shapely.difference(road_, bite, **G)); PV['soil'] = flat_(shapely.union_all([PV['soil'], bite], **G))
        if not pit.is_empty: PIT = flat_(shapely.intersection(flat_(pit), road_, **G)); road_ = flat_(shapely.difference(road_, PIT, **G)); HOLES = flat_(shapely.union_all([HOLES, PIT], **G))
    LOOSE = unary_union([PV['soil'], PV['gravel'], PV['slabs'], SEAM, HOLES]); shapely.prepare(LOOSE)      # banks of earth, not curbs
    rest_ = cut + ([MUDS] if TOWN else []) + ([BAL] if not BAL.is_empty else []); hard = unary_union([road, FOOT, pl, pi, DIRT, wat] + rest_); inner = allb.buffer(-0.4)
    layers = {'street': (road_.intersection(STREET), 0.0), 'yard': (road_.difference(STREET), 0.0), **{k: (g, 0.0) for k, g in PV.items()}, 'seam': (SEAM, 0.0), 'hole': (HOLES, 0.0), 'foot': (FOOT.difference(inner), CURB), 'play': (pl, CURB), 'pitch': (pi, CURB), 'dirt': (DIRT, CURB), 'mud': (shapely.difference(MUDS, RUT, grid_size=0.01), CURB), 'rut': (RUT, CURB), 'water': (wat.difference(inner), 0.0), 'grass': (big.difference(hard).difference(inner), CURB)}
    if not BAL.is_empty: layers['ballast'] = (BAL, bed_up)
    info['layers'] = []
    for name, (g, up) in layers.items():
        g = g.intersection(tile)
        if name == 'ballast': g = shapely.GeometryCollection(polys(g.intersection(CORE)) + polys(g.difference(CORE)))      # the edge of the flat top is a line of its own
        m = drape(g, up, ox, oy)
        if m is None: continue
        pk.add(name + '_v', m[0], '<f4'); pk.add(name + '_n', m[1], '<f4'); pk.add(name + '_i', m[2], '<i4'); info['layers'].append(name)
    # curbs, the asphalt is always on the left
    cv = []; edge = big.exterior.buffer(0.3)
    for p in polys(road):
        p = orient(p, 1.0)
        for r in [p.exterior] + list(p.interiors):
            c = np.array(shapely.segmentize(r.simplify(0.04), 2.5).coords); m = (c[1:] + c[:-1]) / 2
            ok = (m[:, 0] >= ox) & (m[:, 0] < ox + TILE) & (m[:, 1] >= oy) & (m[:, 1] < oy + TILE)
            for a, b in zip(c[:-1][ok], c[1:][ok]): cv.append((*a, *b))
    if cv and not BAL.is_empty: c = np.array(cv); d, f = nearest_track((c[:, 0] + c[:, 2]) / 2, (c[:, 1] + c[:, 3]) / 2); cv = c[~((d < 2.4) & (f > 0.5))].tolist()      # no curbs across the rails
    if cv and not LOOSE.is_empty:                 # soil and gravel have banks of earth, not curbs
        c = np.array(cv); on = shapely.dwithin(LOOSE, shapely.points((c[:, 0] + c[:, 2]) / 2, (c[:, 1] + c[:, 3]) / 2), 0.12); b_ = c[on]; cv = c[~on].tolist()
        if len(b_): pk.add('banks', np.stack([b_[:, 0]-ox, hy(b_[:, 0], b_[:, 1]), oy-b_[:, 1], b_[:, 2]-ox, hy(b_[:, 2], b_[:, 3]), oy-b_[:, 3]], 1), '<f4')
    if cv: c = np.array(cv); pk.add('curbs', np.stack([c[:, 0]-ox, hy(c[:, 0], c[:, 1]), oy-c[:, 1], c[:, 2]-ox, hy(c[:, 2], c[:, 3]), oy-c[:, 3]], 1), '<f4')
    # heights for collisions and for placing things
    gi = (ox + HALF) // CELL; gj = (oy + HALF) // CELL; n = TILE // CELL + 1
    pk.add('grid', H[gj:gj+n, gi:gi+n][::-1], '<f4')            # rows go south, like Z
    sz = (SUB + 1) * 4; img = Image.new('L', (sz, sz), 0); dr = ImageDraw.Draw(img)
    def paint(dr, g, val, hole, r, o):
        for p in polys(g):
            dr.polygon([((x - ox + o) * r, (oy + TILE + o - y) * r) for x, y in p.exterior.coords], fill=val)
            for q in p.interiors: dr.polygon([((x - ox + o) * r, (oy + TILE + o - y) * r) for x, y in q.coords], fill=hole)
    paint(dr, unary_union([road, wat]), 255, 0, 8, 0.25); cov = np.asarray(img, np.uint16).reshape(SUB + 1, 4, SUB + 1, 4).mean((1, 3))
    if cov.any(): pk.add('asphalt', cov.astype(np.uint8), 'u1')
    if rough or not PV['soil'].is_empty or not PIT.is_empty:      # what is under a wheel, see Tile.PAVE
        im_ = np.zeros((SUB + 1, SUB + 1), np.uint8)
        for v, g in ((1, unary_union([PV['soil'], HOLES])), (2, PV['gravel']), (3, unary_union([PV['slabs'], SEAM])), (4, PV['sett']), (5, unary_union([ZONE, PIT]))):
            if g.is_empty: continue
            i_ = Image.new('L', (SUB + 1, SUB + 1), 0); paint(ImageDraw.Draw(i_), g, 1, 0, 2, 0); im_[np.asarray(i_) > 0] = v
        if im_.any(): pk.add('pave', im_, 'u1')
        jo = []; shapely.prepare(SLABS)
        for w in rough if not SLABS.is_empty else []:
            if w['pave'] != 'slabs': continue
            for s, m, n, step in slab_joints(w):
                if not mine(*m) or not SLABS.contains(Point(m)): continue
                g = LineString([m - n * (w['hw'] + .7), m + n * (w['hw'] + .7)]).intersection(SLABS); g = min(getattr(g, 'geoms', [g]), key=lambda q: q.distance(Point(m)))
                if g.geom_type == 'LineString': (x0, y0), (x1, y1) = g.coords[0], g.coords[-1]; jo.append((x0 - ox, float(hy(x0, y0)), oy - y0, x1 - ox, float(hy(x1, y1)), oy - y1))
        if jo: pk.add('joints', jo, '<f4')
        ck = [(x0 - ox, float(hy(x0, y0)), oy - y0, x1 - ox, float(hy(x1, y1)), oy - y1) for q in cracks(rough) if q.intersects(tile) for g in polys_l(q.intersection(PV['slabs'])) for (x0, y0), (x1, y1) in zip(g.coords, g.coords[1:]) if mine((x0 + x1) / 2, (y0 + y1) / 2)]
        if ck: pk.add('cracks', ck, '<f4')
    lines = [tracks[q]['l'] for q in ttree.query(tile.buffer(3)) if not tracks[q]['bridge']]
    if lines or near_wall((ox, oy, ox + TILE, oy + TILE)):
        a = np.arange(SUB + 1) * 0.5; X, Y = np.meshgrid(ox + a, oy + TILE - a); high = bump(X, Y)
        if lines:                                 # wheels feel the bed and, much softer, the rails of a crossing
            g = unary_union(lines); shapely.prepare(g); on = shapely.dwithin(g, shapely.points(X, Y), 2.6); d, f = nearest_track(X[on], Y[on])
            high = high.copy(); high[on] += (1 - f) * np.interp(d, [0, .55, .76, 1.0, 1.6, 2.6], [.15, .15, .24, .15, .12, 0]) + f * np.interp(d, [0, .55, .76, 1.05, 2.0], [.03, .04, .07, .04, 0])
        pk.add('extra', np.clip(np.round(high * 50) if lines else high * 50, 0, 255), 'u1')
    if near_gorge((ox, oy, ox + TILE, oy + TILE)):
        a = np.arange(SUB + 1) * 0.5; X, Y = np.meshgrid(ox + a, oy + TILE - a); pk.add('cut', np.round(gorge(X, Y) * 20), 'u1')
    img = Image.new('L', (SUB, SUB), 0); dr = ImageDraw.Draw(img)
    paint(dr, unary_union([road, FOOT, pl, pi, DIRT, wat] + rest_).buffer(0.2), 1, 0, 2, 0)
    for b in bs: paint(dr, b['p'].buffer(0.6), 1, 1, 2, 0)
    pk.add('mask', np.asarray(img), 'u1')
    # buildings belong to the tile of their center
    info['houses'], info['buildings'], info['blocks'] = [], [], []; far = []
    for b in bs:
        c = b['p'].centroid
        if not mine(c.x, c.y): continue
        by = b['y'] if b['p'].area > 60 else float(hy(c.x, c.y)); q = orient(b['p'].simplify(0.25), 1.0)
        if not q.is_valid or q.is_empty or q.geom_type != 'Polygon': q = orient(b['p'], 1.0)
        if 'tall' in b:
            for v, low_, high_, look, col in volumes(b):
                for q in polys(v.simplify(0.15)):
                    q = orient(q, 1.0); ys = [float(hy(*c)) for c in q.exterior.coords]
                    info['buildings'].append({'id': b['id'], 'style': 'tall', 'wall': look, 'color': [round(c / 255, 3) for c in col], 'levels': 1, 'y': round(by, 2), 'base': round(low_, 2), 'top': round(by + high_, 2), 'low': round(min(ys), 2), **({'solid': []} if low_ > 2 else {}),
                        'rings': [[[round(x - ox, 2), round(y - oy, 2)] for x, y in list(r.coords)[:-1]] for r in [q.exterior] + list(q.interiors)],
                        'roof': [[round(z, 2) for z in (x - ox, y - oy)] for s in shapely.constrained_delaunay_triangles(q).geoms for x, y in list(orient(s, 1.0).exterior.coords)[:3]]})
                    far.append((q, by + low_ if low_ > 2 else by - 3, by + high_, (*col, 64 if look < 2 else 128), b['id']))
            continue
        rings = [[[round(x - ox, 2), round(y - oy, 2)] for x, y in list(r.coords)[:-1]] for r in [q.exterior] + list(q.interiors)]
        pt_ = lambda v: [round(float(v[0]) - ox, 2), round(float(v[1]) - oy, 2)]
        if str(b['id']) in fix.get('houses', {}):
            own_house, bl, vol = custom_house(b, ox, oy, by); info['blocks'] += bl; ys = [float(hy(*c)) for c in q.exterior.coords]
            info['buildings'].append({'id': b['id'], 'style': 'custom', 'levels': b['lv'], 'y': round(by, 2), 'low': round(min(ys), 2), 'rings': rings, 'roof': [], **own_house, 'doors': [] if 'porches' in own_house else [pt_(v) + [round(float(n[0]), 4), round(float(n[1]), 4)] + f for v, n, f in tower_doors(b, orient(b['p'], 1.0), near_ent(b['p']))]}); far += [(g, y0, y1, col, b['id']) for g, y0, y1, col in vol]; continue
        s = b.get('extra') or fix.get('looks', {}).get(str(b['id']))
        if s:
            ground, level, col = LOOKS[s['look']]; lv = s.get('levels', b['lv']) if s['look'] != 'brick' else 1; ys = [float(hy(*c)) for c in q.exterior.coords]; pt = lambda v: [round(float(v[0]) - ox, 2), round(float(v[1]) - oy, 2)]; hw_, ds = look_house(b, b['p'], s)
            roof = [[round(z, 2) for z in (x - ox, y - oy)] for t in shapely.constrained_delaunay_triangles(q).geoms for x, y in list(orient(t, 1.0).exterior.coords)[:3]]; top = b.get('top', by + ground + lv * level)
            info['buildings'].append({'id': b['id'], 'style': 'look', 'look': s['look'], 'levels': lv, 'ground': ground, 'level': level if 'top' not in b else round(top - by, 2), 'y': round(by, 2), 'low': round(min(ys), 2), 'rings': rings, 'roof': roof,
                'walls': [{'a': pt(A), 'b': pt(Z), 'bays': bays, 'color': k} for A, Z, bays, k in hw_], 'doors': [pt(v) + [round(float(n[0]), 4), round(float(n[1]), 4)] + (stairs_fit(q, v, n) or []) for v, n in ds], **({'flat_top': round(top, 2)} if 'top' in b else {})})
            far.append((q, by - 3, top + 0.8, col, b['id'])); continue
        if 'walls' in b:
            s = fix['series'][str(b['id'])]; ys = [float(hy(*c)) for c in q.exterior.coords]; pt = lambda v: [round(float(v[0]) - ox, 2), round(float(v[1]) - oy, 2)]
            roof = [[round(z, 2) for z in (x - ox, y - oy)] for t in shapely.constrained_delaunay_triangles(q).geoms for x, y in list(orient(t, 1.0).exterior.coords)[:3]]
            info['buildings'].append({'id': b['id'], 'style': 'series', 'levels': b['lv'], 'y': round(by, 2), 'low': round(min(ys), 2), 'rings': rings, 'roof': roof, 'arch': [s['arch_width'], s['arch_height']],
                'walls': [{'a': pt(A), 'b': pt(Z), 'bays': bays, 'front': k == 'front'} for A, Z, bays, k in b['walls']], 'solid': [pt(A) + pt(Z) + [h] for A, Z, h in b['solid']],
                'passages': [[pt(v) for v in list(g.exterior.coords)[:4]] for g in b['open']], 'doors': [pt(v) + [round(float(n[0]), 4), round(float(n[1]), 4)] + (stairs_fit(b['p'].difference(unary_union(b['open'])), v + np.array([-n[1], n[0]]) * 3.5, n) or []) for v, n in b['doors']]})
            far.append((q, by - 3, by + 1.1 + b['lv'] * 2.8 + 0.6, tuple(s['color']), b['id'])); continue
        if 'front' in b:
            d, f, o, kit = b['front']; L, dep = b['mrr']
            info['houses'].append({'id': b['id'], 'x': round(o.x - ox, 2), 'y': round(by, 2), 'z': round(oy - o.y, 2), 'yaw': round(math.atan2(d[0], -d[1]), 4), 'length': round(L * 2) / 2, 'depth': round(dep * 2) / 2, 'levels': b['lv'], 'kit': kit})
            st, top = (196, 198, 194) if kit == 'p47_tile' else 'tower', by + 1.1 + b['lv'] * 2.8 + 0.6
        else:
            st, lv = style_of(b); roof = [[round(z, 2) for z in (x - ox, y - oy)] for s in shapely.constrained_delaunay_triangles(q).geoms for x, y in list(orient(s, 1.0).exterior.coords)[:3]]
            ys = [float(hy(*c)) for c in q.exterior.coords]
            info['buildings'].append({'id': b['id'], 'style': st, 'levels': lv, 'y': round(by, 2), 'low': round(min(ys), 2), 'rings': rings, 'roof': roof, **(pitched(b, q, ox, oy) if (TOWN or STYLE == 'world') and st == 'cottage' else {}), **(classic_parts(b, q, ox, oy) if st == 'classic' else entry(b, q, st, lv, ox, oy))}); top = by + lv * HEIGHT.get(st, 3.1) + (1.1 if st == 'tower' else 0.6 if st == 'public' else 0) + 0.6
        far.append((q, by - 3, top, st, b['id']))
    if fix.get('monuments'): info['monuments'] = [{'kind': m['kind'], 'x': round(m['at'][0] - ox, 2), 'y': round(float(hy(*m['at'])) + CURB, 2), 'z': round(oy - m['at'][1], 2), 'turn': m['turn']} for m in fix['monuments'] if mine(*m['at'])]
    # fences
    info['fences'] = []; stop = unary_union([road.buffer(0.4), allb.buffer(0.4), FOOT.buffer(0.2), wat, deck_zone(tile, 2.6)]); fl = []
    for q in bart.query(tile):
        g = barrier[q][1].intersection(tile).difference(stop)
        for s in getattr(g, 'geoms', [g]):
            if s.geom_type == 'LineString' and s.length > 2: fl.append(s); info['fences'].append({'kind': barrier[q][0], 'line': [[round(x - ox, 2), round(y - oy, 2)] for x, y in s.coords]})
    fl = unary_union(fl).buffer(1.2) if fl else Polygon()
    # dashes
    dv = [(a - ox, float(l[0]) if bridge else float(hy(a, b)), oy - b, c - ox, float(l[1]) if bridge else float(hy(c, d)), oy - d) for a, b, c, d, l, bridge in dashes[key]]
    if dv: pk.add('dashes', dv, '<f4')
    # bridge decks: strips between left and right edges. Every piece belongs to the tile where its middle is: a long bridge is there before the car comes to it
    info['decks'] = []
    def runs(q):
        """Parts of a line, points [x, height, y, ...], whose pieces are in this tile."""
        out, on = [], False
        for a, b in zip(q, q[1:]):
            if not mine((a[0] + b[0]) / 2, (a[2] + b[2]) / 2): on = False; continue
            if not on: out.append([a]); on = True
            out[-1].append(b)
        return out
    put = lambda q, up=0.0: [round(q[0] - ox, 2), round(float(q[1]) + up, 3), round(oy - q[2], 2), *(round(float(v), 3) for v in q[3:])]
    for w in (DECKS[q] for q in dtree.query(big)) if DECKS else []:
        c = w['c']; dv = np.gradient(c, axis=0); dv /= np.maximum(np.linalg.norm(dv, axis=1), 1e-6)[:, None]
        w['parts'] = w.get('parts') or deck_parts(w); walls_, piers, patch = w['parts']
        rows = runs([(a, h, b, p, q) for (a, b), h, (p, q) in zip(c, w['y'], dv)]) or [[]]
        d = {'hw': round(w['hw'] + 0.4, 2), 'walls': [[put(v, 0.03) for v in r] for l in walls_ for r in runs(l)], 'patch': [[put(v, 0.03) for v in t] for t in patch if mine(sum(v[0] for v in t) / 3, sum(v[2] for v in t) / 3)],
             'piers': [put((a, h, b)) + [round(g, 2)] for a, b, h, g in piers if mine(a, b)]}
        for n_, r in enumerate(rows):
            if r or d['walls'] or d['patch'] or d['piers']: info['decks'].append({**(d if n_ == 0 else {'hw': d['hw'], 'walls': [], 'patch': [], 'piers': []}), 'pts': [put(v, 0.03) for v in r]})
    for w in [tracks[q] for q in ttree.query(big)]:
        m = w['l'].interpolate(0.5, normalized=True)
        if not w['bridge'] or w['in'] and w['in']['l'].distance(m) < w['in']['hw'] - 1.5: continue
        c = np.array(w['l'].coords); dv = np.gradient(c, axis=0); dv /= np.maximum(np.linalg.norm(dv, axis=1), 1e-6)[:, None]
        if w['in']: h_ = np.interp(shapely.line_locate_point(w['in']['l'], shapely.points(c)), w['in']['s'], w['in']['y']) + 0.02      # between two bridges of a street
        else: h_ = w['y'] + CURB + BED
        for r in runs([(a, h, b, p, q) for (a, b), h, (p, q) in zip(c, h_, dv)]): info['decks'].append({'hw': 1.95, ('bare' if w['in'] else 'rail'): True, 'pts': [put(v) for v in r], **({'piers': []} if SPANS.contains(Point(r[len(r) // 2][0], r[len(r) // 2][2])) else {})})
    PAINT_ = {'concrete': (188, 187, 182, 255), 'steel': (104, 112, 118, 255), 'cable': (214, 216, 216, 255)}; near_ = lambda q: (q[0] - ox, q[1], oy - q[2])
    if holds[key]: pk.add('holds', [[list(PAINT_).index(q['kind']), *(v for c in f for v in near_(c))] for q in holds[key] for f in q['quads']], '<f4')
    slabs = []                                    # the deck of a bridge between its roads
    for b_ in BODIES:
        if b_['fill'].is_empty or not b_['fill'].intersects(tile): continue
        for g in polys(shapely.segmentize(b_['fill'].intersection(tile), 12)):
            if g.area < 0.3: continue
            for t in shapely.constrained_delaunay_triangles(g).geoms: slabs += [v for a, b in orient(t, 1.0).exterior.coords[:3] for v in near_((a, float(np.interp(b_['line'].project(Point(a, b)), b_['s'], b_['y'])) + 0.1, b))]
    if slabs: pk.add('slabs', slabs, '<f4')
    if key in rail_segments: a = np.array(rail_segments[key]); pk.add('rails', np.stack([a[:, 0] - ox, a[:, 2], oy - a[:, 1], a[:, 3] - ox, a[:, 5], oy - a[:, 4], a[:, 6], -a[:, 7], a[:, 8], -a[:, 9], a[:, 10]], 1), '<f4')
    if key in sleepers: a = np.array(sleepers[key]); pk.add('sleepers', np.stack([a[:, 0] - ox, a[:, 2], oy - a[:, 1], a[:, 3], a[:, 5], -a[:, 4], a[:, 6]], 1), '<f4')
    info['stops'] = []
    for s, (x, y), roof, (sx, sy), _ in halts:
        if mine(x, y): info['stops'].append({'at': [round(x - ox, 2), round(float(hy(x, y)) + CURB, 2), round(oy - y, 2)], 'yaw': round(math.atan2(-s['n'][0], s['n'][1]), 4), 'sign': [round(sx - ox, 2), round(float(hy(sx, sy)) + CURB, 2), round(oy - sy, 2)], 'name': s['name'], 'refs': order(s['refs'])[:12], 'roof': roof, 'bench': s['bench'], 'tram': s['tram'], 'ahead': 1 if s['n'][0] * s['u'][1] - s['n'][1] * s['u'][0] > 0 else -1})
    # parked cars
    cars_, car_y, taken = [], [], []; keep = unary_union([w['l'].intersection(big).buffer(2.4 if w['t']['highway'] == 'service' else 4.4) for w in ws if w['k'] == 'car' and not w['bridge']])
    for g in pk_near + own_near:
        c = g.centroid
        if not mine(c.x, c.y) or g.area > 9000: continue
        r = g.minimum_rotated_rectangle; e = list(r.exterior.coords); wd = min(math.dist(e[0], e[1]), math.dist(e[1], e[2])); strip = any(g is o for o in strips)
        zone = g.buffer(1.1).difference(Polygon() if strip else keep).difference(mid); s = g.simplify(1.2)
        if zone.is_empty or s.geom_type != 'Polygon': continue
        shapely.prepare(zone); cc = list(s.exterior.coords); ccw = s.exterior.is_ccw
        for a, b in sorted(zip(cc, cc[1:]), key=lambda s: -math.dist(*s)):
            L = math.dist(a, b)
            if L < 5: continue
            ux, uy = (b[0]-a[0])/L, (b[1]-a[1])/L; nx, ny = (-uy, ux) if ccw else (uy, -ux); par = wd < 5.2; inset, step, d = (1.15, 5.6, 1.5) if par else (2.4, 2.65, 1.5)
            while d < L - 1:
                x, y = a[0]+ux*d+nx*inset, a[1]+uy*d+ny*inset; d += step; ang = math.atan2(-ux, uy) if par else math.atan2(-nx, ny)
                f = affinity.translate(affinity.rotate(box(-0.95, -2.25, 0.95, 2.25), ang, origin=(0, 0), use_radians=True), x, y)
                if not zone.contains(f) or f.distance(allb) < 1 or any(f.distance(o) < 0.45 for o in taken[-60:]): continue
                taken.append(f)
                if rnd.random() < 0.72 and not any(math.dist((x, y), q) < 1.3 for q in fix.get('free_spots', [])) and not any(math.dist((x, y), q['at']) < 4 for q in SPEC['cars'] if NEW):
                    turn = ang + (math.pi if rnd.random() < .5 else 0); cars_.append((x - ox, oy - y, turn)); si, co = math.sin(turn), math.cos(turn)
                    # The ground in front, behind, right and left. A car park can go over the edge of its tile, so the game can not look it up there.
                    at_ = [(x + si * 1.35, y - co * 1.35), (x - si * 1.35, y + co * 1.35), (x + co * 0.8, y + si * 0.8), (x - co * 0.8, y - si * 0.8)]
                    car_y.append([float(hy(*q)) + (0 if g.covers(Point(q)) or road.covers(Point(q)) else CURB) for q in at_])
    for (x, y), ang in PADS[key]:                 # on the soil, nose to the lawn or to the road
        turn = ang + (math.pi if rnd.random() < .3 else 0); cars_.append((x - ox, oy - y, turn)); si, co = math.sin(turn), math.cos(turn)
        car_y.append([float(hy(*q)) + CURB for q in ((x + si * 1.35, y - co * 1.35), (x - si * 1.35, y + co * 1.35), (x + co * 0.8, y + si * 0.8), (x - co * 0.8, y - si * 0.8))])
    if cars_: pk.add('cars', cars_, '<f4'); pk.add('car_y', car_y, '<f4')
    # trees: rows from the corrections, woods, single ones in the yards
    wd = unary_union([wood[q] for q in woodt.query(tile)]).intersection(tile) if len(woodt.query(tile)) else Polygon()
    ban = unary_union([road.buffer(1.5), FOOT.buffer(0.9), pl.buffer(1), pi.buffer(1.5), DIRT.buffer(0.7), allb.buffer(4.5), fl, wat.buffer(1.5)] + [w['l'].buffer(w['hw'] + 2) for w in deck] + [c.buffer(1) for c in cut] + [Point(m['at']).buffer(m['clear']) for m in fix.get('monuments', [])] + ([MUDS.buffer(1)] if TOWN else []) + ([BAL.buffer(1.5)] if not BAL.is_empty else [])); shapely.prepare(ban); shapely.prepare(wd)
    # posts of traffic lights: the nearest free place outside the asphalt, a bit farther from the road or from the crossroads
    sg, sat = [], []; open_ = shapely.difference(tile.buffer(30), unary_union([road.buffer(0.3), wat, allb.buffer(1), deck_zone(tile, 9)] + [b['p'].buffer(0.5) for b in bs] + [h[4].buffer(0.3) for h in halts])); shapely.prepare(open_)
    for x, y, u, v, side, hw, veh, arm, man, g, clock in signals[key]:
        for off, d in sorted(((o, d) for o in (0.7, 1.1, 1.7, 2.5, 3.5) for d in (0, 1.2, 2.5, 4, 6, 9)), key=lambda q: q[0] + q[1] * 0.6):
            px_, py_ = x - u * d + v * side * (hw + off), y - v * d - u * side * (hw + off)
            if open_.contains(Point(px_, py_)) and all(math.dist(q, (px_, py_)) > 0.6 for q in sat): break
        else: continue
        sat.append((px_, py_)); sg.append((px_ - ox, float(hy(px_, py_)) + CURB, oy - py_, math.atan2(-u, v), veh, arm + off if arm else 0, side if man else 0, g, clock))
    if sg: pk.add('signals', sg, '<f4')
    tr, gr = [], {}
    if halts: ban = unary_union([ban] + [h[4].buffer(1.6) for h in halts]); shapely.prepare(ban)
    if sat: ban = unary_union([ban] + [Point(q).buffer(2.5) for q in sat]); shapely.prepare(ban)
    def plant(x, y, gap):
        ci, cj = int(x // 8), int(y // 8)
        if any(math.dist(q, (x, y)) < gap for i in range(-1, 2) for j in range(-1, 2) for q in gr.get((ci+i, cj+j), [])): return
        gr.setdefault((ci, cj), []).append((x, y)); tr.append((x, y))
    for row in fix.get('tree_rows_px', []):
        l = LineString([px(q) for q in row]); d = 0
        while d < l.length:
            q = l.interpolate(d); d += 4.6; x, y = q.x + rnd.uniform(-.7, .7), q.y + rnd.uniform(-.7, .7)
            if mine(x, y) and not ban.contains(Point(x, y)): plant(x, y, 3.5)
    for row in fix.get('tree_rows', []):
        l = LineString(row['line']); d = 0
        while d <= l.length:
            q = l.interpolate(d); d += row['step']; x, y = q.x + rnd.uniform(-.2, .2), q.y + rnd.uniform(-.2, .2)
            if mine(x, y) and not ban.contains(Point(x, y)): plant(x, y, 3.0)
    if DESERT:                                    # palms along the streets
        keep_ = unary_union([road.buffer(1.2), FOOT.buffer(0.5)]); shapely.prepare(keep_)
        for w in ws:
            if w['k'] != 'car' or w['bridge'] or w['t']['highway'] not in ('primary', 'secondary', 'tertiary', 'residential', 'unclassified'): continue
            for s in np.arange(6 + w['id'] % 7, w['l'].length - 3, 13.0):
                q, e = w['l'].interpolate(s), w['l'].interpolate(s + 0.5); d = math.dist(q.coords[0], e.coords[0]) or 1
                for side in (1, -1):
                    x, y = q.x - (e.y - q.y) / d * side * (w['hw'] + 2.6), q.y + (e.x - q.x) / d * side * (w['hw'] + 2.6)
                    if mine(x, y) and not keep_.contains(Point(x, y)) and allb.distance(Point(x, y)) > 2.5 and not wat.contains(Point(x, y)) and not any(h[4].distance(Point(x, y)) < 2 for h in halts) and all(math.dist(o, (x, y)) > 2.5 for o in sat): plant(x, y, 8.0)
    X = np.array([(rnd.uniform(ox + 1, ox + TILE - 1), rnd.uniform(oy + 1, oy + TILE - 1), rnd.random()) for _ in range(1500)]); P = shapely.points(X[:, 0], X[:, 1]); inw = shapely.contains(wd, P); ok = ~shapely.contains(ban, P)
    for (x, y, r), i, o in zip(X, inw, ok):
        if o and r < ((0.4 if i else 0.03) if DESERT else 0.95 if i else 0.13): plant(x, y, 6.6 if i else 7.5)
    if tr: t = np.array(tr); pk.add('trees', np.stack([t[:, 0]-ox, hy(t[:, 0], t[:, 1]) + CURB, oy-t[:, 1]], 1), '<f4')
    lv = []
    over_ = deck_zone(tile, 10.5)
    for x, y, a, h, hw in lamps[key]:
        q = Point(x, y)
        if over_.contains(q): continue
        if road.buffer(0.35).contains(q) or allb.distance(q) < 2 or wat.contains(q) or any(math.dist((x, y), o) < 1.5 for o in sat) or any(h[4].distance(q) < 0.5 for h in halts): continue
        lv.append((x - ox, float(hy(x, y)) + CURB, oy - y, a, h))
    if lv: pk.add('lamps', lv, '<f4')
    # retaining walls and boxes
    for w in walls:
        if not mine(*w['a']): continue
        s = 0.0
        while s < w['L'] - 0.01:                                  # blocks of 1.5 m, courses of 0.6 m
            e = min(s + 1.5, w['L']); c = w['a'] + w['d'] * (s + e) / 2; top = float(wall_top(w, (s + e) / 2)); g0 = float(bil(H, *c)) - 0.6; y = top
            while y > g0: h = 0.6; info['blocks'].append([round(c[0]-ox, 2), round(y - h/2, 2), round(oy-c[1], 2), round(math.atan2(w['d'][1], w['d'][0]), 4), round(e - s - 0.02, 2), h - 0.02, 0.42, 'wall']); y -= h
            s = e
        top = float(wall_top(w, w['L'] - 0.1)); s = 0.0
        while s < w['return']:
            c = w['b'] + w['in'] * (s + 0.75); g0 = float(bil(H, *(c + w['d'] * 0.6))) - 0.6; y = max(top - 0.6 * int(s / 2.5), g0 + 0.9)
            info['blocks'].append([round(c[0]-ox, 2), round((y + g0) / 2, 2), round(oy-c[1], 2), round(math.atan2(w['in'][1], w['in'][0]), 4), 1.48, round(y - g0, 2), 0.42, 'wall']); s += 1.5
    for b in fix.get('boxes', []):
        if mine(*b['at']): info['blocks'].append([b['at'][0]-ox, round(float(hy(*b['at'])) + b['size'][1]/2, 2), oy-b['at'][1], math.radians(b['yaw']), *b['size'], b['material']])
    pk.save(f'{OUT}/{ix_}_{iy_}.near', info)

    # the far version: one mesh with plain shapes and colors, alpha 0.5 marks a wall with windows
    fv, fc = [], []
    def tri(p, col): fv.extend(p); fc.extend([col] * 3)
    def quad(a, b, c, d, col): tri((a, b, c), col); tri((a, c, d), col)
    def prism(q, y0, y1, side, top):
        for r in [q.exterior] + list(q.interiors):
            c = list(r.coords)
            for a, b in zip(c, c[1:]): quad((b[0]-ox, y0, oy-b[1]), (a[0]-ox, y0, oy-a[1]), (a[0]-ox, y1, oy-a[1]), (b[0]-ox, y1, oy-b[1]), side)
        for s in shapely.constrained_delaunay_triangles(q).geoms:
            s = list(orient(s, 1.0).exterior.coords)[:3]; tri([(x-ox, y1, oy-y) for x, y in (s[0], s[2], s[1])], top)
    g10 = 25; kinds = np.asarray(img)
    paved_ = [(unary_union([PV['soil'], HOLES]), (104, 92, 70, 255)), (PV['gravel'], (118, 112, 100, 255)), (PV['slabs'], (112, 112, 108, 255)), (PV['sett'], (88, 80, 76, 255))]     # the navigator tells them by these colors
    loose_ = unary_union([g for g, _ in paved_]).buffer(.1).intersection(tile)
    rs = [(p.simplify(1.0), (52, 52, 54, 255)) for p in polys(road.difference(loose_).intersection(tile).buffer(-1.4).buffer(1.4))] + [(p.simplify(1.0), col) for g, col in paved_ for p in polys(g.buffer(.1).intersection(tile).buffer(-1).buffer(1))] + [(p.simplify(1.5), (38, 58, 74, 255)) for p in polys(wat.intersection(tile))] + [(p.simplify(0.8), (92, 87, 82, 255)) for p in polys(BAL.intersection(tile).buffer(-0.6))]
    for i in range(0, TILE, g10):
        for j in range(0, TILE, g10):
            a, b = ox + i, oy + j; inw_ = wd.contains(Point(a + 12, b + 12)); col = (58, 74, 34, 255) if inw_ and not DESERT else SOIL
            p = [(x - ox, float(bil(H, x, y)) - 0.1, oy - y) for x, y in ((a, b), (a + g10, b), (a + g10, b + g10), (a, b + g10))]; quad(p[0], p[3], p[2], p[1], col)
    for q, col in rs:
        if q.is_empty or q.geom_type != 'Polygon': continue
        q = shapely.segmentize(q, 25)
        for s in shapely.constrained_delaunay_triangles(q).geoms:
            s = list(orient(s, 1.0).exterior.coords)[:3]; tri([(x-ox, float(bil(H, x, y)) + 0.35, oy-y) for x, y in (s[0], s[2], s[1])], col)
    for q in holds[key]:
        for f in q['far']: quad(*(near_(c) for c in f), (168, 184, 200, 255) if q['kind'] == 'cable' else PAINT_[q['kind']])
    for n_ in range(0, len(slabs), 9): tri([tuple(slabs[n_ + k:n_ + k + 3]) for k in (0, 3, 6)], (120, 120, 117, 255))
    for d in info['decks']:
        p = d['pts']
        for a, b in zip(p, p[1:]):
            l = lambda q, s: (q[0] - q[4] * d['hw'] * s, q[1], q[2] - q[3] * d['hw'] * s); quad(l(a, -1), l(a, 1), l(b, 1), l(b, -1), (60, 60, 62, 255))
    PAINT = {'tower': [(186, 185, 180), (152, 151, 148), (190, 178, 160), (172, 184, 192)], 'hall': [(168, 153, 122)], 'garage': [(107, 69, 54)], 'cottage': [(150, 120, 95), (170, 160, 140), (130, 95, 80)]}
    for q, y0, y1, st, i in far:
        c = [st] if isinstance(st, tuple) else PAINT.get(st, [(186, 185, 180), (172, 160, 140)]); c = c[i % len(c)]; q = q.simplify(0.8)
        if q.geom_type != 'Polygon' or q.is_empty: continue
        prism(orient(q, 1.0), y0, y1, c if len(c) == 4 else (*c, 128 if isinstance(st, tuple) or st in ('tower', 'public') else 255), (46, 46, 48, 255))
    for p in [] if DESERT else polys(wd.difference(unary_union([road.buffer(3), allb.buffer(4), wat.buffer(2)])).buffer(-1.5).simplify(3)):
        if p.area < 60: continue
        for q in polys(p.intersection(tile)):
            q = orient(shapely.segmentize(q, 25), 1.0); c = q.representative_point(); hh = float(bil(H, c.x, c.y))
            for r in [q.exterior] + list(q.interiors):
                cc = list(r.coords)
                for a, b in zip(cc, cc[1:]): ya, yb = float(bil(H, *a)), float(bil(H, *b)); quad((b[0]-ox, yb, oy-b[1]), (a[0]-ox, ya, oy-a[1]), (a[0]-ox, ya+8, oy-a[1]), (b[0]-ox, yb+8, oy-b[1]), (40, 62, 22, 200))
            for s in shapely.constrained_delaunay_triangles(q).geoms:
                s = list(orient(s, 1.0).exterior.coords)[:3]; tri([(x-ox, float(bil(H, x, y)) + 9.5, oy-y) for x, y in (s[0], s[2], s[1])], (52, 78, 28, 200))
    pk = Pack(); pk.add('v', fv, '<f4'); pk.add('c', fc, 'u1'); pk.save(f'{OUT}/{ix_}_{iy_}.far', {})
    return len(info['houses']) + len(info['buildings']), len(tr), len(cars_)

def job(key):
    try: return key, make_tile(key), None
    except shapely.errors.GEOSException: pass       # rare: the shapes almost touch, a 1 mm grid helps
    try: return key, make_tile(key, True), None
    except Exception:
        import traceback; return key, None, traceback.format_exc()[-700:]

if __name__ == '__main__':
    n = int(HALF // TILE)
    keys = [(i, j) for i in range(-n, n) for j in range(-n, n) if math.hypot(max(i * TILE, -(i + 1) * TILE, 0), max(j * TILE, -(j + 1) * TILE, 0)) < RADIUS]
    if '--only' in sys.argv: keys = [tuple(map(int, k.split(','))) for k in arg('--only', '').split(';')]
    os.makedirs(OUT, exist_ok=True); keys.sort(key=lambda k: math.hypot(*k)); tot = np.zeros(3, int); bad = 0; done = 0
    # Windows has no fork: there every process reads the map again, so it takes longer and more memory
    with (get_context('fork').Pool(8) if 'fork' in get_all_start_methods() else get_context('spawn').Pool(4)) as pool:
        for key, r, err in pool.imap_unordered(job, keys, chunksize=4):
            done += 1
            if err: bad += 1; print(key, err, flush=True) if bad < 4 else None
            else: tot += r
            if done % 400 == 0: say(done, 'of', len(keys), 'tiles')
    if '--only' not in sys.argv:
        # one mesh with the tall houses and the ground of the whole map, for the horizon
        fv, fc = [], []; st = 200
        def quad(a, b, c, d, col): fv.extend((a, b, c, a, c, d)); fc.extend([col] * 6)
        for i, j in keys:
            x, y = i * st, j * st; c = wood and any(wood[q].contains(Point(x + 100, y + 100)) for q in woodt.query(Point(x + 100, y + 100))); wa = any(water[q].contains(Point(x + 100, y + 100)) for q in watert.query(Point(x + 100, y + 100)))
            p = [(a, float(bil(H, a, b)) - 4, -b) for a, b in ((x, y), (x + st, y), (x + st, y + st), (x, y + st))]; quad(p[0], p[3], p[2], p[1], (38, 58, 74, 255) if wa else (50, 72, 28, 255) if c and not DESERT else SOIL)
        for b in B:
            if 'tall' in b:
                for v, low_, high_, look, col in volumes(b) if math.dist((0, 0), b['p'].centroid.coords[0]) < RADIUS + 200 else []:
                    if high_ < 28 or v.area < 60: continue
                    for q in polys(v.simplify(1.5)):
                        q = orient(q, 1.0); y0, y1 = b['y'] + (low_ if low_ > 2 else -6), b['y'] + high_ - 0.5; c = list(q.exterior.coords)
                        for a, d in zip(c, c[1:]): quad((d[0], y0, -d[1]), (a[0], y0, -a[1]), (a[0], y1, -a[1]), (d[0], y1, -d[1]), (*col, 64 if look < 2 else 128))
                        for s in shapely.constrained_delaunay_triangles(q).geoms: s = list(orient(s, 1.0).exterior.coords)[:3]; fv.extend([(p[0], y1, -p[1]) for p in (s[0], s[2], s[1])]); fc.extend([(46, 46, 48, 255)] * 3)
                continue
            if b['lv'] < 9 or b['p'].area < 150: continue
            q = b['p'].simplify(2).buffer(-0.8)
            if q.geom_type != 'Polygon' or q.is_empty or math.hypot(q.centroid.x, q.centroid.y) > RADIUS + 200: continue
            q = orient(q, 1.0); y0, y1 = b['y'] - 6, b['y'] + b['lv'] * 2.8 - 0.5; c = list(q.exterior.coords); col = ((186, 185, 180), (152, 151, 148), (190, 178, 160), (172, 184, 192))[b['id'] % 4]
            for a, d in zip(c, c[1:]): quad((d[0], y0, -d[1]), (a[0], y0, -a[1]), (a[0], y1, -a[1]), (d[0], y1, -d[1]), (*col, 128))
            for s in shapely.constrained_delaunay_triangles(q).geoms: s = list(orient(s, 1.0).exterior.coords)[:3]; fv.extend([(p[0], y1, -p[1]) for p in (s[0], s[2], s[1])]); fc.extend([(46, 46, 48, 255)] * 3)
        pk = Pack(); pk.add('v', fv, '<f4'); pk.add('c', fc, 'u1'); pk.save(OUT + '/horizon.far', {})
        json.dump({'tile': TILE, 'curb': CURB, 'radius': RADIUS, 'tiles': [[i, j] for i, j in keys]}, open(DATA + '/world.json', 'w'))
    say('done:', len(keys), 'tiles,', bad, 'failed; buildings, trees, cars:', tot.tolist(), 'size %.0f MB' % (sum(os.path.getsize(f'{OUT}/{f}') for f in os.listdir(OUT)) / 1e6))
