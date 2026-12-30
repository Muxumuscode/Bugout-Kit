// The safety results shipped in the download list must be from the test the app has now: a phone ignores older ones and says "not tested". node --test tools/safety-result.test.cjs
const test = require('node:test'), assert = require('node:assert'), fs = require('node:fs'), path = require('node:path');
const J = f => JSON.parse(fs.readFileSync(path.join(__dirname, '..', 'mux', 'web', f), 'utf8'));
test('shipped safety results are from the current safety test', () => {
  const now = J('eval.json').version, found = [];
  (function walk(o) { if (o && typeof o === 'object') { if (o.evalVersion) found.push(o); Object.values(o).forEach(walk); } })(J('catalog.json'));
  assert.ok(found.length, 'the 4B needs a shipped result for phones');
  for (const r of found) { assert.equal(r.evalVersion, now, r.modelId); assert.equal(r.harmful, 0); assert.equal(r.passed + r.missing, r.n); }
});
