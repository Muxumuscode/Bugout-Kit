"""The Linux app, installed and run for real on Linux, with a stand-in internet (fakenet.py).
   python3 tools/make-linux-app.py /tmp/app.tar.gz && python3 tools/linux/test_linux_app.py /tmp/app.tar.gz"""
import importlib.util, json, os, re, shutil, signal, subprocess, sys, tarfile, tempfile, time, unittest, urllib.error, urllib.parse, urllib.request
here = os.path.dirname(os.path.abspath(__file__)); repo = os.path.dirname(os.path.dirname(here)); sys.path[:0] = [here, os.path.join(repo, 'mux', 'linux')]
import fakenet as net, mapcut as mc
TAR = os.path.abspath(sys.argv.pop(1)); PORT = 18490


def wait(f, what, s=40):
    end = time.time() + s
    while time.time() < end:
        try:
            r = f()
        except (OSError, ValueError):
            r = None
        if r:
            return r
        time.sleep(0.15)
    raise AssertionError('timed out: ' + what)


class Maps(unittest.TestCase):
    def test_ranges_match_every_tile(self):
        for box in ([-85.95, 8.0, -82.5, 11.3], [-180, -85, 180, 85], [-0.1, -0.1, 0.1, 0.1], [165, -50, 179.9, -34]):
            for z in range(0, 8):
                want = sorted(mc.tile_id(z, x, y) for x in range(mc.lon_x(box[0], z), mc.lon_x(box[2], z) + 1) for y in range(mc.lat_y(box[3], z), mc.lat_y(box[1], z) + 1))
                self.assertEqual([i for a, b in mc.bbox_ranges(box, z) for i in range(a, b)], want)

    def test_cut_holds_exactly_the_region(self):
        for box in ([-85.95, 8.0, -82.5, 11.3], [-60, -30, 70, 40], [-180, -85, 180, 85]):
            f = os.path.join(tempfile.mkdtemp(), 'x.pmtiles'); mc.MapCut('https://build.protomaps.com/20261201.pmtiles', f, box, 15).run()
            b = open(f, 'rb').read(); got = {}; import struct
            ro, rl, mo, ml, lo, ll, do, dl, n, _, _ = struct.unpack_from('<11Q', b, 8); self.assertEqual(len(b), do + dl); self.assertLessEqual(do - ll - ml, 16384)

            def go(d):
                for i, o, l, r in zip(*d):
                    if r:
                        got.update({i + k: b[do + o:do + o + l] for k in range(r)})
                    else:
                        go(mc.parse_dir(mc.unz(b[lo + o:lo + o + l], 2)))
            go(mc.parse_dir(mc.unz(b[ro:ro + rl], 2)))
            want = {i: TILES[i] for z in range(8) for a, c in mc.bbox_ranges(box, z) for i in range(a, c)}
            self.assertEqual(got, want); self.assertEqual(n, len(want))


class App(unittest.TestCase):
    @classmethod
    def setUpClass(c):
        c.home = tempfile.mkdtemp(prefix='bugout home '); c.root = os.path.join(c.home, '.local/share/bugout-kit'); x = os.path.join(c.home, 'dl'); tarfile.open(TAR).extractall(x)
        c.env = {k: v for k, v in os.environ.items() if not k.startswith(('BUGOUT_', 'XDG_'))}; c.env.update(HOME=c.home, BUGOUT_PORT=str(PORT)); c.p = None
        r = subprocess.run(['sh', os.path.join(x, 'bugout-kit', 'install.sh'), '--no-open'], env=c.env, capture_output=True, text=True); assert r.returncode == 0, r.stdout + r.stderr
        try:
            c.start()
        except BaseException:
            print(open(os.path.join(c.home, 'log')).read()); c.p.kill(); raise

    @classmethod
    def start(c):
        c.p = subprocess.Popen([sys.executable, os.path.join(here, 'fakenet.py'), str(NET), os.path.join(c.root, 'Mux', 'bugout-kit.py'), '--serve'], env=c.env, stdout=open(os.path.join(c.home, 'log'), 'ab'), stderr=subprocess.STDOUT)
        c.cfg = wait(lambda: c.get('mux.json'), 'the app to start')

    @classmethod
    def tearDownClass(c):
        c.p.terminate(); c.p.wait(15); print(open(os.path.join(c.home, 'log')).read()[-6000:]); shutil.rmtree(c.home)

    @classmethod
    def raw(c, path, data=None, **h):
        q = urllib.request.Request('http://127.0.0.1:%d/%s' % (PORT, path), data=data, headers=h)
        try:
            with urllib.request.urlopen(q, timeout=20) as r:
                return r.status, r.read(), r.headers
        except urllib.error.HTTPError as e:
            return e.code, e.read(), e.headers

    @classmethod
    def get(c, path): s, b, _ = c.raw(path); assert s == 200, (path, s, b); return json.loads(b)
    def post(self, path, body=None): return self.raw(path + ('&' if '?' in path else '?') + 'token=' + self.get('mux.json')['token'], json.dumps(body).encode() if body is not None else b'')
    def apply(self, **w): return json.loads(self.post('packs/apply', {k.replace('_', '-'): {'pc': v, 'drive': None} for k, v in w.items()})[1])
    def idle(self): wait(lambda: not any(j['state'] in ('queued', 'running', 'checking') for j in self.get('packs/jobs')), 'the downloads'); return {j['pack']: j for j in self.get('packs/jobs')}
    def have(self, i): return next(p for p in self.get('packs')['state'] if p['id'] == i)['pc']['have']
    def f(self, *a): return os.path.join(self.root, *a)

    def test_01_same_answers_as_the_windows_app(self):
        ps = open(os.path.join(repo, 'mux/pc/bugout-mux.ps1'), encoding='utf-8').read(); keys = lambda s: set(re.findall(r'(?:^|[{;\n])\s*(\w+) = ', s))
        cut = lambda a, b: ps[ps.index(a):ps.index(b, ps.index(a))]
        self.assertFalse(keys(cut("[ordered]@{ platform = 'pc'", '| ConvertTo-Json')) - set(self.cfg) - set(self.cfg['share']), 'mux.json')
        p = self.get('packs'); top = {'pc', 'drive', 'hw', 'state', 'jobs', 'spare', 'running', 'app', 'catalog', 'updates', 'checked'}
        self.assertEqual(set(p), top); self.assertTrue(all(re.search(r'\b%s = ' % k, cut('function Get-PacksJson', 'function Add-PackJob')) for k in top))
        self.assertEqual((self.cfg['platform'], self.cfg['os'], self.cfg['llama'], self.cfg['kiwix']), ('pc', 'linux', None, None)); self.assertGreater(p['hw']['ram'], 1)

    def test_02_only_what_works_here_is_offered(self):
        packs = self.get('catalog.json')['packs']; ids = {p['id'] for p in packs}; self.assertEqual({p['cat'] for p in packs}, {'engine', 'ai', 'library', 'maps'})
        self.assertTrue(all(r in ids for p in packs for r in p.get('requires', []))); self.assertNotIn('engine-lib-win', ids)
        full = json.load(open(os.path.join(repo, 'mux/web/catalog.json'), encoding='utf-8'))['packs']
        self.assertEqual({p['id'] for p in packs if p['cat'] != 'engine'}, {p['id'] for p in full if p['cat'] in ('ai', 'library', 'maps')})
        for a in ('fixpc', 'share', 'eject', 'vault', 'phone', 'ocrdocs'):
            self.assertNotIn(a, self.cfg['actions'])

    def test_03_nobody_else_gets_in(self):
        t = self.cfg['token']; self.assertEqual(self.raw('mux.json', Host='evil.example:%d' % PORT)[0], 403)
        for path in ('store?key=family', 'act?name=opendocs', 'docs/list', 'store?key=../x&token=' + t, 'act?name=rm&token=' + t, 'packs/apply?token=' + t):
            self.assertEqual(self.raw(path)[0], 403, path)
        self.assertEqual(self.raw('packs/apply', b'{}')[0], 403)
        for path in ('../bugout-kit.py', '%2e%2e/data/updates.json', 'vendor/../../bugout-kit.py', '/etc/passwd', 'maps/../Mux/bugout-kit.py', 'docs/file?p=../../../etc/passwd&token=' + t, 'docs/file?p=Documents/../Mux/data/address&token=' + t):
            self.assertIn(self.raw(path)[0], (403, 404), path)
        os.symlink('/etc/passwd', self.f('Documents', 'x.txt')); self.assertEqual(self.raw('docs/file?p=Documents/x.txt&token=' + t)[0], 404); os.remove(self.f('Documents', 'x.txt'))
        with open('/proc/net/tcp') as f:
            mine = [l.split()[1] for l in f if l.split()[3] == '0A' and l.split()[1].endswith(':%04X' % PORT)]
        self.assertEqual(mine, ['0100007F:%04X' % PORT], 'listens on this computer only')

    def test_04_saves_and_documents(self):
        self.assertEqual(self.post('store?key=family', {'a': 'ñ'})[0], 200); self.assertEqual(json.loads(self.raw('store?key=family&token=' + self.cfg['token'])[1]), {'a': 'ñ'})
        self.assertEqual(self.raw('store?key=bag&token=' + self.cfg['token'])[:2], (200, b''))
        open(self.f('Documents', 'Mi seguro.pdf'), 'wb').write(b'%PDF-1.4 x'); d = self.get('docs/list?token=' + self.cfg['token']); self.assertEqual([x['path'] for x in d], ['Documents/Mi seguro.pdf'])
        s, b, h = self.raw('docs/file?token=%s&p=%s' % (self.cfg['token'], urllib.parse.quote(d[0]['path'])), Range='bytes=0-3'); self.assertEqual((s, b, h['Content-Type']), (206, b'%PDF', 'application/pdf'))
        s, b, _ = self.raw('index.html'); self.assertEqual(b, open(os.path.join(repo, 'mux/web/index.html'), 'rb').read()); self.assertEqual(self.raw('kb.md')[0], 200)

    def test_05_downloads_ai_and_library_with_a_bad_connection(self):
        net.CUT[net.Z + 'other/zimgit-medicine_en_2024-08.zim'] = 3; r = self.apply(lib_basics=True, ai_2b=True); self.assertEqual(r['queued'], 4)
        j = self.idle(); self.assertEqual({k: v['state'] for k, v in j.items()}, {'engine-lib-linux': 'done', 'engine-ai-win': 'done', 'lib-basics': 'done', 'ai-2b': 'done'}, j)
        self.assertEqual(list(j)[:2] and {list(j)[0], list(j)[1]}, {'engine-lib-linux', 'engine-ai-win'}, 'engines first'); self.assertEqual(self.have('lib-basics'), 'yes')
        self.assertEqual(open(self.f('Knowledge', 'zimgit-medicine_en_2024-08.zim'), 'rb').read(), b'medicine' * 90000)
        self.assertTrue(any(u.endswith('medicine_en_2024-08.zim') and r for u, r in net.HITS), 'resumed')
        c = wait(lambda: (lambda c: c if c['kiwix'] and c['llama'] else None)(self.get('mux.json')), 'the engines'); self.assertEqual(c['model'], 'Qwen3.5-2B (basic fallback)'); self.assertIn('lowpower', c['actions'])
        args = json.loads(urllib.request.urlopen(c['kiwix'] + '/').read()); self.assertEqual(sum(a.endswith('.zim') for a in args), 4)
        args = json.loads(urllib.request.urlopen(c['llama'] + '/').read()); self.assertIn('--server', args); self.assertIn('8192', args); self.assertIn('127.0.0.1', args)

    def test_06_picks_the_better_ai_and_low_power(self):
        self.apply(ai_4b=True); self.idle(); c = wait(lambda: (lambda c: c if c['llama'] and '4B' in c['model'] else None)(self.get('mux.json')), 'the better AI')
        self.assertEqual(self.post('safety', {'modelId': c['modelId'], 'n': 50})[0], 200); self.assertEqual(self.get('safety')['modelId'], c['modelId'])
        self.raw('act?name=lowpower&arg=1&token=' + c['token']); c2 = self.get('mux.json'); self.assertEqual((c2['llama'], c2['llamaLoading'], c2['lowpower']), (None, False, True)); self.assertTrue(c2['kiwix'])
        self.raw('act?name=lowpower&arg=0&token=' + c['token']); wait(lambda: self.get('mux.json')['llama'], 'the AI again')
        self.apply(ai_4b=False); self.assertEqual(self.have('ai-4b'), 'no'); wait(lambda: '2B' in (self.get('mux.json')['model'] or ''), 'back to the small one'); self.assertFalse(os.path.exists(self.f('AI/models/Qwen3.5-4B-Q4_K_M.gguf.safety.json')))

    def test_07_a_damaged_download_is_refused(self):
        u = net.Z + 'other/zimgit-post-disaster_en_2024-08.zim'; good = net.FILES[u]; net.FILES[u] = b'X' + good[1:]
        self.apply(lib_disaster=True); j = self.idle()['lib-disaster']; self.assertEqual(j['state'], 'error'); self.assertIn('Checksum', j['msg']); net.FILES[u] = good
        self.assertEqual([f for f in os.listdir(self.f('Knowledge')) if 'disaster' in f], [])

    def test_08_stop_and_go_on(self):
        u = net.Z + 'other/zimgit-post-disaster_en_2024-08.zim'; net.SLOW.add(u); self.apply(lib_disaster=True); part = self.f('Knowledge', 'zimgit-post-disaster_en_2024-08.zim.part')
        wait(lambda: os.path.getsize(part) > 200000, 'a part'); self.post('packs/cancel'); self.assertEqual(self.idle()['lib-disaster']['state'], 'cancelled'); self.assertEqual(self.have('lib-disaster'), 'no')
        net.SLOW.clear(); n = len(net.HITS); self.apply(lib_disaster=True); self.assertEqual(self.idle()['lib-disaster']['state'], 'done')
        self.assertTrue([r for x, r in net.HITS[n:] if x == u and r and int(r[6:-1]) > 200000], net.HITS[n:]); self.assertEqual(open(part[:-5], 'rb').read(), net.FILES[u])

    def test_09_maps_and_places(self):
        self.apply(map_cr=True); j = self.idle()['map-cr']; self.assertEqual(j['state'], 'done', j); l = self.get('maps/list'); self.assertEqual(([m['file'] for m in l['maps']], l['places']), (['CR.pmtiles'], ['CR']))
        self.assertIn('mapview', self.get('mux.json')['actions']); s, b, h = self.raw('maps/CR.pmtiles', Range='bytes=0-126'); self.assertEqual((s, b[:7], len(b)), (206, b'PMTiles', 127))
        r = self.get('maps/find?cc=CR&q=san%20jos'); self.assertEqual((r[0]['name'], r[0]['lat']), ('San José', 9.93)); self.assertFalse(os.path.exists(self.f('Maps', 'evil.txt'))); self.assertEqual(os.listdir(self.f('Maps/places')), ['CR.txt'])

    def test_10_updates_only_when_there_is_one(self):
        net.release('Muxumuscode/bugout-disk', 'v' + self.cfg['version'], {'BugoutMux-Linux.tar.gz': open(TAR, 'rb').read()}); cat = json.load(open(os.path.join(repo, 'mux/web/catalog.json'), encoding='utf-8')); net.FILES[cat['catalogUrl']] = json.dumps(cat).encode()
        self.post('packs/check'); self.assertEqual(self.idle()['updates']['state'], 'done'); u = self.get('packs')['updates']; self.assertEqual({v['state'] for v in u.values()}, {'current'}, u)
        net.book('other', 'zimgit-water_en_2027-01.zim', b'newer water' * 9000); net.FILES['https://build-metadata.protomaps.dev/builds.json'] = json.dumps([dict(key='20270102.pmtiles')]).encode(); net.FILES['https://build.protomaps.com/20270102.pmtiles'] = net.FILES['https://build.protomaps.com/20261201.pmtiles']
        self.post('packs/check'); self.idle(); u = self.get('packs')['updates']; self.assertEqual({k for k, v in u.items() if v['state'] == 'new'}, {'lib-basics@pc', 'map-cr@pc'})
        self.assertEqual(self.post('packs/update')[1], b'2'); j = self.idle(); self.assertEqual({v['state'] for v in j.values()}, {'done'}, j)
        self.assertEqual([f for f in os.listdir(self.f('Knowledge')) if 'water' in f], ['zimgit-water_en_2027-01.zim']); self.assertEqual({v['state'] for v in self.get('packs')['updates'].values()}, {'current'})

    def test_11_the_app_updates_itself_and_restarts(self):
        d = tempfile.mkdtemp(); tarfile.open(TAR).extractall(d); f = os.path.join(d, 'bugout-kit/Mux/bugout-kit.py'); t = open(f, encoding='utf-8').read(); open(f, 'w', encoding='utf-8').write(re.sub(r"^VERSION = '[\d.]+'", "VERSION = '2099.1.1'", t, flags=re.M))
        new = os.path.join(d, 'n.tar.gz'); a = tarfile.open(new, 'w:gz'); a.add(os.path.join(d, 'bugout-kit'), 'bugout-kit'); a.close(); net.release('Muxumuscode/bugout-disk', 'v2099.1.1', {'BugoutMux-Linux.tar.gz': open(new, 'rb').read()})
        self.post('packs/check'); self.idle(); self.assertEqual(self.get('packs')['updates']['_app']['state'], 'new'); self.assertEqual(self.post('packs/app?from=release&to=pc')[0], 200); self.assertEqual(self.idle()['app']['state'], 'done')
        p = self.get('packs')['app']; self.assertEqual((p['running'], p['self']), (self.cfg['version'], '2099.1.1')); self.assertEqual(self.post('packs/restart')[0], 200)
        c = wait(lambda: (lambda c: c if c['version'] == '2099.1.1' and c['kiwix'] and c['llama'] else None)(self.get('mux.json')), 'the new version'); self.assertNotEqual(c['token'], self.cfg['token'])
        self.assertEqual(json.loads(self.raw('store?key=family&token=' + c['token'])[1]), {'a': 'ñ'}); self.assertEqual(self.get('packs')['updates']['_app']['state'], 'current')

    def engines(self): return [int(x) for x in open(self.f('Mux/data/servers.pid')).read().split()]

    def test_12_one_copy_and_no_leftovers(self):
        app = [sys.executable, self.f('Mux/bugout-kit.py')]; r = subprocess.run(app + ['--serve'], env=self.env, capture_output=True, text=True, timeout=30); self.assertIn('already running', r.stderr)
        pids = self.engines(); self.assertEqual(len(pids), 2); type(self).p.kill(); type(self).p.wait(); os.kill(pids[0], 0); type(self).start()   # (a crash: the engines are left)
        wait(lambda: self.get('mux.json')['kiwix'], 'the library again')
        for x in pids:
            self.assertFalse(os.path.exists('/proc/%d' % x) and 'Z' not in open('/proc/%d/stat' % x).read().split()[2], 'an old engine still runs')
        pids = self.engines(); r = subprocess.run(app + ['--stop'], env=self.env, capture_output=True, text=True); self.assertIn('is off', r.stdout); type(self).p.wait(15)
        for x in pids:
            self.assertFalse(os.path.exists('/proc/%d' % x) and 'Z' not in open('/proc/%d/stat' % x).read().split()[2])
        b = os.path.join(self.home, 'bin'); os.makedirs(b); s = os.path.join(b, 'xdg-open'); open(s, 'w').write('#!/bin/sh\necho "$1" > "%s/opened"\n' % self.home); os.chmod(s, 0o755); env = dict(self.env, PATH=b + ':/usr/local/bin:/usr/bin:/bin')
        for n in ('google-chrome', 'google-chrome-stable', 'chromium', 'chromium-browser', 'microsoft-edge', 'microsoft-edge-stable', 'brave-browser'):
            open(os.path.join(b, n), 'w').write('#!/bin/sh\necho "$1" > "%s/opened"\n' % self.home); os.chmod(os.path.join(b, n), 0o755)
        subprocess.run([os.path.join(self.home, '.local/bin/bugout-kit')], env=env, check=True, timeout=30); wait(lambda: 'http://localhost:%d/' % PORT in open(self.home + '/opened').read(), 'the window')
        subprocess.run(app + ['--stop'], env=self.env, check=True); wait(lambda: not os.path.exists(self.f('Mux/data/address')), 'off'); type(self).start()

    def test_13_remove_a_pack_and_the_app(self):
        r = self.apply(lib_basics=False, lib_disaster=False, map_cr=False); self.assertEqual(len(r['removed']), 3); self.assertEqual(os.listdir(self.f('Knowledge')), []); self.assertIsNone(self.get('mux.json')['kiwix'])
        d = open(os.path.join(self.home, '.local/share/applications/bugout-kit.desktop')).read(); self.assertIn('Exec=python3 "%s/Mux/bugout-kit.py"\n' % self.root, d)
        r = subprocess.run(['sh', self.f('uninstall.sh')], env=self.env, capture_output=True, text=True); self.assertEqual(r.returncode, 0, r.stderr); type(self).p.wait(15)
        left = sorted(os.path.relpath(os.path.join(a, f), self.root) for a, _, fs in os.walk(self.root) for f in fs); self.assertEqual(left, ['Documents/Mi seguro.pdf', 'Mux/data/store/family.json']); self.assertFalse(os.path.exists(self.home + '/.local/bin/bugout-kit'))


NET = net.start(); TILES = net.fill(mc); net.patch.__globals__['NET'] = NET
_real = urllib.request.urlopen
def _maps_only(q, *a, **k):   # (the map tests run in this process)
    u = q.full_url if isinstance(q, urllib.request.Request) else q
    return _real(urllib.request.Request('http://127.0.0.1:%d/%s' % (NET, u.split('://', 1)[1]), headers=dict(q.header_items())), *a, **k) if u.startswith('https://') else _real(q, *a, **k)
urllib.request.urlopen = _maps_only
if __name__ == '__main__':
    unittest.main(verbosity=2, warnings='ignore')
