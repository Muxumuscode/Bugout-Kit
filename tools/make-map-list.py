#!/usr/bin/env python3
"""Offline maps for every country: the map regions in mux/web/catalog.json.

    python tools/make-map-list.py regions            write map-regions.json (every country; big ones by state/province)
    powershell -File tools/measure-maps.ps1          measure each region's real download size -> map-sizes.json
    python tools/make-map-list.py catalog            put the regions, with their sizes, into catalog.json

Each region is one box cut from the Protomaps daily planet (OpenStreetMap) by the PC app. A country's box covers its
main land and the islands near it; far-off parts (Alaska and Hawaii for the US, overseas territories) are left out of
the country and, for split countries, come as their own state. Countries whose box is very large, or whose map is over
2.5 GB, are offered by state or province instead, so nobody has to download a whole continent for one town.
Only the Python standard library is needed. Borders: Natural Earth (public domain). Place search: GeoNames (CC BY 4.0).
"""
import argparse, importlib.util, json, math, os, re, sys

sys.dont_write_bytecode = True   # importing make-mesh-table.py leaves no cache folder in the repo
HERE = os.path.dirname(os.path.abspath(__file__)); REPO = os.path.dirname(HERE)
spec = importlib.util.spec_from_file_location('meshtable', os.path.join(HERE, 'make-mesh-table.py')); mt = importlib.util.module_from_spec(spec); spec.loader.exec_module(mt)
URLS = {'ne50.geojson': mt.URLS['ne50.geojson'],
        'ne10-admin1.geojson': 'https://raw.githubusercontent.com/nvkelso/natural-earth-vector/master/geojson/ne_10m_admin_1_states_provinces.geojson'}
mt.URLS.update(URLS)
SPLIT_AREA = 400      # square degrees (shrunk by latitude): bigger boxes are offered by state or province only
CHECK_AREA = 120      # boxes between this and SPLIT_AREA: whole country, plus states if the whole map is over MAX_WHOLE
MAX_WHOLE = 2.5e9
NEAR = 4.0            # degrees: islands this close to the main land belong to its box


def polys_of(g):
    return g['coordinates'] if g['type'] == 'MultiPolygon' else [g['coordinates']] if g['type'] == 'Polygon' else []


def ring_area(r):
    a = 0.0
    for i in range(len(r) - 1): a += r[i][0] * r[i + 1][1] - r[i + 1][0] * r[i][1]
    return abs(a) / 2


def box_of(polys):
    """The box around the biggest piece of land and every piece within NEAR degrees of the box (grown step by step)."""
    ps = [(ring_area(p[0]), (min(x for x, _ in p[0]), min(y for _, y in p[0]), max(x for x, _ in p[0]), max(y for _, y in p[0]))) for p in polys if p and p[0]]
    if not ps: return None
    ps.sort(key=lambda t: -t[0]); b = list(ps[0][1]); used = {0}; grow = True
    while grow:
        grow = False
        for i, (_, q) in enumerate(ps):
            if i in used: continue
            if q[0] <= b[2] + NEAR and q[2] >= b[0] - NEAR and q[1] <= b[3] + NEAR and q[3] >= b[1] - NEAR:
                b = [min(b[0], q[0]), min(b[1], q[1]), max(b[2], q[2]), max(b[3], q[3])]; used.add(i); grow = True
    m = 0.05   # a little margin, so the coast is not cut
    return [round(max(-180, b[0] - m), 2), round(max(-85, b[1] - m), 2), round(min(180, b[2] + m), 2), round(min(85, b[3] + m), 2)]


def area(b):
    return (b[2] - b[0]) * (b[3] - b[1]) * math.cos(math.radians((b[1] + b[3]) / 2))


def regions(a):
    app = [c['c'] for c in json.load(open(os.path.join(REPO, 'mux', 'web', 'emergency.json'), encoding='utf-8'))['countries']]
    ne = mt.fetch('ne50.geojson', a.cache); borders = mt.load_borders(ne, set(app))
    es = {}
    for f in ne['features']:
        p = f['properties']; es[p.get('ISO_A2_EH') or p.get('ISO_A2')] = p.get('NAME_ES') or p.get('NAME_EN')
    adm = mt.fetch('ne10-admin1.geojson', a.cache)
    states = {}
    for f in adm['features']:
        p = f['properties']; cc = p.get('iso_a2')
        if not cc or cc == '-1' or not f.get('geometry'): continue
        states.setdefault(cc, []).append(f)
    out, seen = [], set()
    for c in borders:
        cc = c['iso']
        if not cc or not re.match(r'^[A-Z]{2}$', cc) or cc in seen: continue
        seen.add(cc)
        b = box_of(c['polys'])
        if not b: continue
        big = area(b) > SPLIT_AREA
        if not big: out.append({'id': 'map-' + cc.lower(), 'file': cc + '.pmtiles', 'cc': cc, 'country': c['name'], 'country_es': es.get(cc) or c['name'], 'bbox': b})
        # States or provinces: for every country (measured only where the whole map is too big). Countries with many
        # small provinces (France, Italy, UK, Spain...) are offered by their regions instead, which group them.
        fs = states.get(cc, [])
        if len(fs) > 1:
            group = not big and len(fs) > 30 and sum(1 for f in fs if f['properties'].get('region')) >= len(fs) * 0.8
            units = {}
            for f in fs:
                p = f['properties']; k = (p.get('region') or p.get('name')) if group else (p.get('iso_3166_2') or p.get('adm1_code') or p.get('name'))
                u = units.setdefault(k, {'polys': [], 'p': p, 'name': k if group else p.get('name'), 'es': k if group else (p.get('name_es') or p.get('name'))})
                u['polys'] += polys_of(f['geometry'])
            for k, u in units.items():
                sb = box_of(u['polys'])
                if not sb: continue
                p = u['p']
                code = mt.fold(u['name'] or '')[:12] if group else re.sub(r'[^A-Za-z0-9]', '', (p.get('iso_3166_2') or p.get('adm1_code') or '').split('-')[-1])
                code = code or mt.fold(str(k))[:12]
                out.append({'id': f'map-{cc.lower()}-{code.lower()}', 'file': f'{cc}-{code.upper()}.pmtiles', 'cc': cc, 'country': c['name'], 'country_es': es.get(cc) or c['name'],
                            'area': u['name'] or code, 'area_es': u['es'] or u['name'] or code, 'bbox': sb, 'optional': not big})
    ids = {}
    for r in out:   # two states can share a code: keep the ids unique
        if r['id'] in ids: ids[r['id']] += 1; r['id'] += f'-{ids[r["id"]]}'; r['file'] = r['file'].replace('.pmtiles', f'-{ids[r["id"].rsplit("-", 1)[0]]}.pmtiles')
        else: ids[r['id']] = 1
    json.dump(out, open(a.regions, 'w', encoding='utf-8'), ensure_ascii=False, indent=0)
    print(f'{len(out)} regions: {sum(1 for r in out if "area" not in r)} countries, {sum(1 for r in out if "area" in r)} states or provinces -> {a.regions}')


def catalog(a):
    rs = json.load(open(a.regions, encoding='utf-8')); sz = json.load(open(a.sizes, encoding='utf-8'))
    whole = {r['cc']: sz.get(r['id']) for r in rs if 'area' not in r}
    packs = []
    for r in rs:
        s = sz.get(r['id'])
        if not s: continue   # not measured (or no map tiles there)
        if 'area' in r and r.get('optional') and (whole.get(r['cc']) or 0) <= MAX_WHOLE: continue   # whole country is small enough
        cc = r['cc']; nm, ne_ = (r['country'], r['country_es']) if 'area' not in r else (f"{r['country']}: {r['area']}", f"{r['country_es']}: {r['area_es']}")
        p = {'id': r['id'], 'cat': 'maps', 'level': 1, 'country': r['country'], **({'area': r['area']} if 'area' in r else {}), 'size': int(s) + 1_000_000,
             'name': {'en': 'Map: ' + nm, 'es': 'Mapa: ' + ne_},
             'desc': {'en': f'Street map of {nm} for the Maps screen, down to each street and building, with a list of places in {r["country"]} to search by name. Works with no internet. OpenStreetMap data.',
                      'es': f'Mapa de {ne_} para la pantalla Mapas, con cada calle y edificio, y una lista de lugares de {r["country_es"]} para buscar por nombre. Funciona sin internet. Datos de OpenStreetMap.'},
             'files': [{'path': 'Maps/' + r['file'], 'match': 'Maps/' + r['file'], 'src': {'type': 'pmtiles', 'bbox': r['bbox'], 'maxzoom': 15, 'size': int(s)}},
                       {'path': 'Maps/places/', 'match': f'Maps/places/{cc}.txt', 'unzip': True, 'keep': f'^{cc}\\.txt$', 'optional': True,
                        'src': {'type': 'url', 'url': f'https://download.geonames.org/export/dump/{cc}.zip'}}]}
        packs.append(p)
    packs.sort(key=lambda p: (p['country'], p.get('area', '')))
    s = open(a.catalog, encoding='utf-8', newline='').read(); c = json.loads(s); nl = '\r\n' if '\r\n' in s else '\n'
    keep = [p for p in c['packs'] if p.get('cat') != 'maps']
    # The packs are written one per line in the file's own style, so the map list does not reflow the rest of the file.
    m = re.search(r'"packs": \[', s); start = m.end()
    depth, i, inq = 1, start, False
    while depth:
        ch = s[i]
        if inq:
            if ch == '\\': i += 1
            elif ch == '"': inq = False
        elif ch == '"': inq = True
        elif ch in '[{': depth += 1
        elif ch in ']}': depth -= 1
        i += 1
    body = s[start:i - 1]
    # cut the old map packs out of the text, pack by pack (each top-level object in the array)
    objs, d, j0, inq, k = [], 0, None, False, 0
    while k < len(body):
        ch = body[k]
        if inq:
            if ch == '\\': k += 1
            elif ch == '"': inq = False
        elif ch == '"': inq = True
        elif ch == '{':
            if d == 0: j0 = k
            d += 1
        elif ch == '}':
            d -= 1
            if d == 0: objs.append(body[j0:k + 1])
        k += 1
    kept = [o for o in objs if json.loads(o).get('cat') != 'maps']
    assert len(kept) == len(keep)
    ind = re.search(r'\n([ \t]*)\{', body).group(1) if re.search(r'\n([ \t]*)\{', body) else '  '
    new = (',' + nl + ind).join(kept + [json.dumps(p, ensure_ascii=False, separators=(',', ':')) for p in packs])
    s = s[:start] + nl + ind + new + nl + ' ' + s[i - 1:]
    old = json.loads(s)['version']; from datetime import date; today = date.today().isoformat()
    v = next(today + x for x in 'abcdefghijklmnopqrstuvwxyz' if today + x > old) if old >= today else today + 'a'
    s = s.replace(f'"version": "{old}"', f'"version": "{v}"', 1)
    json.loads(s); open(a.catalog, 'w', encoding='utf-8', newline='').write(s)
    big = sorted(packs, key=lambda p: -p['size'])[:3]
    print(f'{len(packs)} map regions in the catalog ({sum(1 for p in packs if "area" not in p)} countries, {sum(1 for p in packs if "area" in p)} states/provinces); '
          f'biggest: {", ".join(p["name"]["en"] + " " + str(round(p["size"] / 1e9, 1)) + " GB" for p in big)}; catalog {old} -> {v}')


if __name__ == '__main__':
    ap = argparse.ArgumentParser(); ap.add_argument('step', choices=['regions', 'catalog'])
    ap.add_argument('--cache', default=os.path.join(os.environ.get('TEMP', '/tmp'), 'bugout-mesh-cache'))
    ap.add_argument('--regions', default=os.path.join(os.environ.get('TEMP', '/tmp'), 'map-regions.json'))
    ap.add_argument('--sizes', default=os.path.join(os.environ.get('TEMP', '/tmp'), 'map-sizes.json'))
    ap.add_argument('--catalog', default=os.path.join(REPO, 'mux', 'web', 'catalog.json'))
    a = ap.parse_args(); (regions if a.step == 'regions' else catalog)(a)
