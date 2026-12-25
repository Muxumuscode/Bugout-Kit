// Runs the app's own possibleCards() (extracted from index.html) on a card question file.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const root = path.join(__dirname, '..', '..'), rd = p => fs.readFileSync(path.join(root, p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); return js.slice(i, j); };
const scope = { CARDS: JSON.parse(rd('mux/web/cards.json')).cards, ES: JSON.parse(rd('mux/web/cards-es.json')).cards };
const f = vm.runInNewContext([block('const fold =', '\n'), block('const CARD_STOP', '\n// ---------------- library'), '(q => possibleCards(q, [], 3).map(c => c.id))'].join('\n'), scope);
for (const file of process.argv.slice(2)) { const rows = rd('tools/retrieval/' + file).split('\n').filter(Boolean).map(l => l.split('\t'));
  for (const [lg, col] of [['en', 1], ['es', 2]]) { let hit = 0, sup = 0, un = 0, ut = 0;
    for (const r of rows) { const p = f(r[col]); if (r[0] === '-') { ut++; if (p.length) un++; continue; } sup++; if (p.some(x => r[0].split('|').includes(x))) hit++; }
    console.log(file, lg, 'right card in the list', hit, 'of', sup, '| unrelated questions given a list', un, 'of', ut); } }
