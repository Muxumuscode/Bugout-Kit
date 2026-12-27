#!/usr/bin/env python3
"""Bugout Kit for Linux: the same screens as on Windows (mux/web), served to this computer only.

It runs the offline AI (llamafile) and the library (kiwix-serve), and downloads them, maps and books from the pack list
(mux/web/catalog.json). The answers have the same shape as those of mux/pc/bugout-mux.ps1, so the page is the same file.
Python 3.8 or newer, nothing to install. No administrator rights.

  bugout-kit            open the app (starts it if needed)
  bugout-kit --stop     turn it off
  bugout-kit --serve    run without opening a window (Ctrl+C stops it)
"""
import atexit, fcntl, glob, hashlib, json, os, re, shutil, signal, socket, subprocess, sys, tarfile, threading, time, zipfile
import errno, mimetypes, uuid
import urllib.error, urllib.parse, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.realpath(__file__))     # <root>/Mux
sys.path.insert(0, HERE)
import mapcut

VERSION = '2027.1.1'   # same number as the Windows and phone apps; Updates compares it with the newest release
ROOT = os.environ.get('BUGOUT_ROOT') or os.path.dirname(HERE)
WEB = os.path.join(HERE, 'web')
DATA = os.path.join(ROOT, 'Mux', 'data')
UA = 'BugoutMux/1.0 (offline emergency kit)'
APP_ASSET = 'BugoutMux-Linux.tar.gz'
GB = 1 << 30
# Most accurate first; the same table as drive/AI/pick.ps1: need = weights + context + overhead, in GB.
TIERS = [('Qwen3.5-35B-A3B (best accuracy)', 'Qwen3.5-35B-A3B-Q4_K_M.gguf', 24.0, 16384, 3), ('Qwen3.5-9B (strong)', 'Qwen3.5-9B-Q4_K_M.gguf', 7.5, 16384, 3),
         ('Qwen3.5-4B (good)', 'Qwen3.5-4B-Q4_K_M.gguf', 4.2, 12288, 2), ('Qwen3.5-2B (basic fallback)', 'Qwen3.5-2B-Q4_K_M.gguf', 2.3, 8192, 2)]
DOC_EXT = ('.pdf', '.epub', '.txt', '.md', '.html', '.htm')
TYPES = {'.html': 'text/html; charset=utf-8', '.htm': 'text/html; charset=utf-8', '.json': 'application/json; charset=utf-8', '.md': 'text/plain; charset=utf-8', '.txt': 'text/plain; charset=utf-8',
         '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon', '.webmanifest': 'application/manifest+json',
         '.wasm': 'application/wasm', '.pdf': 'application/pdf', '.pbf': 'application/x-protobuf', '.woff2': 'font/woff2', '.ttf': 'font/ttf', '.otf': 'font/otf', '.jxl': 'image/jxl', '.epub': 'application/epub+zip'}


class Fail(Exception):
    """Something to tell the person, in plain words."""


# ---------------- small helpers ----------------
def P(*a): return os.path.join(ROOT, *a)


def read_json(path, default=None):
    try:
        with open(path, encoding='utf-8-sig') as f:
            return json.load(f)
    except (OSError, ValueError):
        return default


def write_whole(path, text):
    """Whole or not at all: a power cut in the middle never leaves half a file."""
    os.makedirs(os.path.dirname(path), exist_ok=True); tmp = path + '.tmp'
    with open(tmp, 'w', encoding='utf-8') as f:
        f.write(text); f.flush(); os.fsync(f.fileno())
    os.replace(tmp, path)


def ver(v): return tuple(int(x) for x in re.findall(r'\d+', str(v or '0')))


def num_key(t): return re.sub(r'\d+', lambda m: m.group().zfill(14), str(t))   # 3.0.21 is newer than 3.0.9


def ver_in(t):
    m = re.search(r'\d+(\.\d+)+', str(t or '')); return m.group() if m and re.search('[1-9]', m.group()) else None


def free_port(first, tries=40):
    for p in range(first, first + tries):
        with socket.socket() as s:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            try:
                s.bind(('127.0.0.1', p)); return p
            except OSError:
                pass
    raise Fail('No free port.')


def log(*a): print('  ', *a, flush=True)


# ---------------- the two engines ----------------
class Engine:
    """A program this app starts and stops. Its messages go to Mux/data/<name>.log."""
    def __init__(self, name): self.name, self.proc, self.port, self.what = name, None, 0, None
    def alive(self): return self.proc is not None and self.proc.poll() is None

    def start(self, args, port, what):
        self.stop()
        with open(os.path.join(DATA, self.name + '.log'), 'wb') as f:
            self.proc = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=f, stderr=f, cwd=ROOT, start_new_session=True)
        self.port, self.what = port, what; save_pids()

    def stop(self):
        p, self.proc, self.what = self.proc, None, None
        if p and p.poll() is None:
            for sig, wait in ((signal.SIGTERM, 4), (signal.SIGKILL, 4)):
                try:
                    os.killpg(p.pid, sig); p.wait(wait); break
                except ProcessLookupError:
                    break
                except subprocess.TimeoutExpired:
                    pass
            try:
                os.killpg(p.pid, signal.SIGKILL)   # anything it left behind
            except OSError:
                pass
        save_pids()

    def answers(self, path, ms=1500):
        if not self.alive():
            return False
        try:
            with urllib.request.build_opener(urllib.request.ProxyHandler({})).open('http://127.0.0.1:%d%s' % (self.port, path), timeout=ms / 1000) as r:
                return r.status == 200
        except (OSError, ValueError):
            return False


kiwix, llama = Engine('library'), Engine('ai')
S = dict(rt=None, ready=False, lib=False, low=False, cpu=False, drop=[])   # what runs now
engines = threading.RLock()
TOKEN = uuid.uuid4().hex


def save_pids():
    try:
        with open(os.path.join(DATA, 'servers.pid'), 'w') as f:
            f.write('\n'.join(str(e.proc.pid) for e in (kiwix, llama) if e.alive()))
    except OSError:
        pass


def stop_leftovers():
    """After a crash the engines could still run: stop them, only if they are really ours."""
    try:
        pids = [int(x) for x in open(os.path.join(DATA, 'servers.pid')).read().split()]
    except (OSError, ValueError):
        return
    for pid in pids:
        try:
            cmd = open('/proc/%d/cmdline' % pid, 'rb').read().decode('utf-8', 'replace')
            if ROOT in cmd and re.search('kiwix-serve|llamafile', cmd):
                os.killpg(pid, signal.SIGKILL)
        except (OSError, ValueError):
            pass


def hardware():
    if 'hw' not in S:
        kb = 0
        try:
            kb = int(re.search(r'MemTotal:\s+(\d+)', open('/proc/meminfo').read()).group(1))
        except (OSError, AttributeError):
            pass
        ram = round(kb / 1048576, 1); vram, names = 0.0, []
        smi = shutil.which('nvidia-smi')
        if smi:
            try:
                for l in subprocess.run([smi, '--query-gpu=name,memory.total', '--format=csv,noheader,nounits'], capture_output=True, text=True, timeout=10).stdout.splitlines():
                    a = l.split(',')
                    if len(a) == 2 and a[1].strip().isdigit():
                        g = round(int(a[1]) / 1024, 1); vram += g; names.append('%s %s GB' % (a[0].strip(), g))
            except (OSError, subprocess.SubprocessError):
                pass
        # Only NVIDIA memory counts: whether the AI can use another card here is not known, and a model that does not fit freezes the computer.
        S['hw'] = dict(ram=ram, budget=round(ram - 2.5 + vram * 0.95, 1), gpu=', '.join(names) or 'none usable (CPU mode)', vram=vram)
    return S['hw']


def pick_ai():
    here = [t for t in TIERS if os.path.isfile(P('AI', 'models', t[1]))]
    if not here or not os.path.isfile(P('AI', 'llamafile.exe')):
        return None
    hw = hardware(); t = next((t for t in here if hw['budget'] >= t[2]), here[-1])
    speed = 'fast (fits entirely on the graphics card)' if hw['vram'] >= t[2] else 'moderate (split between graphics card and RAM) - answers may take 30 s to 2 min' if hw['vram'] >= 4 \
        else 'slow (CPU only) - answers may take 1 to 5 min'
    return dict(model=t[0], file=t[1], need=t[2], ctx=t[3], excerpts=t[4], speed=speed)


def stamp(f): s = os.stat(f); return (f, s.st_ino, s.st_size)


def zims():
    """The newest copy of each book (its name without the date)."""
    best = {}
    for f in sorted(glob.glob(P('Knowledge', '*.zim'))):
        best[re.sub(r'_\d{4}-\d\d\.zim$', '', os.path.basename(f))] = f
    return sorted(best.values())


def refresh():
    """Start, restart or stop the library and the AI so they match what is here now. Untouched when nothing changed."""
    with engines:
        for f in S['drop'][:]:
            try:
                os.remove(f)
            except FileNotFoundError:
                pass
            S['drop'].remove(f)
        z = zims(); exe = (sorted(glob.glob(P('AI', 'kiwix-tools-linux', '*', 'kiwix-serve')), key=num_key) or [None])[-1]
        want = [stamp(f) for f in ([exe] + z)] if exe and z else None
        if want != kiwix.what or (want and not kiwix.alive()):
            kiwix.stop(); S['lib'] = False
            if want:
                os.chmod(exe, 0o755); port = free_port(8081)
                kiwix.start([exe, '--address=127.0.0.1', '--port=%d' % port] + z, port, want); log('Library : %d books' % len(z))
        rt = None if S['low'] or os.environ.get('BUGOUT_NO_AI') else pick_ai()
        want = rt and [stamp(P('AI', 'llamafile.exe')), stamp(P('AI', 'models', rt['file'])), S['cpu']]
        if want != llama.what:
            llama.stop(); S['ready'] = False; S['rt'] = rt or (S['rt'] if S['low'] else None)
            if want:
                # Started through sh: the file is a program for several systems at once, and some set-ups would hand it to Wine.
                port = free_port(8080 if kiwix.port != 8080 else 8083)
                llama.start(['/bin/sh', P('AI', 'llamafile.exe'), '-m', P('AI', 'models', rt['file']), '--server', '--host', '127.0.0.1', '--port', str(port),
                             '-c', str(rt['ctx']), '-np', '1'] + (['-ngl', '0'] if S['cpu'] else []), port, want); log('AI      : %s - %s' % (rt['model'], rt['speed']))


def watch_ai():
    """If the AI stops by itself while loading and a graphics card is in play, try once more without the card."""
    with engines:
        if llama.proc and llama.proc.poll() is not None and llama.what:
            if not S['cpu'] and hardware()['vram']:
                S['cpu'] = True; log('AI      : did not start with the graphics card, trying without it'); refresh()
            else:
                llama.proc = None; S['ready'] = False; log('AI      : stopped; see Mux/data/ai.log')


# ---------------- the pack list ----------------
def for_linux(doc):
    """What this computer can use, out of the list every version of the app shares: the AI (one program for all systems), the
    library with its Linux engine, and maps. Drive, phone, radio and Windows tools are left out until this version has them."""
    packs = []
    for p in doc['packs']:
        if p['id'] == 'engine-ai-win':
            p = dict(p, os='linux', name={'en': 'AI engine', 'es': 'Motor de IA'})
        elif p['id'] == 'engine-lib-linux':
            p = dict(p, places=['pc'])
        elif p['cat'] not in ('ai', 'library', 'maps'):
            continue
        r = [x for x in p.get('requires', []) if x in ('engine-ai-win', 'engine-lib-linux')]
        packs.append(dict(p, requires=r) if r else p)
    return dict(doc, packs=packs)


def read_catalog():
    raw = read_json(os.path.join(WEB, 'catalog.json')); new = read_json(os.path.join(DATA, 'catalog.json'))
    if new and new.get('packs') and str(new.get('version')) > str(raw.get('version')) and ver(new.get('app')) <= ver(VERSION):
        raw = new
    S['raw'], S['cat'] = raw, for_linux(raw); S['packs'] = {p['id']: p for p in S['cat']['packs']}


def matched(match, root=None):
    for alt in match.split('|'):
        m = [f for f in sorted(glob.glob(os.path.join(root or ROOT, alt))) if os.path.isfile(f) and not f.endswith('.part')]
        if m:
            return m
    return []


def whole_dir(e): return bool((e.get('unzip') or e.get('untar')) and not e.get('keep'))


def tree(d): return [os.path.join(a, f) for a, _, fs in os.walk(d) for f in fs]


def pack_files(p):
    out = []
    for e in p['files']:
        m = matched(e['match'])
        out.append(tree(P(e['path'])) if m and whole_dir(e) else m)
    return out


def pack_state(p, maps=None):
    no = dict(have='no', bytes=0, names=[])
    if p['cat'] == 'maps' and (os.path.basename(p['files'][0]['path']) not in maps if maps is not None else not os.path.isfile(P(p['files'][0]['path']))):
        return no   # a country's place list is shared by its states: it never makes a state look half here
    n, size, names = 0, 0, []
    for e, m in zip(p['files'], pack_files(p)):
        want = len(e['src']['parts']) if e['src']['type'] == 'parts' else 1
        n += len(m) >= want or bool(e.get('optional')); names += [os.path.basename(f) for f in m]
        size += sum(os.path.getsize(f) for f in m if os.path.exists(f))
    return dict(have='yes' if n == len(p['files']) and names else 'partial' if names else 'no', bytes=size, names=names)


def map_files():
    try:
        return {f for f in os.listdir(P('Maps')) if f.endswith('.pmtiles')}
    except OSError:
        return set()


# ---------------- downloads ----------------
class Cancelled(Exception):
    pass


jobs, jlock, wake = [], threading.Lock(), threading.Event()
J = dict(n=0, cancel=False, cut=None)
updates = {}
BUSY = ('queued', 'running', 'checking')
pages, github = {}, {}


def stop_check():
    if J['cancel']:
        raise Cancelled()


def request(url, headers=None, method=None, timeout=60):
    return urllib.request.urlopen(urllib.request.Request(url, headers=dict({'User-Agent': UA}, **(headers or {})), method=method), timeout=timeout)


def txt(url):
    if url not in pages:
        with request(url) as r:
            pages[url] = r.read().decode('utf-8', 'replace')
    return pages[url]


def size_of(url):
    try:
        with request(url, method='HEAD', timeout=20) as r:
            return int(r.headers.get('Content-Length') or 0)
    except (OSError, ValueError):
        return 0


def sha_of(text, name):
    n = re.escape(name)
    m = re.search(r'(?im)(?:SHA256 \(%s\) = ([0-9a-f]{64})|^([0-9a-f]{64})\s+\*?(?:\S*/)?%s\s*$|^([0-9a-f]{64})\s*$)' % (n, n), text)
    return next((g for g in m.groups() if g), None) if m else None


def try_sha(url, name):
    try:
        return sha_of(txt(url), name)
    except OSError:
        return None


def latest(page, rx):
    l = [h for h in re.findall(r'href="([^"]+)"', txt(page)) if re.search(rx, h)]; return max(l, key=num_key) if l else None


def gh_latest(repo, fresh=False):
    c = github.get(repo)
    if c and not fresh and time.time() - c[0] < 600:
        return c[1]
    try:
        with request('https://api.github.com/repos/%s/releases/latest' % repo) as r:
            j = json.load(r)
    except urllib.error.HTTPError as e:
        if e.code in (403, 429) and e.headers.get('X-RateLimit-Remaining') == '0':
            raise Fail('GitHub allows 60 lookups an hour from one connection and they are used up. Try again after %s.' % time.strftime('%H:%M', time.localtime(int(e.headers.get('X-RateLimit-Reset', 0)) + 60)))
        raise
    github[repo] = (time.time(), j); return j


def gh_asset(a): return dict(url=a['browser_download_url'], name=a['name'], sha=(a.get('digest') or '').replace('sha256:', '') or None, size=a['size'])


def resolve(e):
    """What to download for one entry of a pack: the newest file, its checksum (when the publisher posts one) and its size."""
    s = e['src']; t = s['type']
    if t == 'hf':
        with request('https://huggingface.co/api/models/%s/tree/main' % s['repo']) as r:
            x = next((x for x in json.load(r) if x['path'] == s['file']), None)
        if not x:
            raise Fail('%s was not found on Hugging Face' % s['file'])
        return [dict(url='https://huggingface.co/%s/resolve/main/%s' % (s['repo'], s['file']), name=s['file'], sha=x.get('lfs', {}).get('oid'), size=x['size'])]
    if t in ('kiwix', 'kiwix-tools'):
        base = 'https://download.kiwix.org/' + ('zim/%s/' % s['dir'] if t == 'kiwix' else 'release/kiwix-tools/')
        n = latest(base, '^' + re.escape(s['prefix']) + r'\d{4}-\d\d\.zim$' if t == 'kiwix' else s['file'])
        if not n:
            raise Fail('No %s file found on download.kiwix.org' % s.get('prefix', 'library engine'))
        return [dict(url=base + n, name=n, sha=sha_of(txt(base + n + '.sha256'), n) if t == 'kiwix' else try_sha(base + n + '.sha256', n), size=size_of(base + n))]
    if t == 'github':
        a = next((a for a in gh_latest(s['repo'])['assets'] if re.search(s['asset'], a['name'])), None)
        if not a:
            raise Fail('No download found in ' + s['repo'])
        return [gh_asset(a)]
    if t == 'parts':
        return [dict(url=s['url'].replace('{p}', p), name=os.path.basename(e['path'].replace('{p}', p)), part=p, sha=None, size=0) for p in s['parts']]
    if t == 'pmtiles':
        with request('https://build-metadata.protomaps.dev/builds.json') as r:
            b = max((x['key'] for x in json.load(r) if re.match(r'^\d{8}\.pmtiles$', x['key'])), default=None)
        if not b:
            raise Fail('No map build found at Protomaps')
        return [dict(cut=True, url='https://build.protomaps.com/' + b, name='OpenStreetMap %s-%s' % (b[:4], b[4:6]), sha=None, size=s['size'], bbox=s['bbox'], maxzoom=s.get('maxzoom', 15))]
    if t == 'url':
        return [dict(url=s['url'], name=os.path.basename(urllib.parse.urlparse(s['url']).path), sha=s.get('sha256'), size=s.get('size') or size_of(s['url']))]
    raise Fail('This version cannot download "%s" yet: update Bugout Kit.' % t)


def dest_of(e, it):
    return P(e['path'] + it['name']) if e['path'].endswith('/') else P(e['path'].replace('{p}', it.get('part', '')))


def need_space(n):
    free = shutil.disk_usage(ROOT).free
    if n > 0 and free < n + (512 << 20):
        raise Fail('Not enough space: needs %.1f GB more' % ((n + (512 << 20) - free) / GB))


def sha256(path, job=None):
    h = hashlib.sha256()
    with open(path, 'rb') as f:
        for b in iter(lambda: f.read(4 << 20), b''):
            h.update(b)
            if job:
                stop_check()
    return h.hexdigest()


def fetch(j, url, dest, sha, base=0):
    """Download to dest. A stop or a lost connection keeps the part, and the next try goes on from there."""
    os.makedirs(os.path.dirname(dest), exist_ok=True); part = dest + '.part'; resumed = os.path.exists(part); fails = 0
    while True:
        stop_check(); have = os.path.getsize(part) if os.path.exists(part) else 0; start = have
        try:
            with request(url, {'Range': 'bytes=%d-' % have} if have else None) as r:
                if have and r.status != 206:
                    have = start = 0   # this server cannot resume: from the beginning
                total = have + int(r.headers['Content-Length']) if r.headers.get('Content-Length') else 0
                with open(part, 'ab' if have else 'wb') as f:
                    while True:
                        stop_check(); b = r.read(1 << 18)
                        if not b:
                            break
                        f.write(b); have += len(b); j['done'] = base + have
                if total and have < total:
                    raise OSError('the connection closed early')
            break
        except urllib.error.HTTPError as e:
            if e.code == 416 and have:   # nothing left to send (complete), or the file changed: the checksum decides
                if sha or not resumed:
                    break
                os.remove(part); resumed = False; continue
            if e.code < 500 and e.code != 429:
                raise Fail('Download failed: %s answered %d. Try again later.' % (urllib.parse.urlparse(url).netloc, e.code))
            err = e
        except OSError as e:
            if e.errno in (errno.ENOSPC, errno.EDQUOT):
                raise Fail('The disk is full. Free some space, then try again: it resumes where it stopped.')
            err = e
        except Exception as e:   # (http.client's own errors: a broken answer)
            if isinstance(e, Cancelled):
                raise
            err = e
        fails = 1 if have - start > 1000000 else fails + 1   # a big book can lose the connection many times: only losses in a row count
        if fails > 8:
            raise Fail('Download failed: %s. Check the internet connection, then try again: it resumes where it stopped.' % (getattr(err, 'reason', None) or err))
        for _ in range(min(30, 3 * fails) * 2):
            stop_check(); time.sleep(0.5)
    if sha:
        j['state'] = 'checking'; ok = sha256(part, j) == sha.lower(); j['state'] = 'running'
        if not ok:
            os.remove(part)
            if resumed:
                return fetch(j, url, dest, sha, base)   # half of it was an older edition: start over, once
            raise Fail('Checksum did not match for %s: the download was damaged and was deleted. Try again.' % os.path.basename(dest))
    os.replace(part, dest)


def cut_map(j, it, dest, base):
    x = J['cut'] = mapcut.MapCut(it['url'], dest, it['bbox'], it['maxzoom'], UA); err = []; est = it['size']

    def go():
        try:
            x.run()
        except BaseException as e:
            err.append(e)
    t = threading.Thread(target=go, daemon=True); t.start()
    while t.is_alive():
        t.join(0.4); x.cancel = x.cancel or J['cancel']
        if x.total and x.total != est:
            j['total'] = max(0, j['total'] - est) + x.total; est = x.total
        j['done'] = base + x.done; j['file'] = it['name'] + ' map' + ('' if x.phase == 'downloading' else ': ' + x.phase)
    J['cut'] = None; it['size'] = est
    if err:
        if isinstance(err[0], mapcut.Cancelled) or J['cancel']:
            raise Cancelled()
        raise Fail('Map download failed: %s. Check the internet connection, then try again.' % err[0])


def safe_name(n):
    n = n.replace('\\', '/'); return bool(n) and not n.startswith('/') and '..' not in n.split('/')


def unpack(arc, e):
    d = P(e['path'].rstrip('/')); tmp = d + '.unpack'; shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
    try:
        if e.get('untar'):
            with tarfile.open(arc) as t:
                m = [x for x in t.getmembers() if safe_name(x.name) and (x.isfile() or x.isdir())]
                t.extractall(tmp, m, **({'filter': 'data'} if hasattr(tarfile, 'data_filter') else {}))
        else:
            with zipfile.ZipFile(arc) as z:
                z.extractall(tmp, [n for n in z.namelist() if safe_name(n)])
        if e.get('keep'):
            new = [f for f in tree(tmp) if re.search(e['keep'], os.path.basename(f))]
            if not new:
                raise Fail('Nothing usable inside ' + os.path.basename(arc))
            os.makedirs(d, exist_ok=True)
            for f in matched(e['match']):
                if os.path.basename(f) not in [os.path.basename(x) for x in new]:
                    os.remove(f)
            for f in new:
                os.replace(f, os.path.join(d, os.path.basename(f)))
        else:
            top = os.listdir(tmp); src = os.path.join(tmp, top[0]) if e.get('flatten') and len(top) == 1 and os.path.isdir(os.path.join(tmp, top[0])) else tmp
            shutil.rmtree(d, ignore_errors=True); os.replace(src, d)
        os.remove(arc)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


# --- which edition is here (Mux/data/sources.json), and whether a newer one is published ---
def sources(): return read_json(os.path.join(DATA, 'sources.json'), {})


def save_source(e, it):
    h = sources(); h[e['match']] = dict(name=it['name'], sha=it.get('sha'), size=it.get('size'), date=time.strftime('%Y-%m-%d'))
    write_whole(os.path.join(DATA, 'sources.json'), json.dumps(h, indent=1))


def stale(e):
    if e['src']['type'] == 'parts':
        return dict(state='current')   # a fixed book
    try:
        its = resolve(e)
    except (Fail, OSError, ValueError, KeyError) as x:
        return dict(state='current') if e.get('optional') else dict(state='error', msg=str(x))
    it, rec, have = its[0], sources().get(e['match']) or {}, matched(e['match'])
    new = lambda frm: dict(state='new', to=it['name'], items=its, size=it['size'], **{'from': frm})
    if not have:
        return dict(state='missing')   # not here at all: Storage adds it, Updates only refreshes
    if e.get('unzip') or e.get('untar'):
        if not rec:
            pub, seen = ver_in(it['name']), ver_in(os.path.basename(os.path.dirname(have[0])))
            if pub and seen:
                return new(seen) if ver(pub) > ver(seen) else dict(state='current', to=it['name'])
            return dict(new(''), state='unknown')
        if not it['sha'] and rec['name'] == it['name'] and rec.get('size') and it['size'] and rec['size'] != it['size']:
            return new(rec.get('date', ''))
        return dict(state='current', to=it['name']) if rec['name'] == it['name'] and (not it['sha'] or not rec.get('sha') or rec['sha'] == it['sha']) else new(rec['name'])
    if e['path'].endswith('/'):   # dated names (books): newer = a name that is not here yet; an older one is never offered
        names = [os.path.basename(f) for f in have]
        return dict(state='current', to=it['name']) if max(map(num_key, names)) >= num_key(it['name']) else new(', '.join(names))
    if e['src']['type'] == 'pmtiles':
        return dict(state='current', to=it['name']) if rec.get('name') == it['name'] else dict(new(rec.get('name', '')), state='new' if rec.get('name') else 'unknown')
    size = os.path.getsize(have[0]); same = None
    if it['sha']:
        if not rec.get('sha') or rec.get('size') != size:
            rec = dict(rec, sha=sha256(have[0], True))
        same = rec['sha'].lower() == it['sha'].lower()
    elif rec.get('name') and rec['name'] != it['name']:
        same = False
    elif it['size']:
        same = it['size'] == size
    if same is None:
        return dict(new(''), state='current' if rec.get('name') else 'unknown')
    return dict(state='current', to=it['name']) if same else new(rec.get('name') or os.path.basename(have[0]))


def pack_update(p):
    r = dict(state='current', to=[], size=0, msg=''); frm = []
    for e in p['files']:
        stop_check(); s = stale(e)
        if s['state'] == 'error':
            r['msg'] = s['msg']; r['state'] = 'error' if r['state'] == 'current' else r['state']
        elif s['state'] == 'new':
            r['state'] = 'new'; r['to'].append(s['to']); r['size'] += s['size'] or 0; frm += [s['from']] if s['from'] else []
        elif s['state'] == 'unknown' and r['state'] in ('current', 'error'):
            r['state'] = 'unknown'; r['to'].append(s['to']); r['size'] += s['size'] or 0
    return dict(r, to=', '.join(r['to']), **{'from': ', '.join(frm)})


def save_updates(checked=None):
    f = os.path.join(DATA, 'updates.json')
    write_whole(f, json.dumps(dict(checked=checked or (read_json(f) or {}).get('checked'), items=updates)))


def load_updates():
    updates.update((read_json(os.path.join(DATA, 'updates.json')) or {}).get('items') or {})
    a = updates.get('_app') or {}; c = updates.get('_catalog') or {}
    if a.get('state') == 'new' and ver(a['to']) <= ver(VERSION):
        updates['_app'] = dict(state='current', to=a['to'])
    if c.get('state') in ('new', 'needsapp'):
        nxt = read_json(os.path.join(DATA, 'catalog.next.json'))
        if not nxt or str(nxt.get('version')) <= str(S['raw']['version']):
            updates.pop('_catalog')
        else:
            c['state'] = 'new' if ver(nxt.get('app')) <= ver(VERSION) else 'needsapp'


# --- the jobs ---
def do_check(j):
    """Look up the newest edition of everything here. Nothing is downloaded; the old results stay until the new ones are complete."""
    u, raw = {}, S['raw']; nxt = None
    try:
        rel = gh_latest(raw['appRepo'], True); v = rel['tag_name'].lstrip('v'); a = next((a for a in rel['assets'] if a['name'] == APP_ASSET), None)
        u['_app'] = dict(gh_asset(a), state='new' if ver(v) > ver(VERSION) else 'current', to=v) if a and re.match(r'^\d+(\.\d+)+$', v) else dict(state='none')
    except (Fail, OSError, ValueError, KeyError) as e:
        u['_app'] = dict(state='none' if getattr(e, 'code', 0) == 404 else 'error', msg=str(e))
    maps = map_files(); here = [p for p in S['cat']['packs'] if pack_state(p, maps)['have'] != 'no']; j['total'] = len(here)
    for n, p in enumerate(here):
        stop_check(); j['file'] = p['id']; u[p['id'] + '@pc'] = pack_update(p); j['done'] = n + 1
    try:
        nxt = json.loads(txt(raw['catalogUrl'])); newer = str(nxt['version']) > str(raw['version'])
        u['_catalog'] = dict(state=('new' if ver(nxt.get('app')) <= ver(VERSION) else 'needsapp') if newer else 'current', to=nxt['version'], app=nxt.get('app'), **{'from': raw['version']})
        nxt = nxt if newer else None
    except (OSError, ValueError, KeyError) as e:
        u['_catalog'] = dict(state='none' if getattr(e, 'code', 0) == 404 else 'error', msg=str(e))
    if all(x['state'] == 'error' for x in u.values()):
        raise Fail('Nothing could be checked: ' + next(iter(u.values()))['msg'])
    f = os.path.join(DATA, 'catalog.next.json')
    if nxt:
        write_whole(f, json.dumps(nxt, ensure_ascii=False))
    elif os.path.exists(f):
        os.remove(f)
    updates.clear(); updates.update(u); save_updates(time.strftime('%Y-%m-%dT%H:%M'))


def do_app(j):
    """The newest app from the project's release, checked against GitHub's SHA-256, put over this one. Your data stays."""
    if not j['x'].get('sha'):
        raise Fail('The release has no checksum: not installed.')
    d = os.path.join(DATA, 'dl'); arc = os.path.join(d, APP_ASSET); x = os.path.join(d, 'app')
    j['file'] = APP_ASSET; fetch(j, j['x']['url'], arc, j['x']['sha'])
    try:
        shutil.rmtree(x, ignore_errors=True); os.makedirs(x)
        with tarfile.open(arc) as t:
            t.extractall(x, [m for m in t.getmembers() if safe_name(m.name) and (m.isfile() or m.isdir())])
        src = os.path.join(x, 'bugout-kit')
        if not os.path.isfile(os.path.join(src, 'Mux', 'bugout-kit.py')):
            raise Fail('The download does not contain the app.')
        copy_app(src, ROOT)
    finally:
        shutil.rmtree(x, ignore_errors=True)
        if os.path.exists(arc):
            os.remove(arc)


def copy_app(src, root):
    for f in tree(src):
        rel = os.path.relpath(f, src)
        if rel.startswith(os.path.join('Mux', 'data') + os.sep):
            continue
        to = os.path.join(root, rel); os.makedirs(os.path.dirname(to), exist_ok=True); shutil.copy2(f, to + '.new'); os.replace(to + '.new', to)


def do_pack(j, p):
    plan, skipped, upd = [], [], j['kind'] == 'update'
    for e in p['files']:
        name = os.path.basename(e['path'].rstrip('/'))
        if upd:
            s = stale(e)
            if s['state'] == 'new' or (s['state'] == 'unknown' and j['x'].get('force')):
                plan += [(e, it, True) for it in s['items']]
            elif s['state'] == 'error':
                skipped.append(name)
            continue
        if e['src']['type'] != 'parts' and matched(e['match']):
            continue   # this part is already here
        try:
            plan += [(e, it, False) for it in resolve(e)]
        except (Fail, OSError) as x:
            if not e.get('optional'):
                raise x if isinstance(x, Fail) else Fail('Could not reach the download page: %s. Check the internet connection, then try again.' % (getattr(x, 'reason', None) or x))
            skipped.append(name)
    known = sum(it['size'] or 0 for _, it, _ in plan); j['total'] = known or j['total']
    part = lambda e, it: os.path.getsize(dest_of(e, it) + '.part') if not it.get('cut') and not e.get('unzip') and not e.get('untar') and os.path.exists(dest_of(e, it) + '.part') else 0
    need_space(j['total'] - sum(part(e, it) for e, it, _ in plan)); base = 0
    for e, it, replace in plan:
        stop_check(); j['file'] = it['name']; dest = dest_of(e, it)
        if it.get('cut'):
            cut_map(j, it, dest, base)
        elif e.get('unzip') or e.get('untar'):
            arc = os.path.join(DATA, 'dl', it['name'])
            if not os.path.exists(arc):
                fetch(j, it['url'], arc, it['sha'], base)
            unpack(arc, e); dest = None
        elif replace or not os.path.exists(dest):
            fetch(j, it['url'], dest, it['sha'], base)
            if replace and os.path.exists(dest + '.safety.json'):
                os.remove(dest + '.safety.json')   # a new model takes the safety test again
        if dest and e['path'].endswith('/'):
            S['drop'] += [f for f in matched(e['match']) if os.path.basename(f) != it['name']]   # the older edition goes once the new one is here
        save_source(e, it); base += it['size'] or (os.path.getsize(dest) if dest else 0); j['done'] = base
    j['total'] = max(j['total'], j['done'])
    if skipped:
        j['msg'] = ('Could not check, skipped: ' if upd else 'Not available yet, skipped: ') + ', '.join(skipped)
    elif upd:
        updates[p['id'] + '@pc'] = dict(state='current'); save_updates()


def worker():
    while True:
        with jlock:
            j = next((j for j in jobs if j['state'] == 'queued'), None)
            if j:
                j['state'] = 'running'
            else:
                J['cancel'] = False
        if not j:
            wake.wait(2); wake.clear(); continue
        pages.clear()
        try:
            if j['kind'] == 'check':
                do_check(j)
            elif j['kind'] == 'appupdate':
                do_app(j)
            else:
                do_pack(j, S['packs'][j['pack']])
            j.update(state='done', done=j['total'], file='')
        except BaseException as e:
            github.clear()
            if isinstance(e, Cancelled) or J['cancel']:
                with jlock:
                    j.update(state='cancelled', msg='')
                    for x in jobs:
                        if x['state'] == 'queued':
                            x['state'] = 'cancelled'
                    J['cancel'] = False
            else:
                full = isinstance(e, OSError) and e.errno in (errno.ENOSPC, errno.EDQUOT)
                j.update(state='error', msg='The disk is full. Free some space, then try again.' if full else str(e) or type(e).__name__)
        try:
            refresh()
        except Exception as e:
            log('Could not restart the library or AI:', e)


def add_job(kind, pack, total, **x):
    with jlock:
        if any(j['pack'] == pack and j['state'] in BUSY for j in jobs):
            return False
        J['n'] += 1; jobs.append(dict(id=J['n'], pack=pack, target='pc', kind=kind, state='queued', done=0, total=total, file='', msg='', ver=x.get('to'), x=x))
    wake.set(); return True


def forget_finished():
    with jlock:
        jobs[:] = [j for j in jobs if j['state'] in BUSY]


def jobs_json():
    with jlock:
        return [{k: j[k] for k in ('id', 'pack', 'target', 'kind', 'state', 'done', 'total', 'file', 'msg', 'ver')} for j in jobs]


def remove_pack(p):
    files = [f for m in pack_files(p) for f in m]
    if p['cat'] == 'maps':   # the country's place list stays while another map of that country is here
        mine = os.path.basename(p['files'][0]['path']); cc = mine[:2]
        if any(f != mine and re.match(cc + r'(-|\.)', f) for f in map_files()):
            files = [f for f in files if os.sep + 'places' + os.sep not in f]
    for f in files:
        for x in (f, f + '.safety.json'):
            if os.path.exists(x):
                os.remove(x)
    for e in p['files']:
        if whole_dir(e):
            shutil.rmtree(P(e['path']), ignore_errors=True)
    updates.pop(p['id'] + '@pc', None)


def apply_plan(want):
    """want: { packId: { pc: true/false } }. Removes what is no longer wanted, queues the rest, engines first."""
    forget_finished(); removed, queued = [], 0
    state = {i: pack_state(p) for i, p in S['packs'].items() if i in want or p['cat'] != 'maps'}
    for i, w in want.items():
        if i in S['packs'] and w and w.get('pc') is False and state[i]['have'] != 'no':
            remove_pack(S['packs'][i]); removed.append(i + '@pc')
    if removed:
        refresh()
    keep = [i for i in state if (want.get(i) or {}).get('pc', None if i in want else state[i]['have'] != 'no')]
    todo = [i for i in S['packs'] if (want.get(i) or {}).get('pc') and state[i]['have'] != 'yes']
    eng = [r for r in dict.fromkeys(r for i in keep for r in S['packs'][i].get('requires', [])) if state[r]['have'] != 'yes']
    for i in dict.fromkeys(eng + todo):
        queued += add_job('download', i, S['packs'][i]['size'])
    return dict(removed=removed, queued=queued)


def add_updates(ids, force):
    forget_finished(); n = 0
    for k, u in list(updates.items()):
        i = k.split('@')[0]
        if k[0] != '_' and i in S['packs'] and (not ids or k in ids) and (u['state'] == 'new' or (force and u['state'] == 'unknown')):
            n += add_job('update', i, u.get('size') or S['packs'][i]['size'], force=force)
    return n


# ---------------- what the page asks for ----------------
def doc_list():
    out = []
    for d in ('Documents', os.path.join('Knowledge', 'Books')):
        for f in sorted(tree(P(d))):
            if f.lower().endswith(DOC_EXT):
                out.append(dict(name=os.path.basename(f), path=os.path.relpath(f, ROOT), size=os.path.getsize(f)))
    return out


def find_doc(rel):
    """A document the page names must be inside one of the two folders we list (links that lead outside do not count)."""
    f = os.path.realpath(P(rel or ''))
    ok = any(f.startswith(os.path.realpath(P(d)) + os.sep) for d in ('Documents', os.path.join('Knowledge', 'Books')))
    return f if ok and os.path.isfile(f) and f.lower().endswith(DOC_EXT) else None


def open_with(what):
    x = shutil.which('xdg-open')
    if x:
        subprocess.Popen([x, what], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)


def open_window(url):
    """A window of its own when a Chrome-like browser is here; otherwise a tab in your browser."""
    for b in ('google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser', 'brave-browser', 'microsoft-edge', 'microsoft-edge-stable'):
        if shutil.which(b):
            subprocess.Popen([b, '--app=' + url, '--window-size=1100,860'], stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True); return
    if shutil.which('xdg-open'):
        open_with(url)
    else:
        log('Open this address in a browser:', url)


def actions():
    a = ['openfile', 'opendocs', 'quit']
    if S['rt'] or S['low']:
        a.append('lowpower')
    if map_files():
        a.append('mapview')
    return a


def mux_json():
    watch_ai()
    S['ready'] = llama.alive() and (S['ready'] or llama.answers('/health')); S['lib'] = kiwix.alive() and (S['lib'] or kiwix.answers('/catalog/v2/root.xml'))
    rt = S['rt'] or {}; m = P('AI', 'models', rt.get('file', '-')); cfg = read_json(os.path.join(HERE, 'mux.config.json'), {})
    return dict(platform='pc', os='linux', title=cfg.get('title', 'Bugout Kit'), emergency=cfg.get('emergency', '911'), country=cfg.get('country'), lang=cfg.get('lang'), drive=False, installed=True, pid=os.getpid(),
                token=TOKEN, packs=True, version=VERSION, checked=(read_json(os.path.join(DATA, 'updates.json')) or {}).get('checked'),
                llama='http://127.0.0.1:%d' % llama.port if S['ready'] else None, llamaLoading=llama.alive() and not S['ready'], lowpower=S['low'],
                kiwix='http://127.0.0.1:%d' % kiwix.port if S['lib'] else None, docs=True, vaultReady=False, vaultName=None, vaultOnDrive=False, keepass=False,
                share=dict(on=False, url=None, ssid=None), model=rt.get('model'), modelId='%s:%d' % (rt['file'], os.path.getsize(m)) if os.path.isfile(m) else None,
                speed=rt.get('speed'), ctx=rt.get('ctx'), excerpts=rt.get('excerpts'), actions=actions())


def packs_json():
    maps = map_files(); du = shutil.disk_usage(ROOT); hw = hardware(); none = dict(have='no', bytes=0, names=[])
    return dict(pc=dict(root=ROOT, ready=True, free=du.free, total=du.total), drive=None, hw={k: hw[k] for k in ('ram', 'budget', 'gpu')},
                state=[dict(id=i, pc=pack_state(p, maps), drive=none) for i, p in S['packs'].items()], jobs=jobs_json(), spare=[], running=(S['rt'] or {}).get('file'),
                app=dict(running=VERSION, self=app_version(), pc=app_version(), drive=None, installed=True), catalog=S['raw']['version'], updates=dict(updates),
                checked=(read_json(os.path.join(DATA, 'updates.json')) or {}).get('checked'))


def app_version():
    """The version on disk: newer than the one running after an update, until it restarts."""
    try:
        return re.search(r"^VERSION = '([\d.]+)'", open(os.path.join(HERE, 'bugout-kit.py'), encoding='utf-8').read(), re.M).group(1)
    except (OSError, AttributeError):
        return VERSION


def maps_json():
    return dict(maps=[dict(file=f, size=os.path.getsize(P('Maps', f)), where='pc') for f in sorted(map_files())],
                places=[os.path.basename(f)[:2] for f in sorted(glob.glob(P('Maps', 'places', '[A-Z][A-Z].txt')))])


def act(name, arg):
    if name == 'openfile':
        f = find_doc(arg)
        if f:
            open_with(f)
    elif name == 'opendocs':
        os.makedirs(P('Documents'), exist_ok=True); open_with(P('Documents'))
    elif name == 'lowpower':
        S['low'] = arg == '1'; refresh()
    elif name == 'quit':
        threading.Timer(0.5, finish).start()


def pack_call(path, q, body):
    """(status, text) for the buttons of Storage and Updates."""
    if path == 'packs/apply':
        w = json.loads(body or '{}'); return 200, json.dumps(apply_plan({k: v for k, v in w.items() if v is None or isinstance(v, dict)}))
    if path == 'packs/cancel':
        with jlock:
            if any(j['state'] in ('running', 'checking') for j in jobs):
                J['cancel'] = True
            for j in jobs:
                if j['state'] == 'queued':
                    j['state'] = 'cancelled'
        return 200, 'ok'
    if path == 'packs/check':
        forget_finished(); add_job('check', 'updates', 0); return 200, 'ok'
    if path == 'packs/update':
        return 200, str(add_updates([x for x in q.get('id', '').split(',') if x], q.get('force') == '1'))
    if path == 'packs/catalog':
        n = read_json(os.path.join(DATA, 'catalog.next.json'))
        if not n or ver(n.get('app')) > ver(VERSION):
            return 400, 'nothing to apply'
        os.replace(os.path.join(DATA, 'catalog.next.json'), os.path.join(DATA, 'catalog.json')); read_catalog(); updates.pop('_catalog', None); save_updates(); return 200, 'ok'
    if path == 'packs/app':
        u = updates.get('_app') or {}
        if q.get('from') != 'release' or q.get('to') != 'pc' or u.get('state') != 'new':
            return 400, 'no newer app'
        add_job('appupdate', 'app', u['size'], url=u['url'], sha=u['sha'], to=u['to']); return 200, 'ok'
    if path == 'packs/restart':
        if any(j['state'] in BUSY for j in jobs):
            return 409, 'busy'
        threading.Timer(0.5, finish, [True]).start(); return 200, 'ok'
    return 400, 'not on Linux yet'


class Handler(BaseHTTPRequestHandler):
    protocol_version = 'HTTP/1.1'; timeout = 120

    def log_message(self, *a):
        pass

    def send(self, code, body, ctype='text/plain; charset=utf-8', **head):
        if isinstance(body, (dict, list)):
            body, ctype = json.dumps(body, ensure_ascii=False), TYPES['.json']
        if isinstance(body, str):
            body = body.encode('utf-8')
        self.send_response(code); self.send_header('Content-Type', ctype); self.send_header('Content-Length', str(len(body))); self.send_header('Cache-Control', 'no-store')
        self.send_header('X-Content-Type-Options', 'nosniff')
        for k, v in head.items():
            self.send_header(k.replace('_', '-'), v)
        self.end_headers()
        if self.command != 'HEAD':
            self.wfile.write(body)

    def send_file(self, path):
        """The whole file, or the part asked for (the map viewer reads only the tiles on screen)."""
        ctype = TYPES.get(os.path.splitext(path)[1].lower()) or mimetypes.guess_type(path)[0] or 'application/octet-stream'
        with open(path, 'rb') as f:
            size = os.fstat(f.fileno()).st_size; a, b, code = 0, size - 1, 200
            m = re.match(r'^bytes=(\d*)-(\d*)$', self.headers.get('Range') or '')
            if m and (m[1] or m[2]):
                a = int(m[1]) if m[1] else max(0, size - int(m[2])); b = min(int(m[2]), size - 1) if m[1] and m[2] else size - 1; code = 206
                if a > b:
                    return self.send(416, b'', Content_Range='bytes */%d' % size)
            self.send_response(code); self.send_header('Content-Type', ctype); self.send_header('Content-Length', str(b - a + 1)); self.send_header('Accept-Ranges', 'bytes')
            self.send_header('Cache-Control', 'no-store'); self.send_header('X-Content-Type-Options', 'nosniff')
            if code == 206:
                self.send_header('Content-Range', 'bytes %d-%d/%d' % (a, b, size))
            self.end_headers()
            if self.command != 'HEAD':
                f.seek(a); left = b - a + 1
                while left > 0:
                    c = f.read(min(left, 1 << 20))
                    if not c:
                        self.close_connection = True; break
                    self.wfile.write(c); left -= len(c)

    def handle_any(self):
        n = int(self.headers.get('Content-Length') or 0)
        if n > 2 << 20 or n < 0:
            self.close_connection = True; return self.send(413, 'too big')
        body = self.rfile.read(n).decode('utf-8', 'replace') if n else ''
        # Only this computer's own page: a website that points its name at 127.0.0.1 gets nothing.
        if (self.headers.get('Host') or '').rsplit(':', 1)[0] not in ('localhost', '127.0.0.1'):
            return self.send(403, 'no')
        u = urllib.parse.urlsplit(self.path); path = urllib.parse.unquote(u.path).lstrip('/') or 'index.html'
        q = dict(urllib.parse.parse_qsl(u.query, keep_blank_values=True)); mine = q.get('token') == TOKEN; post = self.command == 'POST'
        try:
            self.route(path, q, mine, post, body)
        except (BrokenPipeError, ConnectionResetError):
            self.close_connection = True
        except Exception as e:
            self.close_connection = True; log('Error in %s: %r' % (path, e))
            try:
                self.send(500, 'error: %s' % e)
            except OSError:
                pass

    do_GET = do_POST = do_HEAD = handle_any

    def route(self, path, q, mine, post, body):
        no = lambda: self.send(403, 'no')
        if path == 'mux.json':
            return self.send(200, mux_json())
        if path == 'act':
            if not mine or q.get('name') not in actions():
                return no()
            act(q['name'], q.get('arg')); return self.send(200, 'ok')
        if path == 'store':
            if not mine or not re.match('^[a-z]{1,16}$', q.get('key', '')):
                return no()
            f = os.path.join(DATA, 'store', q['key'] + '.json')
            if post:
                if len(body) >= 1 << 20:
                    return self.send(413, 'too big')
                write_whole(f, body); return self.send(200, 'ok')
            return self.send_file(f) if os.path.exists(f) else self.send(200, '', TYPES['.json'])
        if path == 'safety':   # the safety-test result of the AI that runs, kept beside its model
            f = P('AI', 'models', S['rt']['file'] + '.safety.json') if S['rt'] and q.get('profile') != 'phone' else None
            if post:
                if not mine:
                    return no()
                if f:
                    write_whole(f, body)
                return self.send(200, 'ok')
            return self.send_file(f) if f and os.path.exists(f) else self.send(200, {})
        if path == 'packs':
            return self.send(200, packs_json())
        if path == 'packs/jobs':
            return self.send(200, jobs_json())
        if path.startswith('packs/'):
            return self.send(*pack_call(path, q, body)) if mine and post else no()
        if path == 'phonetest':
            return self.send(200, [])
        if path == 'catalog.json':
            return self.send(200, S['cat'])
        if path == 'maps/list':
            return self.send(200, maps_json())
        if path == 'maps/find':
            f = P('Maps', 'places', q.get('cc', '') + '.txt')
            return self.send(200, mapcut.find_places(f, q.get('q')) if re.match('^[A-Z]{2}$', q.get('cc', '')) and os.path.isfile(f) else [])
        if path.startswith('maps/'):
            f = P('Maps', path[5:]); return self.send_file(f) if re.match(r'^[\w\-]+\.pmtiles$', path[5:]) and os.path.isfile(f) else self.send(404, 'not found')
        if path == 'docs/list':
            return self.send(200, doc_list()) if mine else no()
        if path == 'docs/file':
            f = find_doc(q.get('p')) if mine else None; return self.send_file(f) if f else self.send(404, 'not found')
        f = P('AI', 'webui', 'kb.md') if path == 'kb.md' else os.path.realpath(os.path.join(WEB, path))
        if (path == 'kb.md' or f.startswith(os.path.realpath(WEB) + os.sep)) and os.path.isfile(f):
            return self.send_file(f)
        self.send(404, 'not found')


# ---------------- start and stop ----------------
server = None
ending = threading.Lock()


def finish(again=False):
    if not ending.acquire(False):
        return
    J['cancel'] = True; engines.acquire(timeout=10)   # kept to the end, so no engine starts while closing
    llama.stop(); kiwix.stop()
    if again:
        log('Restarting with the new version...'); server.socket.close(); sys.stdout.flush()
        os.execv(sys.executable, [sys.executable, os.path.join(HERE, 'bugout-kit.py'), '--serve'])
    for f in ('address', 'servers.pid'):
        try:
            os.remove(os.path.join(DATA, f))
        except OSError:
            pass
    os._exit(0)


def running():
    """The address and process id of the copy that is already open, or nothing."""
    a = read_json(os.path.join(DATA, 'address'))
    if not a:
        return None
    try:
        with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(a['url'] + 'mux.json', timeout=5) as r:
            return a if json.load(r).get('pid') == a['pid'] else None
    except (OSError, ValueError, KeyError):
        return None


def main():
    os.makedirs(DATA, exist_ok=True)
    if '--stop' in sys.argv:
        a = running()
        if a:
            os.kill(a['pid'], signal.SIGTERM); end = time.time() + 25
            while time.time() < end and os.path.exists('/proc/%d' % a['pid']):
                time.sleep(0.1)   # off means off: the engines have closed and the memory is free
        print('Bugout Kit is off.' if a else 'Bugout Kit was not running.'); return
    if '--serve' not in sys.argv:
        a = running()
        if not a:
            with open(os.path.join(DATA, 'app.log'), 'wb') as f:
                subprocess.Popen([sys.executable, os.path.realpath(__file__), '--serve'], stdin=subprocess.DEVNULL, stdout=f, stderr=f, start_new_session=True)
            for _ in range(80):
                time.sleep(0.25); a = running()
                if a:
                    break
        if not a:
            print(open(os.path.join(DATA, 'app.log'), errors='replace').read()); sys.exit('Bugout Kit did not start.')
        open_window(a['url']); return
    # One copy at a time: a second one would have its own AI in memory.
    lock = open(os.path.join(DATA, 'lock'), 'w')
    for _ in range(40):
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB); break
        except OSError:
            time.sleep(0.25)
    else:
        sys.exit('Bugout Kit is already running.')
    global server
    stop_leftovers(); shutil.rmtree(os.path.join(DATA, 'dl', 'app'), ignore_errors=True); read_catalog(); load_updates()
    first = int(os.environ.get('BUGOUT_PORT') or 8090)
    for port in range(first, first + 100):
        try:
            server = ThreadingHTTPServer(('127.0.0.1', port), Handler); break
        except OSError:
            pass
    if not server:
        sys.exit('No free port.')
    server.daemon_threads = True; url = 'http://localhost:%d/' % port
    for s in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(s, lambda *a: threading.Thread(target=finish).start())
    threading.Thread(target=refresh, daemon=True).start(); threading.Thread(target=worker, daemon=True).start()
    write_whole(os.path.join(DATA, 'address'), json.dumps(dict(url=url, pid=os.getpid()))); log('Bugout Kit', VERSION, 'at', url)
    server.serve_forever()


if __name__ == '__main__':
    main()
