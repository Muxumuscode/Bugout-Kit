// Run with: node --test tools/retrieval/pointer.test.cjs
// The small phone AI only points: whatever it replies, the person reads lines that exist in the card, the manual or a book, word for word.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { make, PROFILES } = require('./prompt_probe.cjs');
const phone = PROFILES.find(p => p.prof.name === 'phone');
function app(reply) {
  const h = make(Object.assign({}, phone, { url: 'http://127.0.0.1:1', ctx: 4096 })); h.asked = [];
  h.scope.CFG.model = 'LFM3-1.7B (finds the line)'; h.scope.ask1 = async (m, max, temp, extra) => { h.asked.push({ m, extra }); if (reply instanceof Error) throw reply; return reply; };
  h.run('stream = async (m, on, max, temp, url, extra) => ask1(m, max, temp, extra)');
  return h;
}
const card = id => JSON.parse(require('node:fs').readFileSync(require('node:path').join(__dirname, '../../mux/web/cards.json'), 'utf8')).cards.find(c => c.id === id);

test('under a card it shows the card\'s own lines, in the order it chose', async () => {
  const h = app('4, 1'), R = await h.api.answer('My 6 month old baby is choking, do I do the Heimlich?', null, { noDocs: true }), c = card('choking');
  assert.equal(R.final, 'Closest lines on the card:\n- ' + c.steps[3] + '\n- ' + c.steps[0]);
  assert.match(h.asked[0].extra.grammar, /^root ::= num ", " num\nnum ::= "1" \| "2"/); assert.equal(h.asked.length, 1);
});
test('text it makes up never reaches the person', async () => {
  for (const reply of ['Give 25 mg of Benadryl', '0', '99, 120', '', new Error('stopped')]) {
    const R = await app(reply).api.answer('She ate peanuts and her face is swelling, how much Benadryl do I give her?', null, { noDocs: true });
    assert.doesNotMatch(R.final, /benadryl|25 mg/i, String(reply)); assert.match(R.final, /outer thigh/);   // the whole card
    assert.equal(R.mode, 'cardonly');
  }
});
test('with no card it points at the manual and says where the line is from', async () => {
  const h = app('1, 2'), R = await h.api.answer('How do I turn on low power in the app?', null, { noDocs: true });
  assert.match(R.final, /^Closest lines found:\n- .+ \(app manual\)/); const said = R.final.split('\n')[1].replace(/^- | \([^()]*\)$/g, '');
  assert.ok(h.scope.MANUAL.join('\n').replaceAll('**', '').includes(said), said);
});
test('nothing to point at, or a request to write: it says so and is never called', async () => {
  for (const [q, want] of [['How do I remove my own appendix?', /Not covered/], ['Write a poem about the sea', /does not write or chat/], ['What is the capital of Mongolia?', /./]]) {
    const h = app('1, 2'), R = await h.api.answer(q, null, { noDocs: true }); assert.match(R.final, want); assert.equal(h.asked.length, 0, q); }
});
test('the lines fit in its memory, and bigger models still write', async () => {
  const h = app('1, 2'); h.scope.long = 'The generator needs fuel and oil every day to run well. '.repeat(2000);
  const n = h.run("pointLines('how much oil does the generator need', [['x', long]]).reduce((a, l) => a + l[1].length, 0)"); assert.ok(n > 500 && n <= 8000, String(n));
  for (const [m, yes] of [['LFM3-1.7B (finds the line)', true], ['Qwen3.5-4B (good)', false], ['Qwen3.5-9B (strong)', false], ['', false]]) { h.scope.CFG.model = m; assert.equal(h.run('pointer()'), yes, m); }
});
