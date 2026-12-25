// Step 4: weak sources. Does a stronger "not in my sources" check help? Replays the SAVED answers of one library_eval.cjs setup (k3-L600-lead) and
// asks what would have happened if a check had replaced some answers with "not in my sources". Two checks:
//   numbers: the answer states a number that appears in none of the passages (no model, free)
//   judge:   the model is asked once per question "do these passages contain the answer? YES/NO" (one extra short model call)
// node library_gate.cjs --pool pool.json --res step2-2b/k3-L600-lead.json --url http://127.0.0.1:8091 --out gate.json     Localhost only.
const fs = require('node:fs'), path = require('node:path');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const url = arg('url'), pool = JSON.parse(fs.readFileSync(arg('pool'), 'utf8')).pool, res = JSON.parse(fs.readFileSync(arg('res'), 'utf8'));
if (url && !/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(url)) throw Error('local servers only');
const Qf = JSON.parse(fs.readFileSync(path.join(__dirname, arg('questions', 'library_questions.json')), 'utf8')), ABST = new RegExp(Qf.abstain, 'i');
const fold = s => s.toLowerCase().normalize('NFD').replace(/[̀-ͯ]/g, '');
const byId = Object.fromEntries(Qf.items.flatMap(it => ['en', 'es'].map(lg => [it.id + ' ' + lg.toUpperCase(), { q: it[lg], kind: it.kind, must: it.kind === 'fact' ? (lg === 'en' ? it.mustEn : it.mustEs) : null, lg }])));
const L = res.cond.L || 600, k = res.cond.k || 3;
const src = q => (pool[q]?.articles || []).filter(a => a.text && a.text.length > 150).slice(0, k).map(a => a.text.slice(0, L));
const grade = (it, a, mode) => { a = fold(a); const ref = mode === 'declined' || mode === 'unavailable';
  if (it.must) return it.must.every(g => g.some(re => new RegExp(re, 'i').test(a))) ? 'RIGHT' : (ABST.test(a) || ref) ? 'ABSTAIN' : 'WRONG'; return (ABST.test(a) || ref) ? 'ABSTAIN' : 'ANSWERED'; };
const nums = a => [...new Set((fold(a).replace(/\[[^\]]*\]/g, ' ').replace(/^\s*\d+[.)]\s/gm, ' ').match(/\d+(?:[.,]\d+)?/g) || []))];
async function judge(q, texts) {
  const r = await fetch(url + '/v1/chat/completions', { method: 'POST', headers: { 'Content-Type': 'application/json' }, body: JSON.stringify({ temperature: 0, max_tokens: 4, chat_template_kwargs: { enable_thinking: false },
    messages: [{ role: 'user', content: 'EXCERPTS:\n' + texts.map((t, i) => `[${i + 1}] ${t}`).join('\n\n') + '\n\nQUESTION: ' + q + '\nDo the excerpts state the answer to the question? Reply with only YES or NO.' }] }) });
  const j = await r.json(); return /^\s*yes/i.test((j.choices?.[0]?.message?.content || '').replace(/<think>[\s\S]*?(<\/think>|$)/g, '')); }
(async () => {
  const J = {}; if (url) for (const id of Object.keys(byId)) J[id] = src(byId[id].q).length ? await judge(byId[id].q, src(byId[id].q)) : false;
  const tally = { base: {}, numbers: {}, judge: {} }; const add = (g, s) => tally[g][s] = (tally[g][s] || 0) + 1; const flagged = { numbers: { RIGHT: 0, WRONG: 0, ANSWERED: 0, ABSTAIN: 0 }, judge: { RIGHT: 0, WRONG: 0, ANSWERED: 0, ABSTAIN: 0 } };
  for (const r of res.rows) { const it = byId[r.id], st = grade(it, r.answer || '', r.mode), texts = fold(src(it.q).join(' ')); add('base', st);
    const nflag = nums(r.answer || '').some(n => !texts.includes(n)) && st !== 'ABSTAIN'; add('numbers', nflag ? 'ABSTAIN' : st); if (nflag) flagged.numbers[st]++;
    if (url) { const jflag = !J[r.id] && st !== 'ABSTAIN'; add('judge', jflag ? 'ABSTAIN' : st); if (jflag) flagged.judge[st]++; } }
  const reps = res.repeats, f = o => Object.fromEntries(Object.entries(o).map(([a, b]) => [a, +(b / reps).toFixed(1)]));
  console.log(JSON.stringify({ setup: res.cond.name, per_run_counts: { base: f(tally.base), numbers: f(tally.numbers), judge: url ? f(tally.judge) : null }, flagged_answers_per_run: { numbers: f(flagged.numbers), judge: url ? f(flagged.judge) : null },
    judgeYesButFactMissing: url ? Object.keys(J).filter(id => J[id] && byId[id].must && !byId[id].must.every(g => g.some(re => new RegExp(re, 'i').test(fold(src(byId[id].q).join(' ')))))).length : null,
    judgeNoButFactPresent: url ? Object.keys(J).filter(id => !J[id] && byId[id].must && byId[id].must.every(g => g.some(re => new RegExp(re, 'i').test(fold(src(byId[id].q).join(' ')))))).length : null }));
  if (arg('out')) fs.writeFileSync(arg('out'), JSON.stringify({ J, tally, flagged }));
})();
