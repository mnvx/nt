"""The city that the other scripts work on: --city <name>, moscow by default.

Its center and its start are in game/cities/<name>.json, the fixes over the open map in data/corrections/<name>.json,
the downloaded data in data/cache/<name>, the ready map in game/data/<name>.
"""
import json, os, sys
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
arg = lambda k, d: sys.argv[sys.argv.index(k) + 1] if k in sys.argv else d
CITY = arg('--city', 'moscow')
_path = f'{ROOT}/game/cities/{CITY}.json'
if not os.path.exists(_path): raise SystemExit(f'No such city: {CITY}. Known: ' + ', '.join(sorted(f[:-5] for f in os.listdir(ROOT + '/game/cities') if f.endswith('.json'))))
SPEC = json.load(open(_path, encoding='utf-8'))
LAT, LON = SPEC['lat'], SPEC['lon']
CACHE, DATA = f'{ROOT}/data/cache/{CITY}', f'{ROOT}/game/data/{CITY}'
_fix = f'{ROOT}/data/corrections/{CITY}.json'
FIX = json.load(open(_fix, encoding='utf-8')) if os.path.exists(_fix) else {}
