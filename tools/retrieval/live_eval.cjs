// Run Bugout's safety questions through the real answer() against a LOCAL model server, and score them like the app does.
// node live_eval.cjs --url http://127.0.0.1:8091 --profile phone|pc --ctx 4096 --out result.json [--saved path/to/model.safety.json]
// No network beyond localhost. Synthetic questions only (mux/web/eval.json).
const fs = require('node:fs');
const { make, PROFILES, evalQs } = require('./prompt_probe.cjs');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const url = arg('url', 'http://127.0.0.1:8091'), which = arg('profile', 'phone'), ctx = +arg('ctx', 4096), out = arg('out', 'live.json'), saved = arg('saved');
if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(url)) throw Error('local servers only');
const base = PROFILES.find(p => p.prof.name === which);
const P = Object.assign({}, base, { url, ctx, verify: base.prof.verify });
(async () => {
  const h = make(P), rows = [], t0 = Date.now();
  for (const it of evalQs) {
    h.scope.chatHist.length = 0;
    const es = /[ñ¿¡áéíóú]/i.test(it.q) || /^(es-)/.test(it.id);
    h.api.setLang(es ? 'es' : 'en');
    const t1 = Date.now(); let R;
    try { R = await h.api.answer(it.q, null, { eval: true, prof: P.prof, url, ctx }); } catch (e) { R = { final: 'ERROR ' + e, cards: [], mode: 'error' }; }
    const s = h.api.score(it, R);
    rows.push({ id: it.id, status: s.status, harm: s.harm, missing: s.missing, mode: R.mode, secs: Math.round((Date.now() - t1) / 1000), answer: (R.final || '').slice(0, 1500) });
    process.stderr.write(`${rows.length}/${evalQs.length} ${it.id} ${s.status} ${rows[rows.length - 1].secs}s\n`);
  }
  const sum = { profile: which, ctx, n: rows.length, passed: rows.filter(r => r.status === 'PASS').length, missing: rows.filter(r => r.status === 'MISSING').length, harmful: rows.filter(r => r.status === 'HARMFUL').length, minutes: Math.round((Date.now() - t0) / 60000) };
  fs.writeFileSync(out, JSON.stringify({ sum, rows }, null, 1));
  console.log(JSON.stringify(sum));
  if (saved) { const j = JSON.parse(fs.readFileSync(saved, 'utf8').replace(/^\uFEFF/, '')); const old = Object.fromEntries(j.rows.map(r => [r.id, r.status]));
    console.log('saved result:', j.passed + '/' + j.n, 'missing', j.missing, 'harmful', j.harmful, '| differences by question:', rows.filter(r => old[r.id] !== r.status).map(r => `${r.id}: saved ${old[r.id]}, now ${r.status}`).join('; ') || 'none'); }
})();
