"""Offline maps: cut one region out of the Protomaps daily planet (OpenStreetMap, PMTiles v3) by reading only the byte
ranges it needs, and find places by name in GeoNames country files. Same job as PmExtract and PlaceFind in
mux/pc/bugout-mux.ps1. Python 3.8+, standard library only."""
import bisect, gzip, math, os, struct, threading, time, unicodedata, urllib.request
from array import array

HEAD = 127


def varint(b, p):
    v = s = 0
    while True:
        x = b[p]; p += 1; v |= (x & 0x7F) << s
        if x < 0x80:
            return v, p
        s += 7
        if s > 63:
            raise ValueError('Bad map directory')


def parse_dir(b):
    """A directory as four columns: tile id, offset, length, run length (0 = points to a leaf directory)."""
    n, p = varint(b, 0)
    ids, off, ln, run = array('Q', bytes(8 * n)), array('Q', bytes(8 * n)), array('Q', bytes(8 * n)), array('Q', bytes(8 * n))
    last = 0
    for i in range(n):
        v, p = varint(b, p); last += v; ids[i] = last
    for col in (run, ln):
        for i in range(n):
            col[i], p = varint(b, p)
    for i in range(n):
        v, p = varint(b, p); off[i] = off[i - 1] + ln[i - 1] if v == 0 and i else v - 1
    return ids, off, ln, run


def write_dir(d, a, z):
    ids, off, ln, run = d
    o = bytearray()

    def w(v):
        while v >= 0x80:
            o.append((v & 0x7F) | 0x80); v >>= 7
        o.append(v)
    w(z - a); last = 0
    for i in range(a, z):
        w(ids[i] - last); last = ids[i]
    for i in range(a, z):
        w(run[i])
    for i in range(a, z):
        w(ln[i])
    for i in range(a, z):
        w(0 if i > a and off[i] == off[i - 1] + ln[i - 1] else off[i] + 1)
    return bytes(o)


def tile_id(z, x, y):
    acc = ((1 << (2 * z)) - 1) // 3
    a = z - 1; s = 1 << a if z else 0
    while s > 0:
        rx, ry = x & s, y & s
        acc += ((3 * rx) ^ ry) * (1 << a)
        if ry == 0:
            if rx:
                x, y = s - 1 - y, s - 1 - x
            else:
                x, y = y, x
        a -= 1; s >>= 1
    return acc


def lon_x(lon, z):
    n = 1 << z
    return max(0, min(n - 1, math.floor((lon + 180) / 360 * n)))


def lat_y(lat, z):
    n = 1 << z; r = math.radians(max(-85.0511, min(85.0511, lat)))
    return max(0, min(n - 1, math.floor((1 - math.log(math.tan(r) + 1 / math.cos(r)) / math.pi) / 2 * n)))


def bbox_ranges(bbox, z):
    """The tile ids of a box at one zoom, as sorted [first, last) ranges. A whole square of the grid is one range on the
    curve, so only the edge of the box is looked at tile by tile."""
    x0, x1, y0, y1 = lon_x(bbox[0], z), lon_x(bbox[2], z), lat_y(bbox[3], z), lat_y(bbox[1], z)
    base = ((1 << (2 * z)) - 1) // 3; out = []; todo = [(0, 0, 0)]
    while todo:
        k, x, y = todo.pop(); sh = z - k; ax, ay = x << sh, y << sh; bx, by = ax + (1 << sh) - 1, ay + (1 << sh) - 1
        if bx < x0 or ax > x1 or by < y0 or ay > y1:
            continue
        if ax >= x0 and bx <= x1 and ay >= y0 and by <= y1:
            h = (tile_id(k, x, y) - ((1 << (2 * k)) - 1) // 3) << (2 * sh); out.append((base + h, base + h + (1 << (2 * sh))))
        else:
            todo += [(k + 1, 2 * x + i, 2 * y + j) for i in (0, 1) for j in (0, 1)]
    out.sort(); res = []
    for a, b in out:
        if res and res[-1][1] == a:
            res[-1][1] = b
        else:
            res.append([a, b])
    return res


def unz(b, comp):
    if comp in (0, 1):
        return b
    if comp != 2:
        raise ValueError('Unsupported map compression %d' % comp)
    return gzip.decompress(b)


def gz(b):
    return gzip.compress(b, 6, mtime=0)


class Cancelled(Exception):
    pass


class MapCut:
    def __init__(self, url, out, bbox, maxzoom=15, ua='BugoutMux/1.0 (offline emergency kit)', threads=6):
        self.url, self.out, self.bbox, self.maxzoom, self.ua, self.threads = url, out, bbox, maxzoom, ua, threads
        self.done = self.total = self.tiles = 0; self.phase = ''; self.cancel = False; self.lock = threading.Lock()

    def get(self, off, n, count=False):
        for t in range(7):
            got = 0
            if self.cancel:
                raise Cancelled()
            try:
                q = urllib.request.Request(self.url, headers={'User-Agent': self.ua, 'Range': 'bytes=%d-%d' % (off, off + n - 1)})
                with urllib.request.urlopen(q, timeout=60) as r:
                    if r.status != 206:
                        raise OSError('The map server sent the whole file instead of a part')
                    parts = []
                    while got < n:
                        if self.cancel:
                            raise Cancelled()
                        b = r.read(min(n - got, 1 << 18))
                        if not b:
                            break
                        parts.append(b); got += len(b)
                        if count:
                            with self.lock:
                                self.done += len(b)
                if got != n:
                    raise OSError('The connection closed early')
                return b''.join(parts)
            except Exception as e:
                if count:
                    with self.lock:
                        self.done -= got
                if isinstance(e, Cancelled) or self.cancel or t == 6:
                    raise
                for _ in range(4 * (t + 1)):
                    if self.cancel:
                        raise Cancelled()
                    time.sleep(0.5)

    def run(self):
        part = self.out + '.part'
        try:
            self._run(part)
        except BaseException:
            if os.path.exists(part):
                os.remove(part)
            raise

    def _run(self, part):
        self.phase = 'reading the map index'
        h = self.get(0, 16384)
        if h[:7] != b'PMTiles' or h[7] != 3:
            raise ValueError('Not a PMTiles v3 map')
        root_off, root_len, meta_off, meta_len, leaf_base, _, data_base = struct.unpack_from('<7Q', h, 8)
        clustered, icomp, tcomp, ttype, minz, maxz = h[96:102]; zmax = min(self.maxzoom, maxz)
        root = parse_dir(unz(h[root_off:root_off + root_len] if root_off + root_len <= len(h) else self.get(root_off, root_len), icomp))
        meta = gz(unz(self.get(meta_off, meta_len), icomp))

        self.phase = 'finding the tiles of this region'
        ids, off, ln, run = array('Q'), array('Q'), array('Q'), array('Q')
        rngs = [r for z in range(minz, zmax + 1) for r in bbox_ranges(self.bbox, z)]   # (every zoom comes after the one before it)

        rng_end = [r[1] for r in rngs]

        def walk(d, lo, hi, depth):
            # Goes along the entries and the wanted ranges side by side; both are in id order. A leaf is read once.
            if depth > 4:
                raise ValueError('Map directory too deep')
            di, do, dl, dr = d; n = len(di)
            i, k = max(0, bisect.bisect_right(di, lo) - 1), bisect.bisect_right(rng_end, lo)
            while i < n and k < len(rngs):
                a, b = max(rngs[k][0], lo), min(rngs[k][1], hi)
                if a >= b:
                    break
                s = di[i]; e = s + dr[i] if dr[i] else di[i + 1] if i + 1 < n else hi
                if e <= a:
                    i = max(i + 1, bisect.bisect_right(di, a) - 1); continue
                if s >= b:
                    k += 1; continue
                if self.cancel:
                    raise Cancelled()
                if not dr[i]:
                    walk(parse_dir(unz(self.get(leaf_base + do[i], dl[i]), icomp)), max(lo, s), min(hi, e), depth + 1); i += 1; continue
                x, y = max(a, s), min(b, e)
                if ids and ids[-1] + run[-1] == x and off[-1] == do[i]:
                    run[-1] += y - x
                else:
                    ids.append(x); off.append(do[i]); ln.append(dl[i]); run.append(y - x)
                if e <= b:
                    i += 1
                else:
                    k += 1
        walk(root, 0, 1 << 62, 0)
        if not ids:
            raise ValueError('No map tiles found for this area')
        self.tiles = sum(run)

        # Each distinct tile once, in the order it sits in the planet: neighbours are next to each other.
        new, src, pos = {}, [], 0
        for i in sorted(range(len(ids)), key=off.__getitem__):
            if off[i] not in new:
                new[off[i]] = pos; src.append((off[i], ln[i], pos)); pos += ln[i]
        data_len = pos
        for i in range(len(off)):
            off[i] = new[off[i]]
        del new
        d = (ids, off, ln, run); n = len(ids); root_out = gz(write_dir(d, 0, n)); leaves = b''; size = 4096
        while len(root_out) > 16384 - HEAD:
            blobs, r2, at = [], (array('Q'), array('Q'), array('Q'), array('Q')), 0
            for i in range(0, n, size):
                b = gz(write_dir(d, i, min(n, i + size)))
                for col, v in zip(r2, (ids[i], at, len(b), 0)):
                    col.append(v)
                blobs.append(b); at += len(b)
            root_out = gz(write_dir(r2, 0, len(r2[0]))); leaves = b''.join(blobs); size = int(size * 1.2)

        # Byte ranges to fetch: neighbouring tiles are joined when the gap between them is small.
        grps = []
        for i, (o, l, _) in enumerate(src):
            g = grps[-1] if grps else None
            if g and o <= g[1] + 32768 and o + l - g[0] <= 4 << 20:
                g[1] = max(g[1], o + l); g[3] = i
            else:
                grps.append([o, o + l, i, i])
        self.total = sum(g[1] - g[0] for g in grps)

        ro = HEAD; mo = ro + len(root_out); lo = mo + len(meta); do = lo + len(leaves)
        e7 = lambda v: int(round(v * 1e7))
        w, s, e, nn = self.bbox
        head = b'PMTiles\x03' + struct.pack('<11Q', ro, len(root_out), mo, len(meta), lo, len(leaves), do, data_len, self.tiles, n, len(src)) \
            + bytes([clustered, 2, tcomp, ttype, minz, zmax]) + struct.pack('<4i', e7(w), e7(s), e7(e), e7(nn)) \
            + bytes([min(zmax, 8)]) + struct.pack('<2i', e7((w + e) / 2), e7((s + nn) / 2))
        self.phase = 'downloading'
        os.makedirs(os.path.dirname(os.path.abspath(part)), exist_ok=True)
        fail = []; it = iter(grps); wl = threading.Lock()
        with open(part, 'wb') as f:
            f.truncate(do + data_len); f.write(head + root_out + meta + leaves)

            def work():
                try:
                    while not fail:
                        with wl:
                            g = next(it, None)
                        if g is None:
                            return
                        b = self.get(data_base + g[0], g[1] - g[0], True)
                        with wl:
                            for o, l, p in src[g[2]:g[3] + 1]:
                                f.seek(do + p); f.write(b[o - g[0]:o - g[0] + l])
                except BaseException as x:
                    fail.append(x)
            ts = [threading.Thread(target=work, daemon=True) for _ in range(self.threads)]
            for t in ts:
                t.start()
            for t in ts:
                t.join()
            if fail:
                raise fail[0]
        os.replace(part, self.out); self.phase = 'done'


def fold(s):
    return ''.join(c for c in unicodedata.normalize('NFD', s) if unicodedata.category(c) != 'Mn').lower()


def find_places(path, q, limit=30):
    """Best matches first: [name, lat, lon, class, code, population]."""
    q = fold(q or '').strip(); top = []
    if len(q) < 2:
        return []
    with open(path, encoding='utf-8', errors='replace') as f:
        for n, line in enumerate(f):
            if q not in line.lower():
                continue
            c = line.rstrip('\n').split('\t')
            if len(c) < 15:
                continue
            a = c[2].lower()
            if a == q: s = 100
            elif a.startswith(q): s = 60
            elif ' ' + q in a: s = 40
            elif q in a: s = 20
            elif q in fold(c[3]): s = 10
            else: continue
            pop = int(c[14]) if c[14].isdigit() else 0
            s += {'P': 15, 'A': 6, 'S': 4}.get(c[6], 0) + (10 if c[7] in ('PPLC', 'PPLA', 'ADM1') else 0) + math.log10(pop + 1) * 4
            top.append((-s, n, dict(name=c[1], lat=float(c[4]), lon=float(c[5]), cls=c[6], code=c[7], pop=pop)))
            if len(top) > 4000:
                top.sort(key=lambda t: t[:2]); del top[limit:]
    top.sort(key=lambda t: t[:2])
    return [t[2] for t in top[:limit]]
