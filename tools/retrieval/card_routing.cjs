// What Ask shows as a VERIFIED card, and whether it shows the "call now" line, for the made-up card question files.
// Runs the app's own matchCards() and MED pattern (extracted from index.html). No AI. Usage: node tools/retrieval/card_routing.cjs
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const root = path.join(__dirname, '..', '..'), rd = p => fs.readFileSync(path.join(root, p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); if (i < 0 || j < 0) throw new Error('not found: ' + a); return js.slice(i, j); };
const scope = { CARDS: JSON.parse(rd('mux/web/cards.json')).cards, ES: JSON.parse(rd('mux/web/cards-es.json')).cards };
const f = vm.runInNewContext([block('const MED =', '\n'), block('const fold =', '\n// "Possible cards"'),
  '(q => ({ cards: matchCards(q, 2).map(c => c.id), med: MED.test(q) }))'].join('\n'), scope);
const medical = new Set(scope.CARDS.filter(c => c.cat === 'medical').map(c => c.id));
const n = { related: 0, right: 0, wrong: 0, none: 0, medical: 0, noCallLine: 0, unrelated: 0, unrelatedCard: 0 }, wrong = [];
for (const file of ['card_questions.tsv', 'card_questions2.tsv', 'card_questions3.tsv'])
  for (const [want, ...qs] of rd('tools/retrieval/' + file).split('\n').filter(Boolean).map(l => l.split('\t')))
    for (const q of qs.slice(0, 2)) {
      const r = f(q);
      if (want === '-') { n.unrelated++; if (r.cards.length) n.unrelatedCard++; continue; }
      const ids = want.split('|'); n.related++;
      if (r.cards.some(c => ids.includes(c))) n.right++; else if (r.cards.length) { n.wrong++; wrong.push(`${r.cards} (want ${want}) <- ${q}`); } else n.none++;
      if (ids.every(c => medical.has(c))) { n.medical++; if (!r.med) n.noCallLine++; }
    }
console.log(n); console.log('Wrong verified card only:\n' + wrong.join('\n'));
