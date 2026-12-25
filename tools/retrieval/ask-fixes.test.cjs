// Run with: node --test tools/retrieval/ask-fixes.test.cjs
// Checks the Ask fixes: possible cards, title filter, duplicate articles, and the index search. Synthetic questions only; no servers.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const rd = p => fs.readFileSync(path.join(__dirname, '../..', p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); assert.ok(i >= 0 && j > i, 'missing ' + a); return js.slice(i, j); };

test('possible cards: plain words find the card, unrelated questions get none', () => {
  const scope = { CARDS: JSON.parse(rd('mux/web/cards.json')).cards, ES: JSON.parse(rd('mux/web/cards-es.json')).cards };
  const f = vm.runInNewContext([block('const fold =', '\n'), block('const CARD_STOP', '\n// ---------------- library'), '(q => possibleCards(q, [], 3).map(c => c.id))'].join('\n'), scope);
  assert.ok(f('A kid fell on glass and there is blood spurting from his leg').includes('bleeding'));
  assert.ok(f('My little girl drank some cleaning liquid from under the sink').includes('poison'));
  assert.ok(f('Mi niña se tomó un líquido de limpieza que estaba debajo del fregadero').includes('poison'));
  assert.equal(f('What is the capital of Australia').length, 0);
  assert.equal(f('Recomiéndame una película para esta noche').length, 0);
});

test('title planner drops a refusal paragraph, keeps real titles', async () => {
  const ctx = { complete: async () => 'Heat stroke; Dehydration\nNo se puede responder a esta pregunta con los títulos de artículos de Wikipedia solicitados, ya que no está cubierta\nI cannot answer this from the cards', KB_CORE: '', isES: () => false, console };
  const f = vm.runInNewContext(block('async function planTitles(', 'async function searchLibrary') + '\nplanTitles', ctx);
  assert.equal(JSON.stringify(await f('how do I treat heat stroke')), JSON.stringify(['Heat stroke', 'Dehydration']));
});

test('library index: word match finds the passage that holds the answer', () => {
  const ctx = { fold: s => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '') };
  const api = vm.runInContext ? vm.runInNewContext(block('let LIBIX', 'async function buildLibIndex') + block('function libIndexSearch(', 'async function searchLibrary') + '({ set: v => { LIBIX = v; }, libTok, libIndexSearch })', ctx) : null;
  const ps = [{ title: 'Hurricanes', text: 'A hurricane has sustained winds of 74 mph or higher.' }, { title: 'Bread', text: 'Sourdough bread needs flour water and time to rise.' }];
  const docs = ps.map(p => api.libTok(p.title + ' ' + p.text)), df = new Map(), tf = docs.map(d => { const m = new Map(); d.forEach(w => m.set(w, (m.get(w) || 0) + 1)); return m; });
  tf.forEach(m => m.forEach((_, w) => df.set(w, (df.get(w) || 0) + 1)));
  api.set({ state: 'ready', ps, tf, df, len: docs.map(d => d.length), avg: docs.reduce((a, d) => a + d.length, 0) / docs.length });
  assert.equal(api.libIndexSearch('what wind speed makes a storm a hurricane', 1)[0].title, 'Hurricanes');
  assert.equal(api.libIndexSearch('qwertyuiop', 3).length, 0);
});

test('numbers label: lists numbers that are in nothing the AI was given, ignores list numbers and citations', () => {
  const snippet = block('  // Numbers (doses', '  chatHist.push');
  const run = (final, given) => { const R = { final, flags: [], man: [], sources: [{ text: given }], docs: [] };
    vm.runInNewContext(snippet, { R, cardIn: '', kbIn: [], q: 'how long', L: (a) => a, emgNum: () => '911' }); return R.flags.join(' '); };
  assert.match(run('1. Keep it 48 hours [1]\n2. Eat within 4 hours.', 'The freezer keeps 48 hours.'), /\b4\b/);
  assert.doesNotMatch(run('1. Keep it 48 hours [1]\n2. Call 911.', 'The freezer keeps 48 hours.'), /\d/);
});
