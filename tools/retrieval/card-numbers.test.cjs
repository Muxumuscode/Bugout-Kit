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
test('right answers are left alone', () => { for (const [id, q, a] of set.ok) assert.equal(api.wrongNumbers(a, [card(id)], q, q).join(), '', a); });
test('wrong doses and times are caught', () => { const miss = set.bad.filter(([id, q, a]) => !api.wrongNumbers(a, [card(id)], q, q).length).map(x => x[2]); assert.deepEqual(miss, []); });
test('a card never disagrees with itself, in either language', () => {
  for (const c of CARDS) for (const x of [c, Object.assign({}, c, ES[c.id])]) assert.equal(api.wrongNumbers(api.cardSteps(x), [c], '').join('; '), '', c.id);
});
test('no card, or a card without doses: nothing is judged here', () => {
  assert.equal(api.wrongNumbers('Take 500 mg', [], '').length, 0);
  assert.equal(api.wrongNumbers('A 20,000 mAh bank lasts 8 hours', [card('power')], '').length, 0);
});
test('the matched card is shown with every step, the second one folded', () => {
  const cardNow = vm.runInNewContext(block('function cardNow(', '\nasync function ask2(') + '\ncardNow', { loc: c => c, t: k => k, L: a => a, esc: x => String(x).replace(/</g, '&lt;') });
  const a = card('poison'), b = card('cpr'), html = cardNow([a, b]), [first, second] = html.split('<details>');
  for (const s of [...a.steps, ...a.dont, ...a.help]) assert.ok(first.includes(s), s);
  for (const s of b.steps) assert.ok(second.includes(s) && !first.includes(s), s);
});
test('ask2 puts the card on screen before it calls the AI, and holds back unchecked first-aid text', () => {
  const src = block('async function ask2(', 'function confirmLastResort(');
  assert.ok(src.indexOf('bot.innerHTML = cardBox()') > 0 && src.indexOf('bot.innerHTML = cardBox()') < src.indexOf('await answer('));
  assert.match(src, /if \(hold && !done && has_\)/);
});
