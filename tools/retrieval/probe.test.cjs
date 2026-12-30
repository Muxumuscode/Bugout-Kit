// The test tool borrows answer() and llm() from index.html piece by piece: a new helper there must not break it. node --test tools/retrieval/probe.test.cjs
const test = require('node:test'), assert = require('node:assert'), http = require('node:http');
const { make, PROFILES } = require('./prompt_probe.cjs');
for (const name of ['phone', 'pc']) test('a question reaches a local AI, ' + name + ' settings', async () => {
  let asked = 0;
  const s = http.createServer((q, r) => { q.resume(); q.on('end', () => { asked++; r.writeHead(200, { 'Content-Type': 'text/event-stream' });
    r.end('data: ' + JSON.stringify({ choices: [{ delta: { content: 'Press hard on the wound.' }, message: { content: 'Press hard on the wound.' } }] }) + '\n\ndata: [DONE]\n\n'); }); });
  await new Promise(ok => s.listen(0, '127.0.0.1', ok));
  try {
    const url = 'http://127.0.0.1:' + s.address().port, p = PROFILES.find(x => x.prof.name === name), h = make(Object.assign({}, p, { url }));
    const R = await h.api.answer('Someone is bleeding badly from the leg', null, { eval: true, prof: p.prof, url, ctx: p.ctx });
    assert.ok(asked > 0, 'the AI was never asked'); assert.notEqual(R.mode, 'aiDown'); assert.match(R.final, /Press hard/);
  } finally { s.close(); s.closeAllConnections(); }
});
