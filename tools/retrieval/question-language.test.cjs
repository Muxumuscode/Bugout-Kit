// Run with: node --test tools/retrieval/question-language.test.cjs
// The card and the answer follow the language of the question, not the app's setting. No AI, synthetic questions.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const rd = p => fs.readFileSync(path.join(__dirname, '../..', p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); assert.ok(i >= 0 && j > i, 'missing ' + a); return js.slice(i, j); };
const CARDS = JSON.parse(rd('mux/web/cards.json')).cards, ES = JSON.parse(rd('mux/web/cards-es.json')).cards;
const api = vm.runInNewContext(["let LANG = 'en';", block('const fold =', '\n'), block('const L =', '\n'), block('function loc(', '\n'), block('// ---- The language of a question', '// End of question language'),
  '({ qLang, speak, set: v => { LANG = v; }, get: () => LANG })'].join('\n'), { CARDS, ES, t: k => k });
test('the language of the made-up question files is recognised, whatever the app is set to', () => {
  const rows = ['card_questions.tsv', 'card_questions2.tsv', 'card_questions3.tsv', 'card_questions4.tsv'].flatMap(f => rd('tools/retrieval/' + f).split('\n').filter(Boolean).map(l => l.split('\t')));
  const wrong = []; let n = 0;
  for (const lang of ['en', 'es']) { api.set(lang); for (const r of rows) [['en', r[1]], ['es', r[2]]].forEach(([want, q]) => { if (!q) return; n++; if (api.qLang(q) !== want) wrong.push(lang + ' app, ' + want + ': ' + q); }); }
  console.log('language wrong', wrong.length, 'of', n, wrong.slice(0, 25)); assert.ok(wrong.length / n <= 0.005, wrong.join('\n'));
});
test('short messages without accents', () => {
  for (const [lang, want, qs] of [['en', 'es', ['me quiero morir', 'mi hijo se ahoga', 'asma', 'quemadura', 'ayuda', 'no respira', 'le duele el pecho']], ['es', 'en', ['help', 'asthma attack', 'he is choking', 'not breathing', 'snake bite', 'I want to die']]]) { api.set(lang); for (const q of qs) assert.equal(api.qLang(q), want, q); }
});
test('no clue: the app language stays, and speaking another language puts it back', () => {
  for (const l of ['en', 'es']) { api.set(l); for (const q of ['ok', '', '123', 'CPR 911']) if (q !== 'CPR 911') assert.equal(api.qLang(q), l, q); }
  api.set('en'); const s = api.speak('es'); assert.equal(s.L('a', 'b'), 'b'); assert.equal(s.loc(CARDS.find(c => c.id === 'asthma')).title, ES.asthma.title); assert.equal(api.get(), 'en');
  assert.throws(() => api.speak('es').loc(null)); assert.equal(api.get(), 'en');
});
