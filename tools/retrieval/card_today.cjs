// The app's keyword match (top 2) on a card question file, same counts as card_possible.cjs.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const root = path.join(__dirname, '..', '..'), rd = p => fs.readFileSync(path.join(root, p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); return js.slice(i, j); };
const scope = { CARDS: JSON.parse(rd('mux/web/cards.json')).cards, ES: JSON.parse(rd('mux/web/cards-es.json')).cards };
const m = vm.runInNewContext([block('const fold =', '\n'), block('function matchCards(', '\n}\n') + '\n}', '(q => matchCards(q, 2).map(c => c.id))'].join('\n'), scope);
const rows = rd('tools/retrieval/' + (process.argv[2] || 'card_questions.tsv')).split('\n').filter(Boolean).map(l => l.split('\t'));
for (const [lg, col] of [['en', 1], ['es', 2]]) { let t1 = 0, t2 = 0, sup = 0, un = 0, ut = 0;
  for (const r of rows) { const ids = r[0].split('|'), p = m(r[col]); if (r[0] === '-') { ut++; if (p.length) un++; continue; } sup++; if (ids.includes(p[0])) t1++; if (p.some(x => ids.includes(x))) t2++; }
  console.log(lg, 'keywords top1', t1, 'top2', t2, 'of', sup, '| unsupported with a card', un, 'of', ut); }
