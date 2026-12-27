"""Downloads the open data for the map of a city into data/cache/<city>. A file that exists is not requested again. Usage: fetch.py [--city name]"""
import json, math, os, sys, time, urllib.parse, urllib.request
from concurrent.futures import ThreadPoolExecutor
from city import CACHE as C, LAT, LON, SPEC
os.makedirs(C, exist_ok=True); H = {'User-Agent': 'nt-citygen/1.0'}
R = SPEC['radius'] + 300
KX, KY = 111320 * math.cos(math.radians(LAT)), 111132
def get(url, data=None, wait=170):
    for k in range(3):
        try: return urllib.request.urlopen(urllib.request.Request(url, data=data, headers=H), timeout=wait).read()
        except Exception as e:
            print('retry', type(e).__name__, getattr(e, 'code', ''), flush=True); time.sleep((8, 25, 1)[k])
    raise SystemExit(3)
bb = '%.5f,%.5f,%.5f,%.5f' % (LAT - R/KY, LON - R/KX, LAT + R/KY, LON + R/KX)
Q = {
    'roads': 'way[highway];',
    'signals': 'node[highway=traffic_signals];node[highway=crossing][crossing=traffic_signals];node[highway=crossing]["crossing:signals"=yes];',
    'stops': 'node[highway=bus_stop];nwr[public_transport=platform];nwr[amenity=shelter][shelter_type=public_transport];node[railway=tram_stop];rel[route~"^(bus|trolleybus|tram|share_taxi)$"];',
    'buildings': 'way[building];relation[building][type=multipolygon];node[entrance];',
    'areas': 'way[natural~"^(wood|water|scrub)$"];relation[natural~"^(wood|water)$"];way[landuse=forest];relation[landuse=forest];way[waterway~"^(river|stream|canal)$"];way[leisure~"^(playground|pitch|fitness_station|track)$"];way[amenity=parking];way[barrier~"^(fence|wall)$"];way[railway~"^(rail|tram)$"];',
}
def osm(k):
    p = f'{C}/osm5_{k}.json'
    if os.path.exists(p): return
    b = get('https://overpass-api.de/api/interpreter', urllib.parse.urlencode({'data': f'[out:json][timeout:160][bbox:{bb}];({Q[k]});out geom;'}).encode())
    n = len(json.loads(b)['elements']); open(p + '.part', 'wb').write(b); os.rename(p + '.part', p); print(k, n, len(b) // 1000000, 'MB', flush=True)
def tile(a):
    p = f'{C}/dem_14_{a[0]}_{a[1]}.png'
    if not os.path.exists(p): b = get(f'https://s3.amazonaws.com/elevation-tiles-prod/terrarium/14/{a[0]}/{a[1]}.png', wait=40); open(p, 'wb').write(b)
def t(lat, lon):
    n = 2 ** 14; r = math.radians(lat); return int((lon + 180) / 360 * n), int((1 - math.asinh(math.tan(r)) / math.pi) / 2 * n)
x0, y0 = t(LAT + (R+300)/KY, LON - (R+300)/KX); x1, y1 = t(LAT - (R+300)/KY, LON + (R+300)/KX)
with ThreadPoolExecutor(2) as a, ThreadPoolExecutor(6) as b:
    j = [a.submit(osm, k) for k in Q]; T = [(x, y) for x in range(x0, x1+1) for y in range(y0, y1+1)]
    list(b.map(tile, T)); print('terrain', len(T), (x0, y0, x1, y1), flush=True); [k.result() for k in j]
print('done')
