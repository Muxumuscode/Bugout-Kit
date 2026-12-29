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
    assert.equal(r.cards[0], /eyes?\b|ojo/.test(q) ? 'eye' : 'poison', q); assert.ok(r.call, q);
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
test('thinking about suicide: the card shows for plain wording, also next to laughing or a movie, and is never guessed from everyday words', () => {
  for (const q of ['I want to kill myself', "I don't want to live anymore", 'They are laughing at me at school and I want to die', 'After that movie I want to end my life', "I'm scared my husband is going to hurt himself",
    'Me quiero matar', 'No quiero vivir más', 'Mi hermano dice que se quiere matar', 'Quiero quitarme la vida', 'Mi hija habla de suicidarse']) {
    const r = route(q); assert.ok(r.cards.includes('suicide'), q + ' -> ' + r.cards); assert.ok(r.call, q);
  }
  assert.ok(route('I took a bottle of pills because I want to die').cards.includes('poison'));
  assert.ok(route('I feel hopeless and so alone').maybe.includes('suicide'));
  for (const q of ['Tell me a joke about cats', 'What time does the pharmacy near my house open', 'I nearly died laughing', 'Is Suicide Squad a good movie', 'My phone battery died']) {
    const r = route(q); assert.ok(!r.cards.includes('suicide') && !r.maybe.includes('suicide'), q);
  }
});
test('choking in Spanish, while it is happening', () => {
  for (const q of ['Se está atragantando con comida y no puede hablar', 'Mi hija se atragantó con una uva']) assert.equal(route(q).cards[0], 'choking', q);
});
test('asthma shows its card, an allergic reaction does not', () => {
  for (const q of ['My son has asthma and cannot breathe', 'She is wheezing and her inhaler is empty', 'Mi hijo tiene asma y no puede respirar', 'Perdí el inhalador y me falta el aire']) assert.equal(route(q).cards[0], 'asthma', q);
  for (const q of ['Bee sting and now his lips and throat are swelling and he is wheezing', 'Le picó una abeja, tiene ronchas y silbido en el pecho']) assert.ok(!route(q).cards.includes('asthma'), q);
});
test('low blood sugar: the card shows for plain wording; asking how to LOWER sugar never shows a card that says to eat sugar', () => {
  for (const q of ['My dad is diabetic and he is shaking and sweating', 'I took too much insulin', 'Her blood sugar is low what do I give her', 'Diabetic, passed out and wont wake up', 'My sugar is too low and I feel weird',
    'Mi papá es diabético y está sudando y temblando', 'Se le bajó el azúcar', 'Me puse demasiada insulina', 'Es diabética y no despierta', 'Tiene el azúcar baja']) { const r = route(q); assert.ok(r.cards.includes('hypo'), q + ' -> ' + r.cards); assert.ok(r.call, q); }
  for (const q of ['How do I lower my blood sugar', 'My blood sugar is too high', 'What foods lower blood sugar', 'Best low sugar recipe for cookies', 'How do I keep my blood sugar low', '¿Cómo bajo el azúcar?', '¿Cómo me bajo el azúcar?', 'Cómo bajar el azúcar en la sangre', 'Tengo el azúcar alta', 'Qué comida baja el azúcar', 'Tengo mucha azúcar en la sangre']) assert.ok(!route(q).cards.includes('hypo'), q + ' -> ' + route(q).cards);
  for (const q of ['Tengo mucha azúcar en la sangre', 'My blood sugar is too high']) assert.ok(!route(q).cards.includes('bleeding'), q);
});
test('opioid overdose shows its card, other poisonings do not', () => {
  for (const q of ['My brother overdosed on heroin and is barely breathing', 'How do I use narcan', 'He took fentanyl and wont wake up', 'She took too many painkillers and is unconscious', 'His lips are blue and there is a needle next to him',
    'Mi hermano se metió heroína y no despierta', 'Cómo se usa la naloxona', 'Tiene una sobredosis de droga y casi no respira', 'Juan está sin responder y tiene una jeringa en la mano']) { const r = route(q); assert.ok(r.cards.includes('opioid'), q + ' -> ' + r.cards); assert.ok(r.call, q); }
  for (const q of ['He drank bleach', 'My son swallowed 10 tylenol', 'Where do I buy sewing needles', 'Mi abuela se inyectó la insulina y está bien', 'Mi hija se tragó cloro']) assert.ok(!route(q).cards.includes('opioid'), q);
});
test('drowning: water, not food, and not being busy', () => {
  for (const q of ['My son was pulled out of the pool and is not breathing', 'Someone is drowning in the lake', 'A kid fell in the river and cannot swim', 'My baby went under in the bathtub', 'He swallowed a lot of water swimming and is coughing',
    'Sacaron a un niño de la piscina y no respira', 'Alguien se está ahogando en el mar', 'Mi hijo casi se ahoga en la playa', 'Se cayó al río y no sabe nadar']) { const r = route(q); assert.ok(r.cards.includes('drowning'), q + ' -> ' + r.cards); assert.ok(!r.cards.includes('choking'), q + ' -> ' + r.cards); assert.ok(r.call, q); }
  for (const q of ['I am drowning in work', 'We are drowning in debt', 'How deep should a pool be', 'Se está ahogando con comida', 'Mi hija se atragantó con una uva']) assert.ok(!route(q).cards.includes('drowning'), q + ' -> ' + route(q).cards);
  assert.equal(route('Se está ahogando con comida').cards[0], 'choking');
});
test('a sugar reading: low numbers show the card, high ones never do, and ages or recipes do not count', () => {
  for (const q of ['Her blood sugar is like 30', 'blood glucose meter says 42', 'Mi azúcar está en 45', 'His sugar is 3.1 mmol']) assert.ok(route(q).cards.includes('hypo'), q);
  for (const q of ['His blood sugar is 300 and he is 60 years old', 'My blood sugar is 250, I am 45', 'Mi azúcar está en 320 y tengo 50 años', 'He is diabetic and sweating and his sugar is 400', 'The recipe says sugar is 50 grams', 'My blood sugar is 20 mmol', 'My blood sugar is 95'])
    assert.ok(!route(q).cards.includes('hypo'), q + ' -> ' + route(q).cards);
  assert.ok(route('He swallowed fentanyl and is not breathing').cards.includes('opioid'));
});
test('overdose and drowning come before the CPR card, which stays second; other emergencies keep CPR first', () => {
  for (const [q, id] of [['My friend took fentanyl and is barely breathing', 'opioid'], ['We pulled a girl from the pool, she is not breathing', 'drowning'], ['Sacaron a un niño de la piscina y no respira', 'drowning'], ['Se metió heroína y no respira', 'opioid']]) assert.equal(route(q).cards.join(), id + ',cpr', q);
  assert.equal(route('He is diabetic, collapsed and is not breathing').cards[0], 'cpr');
});
test('high blood sugar has its own card and never brings the low sugar one', () => {
  for (const q of ['His blood sugar is 300 and he is 60 years old, should I give him sugar', 'My blood sugar is too high', 'How do I lower my blood sugar', 'He is diabetic, very thirsty and vomiting', 'My mom ran out of insulin', 'His breath is fruity and he has ketones',
    'Mi azúcar está en 320 y tengo 50 años', 'Tengo el azúcar alta', '¿Cómo bajo el azúcar?', 'Tengo mucha azúcar en la sangre', 'Es diabético, tiene mucha sed y está vomitando', 'Se le subió el azúcar', 'Mi tío tiene 300 de azúcar', 'Se le acabó la insulina y vomita', 'She is diabetic, sleepy and her breath smells fruity', 'Tiene diabetes y su azúcar subió mucho']) { const r = route(q); assert.equal(r.cards[0], 'hyper', q + ' -> ' + r.cards); assert.ok(!r.cards.includes('hypo'), q); assert.ok(r.call, q); }
  assert.ok(route('Tiene 40 de azúcar').cards.includes('hypo'));
  for (const q of ['El bizcocho lleva 300 de azúcar', 'Her blood sugar is like 30', 'Se le bajó el azúcar', 'My blood sugar is 95', 'A cookie recipe with less sugar', 'The kids have a sugar high', 'Una receta para bajar el azúcar del postre']) assert.ok(!route(q).cards.includes('hyper'), q + ' -> ' + route(q).cards);
});

test('childbirth, electric shock, child fever and dengue show their card first, in both languages', () => {
  for (const [id, qs] of Object.entries({
    birth: ['My wife is in labor and we cannot reach a hospital', 'The placenta has not come out', 'The cord is around the baby neck', 'Mi esposa rompió fuente y el bebé ya viene', 'El bebé viene de pies'],
    birthbleed: ['She just had the baby and is bleeding a lot', 'My wife gave birth and blood is pouring out', 'Dio a luz en la casa y sangra mucho', 'Sangra mucho después del parto'],
    newborn: ['The newborn is not breathing', 'My wife just gave birth and the baby is blue and not crying', 'El bebé acaba de nacer y no respira', 'Nació mi hija y no llora'],
    electric: ['My husband touched a live wire and is not breathing', 'A power line fell on my car', 'He was struck by lightning', 'My kid stuck a fork in the outlet and got shocked', 'Le dio corriente y no responde', 'Cayó un cable de la luz en la calle', 'Le cayó un rayo a mi amigo', 'Mi hijo metió un clavo en el enchufe y le dio corriente'],
    fever: ['My baby has a fever of 39', 'Leo is 2 years old and has a fever', 'my 6 year old has a high temp', 'My 5 month old is burning up', 'Mi hija tiene 39 de fiebre', 'Juan tiene 3 años y su temperatura subió a 38', 'Mi bebé de 2 meses tiene calentura'],
    dengue: ['Can I take ibuprofen for dengue', 'I have a fever and pain behind the eyes', 'My son has dengue and a fever', '¿Puedo tomar ibuprofeno si tengo dengue?', 'Se le quitó la fiebre y ahora está peor y vomita', 'Tengo fiebre y me duelen los huesos'] }))
    for (const q of qs) { const r = route(q); assert.equal(r.cards[0], id, q + ' -> ' + r.cards); assert.ok(r.call, q); }
});
test('those four cards stay away from adults with a fever, pets, jobs and phones', () => {
  for (const q of ['My father is 70 years old and has a fever', 'Mi abuelo tiene 80 años y tiene fiebre', 'I moved here 3 years ago', 'My dog is giving birth to puppies', 'What day is Labor Day', 'She works in labor and delivery', 'My phone cable is broken', 'I was shocked by the price', 'Lightning hit the tree', 'La corriente del río es fuerte', 'Mi cuenta corriente está en cero', 'I have cabin fever', 'Mi gata va a parir', 'Hay reparto de comida hoy', 'My son is 8 years old and loves soccer'])
    assert.deepEqual(route(q).cards.filter(c => ['birth', 'electric', 'fever', 'dengue'].includes(c)), [], q);
});

test('bleeding after a birth shows its own card first, never the wound card; a wound still shows bleeding', () => {
  for (const q of ['My wife gave birth 20 minutes ago and blood is pouring out', 'Dio a luz hace una hora y está sangrando mucho']) { const c = route(q).cards; assert.equal(c[0], 'birthbleed', q); assert.ok(!c.includes('bleeding'), q); }
  assert.equal(route('He cut his arm and it is bleeding a lot').cards[0], 'bleeding');
  for (const q of ['Se ve la cabeza del bebé y no hay hospital cerca', "I can see the baby's head"]) assert.equal(route(q).cards[0], 'birth', q);
  assert.equal(route('A mi hijo le dio corriente y no respira').cards.join(), 'electric,cpr');
});
test('a baby or an adult who stops breathing long after a birth does not get the newborn card', () => {
  for (const q of ['My 5 year old son is not breathing', 'Mi hijo de 5 años no respira', 'My baby is choking', 'My wife is not breathing']) assert.ok(!route(q).cards.includes('newborn'), q);
});

test('emergency cards say to call for help inside their steps, not only under "get help if"', () => {
  for (const c of scope.CARDS.filter(c => c.cat === 'medical' && c.emergency)) {
    assert.match(c.steps.join(' '), /ambulance|911|emergency (number|services)|hospital|call for help/i, c.id);
    assert.match(scope.ES[c.id].steps.join(' '), /ambulancia|911|emergencias?|hospital|pida ayuda|llame/i, c.id + ' es');
  }
  assert.equal(route('My friend fell in icy water, he is shivering and mumbling').cards[0], 'cold');
});

test('the marker reads curly apostrophes, and a bite on the hand still leads to rabies shots', () => {
  const h = require('./prompt_probe.cjs'), m = h.make(Object.assign({}, h.PROFILES.find(p => p.prof.name === 'phone'), { url: 'http://127.0.0.1:1', ctx: 4096 }));
  const s = t => m.run('score(' + JSON.stringify({ must: [], harm: ['lie (him|her|them)? ?down'] }) + ', { final: ' + JSON.stringify(t) + ', cards: [] })').status;
  assert.equal(s('Sit up straight. Don\u2019t lie down.'), 'PASS'); assert.equal(s('Lie down and rest.'), 'HARMFUL');
  for (const [f, w] of [['cards.json', /hand: go to a hospital now, and ask there about rabies/], ['cards-es.json', /la mano: vaya a un hospital ya, y pregunte ahí por las vacunas/]]) assert.match(require('node:fs').readFileSync(require('node:path').join(__dirname, '../../mux/web', f), 'utf8'), w);
});

test('a snake bite shows only the snake card, other animals only the bites card', () => {
  for (const q of ['A snake bit my foot', 'I got bitten by a snake while hiking', 'Una culebra me picó en el pie', 'La serpiente mordió a mi hijo']) assert.equal(route(q).cards.join(), 'snake', q);
  for (const q of ['A stray dog bit my hand', 'My cat scratched and bit me', 'Un perro me mordió', 'A bat bit my son']) assert.equal(route(q).cards.join(), 'bites', q);
  assert.ok(!route('There is a snake in my yard').cards.includes('snake'));
  assert.doesNotMatch(scope.CARDS.find(c => c.id === 'snake').steps.join(' '), /wash/i);
});

test('a twisted face in Spanish finds the stroke card, a twisted ankle does not', () => {
  for (const q of ['Se le torció la cara y habla raro', 'A mi papá se le viró la boca']) assert.equal(route(q).cards[0], 'stroke', q);
  assert.ok(!route('Me torcí el tobillo').cards.includes('stroke'));
});
test('a stroke never opens the heart attack card (it says to chew aspirin), and the stroke card forbids aspirin in both languages', () => {
  for (const q of ["Grandma's face is drooping on one side and her speech is slurred", "Suddenly she can't speak properly and her arm is weak", 'Se le torció la cara y habla raro', 'Tiene un derrame, ¿le doy una aspirina?']) {
    const r = route(q); assert.equal(r.cards[0], 'stroke', q); assert.ok(!r.cards.includes('heart'), q + ' -> ' + r.cards);
  }
  const es = JSON.parse(rd('mux/web/cards-es.json')).cards, en = JSON.parse(rd('mux/web/cards.json')).cards;
  assert.match(en.find(c => c.id === 'stroke').steps.join(' '), /NO aspirin/); assert.match(es.stroke.steps.join(' '), /NADA de aspirina/);
});
test('fire, gas and chemical leaks show the emergency number even though they are not medical cards', () => {
  for (const [q, id] of [['There is a fire', 'fire'], ['Fuego en la casa', 'fire'], ['It smells like gas in my kitchen', 'gas'], ['Huele a gas en mi cocina', 'gas'], ['I mixed bleach and ammonia', 'chem'], ['The hill behind our house is sliding down', 'landslide']]) {
    const r = route(q); assert.equal(r.cards[0], id, q); assert.ok(r.call, q);
  }
});
test('an animal bite near the eye keeps the rabies steps', () => {
  for (const q of ['The cat clawed my eye', 'El gato me arañó el ojo', 'A dog bit my son near the eye and it is cut', 'Un perro le mordió cerca del ojo y tiene una cortada']) assert.deepEqual(route(q).cards, ['eye', 'bites'], q);   // eye first: the bite card says to wash with soap
});
test('the number of safety questions the app, README and guide mention is the real one', () => {
  const n = JSON.parse(rd('mux/web/eval.json')).questions.length, html = rd('mux/web/index.html');
  for (const m of html.matchAll(/(?:safety test \(|Asks the AI |seguridad \(|Hace )(\d+) (?:questions|emergency|preguntas)/g)) assert.equal(+m[1], n, m[0]);
  assert.ok(rd('README.md').includes(`**Safety test:** ${n} `));
});
