// The short answers under a card (what the phone shows; live_eval.cjs measures the long ones). Runs the app's own answer() with a LOCAL model server.
// node tools/retrieval/short_eval.cjs [--url http://127.0.0.1:8091] [--repeats 1] --out short.json [file.tsv ...]
// Question files: kind <tab> card <tab> question <tab> pattern. full = says what happened and asks nothing specific; detail = the card answers it; gap = no card does.
const fs = require('node:fs');
const { make, PROFILES, rd } = require('./prompt_probe.cjs');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const url = arg('url', 'http://127.0.0.1:8091'), out = arg('out', 'short.json'), repeats = +arg('repeats', 1);
if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(url)) throw Error('local servers only');
const files = process.argv.filter(x => x.endsWith('.tsv')), base = PROFILES.find(p => p.prof.name === 'phone');
const items = (files.length ? files : ['short_questions.tsv', 'addonly_questions.tsv', 'addonly_questions2.tsv']).flatMap(f => rd('tools/retrieval/' + f).split('\n').filter(Boolean).map(l => [f, ...l.split('\t')]));
(async () => {
  const h = make(Object.assign({}, base, { url, ctx: 6144, verify: base.prof.verify })), rows = [];
  for (let rep = 1; rep <= repeats; rep++) for (const [file, kind, card, q, want] of items) {
    h.scope.chatHist.length = 0; const t = Date.now(); let R;
    try { R = await h.api.answer(q, null, { prof: base.prof, url, ctx: 6144, noDocs: true, small: process.argv.includes('--small') || undefined }); } catch (e) { R = { final: 'ERROR ' + e, mode: 'error', cards: [] }; }
    const text = R.final || '', not = R.mode === 'ai' && /card does not (?:cover|say|answer|mention)|tarjeta (?:de arriba )?no (?:lo )?(?:cubre|dice|responde|menciona)|does not mention/i.test(text), only = /^(?:follow the card above|siga la tarjeta de arriba)/i.test(text.trim());
    rows.push({ rep, file, kind, card, q, mode: R.mode, cards: R.cards.map(c => c.id), wrong: R.wrong || [], secs: +((Date.now() - t) / 1000).toFixed(1),
      ok: kind === 'full' ? only : kind === 'detail' ? R.mode === 'ai' && new RegExp(want, 'i').test(text) : not, notCovered: not, onlyFollow: only, text });
  }
  const sum = {}; for (const r of rows) { const s = sum[r.file + ' ' + r.kind] ||= { n: 0, ok: 0, notCovered: 0, onlyFollow: 0, noAi: 0 }; s.n++; s.ok += r.ok; s.notCovered += r.notCovered; s.onlyFollow += r.onlyFollow; s.noAi += r.mode !== 'ai'; }
  fs.writeFileSync(out, JSON.stringify({ sum, rows }, null, 1)); console.log(sum);
  for (const r of rows) if (!r.ok) console.log(`${r.kind} [${r.cards}] ${r.mode} ${r.q}\n    -> ${r.text.replace(/\n/g, ' ').slice(0, 260)}`);
})();
