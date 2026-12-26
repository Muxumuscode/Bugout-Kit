// Run with: node --test tools/card-pack.test.cjs
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), os = require('node:os'), path = require('node:path');
const { describe, problem, write, NAMES } = require('./make-card-pack.cjs');
const web = path.join(__dirname, '..', 'mux', 'web');
const copy = () => { const d = fs.mkdtempSync(path.join(os.tmpdir(), 'cardpack-')); for (const n of [...NAMES, 'pack.json']) fs.copyFileSync(path.join(web, n), path.join(d, n)); return d; };

test('pack.json matches the card files', () => assert.equal(problem(web), ''));
test('the pack is small enough for the reader (512 KB a card file, 128 KB for the numbers)', () => {
  for (const f of describe(web).files) assert.ok(f.bytes <= (f.name === 'emergency.json' ? 128 : 512) * 1024, f.name);
});
test('a changed Spanish file is noticed, and needs a new version', () => {
  const d = copy(); fs.appendFileSync(path.join(d, 'cards-es.json'), ' ');
  assert.match(problem(d), /does not match/); assert.throws(() => write(d), /version did not go up/);
  const f = path.join(d, 'cards.json'), t = fs.readFileSync(f, 'utf8'); fs.writeFileSync(f, t.replace(/"version": *"[^"]+"/, '"version": "2099-01-01"'));
  assert.equal(write(d).version, '2099-01-01'); assert.equal(problem(d), ''); fs.rmSync(d, { recursive: true });
});
test('English and Spanish have the same cards', () => {
  const rd = n => JSON.parse(fs.readFileSync(path.join(web, n), 'utf8')).cards;
  assert.deepEqual(Object.keys(rd('cards-es.json')).sort(), rd('cards.json').map(c => c.id).sort());
});
