"""Makes game/cities/<name>.json for any place of the world. Usage: newcity.py <name> <place> [radius in km], the place is words or "latitude,longitude".

Only the center and the style are chosen here. proto/world.py puts the cars on a street near the center when it builds the map.
"""
import json, os, re, sys, time, urllib.parse, urllib.request
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOVIET = 'ru by ua kz kg uz tj tm am az ge md lt lv ee mn'.split()                                  # panel houses, birches, signs in Russian
DESERT = 'ae sa qa kw bh om ye iq jo eg ly dz mr sd ne td ml'.split()                               # sand and palms
LEFT = 'gb ie mt cy in pk bd lk np bt th my sg id bn tl jp hk mo au nz pg fj za na bw zw zm mz mw tz ke ug sz ls mu sc jm bs bb tt gy sr'.split()      # cars drive on the left
FILLER = r'\b(district|area|neighbou?rhood|quarter|район|микрорайон|мкр|город|квартал)\b\.?'

def ask(path, **q):
    url = 'https://nominatim.openstreetmap.org/' + path + '?' + urllib.parse.urlencode({**q, 'format': 'jsonv2', 'addressdetails': 1, 'accept-language': 'en'})
    for k in range(3):
        try: return json.load(urllib.request.urlopen(urllib.request.Request(url, headers={'User-Agent': 'nt-citygen/1.0'}), timeout=40))
        except OSError as e: err = e; time.sleep(3 + k * 5)
    raise SystemExit('Поиск места не отвечает: %s. Проверь интернет и попробуй ещё раз' % err)

def score(r, first):
    kind = {'boundary': 3, 'place': 3, 'landuse': 2, 'leisure': 2, 'tourism': 2, 'building': 0}.get(r['category'], 1)
    return (1 if r['type'] == 'industrial' else kind) * 0.5 + r.get('importance', 0) + 0.1 * first

def find(place):
    m = re.fullmatch(r'\s*(-?\d+(?:\.\d+)?)\s*[,; ]\s*(-?\d+(?:\.\d+)?)\s*', place)
    if m:
        lat, lon = float(m[1]), float(m[2])
        if abs(lat) > 80 or abs(lon) > 180: raise SystemExit('Таких координат нет: сначала широта, потом долгота')
        r = ask('reverse', lat=lat, lon=lon, zoom=14); return lat, lon, r.get('display_name', place), r.get('address', {}).get('country_code', ''), []
    short = re.sub(r'[\s,]+$', '', re.sub(r'\s{2,}', ' ', re.sub(FILLER, '', place, flags=re.I))).strip(' ,')
    got = [(score(r, True), r) for r in ask('search', q=place, limit=5)]
    if short and short != place and not any(r['category'] in ('boundary', 'place') for _, r in got): time.sleep(1.1); got += [(score(r, False), r) for r in ask('search', q=short, limit=5)]     # "DIFC district" knows less than "DIFC"
    if not got: raise SystemExit('Не нашёл такое место: %s. Попробуй иначе или дай координаты: PLACE="25.2128,55.2776"' % place)
    got = [r for _, r in sorted(got, key=lambda q: -q[0])]; r = got[0]
    return float(r['lat']), float(r['lon']), r['display_name'], r['address'].get('country_code', ''), [q['display_name'] for q in got[1:4] if q['display_name'] != r['display_name']]

if __name__ == '__main__':
    name, place = sys.argv[1], sys.argv[2]; radius = int(1000 * float(sys.argv[3])) if len(sys.argv) > 3 else 5000
    lat, lon, title, country, others = find(place)
    spec = {'_comment': 'Made by make city. style: soviet, desert or world. Places are [east, north] in meters from the center, angles are in radians: 0 looks south, counter-clockwise. Without cars, walker and street the next build of the map chooses them again.',
            'name': title, 'place': place, 'lat': round(lat, 6), 'lon': round(lon, 6), 'radius': radius, 'style': 'soviet' if country in SOVIET else 'desert' if country in DESERT else 'world', 'left': country in LEFT}
    print('Нашёл:', title)
    for q in others: print('  ещё похоже:', q)
    file = f'{ROOT}/game/cities/{name}.json'
    with open(file + '.tmp', 'w', encoding='utf-8') as f: json.dump(spec, f, ensure_ascii=False, indent='\t')
    os.replace(file + '.tmp', file)
