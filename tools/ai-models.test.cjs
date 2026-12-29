// Run with: node --test tools/ai-models.test.cjs
// The list of AI models lives in four places (Windows, Linux, the phone and the download list): they must agree, and the 2B,
// which failed the safety questions, must never be picked or offered again.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const rd = p => fs.readFileSync(path.join(__dirname, '..', p), 'utf8').replaceAll('\r', '');
const packs = JSON.parse(rd('mux/web/catalog.json')).packs, ai = packs.filter(p => p.cat === 'ai'), live = ai.filter(p => !p.retired && !p.phoneOnly), phone = ai.filter(p => !p.retired);
const file = p => p.files[0].path.split('/').pop();
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];

test('Windows, Linux and the download list pick the same models with the same memory', () => {
  const want = live.map(p => [file(p), p.needGB]).sort();
  const ps = [...rd('drive/AI/pick.ps1').matchAll(/File = '([^']+)';\s*NeedGB = ([\d.]+)/g)].map(m => [m[1], +m[2]]).sort();
  const py = [...rd('mux/linux/bugout-kit.py').split('TIERS = [')[1].split(']')[0].matchAll(/'([^']+\.gguf)', ([\d.]+)/g)].map(m => [m[1], +m[2]]).sort();
  assert.deepEqual(ps, want); assert.deepEqual(py, want);
  const sh = [...rd('drive/AI/ask-bugout.sh').matchAll(/^\s*pick (\S+\.gguf)/gm)].map(m => m[1]).sort(); assert.deepEqual(sh, want.map(w => w[0]));
});

test('the phone picks only models that are still offered', () => {
  const kt = [...rd('android/app/src/main/java/io/github/muxumuscode/bugoutmux/Engines.kt').matchAll(/Tier\("([^"]+)"/g)].map(m => m[1]);
  assert.ok(kt.length); kt.forEach(f => assert.ok(phone.some(p => file(p) === f), f));
  for (const p of ai.filter(p => p.phoneOnly)) assert.ok(kt.includes(file(p)), p.id);
});

test('the faster setting is tied to the exact 9B file in the download list', () => {
  assert.ok(rd('drive/AI/pick.ps1').includes('.Length -eq ' + ai.find(p => p.id === 'ai-9b').size + ')'));
});

test('a retired model is never the best one, never in a preset, and shows only where it still is', () => {
  const cut = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i); assert.ok(i >= 0 && j > i, a); return js.slice(i, j); };
  const code = [cut('const pkSt =', '\n'), cut('const pkUser =', '\n'), cut('function pkBestAI', '\n}\n') + '\n}', cut('function pkPreset', '\n}\n') + '\n}'].join('\n');
  const run = (budget, state, call) => vm.runInNewContext(code + '\n(' + call + ')', { PK: { cat: packs, info: { hw: { budget }, drive: {}, state } }, pkOk: () => true, savedCountry: () => 'US', langWanted: () => true });
  assert.equal(run(3, [], 'pkBestAI()'), undefined); assert.equal(run(200, [], 'pkBestAI()').id, 'ai-35b'); assert.equal(run(5, [], 'pkBestAI()').id, 'ai-4b');
  assert.ok(!run(5, [], 'pkUser()').some(p => p.retired || p.phoneOnly)); assert.ok(!run(200, [], "Object.keys(pkPreset('both', 3))").includes('ai-2b'));
  const have = [{ id: 'ai-2b', pc: { have: 'yes', bytes: 1 }, drive: { have: 'no', bytes: 0 } }];
  assert.ok(run(5, have, 'pkUser()').some(p => p.id === 'ai-2b')); assert.equal(JSON.stringify(run(5, have, "pkPreset('both', 3)['ai-2b']")), '{"pc":true,"drive":false}');   // kept until the person removes it
});
