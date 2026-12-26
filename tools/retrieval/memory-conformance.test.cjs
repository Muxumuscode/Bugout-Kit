// Shared memory conformance suite. memory-conformance.json is a byte-identical copy of the
// cases maintained with the peer: never edit it here. Run: node --test tools/retrieval/memory-conformance.test.cjs
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const html = fs.readFileSync(path.join(__dirname,'../../mux/web/index.html'),'utf8').replaceAll('\r','');
const js = html.split('<script>')[1].split('</script>')[0];
const cases = JSON.parse(fs.readFileSync(path.join(__dirname,'memory-conformance.json'),'utf8'));
const block = (start,end) => {
  const i = js.indexOf(start), j = js.indexOf(end,i+1);
  assert.ok(i >= 0 && j > i, start);
  return js.slice(i,j);
};
const line = start => block(start,'\n');
function harness(opts={}) {
  let state = '', reads = 0, calls = 0;
  const MuxNative = {load(){ reads++; return state; },save(key,s){ state = s; }};
  const scope = { MuxNative, window:{MuxNative}, cfg:{platform:'android',llama:'local',ctx:4096,...opts},
    stream:async () => {calls++; return "synthetic response";}, cards:[], docs:[], kb:[],
    familyNotes:async()=>'', matchCards:()=>scope.cards, LANG:'en', ES:{}, CARDS:[], t:key=>key,
    $:()=>({checked:false}), prof:()=>({maxTokens:500}), manualEvidence:()=>[],
    kbEvidence:()=>scope.kb, searchDocs:()=>scope.docs, loc:c=>c, checkCitations:text=>({text,flags:[]}) };
  const run = vm.runInNewContext([
    line('const fold ='),line('const MED ='),line('const medicalQ ='),line('const isES ='),block('// ---- The language of a question','// End of question language'),line('const APPQ ='),line('const L ='),
    'const CFG=cfg, DOCS=docs, DOCIDX=[], chatHist=[], KB_CORE="";',
    block('const tok =','// Reviewed facts are local'),
    block('const factKey =','function renderFacts()'),
    block('function nothingAsked(', '// "Possible cards"'),
    block('async function answer(', '// Last resort: 3 independent'),
    '({answer,readFacts,updateFact,chatHist})'
  ].join('\n'),scope);
  return {...run,scope,put:rows=>{state=JSON.stringify(rows);},reads:()=>reads,calls:()=>calls};
}


// Steps through the real fact store; a conflict is a second live entry, which the store itself never writes.
async function apply(h, [op, topic, value]) {
  const now = await h.readFacts();
  if (op === 'save' || op === 'correct') return h.updateFact(now, topic, value);
  if (op === 'withdraw') return h.updateFact(now, topic, null);
  if (op === 'conflict') { const f = now.find(x => x.topic === topic); assert.ok(f, topic); return h.put([...now, {...f, value}]); }
  throw Error('unknown step ' + op);
}
const outcome = r => r.mode === 'fact' ? ['answer', r.final.split(' — ')[1]]
  : r.mode === 'clarify' ? ['clarify'] : r.mode === 'unavailable' ? ['missing'] : [r.mode];

assert.equal(cases.suite, 'memory-conformance');
for (const s of cases.scenarios) {
  test('conformance ' + s.id + ' (v' + cases.version + ')', async () => {
    const h = harness();
    h.scope.LANG = s.lang;
    for (const step of s.steps) await apply(h, step);
    const fails = [];
    for (const c of s.queries) {
      const [state, value] = outcome(await h.answer(c.q));
      if (state !== c.expect || (state === 'answer' && !value.includes(c.value))) fails.push([c.q, c.expect, state, value]);
    }
    assert.deepEqual(fails, []);
    assert.equal(h.calls(), 0);
  });
}
