"""The installed Linux app with the real internet, the real library program and the real (smallest) AI, used through its own page in Chrome.
   python3 tools/linux/real.py <folder for pictures>     (needs: pip install playwright, Google Chrome, 5 GB free)"""
import json, os, subprocess, sys, time, urllib.request
from playwright.sync_api import sync_playwright
out = sys.argv[1]; os.makedirs(out, exist_ok=True); U = 'http://localhost:8090/'; bad = []
get = lambda p: json.loads(urllib.request.urlopen(U + p, timeout=20).read())
root = os.path.expanduser('~/.local/share/bugout-kit'); T0 = time.time()
def say(*a): print('%4ds' % (time.time() - T0), *a, flush=True)


def wait(f, what, s):
    end = time.time() + s
    while time.time() < end:
        r = f()
        if r:
            return r
        time.sleep(1)
    raise SystemExit('Timed out: ' + what)


def idle():
    j = get('packs/jobs')
    return None if any(x['state'] in ('queued', 'running', 'checking') for x in j) else j


def failed():
    for n in ('app.log', 'library.log', 'ai.log'):
        f = os.path.join(root, 'Mux/data', n)
        if os.path.exists(f):
            print('=====', n); print(open(f, errors='replace').read()[-3000:])


try:
    with sync_playwright() as pw:
        b = pw.chromium.launch(channel='chrome'); p = b.new_page(viewport=dict(width=1100, height=820), locale='en-US')
        p.on('pageerror', lambda e: bad.append('page error: %s' % e)); p.on('dialog', lambda d: d.accept())
        shot = lambda n: p.screenshot(path=os.path.join(out, n + '.png'), full_page=True)
        p.goto(U); p.wait_for_selector('#setNext', timeout=20000); shot('1-welcome'); p.click('#setNext'); p.wait_for_selector('#setGo'); shot('2-how-much'); body = p.inner_text('#setupBody'); assert '2 / 2' in body and 'rive' not in body, body
        want = {i: dict(pc=True, drive=None) for i in ('lib-basics', 'ai-2b', 'map-pn')}
        p.evaluate("async w => { await save('setup', { done: true, where: 'pc', level: 1 }); go('storage'); await pkSend(w); }", want); time.sleep(6); shot('3-downloading')
        j = wait(idle, 'downloads', 900); say([(x['pack'], x['state'], x['msg']) for x in j]); assert all(x['state'] == 'done' for x in j) and len(j) == 5
        c = wait(lambda: (lambda c: c if c['llama'] and c['kiwix'] else None)(get('mux.json')), 'AI and library to start', 240); say('AI:', c['model'], '| versions', os.listdir(root + '/AI/kiwix-tools-linux'))
        p.goto(U + '#home'); p.reload(); time.sleep(3); shot('4-home')
        for v in ('home', 'tools', 'storage', 'updates', 'library', 'maps', 'talk', 'vault', 'family', 'bag', 'settings', 'docs'):
            p.evaluate('v => go(v)', v); time.sleep(2.5); shot('5-' + v); t = p.inner_text('#v-' + v) if p.query_selector('#v-' + v) else ''
            if v in ('home', 'tools', 'storage', 'updates', 'maps', 'talk') and any(x in t for x in ('Bugout drive', 'the drive', 'Nearby chat', 'Check the phone')):
                bad.append(v + ' offers something this version cannot do')
        n = p.evaluate('async () => (new DOMParser().parseFromString(await (await fetch(CFG.kiwix + "/catalog/v2/entries?count=200")).text(), "application/xml")).querySelectorAll("entry").length'); say('books the page sees:', n)
        if n != 4: bad.append('the page sees %d books, not 4' % n)
        hits = p.evaluate('async () => (new DOMParser().parseFromString(await (await fetch(CFG.kiwix + "/search?format=xml&books.filter.lang=eng&pageLength=5&pattern=water")).text(), "application/xml")).querySelectorAll("item").length'); say('search results:', hits)
        if not hits: bad.append('library search found nothing')
        p.evaluate("go('ask')"); time.sleep(1); p.fill('#q', 'How do I make water safe to drink?'); t = time.time(); p.click('#send'); p.wait_for_function("!document.querySelector('#send').disabled", timeout=900000)
        a = p.inner_text('#v-ask'); say('answered in %ds' % (time.time() - t)); print(a[:3000]); shot('6-ask')
        if 'boil' not in a.lower(): bad.append('the answer does not mention boiling')
        b.close()
    pids = open(root + '/Mux/data/servers.pid').read().split(); subprocess.run([os.path.expanduser('~/.local/bin/bugout-kit'), '--stop'], check=True); time.sleep(1)
    if any(os.path.exists('/proc/' + x) for x in pids): bad.append('an engine still runs after turning off')
except BaseException:
    failed(); raise
if bad:
    failed(); sys.exit('PROBLEMS:\n' + '\n'.join(bad))
say('all good')
