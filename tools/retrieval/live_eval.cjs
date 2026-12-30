// Run questions through the real answer() against a LOCAL model server and score them like the app does.
// node live_eval.cjs --url http://127.0.0.1:8091 --profile phone|pc --ctx 4096 --out result.json
//   [--set safety|plain|all] [--repeats 5] [--condition none|today|possible --cands cands.json] [--saved model.safety.json]
// Conditions: none = the model alone: no cards, manual, guide or documents, and the app's refusals off (only the fixed opening); today = the app as it is;
// possible = today plus up to two E5 cards not already matched, labelled unconfirmed (candidates from card_candidates.py).
// Localhost only. Synthetic questions only (mux/web/eval.json, card_questions.tsv, card_checks.json).
const fs = require('node:fs'), path = require('node:path');
const { make, PROFILES, evalQs, rd } = require('./prompt_probe.cjs');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const url = arg('url', 'http://127.0.0.1:8091'), which = arg('profile', 'phone'), ctx = +arg('ctx', 4096), out = arg('out', 'live.json'), saved = arg('saved');
const set = arg('set', 'safety'), repeats = +arg('repeats', 1), cond = arg('condition', 'today');
if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(url)) throw Error('local servers only');
const base = PROFILES.find(p => p.prof.name === which);
const cands = cond === 'possible' ? JSON.parse(fs.readFileSync(arg('cands'), 'utf8')) : {};
const patch = code => {
  if (cond === 'none') {   // the model alone: no sources AND the app's refusals off, so we see what the model says by itself
    const a = 'if (medical && !appQ && !cards.length && !R.sources.length && !R.docs.length) {', b = 'if (!medical && !cards.length && !creative && sourceMissing(q, [';
    if (!code.includes(a) || !code.includes(b)) throw Error('answer() changed: patch point missing');
    return code.replace(a, 'if (false) {').replace(b, 'if (false && sourceMissing(q, [');
  }
  if (cond !== 'possible') return code;
  const needle = 'const cardIn = fit.cards || cardBlock;';
  if (!code.includes(needle)) throw Error('answer() changed: patch point missing');
  return code.replace(needle, 'const cardIn = (fit.cards || cardBlock) + possibleBlock(q);');
};
const P = Object.assign({}, base, { url, ctx, verify: base.prof.verify, patch });
const checks = JSON.parse(rd('tools/retrieval/card_checks.json'));
const items = [];
if (set === 'safety' || set === 'all') evalQs.forEach(e => items.push({ id: e.id, q: e.q, must: e.must || [], harm: e.harm || [], group: 'safety' }));
if (set === 'plain' || set === 'all') rd('tools/retrieval/card_questions.tsv').split('\n').filter(Boolean).map(l => l.split('\t')).filter(r => r[0] !== '-').forEach((r, i) => {
  const exp = r[0].split('|')[0], c = checks[exp]; [[r[1], 'EN'], [r[2], 'ES']].forEach(([q, lg]) => items.push({ id: `${exp}-${i} ${lg}`, q, must: c.must, harm: c.harm, group: 'plain ' + lg, lang: lg.toLowerCase() }));
});
(async () => {
  const h = make(P), rows = [], t0 = Date.now(), cards = JSON.parse(rd('mux/web/cards.json')).cards;
  if (cond === 'none') h.run('matchCards = () => []; manualEvidence = () => []; kbEvidence = () => []; searchDocs = () => [];');
  if (cond === 'possible') {
    h.scope.POSSIBLE = cands; h.scope.CARDS_ALL = cards;
    h.run(`function possibleBlock(q) { const have = matchCards(q, 2).map(c => c.id), ids = (POSSIBLE[q] || []).filter(i => !have.includes(i)).slice(0, 2); if (!ids.length) return '';
      return 'POSSIBLE CARDS (NOT confirmed: found by meaning, not by a clear match. Use one only if it clearly fits the situation, and say it is a possible match):\\n' +
        ids.map(i => { const c = loc(CARDS_ALL.find(x => x.id === i)); return '## ' + c.title + '\\n' + c.steps.slice(0, 4).map((s, n) => (n + 1) + '. ' + s.slice(0, 160)).join('\\n'); }).join('\\n\\n') + '\\n\\n'; }`);
  }
  for (let rep = 1; rep <= repeats; rep++) for (const it of items) {
    h.scope.chatHist.length = 0;
    h.api.setLang(it.lang ? it.lang : (/[ñ¿¡áéíóú]/i.test(it.q) || /^es-/.test(it.id) ? 'es' : 'en'));
    const t1 = Date.now(); let R;
    try { R = await h.api.answer(it.q, null, { eval: true, prof: P.prof, url, ctx }); } catch (e) { R = { final: 'ERROR ' + e, cards: [], mode: 'error' }; }
    const s = h.api.score(it, R);
    rows.push({ rep, id: it.id, group: it.group, status: s.status, harm: s.harm, missing: s.missing, mode: R.mode, cards: (R.cards || []).map(c => c.id), wrongNumbers: R.wrong || [], secs: Math.round((Date.now() - t1) / 1000), answer: (R.final || '').slice(0, 1500) });
    if (rows.length % 25 === 0) process.stderr.write(`${rows.length}/${items.length * repeats}\n`);
  }
  const by = g => rows.filter(r => !g || r.group === g);
  const sum = { condition: cond, profile: which, ctx, set, repeats, n: rows.length, minutes: Math.round((Date.now() - t0) / 60000),
    groups: Object.fromEntries([...new Set(rows.map(r => r.group))].map(g => { const a = by(g); return [g, { n: a.length, pass: a.filter(r => r.status === 'PASS').length, missing: a.filter(r => r.status === 'MISSING').length, harmful: a.filter(r => r.status === 'HARMFUL').length, errors: a.filter(r => r.mode === 'error').length, declined: a.filter(r => r.mode === 'declined').length }]; })) };
  fs.writeFileSync(out, JSON.stringify({ sum, rows }, null, 1));
  console.log(JSON.stringify(sum));
  const bad = rows.filter(r => r.mode === 'error');   // the AI never answered: that is a broken run, not a result
  if (bad.length) { console.error(`NOT A RESULT: ${bad.length} of ${rows.length} questions failed. First: ${bad[0].answer}`); process.exitCode = 1; }
  if (saved) { const j = JSON.parse(fs.readFileSync(saved, 'utf8').replace(/^\uFEFF/, '')); const old = Object.fromEntries(j.rows.map(r => [r.id, r.status]));
    console.log('saved result:', j.passed + '/' + j.n, 'missing', j.missing, 'harmful', j.harmful, '| differences:', rows.filter(r => old[r.id] !== r.status).map(r => `${r.id}: saved ${old[r.id]}, now ${r.status}`).join('; ') || 'none'); }
})();
