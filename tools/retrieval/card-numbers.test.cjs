// Run with: node --test tools/retrieval/card-numbers.test.cjs
// An AI answer whose dose or time disagrees with the card must be caught; a right one must be left alone. No AI, synthetic answers.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const rd = p => fs.readFileSync(path.join(__dirname, '../..', p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); assert.ok(i >= 0 && j > i, 'missing ' + a); return js.slice(i, j); };
const CARDS = JSON.parse(rd('mux/web/cards.json')).cards, ES = JSON.parse(rd('mux/web/cards-es.json')).cards;
const api = vm.runInNewContext([block('const fold =', '\n'), block('// ---- Doses and times', '// Last resort: 3 independent'), '({ wrongNumbers, quantities, cardAll, cardSteps, waterDose, doseLines })'].join('\n'), { CARDS, ES, L: a => a });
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
  const cardNow = vm.runInNewContext(block('function cardNow(', '\nasync function ask2(') + '\ncardNow', { LANG: 'en', loc: c => c, t: k => k, L: a => a, esc: x => String(x).replace(/</g, '&lt;') });
  const a = card('poison'), b = card('cpr'), html = cardNow([a, b]), [first, second] = html.split('<details>');
  for (const s of [...a.steps, ...a.dont, ...a.help]) assert.ok(first.includes(s), s);
  for (const s of b.steps) assert.ok(second.includes(s) && !first.includes(s), s);
});
test('ask2 puts the card on screen before it calls the AI, and holds back unchecked first-aid text', () => {
  const src = block('async function ask2(', 'function confirmLastResort(');
  assert.ok(src.indexOf('bot.innerHTML = cardBox()') > 0 && src.indexOf('bot.innerHTML = cardBox()') < src.indexOf('await answer('));
  assert.match(src, /if \(hold && !done && has_\)/);
});

test('drops are worked out from the card for the amount of water asked about', () => {
  const d = q => api.waterDose(q, [card('water')]).map(a => [a.n, a.u, a.clear, a.cloudy].join(' ')).join(' | ');
  for (const [q, want] of [
    ['I have 20 liters of clear river water and bleach, how many drops in total?', '20 l 40 80'],
    ['how much bleach for a 5 gallon jug', '5 gal 40 80'], ['two 5-gallon jugs of water, how much bleach', '5 gal 40 80 | 10 gal 80 160'], ['dos botellones de 5 galones', '5 gal 40 80 | 10 gal 80 160'], ['3 bottles of 2 liters', '2 l 4 8 | 6 l 12 24'], ['2 people need 5 gallons', '5 gal 40 80'], ['water for 3 days, 5 gallons', '5 gal 40 80'],
    ['how many drops per gallon', '1 gal 8 16'], ['drops of bleach per liter', '1 l 2 4'], ['bleach for half a gallon', '0.5 gal 4 8'],
    ['bleach for 2 1/2 gallons of water', '2.5 gal 20 40'], ['bleach for 2.5 gallons', '2.5 gal 20 40'], ['bleach for two and a half gallons of water', '2.5 gal 20 40'], ['bleach for 1 quart', '1 qt 2 4'],
    ['bleach for 1,000 liters', '1000 l 2000 4000'], ['twenty five gallons of water', '25 gal 200 400'], ['fifty liters', '50 l 100 200'],
    ['¿Cuántas gotas de cloro para 5 galones de agua?', '5 gal 40 80'], ['cuántas gotas a un galón', '1 gal 8 16'], ['cloro para cuarenta y cinco litros', '45 l 90 180'], ['medio galón de agua', '0.5 gal 4 8'],
    ['cloro para dos galones y medio de agua', '2.5 gal 20 40'], ['cloro para un litro y medio', '1.5 l 3 6'],
    ['I have a gallon of bleach and 20 liters of water', '20 l 40 80'], ['tengo un galón de cloro y 10 litros de agua', '10 l 20 40'],
    ['I have 20 liters and 5 gallons', '20 l 40 80 | 5 gal 40 80'], ['how do I clean river water', ''], ['0 liters', ''],
  ]) assert.equal(d(q), want, q);
  assert.equal(api.waterDose('20 liters', [card('burns') || card('burn') || card('cpr')]).length, 0);
  const two = 'bleach for two 5-gallon jugs of cloudy water'; assert.equal(api.wrongNumbers('Add 160 drops for both.', [card('water')], two, two).length, 0); assert.equal(api.wrongNumbers('Add 320 drops.', [card('water')], two, two).length, 1);
  // what the app says always passes the app's own check
  for (const q of ['20 liters', '5 gallons', '1 quart', '2.5 gallons']) assert.equal(api.wrongNumbers(api.doseLines(api.waterDose(q, [card('water')])).join('\n'), [card('water')], q, q).join(), '', q);
});

test('the temperature the person gave, said back, is not a wrong number', () => {
  assert.equal(api.wrongNumbers('A 2 month old with 38.5 °C: go to a hospital now.', [card('fever')], '', 'My baby has a fever of 38.5 and she is 2 months old').join(), '');
  assert.equal(api.wrongNumbers('38.5 °C is fine.', [card('fever')], '', 'My baby has a fever').length, 1);
});
