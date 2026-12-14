#!/usr/bin/env python3
"""Mesh-radio settings for every country, from the public maps: what Meshtastic and MeshCore radios near you use.

    python tools/make-mesh-table.py                 download the maps, update the "mesh" section of mux/web/catalog.json
    python tools/make-mesh-table.py --cache DIR     keep the downloads in DIR (and reuse them for a day)

Only the Python standard library is needed. It runs monthly on GitHub (.github/workflows/mesh-table.yml); the apps get the
new table with the next download-list update (Tools > Updates), and it then works offline.

Sources
  MeshCore:   https://map.meshcore.dev/api/v1/nodes (radios that chose to be on the map, with their radio settings)
              https://api.meshcore.nz/api/v1/config (the community's suggested presets, to name a match)
  Meshtastic: https://meshmap.net/nodes.json (radios heard over MQTT in the last days, with region and modem preset)
  Borders:    Natural Earth 1:50m countries (public domain)
  Area names: GeoNames cities15000 (CC BY 4.0): each area is named after the biggest town near it
The rules for Meshtastic's frequency region (where a country has too few radios on the map) follow each country's
license-free band; they are marked "rule" in the table, so the app can say they are not from the map.
"""
import argparse, datetime as dt, io, json, math, os, re, sys, time, unicodedata, urllib.request, zipfile
from collections import Counter, defaultdict

UA = 'BugoutMux-mesh-table (+https://github.com/Muxumuscode/bugout-disk)'
URLS = {
    'mc-nodes.json': 'https://map.meshcore.dev/api/v1/nodes',
    'mc-config.json': 'https://api.meshcore.nz/api/v1/config',
    'mt-nodes.json': 'https://meshmap.net/nodes.json',
    'cities15000.zip': 'https://download.geonames.org/export/dump/cities15000.zip',
    'ne50.geojson': 'https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_50m_admin_0_countries.geojson',
}
ACTIVE_DAYS_MC = 60     # a MeshCore repeater counts if it advertised in the last 60 days
ACTIVE_DAYS_MT = 30     # a Meshtastic radio counts if it was heard in the last 30 days
CELL = 1.0              # areas are 1-degree squares (about 110 km); each keeps the average position of its radios
MAX_CELLS = 40          # per network and country: the busiest areas
MIN_MAP = 5             # radios with a reported region needed before the map overrides the rule

# Meshtastic frequency region by the country's license-free band, when the map has too few radios there.
RULE_REGION = {
    **{c: 'US' for c in 'US CA MX PR GT BZ SV HN NI CR PA CU DO HT JM BS BB TT AG DM GD KN LC VC AW CW KY TC VG VI BM CO VE EC PE BO PY UY AR CL GY SR GU AS MP'.split()},
    'BR': 'BR_902', 'RU': 'RU', 'BY': 'RU', 'UA': 'UA_868', 'KZ': 'KZ_863', 'IN': 'IN', 'JP': 'JP', 'KR': 'KR', 'TW': 'TW', 'CN': 'CN',
    'TH': 'TH', 'MY': 'MY_919', 'SG': 'SG_923', 'PH': 'PH_915', 'NP': 'NP_865', 'AU': 'ANZ', 'NZ': 'ANZ',
}
EU_868 = set('AD AL AT BA BE BG CH CY CZ DE DK EE ES FI FO FR GB GG GI GR HR HU IE IM IS IT JE LI LT LU LV MC MD ME MK MT NL NO PL PT RO RS SE SI SK SM VA XK '
             'AE BH IL JO KW LB OM QA SA TR EG MA DZ TN ZA KE NG GH MZ NA BW ZM ZW TZ UG RW ET SN CI CM AO'.split())
REGIONS = set('US EU_433 EU_868 CN JP ANZ ANZ_433 KR TW RU IN NZ_865 TH LORA_24 UA_433 UA_868 MY_433 MY_919 SG_923 PH_433 PH_868 PH_915 KZ_433 KZ_863 NP_865 BR_902'.split())
PRESET_NAMES = {'LongFast': 'LONG_FAST', 'MediumFast': 'MEDIUM_FAST', 'MediumSlow': 'MEDIUM_SLOW', 'LongSlow': 'LONG_SLOW', 'LongModerate': 'LONG_MODERATE',
                'LongTurbo': 'LONG_TURBO', 'ShortFast': 'SHORT_FAST', 'ShortSlow': 'SHORT_SLOW', 'ShortTurbo': 'SHORT_TURBO', 'VLongSlow': 'VERY_LONG_SLOW'}


def fetch(name, cache):
    path = os.path.join(cache, name)
    if not (os.path.exists(path) and time.time() - os.path.getmtime(path) < 86400):
        req = urllib.request.Request(URLS[name], headers={'User-Agent': UA})
        with urllib.request.urlopen(req, timeout=300) as r, open(path + '.part', 'wb') as f:
            f.write(r.read())
        os.replace(path + '.part', path)
    if name.endswith('.zip'): return path
    with open(path, encoding='utf-8') as f:
        return json.load(f)


class Towns:
    """Names an area after the biggest town within 60 km of its centre (or the nearest town)."""
    def __init__(self, zpath):
        self.g = defaultdict(list)
        with zipfile.ZipFile(zpath) as z, z.open('cities15000.txt') as f:
            for line in io.TextIOWrapper(f, encoding='utf-8'):
                r = line.split('\t')
                if len(r) < 15: continue
                la, lo, pop = float(r[4]), float(r[5]), int(r[14] or 0)
                self.g[(math.floor(la), math.floor(lo))].append((la, lo, pop, r[1]))

    def name(self, la, lo):
        best = near = None
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                for t in self.g.get((math.floor(la) + dy, math.floor(lo) + dx), []):
                    d = math.hypot(t[0] - la, (t[1] - lo) * math.cos(math.radians(la))) * 111
                    if d <= 60 and (best is None or t[2] > best[2]): best = t
                    if near is None or d < near[0]: near = (d, t)
        return best[3] if best else (near[1][3] if near else '')


def fold(s):
    return re.sub(r'[^a-z0-9]', '', unicodedata.normalize('NFD', s.lower()).encode('ascii', 'ignore').decode())


# ---------------- countries: borders, with the names the app uses (mux/web/emergency.json) ----------------
ALIASES = {'unitedstatesofamerica': 'United States', 'czechia': 'Czech Republic', 'republicofserbia': 'Serbia', 'unitedrepublicoftanzania': 'Tanzania',
           'ivorycoast': 'Ivory Coast', 'cotedivoire': 'Ivory Coast', 'timorleste': 'East Timor', 'eswatini': 'Eswatini', 'swaziland': 'Eswatini',
           'democraticrepublicofthecongo': 'Democratic Republic of Congo', 'republicofthecongo': 'Republic of the Congo', 'northmacedonia': 'North Macedonia',
           'curacao': 'Curacao', 'thebahamas': 'Bahamas', 'bahamas': 'Bahamas', 'gambia': 'Gambia', 'thegambia': 'Gambia', 'russia': 'Russia', 'southkorea': 'South Korea',
           'northkorea': 'North Korea', 'vietnam': 'Vietnam', 'laos': 'Laos', 'myanmar': 'Myanmar', 'turkey': 'Turkey', 'turkiye': 'Turkey', 'hongkongsar': 'Hong Kong'}


def load_borders(ne, app_names):
    by_fold = {fold(n): n for n in app_names}
    out = []
    for f in ne['features']:
        p = f['properties']
        name = None
        for k in ('NAME_EN', 'ADMIN', 'NAME', 'NAME_LONG', 'FORMAL_EN', 'NAME_SORT', 'GEOUNIT'):
            v = p.get(k)
            if v and (fold(v) in by_fold or fold(v) in ALIASES):
                name = by_fold.get(fold(v)) or ALIASES[fold(v)]
                if name in app_names: break
                name = None
        iso = p.get('ISO_A2_EH') if p.get('ISO_A2_EH') not in (None, '-99') else p.get('ISO_A2')
        g = f['geometry']
        polys = g['coordinates'] if g['type'] == 'MultiPolygon' else [g['coordinates']]
        xs = [pt[0] for poly in polys for pt in poly[0]]; ys = [pt[1] for poly in polys for pt in poly[0]]
        out.append({'name': name or p.get('NAME_EN') or p.get('ADMIN'), 'app': bool(name), 'iso': iso, 'polys': polys,
                    'box': (min(xs), min(ys), max(xs), max(ys))})
    return out


def inside(x, y, ring):
    c = False; j = len(ring) - 1
    for i in range(len(ring)):
        xi, yi = ring[i][0], ring[i][1]; xj, yj = ring[j][0], ring[j][1]
        if (yi > y) != (yj > y) and x < (xj - xi) * (y - yi) / (yj - yi) + xi: c = not c
        j = i
    return c


class Locator:
    def __init__(self, borders):
        self.b = borders; self.grid = defaultdict(list)
        for i, c in enumerate(borders):
            x0, y0, x1, y1 = c['box']
            for gx in range(int(math.floor(x0 / 5)), int(math.floor(x1 / 5)) + 1):
                for gy in range(int(math.floor(y0 / 5)), int(math.floor(y1 / 5)) + 1):
                    self.grid[(gx, gy)].append(i)

    def find(self, lon, lat):
        for i in self.grid.get((int(math.floor(lon / 5)), int(math.floor(lat / 5))), []):
            c = self.b[i]; x0, y0, x1, y1 = c['box']
            if not (x0 <= lon <= x1 and y0 <= lat <= y1): continue
            for poly in c['polys']:
                if inside(lon, lat, poly[0]) and not any(inside(lon, lat, h) for h in poly[1:]): return c
        return None


def cells(points, keyfn, towns):
    """points: (lat, lon, key). Returns [[lat, lon, key, n, town]] for the busiest 1-degree areas, each at its radios' average spot."""
    acc = defaultdict(lambda: [0.0, 0.0, 0])
    for lat, lon, k in points:
        a = acc[(math.floor(lat / CELL), math.floor(lon / CELL), k)]; a[0] += lat; a[1] += lon; a[2] += 1
    rows = [[round(a[0] / a[2], 1), round(a[1] / a[2], 1), keyfn(k), a[2], towns.name(a[0] / a[2], a[1] / a[2])] for (_, _, k), a in acc.items()]
    rows.sort(key=lambda r: -r[3])
    return rows[:MAX_CELLS]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--cache', default=os.path.join(os.environ.get('TEMP', '/tmp'), 'bugout-mesh-cache'))
    ap.add_argument('--catalog', default=os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'mux', 'web', 'catalog.json'))
    a = ap.parse_args()
    os.makedirs(a.cache, exist_ok=True)
    web = os.path.dirname(os.path.abspath(a.catalog))
    app_names = [c['c'] for c in json.load(open(os.path.join(web, 'emergency.json'), encoding='utf-8'))['countries']]
    towns = Towns(fetch('cities15000.zip', a.cache))
    borders = load_borders(fetch('ne50.geojson', a.cache), set(app_names)); loc = Locator(borders)
    now = dt.datetime.now(dt.timezone.utc); today = now.strftime('%Y-%m-%d')
    stats = Counter()

    # ---- MeshCore: every active radio shows the settings people use there; repeaters (type 2) and room servers (3) are the network ----
    presets = fetch('mc-config.json', a.cache)['config']['suggested_radio_settings']['entries']
    pname = {(round(float(e['frequency']), 3), float(e['bandwidth']), int(e['spreading_factor']), int(e['coding_rate'])): e['title'] for e in presets}
    mc = defaultdict(list)
    for n in fetch('mc-nodes.json', a.cache):
        if n.get('type') not in (1, 2, 3) or not n.get('params') or n.get('adv_lat') in (None, 0) or n.get('adv_lon') in (None, 0): continue
        try: last = min(dt.datetime.fromisoformat(n['last_advert'].replace('Z', '+00:00')), dt.datetime.fromisoformat(n['updated_date'].replace('Z', '+00:00')))   # radio clocks can be wrong: never later than the map saw it
        except Exception: continue
        if (now - last).days > ACTIVE_DAYS_MC: stats['mc old'] += 1; continue
        pr = n['params']
        try: key = (round(float(pr['freq']), 3), float(pr['bw']), int(pr['sf']), int(pr['cr']))
        except Exception: continue
        c = loc.find(n['adv_lon'], n['adv_lat'])
        if not c: stats['mc outside'] += 1; continue
        mc[c['name']].append((n['adv_lat'], n['adv_lon'], key, last.strftime('%Y-%m-%d'), n['type'] in (2, 3))); stats['mc used'] += 1

    # ---- Meshtastic: region and modem preset, from the radio's report or from the MQTT topic it was heard on ----
    mt = defaultdict(list)
    for n in fetch('mt-nodes.json', a.cache).values():
        lat, lon = n.get('latitude'), n.get('longitude')
        if not lat or not lon: continue
        lat, lon = lat / 1e7, lon / 1e7
        seen = n.get('seenBy') or {}
        heard = max(seen.values()) if seen else 0
        if heard and (now.timestamp() - heard) / 86400 > ACTIVE_DAYS_MT: stats['mt old'] += 1; continue
        region, preset = n.get('region'), n.get('modemPreset')
        for topic in seen:
            m = re.match(r'msh/([A-Z0-9_]+)/(?:[^/]+/)*?2/[ec]/([A-Za-z]+)/', topic)
            if m:
                if m.group(1) in REGIONS: region = region or m.group(1)   # communities also rename the topic (msh/MX): only real region codes count
                preset = preset or PRESET_NAMES.get(m.group(2))
                if region and preset: break
        if region not in REGIONS: region = None
        c = loc.find(lon, lat)
        if not c: stats['mt outside'] += 1; continue
        mt[c['name']].append((lat, lon, region, preset)); stats['mt used'] += 1

    # ---- one entry per country the app knows ----
    out = {}
    for c in borders:
        if not c['app']: continue
        name, iso = c['name'], c['iso']
        e = {}
        pts = mt.get(name, [])
        regs = Counter(r for _, _, r, _ in pts if r)
        rule = RULE_REGION.get(iso) or ('EU_868' if iso in EU_868 else None)
        if sum(regs.values()) >= MIN_MAP: region, src = regs.most_common(1)[0][0], 'map'
        elif rule: region, src = rule, 'rule'
        else: region, src = (regs.most_common(1)[0][0], 'map') if regs else (None, None)
        if region or pts:
            pre = Counter(p for _, _, r, p in pts if p and (r == region or not r))
            e['mt'] = {'region': region, 'src': src, 'n': len(pts), 'presets': [[k, v] for k, v in pre.most_common(4)]}
            if pts: e['mt']['cells'] = cells([(la, lo, p or '?') for la, lo, r, p in pts if (r == region or not r)], lambda k: k, towns)
        rp = mc.get(name, [])
        if rp:
            sets = Counter(k for _, _, k, _, _ in rp); reps = Counter(k for _, _, k, _, r in rp if r); last = defaultdict(str)
            for _, _, k, d, _ in rp: last[k] = max(last[k], d)
            top = [k for k, _ in sets.most_common(4)]; idx = {k: i for i, k in enumerate(top)}
            e['mc'] = {'n': len(rp), 'rep': sum(reps.values()),
                       'sets': [{'f': k[0], 'bw': k[1], 'sf': k[2], 'cr': k[3], 'n': sets[k], 'rep': reps[k], 'last': last[k], **({'preset': pname[k]} if k in pname else {})} for k in top],
                       'cells': cells([(la, lo, idx[k]) for la, lo, k, _, _ in rp if k in idx], lambda k: k, towns)}
        if e: out[name] = e

    mesh = {'date': today, 'activeDays': {'meshcore': ACTIVE_DAYS_MC, 'meshtastic': ACTIVE_DAYS_MT},
            'sources': ['map.meshcore.dev', 'api.meshcore.nz', 'meshmap.net', 'Natural Earth', 'GeoNames'], 'countries': dict(sorted(out.items()))}

    # ---- write it into catalog.json: only the "mesh" section and the version change ----
    s = open(a.catalog, encoding='utf-8', newline='').read(); nl = '\r\n' if '\r\n' in s else '\n'
    block = ' "mesh": {' + ', '.join(f'{json.dumps(k)}: {json.dumps(v, ensure_ascii=False)}' for k, v in mesh.items() if k != 'countries') + ', "countries": {' + nl + \
            (',' + nl).join(f'  {json.dumps(k, ensure_ascii=False)}: {json.dumps(v, ensure_ascii=False, separators=(",", ":"))}' for k, v in mesh['countries'].items()) + nl + ' }}'
    m = re.search(r',\r?\n "mesh": \{.*\}\}(?=\r?\n\}\s*$)', s, re.S)
    if m: s = s[:m.start()] + ',' + nl + block + s[m.end():]
    else:
        end = s.rstrip().rfind('}'); body = s[:end].rstrip()
        s = body + ',' + nl + block + nl + '}' + nl
    old = json.loads(s)['version']
    new = next(today + x for x in 'abcdefghijklmnopqrstuvwxyz' if today + x > old) if not old < today else today + 'a'
    s = s.replace(f'"version": "{old}"', f'"version": "{new}"', 1)
    json.loads(s)
    open(a.catalog, 'w', encoding='utf-8', newline='').write(s)
    print(f'{len(out)} countries · MeshCore radios {stats["mc used"]} (old {stats["mc old"]}, outside borders {stats["mc outside"]}) · '
          f'Meshtastic radios {stats["mt used"]} (old {stats["mt old"]}, outside {stats["mt outside"]}) · catalog {old} -> {new} · {len(block) // 1024} KB')


if __name__ == '__main__':
    main()
