// The questions both the app and an e-paper reader (InkMux) must answer with the same card. Prints one line per question:
//   question <tab> the app's confirmed cards in order, comma separated (empty = none) <tab> "app" when only the app can know
// It runs the app's own search on every question file here, so there is no list of answers to keep up to date.
// "app": the answer comes from a sugar reading or an age in the question ("her sugar is 42"), which the reader does not read.
// InkMux's test/bugout runs these through the reader's own search. Usage: node tools/retrieval/reader_cases.cjs > cases.tsv
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const { scope, rd } = require('./card_routing.cjs');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const a = js.indexOf('const fold ='), b = js.indexOf('\n// A question is medical when', a);
if (a < 0 || b < 0) throw new Error('the card search was not found in index.html');
const code = js.slice(a, b), ask = src => vm.runInNewContext(src + '\n(q => matchCards(q, 99).map(c => c.id))', { ...scope });
const full = ask(code), plainOnly = ask(code.replace('plain(q) + sugarReading(q) + childAge(q)', 'plain(q)'));
if (code.indexOf('plain(q) + sugarReading(q) + childAge(q)') < 0) throw new Error('cardText changed: update reader_cases.cjs and the reader');
const questions = new Set();
for (const f of fs.readdirSync(__dirname).filter(f => /^(card|short)_questions\d*\.tsv$/.test(f)).sort())
  for (const line of rd('tools/retrieval/' + f).split('\n').filter(Boolean)) line.split('\t').slice(f.startsWith('short') ? 2 : 1).filter(Boolean).forEach(q => questions.add(q));
for (const c of scope.CARDS) for (const x of [c, scope.ES[c.id]]) { questions.add(x.title); (x.keys || []).forEach(k => questions.add(k)); }
const cases = [...questions].map(q => { const want = full(q); return [q, want.join(','), want.join() === plainOnly(q).join() ? '' : 'app']; });
module.exports = { cases };
if (require.main === module) process.stdout.write(cases.map(c => c.join('\t')).join('\n') + '\n');
