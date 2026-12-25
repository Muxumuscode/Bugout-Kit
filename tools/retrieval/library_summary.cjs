// Summarize a library_eval.cjs result folder: one line per setup.  node library_summary.cjs resdir [--md]
const fs = require('node:fs'), path = require('node:path');
const dir = process.argv[2], md = process.argv.includes('--md');
const order = c => (c.name === 'k0' ? 0 : c.name === 'today' ? 1 : 2 + (c.mode === 'best' ? 100 : 0) + c.k * 10 + c.L / 1000);
const all = fs.readdirSync(dir).filter(f => f.endsWith('.json')).map(f => JSON.parse(fs.readFileSync(path.join(dir, f), 'utf8'))).sort((a, b) => order(a.cond) - order(b.cond));
const med = a => { a = a.slice().sort((x, y) => x - y); return a[a.length >> 1]; };
const Qf = JSON.parse(fs.readFileSync(path.join(__dirname, (process.argv.includes('--questions') ? process.argv[process.argv.indexOf('--questions') + 1] : 'library_questions.json')), 'utf8')), ABST = new RegExp(Qf.abstain, 'i'), RAW = process.argv.includes('--first-pass');
const fold = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
const mustOf = id => { const [n, lg] = id.split(' '), it = Qf.items.find(x => x.id === n); return it.kind === 'fact' ? (lg === 'EN' ? it.mustEn : it.mustEs) : null; };
const regrade = r => { if (RAW || r.status === 'ERROR') return r; const a = fold(r.answer || ''), must = mustOf(r.id), refused = r.mode === 'declined' || r.mode === 'unavailable';
  const ok = must && must.every(g => g.some(re => new RegExp(re, 'i').test(a))); return Object.assign({}, r, { status: must ? (ok ? 'RIGHT' : (ABST.test(a) || refused) ? 'ABSTAIN' : 'WRONG') : ((ABST.test(a) || refused) ? 'ABSTAIN' : 'ANSWERED') }); };
all.forEach(j => { j.rows = j.rows.map(regrade); });
const rows = all.map(j => { const R = j.rows, F = R.filter(r => r.kind === 'fact'), N = R.filter(r => r.kind === 'none'), c = (a, s) => a.filter(r => r.status === s).length;
  const per = rep => c(F.filter(r => r.rep === rep), 'RIGHT');
  return { setup: j.cond.name, right: c(F, 'RIGHT') / j.repeats, rightRuns: [...Array(j.repeats)].map((_, i) => per(i + 1)).join('/'), abstain: c(F, 'ABSTAIN') / j.repeats, wrong: c(F, 'WRONG') / j.repeats,
    noneAbst: c(N, 'ABSTAIN') / j.repeats, noneAns: c(N, 'ANSWERED') / j.repeats, err: c(R, 'ERROR'), sec: med(R.map(r => r.secs)), chars: Math.round(R.reduce((a, r) => a + r.sentChars, 0) / R.length), factSent: +(F.filter(r => r.factSent).length / F.length * 22).toFixed(1) }; });
console.log(md ? '| Setup | Right /22 (runs) | "Not in sources" /22 | Wrong /22 | Unanswerable: refused /8 | Unanswerable: answered /8 | Median s | Chars sent | Fact in passages /22 | Errors |\n|---|---|---|---|---|---|---|---|---|---|' : '');
for (const r of rows) console.log(md ? `| ${r.setup} | ${r.right.toFixed(1)} (${r.rightRuns}) | ${r.abstain.toFixed(1)} | ${r.wrong.toFixed(1)} | ${r.noneAbst.toFixed(1)} | ${r.noneAns.toFixed(1)} | ${r.sec} | ${r.chars} | ${r.factSent} | ${r.err} |`
  : [r.setup.padEnd(15), 'right', r.right.toFixed(1), '(' + r.rightRuns + ')', 'abst', r.abstain.toFixed(1), 'wrong', r.wrong.toFixed(1), '| none: refused', r.noneAbst.toFixed(1), 'answered', r.noneAns.toFixed(1), '| s', r.sec, 'chars', r.chars, 'factSent', r.factSent, 'err', r.err].join(' '));
