"""The installed Linux app with the real internet, the real library program and the real (smallest, 4B) AI, used through its own page in Chrome.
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
    try:
        print('screen:', p.inner_text('.view.on')[:1500]); shot('failed'); print(get('packs/jobs')[-3:])
    except Exception as e:
        print('no screen:', e)
    for n in ('app.log', 'library.log', 'ai.log', 'share.log', '/tmp/terminal.log'):
        f = os.path.join(root, 'Mux/data', n)
        if os.path.exists(f):
            print('=====', n); print(open(f, errors='replace').read()[-3000:])


try:
    pw = sync_playwright().start()   # (left open, so a failure can still take a picture)
    if True:
        b = pw.chromium.launch(channel='chrome'); p = b.new_page(viewport=dict(width=1100, height=820), locale='en-US')
        p.on('pageerror', lambda e: bad.append('page error: %s' % e)); p.on('dialog', lambda d: d.accept())
        shot = lambda n: p.screenshot(path=os.path.join(out, n + '.png'), full_page=True)
        p.goto(U); p.wait_for_selector('#setNext', timeout=20000); shot('1-welcome'); p.click('#setNext'); p.wait_for_selector('[data-wh]'); shot('2-how-much'); body = p.inner_text('#setupBody'); assert '2 / 3' in body and 'Both' in body, body; p.click('[data-wh=pc]'); p.click('#setNext'); p.wait_for_selector('#setGo'); shot('2-how-much-b')
        want = {i: dict(pc=True, drive=None) for i in ('lib-basics', 'ai-4b', 'map-pn')}
        p.evaluate("async w => { await save('setup', { done: true, where: 'pc', level: 1 }); go('storage'); await pkSend(w); }", want); time.sleep(6); shot('3-downloading')
        j = wait(idle, 'downloads', 900); say([(x['pack'], x['state'], x['msg']) for x in j]); assert all(x['state'] == 'done' for x in j) and len(j) == 5
        c = wait(lambda: (lambda c: c if c['llama'] and c['kiwix'] else None)(get('mux.json')), 'AI and library to start', 240); say('AI:', c['model'], '| versions', os.listdir(root + '/AI/kiwix-tools-linux'))
        p.goto(U + '#home'); p.reload(); time.sleep(3); shot('4-home')
        for v in ('home', 'tools', 'storage', 'makedrive', 'updates', 'library', 'maps', 'talk', 'chat', 'share', 'vault', 'family', 'bag', 'settings', 'docs'):
            p.evaluate('v => go(v)', v); time.sleep(2.5); shot('5-' + v); t = p.inner_text('#v-' + v) if p.query_selector('#v-' + v) else ''
            if v in ('home', 'tools', 'storage', 'updates', 'maps', 'talk') and any(x in t for x in ('Check the phone', 'Update my reader', 'Prepare a phone', 'Fix this PC', 'ERASES')):
                bad.append(v + ' offers something this version cannot do')
        n = p.evaluate('async () => (new DOMParser().parseFromString(await (await fetch(CFG.kiwix + "/catalog/v2/entries?count=200")).text(), "application/xml")).querySelectorAll("entry").length'); say('books the page sees:', n)
        if n != 4: bad.append('the page sees %d books, not 4' % n)
        hits = p.evaluate('async () => (new DOMParser().parseFromString(await (await fetch(CFG.kiwix + "/search?format=xml&books.filter.lang=eng&pageLength=5&pattern=water")).text(), "application/xml")).querySelectorAll("item").length'); say('search results:', hits)
        if not hits: bad.append('library search found nothing')
        p.evaluate("go('ask')"); time.sleep(1); p.fill('#q', 'How do I make water safe to drink?'); t = time.time(); p.click('#send'); p.wait_for_function("!document.querySelector('#send').disabled", timeout=900000)
        a = p.inner_text('#v-ask'); say('answered in %ds' % (time.time() - t)); print(a[:3000]); shot('6-ask')
        if 'boil' not in a.lower(): bad.append('the answer does not mention boiling')
        # --- a Bugout drive: a real exFAT one that cannot run programs (see linux.yml), with the real programs and the 4B AI on it ---
        p.evaluate("go('makedrive')"); p.wait_for_selector('[data-prep="/media/usb"]', state='attached', timeout=20000); p.evaluate('''() => document.querySelector('[data-prep="/media/usb"]').click()''');   # (folded under "Other drives": it is not a USB one)
        wait(idle, 'the drive to be prepared', 120); wait(lambda: get('mux.json')['drive'], 'the drive', 20); time.sleep(8)
        p.evaluate("async w => { go('storage'); await pkSend(w); }", {i: dict(pc=None, drive=True) for i in ('lib-basics', 'ai-4b', 'map-pn')}); j = wait(idle, 'copies to the drive', 900); say([(x['pack'], x['kind'], x['state'], x['msg']) for x in j]); assert all(x['state'] == 'done' for x in j)
        for v in ('home', 'tools', 'storage', 'makedrive', 'maps', 'updates'):
            p.evaluate('v => go(v)', v); time.sleep(3); shot('7-drive-' + v)
        # --- the vault with the real KeePassXC: a password typed twice in a "terminal" ---
        p.evaluate("go('vault')"); time.sleep(2); p.click('#vGet'); time.sleep(1); p.evaluate('muxReload()');   # (drawn again half way: it must keep waiting)
        wait(lambda: get('mux.json')['keepass'], 'KeePassXC', 300); p.wait_for_selector('#vCreate', timeout=30000); shot('8-vault-new'); p.click('#vCreate'); v = wait(lambda: get('mux.json')['vaultName'], 'the vault', 60); say('vault:', v); p.wait_for_selector('#vOpen', timeout=20000); time.sleep(2); shot('8-vault')
        app = [os.path.join(root, 'Tools/Linux', x) for x in os.listdir(root + '/Tools/Linux')][0]; e = dict(os.environ, APPIMAGE_EXTRACT_AND_RUN='1', QT_QPA_PLATFORM='offscreen')
        good, wrong = [subprocess.run([app, 'cli', 'db-info', '/media/usb/Vault/' + v], input=x + '\n', capture_output=True, text=True, env=e) for x in ('correct horse battery', 'no')]; print(good.stdout, good.stderr[-500:])
        if good.returncode or not wrong.returncode: bad.append('the vault does not open with its password, or opens with another')
        x = subprocess.run('timeout 4 %s/AI/kiwix-tools-linux/*/kiwix-serve --address=0.0.0.0 --port=9977 %s/Knowledge/*.zim' % (root, root), shell=True, capture_output=True, text=True); say('0.0.0.0:', x.returncode, (x.stdout + x.stderr)[-300:])
        # --- sharing and chat, from a "phone" on the network ---
        p.evaluate("go('chat')"); time.sleep(2); p.click('#chShare'); p.wait_for_selector('#meshStop', timeout=20000)
        # The QR and the original stop control are inside Invite people.
        invite = p.locator('details:has(#chStop)')
        if not invite.evaluate('(panel) => panel.open'):
            invite.locator('summary').first.click()
        p.wait_for_selector('#chStop', timeout=20000)
        shot('9-chat-owner'); u = get('mux.json')['share']['url']; say('shared at', u)
        q = b.new_context(viewport=dict(width=390, height=800), locale='es-DO', is_mobile=True).new_page(); q.on('pageerror', lambda e: bad.append('guest page error: %s' % e)); q.goto(u + '#chat'); q.wait_for_selector('#chName', timeout=20000); q.fill('#chName', 'Leo'); q.fill('#chText', '¿Están bien?'); q.click('#chForm button')
        p.wait_for_function("document.querySelector('#chLog').innerText.includes('¿Están bien?')", timeout=15000); time.sleep(1); q.screenshot(path=os.path.join(out, '9-chat-guest.png')); q.evaluate("go('library')"); time.sleep(4); q.screenshot(path=os.path.join(out, '9-library-guest.png'))
        n = q.evaluate('async () => (new DOMParser().parseFromString(await (await fetch(CFG.kiwix + "/catalog/v2/entries?count=200")).text(), "application/xml")).querySelectorAll("entry").length'); say('books the guest sees:', n)
        if n != 4: bad.append('the guest sees %d books, not 4' % n)
        q.evaluate("go('home')"); time.sleep(2); q.screenshot(path=os.path.join(out, '9-home-guest.png')); p.evaluate("go('share')"); time.sleep(2); shot('9-share')
        p.evaluate("go('tools')"); time.sleep(1); p.get_by_text('Eject the drive').first.click(); wait(lambda: not os.path.ismount('/media/usb'), 'eject', 60); time.sleep(5); shot('9-ejected')
        c = wait(lambda: (lambda c: c if c['kiwix'] and c['llama'] else None)(get('mux.json')), 'the engines of this computer', 200); subprocess.run(['mount', '/media/usb'], check=True)
        b.close()
    pids = open(root + '/Mux/data/servers.pid').read().split(); subprocess.run([os.path.expanduser('~/.local/bin/bugout-kit'), '--stop'], check=True); time.sleep(1)
    if any(os.path.exists('/proc/' + x) for x in pids): bad.append('an engine still runs after turning off')
except BaseException:
    failed(); raise
if bad:
    failed(); sys.exit('PROBLEMS:\n' + '\n'.join(bad))

# --- another computer: nothing installed, everything runs from the drive ---
try:
    home = os.path.join(out, '..', 'other-home'); os.makedirs(home); e = dict(os.environ, HOME=home); T1 = time.time(); subprocess.run(['sh', '/media/usb/Bugout Kit (Linux).sh'], env=e, check=True, cwd='/media/usb')
    c = wait(lambda: (lambda c: c if c['llama'] and c['kiwix'] else None)(get('mux.json')), 'AI and library from the drive', 400); say('from the drive:', c['model'], 'ready in %ds' % (time.time() - T1), subprocess.run('du -sh %s/.cache/bugout-kit; findmnt -no OPTIONS /media/usb' % home, shell=True, capture_output=True, text=True).stdout)
    assert c['drive'] and not c['installed'] and c['vaultReady'], c
    q = json.dumps(dict(messages=[dict(role='user', content='Say OK.')], max_tokens=200)).encode(); r = json.loads(urllib.request.urlopen(urllib.request.Request(c['llama'] + '/v1/chat/completions', data=q, headers={'Content-Type': 'application/json'}), timeout=600).read()); say('the AI on the drive answers:', repr(r['choices'][0]['message'])[:200])
    print(subprocess.run(['sh', '/media/usb/Bugout Kit (Linux).sh', '--stop'], env=e, capture_output=True, text=True).stdout); subprocess.run(['umount', '/media/usb'], check=True)
except BaseException:
    for f in ('app.log', 'ai.log', 'library.log'):
        f = os.path.join(home, '.cache/bugout-kit/drive', f); print('=====', f); print(open(f, errors='replace').read()[-3000:] if os.path.exists(f) else 'none')
    raise
say('all good')
