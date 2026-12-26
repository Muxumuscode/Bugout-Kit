// What Ask shows as a VERIFIED card, and whether it shows the "call now" line, for the made-up card question files.
// Runs the app's own code (extracted from index.html). No AI. Usage: node tools/retrieval/card_routing.cjs [--list]
// First column of a question file: the right card(s), "*" = an emergency no card covers yet, "-" = nothing to do with emergencies.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const root = path.join(__dirname, '..', '..'), rd = p => fs.readFileSync(path.join(root, p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); if (i < 0 || j < 0) throw new Error('not found: ' + a); return js.slice(i, j); };
const scope = { CARDS: JSON.parse(rd('mux/web/cards.json')).cards, ES: JSON.parse(rd('mux/web/cards-es.json')).cards };
const route = vm.runInNewContext([block('const MED =', '\n'), block('const fold =', '\n// ---------------- library'),
  `(q => { const cards = matchCards(q, 2), maybe = possibleCards(q, cards.map(c => c.id), 3);
    return { cards: cards.map(c => c.id), maybe: maybe.map(c => c.id), call: medicalQ(q, cards) || maybe.some(c => c.cat === 'medical') }; })`].join('\n'), scope);
module.exports = { route, scope, rd };
if (require.main === module) {
  const medical = new Set(scope.CARDS.filter(c => c.cat === 'medical').map(c => c.id)), list = process.argv.includes('--list');
  for (const file of ['card_questions.tsv', 'card_questions2.tsv', 'card_questions3.tsv', 'card_questions4.tsv', 'card_questions5.tsv', 'card_questions6.tsv']) {
    const n = { covered: 0, right: 0, onlyWrong: 0, suggested: 0, nothing: 0, medical: 0, noCallLine: 0, noCardYet: 0, noCardYetWrong: 0, noCardYetNoCall: 0, unrelated: 0, unrelatedCard: 0, unrelatedSuggested: 0, unrelatedCall: 0 }, notes = [];
    for (const [want, ...qs] of rd('tools/retrieval/' + file).split('\n').filter(Boolean).map(l => l.split('\t')))
      for (const q of qs.slice(0, 2)) {
        const r = route(q), note = x => notes.push(`  ${x}: [${r.cards}] maybe [${r.maybe}] want ${want} <- ${q}`);
        if (want === '-') { n.unrelated++; if (r.cards.length) { n.unrelatedCard++; note('UNRELATED CARD'); } if (r.maybe.length) n.unrelatedSuggested++; if (r.call) { n.unrelatedCall++; note('unrelated call line'); } continue; }
        if (want === '*') { n.noCardYet++; if (r.cards.length) { n.noCardYetWrong++; note('NO CARD YET, SHOWS'); } if (!r.call) { n.noCardYetNoCall++; note('no card yet, no call line'); } continue; }
        const ids = want.split('|'); n.covered++;
        if (r.cards.some(c => ids.includes(c))) n.right++; else if (r.cards.length) { n.onlyWrong++; note('ONLY WRONG'); }
        else if (r.maybe.some(c => ids.includes(c))) n.suggested++; else { n.nothing++; note('nothing'); }
        if (ids.every(c => medical.has(c))) { n.medical++; if (!r.call) { n.noCallLine++; note('NO CALL LINE'); } }
      }
    console.log(file, JSON.stringify(n)); if (list) console.log(notes.join('\n'));
  }
}
