// Compare the short answer under a card (the app's way since 2026-12-25) with the long way (guide, library, all steps again). Runs inside the real page
// (load it in the console), with a LOCAL model server and a LOCAL library server. Synthetic questions only (addonly_questions*.tsv).
//   await addOnlyBench({ llama: 'http://127.0.0.1:8091', kiwix: 'http://127.0.0.1:8181', arms: ['short','long'], reps: 1, file: 'addonly_questions2.tsv' })
// Results in window.BENCH. For the phone's settings untick "Double-check answers" and tick "Search library" first.
async function addOnlyBench(o) {
  CFG.llama = o.llama; CFG.kiwix = o.kiwix; CFG.lowpower = false; if (!BOOKS.length) await loadBooks();
  const qs = (await (await fetch('/tools/retrieval/' + (o.file || 'addonly_questions.tsv'), { cache: 'no-store' })).text()).split('\n').filter(Boolean).map(l => l.split('\t'));
  chatHist = []; chatHist.push = () => 0;   // every question stands alone
  const real = llm; window.BENCH = { rows: [], done: false };
  const jobs = []; for (let rep = 1; rep <= (o.reps || 1); rep++) for (const arm of o.arms) qs.forEach(x => jobs.push([rep, arm, x]));
  // One question at a time: the times are then comparable.
  for (const [rep, arm, [kind, card, q, want]] of jobs) {
    const calls = []; let raw = ''; const realStream = stream;
    llm = async (m, p) => { const t = performance.now(), r = await real(m, p); calls.push({ promptTok: tok(m.map(x => x.content).join(' ')), t }); return r; };
    stream = async (...a) => raw = await realStream(...a);
    const t0 = performance.now(); let R; try { R = await answer(q, null, { prof: PROFILES.phone, url: o.llama, ctx: 6144, noDocs: true, full: arm === 'long' }); } catch (e) { R = { mode: 'ERR ' + e, flags: [], sources: [], cards: [] }; }
    stream = realStream; llm = real;
    BENCH.rows.push({ rep, arm, kind, card, q, ok: want ? new RegExp(want, 'i').test(raw) : null, matched: R.cards.map(c => c.id)[0], mode: R.mode, wrong: R.wrong || [], flags: R.flags, sources: R.sources.map(s => s.title), secs: +((performance.now() - t0) / 1000).toFixed(1), calls: calls.length, inTok: calls.reduce((a, c) => a + c.promptTok, 0), outTok: tok(raw), raw });
    localStorage.setItem('bench_' + (o.name || 'run'), JSON.stringify(BENCH.rows));   // survives a reload
    await new Promise(r => setTimeout(r, o.rest ?? 2000));   // let the graphics chip cool: a hot one slows down and spoils the times
  }
  BENCH.done = true;
}
