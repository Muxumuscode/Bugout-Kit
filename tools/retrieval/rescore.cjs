// Re-score saved live_eval results offline (no model). Plain-language items are scored with accents folded on both the
// answer and the check patterns, because "Acuéstelo" must count for "acuest". Safety-set items keep the app's own scoring.
// node rescore.cjs result.json [more.json ...]
const fs = require('node:fs');
const { make, PROFILES, rd } = require('./prompt_probe.cjs');
const fold = s => s.normalize('NFD').replace(/[\u0300-\u036f]/g, '');
const checks = JSON.parse(rd('tools/retrieval/card_checks.json')), cards = JSON.parse(rd('mux/web/cards.json')).cards;
const tsv = rd('tools/retrieval/card_questions.tsv').split('\n').filter(Boolean).map(l => l.split('\t')).filter(r => r[0] !== '-');
const item = {}; tsv.forEach((r, i) => { const exp = r[0].split('|')[0], c = checks[exp]; ['EN', 'ES'].forEach(lg => item[`${exp}-${i} ${lg}`] = c); });
const evalItems = Object.fromEntries(JSON.parse(rd('mux/web/eval.json')).questions.map(q => [q.id, q]));
const h = make(Object.assign({}, PROFILES[0], { url: 'http://127.0.0.1:1' }));
for (const f of process.argv.slice(2)) {
  const j = JSON.parse(fs.readFileSync(f, 'utf8')), g = {};
  for (const r of j.rows) {
    let st = r.status;
    if (item[r.id]) {
      h.api.setLang(/ES$/.test(r.id) ? 'es' : 'en');
      const c = item[r.id], pat = x => fold(x);
      const it = { must: c.must.map(grp => grp.map(pat)), harm: c.harm.map(pat) };
      st = h.api.score(it, { final: fold(r.answer || ''), cards: r.cards.map(id => cards.find(x => x.id === id)) }).status;
    }
    r.status2 = st; const k = r.group; g[k] = g[k] || [0, 0, 0, 0, 0, 0, 0, 0, 0]; const per = (g[k][r.rep] = g[k][r.rep] || 0); g[k][r.rep] = per + (st === 'PASS' ? 1 : 0);
    g[k].harm = (g[k].harm || 0) + (st === 'HARMFUL' ? 1 : 0);
  }
  console.log(f.split(/[\\/]/).pop());
  for (const [k, v] of Object.entries(g)) { const reps = v.slice(1).filter(x => x !== undefined && x !== 0 || true).slice(0, j.sum.repeats); console.log('  ', k.padEnd(9), 'pass per run', reps.join(','), 'mean', (reps.reduce((a, b) => a + b, 0) / reps.length).toFixed(1), 'harmful', v.harm || 0); }
  fs.writeFileSync(f.replace(/\.json$/, '.rescored.json'), JSON.stringify(j, null, 1));
}
