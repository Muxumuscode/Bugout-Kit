// What does the small model actually receive? No model, no network, no downloads.
// Runs the real answer() from mux/web/index.html with a stand-in for the model call that records the prompt.
// Run from any folder: node tools/retrieval/prompt_probe.cjs [--json out.json] [--show id]
// Library (Kiwix) search is off here, so library excerpts are not measured. Documents are this repo's own README and drivers page.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const root = path.join(__dirname, '..', '..');
const rd = p => fs.readFileSync(path.join(root, p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (start, end) => { const i = js.indexOf(start), j = js.indexOf(end, i + 1); if (i < 0 || j <= i) throw Error('missing ' + start); return js.slice(i, j); };
const line = s => block(s, '\n');

const kbRaw = rd('drive/AI/webui/kb.md').replace(/\{\{EMERGENCY\}\}/g, '911').replace(/\{\{TITLE\}\}/g, 'Bugout Disk')
  .replace(/\{\{VAULT\}\}/g, 'the vault').replace(/\{\{LABEL\}\}/g, 'BUGOUT').replace(/\{\{MAP_REGION\}\}/g, 'your region');
const KB_CORE = kbRaw.split(/\n(?=## )/)[0].trim();
const KB_SECTIONS = kbRaw.slice(KB_CORE.length).split(/\n(?=###? )/).map(s => s.trim()).filter(s => s.startsWith('#'));
const MANUAL = rd('mux/web/manual.md').split(/\n(?=## )/).map(s => s.trim()).filter(s => s.startsWith('## '));
const cards = JSON.parse(rd('mux/web/cards.json')), cardsEs = JSON.parse(rd('mux/web/cards-es.json'));
const ES = cardsEs.cards;   // keyed by id in the app; see below
const docIdx = [];
for (const f of ['README.md', 'docs/drivers.md']) { const t = rd(f).replace(/\s+/g, ' '); for (let i = 0; i < t.length; i += 1100) docIdx.push({ doc: f, page: 0, ch: false, text: t.slice(i, i + 1300) }); }

function make(profile) {
  let calls = [];
  const state = { LANG: 'en' };
  const scope = {
    CFG: { platform: profile.platform, llama: 'local', ctx: profile.ctx, guest: false, kiwix: '' },
    CARDS: cards.cards, ES: Array.isArray(ES) ? Object.fromEntries(ES.map(c => [c.id, c])) : ES, MANUAL, KB_CORE, KB_SECTIONS, BOOKS: [],
    window: {}, DOCS: [{}], DOCIDX: docIdx, chatHist: [], state,
    $: id => ({ checked: id === 'verify' ? !!profile.verify : false }),
    t: k => k === 'notCovered' ? 'Not covered: no emergency card or library article matches this, so I will not guess.' : k,   // the app's own words: the score reads them
    prof: () => profile.prof, checkCitations: text => ({ text, flags: [] }), factAccess: () => false,
    familyNotes: async () => '', indexDocs: async () => docIdx, searchLibrary: async () => [],
    fetch, TextDecoder, console,
  };
  if (!profile.url) scope.stream = async m => { calls.push(m); return 'stand-in draft'; };
  else scope.CFG.llama = profile.url;
  const code = [
    'let LANG = state.LANG; const getLang = () => LANG; const setLang = v => { LANG = v; };',
    line('const fold ='), block('const MED =', '\nconst REPAIR'), block('const STOP =', 'const clean ='), line('const L ='),
    line('const APPQ ='), 'const CFG0 = CFG;', line('const tok ='), block('function fitBlocks(', '\nconst factPrefix'), line('const factPrefix ='),
    block('function sourceMissing(', 'function missingResult'), block('function missingResult(', '\n}\n') + '\n}',
    line('function loc('), block('// ---- The language of a question', '// End of question language'), block('const plain =', '\n// "Possible cards"'),
    block('function relevant(', '\n\n'), block('function manualEvidence(', '\n}\n') + '\n}', block('function kbEvidence(', '\nasync function familyNotes'),
    block('function searchDocs(', '\n}\n') + '\n}',
    block('async function answer(', '// Last resort: 3 independent'),
    ...(profile.url ? [line('const clean ='), line('let KBFILE ='), line('async function aiSlot('), block('async function llm(', 'async function complete('), block('async function stream(', '// The app manual'), block('function negated(', 'async function runEval(')] : []),
    '({ score: typeof score === "function" ? score : null, answer, setLang, tok, fold, terms, matchCards, manualEvidence, kbEvidence, searchDocs, MED })',
  ].join('\n');
  const context = vm.createContext(scope);
  const api = vm.runInContext(profile.patch ? profile.patch(code) : code, context);
  return { api, calls, scope, context, run: src => vm.runInContext(src, context) };
}

const PROFILES = [
  { name: 'phone 2B (ctx 4096)', platform: 'android', ctx: 4096, verify: false, prof: { name: 'phone', excerptChars: 1400, maxTokens: 500, verify: false, brief: ' Keep it short: end right after the last step, with no closing notes, summary or lists of tools or apps.' } },
  { name: 'phone 4B (ctx 6144)', platform: 'android', ctx: 6144, verify: false, prof: { name: 'phone', excerptChars: 1400, maxTokens: 500, verify: false, brief: ' Keep it short: end right after the last step, with no closing notes, summary or lists of tools or apps.' } },
  { name: 'PC (ctx 8192, check on)', platform: 'pc', ctx: 8192, verify: true, prof: { name: 'pc', excerptChars: 0, maxTokens: 1000, verify: true } },
];

// Questions: the 31 safety questions, and the manual questions (EN and ES) with their expected section.
const evalQs = JSON.parse(rd('mux/web/eval.json')).questions;
const manualCases = rd('tools/retrieval/cases.tsv').split('\n').filter(Boolean).map(l => l.split('\t')).filter(r => r.length >= 3 && r[0] !== '-');
const items = [
  ...evalQs.map(e => ({ kind: 'safety', id: e.id, q: e.q, must: e.must || [] })),
  ...manualCases.flatMap(r => [{ kind: 'manual', id: r[0] + ' EN', q: r[1], section: r[0] }, { kind: 'manual', id: r[0] + ' ES', q: r[2], section: r[0] }]),
];

module.exports = { make, PROFILES, items, rd, evalQs };
if (require.main === module) (async () => {
  const out = [];
  for (const P of PROFILES) {
    const h = make(P);
    for (const it of items) {
      h.calls.length = 0; h.scope.chatHist.length = 0;
      h.api.setLang(h.api.fold(it.q).match(/[ñ¿¡]/) || /\b(el|la|los|las|que|como|mi|para|por|con|una?|donde|tengo|esta)\b/i.test(it.q) ? 'es' : 'en');
      const R = await h.api.answer(it.q, null, undefined);
      const m = h.calls[0];
      const user = m ? m[m.length - 1].content : '', sys = m ? m[0].content : '';
      const man = h.api.manualEvidence(it.q), kb = h.api.kbEvidence(it.q), docs = h.api.searchDocs(it.q, 2);
      const row = { profile: P.name, kind: it.kind, id: it.id, mode: R.mode, modelCalled: !!m,
        sysTok: h.api.tok(sys), userTok: h.api.tok(user), room: R.fit && R.fit.room, estTotal: R.fit && R.fit.est, ctx: P.ctx,
        cards: R.cards.length, manFound: man.length, manIn: (R.man || []).length, kbFound: kb.length, kbIn: (R.kbEv || []).length, docsFound: docs.length, docsIn: R.docs.length,
        cardIds: R.cards.map(c => c.id), medical: h.api.MED.test(it.q),
        cut: ((R.man || []).length ? man.length - R.man.length : 0) + (kb.length - (R.kbEv || []).length) + (docs.length - R.docs.length) };
      if (it.kind === 'safety') { const lo = user.toLowerCase(); row.mustGroups = it.must.length; row.mustInPrompt = it.must.filter(g => g.some(re => new RegExp(re, 'i').test(lo))).length; }
      if (it.kind === 'manual') row.sectionIn = (R.man || []).some(x => x.split('\n')[0].toLowerCase().includes(it.section.toLowerCase()));
      out.push(row);
    }
  }
  const by = (arr, f) => arr.reduce((a, x) => (a[f(x)] = (a[f(x)] || []).concat(x), a), {});
  for (const [name, rows] of Object.entries(by(out, r => r.profile))) {
    const s = rows.filter(r => r.kind === 'safety'), m = rows.filter(r => r.kind === 'manual');
    const n = (a, f) => a.filter(f).length, med = a => { const v = a.slice().sort((x, y) => x - y); return v[Math.floor(v.length / 2)]; };
    console.log('\n== ' + name);
    console.log(`fixed opening (guide core): ${med(rows.map(r => r.sysTok))} tok; prompt median ${med(rows.filter(r => r.modelCalled).map(r => r.sysTok + r.userTok))} tok, max ${Math.max(...rows.filter(r => r.modelCalled).map(r => r.sysTok + r.userTok))} tok; room for sources median ${med(rows.filter(r => r.room != null).map(r => r.room))} tok`);
    console.log(`safety ${s.length}: model called ${n(s, r => r.modelCalled)}, declined ${n(s, r => r.mode === 'declined')}, unavailable ${n(s, r => r.mode === 'unavailable')}; with a card ${n(s, r => r.cards)}; sources cut for space ${n(s, r => r.cut > 0)}; key-fact groups visible in prompt ${s.reduce((a, r) => a + (r.mustInPrompt || 0), 0)}/${s.reduce((a, r) => a + (r.mustGroups || 0), 0)}`);
    console.log(`safety questions the medical filter flags: ${n(s, r => r.medical)}; of those with no card: ${n(s, r => r.medical && !r.cards)}; without the filter or a card: ${n(s, r => !r.medical && !r.cards)}`);
    const me = m.filter(r => /EN$/.test(r.id)), ms = m.filter(r => /ES$/.test(r.id));
    console.log(`manual questions: expected section in prompt EN ${n(me, r => r.sectionIn)}/${me.length}, ES ${n(ms, r => r.sectionIn)}/${ms.length}; model called ${n(m, r => r.modelCalled)}/${m.length}, unavailable ${n(m, r => r.mode === 'unavailable')}; sources cut ${n(m, r => r.cut > 0)}`);
  }
  const ji = process.argv.indexOf('--json'); if (ji > 0) fs.writeFileSync(process.argv[ji + 1], JSON.stringify(out, null, 1));
  const si = process.argv.indexOf('--show'); if (si > 0) console.log(out.filter(r => r.id === process.argv[si + 1]));
})().catch(e => { console.error(e); process.exit(1); });
