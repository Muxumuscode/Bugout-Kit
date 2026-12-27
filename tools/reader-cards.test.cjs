// Run with: node --test tools/reader-cards.test.cjs   (Windows only: it runs the PC app's own Windows PowerShell code)
// "Update my reader" against a stand-in reader that speaks InkMux's USB file protocol (src/network/UsbSerialFileTransfer.cpp).
const { describe, test: one } = require('node:test');
const assert = require('node:assert/strict');
const net = require('node:net'), fs = require('node:fs'), os = require('node:os'), path = require('node:path'), zlib = require('node:zlib');
const { spawn } = require('node:child_process');
const root = path.join(__dirname, '..'), web = path.join(root, 'mux', 'web'), NAMES = ['cards.json', 'cards-es.json', 'emergency.json', 'pack.json'];
const skip = process.platform !== 'win32';
const crc = b => { const o = Buffer.alloc(4); o.writeUInt32LE(zlib.crc32 ? zlib.crc32(b) : 0); return o; };
const ps = script => new Promise(ok => { const p = spawn('powershell', ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-Command', `$ErrorActionPreference='Stop'; . '${path.join(root, 'mux', 'pc', 'reader-cards.ps1')}'; try { ${script} } catch { "FAILED: $($_.Exception.Message)" }`]); let o = ''; p.stdout.on('data', d => o += d); p.stderr.on('data', d => o += d); p.on('close', () => ok(o.trim())); });

function fakeReader({ files = {}, dirs = ['.crossmux'], home = true, cutAfter = 0, badCrc = false, hides = false }) {
  const log = [];
  const server = net.createServer(async sock => {
    let buf = Buffer.alloc(0), wake = null, gone = false; sock.on('error', () => {}); sock.on('close', () => { gone = true; wake && wake(); });
    sock.on('data', d => { buf = Buffer.concat([buf, d]); wake && wake(); });
    const take = async n => { while (buf.length < n) { if (gone) throw new Error('closed'); await new Promise(r => wake = r); } const o = buf.subarray(0, n); buf = buf.subarray(n); return o; };
    const say = t => sock.write(t);
    try {
      for (;;) {
        const head = await take(7), cmd = String.fromCharCode(head[4]), p = (await take(head.readUInt16LE(5))).toString(); assert.equal(head.subarray(0, 4).toString(), 'CMND');
        log.push(cmd + ' ' + p); say('[123] [INF] [MAIN] a log line with ERR: in it\n');
        const size = cmd === 'W' ? (await take(4)).readUInt32LE() : 0;
        if (!home) { say('ERR:not_on_home\n'); continue; }
        if (cmd === 'A' && p.startsWith('/.')) { say(hides ? 'ERR:protected_path\n' : 'ERR:opendir\n'); continue; }
        if (cmd === 'A') { say(`DIR:${p}\n`); const pre = p === '/' ? '/' : p + '/', seen = new Set();
          if (p === '/') dirs.forEach(d => say(`d|${d}\n`));
          for (const f of Object.keys(files)) if (f.startsWith(pre)) { const r = f.slice(pre.length), d = r.split('/')[0]; if (!seen.has(d)) { seen.add(d); say(r.includes('/') ? `d|${d}\n` : `f|${d}|${files[f].length}|0\n`); } }
          say('END\n'); }
        else if (cmd === 'T') { const n = Buffer.alloc(4); n.writeUInt32LE(files[p].length); say('READY\n'); sock.write(Buffer.concat([n, files[p], crc(files[p])])); }
        else if (cmd === 'R') { delete files[p]; say('OK\n'); }
        else if (cmd === 'W') { say('READY\n'); let got = [], left = size, n = 0;
          while (left > 0) { const c = await take(Math.min(256, left)); got.push(Buffer.from(c)); left -= c.length; if (++n % 16 === 0) say(`BUSY:write:${size - left}\n`); if (cutAfter && n >= cutAfter) { sock.destroy(); return; } sock.write(Buffer.from([6])); }
          const d = Buffer.concat(got), want = await take(4); if (badCrc || !crc(d).equals(want)) { say('ERR:crc:expected=1,actual=2\n'); continue; } files[p] = d; say('OK\n'); }
      }
    } catch (e) { /* the PC closed the cable */ }
  });
  return new Promise(ok => server.listen(0, '127.0.0.1', () => ok({ port: server.address().port, files, log, close: () => server.close() })));
}
const send = port => ps(`$c = New-Object Net.Sockets.TcpClient '127.0.0.1', ${port}; $s = $c.GetStream(); $s.ReadTimeout = 500; $pk = Get-CardPack '${web}'; $n = 0; $had = Send-CardsToStream '${web}' $s $pk { $script:n++ }; "OK had=[$had]"; $c.Close()`);
const all = [], test = (...a) => all.push(a);   // run side by side: each starts its own PowerShell
const same = (files, dir) => NAMES.forEach(n => assert.ok(files[dir + '/' + n].equals(fs.readFileSync(path.join(web, n))), n));

test('by cable: every file arrives whole, pack.json last, in the waiting folder', { skip }, async () => {
  const r = await fakeReader({}); const out = await send(r.port); r.close();
  assert.equal(out, 'OK had=[]'); same(r.files, '/bugout-new');
  assert.deepEqual(r.log.filter(l => l[0] === 'W'), NAMES.map(n => 'W /bugout-new/' + n));
});
test('by cable: says what the reader had, and first removes an unfinished copy\'s pack.json', { skip }, async () => {
  const r = await fakeReader({ files: { '/bugout/pack.json': Buffer.from('{"version":"2026-01-02b"}'), '/bugout-new/pack.json': Buffer.from('{}') } }); const out = await send(r.port); r.close();
  assert.equal(out, 'OK had=[2026-01-02b]'); assert.ok(r.log.indexOf('R /bugout-new/pack.json') < r.log.findIndex(l => l[0] === 'W')); same(r.files, '/bugout-new');
});
test('by cable: a reader that hides hidden folders (the normal setting) is known too', { skip }, async () => {
  const r = await fakeReader({ dirs: ['Books'], hides: true }); const out = await send(r.port); r.close();
  assert.equal(out, 'OK had=[]'); same(r.files, '/bugout-new');
});
test('another gadget with the same USB number is left alone', { skip }, async () => {
  const r = await fakeReader({ dirs: ['music'] }); const out = await send(r.port); r.close();
  assert.match(out, /not an InkMux reader/); assert.ok(!r.log.some(l => l[0] === 'W'));
});
test('not on Home, a garbled file and a pulled cable are said plainly, and never leave a pack.json', { skip }, async () => {
  await Promise.all([[{ home: false }, /Home screen/], [{ badCrc: true }, /crc/], [{ cutAfter: 40 }, /unplugged/]].map(async ([o, want]) => {
    const r = await fakeReader(o); const out = await send(r.port); r.close(); assert.match(out, /^FAILED/); assert.match(out, want); assert.ok(!r.files['/bugout-new/pack.json']);
  }));
});
test('by SD card: the files are copied and checked; damaged files in the app are refused', { skip }, async () => {
  const d = fs.mkdtempSync(path.join(os.tmpdir(), 'reader-')); assert.equal(await ps(`Send-CardsToFolder '${web}' '${d}' (Get-CardPack '${web}') $null; 'OK'`), 'OK');
  same(Object.fromEntries(NAMES.map(n => ['/' + n, fs.readFileSync(path.join(d, 'bugout-new', n))])), '');
  const bad = path.join(d, 'web'); fs.mkdirSync(bad); NAMES.forEach(n => fs.copyFileSync(path.join(web, n), path.join(bad, n))); fs.appendFileSync(path.join(bad, 'cards-es.json'), 'x');
  assert.match(await ps(`Get-CardPack '${bad}'`), /cards-es.json in this app is damaged/); fs.rmSync(d, { recursive: true });
});
describe('update my reader', { concurrency: 5 }, () => all.forEach(a => one(...a)));
