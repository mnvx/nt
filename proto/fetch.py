"""Downloads the open data for the map of a city into data/cache/<city>. A file that exists is not requested again. Usage: fetch.py [--city name]"""
import json, math, os, re, sys, time, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
from city import CACHE as C, LAT, LON, SPEC
os.makedirs(C, exist_ok=True); H = {'User-Agent': 'nt-citygen/1.0'}
R = SPEC['radius'] + 300
KX, KY = 111320 * math.cos(math.radians(LAT)), 111132
def put(path, b):
    """A file appears only when it is whole, so the script can be stopped at any moment and started again."""
    part = '%s.%d.part' % (path, os.getpid()); open(part, 'wb').write(b); os.replace(part, path)
# Public servers with the same data. One that refuses is left alone for a while, also by the next runs: asking again only makes the ban longer
SERVERS = ['https://overpass-api.de/api/interpreter', 'https://overpass.private.coffee/api/interpreter', 'https://overpass.kumi.systems/api/interpreter', 'https://maps.mail.ru/osm/tools/overpass/api/interpreter']
REST = os.path.join(os.path.dirname(C), 'servers.json')
def resting():
    try: return {k: v for k, v in json.load(open(REST)).items() if v > time.time()}
    except (OSError, ValueError): return {}
LAST = {}                                         # server -> when it has answered: they ask for 10 seconds between requests
def ask(query):
    data = urllib.parse.urlencode({'data': query}).encode()
    end = time.time() + 1200; tries = 0
    while time.time() < end:
        off = resting(); free = [u for u in SERVERS if u not in off]
        if not free:                              # all are busy: wait here for the first of them
            pause = min(off.values()) - time.time() + 1
            if time.time() + pause > end: break
            print('Все серверы карт заняты, жду %d с и продолжаю сам' % pause, flush=True); time.sleep(max(pause, 1)); continue
        u = free[0]; host = urllib.parse.urlparse(u).hostname; time.sleep(max(0, LAST.get(u, 0) + 12 - time.time()))
        try:
            b = urllib.request.urlopen(urllib.request.Request(u, data=data, headers=H), timeout=170).read(); d = json.loads(b)
            if 'error' in d.get('remark', ''): raise ValueError(d['remark'][:80])      # an answer that is cut must not stay in the cache
            LAST[u] = time.time(); return b, len(d['elements'])
        except Exception as e:
            try: why = ' '.join(re.sub(r'<[^>]+>', ' ', e.read(4000).decode('utf-8', 'replace')).split()) if hasattr(e, 'read') else str(e)
            except Exception: why = ''
            why = why[why.find('Error'):] if 'Error' in why else why       # the page of the server says what is wrong
            code = getattr(e, 'code', 0); busy = code in (502, 503, 504) or isinstance(e, (ValueError, TimeoutError)); tries += busy; pause = min(1 + tries // 4, 5) if busy else 30; asked = re.search(r'wait (\d+) seconds', why)
            if asked and tries < 8: pause = min(int(asked[1]) + 3, 300) / 60
            print('%s %s (%s), %s его не трогаю' % (host, 'перегружен' if busy else 'не пускает' if code in (403, 429) else 'не отвечает', code or type(e).__name__, '%d с' % (pause * 60) if pause < 1 else '%d мин' % pause) + ('\n    его ответ: ' + why[:220] if why else ''), flush=True)
            put(REST, json.dumps({**resting(), u: time.time() + pause * 60}).encode())
    wait = max(1, round((min(resting().values(), default=time.time()) - time.time()) / 60 + 0.5))
    print('Серверы карт сейчас не отдают данные. Запусти ту же команду ещё раз через %d мин: она продолжит с того же места' % wait, flush=True); raise SystemExit(3)
def get(url):
    for pause in (2, 5, 15, 0):
        try: return urllib.request.urlopen(urllib.request.Request(url, headers=H), timeout=40).read()
        except Exception as e: err = e; time.sleep(pause)
    print('Высоты не скачались (%s). Проверь интернет и запусти ту же команду ещё раз: она продолжит с того же места' % type(err).__name__, flush=True); raise SystemExit(3)
bb = '%.5f,%.5f,%.5f,%.5f' % (LAT - R/KY, LON - R/KX, LAT + R/KY, LON + R/KX)
Q = {
    'roads': 'way[highway];',
    'signals': 'node[highway=traffic_signals];node[highway=crossing][crossing=traffic_signals];node[highway=crossing]["crossing:signals"=yes];',
    'stops': 'node[highway=bus_stop];nwr[public_transport=platform];nwr[amenity=shelter][shelter_type=public_transport];node[railway=tram_stop];rel[route~"^(bus|trolleybus|tram|share_taxi)$"];',
    'buildings': 'way[building];relation[building][type=multipolygon];node[entrance];',
    'areas': 'way[natural~"^(wood|water|scrub)$"];relation[natural~"^(wood|water)$"];way[landuse=forest];relation[landuse=forest];way[waterway~"^(river|stream|canal)$"];way[leisure~"^(playground|pitch|fitness_station|track)$"];way[amenity=parking];way[barrier~"^(fence|wall)$"];way[railway~"^(rail|tram)$"];',
    'bridges': 'way["bridge:structure"];nwr[man_made=bridge];rel[type=bridge];nwr["bridge:support"];nwr[man_made=tower]["tower:type"~"suspension|pylon|bridge"];nwr["building:part"~"pylon|pier"];',      # what holds them: cables, trusses, arches, and where the pylons are
}
if 'style' in SPEC: Q['extra'] = 'way["building:part"]["building:part"!="no"];way[natural=coastline];'      # cities of make city: the real shapes of towers, the sea
def osm(k):
    p = f'{C}/osm5_{k}.json'
    if os.path.exists(p): return
    b, n = ask(f'[out:json][timeout:{160 if k in ("roads", "buildings", "areas") else 60}][bbox:{bb}];({Q[k]});out geom;'); put(p, b); print(k, n, len(b) // 1000000, 'MB', flush=True)
def whole(p):
    if not os.path.exists(p) or os.path.getsize(p) < 100: return False
    with open(p, 'rb') as f: f.seek(-12, 2); return b'IEND' in f.read()
def tile(a):
    p = f'{C}/dem_14_{a[0]}_{a[1]}.png'
    if not whole(p): put(p, get(f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/14/{a[0]}/{a[1]}.png'))
def t(lat, lon):
    n = 2 ** 14; r = math.radians(lat); return int((lon + 180) / 360 * n), int((1 - math.asinh(math.tan(r)) / math.pi) / 2 * n)
x0, y0 = t(LAT + (R+300)/KY, LON - (R+300)/KX); x1, y1 = t(LAT - (R+300)/KY, LON + (R+300)/KX)
T = [(x, y) for x in range(x0, x1+1) for y in range(y0, y1+1)]
with ThreadPoolExecutor(6) as pool: list(pool.map(tile, T))
print('terrain', len(T), (x0, y0, x1, y1), flush=True)
for k in Q: osm(k)                                # one by one: the servers do not like many requests at once
print('done')
