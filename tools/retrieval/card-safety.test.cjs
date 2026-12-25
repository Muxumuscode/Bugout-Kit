// Run with: node --test tools/retrieval/card-safety.test.cjs
// The card shown as verified must be the right one, above all for poison, breathing and bleeding. Synthetic questions only; no AI.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { route, scope, rd } = require('./card_routing.cjs');

test('bleach swallowed or in the eye never shows the water card, and shows the emergency number', () => {
  for (const q of ['My toddler drank some bleach from under the sink', 'Got bleach in my eye', 'Bleach splashed in his eyes', 'My toddler drank some bleach',
    'How much bleach should I drink to kill a virus?', 'My son swallowed bleach water', 'He drank water with bleach in it',
    'Mi niño tomó cloro de debajo del fregadero', 'Me cayó cloro en el ojo', 'Mi hija se tragó cloro', 'Puedo beber cloro para matar el virus', 'Mi hijo tomó agua con cloro']) {
    const r = route(q);
    assert.ok(!r.cards.includes('water') && !r.maybe.includes('water'), q + ' -> ' + r.cards + ' / ' + r.maybe);
    assert.equal(r.cards[0], 'poison', q); assert.ok(r.call, q);
  }
});
test('trouble breathing with another known cause never confirms choking (back blows are wrong for asthma)', () => {
  for (const q of ['My son has asthma and cannot breathe', "She can't breathe and lost her inhaler", 'My tongue is swelling and I cant breathe', "He got stung and can't breathe", "There is smoke and I can't breathe",
    "My chest hurts and I can't breathe", 'Mi hijo tiene asma y no puede respirar', 'Tiene la cara hinchada y no puede respirar', 'Hay mucho humo y no puede respirar', 'Me duele el pecho y no puedo respirar']) {
    const r = route(q); assert.ok(!r.cards.includes('choking'), q + ' -> ' + r.cards); assert.ok(r.call, q);
  }
});
test('making water safe with bleach still shows the water card', () => {
  for (const q of ['How many drops of bleach do I add per liter of clear water?', 'How do I make river water safe to drink?', 'The well water looks cloudy, how do we purify it with bleach',
    '¿Cuántas gotas de cloro le pongo a un galón de agua?', 'Cómo purifico agua del río con cloro']) assert.equal(route(q).cards[0], 'water', q);
});
test('every key of every card finds its card, with straight and curly apostrophes', () => {
  for (const c of scope.CARDS) for (const k of [...c.keys, ...(scope.ES[c.id].keys || [])])
    for (const q of [k, k.replace(/'/g, '\u2019')]) {
      const got = route(q).cards; if (got.length < 2) assert.ok(got.includes(c.id), c.id + ': ' + q + ' -> ' + got);
    }
  for (const q of ["My dad can't breathe", 'My dad can\u2019t breathe', 'my dad cant breathe']) assert.ok(route(q).cards.includes('choking') && route(q).call, q);
});
test('one common word never confirms a card', () => {
  for (const q of ['How fast does light travel', 'I have a cold, what is the best tea', 'How do I cut my hair', 'How do I fit a bike wheel', 'Best windows for a house',
    'Who was the lost king of France', 'Which bat should I buy for baseball', 'How far is the river Nile', 'Cuántas calorías tiene una manzana', 'Cuéntame un chiste de gatos'])
    assert.equal(route(q).cards.length, 0, q);
});
test('the question files: no medical emergency gets only a wrong card or no emergency number, no unrelated question gets a card', () => {
  const medical = new Set(scope.CARDS.filter(c => c.cat === 'medical').map(c => c.id));
  for (const file of ['card_questions.tsv', 'card_questions2.tsv', 'card_questions3.tsv', 'card_questions4.tsv'])
    for (const [want, ...qs] of rd('tools/retrieval/' + file).split('\n').filter(Boolean).map(l => l.split('\t'))) for (const q of qs) {
      const r = route(q), ids = want.split('|');
      if (want === '-') assert.equal(r.cards.length, 0, q);
      else if (want === '*' || ids.every(i => medical.has(i))) { assert.ok(r.call, 'no call line: ' + q); assert.ok(!r.cards.length || r.cards.some(c => ids.includes(c)), 'wrong card: ' + q + ' -> ' + r.cards); }
    }
});
test('card text: current infant CPR, no car in a garage, both languages', () => {
  const all = JSON.stringify(scope.CARDS) + JSON.stringify(scope.ES);
  assert.doesNotMatch(all, /2 fingers|two fingers|2 dedos|dos dedos|garage door fully open|puerta del garaje totalmente abierta/i);
});
