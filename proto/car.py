"""Makes the small cars in game/models from the big Sketchfab models in data/models (not in git, links in game/CREDITS.md).

Every car becomes a body and four wheels with a few materials: meters, nose to +Z, wheels straight, colors in the vertices,
no textures, and only as many triangles as the eye needs. Needs numpy, pillow, meshoptimizer.
Usage: car.py [lada] [fusion] [creta]
"""
import ctypes, io, json, os, struct, sys
import meshoptimizer as mo
import numpy as np
from PIL import Image
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
T = {5126: ('<f4', 4), 5125: ('<u4', 4), 5123: ('<u2', 2), 5121: ('u1', 1)}; W = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}
unit = lambda a: a / np.maximum(np.linalg.norm(a, axis=1), 1e-9)[:, None]

def load(path):
    """All triangles in world axes: [node name, material, points, normals, triangles, linear colors]."""
    b = open(path, 'rb').read(); n = struct.unpack('<I', b[12:16])[0]; d = json.loads(b[20:20 + n]); raw = b[28 + n:]; tex = {}
    def acc(i):
        a = d['accessors'][i]; v = d['bufferViews'][a['bufferView']]; t, s = T[a['componentType']]; w = W[a['type']]
        o = v.get('byteOffset', 0) + a.get('byteOffset', 0); st = v.get('byteStride', s * w)
        if st == s * w: return np.frombuffer(raw, t, a['count'] * w, o).reshape(-1, w)
        q = np.frombuffer(raw, 'u1', st * (a['count'] - 1) + s * w, o); return np.lib.stride_tricks.as_strided(q, (a['count'], s * w), (st, 1)).copy().view(t).reshape(-1, w)
    def color(m, p, count):
        f = d['materials'][m].get('pbrMetallicRoughness', {}); c = np.tile(np.array(f.get('baseColorFactor', [1, 1, 1, 1]), float)[:3], (count, 1)); t = f.get('baseColorTexture')
        if not t or 'TEXCOORD_0' not in p['attributes']: return c
        k = d['textures'][t['index']]['source']
        if k not in tex:
            v = d['bufferViews'][d['images'][k]['bufferView']]; o = v.get('byteOffset', 0); im = Image.open(io.BytesIO(raw[o:o + v['byteLength']])).convert('RGB')
            tex[k] = (np.asarray(im.resize((max(1, im.width // 4), max(1, im.height // 4)), Image.BOX)) / 255.0) ** 2.2
        im = tex[k]; uv = acc(p['attributes']['TEXCOORD_0']) % 1.0; return c * im[(uv[:, 1] * (im.shape[0] - 1)).astype(int), (uv[:, 0] * (im.shape[1] - 1)).astype(int)]
    def local(q):
        if 'matrix' in q: return np.array(q['matrix'], float).reshape(4, 4).T
        M = np.eye(4)
        if 'rotation' in q: x, y, z, w = q['rotation']; M[:3, :3] = [[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)], [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)], [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]]
        M[:3, :3] = M[:3, :3] * np.array(q.get('scale', [1, 1, 1])); M[:3, 3] = q.get('translation', [0, 0, 0]); return M
    parts = []
    def walk(i, M):
        q = d['nodes'][i]; M = M @ local(q)
        for p in d['meshes'][q['mesh']]['primitives'] if 'mesh' in q else []:
            if p.get('mode', 4) != 4: continue    # loose edges
            v = acc(p['attributes']['POSITION']) @ M[:3, :3].T + M[:3, 3]; ix = acc(p['indices']).reshape(-1, 3).astype(int)
            if 'NORMAL' in p['attributes']: nn = unit(acc(p['attributes']['NORMAL']) @ np.linalg.inv(M[:3, :3]))
            else: f = np.cross(v[ix[:, 1]] - v[ix[:, 0]], v[ix[:, 2]] - v[ix[:, 0]]); nn = np.zeros_like(v); [np.add.at(nn, ix[:, k], f) for k in range(3)]; nn = unit(nn)
            parts.append([q.get('name', ''), p['material'], v, nn, ix, color(p['material'], p, len(v))])
        for c in q.get('children', []): walk(c, M)
    for r in d['scenes'][0]['nodes']: walk(r, np.eye(4))
    return d, parts

def cut(p, keep):
    """The triangles of a part chosen by a mask."""
    ix = p[4][keep]; u, inv = np.unique(ix, return_inverse=True); return [p[0], p[1], p[2][u], p[3][u], inv.reshape(-1, 3), p[5][u]]

def place(parts, body, length, turn):
    """Real size, the middle at zero, the nose to +Z."""
    v = np.concatenate([p[2] for p in parts if p[1] in body]); lo, hi = v.min(0), v.max(0); k = length / (hi - lo)[2]; s = -1 if turn else 1
    low = min(p[2][:, 1].min() for p in parts)
    for p in parts: p[2] = (p[2] - [(lo[0] + hi[0]) / 2, low, (lo[2] + hi[2]) / 2]) * [s * k, k, s * k]; p[3] = p[3] * [s, 1, s]

def straight(ps, c, front, tyre):
    """Turns a wheel so that its axle is exactly along X. The axle is the direction in which the tyre is thin."""
    w, e = np.linalg.eigh(np.cov((tyre - c).T)); a = e[:, 0] * np.sign(e[0, 0]); yaw = np.arctan2(a[2], a[0]) if front else 0.0; tilt = np.arcsin(a[1]) if front else 0.0
    cy, sy, ct, st = np.cos(yaw), np.sin(yaw), np.cos(-tilt), np.sin(-tilt); R = np.array([[ct, -st, 0], [st, ct, 0], [0, 0, 1]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
    for p in ps: p[2] = (p[2] - c) @ R.T; p[3] = p[3] @ R.T
    v = np.concatenate([p[2] for p in ps]); size = v.max(0) - v.min(0)
    for p in ps: p[2] = p[2] - (v.max(0) + v.min(0)) / 2
    return np.array([c[0], size[1] / 2, c[2]]), size

def lada():
    d, parts = load(ROOT + '/data/models/vaz_2107.glb'); parts = [p for p in parts if p[0].startswith('Mesh')]; TREAD = 3
    v = np.concatenate([p[2] for p in parts]); lo, hi = v.min(0), v.max(0); k = 4.145 / (hi - lo)[2]; mid = (lo + hi) / 2
    paint = np.concatenate([p[2] for p in parts if p[1] == 8]); cx = (paint[:, 0].min() + paint[:, 0].max()) / 2
    for p in parts: p[2] = (p[2] - [cx, lo[1], mid[2]]) * [-k, k, -k]; p[3] = p[3] * [-1, 1, -1]
    white = np.array(d['materials'][0]['pbrMetallicRoughness'].get('baseColorFactor', [1, 1, 1, 1]))[:3]; black = np.array(d['materials'][15]['pbrMetallicRoughness'].get('baseColorFactor', [1, 1, 1, 1]))[:3]
    def material(p):
        m, v = p[1], p[2]; z = v[:, 2].mean()
        if m == 40 or m == 25 and v[:, 1].mean() < 0.3 and z < -1.3: m = 15; p[5] = np.tile(black, (len(v), 1))    # a placeholder on the dashboard, mud flaps
        if m == 41: m = 0; p[5] = np.tile(white, (len(v), 1))      # reversing lights
        if m == 8: return 'paint'
        if m in (28, 30, 38): return {28: 'glass', 30: 'lamp_glass', 38: 'tail_glass'}[m]
        if m == 11 and z < -1.8: return 'tail'
        if m == 16 and z > 1.5: return 'reflector'
        return 'shiny' if d['materials'][m]['pbrMetallicRoughness'].get('roughnessFactor', 1) < 0.1 else 'matte'
    wheels = []; loose = list(range(len(parts)))
    for fz in (1, -1):
        for fx in (1, -1):                        # +X is the left side of a car that looks to +Z
            v = max((p for p in parts if p[1] == TREAD and p[2][:, 0].mean() * fx > 0 and p[2][:, 2].mean() * fz > 0), key=lambda p: len(p[4]))[2]; c = (v.min(0) + v.max(0)) / 2
            mine = {i for i in loose if np.hypot(*(parts[i][2] - c)[:, 1:].T).max() < 0.33 and np.abs(parts[i][2][:, 0] - c[0]).max() < (0.22 if fz > 0 else 0.13)}
            loose = [i for i in loose if i not in mine]; ps = [parts[i] for i in sorted(mine)]; wheels.append((*straight(ps, c, fz > 0, v), ps))
    return [parts[i] for i in loose], wheels, material, 0.0006

def fusion():
    d, parts = load(ROOT + '/data/models/2009_ford_fusion_europe.glb'); PAINT, GLASS, RUBBER = 1, 19, 21
    place(parts, (PAINT,), 4.02, True)
    g = next(p for p in parts if p[0].startswith('door_rf_ok_glass')); parts.append(['door_lf_glass', GLASS, g[2] * [-1, 1, 1], g[3] * [-1, 1, 1], g[4][:, ::-1], g[5]])     # the model has no glass in this door
    body = [p for p in parts if p[1] != RUBBER]; wheels = []
    for name in ('fl', 'fr', 'rl', 'rr'):
        p = next(p for p in parts if p[0].startswith('wheel_' + name)); v = p[2]; c = (v.min(0) + v.max(0)) / 2; R = (v[:, 1].max() - v[:, 1].min()) / 2; at, size = straight([p], c, name[0] == 'f', v)
        rim = np.hypot(p[2][:, 1], p[2][:, 2])[p[4]].max(1) < R * 0.69; a, b = cut(p, rim), cut(p, ~rim); a[1] = 100; a[5][:] = 0.42; b[5][:] = 0.013; wheels.append((at, size, [a, b]))
    def material(p):
        m, z = p[1], p[2][:, 2].mean()
        if m == PAINT: return 'paint'
        if m == GLASS or m == 16: return 'glass'
        if m == 14: return 'lamp_glass'
        if m == 15: return 'tail_glass'
        if m == 13: return 'tail'
        if m == 4: return 'reflector' if z > 1.5 else 'tail' if z < -1.5 else 'matte'
        return 'shiny' if m in (5, 100) else 'matte'
    # One lamp part goes over the front and the back.
    out = []
    for p in body:
        if p[1] == 4 and np.ptp(p[2][:, 2]) > 2: z = p[2][:, 2][p[4]].mean(1); out += [cut(p, z > 0), cut(p, z <= 0)]
        else: out.append(p)
    return out, wheels, material, 0.0012

def creta():
    d, parts = load(ROOT + '/data/models/hyundai_creta.glb'); PAINT, TYRE, RIM = 10, 55, 38
    parts = [p for p in parts if p[1] != 4]       # a ground plate
    place(parts, (PAINT,), 4.27, False); wheels = []; body = [p for p in parts if p[1] not in (TYRE, RIM)]; round_ = [p for p in parts if p[1] in (TYRE, RIM)]
    four = [(fz, [p for p in round_ if p[2][:, 0].mean() * fx > 0 and p[2][:, 2].mean() * fz > 0]) for fz in (1, -1) for fx in (1, -1)]
    for fz, ps in four:
        v = next(p for p in ps if p[1] == TYRE)[2]; wheels.append((*straight(ps, (v.min(0) + v.max(0)) / 2, fz > 0, v), ps))
    out = []
    for p in body:                                # lamps of one material are at both ends of the car
        if p[1] in (2, 21, 22, 23, 60) and np.ptp(p[2][:, 2]) > 2: z = p[2][:, 2][p[4]].mean(1); out += [cut(p, z > 0), cut(p, z <= 0)]
        else: out.append(p)
    def material(p):
        m, z = p[1], p[2][:, 2].mean()
        if m == PAINT: return 'paint'
        if m == 28: return 'tail_glass'
        if m == 23 and z > 1: return 'lamp_glass'
        if m in (20, 23, 35): return 'glass'
        if m in (2, 21, 41, 60) and z > 1: return 'reflector'
        return 'shiny' if m in (1, 2, 12, 30, 32, RIM) else 'matte'
    return out, wheels, material, 0.0012

def join(ps, material, err):
    """Parts by material, then every group gets fewer triangles. err: how far the surface may move, meters."""
    out = {}
    for p in ps: out.setdefault(material(p), []).append(p)
    for name, g in out.items():
        at = np.cumsum([0] + [len(p[2]) for p in g]); v, nn, c = (np.concatenate([p[i] for p in g]) for i in (2, 3, 5)); ix = np.concatenate([p[4] + a for p, a in zip(g, at)])
        key = np.concatenate([np.round(v * 5000), np.round(nn * 50), np.round(np.sqrt(c) * 24)], 1).astype(np.int32); _, first, inv = np.unique(key, axis=0, return_index=True, return_inverse=True)
        v, nn, c, ix = v[first], nn[first], c[first], inv.reshape(-1)[ix]; ix = ix[(ix[:, 0] != ix[:, 1]) & (ix[:, 1] != ix[:, 2]) & (ix[:, 0] != ix[:, 2])]
        smooth = name in ('paint', 'glass'); e = err * (0.5 if smooth else 2.5); bend = 0.3 if smooth else e * 1.6    # wrong normals make doors look dented
        dst = np.zeros(ix.size, np.uint32)
        n = mo.simplify_with_attributes(dst, ix.astype(np.uint32).ravel(), v.astype(np.float32), np.concatenate([nn, np.sqrt(c)], 1).astype(np.float32), np.array([bend] * 3 + [e * 3] * 3, np.float32),
                                        target_index_count=0, target_error=ctypes.c_float(e), options=mo.SIMPLIFY_ERROR_ABSOLUTE | mo.SIMPLIFY_PRUNE)
        u, inv = np.unique(dst[:n], return_inverse=True); out[name] = (v[u], nn[u], c[u], inv.reshape(-1, 3))
    return {k: s for k, s in out.items() if len(s[3])}

def save(path, nodes, title):
    g = {'asset': {'version': '2.0', 'copyright': title}, 'scene': 0, 'scenes': [{'nodes': list(range(len(nodes)))}], 'nodes': [], 'meshes': [], 'materials': [], 'accessors': [], 'bufferViews': []}
    buf = bytearray(); mats = {}
    def put(a, kind, ct, target, **more):
        g['bufferViews'].append({'buffer': 0, 'byteOffset': len(buf), 'byteLength': a.nbytes, 'target': target}); buf.extend(a.tobytes()); buf.extend(b'\0' * (-len(buf) % 4))
        g['accessors'].append({'bufferView': len(g['bufferViews']) - 1, 'componentType': ct, 'count': a.size // W[kind], 'type': kind, **more}); return len(g['accessors']) - 1
    for name, at, surf in nodes:
        pr = []
        for m, (v, nn, c, ix) in surf.items():
            if m not in mats: mats[m] = len(mats); g['materials'].append({'name': m, 'doubleSided': True})
            v = v.astype('<f4'); at_ = {'POSITION': put(v, 'VEC3', 5126, 34962, min=v.min(0).tolist(), max=v.max(0).tolist()), 'NORMAL': put(nn.astype('<f4'), 'VEC3', 5126, 34962)}
            if m in ('matte', 'shiny'): at_['COLOR_0'] = put((np.clip(np.concatenate([c, np.ones((len(c), 1))], 1), 0, 1) * 65535).astype('<u2'), 'VEC4', 5123, 34962, normalized=True)
            small = len(v) < 65535; pr.append({'attributes': at_, 'indices': put(ix.astype('<u2' if small else '<u4').ravel(), 'SCALAR', 5123 if small else 5125, 34963), 'material': mats[m]})
        g['meshes'].append({'name': name, 'primitives': pr}); g['nodes'].append({'name': name, 'mesh': len(g['meshes']) - 1, 'translation': [float(q) for q in at]})
    g['buffers'] = [{'byteLength': len(buf)}]; j = json.dumps(g).encode(); j += b' ' * (-len(j) % 4)
    open(path, 'wb').write(struct.pack('<4sII', b'glTF', 2, 28 + len(j) + len(buf)) + struct.pack('<I4s', len(j), b'JSON') + j + struct.pack('<I4s', len(buf), b'BIN\0') + buf)

CARS = {'lada': (lada, 'VAZ 2107 by tnikita (mamont nikita), CC BY 4.0, sketchfab.com; changed'), 'fusion': (fusion, '2009 Ford Fusion Europe by BHP3D, CC BY 4.0, sketchfab.com; changed'), 'creta': (creta, 'Hyundai Creta by Nieve5677, CC BY 4.0, sketchfab.com; changed')}
for car in sys.argv[1:] or CARS:
    make, title = CARS[car]; body, wheels, material, err = make(); before = sum(len(p[4]) for p in body) + sum(len(p[4]) for w in wheels for p in w[2])
    nodes = [('Body', np.zeros(3), join(body, material, err))]
    for name, (at, size, ps) in zip(('WheelFrontL', 'WheelFrontR', 'WheelRearL', 'WheelRearR'), wheels):
        assert (at[0] > 0) == name.endswith('L') and (at[2] > 0) == ('Front' in name), (car, name, at); nodes.append((name, at, join(ps, material, err))); print(' ', name, 'center', at.round(3), 'size', size.round(3))
    path = f'{ROOT}/game/models/{car}.glb'; save(path, nodes, title); b = nodes[0][2]; v = np.concatenate([s[0] for s in b.values()])
    print(car, 'triangles', before, '->', sum(len(s[3]) for _, _, q in nodes for s in q.values()), {k: len(s[3]) for k, s in b.items()}, 'size', np.ptp(v, axis=0).round(2), 'top %.2f' % v[:, 1].max(), 'MB %.2f' % (os.path.getsize(path) / 1e6))
