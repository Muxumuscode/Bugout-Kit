// Combine the hand-picked index with today's search: the top N index passages first, then today's first articles (cut later by the setup's length).
// node library_union.cjs pool_index.json pool_today.json out.json [nIndex=3] [nToday=2]
const fs = require('node:fs'); const [a, b, out, ni = '3', nt = '2'] = process.argv.slice(2);
const A = JSON.parse(fs.readFileSync(a, 'utf8')).pool, B = JSON.parse(fs.readFileSync(b, 'utf8')).pool, pool = {};
for (const q of Object.keys(A)) { const t = (B[q]?.articles || []).filter(x => x.text && x.text.length > 150).slice(0, +nt);
  pool[q] = Object.assign({}, A[q], { articles: [...A[q].articles.slice(0, +ni), ...t] }); }
fs.writeFileSync(out, JSON.stringify({ kiwix: 'union', n: Object.keys(pool).length, pool }));
