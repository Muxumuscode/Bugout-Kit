// Prototype of "possible matches": rank cards by shared word stems (no AI model), scored on "+(process.argv[2]||"card_questions.tsv")+".
// node card_possible.cjs   -> prints top-1/2/3 for supported questions and how many unsupported ones get a list
const fs = require('node:fs'), path = require('node:path'), root = path.join(__dirname, '..', '..');
const rd = p => fs.readFileSync(path.join(root, p), 'utf8').replaceAll('\r', '');
const CARDS = JSON.parse(rd('mux/web/cards.json')).cards, ESJ = JSON.parse(rd('mux/web/cards-es.json')).cards;
const fold = s => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
const STOP = new Set('the a an and or of to in on at is are was be it he she they my his her their i you we this that with for from not no have has had can cant do does did how what when where who why me us him them there here very just into out up down so if but as by too als el la los las un una de del y o en es que se su sus mi con por para al lo le les no ni como cuando donde esta esta estan tiene tienen hay ya muy mas'.split(' '));
const words = s => fold(s).replace(/[^a-z0-9ñ\s]/g, ' ').split(/\s+/).filter(w => w.length > 2 && !STOP.has(w));
const stem = w => w.slice(0, Math.max(4, w.length - 2));
function build(lang) {
  const docs = CARDS.map(c => { const l = lang === 'es' && ESJ[c.id] ? Object.assign({}, c, ESJ[c.id]) : c;
    const head = [l.title, ...(l.keys || [])].concat(lang === 'es' ? (c.keys || []) : []).join(' '), body = [...(l.steps || []), ...(l.dont || []), ...(l.help || [])].join(' ');
    return { id: c.id, head: new Set(words(head).map(stem)), body: new Set(words(body).map(stem)) }; });
  const df = {}; docs.forEach(d => new Set([...d.head, ...d.body]).forEach(s => df[s] = (df[s] || 0) + 1));
  return { docs, idf: s => Math.log(1 + docs.length / (df[s] || 0.5)) };
}
const IDX = { en: build('en'), es: build('es') };
function possible(q, lang, n = 3) {
  const { docs, idf } = IDX[lang], qs = [...new Set(words(q).map(stem))];
  return docs.map(d => ({ id: d.id, s: qs.reduce((a, w) => a + (d.head.has(w) ? 3 * idf(w) : d.body.has(w) ? idf(w) : 0), 0) })).filter(x => x.s > 0).sort((a, b) => b.s - a.s).slice(0, n);
}
module.exports = { possible };
if (require.main === module) {
  const rows = rd('tools/retrieval/' + (process.argv[2] || 'card_questions.tsv')).split('\n').filter(Boolean).map(l => l.split('\t'));
  for (const [lang, col] of [['en', 1], ['es', 2]]) { let t = [0, 0, 0], sup = 0, un = 0, unTot = 0;
    for (const r of rows) { const ids = r[0].split('|'), ranked = possible(r[col], lang, 3).map(x => x.id);
      if (r[0] === '-') { unTot++; if (ranked.length) un++; continue; } sup++;
      [1, 2, 3].forEach((k, i) => { if (ranked.slice(0, k).some(x => ids.includes(x))) t[i]++; }); }
    console.log(lang, 'top1', t[0], 'top2', t[1], 'top3', t[2], 'of', sup, '| unsupported getting a list', un, 'of', unTot); }
}
