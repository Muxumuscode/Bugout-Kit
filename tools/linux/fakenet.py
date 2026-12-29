"""A stand-in internet for the tests: the download sites the app uses, with small files, dropped connections and newer editions."""
import hashlib, io, json, re, struct, sys, tarfile, threading, time, urllib.parse, urllib.request, zipfile
from array import array
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

FILES, LISTS, HITS, CUT, SLOW = {}, {}, [], {}, set()   # url -> bytes; page -> names; requests seen; url -> times to drop it half way; urls sent slowly
sha = lambda b: hashlib.sha256(b).hexdigest()


class H(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'
    def log_message(self, *a): pass

    def do_GET(self):
        url = 'https:/' + urllib.parse.unquote(self.path); rng = self.headers.get('Range'); HITS.append((url, rng))
        b = FILES.get(url)
        if b is None:
            self.send_response(404); self.send_header('Content-Length', '0'); self.end_headers(); return
        a, z, code = 0, len(b) - 1, 200
        if rng:
            m = re.match(r'bytes=(\d+)-(\d*)', rng); a = int(m[1]); z = min(int(m[2] or z), z); code = 206
            if a > z:
                self.send_response(416); self.send_header('Content-Length', '0'); self.end_headers(); return
        self.send_response(code); self.send_header('Content-Length', str(z - a + 1)); self.end_headers()
        if self.command == 'HEAD':
            return
        part = b[a:z + 1]
        if CUT.get(url):
            CUT[url] -= 1; self.wfile.write(part[:len(part) // 2]); self.wfile.flush(); self.close_connection = True; self.connection.shutdown(2); return
        try:
            for i in range(0, len(part), 20000):
                self.wfile.write(part[i:i + 20000]); time.sleep(0.05 if url in SLOW else 0)
        except OSError:
            self.close_connection = True   # the app stopped the download
    do_HEAD = do_GET


def listing(page, names): FILES[page] = ''.join('<a href="%s">x</a>' % n for n in names).encode()


def tgz(files):
    o = io.BytesIO()
    with tarfile.open(fileobj=o, mode='w:gz') as t:
        for n, b in files.items():
            i = tarfile.TarInfo(n); i.size = len(b); i.mode = 0o755; t.addfile(i, io.BytesIO(b))
    return o.getvalue()


ENGINE = b'''#!/usr/bin/env python3
import sys, json
from http.server import BaseHTTPRequestHandler, HTTPServer
port = int(next((a.split('=')[1] for a in sys.argv if a.startswith('--port=')), 0) or sys.argv[sys.argv.index('--port') + 1])
class H(BaseHTTPRequestHandler):
    def do_GET(self):
        self.send_response(200); self.end_headers(); self.wfile.write(json.dumps(sys.argv).encode())
    def log_message(self, *a): pass
HTTPServer((next((a.split('=')[1] for a in sys.argv if a.startswith('--address=')), '' if '--port=%d' % port in sys.argv else '127.0.0.1'), port), H).serve_forever()
'''
LLAMAFILE = b'#!/bin/sh\nexec python3 - "$0" "$@" <<\'PY\'\n' + ENGINE + b'\nPY\n'
KEEPASS = b'''#!/bin/sh
# stands in for KeePassXC: "cli db-create" makes the file from a password typed twice; anything else is its window
if [ "$1 $2" = "cli db-create" ]; then read a; read b; [ "$a" = "$b" ] && [ ! -e "$4" ] && echo "vault $a" > "$4"; exit $?; fi
echo "$1" >> "$HOME/keepass-opened"
'''
Z = 'https://download.kiwix.org/zim/'


def book(d, name, data):
    FILES[Z + d + '/' + name] = data; FILES[Z + d + '/' + name + '.sha256'] = (sha(data) + '  ' + name + '\n').encode(); LISTS.setdefault(d, []).append(name); listing(Z + d + '/', LISTS[d])


def release(repo, tag, assets):
    base = 'https://github.com/%s/releases/download/%s/' % (repo, tag); out = []
    for n, b in assets.items():
        FILES[base + n] = b; out.append(dict(name=n, size=len(b), digest='sha256:' + sha(b), browser_download_url=base + n))
    FILES['https://api.github.com/repos/%s/releases/latest' % repo] = json.dumps(dict(tag_name=tag, assets=out)).encode()


def planet(mc, zmax=7):
    """A small whole-world map with every tile from zoom 0 to zmax, some of them shared (like the sea), in leaf directories."""
    ids, off, ln, run, data, seen, tiles = array('Q'), array('Q'), array('Q'), array('Q'), bytearray(), {}, {}
    for i in range(((1 << (2 * (zmax + 1))) - 1) // 3):
        b = b'sea' if i % 11 in (3, 4, 5) or i % 97 == 0 else b'tile %d ' % i * (1 + i % 7); tiles[i] = b
        if b not in seen:
            seen[b] = len(data); data += b
        if ids and off[-1] == seen[b] and ids[-1] + run[-1] == i:
            run[-1] += 1
        else:
            ids.append(i); off.append(seen[b]); ln.append(len(b)); run.append(1)
    d = (ids, off, ln, run); leaves, r2 = b'', tuple(array('Q') for _ in range(4))
    for a in range(0, len(ids), 500):
        b = mc.gz(mc.write_dir(d, a, min(len(ids), a + 500)))
        for c, v in zip(r2, (ids[a], len(leaves), len(b), 0)):
            c.append(v)
        leaves += b
    root = mc.gz(mc.write_dir(r2, 0, len(r2[0]))); meta = mc.gz(b'{"name":"test"}'); ro = 127; mo = ro + len(root); lo = mo + len(meta); do = lo + len(leaves)
    h = b'PMTiles\x03' + struct.pack('<11Q', ro, len(root), mo, len(meta), lo, len(leaves), do, len(data), len(tiles), len(ids), len(seen)) + bytes([1, 2, 2, 1, 0, zmax]) + bytes(25)
    return h + root + meta + leaves + bytes(data), tiles


def fill(mc):
    book('other', 'zimgit-medicine_en_2024-08.zim', b'medicine' * 90000); book('other', 'zimgit-water_en_2024-08.zim', b'water' * 60000)
    book('other', 'zimgit-knots_en_2024-08.zim', b'knots' * 1000); book('other', 'zimgit-food-preparation_en_2024-08.zim', b'food' * 1000)
    book('other', 'zimgit-post-disaster_en_2024-08.zim', b'after' * 200000)
    k = 'https://download.kiwix.org/release/kiwix-tools/'; n = 'kiwix-tools_linux-x86_64-%s.tar.gz'
    listing(k, [n % '3.8.1', n % '3.10.0', 'kiwix-tools_win-x86_64-4.0.0.zip']); FILES[k + n % '3.10.0'] = tgz({'kiwix-tools_linux-x86_64-3.10.0/kiwix-serve': ENGINE})
    o = io.BytesIO()
    with zipfile.ZipFile(o, 'w') as z:
        z.writestr('kiwix-tools_win-x86_64-4.0.0/kiwix-serve.exe', 'MZ')
    FILES[k + 'kiwix-tools_win-x86_64-4.0.0.zip'] = o.getvalue(); o = io.BytesIO()
    with zipfile.ZipFile(o, 'w') as z:
        z.writestr('KeePassXC-2.8.0-x64/KeePassXC.exe', 'MZ')
    release('keepassxreboot/keepassxc', '2.8.0', {'KeePassXC-2.8.0-x64.zip': o.getvalue(), 'KeePassXC-2.8.0-x86_64.AppImage': KEEPASS})
    release('Mozilla-Ocho/llamafile', '0.10', {'llamafile-0.10.0': LLAMAFILE, 'llamafile-0.10.0.zip': b'no'})
    for m, f in (('Qwen3.5-4B-GGUF', 'Qwen3.5-4B-Q4_K_M.gguf'), ('Qwen3.5-9B-MTP-GGUF', 'Qwen3.5-9B-Q4_K_M.gguf')):
        b = f.encode() * 5000; FILES['https://huggingface.co/api/models/unsloth/%s/tree/main' % m] = json.dumps([dict(path=f, size=len(b), lfs=dict(oid=sha(b)))]).encode()
        FILES['https://huggingface.co/unsloth/%s/resolve/main/%s' % (m, f)] = b
    FILES['https://build-metadata.protomaps.dev/builds.json'] = json.dumps([dict(key='20261201.pmtiles'), dict(key='20261130.pmtiles')]).encode()
    FILES['https://build.protomaps.com/20261201.pmtiles'], tiles = planet(mc)
    o = io.BytesIO()
    with zipfile.ZipFile(o, 'w') as z:
        rows = [(1, 'San José', 'San Jose', '', 9.93, -84.08, 'P', 'PPLC', 335007), (2, 'Alajuela', 'Alajuela', '', 10.0, -84.2, 'P', 'PPLA', 47494), (3, 'Hospital San Juan', 'Hospital San Juan', '', 9.9, -84.1, 'S', 'HSP', 0)]
        z.writestr('CR.txt', ''.join('\t'.join(map(str, r[:8])) + '\tCR\t\t\t\t\t\t%d\t\t\t\t\n' % r[8] for r in rows)); z.writestr('readme.txt', 'x'); z.writestr('../evil.txt', 'x')
    FILES['https://download.geonames.org/export/dump/CR.zip'] = o.getvalue()
    return tiles


def start():
    s = ThreadingHTTPServer(('127.0.0.1', 0), H); s.daemon_threads = True; threading.Thread(target=s.serve_forever, daemon=True).start(); return s.server_address[1]


def patch(port):
    """Send every https request of this process to the stand-in."""
    real = urllib.request.urlopen

    def go(q, *a, **k):
        q = q if isinstance(q, urllib.request.Request) else urllib.request.Request(q)
        return real(urllib.request.Request('http://127.0.0.1:%d/%s' % (port, urllib.parse.quote(q.full_url.split('://', 1)[1])), headers=dict(q.header_items()), method=q.get_method()), *a, **k)
    urllib.request.urlopen = go


if __name__ == '__main__':   # fakenet.py <port> <app> [options]: run the app with the stand-in internet
    import runpy
    patch(int(sys.argv[1])); sys.argv = sys.argv[2:]; runpy.run_path(sys.argv[0], run_name='__main__')
