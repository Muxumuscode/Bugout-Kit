#!/usr/bin/env python3
"""Bugout Kit for Linux: the same screens as on Windows (mux/web), served to this computer only.

It runs the offline AI (llamafile) and the library (kiwix-serve), and downloads them, maps and books from the pack list
(mux/web/catalog.json). The answers have the same shape as those of mux/pc/bugout-mux.ps1, so the page is the same file.
Python 3.8 or newer, nothing to install. No administrator rights.

  bugout-kit            open the app (starts it if needed)
  bugout-kit --stop     turn it off
  bugout-kit --serve    run without opening a window (Ctrl+C stops it)
  bugout-kit --verify <drive>     check every file of a Bugout drive against its checksum list
  bugout-kit --copy-app <from> <to>   (used by install.sh) the app only, never data

It also uses a Bugout drive when one is plugged in, and runs from the drive itself ("Bugout Kit (Linux).sh" on it).
"""
import fcntl, glob, hashlib, json, os, re, shutil, signal, socket, subprocess, sys, tarfile, threading, time, zipfile
import errno, mimetypes, shlex, struct, uuid
import urllib.error, urllib.parse, urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

HERE = os.path.dirname(os.path.realpath(__file__))     # <root>/Mux
sys.path.insert(0, HERE)
import mapcut

VERSION = '2027.1.3'   # same number as the Windows and phone apps; Updates compares it with the newest release
ROOT = os.environ.get('BUGOUT_ROOT') or os.path.dirname(HERE)      # this copy: the install folder, or the drive
FROM_DRIVE = bool(os.environ.get('BUGOUT_FROM_DRIVE'))            # set by the launcher on the drive
PC = os.path.join(os.environ.get('XDG_DATA_HOME') or os.path.expanduser('~/.local/share'), 'bugout-kit') if FROM_DRIVE else ROOT   # where this computer's copy is, or would be
CACHE = os.path.join(os.environ.get('XDG_CACHE_HOME') or os.path.expanduser('~/.cache'), 'bugout-kit')   # what must be on this computer: who is running, programs a drive cannot run
WEB = os.path.join(HERE, 'web')
DATA = os.path.join(ROOT, 'Mux', 'data')
RUN = os.path.join(CACHE, 'drive') if FROM_DRIVE else DATA         # address, lock and messages of the copy that runs: never on a drive that goes to other computers
UPDATES = os.path.join(DATA, 'updates-linux.json' if FROM_DRIVE else 'updates.json')   # (on a drive, the Windows app keeps its own)
STORE = DATA if FROM_DRIVE else os.path.join(DATA, 'store')       # family info and lists: on a drive, the same files the Windows app uses
UA = 'BugoutMux/1.0 (offline emergency kit)'
APP_ASSET = 'BugoutMux-Linux.tar.gz'
GB = 1 << 30
# Most accurate first; the same table as drive/AI/pick.ps1: need = weights + context + overhead, in GB. The 2B is left out on purpose: it failed the safety questions.
TIERS = [('Qwen3.5-35B-A3B (best accuracy)', 'Qwen3.5-35B-A3B-Q4_K_M.gguf', 24.0, 16384, 3), ('Qwen3.5-9B (strong)', 'Qwen3.5-9B-Q4_K_M.gguf', 7.5, 16384, 3),
         ('Qwen3.5-4B (good)', 'Qwen3.5-4B-Q4_K_M.gguf', 4.2, 12288, 2)]
DOC_DIRS = ('Documents', os.path.join('Knowledge', 'Books'))
DOC_EXT = ('.pdf', '.epub', '.txt', '.md', '.html', '.htm')
TYPES = {'.html': 'text/html; charset=utf-8', '.htm': 'text/html; charset=utf-8', '.json': 'application/json; charset=utf-8', '.md': 'text/plain; charset=utf-8', '.txt': 'text/plain; charset=utf-8',
         '.js': 'text/javascript', '.mjs': 'text/javascript', '.css': 'text/css', '.svg': 'image/svg+xml', '.png': 'image/png', '.ico': 'image/x-icon', '.webmanifest': 'application/manifest+json',
         '.wasm': 'application/wasm', '.pdf': 'application/pdf', '.pbf': 'application/x-protobuf', '.woff2': 'font/woff2', '.ttf': 'font/ttf', '.otf': 'font/otf', '.jxl': 'image/jxl', '.epub': 'application/epub+zip'}


class Fail(Exception):
    """Something to tell the person, in plain words."""


# ---------------- small helpers ----------------
def P(*a): return os.path.join(ROOT, *a)


def pc_ready(): return os.path.isfile(os.path.join(PC, 'Mux', 'bugout-kit.py'))


def roots():
    """Where things can be: this computer's copy first (a faster disk), then the drive."""
    return ([PC] if pc_ready() else []) + ([S['drive']] if S['drive'] and S['drive'] != PC else [])


def place(target): return (PC if pc_ready() else None) if target == 'pc' else S['drive'] if S['drive'] != PC else None


def first(*rel):
    """The newest file that fits, in the first place that has one."""
    for r in roots():
        m = [f for f in glob.glob(os.path.join(glob.escape(r), *rel)) if os.path.isfile(f) and not f.endswith('.part')]
        if m:
            return max(m, key=num_key)
    return None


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


def free_port(first, tries=40, host='127.0.0.1'):
    for p in range(first, first + tries):
        with socket.socket() as s:
            s.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
            try:
                s.bind((host, p)); return p
            except OSError:
                pass
    raise Fail('No free port.')


def port_free(p):
    try:
        return bool(free_port(p, 1))
    except Fail:
        return False


def log(*a): print('  ', *a, flush=True)


# ---------------- the two engines ----------------
class Engine:
    """A program this app starts and stops. Its messages go to <name>.log beside the app's own."""
    def __init__(self, name): self.name, self.proc, self.port, self.what = name, None, 0, None
    def alive(self): return self.proc is not None and self.proc.poll() is None

    def start(self, args, port, what):
        self.stop()
        with open(os.path.join(RUN, self.name + '.log'), 'wb') as f:
            self.proc = subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=f, stderr=f, cwd='/', start_new_session=True)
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


kiwix, llama, guests = Engine('library'), Engine('ai'), Engine('share')
S = dict(rt=None, ready=False, lib=False, low=False, cpu=False, drop=[], drive=ROOT if FROM_DRIVE else None, trouble=None, share=None, ejecting=False)   # what runs now
engines = threading.RLock()
TOKEN = uuid.uuid4().hex


def save_pids():
    try:
        with open(os.path.join(RUN, 'servers.pid'), 'w') as f:
            f.write('\n'.join(str(e.proc.pid) for e in (kiwix, llama, guests) if e.alive()))
    except OSError:
        pass


def stop_leftovers():
    """After a crash the engines could still run: stop them, only if they are really ours."""
    try:
        pids = [int(x) for x in open(os.path.join(RUN, 'servers.pid')).read().split()]
    except (OSError, ValueError):
        return
    for pid in pids:
        try:
            cmd = open('/proc/%d/cmdline' % pid, 'rb').read().decode('utf-8', 'replace')
            if (ROOT in cmd or CACHE in cmd) and re.search('kiwix-serve|llamafile', cmd):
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
    here = [(t, f) for t, f in ((t, first('AI', 'models', t[1])) for t in TIERS) if f]
    if not here or not first('AI', 'llamafile.exe'):
        return None
    hw = hardware(); t, f = next((x for x in here if hw['budget'] >= x[0][2]), (None, None))
    if not t:
        return None   # too little memory for an AI we trust: the cards and the library
    speed = 'fast (fits entirely on the graphics card)' if hw['vram'] >= t[2] else 'moderate (split between graphics card and RAM) - answers may take 30 s to 2 min' if hw['vram'] >= 4 \
        else 'slow (CPU only) - answers may take 1 to 5 min'
    return dict(model=t[0], file=t[1], path=f, need=t[2], ctx=t[3], excerpts=t[4], speed=speed)


def stamp(f): s = os.stat(f); return (f, int(s.st_mtime), s.st_size)   # (not the file's number: exFAT gives a new one now and then)


def zims():
    """The newest copy of each book (its name without the date); on a tie, the copy on this computer."""
    best = {}
    for r in roots():
        for f in sorted(glob.glob(os.path.join(glob.escape(r), 'Knowledge', '*.zim'))):
            k, n = re.sub(r'_\d{4}-\d\d\.zim$', '', os.path.basename(f)), os.path.basename(f)
            if k not in best or n > os.path.basename(best[k]):
                best[k] = f
    return sorted(best.values())


def runnable(path):
    """A program as this computer can run it. Many drives (exFAT) cannot run programs: then a copy is kept in your cache folder."""
    try:
        os.chmod(path, 0o755)
    except OSError:
        pass
    if os.access(path, os.X_OK) and not os.statvfs(path).f_flag & os.ST_NOEXEC:
        return path
    s = os.stat(path); d = os.path.join(CACHE, 'engines'); name = os.path.basename(path); to = os.path.join(d, '%d-%d-%s' % (s.st_size, int(s.st_mtime), name))
    if not os.path.isfile(to) or os.path.getsize(to) != s.st_size:
        os.makedirs(d, exist_ok=True)
        for f in os.listdir(d):
            if f.split('-', 2)[-1].replace('.tmp', '') == name:
                os.remove(os.path.join(d, f))
        if shutil.disk_usage(d).free < s.st_size + (256 << 20):
            raise Fail('This drive cannot run programs, and this computer has no room for a copy of %s (%d MB).' % (name, s.st_size >> 20))
        log('Copying %s to this computer (the drive cannot run it)' % name); shutil.copyfile(path, to + '.tmp'); os.chmod(to + '.tmp', 0o755); os.replace(to + '.tmp', to)
    return to


def kiwix_exe(): return first('AI', 'kiwix-tools-linux', '*', 'kiwix-serve')


def refresh():
    """Start, restart or stop the library and the AI so they match what is here now. Untouched when nothing changed."""
    with engines:
        for f in S['drop'][:]:
            try:
                os.remove(f)
            except OSError:
                pass
            S['drop'].remove(f)
        S['trouble'] = None
        for part in (refresh_library, refresh_ai):
            try:
                part()
            except (Fail, OSError) as e:
                S['trouble'] = str(e); log('Problem :', e)


def guests_library(wait=8):
    """Whether the shared library runs. Just after sharing starts it needs a moment: wait for it, or the first phone finds nothing."""
    end = time.time() + wait
    while guests.alive() and guests.what != S.get('shared') and time.time() < end:
        if guests.answers('/catalog/v2/root.xml'):
            S['shared'] = guests.what; break
        time.sleep(0.2)
    return guests.alive()


def refresh_library():
    z = zims(); exe = kiwix_exe(); want = [stamp(f) for f in ([exe] + z)] if exe and z else None
    for e, on, host, port in ((kiwix, True, ['--address=127.0.0.1'], 8081), (guests, S['share'], [], 8082)):   # (no address: every network. It refuses 0.0.0.0)
        w = want if on else None
        if w != e.what or (w and not e.alive()):
            e.stop()
            if e is kiwix:
                S['lib'] = False
            if w:
                n = free_port(port, host='127.0.0.1' if host else ''); e.start([runnable(exe)] + host + ['--port=%d' % n] + z, n, w)
                log('Library : %d books%s' % (len(z), ' (for the people you share with)' if e is guests else ''))


# The AI engine keeps copies of earlier questions, up to 8 GB, about 300 MB each. None are kept now, only a few marks inside
# the current one, so the knowledge base is not read again. (Variables: an older engine just ignores them.)
os.environ.update(LLAMA_ARG_CACHE_RAM='0', LLAMA_ARG_CTX_CHECKPOINTS='4')


def refresh_ai():
    rt = None if S['low'] or os.environ.get('BUGOUT_NO_AI') else pick_ai(); exe = first('AI', 'llamafile.exe')
    want = rt and [stamp(exe), stamp(rt['path']), S['cpu']]
    if want != llama.what:
        llama.stop(); S['ready'] = False; S['rt'] = rt or (S['rt'] if S['low'] else None)
        if want:
            # Started through sh: the file is a program for several systems at once, and some set-ups would hand it to Wine.
            port = free_port(8080, 1) if port_free(8080) else free_port(8090 + 10)
            llama.start(['/bin/sh', runnable(exe), '-m', rt['path'], '--server', '--host', '127.0.0.1', '--port', str(port),
                         '-c', str(rt['ctx']), '-np', '1'] + (['-ngl', '0'] if S['cpu'] else []), port, want); log('AI      : %s - %s' % (rt['model'], rt['speed']))


def watch_ai():
    """If the AI stops by itself while loading and a graphics card is in play, try once more without the card."""
    with engines:
        if llama.proc and llama.proc.poll() is not None and llama.what:
            if not S['cpu'] and hardware()['vram']:
                S['cpu'] = True; log('AI      : did not start with the graphics card, trying without it'); refresh()
            else:
                llama.proc = None; S['ready'] = False; log('AI      : stopped; see ai.log')


# ---------------- the Bugout drive ----------------
def mounts():
    """(folder, device, type) of every disk that is open on this computer."""
    out = []
    try:
        with open('/proc/self/mounts') as f:
            for l in f:
                dev, d, fs = l.split()[:3]
                if dev.startswith('/dev/') and not re.match(r'/(boot|snap|usr|etc|var|proc|sys|dev)(/|$)|/$', d):
                    out.append((re.sub(r'\\([0-7]{3})', lambda m: chr(int(m[1], 8)), d).encode('latin-1', 'surrogateescape').decode('utf-8', 'surrogateescape'), dev, fs))
    except OSError:
        pass
    return out + [(d, '', 'folder') for d in os.environ.get('BUGOUT_DRIVES', '').split(':') if os.path.isdir(d)]   # (folders that play the part of a drive: tests)


def is_bugout(d): return any(os.path.isfile(os.path.join(d, 'Mux', f)) for f in ('bugout-mux.ps1', 'bugout-kit.py')) and (os.path.isdir(os.path.join(d, 'Knowledge')) or os.path.isdir(os.path.join(d, 'AI', 'models')))


def look_for_drive():
    """Is a Bugout drive here? True when that changed."""
    if S['ejecting']:
        return False
    if FROM_DRIVE:
        if not os.path.isdir(HERE):
            log('The drive was unplugged: closing.'); finish()
        return False
    here = [m[0] for m in mounts()]; was = S['drive']
    if was in here and is_bugout(was):
        return False
    S['drive'] = next((d for d in here if os.path.realpath(d) != os.path.realpath(ROOT) and is_bugout(d)), None)
    if S['drive'] != was:
        log('Drive   :', S['drive'] + ' plugged in' if S['drive'] else 'removed')
    return S['drive'] != was


def watch_drive():
    while True:
        time.sleep(3)
        try:
            if look_for_drive():
                refresh()
        except Exception as e:
            log('Could not look for the drive:', e)


def disks():
    """What lsblk knows about each disk that is open: its name, model, size, and whether it is a USB drive or this computer's own."""
    c = S.get('disks')
    if c and time.time() - c[0] < 5:
        return c[1]
    out = {}
    try:
        top = json.loads(subprocess.run(['lsblk', '-J', '-b', '-o', 'NAME,PATH,LABEL,MODEL,SIZE,TRAN,HOTPLUG,MOUNTPOINT'], capture_output=True, text=True, timeout=10).stdout)['blockdevices']
    except (OSError, ValueError, KeyError, subprocess.SubprocessError):
        top = []
    flat = lambda x: [x] + [z for y in x.get('children', []) for z in flat(y)]
    for d in top:
        parts = flat(d); yes = lambda v: str(v) in ('1', 'True', 'true'); system = any(re.match(r'(/|/boot.*|/home|/usr|/var|\[SWAP\])$', p.get('mountpoint') or '') for p in parts)
        for p in parts:
            out[p.get('path')] = dict(label=p.get('label') or '', model=(d.get('model') or '').strip(), diskSize=int(d.get('size') or 0), usb=d.get('tran') == 'usb' or yes(d.get('hotplug')), system=system,
                                      ventoy=any(x.get('label') == 'VTOYEFI' for x in parts), others=[x['mountpoint'] for x in parts if x.get('mountpoint') and x is not p])
    S['disks'] = (time.time(), out); return out


def disk_of(root): return disks().get(next((dev for d, dev, _ in mounts() if d == root), None)) or {}


def spare():
    """The drives plugged in: any of them can become a Bugout drive. (One your system has not opened yet is not listed.)"""
    out = []
    for d, dev, fs in mounts():
        x = disks().get(dev) or {}
        try:
            u = shutil.disk_usage(d)
        except OSError:
            continue
        if fs in ('squashfs', 'iso9660', 'udf') or d.startswith(os.path.expanduser('~') + os.sep) and dev:
            continue
        out.append(dict(root=d, label=x.get('label') or os.path.basename(d), free=u.free, total=u.total, fs='exfat' if fs == 'fuseblk' and not x else fs, usb=x.get('usb', not dev), bugout=is_bugout(d), ventoy=x.get('ventoy', False),
                        disk=None, model=x.get('model', ''), diskSize=x.get('diskSize', u.total), system=x.get('system', False), others=x.get('others', [])))
    return out


def drive_id(root):
    try:
        return '%s|%d' % (os.path.basename(root), shutil.disk_usage(root).total) if root else ''
    except OSError:
        return ''


def eject():
    """Stop what this app has open on the drive, then close the drive. Other programs are never closed: if one still uses it, it stays."""
    r = S['drive']
    if not r or r == ROOT:
        return
    S['ejecting'] = True
    try:
        uses = lambda j: j['state'] in BUSY and r in (j['root'], j['from'])
        with jlock:
            for j in jobs:
                if uses(j) and j['state'] == 'queued':
                    j['state'] = 'cancelled'
                elif uses(j):
                    J['cancel'] = True
        end = time.time() + 20
        while any(uses(j) for j in jobs) and time.time() < end:
            time.sleep(0.2)
        dev = next((x[1] for x in mounts() if x[0] == r), ''); usb = disk_of(r).get('usb'); S['drive'] = None; refresh(); os.sync()
        for c in (['udisksctl', 'unmount', '--no-user-interaction', '-b', dev], ['gio', 'mount', '-u', r], ['umount', r]):
            if dev and os.path.ismount(r) and shutil.which(c[0]):
                x = subprocess.run(c, stdin=subprocess.DEVNULL, capture_output=True, text=True, timeout=300)
                if x.returncode:
                    log('Eject   :', c[0], x.stderr.strip()[:300])
        if usb and not os.path.ismount(r) and shutil.which('udisksctl'):
            subprocess.run(['udisksctl', 'power-off', '--no-user-interaction', '-b', dev], stdin=subprocess.DEVNULL, capture_output=True, timeout=60)
    except subprocess.SubprocessError as e:
        log('Eject   :', e)
    finally:
        S['ejecting'] = False; S.pop('disks', None); look_for_drive(); refresh()


# --- making a Bugout drive, and keeping it complete ---
LIST = os.path.join('Mux', 'manifest.sha256')   # the drive's checksum list, the same file the Windows app keeps: "HASH size path", Windows slashes and line ends
listlock = threading.Lock()
NOT_CHECKED = re.compile(r'^(Vault|Documents|persistence|Mux\\data|System Volume Information|\$RECYCLE\.BIN)\\|^Mux\\manifest\.sha256$|^AI\\webui\\runtime\.json$|\.safety(-phone)?\.json$|\.tmp$|\.part$', re.I)


def read_list(root):
    try:
        with open(os.path.join(root, LIST), encoding='utf-8-sig') as f:
            return [l.rstrip('\r\n') for l in f if l.strip()]
    except OSError:
        return None


def list_line(path, name, sha=None): return '%s %d %s' % ((sha or sha256(path)).upper(), os.path.getsize(path), name)


def sync_manifest(j):
    """Check the drive must not call a new edition damage: what this job wrote is listed again. Every other line stays, so real damage still shows."""
    root = j['root']
    if j['target'] != 'drive' or not (j['new'] or j['gone'] or j['dirs']):
        return
    with listlock:
        lines = read_list(root)
        if lines is None:
            return
        rel = lambda f: os.path.relpath(f, root).replace(os.sep, '\\'); new = {rel(f): (f, s) for f, s in j['new'] if os.path.isfile(f)}
        out = {rel(f).lower() for f in j['gone']} | {n.lower() for n in new}; dirs = tuple(rel(d).rstrip('\\').lower() + '\\' for d in j['dirs'])
        name = lambda l: (l.split(' ', 2) + ['', ''])[2].lower()
        keep = [l for l in lines if name(l) not in out and not (dirs and name(l).startswith(dirs))]
        write_whole(os.path.join(root, LIST), ''.join(l + '\r\n' for l in keep + [list_line(f, n, s) for n, (f, s) in new.items()])); j['new'], j['gone'], j['dirs'] = [], [], []


def write_if_changed(path, text):
    b = text.encode('utf-8')
    try:
        with open(path, 'rb') as f:
            if f.read() == b:
                return
    except OSError:
        pass
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path + '.tmp', 'wb') as f:
        f.write(b)
    os.replace(path + '.tmp', path)


LAUNCH = ('Bugout Kit (Linux).sh', 'Install on this PC (Linux).sh')


def write_launchers(r):
    for f in ('Mux/Bugout Kit.cmd', 'Mux/Bugout Mux.cmd', 'Bugout Mux.cmd', 'Mux/Install on this PC.cmd'):   # (older names and places)
        if os.path.isfile(os.path.join(r, f)):
            os.remove(os.path.join(r, f))
    write_if_changed(os.path.join(r, 'Bugout Kit.cmd'), '@echo off\r\ntitle Bugout Kit - keep this window open\r\npowershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Mux\\bugout-mux.ps1" %*\r\nif errorlevel 1 pause\r\n')
    write_if_changed(os.path.join(r, 'Install on this PC.cmd'), '@echo off\r\nrem Install Bugout Kit on this PC (Companion, Pocket or Full copy). No admin rights needed.\r\npowershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0Mux\\install-bugout.ps1" %*\r\n')
    for n, f in zip(LAUNCH, ('drive.sh', 'install.sh')):
        with open(os.path.join(r, 'Mux', 'linux', f), encoding='utf-8') as x:
            write_if_changed(os.path.join(r, n), x.read())


def config(root=None): return read_json(os.path.join(root, 'Mux', 'mux.config.json') if root else os.path.join(HERE, 'mux.config.json')) or {}


def prepare_drive(j):
    """The app, its launchers and empty folders. Nothing else on the drive is touched."""
    r = j['file'] = j['root']; copy_app(ROOT, r)
    for d in ('AI/models', 'AI/webui', 'Knowledge', 'Documents'):
        os.makedirs(os.path.join(r, d), exist_ok=True)
    write_launchers(r); complete_drive(j, r); S.pop('disks', None)


def complete_drive(j, r):
    """Folder notes, launchers and phone notes: the files the Windows app puts on a drive, with this drive's details.
    Only files the app wrote itself and nobody changed since are written again (Mux/data/made-by-app.json); missing ones are added."""
    j['file'] = 'finishing the drive'; c = config(r); mine = config(); title = c.get('title') or j['x'].get('title') or mine.get('title') or 'Bugout Disk'; emg = c.get('emergency') or mine.get('emergency') or '911'
    if not c:
        write_if_changed(os.path.join(r, 'Mux', 'mux.config.json'), json.dumps(dict(title=title, emergency=emg, country=mine.get('country')), indent=2))
    months = 'January February March April May June July August September October November December'.split(); now = time.localtime()
    v = {'{{TITLE}}': title, '{{VAULT}}': vault_name(title), '{{LABEL}}': disk_of(r).get('label') or os.path.basename(r), '{{DRIVE_DESC}}': '%d GB drive' % round(shutil.disk_usage(r).total / GB), '{{EMERGENCY}}': emg,
         '{{MAP_REGION}}': 'your region', '{{BUILT}}': '%s %d' % (months[now.tm_mon - 1], now.tm_year)}
    f = os.path.join(r, 'Mux', 'data', 'made-by-app.json'); rec = read_json(f) or {}; tpl = os.path.join(r, 'Mux', 'template', 'drive')
    for src in sorted(tree(tpl)):
        rel = os.path.relpath(src, tpl); key = rel.replace(os.sep, '\\'); dest = os.path.join(r, rel)
        with open(src, 'rb') as x:
            b = x.read()
        if os.path.isfile(dest):
            with open(dest, 'rb') as x:
                old = x.read()
            if not (rec.get(key, '').lower() == hashlib.sha256(old).hexdigest() or (rel == os.path.join('AI', 'webui', 'kb.md') and b'{{LABEL}}' in old)):
                continue   # yours, or changed by you
        if rel.endswith(('.md', '.txt', '.html', '.json', '.ps1', '.cmd', '.sh')):
            s = b.decode('utf-8-sig')
            for k, x in v.items():
                s = s.replace(k, x)
            b = (s.replace('\r\n', '\n') if rel.endswith('.sh') else s).replace('Vault\\Bugout-Vault.kdbx', 'Vault\\%s.kdbx' % v['{{VAULT}}']).encode('utf-8')
        if not os.path.isfile(dest) or old != b:
            os.makedirs(os.path.dirname(dest), exist_ok=True)
            with open(dest + '.tmp', 'wb') as x:
                x.write(b)
            os.replace(dest + '.tmp', dest)
        rec[key] = hashlib.sha256(b).hexdigest().upper()
    kb = os.path.join(r, 'AI', 'webui', 'kb.md')
    if os.path.isfile(kb):
        copy_plain(kb, os.path.join(r, 'AI', 'phone', 'Ask-Bugout-knowledge.txt'))
    write_whole(f, json.dumps(rec, indent=1))


OURS = re.compile(r'^(Mux\\(?!mesh\\|meshcore\\|data\\)|AI\\(pick\.ps1|webui\\kb\.md|phone\\Ask-Bugout-knowledge\.txt)$|Bugout (Kit|Mux)\.cmd$|Install on this PC\.cmd$|(Bugout Kit|Install on this PC) \(Linux\)\.sh$)', re.I)


def update_drive_files(j, r):
    """After a new version of the app was copied to the drive."""
    write_launchers(r); complete_drive(j, r); lines = read_list(r)
    if lines is None:
        return
    j['file'] = 'updating the checksum list'; out = []
    for l in lines:
        n = (l.split(' ', 2) + ['', ''])[2]; f = os.path.join(r, n.replace('\\', os.sep))
        if not OURS.match(n) or (n != 'Bugout Mux.cmd' and not os.path.isfile(f)):
            out.append(l)
        elif os.path.isfile(f):
            out.append(list_line(f, n))
    with listlock:
        write_whole(os.path.join(r, LIST), ''.join(l + '\r\n' for l in out))


def verify(root):
    """Check the drive, in a terminal: every listed file is there, has its size and (full check) its checksum."""
    es = spanish(); t = lambda en, sp: sp if es else en; lines = read_list(root); print('\n  ' + t('CHECK THE BUGOUT DRIVE', 'REVISAR EL DISCO BUGOUT') + '\n')
    if not lines:
        print(t('  This drive has no checksum list (Mux/manifest.sha256).', '  Este disco no tiene lista de comprobación (Mux/manifest.sha256).')); return 1
    rows = [(h, int(s), n) for h, s, n in (l.split(' ', 2) for l in lines) if not NOT_CHECKED.search(n)]; total = sum(x[1] for x in rows)
    print(t('  %d files, %.1f GB.\n   1  Quick check: every file is there with the right size (seconds)\n   2  Full check: read every byte and compare checksums (about %d minutes)',
            '  %d archivos, %.1f GB.\n   1  Revisión rápida: cada archivo está y tiene su tamaño (segundos)\n   2  Revisión completa: lee cada byte y compara (unos %d minutos)') % (len(rows), total / GB, max(1, total / 150e6 / 60)))
    full = '--full' in sys.argv or ('--quick' not in sys.argv and input(t('  Choose 1 or 2: ', '  Elija 1 o 2: ')).strip() == '2'); bad, done = [], 0
    for h, s, n in rows:
        f = os.path.join(root, n.replace('\\', os.sep))
        try:
            if os.path.getsize(f) != s:
                bad.append(n + t('  (size changed)', '  (cambió de tamaño)'))
            elif full:
                print('\r  %3d%%  %-60.60s' % (100 * done // max(total, 1), n), end='', flush=True); done += s
                if sha256(f).upper() != h.upper():
                    bad.append(n + t('  (damaged or changed)', '  (dañado o cambiado)'))
        except OSError as e:
            bad.append(n + (t('  (missing)', '  (falta)') if e.errno == errno.ENOENT else t('  (cannot be read)', '  (no se puede leer)')))
    print('\n' + (t('  PROBLEMS (%d):\n', '  PROBLEMAS (%d):\n') % len(bad) + '\n'.join('    ' + b for b in bad[:60]) + t('\n\n  Copy those files again from another copy, or remove and add them in Storage. Many damaged files: the drive or its cable may be failing.',
          '\n\n  Copie esos archivos otra vez desde otra copia, o quítelos y agréguelos en Espacio. Muchos archivos dañados: el disco o su cable pueden estar fallando.') if bad else t('  ALL GOOD: %d files checked.', '  TODO BIEN: %d archivos revisados.') % len(rows)))
    return 1 if bad else 0


# ---------------- windows of other programs: a terminal, the vault ----------------
def spanish(): return str(config().get('lang') or os.environ.get('LANG') or '').lower().startswith('es')


def spawn(args, **env): subprocess.Popen(args, stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True, cwd='/', env=dict(os.environ, **env))


def terminal():
    """The start of a command that opens a terminal window and runs what follows, or nothing."""
    for n, a in (('ptyxis', ['--']), ('gnome-terminal', ['--']), ('kgx', ['--']), ('konsole', ['-e']), ('xfce4-terminal', ['-x']), ('mate-terminal', ['-x']), ('tilix', ['-e']), ('cosmic-term', ['--']), ('alacritty', ['-e']), ('kitty', []), ('foot', []),
                 ('x-terminal-emulator', ['-e']), ('xterm', ['-e'])):
        if shutil.which(n):
            return [n] + a
    return None


def in_terminal(name, script):
    """Run a small script in a terminal window. It is a file of its own, so no terminal has to understand quotes."""
    f = os.path.join(CACHE, name + '.sh'); os.makedirs(CACHE, exist_ok=True)
    with open(f, 'w', encoding='utf-8') as x:
        x.write('#!/bin/sh\n' + script + '\nprintf "\\n  %s " "' + ('Presione Enter para cerrar.' if spanish() else 'Press Enter to close.') + '"; read x\n')
    os.chmod(f, 0o700); spawn(terminal() + ['sh', f])


def keepass(cli=False):
    """How to start KeePassXC (or its command-line half): the one of your system, a Flatpak, or the copy Bugout Kit downloaded."""
    c = S.get('kp')
    if not c or time.time() - c[0] > 20:
        k = None
        if shutil.which('keepassxc'):
            k = (['keepassxc'], ['keepassxc-cli'])
        elif shutil.which('flatpak') and subprocess.run(['flatpak', 'info', 'org.keepassxc.KeePassXC'], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL).returncode == 0:
            k = (['flatpak', 'run', 'org.keepassxc.KeePassXC'], ['flatpak', 'run', '--command=keepassxc-cli', 'org.keepassxc.KeePassXC'])
        elif first('Tools', 'Linux', 'KeePassXC-*-x86_64.AppImage'):
            k = 'appimage'
        c = S['kp'] = (time.time(), k)
    if c[1] != 'appimage':
        return c[1] and c[1][cli]
    f = first('Tools', 'Linux', 'KeePassXC-*-x86_64.AppImage'); return f and [f] + (['cli'] if cli else [])


def start_keepass(args):
    k = keepass()
    if k:
        spawn(([runnable(k[0])] if k[0].endswith('.AppImage') else k) + args, APPIMAGE_EXTRACT_AND_RUN='1')   # (works where the system has no FUSE 2)


def vault_db():
    for r in ([S['drive']] if S['drive'] else []) + roots():
        f = sorted(glob.glob(os.path.join(glob.escape(r), 'Vault', '*.kdbx')))
        if f:
            return f[0]
    return None


def vault_name(title):
    n = (re.sub(r'[^\w\-]', '', re.sub(r"'s Bugout Disk$", '', title or '', flags=re.I)) + '-Vault').lstrip('-'); return 'Bugout-Vault' if n in ('Vault', 'BugoutDisk-Vault', 'BugoutKit-Vault') else n


def vault_target(): return os.path.join(S['drive'] or (PC if pc_ready() else ROOT), 'Vault', vault_name((S['drive'] and config(S['drive']).get('title')) or config().get('title')) + '.kdbx')


def new_vault():
    """The password is typed into KeePassXC's own program, in a terminal window: it never passes through this app. A vault that exists is never written over."""
    db = vault_db(); k = keepass(True)
    if db or not k:
        return start_keepass([db] if db else [])
    to = vault_target(); os.makedirs(os.path.dirname(to), exist_ok=True)
    if not terminal():
        return start_keepass([])   # (the page then says where to save it)
    if k[0].endswith('.AppImage'):
        k = ['env', 'APPIMAGE_EXTRACT_AND_RUN=1', runnable(k[0])] + k[1:]
    say = ('CREAR SU BÓVEDA BUGOUT', 'Elija una contraseña maestra: una frase larga que recuerde (por ejemplo cuatro palabras al azar).', 'Escríbala dos veces abajo. No se ve nada mientras escribe: es normal.',
           'Escríbala también en un papel y guárdelo en casa: si la pierde, la bóveda NO se puede abrir.', 'Bóveda creada. KeePassXC se abre ahora: ábrala con la misma contraseña y agregue sus datos.', 'No se creó. Cierre esta ventana e intente otra vez.') if spanish() else \
          ('CREATE YOUR BUGOUT VAULT', 'Choose a master password: a long phrase you will remember (for example four random words).', 'Type it twice below. Nothing shows while you type: that is normal.',
           'Also write it on paper and keep it at home: if it is lost, the vault can NOT be opened.', 'Vault created. KeePassXC opens now: unlock it with the same password and add your things.', 'Not created. Close this window and try again.')
    in_terminal('vault', 'printf "\\n  %%s\\n\\n" %s\nprintf "  %%s\\n" %s\necho\nif %s db-create --set-password %s && [ -s %s ]; then printf "\\n  %%s\\n" %s; else printf "\\n  %%s\\n" %s; fi' % (
        shlex.quote(say[0]), ' '.join(map(shlex.quote, say[1:4])), ' '.join(map(shlex.quote, k)), shlex.quote(to), shlex.quote(to), shlex.quote(say[4]), shlex.quote(say[5])))

    def then_open():
        for _ in range(900):
            time.sleep(1)
            if os.path.isfile(to) and os.path.getsize(to):
                time.sleep(1); return start_keepass([to])
    threading.Thread(target=then_open, daemon=True).start()


# ---------------- sharing on the Wi-Fi, and nearby chat ----------------
GUEST_FILES = ('index.html', 'cards.json', 'cards-es.json', 'emergency.json', 'vendor/qrcode.js')
chatlock = threading.Lock(); CHAT = dict(msgs=[], next=1, last={})


def load_chat():
    m = read_json(os.path.join(DATA, 'chat.json')) or []; m = [x for x in (m if isinstance(m, list) else [m]) if isinstance(x, dict) and 'id' in x]
    CHAT.update(msgs=m[-300:], next=m[-1]['id'] + 1 if m else 1)


def chat(post, since, body, who):
    """Short messages for everyone on this Wi-Fi while sharing is on. The last 300 are kept, in Mux/data/chat.json."""
    if not post:
        n = int(since) if re.match(r'^\d{1,12}$', since or '') else 0
        with chatlock:
            return dict(msgs=[m for m in CHAT['msgs'] if m['id'] > n], next=CHAT['next'])
    try:
        m = json.loads(body); text = str(m.get('text') or '').replace('\r', '').strip()[:500]; name = re.sub(r'[\r\n\t]', ' ', str(m.get('name') or '')).strip()[:24] or '?'
    except (ValueError, AttributeError):
        text = ''
    if not text:
        return dict(ok=False)
    with chatlock:
        now = int(time.time() * 1000)
        if now - CHAT['last'].get(who, 0) < 800:
            return dict(ok=False, slow=True)
        CHAT['last'][who] = now; CHAT['msgs'].append(dict(id=CHAT['next'], name=name, text=text, t=now)); CHAT['next'] += 1; del CHAT['msgs'][:-300]
        try:
            write_whole(os.path.join(DATA, 'chat.json'), json.dumps(CHAT['msgs'], ensure_ascii=False))
        except OSError:
            pass
    return dict(ok=True)


def my_address():
    """This computer's address on the Wi-Fi (or cable). Works with no internet, also when this computer makes the hotspot."""
    best = []
    route = ''
    try:
        with open('/proc/net/route') as f:
            route = next((l.split()[0] for l in f if l.split()[1:2] == ['00000000']), '')
    except OSError:
        pass
    with socket.socket(socket.AF_INET, socket.SOCK_DGRAM) as s:
        for _, n in socket.if_nameindex():
            if re.match(r'lo$|docker|veth|br-|virbr|tun|tap|wg|tailscale|zt', n):
                continue
            try:
                ip = socket.inet_ntoa(fcntl.ioctl(s.fileno(), 0x8915, struct.pack('256s', n[:15].encode()))[20:24])
            except OSError:
                continue
            best.append((os.path.isdir('/sys/class/net/%s/wireless' % n), n == route, ip))
    return max(best)[2] if best else None


def wifi_name():
    for c in (['nmcli', '-t', '-f', 'active,ssid', 'dev', 'wifi', 'list', '--rescan', 'no'], ['iwgetid', '-r']):
        if shutil.which(c[0]):
            try:
                o = subprocess.run(c, capture_output=True, text=True, timeout=5, env=dict(os.environ, LC_ALL='C')).stdout
            except (OSError, subprocess.SubprocessError):
                continue
            o = next((l[4:] for l in o.splitlines() if l.startswith('yes:')), '') if c[0] == 'nmcli' else o.strip()
            if o:
                return re.sub(r'\\(.)', r'\1', o)
    return None


def share(on):
    """Phones on the same Wi-Fi read the cards and the library and chat, in their browser. They reach nothing else."""
    if on and not S['share']:
        ip = my_address()
        if not ip:
            return
        port = free_port(8085, host=''); s = GuestServer(('', port), Guest)
        threading.Thread(target=s.serve_forever, daemon=True).start(); S['share'] = dict(server=s, url='http://%s:%d/' % (ip, port), ssid=wifi_name()); log('Sharing :', S['share']['url']); refresh()
    elif not on and S['share']:
        s = S['share']['server']; S['share'] = None; s.shutdown(); s.server_close(); refresh(); log('Sharing : off')


# ---------------- the pack list ----------------
def for_linux(doc):
    """What this version can handle, out of the list every version of the app shares. The AI program is one file for all systems;
    a drive gets the library program for Windows and for Linux. Phone, radio and boot packs are left out (a drive keeps those it has)."""
    packs = []
    for p in doc['packs']:
        if p['id'] == 'engine-ai-win':
            p = dict(p, name={'en': 'AI engine', 'es': 'Motor de IA'})
        elif p['id'] == 'engine-lib-win':
            p = dict(p, places=['drive'])
        elif p['id'] in ('engine-lib-linux', 'tool-keepassxc'):
            p = dict(p, places=['pc', 'drive'])
        elif p['cat'] not in ('ai', 'library', 'maps', 'tools'):
            continue
        packs.append(p)
    return dict(doc, packs=packs)


def allowed(p, target): return target in p.get('places', ('pc', 'drive')) and not p.get('needs')


def entries(p, root):
    """The files of a pack for that place: this computer does not need the Windows programs."""
    return [e for e in p['files'] if root != PC or not e['path'].startswith('Tools/Windows/')]


def read_catalog():
    raw = read_json(os.path.join(WEB, 'catalog.json')); new = read_json(os.path.join(DATA, 'catalog.json'))
    if new and new.get('packs') and str(new.get('version')) > str(raw.get('version')) and ver(new.get('app')) <= ver(VERSION):
        raw = new
    S['raw'], S['cat'] = raw, for_linux(raw); S['packs'] = {p['id']: p for p in S['cat']['packs']}


def matched(match, root):
    for alt in match.split('|'):
        m = [f for f in sorted(glob.glob(os.path.join(glob.escape(root), alt))) if os.path.isfile(f) and not f.endswith('.part')]
        if m:
            return m
    return []


def whole_dir(e): return bool((e.get('unzip') or e.get('untar')) and not e.get('keep'))


def tree(d): return [os.path.join(a, f) for a, _, fs in os.walk(d) for f in fs]


def pack_files(p, root):
    out = []
    for e in entries(p, root):
        m = matched(e['match'], root)
        out.append(tree(os.path.join(root, e['path'])) if m and whole_dir(e) else m)
    return out


def pack_state(p, root, maps=None):
    no = dict(have='no', bytes=0, names=[])
    if not root or (p['cat'] == 'maps' and (os.path.basename(p['files'][0]['path']) not in maps if maps is not None else not os.path.isfile(os.path.join(root, p['files'][0]['path'])))):
        return no   # a country's place list is shared by its states: it never makes a state look half here
    n, size, names = 0, 0, []; es = entries(p, root)
    for e, m in zip(es, pack_files(p, root)):
        want = len(e['src']['parts']) if e['src']['type'] == 'parts' else 1
        n += len(m) >= want or bool(e.get('optional')); names += [os.path.basename(f) for f in m]
        for f in m:
            try:
                size += os.path.getsize(f)
            except OSError:
                pass   # just removed, or the drive was pulled out
    return dict(have='yes' if n == len(es) and names else 'partial' if names else 'no', bytes=size, names=names)


def map_files(root):
    try:
        return {f for f in os.listdir(os.path.join(root or '-', 'Maps')) if f.endswith('.pmtiles')}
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
    if t == 'listing':
        h = latest(s['page'], s['re'])
        if not h:
            raise Fail('No download link found on ' + s['page'])
        u = h if re.match('https?://', h) else s['base'].rstrip('/') + '/' + h.lstrip('/'); n = u.rsplit('/', 1)[-1]
        return [dict(url=u, name=n, sha=try_sha(u + s['sha'], n) if s.get('sha') else None, size=size_of(u))]
    raise Fail('This version cannot download "%s" yet: update Bugout Kit.' % t)


def dest_of(root, e, it): return os.path.join(root, e['path'] + it['name'] if e['path'].endswith('/') else e['path'].replace('{p}', it.get('part', '')))


def need_space(root, n):
    free = shutil.disk_usage(root).free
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
            if e.errno in (errno.EFBIG, errno.EIO, errno.EROFS, errno.EACCES, errno.ENOENT, errno.ENODEV):
                raise   # the disk, not the internet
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


def unpack(root, arc, e):
    d = os.path.join(root, e['path'].rstrip('/')); tmp = d + '.unpack'; shutil.rmtree(tmp, ignore_errors=True); os.makedirs(tmp)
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
            for f in matched(e['match'], root):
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
def sources(root): return read_json(os.path.join(root, 'Mux', 'data', 'sources.json'), {})


def save_source(root, key, it):
    h = sources(root); h[key] = dict(name=it['name'], sha=it.get('sha'), size=it.get('size'), date=it.get('date') or time.strftime('%Y-%m-%d'))
    write_whole(os.path.join(root, 'Mux', 'data', 'sources.json'), json.dumps(h, indent=1))


def stale(root, e):
    if e['src']['type'] == 'parts':
        return dict(state='current')   # a fixed book
    try:
        its = resolve(e)
    except (Fail, OSError, ValueError, KeyError) as x:
        return dict(state='current') if e.get('optional') else dict(state='error', msg=str(x))
    it, rec, have = its[0], sources(root).get(e['match']) or {}, matched(e['match'], root)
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


def pack_update(p, root):
    r = dict(state='current', to=[], size=0, msg=''); frm = []
    for e in entries(p, root):
        stop_check(); s = stale(root, e)
        if s['state'] == 'error':
            r['msg'] = s['msg']; r['state'] = 'error' if r['state'] == 'current' else r['state']
        elif s['state'] == 'new':
            r['state'] = 'new'; r['to'].append(s['to']); r['size'] += s['size'] or 0; frm += [s['from']] if s['from'] else []
        elif s['state'] == 'unknown' and r['state'] in ('current', 'error'):
            r['state'] = 'unknown'; r['to'].append(s['to']); r['size'] += s['size'] or 0
    return dict(r, to=', '.join(r['to']), **{'from': ', '.join(frm)})


def save_updates(checked=None):
    write_whole(UPDATES, json.dumps(dict(checked=checked or (read_json(UPDATES) or {}).get('checked'), items=updates)))


def load_updates():
    updates.update((read_json(UPDATES) or {}).get('items') or {})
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
        u['_app'] = dict(gh_asset(a), state='new' if ver(v) > max(ver(x) for x in (VERSION, app_version(place('pc')), app_version(place('drive')))) else 'current', to=v) if a and re.match(r'^\d+(\.\d+)+$', v) else dict(state='none')
    except (Fail, OSError, ValueError, KeyError) as e:
        u['_app'] = dict(state='none' if getattr(e, 'code', 0) == 404 else 'error', msg=str(e))
    here = [(p, t, r) for t, r in (('pc', place('pc')), ('drive', place('drive'))) if r for m in [map_files(r)] for p in S['cat']['packs'] if pack_state(p, r, m)['have'] != 'no']
    j['total'] = len(here); u['_drive'] = drive_id(place('drive'))
    for n, (p, t, r) in enumerate(here):
        stop_check(); j['file'] = '%s (%s)' % (p['id'], t); u['%s@%s' % (p['id'], t)] = pack_update(p, r); j['done'] = n + 1
    try:
        nxt = json.loads(txt(raw['catalogUrl'])); newer = str(nxt['version']) > str(raw['version'])
        u['_catalog'] = dict(state=('new' if ver(nxt.get('app')) <= ver(VERSION) else 'needsapp') if newer else 'current', to=nxt['version'], app=nxt.get('app'), **{'from': raw['version']})
        nxt = nxt if newer else None
    except (OSError, ValueError, KeyError) as e:
        u['_catalog'] = dict(state='none' if getattr(e, 'code', 0) == 404 else 'error', msg=str(e))
    seen = [x for k, x in u.items() if k != '_drive']
    if all(x['state'] == 'error' for x in seen):
        raise Fail('Nothing could be checked: ' + seen[0]['msg'])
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
        copy_app(src, j['root'])
        if j['target'] == 'drive':
            update_drive_files(j, j['root'])
    finally:
        shutil.rmtree(x, ignore_errors=True)
        if os.path.exists(arc):
            os.remove(arc)


SKIP = ('data', 'mesh', 'meshcore', '__pycache__', 'install.json', 'manifest.sha256', 'mux.config.json')   # in Mux: a copy's own data, settings and big extras


def copy_plain(src, to):
    """Copy a file whole or not at all. (No permissions: many drives refuse them.)"""
    os.makedirs(os.path.dirname(to), exist_ok=True); shutil.copyfile(src, to + '.new'); os.replace(to + '.new', to)


def copy_app(src, root, pc=None):
    """The app from one copy to another, never its data or settings. Every copy has the Windows part too, so a drive made here works on both."""
    top = os.path.join(src, 'Mux'); pc = root == PC if pc is None else pc
    for d, dirs, files in os.walk(top):
        if d == top:
            dirs[:] = [x for x in dirs if x not in SKIP]; files = [x for x in files if x not in SKIP]
        for f in files:
            if not f.endswith(('.new', '.pyc', '.tmp')):
                copy_plain(os.path.join(d, f), os.path.join(root, os.path.relpath(os.path.join(d, f), src)))
    for f in ('AI/pick.ps1', 'AI/webui/kb.md'):
        s = next((x for x in (os.path.join(top, 'template', 'drive', f), os.path.join(src, f)) if os.path.isfile(x)), None)
        if s:
            copy_plain(s, os.path.join(root, f))
    for f in ('install.sh', 'uninstall.sh', 'READ ME.txt') if pc else ():
        copy_plain(os.path.join(top, 'linux', f), os.path.join(root, f))


def do_install(j):
    """Running from a drive, and something is wanted on this computer: put the app here first (what "Install on this PC (Linux).sh" does)."""
    j['file'] = 'Bugout Kit'; copy_app(ROOT, PC); r = subprocess.run(['sh', os.path.join(PC, 'install.sh'), '--no-open'], capture_output=True, text=True)
    if r.returncode:
        raise Fail('Could not install the app on this computer: ' + (r.stderr or r.stdout).strip()[-300:])


def do_pack(j, p):
    plan, skipped, upd, root = [], [], j['kind'] == 'update', j['root']
    for e in entries(p, root):
        name = os.path.basename(e['path'].rstrip('/'))
        if upd:
            s = stale(root, e)
            if s['state'] == 'new' or (s['state'] == 'unknown' and j['x'].get('force')):
                plan += [(e, it, True) for it in s['items']]
            elif s['state'] == 'error':
                skipped.append(name)
            continue
        if e['src']['type'] != 'parts' and matched(e['match'], root):
            continue   # this part is already here
        try:
            plan += [(e, it, False) for it in resolve(e)]
        except (Fail, OSError) as x:
            if not e.get('optional'):
                raise x if isinstance(x, Fail) else Fail('Could not reach the download page: %s. Check the internet connection, then try again.' % (getattr(x, 'reason', None) or x))
            skipped.append(name)
    known = sum(it['size'] or 0 for _, it, _ in plan); j['total'] = known or j['total']
    part = lambda e, it: os.path.getsize(dest_of(root, e, it) + '.part') if not it.get('cut') and not e.get('unzip') and not e.get('untar') and os.path.exists(dest_of(root, e, it) + '.part') else 0
    need_space(root, j['total'] - sum(part(e, it) for e, it, _ in plan)); base = 0
    for e, it, replace in plan:
        stop_check(); j['file'] = it['name']; dest = dest_of(root, e, it)
        if it.get('cut'):
            cut_map(j, it, dest, base); j['new'].append((dest, None))
        elif e.get('unzip') or e.get('untar'):
            arc = os.path.join(root, 'Mux', 'data', 'dl', it['name'])
            if not os.path.exists(arc):
                fetch(j, it['url'], arc, it['sha'], base)
            old = matched(e['match'], root) if e.get('keep') else []; unpack(root, arc, e); dest = None
            j['gone'] += old; j['new'] += [(f, None) for f in (matched(e['match'], root) if e.get('keep') else tree(os.path.join(root, e['path'])))]
            j['dirs'] += [] if e.get('keep') else [os.path.join(root, e['path'])]
        elif replace or not os.path.exists(dest):
            fetch(j, it['url'], dest, it['sha'], base); j['new'].append((dest, it['sha']))
            if replace and os.path.exists(dest + '.safety.json'):
                os.remove(dest + '.safety.json')   # a new model takes the safety test again
        if dest and e['path'].endswith('/'):
            drop_older(j, e, it['name'])
        save_source(root, e['match'], it); base += it['size'] or (os.path.getsize(dest) if dest else 0); j['done'] = base
    j['total'] = max(j['total'], j['done'])
    if skipped:
        j['msg'] = ('Could not check, skipped: ' if upd else 'Not available yet, skipped: ') + ', '.join(skipped)
    elif upd:
        updates['%s@%s' % (p['id'], j['target'])] = dict(state='current'); save_updates()


def drop_older(j, e, keep):
    """The older edition of a book goes once the new one is here."""
    if e['path'].endswith('/') and not e.get('unzip') and not e.get('untar'):
        old = [f for f in matched(e['match'], j['root']) if os.path.basename(f) != keep]; S['drop'] += old; j['gone'] += old


def do_copy(j, p):
    """From this computer to the drive, or back: no internet needed. A stop leaves nothing half made."""
    frm, to = j['from'], j['root']; items = []
    for e in entries(p, to):
        m = matched(e['match'], frm); items += [(e, f) for f in (tree(os.path.join(frm, e['path'])) if m and whole_dir(e) else m) if not f.endswith('.part')]
    size = {f: os.path.getsize(f) for _, f in items}; j['total'] = sum(size.values()); rec = sources(frm); base = 0
    dest = lambda f: os.path.join(to, os.path.relpath(f, frm)); same = lambda f: os.path.isfile(dest(f)) and os.path.getsize(dest(f)) == size[f]
    need_space(to, sum(size[f] for _, f in items if not same(f)))
    for e, f in items:
        d = dest(f); j['file'] = os.path.basename(f); r = rec.get(e['match'])
        if not same(f):
            copy_big(j, f, d, base); j['new'].append((d, r.get('sha') if r and r.get('name') == os.path.basename(f) and r.get('size') == size[f] else None))
        for x in ('.safety.json', '.safety-phone.json'):   # its safety-test results travel with it
            if os.path.isfile(f + x):
                copy_plain(f + x, d + x)
        if r:
            save_source(to, e['match'], r)
        drop_older(j, e, os.path.basename(f)); base += size[f]; j['done'] = base


def copy_big(j, src, dest, base):
    os.makedirs(os.path.dirname(dest), exist_ok=True); part = dest + '.part'; n = 0
    try:
        with open(src, 'rb') as a, open(part, 'wb') as b:
            for c in iter(lambda: a.read(4 << 20), b''):
                stop_check(); b.write(c); n += len(c); j['done'] = base + n
            b.flush(); os.fsync(b.fileno())
        if n != os.path.getsize(src):
            raise Fail('The copy of %s came out the wrong size: try again.' % os.path.basename(src))
        os.replace(part, dest)
    except BaseException:
        if os.path.exists(part):
            os.remove(part)
        raise


def in_words(e, j):
    n = e.errno if isinstance(e, OSError) else None
    if j['target'] == 'drive' and n and not (os.path.isdir(j['root']) and os.path.isdir(os.path.join(j['root'], 'Mux'))) and j['kind'] != 'prepare':
        return 'The drive was unplugged. Plug it in and try again: downloads go on from where they stopped.'
    if n in (errno.ENOSPC, errno.EDQUOT):
        return 'The disk is full. Free some space, then try again.'
    if n == errno.EFBIG:
        return 'This drive is formatted as FAT32, which cannot hold a file over 4 GB. Format it as exFAT (that erases it), or choose smaller packs.'
    if n in (errno.EROFS, errno.EACCES, errno.EPERM):
        return 'This computer may only read %s, not write to it. If it is a drive last used on Windows, plug it in there and eject it properly, then try again.' % j['root']
    return str(e) or type(e).__name__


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
            elif j['target'] == 'drive' and j['kind'] != 'prepare' and j['root'] != place('drive'):
                raise Fail('The drive is not plugged in.')
            elif j['kind'] == 'appupdate':
                do_app(j)
            elif j['kind'] == 'appcopy':
                j['file'] = 'Bugout Kit'; copy_app(j['from'], j['root'])
                if j['target'] == 'drive':
                    update_drive_files(j, j['root'])
            elif j['kind'] == 'install':
                do_install(j)
            elif j['kind'] == 'prepare':
                prepare_drive(j)
            elif j['kind'] == 'extras':
                complete_drive(j, j['root'])
            elif j['kind'] == 'copy':
                do_copy(j, S['packs'][j['pack']])
            else:
                do_pack(j, S['packs'][j['pack']])
            sync_manifest(j); j.update(state='done', done=j['total'], file='')
        except BaseException as e:
            github.clear()
            try:
                sync_manifest(j)   # (what did finish)
            except OSError:
                pass
            if isinstance(e, Cancelled) or J['cancel']:
                with jlock:
                    j.update(state='cancelled', msg='')
                    for x in jobs:
                        if x['state'] == 'queued':
                            x['state'] = 'cancelled'
                    J['cancel'] = False
            else:
                j.update(state='error', msg=in_words(e, j))
        try:
            look_for_drive(); refresh()
        except Exception as e:
            log('Could not restart the library or AI:', e)


def add_job(kind, pack, total, target='pc', frm=None, **x):
    with jlock:
        for j in jobs[:]:
            if j['pack'] == pack and j['target'] == target and j['state'] in BUSY:
                if kind != 'extras' or j['state'] != 'queued':
                    return False
                jobs.remove(j)   # finishing the drive always moves to the end
        J['n'] += 1; jobs.append(dict(id=J['n'], pack=pack, target=target, kind=kind, state='queued', done=0, total=total, file='', msg='', ver=x.get('to'), how=None, x=x,
                                      root=x.get('root') or (PC if target == 'pc' else place('drive')), new=[], gone=[], dirs=[], **{'from': frm}))
    wake.set(); return True


def forget_finished():
    with jlock:
        jobs[:] = [j for j in jobs if j['state'] in BUSY]


def jobs_json():
    with jlock:
        return [{k: j[k] for k in ('id', 'pack', 'target', 'kind', 'state', 'done', 'total', 'file', 'msg', 'ver', 'how')} for j in jobs]


def remove_pack(p, root):
    files = [f for m in pack_files(p, root) for f in m]
    if p['cat'] == 'maps':   # the country's place list stays while another map of that country is here
        mine = os.path.basename(p['files'][0]['path']); cc = mine[:2]
        if any(f != mine and re.match(cc + r'(-|\.)', f) for f in map_files(root)):
            files = [f for f in files if os.sep + 'places' + os.sep not in f]
    for f in files:
        for x in (f, f + '.safety.json', f + '.safety-phone.json'):
            if os.path.exists(x):
                os.remove(x)
    for e in entries(p, root):
        if whole_dir(e):
            shutil.rmtree(os.path.join(root, e['path']), ignore_errors=True)
    sync_manifest(dict(target='drive' if root != PC else 'pc', root=root, new=[], gone=files, dirs=[]))   # what you removed is not "missing"


def apply_plan(want):
    """want: { packId: { pc: true/false, drive: true/false } }. Removes what is no longer wanted, queues the rest, engines first."""
    forget_finished(); removed, queued, where = [], 0, dict(pc=PC, drive=place('drive')); packs = S['packs']
    for i, w in want.items():
        for t, root in where.items():
            if i in packs and w and w.get(t) is False and root and pack_state(packs[i], root)['have'] != 'no':
                remove_pack(packs[i], root); k = '%s@%s' % (i, t); removed.append(k); updates.pop(k, None)
    if removed:
        refresh()
    for t, root in where.items():
        if not root:
            continue
        other = where['drive' if t == 'pc' else 'pc']; asked = lambda i: (want.get(i) or {}).get(t); maps = map_files(root)
        state = {i: pack_state(p, root, maps) for i, p in packs.items()}
        keep = [i for i in packs if (asked(i) if asked(i) is not None else state[i]['have'] != 'no')]
        todo = [i for i in packs if asked(i) and allowed(packs[i], t) and state[i]['have'] != 'yes']
        eng = [r for r in dict.fromkeys(r for i in keep for r in packs[i].get('requires', [])) if r in packs and allowed(packs[r], t) and state[r]['have'] != 'yes']
        if not todo and not eng:
            continue
        if t == 'pc' and not pc_ready():
            queued += add_job('install', 'app', 20 << 20)
        for i in dict.fromkeys(eng + todo):
            # Copied from the other place when all of it is there: faster, and it works with no internet.
            there = other and all(matched(e['match'], other) or e.get('optional') for e in entries(packs[i], root)) and pack_state(packs[i], other)['have'] == 'yes'
            queued += add_job('copy' if there else 'download', i, packs[i]['size'], t, other if there else None)
        if t == 'drive':
            add_job('extras', 'finish', 1 << 20, 'drive')
    return dict(removed=removed, queued=queued)


def add_updates(ids, force):
    forget_finished(); n = 0; drive = False
    for k, u in list(shown_updates().items()):
        i, _, t = k.partition('@')
        if k[0] != '_' and i in S['packs'] and place(t) and (not ids or k in ids) and (u['state'] == 'new' or (force and u['state'] == 'unknown')):
            n += add_job('update', i, u.get('size') or S['packs'][i]['size'], t, force=force); drive = drive or t == 'drive'
    if drive:
        add_job('extras', 'finish', 1 << 20, 'drive')
    return n


def shown_updates():
    """What the last check found; what it says about a drive only while that drive is here."""
    same = place('drive') and updates.get('_drive') == drive_id(place('drive'))
    return {k: v for k, v in updates.items() if k != '_drive' and (not k.endswith('@drive') or same)}


# ---------------- what the page asks for ----------------
def doc_list():
    out = {}
    for r in roots():
        for d in DOC_DIRS:
            for f in sorted(tree(os.path.join(r, d))):
                if f.lower().endswith(DOC_EXT):
                    rel = os.path.relpath(f, r); out.setdefault(rel, dict(name=os.path.basename(f), path=rel, size=os.path.getsize(f)))
    return list(out.values())


def find_doc(rel):
    """A document the page names must be inside one of the folders we list (links that lead outside do not count)."""
    for r in roots():
        f = os.path.realpath(os.path.join(r, rel or ''))
        if any(f.startswith(os.path.realpath(os.path.join(r, d)) + os.sep) for d in DOC_DIRS) and os.path.isfile(f) and f.lower().endswith(DOC_EXT):
            return f
    return None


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
    d = S['drive']; a = ['openfile', 'opendocs', 'share', 'vaultcheck', 'quit']
    if S['rt'] or S['low']:
        a.append('lowpower')
    if any(map_files(r) for r in roots()):
        a.append('mapview')
    if keepass():
        a += ['vaultcreate'] + (['vault'] if vault_db() else [])
    if d:
        a += ['files'] + (['eject'] if d != ROOT else []) + (['verify'] if terminal() and os.path.isfile(os.path.join(d, LIST)) else []) + (['boot'] if disk_of(d).get('ventoy') else [])
        a += [n for n, k in (('cheatsheet', 'Cheat Sheet'), ('guide', 'Guide')) if drive_pdf(k)]
    return a


def drive_pdf(kind): return next(iter(sorted(glob.glob(os.path.join(glob.escape(S['drive'] or '-'), '* - %s.pdf' % kind)))), None)


def mux_json():
    watch_ai()
    S['ready'] = llama.alive() and (S['ready'] or llama.answers('/health')); S['lib'] = kiwix.alive() and (S['lib'] or kiwix.answers('/catalog/v2/root.xml'))
    rt = S['rt'] or {}; m = rt.get('path') or '-'; cfg = config(); db = vault_db(); sh = S['share'] or {}
    return dict(platform='pc', os='linux', title=cfg.get('title', 'Bugout Kit'), emergency=cfg.get('emergency', '911'), country=cfg.get('country'), lang=cfg.get('lang'), drive=bool(S['drive']), installed=not FROM_DRIVE, pid=os.getpid(),
                token=TOKEN, packs=True, version=VERSION, checked=(read_json(UPDATES) or {}).get('checked'),
                llama='http://127.0.0.1:%d' % llama.port if S['ready'] else None, llamaLoading=llama.alive() and not S['ready'], lowpower=S['low'],
                kiwix='http://127.0.0.1:%d' % kiwix.port if S['lib'] else None, docs=True, vaultReady=bool(db), vaultName=os.path.basename(db) if db else None, vaultOnDrive=bool(db and S['drive'] and db.startswith(S['drive'] + os.sep)),
                keepass=bool(keepass()), vaultSave=None if db or terminal() else vault_target(), trouble=S['trouble'],
                share=dict(on=bool(sh), url=sh.get('url'), ssid=sh.get('ssid')), model=rt.get('model'), modelId='%s:%d' % (rt['file'], os.path.getsize(m)) if os.path.isfile(m) else None,
                speed=rt.get('speed'), ctx=rt.get('ctx'), excerpts=rt.get('excerpts'), weak=not rt and hardware()['budget'] < TIERS[-1][2], oldAi=bool(first('AI', 'models', 'Qwen3.5-2B-Q4_K_M.gguf')), actions=actions())


def packs_json():
    here = PC
    while not os.path.isdir(here):
        here = os.path.dirname(here)   # (nothing on this computer yet)
    du = shutil.disk_usage(here); hw = hardware(); dr = place('drive'); mp, md = map_files(PC), map_files(dr); dd = shutil.disk_usage(dr) if dr else None
    return dict(pc=dict(root=PC, ready=pc_ready(), free=du.free, total=du.total), drive=dict(root=dr, free=dd.free, total=dd.total, ventoy=bool(disk_of(dr).get('ventoy'))) if dr else None, hw={k: hw[k] for k in ('ram', 'budget', 'gpu')},
                state=[dict(id=i, pc=pack_state(p, PC, mp), drive=pack_state(p, dr, md)) for i, p in S['packs'].items()], jobs=jobs_json(), spare=spare(), running=(S['rt'] or {}).get('file'),
                app=dict(running=VERSION, self=app_version(ROOT), pc=app_version(PC) if pc_ready() else None, drive=app_version(dr) or '0.0' if dr else None, installed=not FROM_DRIVE), catalog=S['raw']['version'], updates=shown_updates(),
                checked=(read_json(UPDATES) or {}).get('checked'))


def app_version(root):
    """The version on disk there: newer than the one running after an update, until it restarts. (A drive made by an older Windows app has only the Windows part.)"""
    for f, rx in (('bugout-kit.py', r"^VERSION = '([\d.]+)'"), ('bugout-mux.ps1', r"^\$appVersion = '([\d.]+)'"))[::1 if root == PC else -1]:
        try:
            with open(os.path.join(root or '-', 'Mux', f), encoding='utf-8-sig') as x:
                m = re.search(rx, x.read(), re.M)
            if m:
                return m[1]
        except OSError:
            pass
    return None


def maps_json():
    return dict(maps=[dict(file=f, size=os.path.getsize(os.path.join(r, 'Maps', f)), where=w) for w in ('pc', 'drive') for r in [place(w)] if r for f in sorted(map_files(r))],
                places=sorted({os.path.basename(f)[:2] for r in roots() for f in glob.glob(os.path.join(glob.escape(r), 'Maps', 'places', '[A-Z][A-Z].txt'))}))


def act(name, arg):
    if name == 'openfile':
        f = find_doc(arg)
        if f:
            open_with(f)
    elif name == 'opendocs':   # the drive's folder when it is here: your documents travel with it
        d = os.path.join(S['drive'] or PC, 'Documents'); os.makedirs(d, exist_ok=True); open_with(d)
    elif name == 'lowpower':
        S['low'] = arg == '1'; refresh()
    elif name == 'files':
        open_with(S['drive'])
    elif name == 'eject':
        eject()
    elif name == 'verify':
        in_terminal('verify', ' '.join(map(shlex.quote, [sys.executable, '-B', os.path.join(HERE, 'bugout-kit.py'), '--verify', S['drive']])))
    elif name in ('cheatsheet', 'guide'):
        open_with(drive_pdf('Cheat Sheet' if name == 'cheatsheet' else 'Guide'))
    elif name == 'share':
        share(arg == '1')
    elif name == 'vault':
        start_keepass([vault_db()])
    elif name == 'vaultcreate':
        new_vault()
    elif name == 'vaultcheck':
        S.pop('kp', None)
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
        to, frm = q.get('to'), q.get('from')   # from: release (download it), pc or drive (copy the newer one across)
        if to not in ('pc', 'drive') or not place(to) or to == frm or (frm != 'release' and (frm not in ('pc', 'drive') or not place(frm))):
            return 400, 'not allowed'
        if frm == 'release':
            u = updates.get('_app') or {}
            if u.get('state') != 'new':
                return 400, 'no newer app'
            add_job('appupdate', 'app', u['size'], to, url=u['url'], sha=u['sha'], to=u['to'])
        else:
            if not os.path.isfile(os.path.join(place(frm), 'Mux', 'linux', 'install.sh')):
                return 400, 'that copy was made by an older version, without the Linux part'
            add_job('appcopy', 'app', 8 << 20, to, place(frm))
        return 200, 'ok'
    if path == 'packs/prepare':
        d = next((x for x in spare() if x['root'] == q.get('root') and not x['system']), None)
        if not d:
            return 400, 'not a usable drive'
        add_job('prepare', 'drive', 60 << 20, 'drive', root=d['root'], title=q.get('title')); return 200, 'ok'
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
            f = os.path.join(STORE, q['key'] + '.json')
            if post:
                if len(body) >= 1 << 20:
                    return self.send(413, 'too big')
                write_whole(f, body); return self.send(200, 'ok')
            return self.send_file(f) if os.path.exists(f) else self.send(200, '', TYPES['.json'])
        if path == 'safety':   # the safety-test result of the AI that runs, kept beside its model
            f = S['rt']['path'] + '.safety.json' if S['rt'] and q.get('profile') != 'phone' else None
            if post:
                if not mine:
                    return no()
                if f:
                    write_whole(f, body)
                return self.send(200, 'ok')
            return self.send_file(f) if f and os.path.exists(f) else self.send(200, {})
        if path == 'chat':
            if post and self.headers.get('Origin') and urllib.parse.urlsplit(self.headers['Origin']).netloc != self.headers.get('Host'):
                return no()   # (another website, not this page)
            return self.send(200, chat(post, q.get('since'), body, 'this-pc'))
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
            f = first('Maps', 'places', q['cc'] + '.txt') if re.match('^[A-Z]{2}$', q.get('cc', '')) else None
            return self.send(200, mapcut.find_places(f, q.get('q')) if f else [])
        if path.startswith('maps/'):
            f = first('Maps', path[5:]) if re.match(r'^[\w\-]+\.pmtiles$', path[5:]) else None; return self.send_file(f) if f else self.send(404, 'not found')
        if path == 'docs/list':
            return self.send(200, doc_list()) if mine else no()
        if path == 'docs/file':
            f = find_doc(q.get('p')) if mine else None; return self.send_file(f) if f else self.send(404, 'not found')
        f = first('AI', 'webui', 'kb.md') if path == 'kb.md' else os.path.realpath(os.path.join(WEB, path))
        if f and (path == 'kb.md' or f.startswith(os.path.realpath(WEB) + os.sep)) and os.path.isfile(f):
            return self.send_file(f)
        self.send(404, 'not found')


class GuestServer(ThreadingHTTPServer):
    daemon_threads = True; request_queue_size = 64; slots = threading.BoundedSemaphore(80)   # a phone keeps a few connections open; a flood is refused

    def process_request(self, request, address):
        if not self.slots.acquire(False):
            return self.shutdown_request(request)
        super().process_request(request, address)

    def process_request_thread(self, request, address):
        try:
            super().process_request_thread(request, address)
        finally:
            self.slots.release()

    def handle_error(self, *a):
        pass   # (a phone that went away)


class Guest(Handler):
    """What people on the same Wi-Fi get: the cards, the library's address and the chat. Nothing of yours, and no buttons."""
    timeout = 20

    def handle_any(self):
        n = self.headers.get('Content-Length') or '0'; n = int(n) if n.isdigit() else 0; u = urllib.parse.urlsplit(self.path); path = urllib.parse.unquote(u.path).lstrip('/') or 'index.html'
        if n > 4096:
            self.close_connection = True; return self.send(413, 'too big')
        body = self.rfile.read(n).decode('utf-8', 'replace') if n else ''
        try:
            if path == 'chat':
                return self.send(200, chat(self.command == 'POST', dict(urllib.parse.parse_qsl(u.query)).get('since'), body, self.client_address[0]))
            if self.command == 'POST':
                return self.send(403, 'no')
            if path == 'mux.json':
                c = config(); host = re.sub(r'[^\w.\-]', '', (self.headers.get('Host') or '').rsplit(':', 1)[0])
                return self.send(200, dict(platform='guest', guest=True, title=c.get('title', 'Bugout Kit'), emergency=c.get('emergency', '911'), country=c.get('country'), lang=c.get('lang'), drive=False, llama=None, actions=[],
                                           kiwix='http://%s:%d' % (host, guests.port) if host and guests_library() else None))
            if path in GUEST_FILES:
                return self.send_file(os.path.join(WEB, *path.split('/')))
            self.send(404, 'not found')
        except OSError:
            self.close_connection = True

    do_GET = do_POST = do_HEAD = handle_any


# ---------------- start and stop ----------------
server = None
ending = threading.Lock()


def finish(again=False):
    if not ending.acquire(False):
        return
    J['cancel'] = True; engines.acquire(timeout=10)   # kept to the end, so no engine starts while closing
    llama.stop(); kiwix.stop(); guests.stop()
    if again:
        log('Restarting with the new version...'); server.socket.close(); S['share'] and S['share']['server'].socket.close(); sys.stdout.flush()
        os.execv(sys.executable, [sys.executable, '-B', os.path.join(HERE, 'bugout-kit.py'), '--serve'])
    for f in ('address', 'servers.pid'):
        try:
            os.remove(os.path.join(RUN, f))
        except OSError:
            pass
    os._exit(0)


def running(run=None):
    """The address and process id of the copy that is already open, or nothing."""
    a = read_json(os.path.join(run or RUN, 'address'))
    if not a:
        return None
    try:
        with urllib.request.build_opener(urllib.request.ProxyHandler({})).open(a['url'] + 'mux.json', timeout=5) as r:
            c = json.load(r); return dict(a, drive=c.get('drive')) if c.get('pid') == a['pid'] else None
    except (OSError, ValueError, KeyError):
        return None


def main():
    if '--copy-app' in sys.argv:
        return copy_app(*map(os.path.abspath, sys.argv[sys.argv.index('--copy-app') + 1:][:2]), pc=True)
    if '--verify' in sys.argv:
        sys.exit(verify(os.path.abspath(sys.argv[sys.argv.index('--verify') + 1])))
    os.chdir('/')   # (started from a terminal on the drive, it would keep the drive busy)
    os.makedirs(RUN, exist_ok=True)
    if not os.path.isdir(DATA):
        try:
            os.makedirs(DATA)
        except OSError:
            log('This drive cannot be written: what you save here will not be kept.')
    if '--stop' in sys.argv:
        a = running()
        if a:
            os.kill(a['pid'], signal.SIGTERM); end = time.time() + 25
            while time.time() < end and os.path.exists('/proc/%d' % a['pid']):
                time.sleep(0.1)   # off means off: the engines have closed and the memory is free
        print('Bugout Kit is off.' if a else 'Bugout Kit was not running.'); return
    if '--serve' not in sys.argv:
        a = running()
        if not a and FROM_DRIVE:   # the copy installed on this computer is open and uses this drive already: one AI in memory is enough
            a = running(os.path.join(PC, 'Mux', 'data')); a = a if a and a['drive'] else None
        if not a:
            with open(os.path.join(RUN, 'app.log'), 'wb') as f:
                subprocess.Popen([sys.executable, '-B', os.path.join(HERE, 'bugout-kit.py'), '--serve'], stdin=subprocess.DEVNULL, stdout=f, stderr=f, start_new_session=True)
            for _ in range(80):
                time.sleep(0.25); a = running()
                if a:
                    break
        if not a:
            print(open(os.path.join(RUN, 'app.log'), errors='replace').read()); sys.exit('Bugout Kit did not start.')
        open_window(a['url']); return
    # One copy at a time: a second one would have its own AI in memory.
    lock = open(os.path.join(RUN, 'lock'), 'w')
    for _ in range(40):
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB); break
        except OSError:
            time.sleep(0.25)
    else:
        sys.exit('Bugout Kit is already running.')
    global server
    stop_leftovers(); shutil.rmtree(os.path.join(DATA, 'dl', 'app'), ignore_errors=True); read_catalog(); load_updates(); load_chat(); look_for_drive()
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
    threading.Thread(target=refresh, daemon=True).start(); threading.Thread(target=worker, daemon=True).start(); threading.Thread(target=watch_drive, daemon=True).start()
    write_whole(os.path.join(RUN, 'address'), json.dumps(dict(url=url, pid=os.getpid()))); log('Bugout Kit', VERSION, 'at', url)
    server.serve_forever()


if __name__ == '__main__':
    main()
