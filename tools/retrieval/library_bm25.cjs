// Step 2c control: the same hand-picked passages searched by plain word matching (BM25), no model and no download.
// node library_bm25.cjs corpus3.json library_questions2.json pool_bm25.json     Writes the top 5 passages per question in the pool format.
const fs = require('node:fs'), path = require('node:path');
const [cf, qf, out] = process.argv.slice(2);
const P = JSON.parse(fs.readFileSync(cf, 'utf8')).passages, Q = JSON.parse(fs.readFileSync(path.join(__dirname, qf), 'utf8')).items;
const STOP = new Set('the and for are how what which long does that this with from your have has into per out when where who why not can may should would could about after before many much one two is it of to in on at a an or el la los las un una de del en con por para que como cual cuanto cuanta es son se mi me si'.split(' '));
const fold = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
const stem = w => w.length > 5 ? w.slice(0, w.length - 2) : w;
const tok = s => fold(s).replace(/[^a-z0-9ñ]+/g, ' ').split(' ').filter(w => w.length > 1 && !STOP.has(w)).map(stem);
const docs = P.map(p => tok((p.title || '') + ' ' + p.text)), N = docs.length, avg = docs.reduce((a, d) => a + d.length, 0) / N, df = new Map(), tf = docs.map(d => { const m = new Map(); d.forEach(w => m.set(w, (m.get(w) || 0) + 1)); return m; });
tf.forEach(m => m.forEach((_, w) => df.set(w, (df.get(w) || 0) + 1)));
const pool = {};
for (const it of Q) for (const lg of ['en', 'es']) { if (!it[lg]) continue; const q = it[lg], qt = [...new Set(tok(q))];
  const sc = docs.map((d, i) => qt.reduce((s, w) => { const f = tf[i].get(w) || 0; if (!f) return s; const idf = Math.log(1 + (N - df.get(w) + .5) / (df.get(w) + .5)); return s + idf * f * 2.2 / (f + 1.2 * (.25 + .75 * d.length / avg)); }, 0));
  const top = sc.map((s, i) => [s, i]).sort((a, b) => b[0] - a[0]).slice(0, 5).map(x => x[1]);
  pool[q] = { id: it.id, lg, titles: [], articles: top.map(i => ({ title: P[i].title, link: P[i].link, text: P[i].text })) }; }
fs.writeFileSync(out, JSON.stringify({ kiwix: 'bm25', n: Object.keys(pool).length, pool }));
