// Run with: node --test tools/retrieval/card-numbers.test.cjs
// An AI answer whose dose or time disagrees with the card must be caught; a right one must be left alone. No AI, synthetic answers.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const rd = p => fs.readFileSync(path.join(__dirname, '../..', p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); assert.ok(i >= 0 && j > i, 'missing ' + a); return js.slice(i, j); };
const CARDS = JSON.parse(rd('mux/web/cards.json')).cards, ES = JSON.parse(rd('mux/web/cards-es.json')).cards;
const api = vm.runInNewContext([block('const fold =', '\n'), block('// ---- Doses and times', '// Last resort: 3 independent'), '({ wrongNumbers, quantities, cardAll, cardSteps })'].join('\n'), { CARDS, ES, L: a => a });
const set = JSON.parse(rd('tools/retrieval/card_numbers.json')), card = id => CARDS.find(c => c.id === id);
module.exports = { api, CARDS, ES, card };
test('right answers are left alone', () => { for (const [id, q, a] of set.ok) assert.equal(api.wrongNumbers(a, [card(id)], q).join(), '', a); });
test('wrong doses and times are caught', () => { const miss = set.bad.filter(([id, q, a]) => !api.wrongNumbers(a, [card(id)], q).length).map(x => x[2]); assert.deepEqual(miss, []); });
test('a card never disagrees with itself, in either language', () => {
  for (const c of CARDS) for (const x of [c, Object.assign({}, c, ES[c.id])]) assert.equal(api.wrongNumbers(api.cardSteps(x), [c], '').join('; '), '', c.id);
});
test('no card, or a card without doses: nothing is judged here', () => {
  assert.equal(api.wrongNumbers('Take 500 mg', [], '').length, 0);
  assert.equal(api.wrongNumbers('A 20,000 mAh bank lasts 8 hours', [card('power')], '').length, 0);
});
