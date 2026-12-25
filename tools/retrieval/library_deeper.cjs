// Step 3: "ask for a deeper search". First pass = 3 passages of 600 characters (the Step 2 setup). The model is told it may reply
// "SEARCH: 3 to 6 key words" if the excerpts do not hold the answer; then the library word search runs with those words and the model answers again.
//   node library_deeper.cjs --pool pool.json --kiwix http://127.0.0.1:8092 --url http://127.0.0.1:8091 --ctx 4096 --repeats 3 --out deep.json
// Compare with k3-L600-lead (one pass) and k5-L600-lead (more passages up front) from library_eval.cjs. Localhost only; synthetic questions only.
const fs = require('node:fs'), path = require('node:path');
const { make, PROFILES } = require('./prompt_probe.cjs');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const url = arg('url', 'http://127.0.0.1:8091'), kiwix = arg('kiwix', 'http://127.0.0.1:8092'), ctx = +arg('ctx', 4096), repeats = +arg('repeats', 3), out = arg('out', 'deep.json');
for (const u of [url, kiwix]) if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(u)) throw Error('local servers only');
const pool = JSON.parse(fs.readFileSync(arg('pool', 'pool.json'), 'utf8')).pool;
const Qf = JSON.parse(fs.readFileSync(path.join(__dirname, arg('questions', 'library_questions.json')), 'utf8')), ABST = new RegExp(Qf.abstain, 'i');
const fold = s => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
const items = Qf.items.flatMap(it => ['en', 'es'].map(lg => ({ id: it.id + ' ' + lg.toUpperCase(), q: it[lg], lang: lg, kind: it.kind, must: it.kind === 'fact' ? (lg === 'en' ? it.mustEn : it.mustEs) : [] })));
const unent = s => s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'");
const strip = h => unent(h.replace(/<(script|style|nav|table|sup)\b[\s\S]*?<\/\1>/gi, ' ').replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
const L = 600, DEEP = '\nIf the excerpts do not contain the answer, reply with ONLY this line and nothing else: SEARCH: followed by 3 to 6 key words in English that would find it. Otherwise answer normally.';
const first = q => (pool[q]?.articles || []).filter(a => a.text && a.text.length > 150).slice(0, 3).map(a => ({ title: a.title, link: a.link, text: a.text.slice(0, L) }));
async function deeper(words, lang, skip) {   // the library's word search, one language, top articles not already used
  const x = await (await fetch(`${kiwix}/search?format=xml&books.filter.lang=${lang === 'es' ? 'spa' : 'eng'}&pageLength=6&pattern=${encodeURIComponent(words)}`)).text(), res = [];
  for (const m of x.matchAll(/<item>([\s\S]*?)<\/item>/g)) { const link = (m[1].match(/<link>([^<]*)<\/link>/) || [])[1]; if (!link || skip.has(link) || res.length >= 3) continue;
    const t = strip(await (await fetch(link.startsWith('http') ? link : kiwix + link)).text()); if (t.length > 150) res.push({ title: unent((m[1].match(/<title>([^<]*)<\/title>/) || [])[1] || 'Article'), link, text: t.slice(0, L) }); }
  return res;
}
const grade = (it, a, mode) => { a = fold(a); const ref = mode === 'declined' || mode === 'unavailable';
  if (it.kind === 'fact') return it.must.every(g => g.some(re => new RegExp(re, 'i').test(a))) ? 'RIGHT' : (ABST.test(a) || ref) ? 'ABSTAIN' : 'WRONG'; return (ABST.test(a) || ref) ? 'ABSTAIN' : 'ANSWERED'; };
(async () => {
  const P0 = PROFILES.find(p => p.prof.name === 'phone'), P = Object.assign({}, P0, { url, ctx, verify: false, patch: c => { const a = "'QUESTION: ' + q + '\\n' + rules + (P.brief || '') }];"; if (!c.includes(a)) throw Error('answer() changed'); return c.replace(a, "'QUESTION: ' + q + '\\n' + rules + (P.brief || '') + DEEPTXT }];"); } });
  const h = make(P); h.scope.DOCS = []; h.scope.CFG.kiwix = 'local'; h.scope.$ = id => ({ checked: id === 'verify' ? false : true });
  let cur = []; h.scope.searchLibrary = async () => cur; h.scope.DEEPTXT = '';
  const rows = [], t0 = Date.now();
  for (let rep = 1; rep <= repeats; rep++) for (const it of items) {
    h.scope.chatHist.length = 0; h.api.setLang(it.lang); const t1 = Date.now();
    cur = first(it.q); h.scope.DEEPTXT = DEEP; let R, deep = null, kw = '';
    try { R = await h.api.answer(it.q, null, { eval: true, prof: P.prof, url, ctx }); const m = /^\s*(?:\*\*)?SEARCH:\s*(.+)$/im.exec(R.final || '');
      if (m) { kw = m[1].replace(/[*"`]/g, '').trim().slice(0, 80); cur = await deeper(kw, it.lang, new Set(cur.map(s => s.link))); h.scope.DEEPTXT = ''; h.run('relevant = () => true;');
        deep = cur.length; R = await h.api.answer(it.q, null, { eval: true, prof: P.prof, url, ctx }); h.run('relevant = (q, text) => { const qt = [...new Set(terms(q))].map(w => w.slice(0, Math.max(4, w.length - 2))), s = fold(text), lead = s.slice(0, 200); if (!qt.length) return false; const hits = qt.filter(w => s.includes(w)).length; return hits >= Math.min(2, qt.length) || qt.some(w => w.length >= 5 && lead.includes(w)); };'); } }
    catch (e) { R = { final: 'ERROR ' + e, mode: 'error' }; }
    const ans = R.final || ''; rows.push({ rep, id: it.id, kind: it.kind, status: R.mode === 'error' ? 'ERROR' : grade(it, ans, R.mode), mode: R.mode, deep, kw, stillSearch: /^\s*(?:\*\*)?SEARCH:/im.test(ans), secs: +((Date.now() - t1) / 1000).toFixed(1), answer: ans.slice(0, 1200) });
  }
  fs.writeFileSync(out, JSON.stringify({ cond: { name: 'deep' }, ctx, repeats, minutes: +((Date.now() - t0) / 60000).toFixed(1), rows }));
  const c = (k, s) => rows.filter(r => r.kind === k && r.status === s).length / repeats;
  console.log('deep: right', c('fact', 'RIGHT'), 'abstain', c('fact', 'ABSTAIN'), 'wrong', c('fact', 'WRONG'), '| none: refused', c('none', 'ABSTAIN'), 'answered', c('none', 'ANSWERED'), '| asked for deeper search', rows.filter(r => r.deep !== null).length / repeats, 'of 30 per run | still SEARCH after 2nd pass', rows.filter(r => r.stillSearch).length, '| err', rows.filter(r => r.status === 'ERROR').length, '| min', ((Date.now() - t0) / 60000).toFixed(1));
})();
