"""Makes game/models/lada.glb from the Sketchfab model data/models/vaz_2107.glb.

1891 loose parts become one body and four wheels with a few materials, in meters, nose to +Z, wheels straight.
"""
import json, os, struct
import numpy as np
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
LENGTH = 4.145                                    # of a real VAZ-2107, bumper to bumper
TREAD = 3                                         # material of the tyre tread, only the wheels have it
b = open(ROOT + '/data/models/vaz_2107.glb', 'rb').read(); n = struct.unpack('<I', b[12:16])[0]
d = json.loads(b[20:20 + n]); raw = b[28 + n:]
T = {5126: ('<f4', 4), 5125: ('<u4', 4), 5123: ('<u2', 2), 5121: ('u1', 1)}; W = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4}

def acc(i):
    a = d['accessors'][i]; v = d['bufferViews'][a['bufferView']]; t, s = T[a['componentType']]; w = W[a['type']]
    o = v.get('byteOffset', 0) + a.get('byteOffset', 0); st = v.get('byteStride', s * w)
    return np.stack([np.frombuffer(raw, t, w, o + k * st) for k in range(a['count'])]) if st != s * w else np.frombuffer(raw, t, a['count'] * w, o).reshape(-1, w)

parts = []
def walk(i, M):
    q = d['nodes'][i]; M = M @ (np.array(q['matrix'], float).reshape(4, 4).T if 'matrix' in q else np.eye(4))
    for p in d['meshes'][q['mesh']]['primitives'] if 'mesh' in q else []:
        nn = acc(p['attributes']['NORMAL']) @ np.linalg.inv(M[:3, :3]); nn = nn / np.maximum(np.linalg.norm(nn, axis=1), 1e-9)[:, None]
        if q['name'].startswith('Mesh'):          # the only other thing is a plane behind the car
            parts.append([q['name'], p['material'], acc(p['attributes']['POSITION']) @ M[:3, :3].T + M[:3, 3], nn, acc(p['indices']).reshape(-1, 3).astype(int)])
    for c in q.get('children', []): walk(c, M)
for r in d['scenes'][0]['nodes']: walk(r, np.eye(4))

V = np.concatenate([p[2] for p in parts]); lo, hi = V.min(0), V.max(0); k = LENGTH / (hi - lo)[2]; mid = (lo + hi) / 2
body = np.concatenate([p[2] for p in parts if p[1] == 8]); cx = (body[:, 0].min() + body[:, 0].max()) / 2
for p in parts:                                   # half a turn around Y: the nose goes to +Z
    p[2] = (p[2] - [cx, lo[1], mid[2]]) * [-k, k, -k]; p[3] = p[3] * [-1, 1, -1]

GLASS = {28: 'glass', 30: 'lamp_glass', 38: 'tail_glass'}
def material(name, m, v):
    f = d['materials'][m]['pbrMetallicRoughness']; z = v[:, 2].mean()
    if m == 8: return 'paint'
    if m in GLASS: return GLASS[m]
    if m == 11 and z < -1.8: return 'tail'
    if m == 16 and z > 1.5: return 'reflector'
    return 'shiny' if f.get('roughnessFactor', 1) < 0.1 else 'matte'

def join(ps):
    out = {}
    for name, m, v, nn, ix in ps:
        if m == 40: m = 15                        # a bright placeholder on the dashboard
        if m == 25 and v[:, 1].mean() < 0.3 and v[:, 2].mean() < -1.3: m = 15      # mud flaps are black
        if m == 41: m = 0                         # reversing lights are white
        g = out.setdefault(material(name, m, v), [[], [], [], [], 0]); c = d['materials'][m]['pbrMetallicRoughness'].get('baseColorFactor', [1, 1, 1, 1])
        g[0].append(v); g[1].append(nn); g[2].append(np.tile(c, (len(v), 1))); g[3].append(ix + g[4]); g[4] += len(v)
    return {q: [np.concatenate(a) for a in g[:4]] for q, g in out.items()}

nodes = []; loose = list(range(len(parts)))
for fz, side in ((1, 'Front'), (-1, 'Rear')):
    for fx, s in ((1, 'L'), (-1, 'R')):           # +X is the left side of a car that looks to +Z
        v = max((p for p in parts if p[1] == TREAD and p[2][:, 0].mean() * fx > 0 and p[2][:, 2].mean() * fz > 0), key=lambda p: len(p[4]))[2]
        c = (v.min(0) + v.max(0)) / 2; R = 0.33       # the largest rubber part is the tyre
        mine = [i for i in loose if np.hypot(*(parts[i][2] - c)[:, 1:].T).max() < R and np.abs(parts[i][2][:, 0] - c[0]).max() < (0.22 if fz > 0 else 0.13)]
        loose = [i for i in loose if i not in set(mine)]; ps = [parts[i] for i in mine]
        # The axle is the direction in which the tyre is thin.
        w, e = np.linalg.eigh(np.cov((v - c).T)); a = e[:, 0] * np.sign(e[0, 0]); yaw = np.arctan2(a[2], a[0]) if fz > 0 else 0.0; tilt = np.arcsin(a[1]) if fz > 0 else 0.0
        cy, sy, ct, st = np.cos(yaw), np.sin(yaw), np.cos(-tilt), np.sin(-tilt)
        R = np.array([[ct, -st, 0], [st, ct, 0], [0, 0, 1]]) @ np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]])
        for p in ps: p[2] = (p[2] - c) @ R.T; p[3] = p[3] @ R.T
        v = np.concatenate([p[2] for p in ps]); size = v.max(0) - v.min(0); off = (v.max(0) + v.min(0)) / 2
        for p in ps: p[2] = p[2] - off
        c = np.array([c[0], size[1] / 2, c[2]])
        print('Wheel' + side + s, 'center', c.round(3), 'size', size.round(3), 'steer %.1f tilt %.1f' % (np.degrees(yaw), np.degrees(tilt)))
        nodes.append(('Wheel' + side + s, c, join(ps)))

nodes.insert(0, ('Body', np.zeros(3), join([parts[i] for i in loose])))
g = {'asset': {'version': '2.0', 'copyright': 'VAZ 2107 by tnikita (mamont nikita), CC BY 4.0, sketchfab.com; changed'}, 'scene': 0, 'scenes': [{'nodes': list(range(len(nodes)))}], 'nodes': [], 'meshes': [], 'materials': [], 'accessors': [], 'bufferViews': []}
buf = b''; mats = {}
def put(a, kind, ct, target, mm=False):
    global buf
    g['bufferViews'].append({'buffer': 0, 'byteOffset': len(buf), 'byteLength': a.nbytes, 'target': target}); buf += a.tobytes()
    q = {'bufferView': len(g['bufferViews']) - 1, 'componentType': ct, 'count': a.size // W[kind], 'type': kind}
    if mm: q['min'], q['max'] = a.min(0).tolist(), a.max(0).tolist()
    g['accessors'].append(q); return len(g['accessors']) - 1
for name, at, surf in nodes:
    pr = []
    for m, (v, nn, c, ix) in surf.items():
        if m not in mats: mats[m] = len(mats); g['materials'].append({'name': m, 'doubleSided': True})
        pr.append({'attributes': {'POSITION': put(v.astype('<f4'), 'VEC3', 5126, 34962, True), 'NORMAL': put(nn.astype('<f4'), 'VEC3', 5126, 34962), 'COLOR_0': put(c.astype('<f4'), 'VEC4', 5126, 34962)}, 'indices': put(ix.astype('<u4').ravel(), 'SCALAR', 5125, 34963), 'material': mats[m]})
    g['meshes'].append({'name': name, 'primitives': pr}); g['nodes'].append({'name': name, 'mesh': len(g['meshes']) - 1, 'translation': at.tolist()})
    print(name, {m: len(s[3]) for m, s in surf.items()})
g['buffers'] = [{'byteLength': len(buf)}]; j = json.dumps(g).encode(); j += b' ' * (-len(j) % 4)
out = struct.pack('<4sII', b'glTF', 2, 28 + len(j) + len(buf)) + struct.pack('<I4s', len(j), b'JSON') + j + struct.pack('<I4s', len(buf), b'BIN\0') + buf
open(ROOT + '/game/models/lada.glb', 'wb').write(out)
V = np.concatenate([s[0] + at for _, at, surf in nodes for s in surf.values()]); print('size', (V.max(0) - V.min(0)).round(2), 'MB', len(out) / 1e6)
