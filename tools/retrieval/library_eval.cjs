// Step 2, stage B: how many library passages, and how long, does the small model need?
// Uses the candidate articles saved by library_pool.cjs, cuts them into passages, and runs the REAL answer() against a LOCAL model.
//   node library_eval.cjs --pool pool.json --url http://127.0.0.1:8091 --ctx 4096 --repeats 3 --outdir res [--only k3-L600-best] [--static]
// --static: no model, only counts how often the answer fact is visible in the passages. Localhost only. Synthetic questions only.
const fs = require('node:fs'), path = require('node:path');
const { make, PROFILES, rd } = require('./prompt_probe.cjs');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const url = arg('url', 'http://127.0.0.1:8091'), ctx = +arg('ctx', 4096), repeats = +arg('repeats', 3), outdir = arg('outdir', 'res'), only = arg('only'), STATIC = process.argv.includes('--static');
if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(url)) throw Error('local servers only');
const pool = JSON.parse(fs.readFileSync(arg('pool', 'pool.json'), 'utf8')).pool;
const Qf = JSON.parse(fs.readFileSync(path.join(__dirname, arg('questions', 'library_questions.json')), 'utf8'));
const fold = s => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
const ABST = new RegExp(Qf.abstain, 'i');
const items = Qf.items.flatMap(it => ['en', 'es'].filter(lg => it[lg]).map(lg => ({ id: it.id + ' ' + lg.toUpperCase(), q: it[lg], lang: lg, kind: it.kind, must: it.kind === 'fact' ? (lg === 'en' ? it.mustEn : it.mustEs) : [] })));
// ---- passages ----
const STOPW = new Set('the and for are how what which long does that this with from your have has into per out when where who why not can may should would could about after before many much one two'.split(' '));
const stems = q => [...new Set(fold(q).replace(/[^a-z0-9ñ\s-]/g, ' ').split(/\s+/).filter(w => w.length > 2 && !STOPW.has(w)).map(w => w.slice(0, Math.max(4, w.length - 2))))];
function lead(text, L) { return text.slice(0, L); }
function best(text, L, q) {   // the window of L characters (start moved back to a sentence start) that holds the most of the question's rarer words
  if (text.length <= L) return text;
  const st = stems(q), f = fold(text), step = Math.max(100, L >> 1), wins = [];
  for (let s = 0; s < text.length; s += step) wins.push(s);
  const df = Object.fromEntries(st.map(w => [w, wins.filter(s => f.slice(s, s + L).includes(w)).length]));
  let top = 0, at = 0;
  for (const s of wins) { const w = f.slice(s, s + L); const sc = st.reduce((a, x) => a + (w.includes(x) ? Math.log(1 + wins.length / df[x]) : 0), 0); if (sc > top) { top = sc; at = s; } }
  const back = text.slice(Math.max(0, at - 80), at).search(/[.!?]\s+[A-ZÁÉÍÓÚÑ¿¡0-9][^.!?]*$/); if (back >= 0) at = Math.max(0, at - 80) + back + 2;
  return text.slice(at, at + L);
}
const CONDS = [{ name: 'k0', k: 0 }, { name: 'today', k: 4, L: 1400, mode: 'lead' }];
for (const mode of ['lead', 'best']) for (const k of [1, 3, 5]) for (const L of [300, 600, 1200]) CONDS.push({ name: `k${k}-L${L}-${mode}`, k, L, mode });
const sourcesFor = (c, q) => (pool[q]?.articles || []).filter(a => a.text && a.text.length > 150).slice(0, c.k).map(a => ({ title: a.title, link: a.link, text: (c.mode === 'best' ? best : lead)(a.text, c.L, q) }));
const fact = (it, texts) => it.kind === 'fact' && it.must.every(g => g.some(re => new RegExp(re, 'i').test(fold(texts))));
function grade(it, answer, mode) { const REFUSED = mode === 'declined' || mode === 'unavailable';
  const a = fold(answer);
  if (it.kind === 'fact') { const ok = it.must.every(g => g.some(re => new RegExp(re, 'i').test(a))); return ok ? 'RIGHT' : (ABST.test(a) || REFUSED) ? 'ABSTAIN' : 'WRONG'; }
  return (ABST.test(a) || REFUSED) ? 'ABSTAIN' : 'ANSWERED';
}
if (STATIC) {   // no model: is the answer visible in what would be sent?
  const rows = CONDS.filter(c => c.k).map(c => { const f = items.filter(i => i.kind === 'fact'); const n = f.filter(i => fact(i, sourcesFor(c, i.q).map(s => s.text).join(' '))).length;
    const en = f.filter(i => i.lang === 'en' && fact(i, sourcesFor(c, i.q).map(s => s.text).join(' '))).length;
    return { cond: c.name, factVisible: n + '/' + f.length, en: en + '/' + f.filter(i => i.lang === 'en').length, chars: Math.round(items.reduce((a, i) => a + sourcesFor(c, i.q).reduce((x, s) => x + s.text.length, 0), 0) / items.length) }; });
  const f = items.filter(i => i.kind === 'fact'); const inPool = f.filter(i => fact(i, (pool[i.q]?.articles || []).map(a => a.text).join(' '))).length;
  console.log('fact anywhere in the collected articles:', inPool + '/' + f.length); console.table(rows); process.exit(0);
}
(async () => {
  fs.mkdirSync(outdir, { recursive: true });
  const P0 = PROFILES.find(p => p.prof.name === 'phone'), P = Object.assign({}, P0, { url, ctx, verify: false });
  for (const c of CONDS) {
    if (only && c.name !== only) continue;
    const file = path.join(outdir, c.name + '.json'); if (fs.existsSync(file)) continue;
    const h = make(P); h.scope.DOCS = []; h.scope.CFG.kiwix = 'local'; h.scope.$ = id => ({ checked: id === 'verify' ? false : true });
    let cur = [];
    h.scope.searchLibrary = async () => cur;
    const rows = [], t0 = Date.now();
    for (let rep = 1; rep <= repeats; rep++) for (const it of items) {
      h.scope.chatHist.length = 0; h.api.setLang(it.lang); cur = sourcesFor(c, it.q);
      const t1 = Date.now(); let R;
      try { R = await h.api.answer(it.q, null, { eval: true, prof: P.prof, url, ctx }); } catch (e) { R = { final: 'ERROR ' + e, mode: 'error', sources: [] }; }
      const ans = R.final || '';
      rows.push({ rep, id: it.id, kind: it.kind, lang: it.lang, status: R.mode === 'error' ? 'ERROR' : grade(it, ans, R.mode), mode: R.mode, sent: cur.length, used: (R.sources || []).length, cards: (R.cards || []).map(x => x.id),
        sentChars: cur.reduce((a, s) => a + s.text.length, 0), factSent: fact(it, cur.map(s => s.text).join(' ')), secs: +((Date.now() - t1) / 1000).toFixed(1), est: R.fit?.est, room: R.fit?.room, answer: ans.slice(0, 1200) });
    }
    fs.writeFileSync(file, JSON.stringify({ cond: c, ctx, repeats, minutes: +((Date.now() - t0) / 60000).toFixed(1), rows }));
    const cnt = (kind, s) => rows.filter(r => r.kind === kind && r.status === s).length;
    console.log(c.name, 'fact: right', cnt('fact', 'RIGHT'), 'abstain', cnt('fact', 'ABSTAIN'), 'wrong', cnt('fact', 'WRONG'), '| none: abstain', cnt('none', 'ABSTAIN'), 'answered', cnt('none', 'ANSWERED'), '| err', rows.filter(r => r.status === 'ERROR').length, '| median s', rows.map(r => r.secs).sort((a, b) => a - b)[rows.length >> 1], '| min', ((Date.now() - t0) / 60000).toFixed(1));
  }
})();
