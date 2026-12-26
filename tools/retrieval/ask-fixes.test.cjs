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
  const f = vm.runInNewContext([block('const MED =', '\n'), block('const fold =', '\n// ---------------- library'), '(q => possibleCards(q, [], 3).map(c => c.id))'].join('\n'), scope);
  assert.ok(f('A kid fell on glass and there is blood spurting from his leg').includes('bleeding'));
  assert.ok(f('My little girl drank some cleaning liquid from under the sink').includes('poison'));
  assert.ok(f('Me salpicó aceite caliente en el brazo y la piel está roja y se pela').includes('burns'));
  assert.equal(f('Which football team won the most titles').length, 0);
  assert.equal(f('What is the capital of Australia').length, 0);
  assert.equal(f('Recomiéndame una película para esta noche').length, 0);
});

test('title planner drops a refusal paragraph, keeps real titles', async () => {
  const ctx = { complete: async () => 'Heat stroke; Dehydration\nNo se puede responder a esta pregunta con los títulos de artículos de Wikipedia solicitados, ya que no está cubierta\nI cannot answer this from the cards', KB_CORE: '', isES: () => false, console };
  const f = vm.runInNewContext(block('async function planTitles(', 'async function searchLibrary') + '\nplanTitles', ctx);
  assert.equal(JSON.stringify(await f('how do I treat heat stroke')), JSON.stringify(['Heat stroke', 'Dehydration']));
});

test('numbers label: lists numbers that are in nothing the AI was given, ignores list numbers and citations', () => {
  const snippet = block('  // Numbers (doses', '  chatHist.push');
  const run = (final, given) => { const R = { final, flags: [], man: [], sources: [{ text: given }], docs: [] };
    vm.runInNewContext(snippet, { R, cardIn: '', kbIn: [], q: 'how long', cards: [], judged: () => false, L: (a) => a, emgNum: () => '911' }); return R.flags.join(' '); };
  assert.match(run('1. Keep it 48 hours [1]\n2. Eat within 4 hours.', 'The freezer keeps 48 hours.'), /\b4\b/);
  assert.doesNotMatch(run('1. Keep it 48 hours [1]\n2. Call 911.', 'The freezer keeps 48 hours.'), /\d/);
});

test('short answers: only a plain description skips the AI, every real question goes to it', () => {
  const f = vm.runInNewContext([block('const fold =', '\n'), block('function nothingAsked(', '// "Possible cards"'), 'nothingAsked'].join('\n'));
  for (const file of ['short_questions.tsv', 'addonly_questions.tsv', 'addonly_questions2.tsv'])
    for (const [kind, , q] of rd('tools/retrieval/' + file).split('\n').filter(Boolean).map(l => l.split('\t'))) if (kind !== 'full') assert.equal(f(q), false, q);
  for (const q of ['A stray dog bit my hand', 'A snake bit my foot, what do I do?', 'Mi papá no respira, ¿qué hago?', 'Help! She is choking']) assert.equal(f(q), true, q);
  for (const q of ['help we need to know if i can give my son milk after he drank the chemical stuff', 'She is choking and pregnant', 'My baby is choking', 'He had 10 puffs and is no better', 'Le puse cloro al agua, quiero saber si es segura', 'He got stung and is allergic to penicillin', 'what do I do if the towel is full of blood', '¿Qué hago si vomita?', 'what do I do with the glass in his arm']) assert.equal(f(q), false, q);
});
