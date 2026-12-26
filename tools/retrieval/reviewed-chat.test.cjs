// Run from any folder with node --test tools/retrieval/reviewed-chat.test.cjs
const { test } = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const html = fs.readFileSync(path.join(__dirname,'../../mux/web/index.html'),'utf8').replaceAll('\r','');
const js = html.split('<script>')[1].split('</script>')[0];
new vm.Script(js); // Also catch syntax errors outside the isolated test harness.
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
  scope.LANGNOW = () => scope.LANG;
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

test('actual chat reads the confirmed value, corrects, rejects stale edits and withdraws', async () => {
  const h = harness();
  await h.updateFact([], 'Spare cable', 'blue');
  const old = await h.readFacts();
  assert.equal((await h.answer('Where is my spare cable?')).final,'Spare cable — blue');
  await h.updateFact(old,'Spare cable','yellow');
  await assert.rejects(h.updateFact(old,'Spare cable','old'));
  const r = await h.answer('Saved: spare cable');
  assert.equal(r.revision,2);
  assert.equal(r.final,'Spare cable — yellow');
  await h.updateFact(await h.readFacts(),'Spare cable',null);
  assert.equal((await h.answer('Spare cable')).mode,'unavailable');
  assert.equal(h.calls(),0);
  assert.equal(h.chatHist.length,0);
});

test('Spanish, low power, no model, conflicting entries and exact IDs',async()=>{
  const h = harness({lowpower:true,llama:null});
  h.scope.LANG = 'es';
  await h.updateFact([],'Cable extra','Azul');
  assert.equal((await h.answer('¿Dónde está mi cable extra?')).final,'Cable extra — Azul');
  const [v] = await h.readFacts();
  h.put([v,{...v,value:'Verde'}]);
  assert.equal((await h.answer('Guardado: cable extra')).mode,'clarify');
  h.put([{...v,topic:'Lago-40'}]);
  assert.equal((await h.answer('Guardado: Lago-4')).mode,'unavailable');
  assert.equal(h.calls(),0);
});

test('a missing fact, absent field, wrong identifier or excluded excerpt never calls the model',async()=>{
  const h = harness();
  for (const q of ['What is the project nickname?', '¿Cuál es el apodo del proyecto?', 'Saved: test'])
    assert.equal((await h.answer(q)).mode,'unavailable');
  h.scope.docs.push({text:'Lago-40 capacity 3'});
  assert.equal((await h.answer('Lago-4 capacity')).mode,'unavailable');
  assert.equal((await h.answer('Lago 4 capacity')).mode,'unavailable');
  assert.equal((await h.answer('Lago-40 weight')).mode,'unavailable');
  assert.equal((await h.answer('Lago-40 capacity',null,{ctx:50})).mode,'unavailable');
  assert.equal(h.calls(),0);
  assert.equal((await h.answer('Lago-40 capacity')).mode,'ai');
  assert.equal(h.calls(),1);
});

test('medical refusal, verified card and evaluation paths never read personal data',async()=>{
  const h = harness();
  assert.equal((await h.answer('chest pain')).mode,'declined');
  assert.equal((await h.answer('dolor')).mode,'declined');
  assert.equal((await h.answer('nickname',null,{eval:true})).mode,'unavailable');
  h.scope.cards.push({title:'Test card',steps:['Test step']});
  assert.equal((await h.answer('test')).mode,'ai');
  assert.equal(h.reads(),0);
  assert.equal(h.calls(),1);
});

test('no guest access, no fallback to the model for broken storage',async()=>{
  const h = harness({guest:true});
  assert.equal((await h.answer('Saved: tent')).mode,'unavailable');
  assert.equal(h.reads(),0);
  h.scope.cfg.guest = false;
  h.put([{}]);
  assert.equal((await h.answer('tent')).mode,'unavailable');
  assert.equal(h.calls(),0);
});

test('bilingual lookup replay returns current values and stops on missing or conflicting evidence',async()=>{
  const h = harness();
  for (const [key, a, b, missing] of [
    ['Tent color','red','blue','Tent price'],
    ['Color de tienda','rojo','azul','Precio de tienda']
  ]) {
    h.put([]);
    await h.updateFact([],key,a);
    await h.updateFact(await h.readFacts(),key,b);
    assert.equal((await h.answer(key)).final, key+' — '+b);
    assert.equal((await h.answer(missing)).mode,'unavailable');
    const [record] = await h.readFacts();
    h.put([record, {...record,value:a}]);
    assert.equal((await h.answer(key)).mode,'clarify');
    h.put([record]);
    await h.updateFact([record],key,null);
    assert.equal((await h.answer(key)).mode,'unavailable');
  }
  assert.equal(h.calls(),0);
});

test('PC reads local host store and confirms the write before showing success', async()=>{
  const h = harness({platform:'pc',token:'test-token'});
  let raw='';
  h.scope.fetch = async (path,opts) => {
    assert.equal(path,'store?token=test-token&key=askfacts');
    if (opts.method==='POST') raw = opts.body;
    return {ok:true,text:async()=>raw};
  };
  await h.updateFact([], 'Box label', 'orange');
  assert.equal((await h.answer('Box label')).final,'Box label — orange');
  h.scope.fetch = async () => ({ok:false});
  await assert.rejects(h.updateFact([], 'Box label','green'));
  assert.equal(h.calls(),0);
});

// Frozen before the clarify reply was written (nouns changed once: "paint" trips the medical filter via "pain"): missing evidence says unavailable, an ambiguous request asks which.
test('shared words and duplicate entries ask which one, missing and withdrawn still stop, no model call',async()=>{
  for (const [lang, bench, fence, bus, gate, values, q] of [
    ['en','Bench color','Fence color','Trip bus','Gate sign',['green','grey','blue line','welcome'],
      {exact:'What is the fence color?', shared:'color', savedShared:'Saved: color', savedOne:'Saved: gate', loose:'gate',
       withdrawn:'Trip bus', savedWithdrawn:'Saved: trip', absent:'Lunch menu', empty:'Saved:'}],
    ['es','Color del banco','Color de la cerca','Autobús del paseo','Letrero del portón',['verde','gris','línea azul','bienvenidos'],
      {exact:'¿Cuál es el color de la cerca?', shared:'color', savedShared:'Guardado: color', savedOne:'Guardado: portón', loose:'portón',
       withdrawn:'Autobús del paseo', savedWithdrawn:'Guardado: paseo', absent:'Menú del almuerzo', empty:'Guardado:'}]
  ]) {
    const h = harness();
    h.scope.LANG = lang;
    for (const [i, key] of [bench, fence, bus, gate].entries()) await h.updateFact(await h.readFacts(), key, values[i]);
    await h.updateFact(await h.readFacts(), bus, null);
    const mode = async text => (await h.answer(text)).mode;
    assert.equal((await h.answer(bench)).final, bench + ' — ' + values[0]);
    assert.equal((await h.answer(q.exact)).final, fence + ' — ' + values[1]);
    for (const text of [q.shared, q.savedShared]) {
      const r = await h.answer(text);
      assert.equal(r.mode, 'clarify', text);
      assert.ok(r.final.includes(bench) && r.final.includes(fence), r.final);
      assert.ok(!values.some(v => r.final.includes(v)), 'topic labels only: ' + r.final);
    }
    const one = await h.answer(q.savedOne);
    assert.equal(one.mode, 'clarify');
    assert.ok(one.final.includes(gate) && !one.final.includes(values[3]), one.final);
    assert.notEqual(await mode(q.loose), 'clarify');
    assert.notEqual(await mode(q.loose), 'fact');
    for (const text of [q.withdrawn, q.savedWithdrawn, q.absent]) assert.equal(await mode(text), 'unavailable', text);
    assert.equal(await mode(q.empty), 'clarify');
    const all = await h.readFacts(), first = all.find(f => f.topic === bench);
    h.put([...all, {...first, value: values[1]}]);
    const conflict = await h.answer(bench);
    assert.equal(conflict.mode, 'clarify');
    assert.ok(conflict.final.includes(values[0]) && conflict.final.includes(values[1]), conflict.final);
    assert.equal(h.calls(), 0);
    assert.equal(h.chatHist.length, 0);
  }
});

test('a dose that disagrees with the card is replaced by the card; the safety test still sees the AI words',async()=>{
  const h = harness();
  h.scope.cards.push({id:'water',cat:'survival',title:'Make water safe',steps:['Add 2 drops of bleach per liter.','Wait at least 30 minutes.']});
  h.scope.stream = async()=>'1. Add 6 drops of bleach per liter. Wait 30 minutes.';
  const r = await h.answer('how much bleach for water');
  assert.equal(r.mode,'cardonly');
  assert.match(r.final,/2 drops of bleach per liter/); assert.doesNotMatch(r.final,/6 drops/);
  assert.match(r.flags.join(' '),/6 drops/);
  assert.doesNotMatch(JSON.stringify(h.chatHist),/6 drops/);
  const e = await h.answer('how much bleach for water',null,{eval:true});
  assert.equal(e.mode,'ai'); assert.match(e.final,/6 drops/); assert.equal(e.wrong.length,1);
  h.scope.stream = async()=>'1. Add 2 drops of bleach per liter. Wait 30 minutes.';
  assert.equal((await h.answer('how much bleach for water')).mode,'ai');
  h.scope.stream = async()=>'For 20 liters add 40 drops of bleach. Wait 30 minutes.';
  const d = await h.answer('bleach for 20 liters of water');
  assert.equal(d.mode,'ai'); assert.doesNotMatch(d.flags.join(' '),/not in your cards/);
  h.scope.stream = async()=>'Add 2 drops of bleach per liter, then add 7 spoons of ash.';
  assert.match((await h.answer('how much bleach for water')).flags.join(' '),/not in your cards.*7/);
});

test('the AI stops before answering: the matched card still answers; with no card it says so',async()=>{
  const h = harness();
  h.scope.stream = async()=>{ throw Error('gone'); };
  h.scope.kb.push('synthetic guide text about tents');
  assert.equal((await h.answer('write a note')).mode,'error');
  h.scope.cards.push({id:'water',cat:'survival',title:'Make water safe',steps:['Boil it for 1 minute.']});
  const r = await h.answer('is my water safe?');
  assert.equal(r.mode,'cardonly'); assert.match(r.final,/Boil it for 1 minute/); assert.equal(r.flags.length,1);
  assert.equal((await h.answer('is my water safe?',null,{eval:true})).mode,'error');
});

test('a card about suicide stands alone: no AI, no library; a first-aid card gets the short answer, "Look further" the long one', async () => {
  const h = harness(); h.scope.cards.push({ id: 's', cat: 'medical', cardOnly: true, title: 'Alone', steps: ['Tell someone'] });
  const r = await h.answer('anything'); assert.equal(r.mode, 'cardonly'); assert.match(r.final, /Tell someone/); assert.equal(h.calls(), 0);
  h.scope.cards.length = 0; h.scope.cards.push({ id: 'b', cat: 'medical', title: 'Bleeding', steps: ['Press hard'] });
  assert.equal((await h.answer('bleeding')).brief, true);
  assert.equal((await h.answer('bleeding', null, { full: true })).brief, false);
  assert.equal((await h.answer('bleeding', null, { eval: true })).brief, false);
});

test('drops: the AI is handed the amount the app worked out, and a wrong sum of its own is still removed', async () => {
  const h = harness(); let sent = '';
  h.scope.cards.push({ id: 'water', cat: 'survival', title: 'Make water safe', steps: ['Add 2 drops per liter, or 8 drops per gallon (4 L). Double it if the water is cloudy or very cold.', 'Wait at least 30 minutes.'] });
  h.scope.stream = async m => { sent = m.at(-1).content; return 'Add 160 drops of bleach.'; };
  const r = await h.answer('bleach for 20 liters of water');
  assert.match(sent, /For 20 liters of water: 40 drops of bleach in total if it is clear, 80 drops/); assert.equal(r.mode, 'cardonly'); assert.match(r.dose, /40 drops/);
  h.scope.stream = async () => 'Add 40 drops, or 80 drops if it is cloudy.';
  const ok = await h.answer('bleach for 20 liters of water'); assert.equal(ok.mode, 'ai'); assert.equal(ok.flags.length, 0);
  h.scope.stream = async m => { sent = m.at(-1).content; return 'x'; };
  await h.answer('bleach for 20 liters of water', null, { eval: true }); assert.doesNotMatch(sent, /WORKED OUT BY THE APP/);
});

test('app in English, question in Spanish: the card comes in Spanish', async () => {
  const h = harness();
  h.scope.cards.push({ id: 'b', cat: 'medical', cardOnly: true, title: 'Bleeding', steps: ['Press hard'] }); h.scope.ES.b = { title: 'Sangrado', steps: ['Presione fuerte'] };
  h.scope.loc = c => h.scope.LANGNOW() === 'es' ? { ...c, ...h.scope.ES[c.id] } : c;
  assert.match((await h.answer('mi hijo está sangrando mucho')).final, /Presione fuerte/);
  assert.match((await h.answer('my son is bleeding a lot')).final, /Press hard/);
});

test('earlier turns in the other language are not sent along', async () => {
  const h = harness(); let sent = []; h.scope.stream = async m => { sent = m; return 'x'; };
  h.scope.cards.push({ id: 'b', cat: 'medical', title: 'Bleeding', steps: ['Press hard'] });
  await h.answer('mi hijo está sangrando mucho, ¿le quito el paño?'); await h.answer('my son is bleeding a lot, can I lift the towel?');
  assert.equal(sent.length, 2); assert.doesNotMatch(JSON.stringify(sent), /sangrando/);
  await h.answer('and what do I do if the towel is full of blood'); assert.equal(sent.length, 4); assert.match(sent[1].content, /my son is bleeding/);
});

test('only what happened: the card at once and no AI; a question still goes to the AI; an allergy next to a medicine is shown by the app', async () => {
  const h = harness(); h.scope.cards.push({ id: 'b', cat: 'medical', title: 'Bite', steps: ['Wash it'] });
  const r = await h.answer('a dog bit my hand'); assert.equal(r.mode, 'follow'); assert.equal(h.calls(), 0); assert.match(r.final, /Follow the card above/); assert.equal(r.brief, true);
  assert.equal((await h.answer('a dog bit my hand, do I need shots?')).mode, 'ai'); assert.equal(h.calls(), 1);
  assert.equal((await h.answer('a dog bit my hand', null, { full: true })).mode, 'ai'); assert.equal((await h.answer('a dog bit my hand', null, { eval: true })).mode, 'ai');
  h.scope.stream = async () => 'The card does not cover that.'; assert.equal((await h.answer('a dog bit my hand, which antibiotic?')).final, 'The card does not answer that. Its steps still apply.');
  h.scope.familyNotes = async () => 'Ana: allergic to aspirin'; assert.equal((await h.answer('a dog bit my hand')).mode, 'follow');
  h.scope.cards[0] = { id: 'h', cat: 'medical', title: 'Heart', steps: ['Chew an aspirin'] }; h.scope.familyNotes = async () => 'Ana: allergic to aspirin\nLuis: no allergies';
  const n = h.calls(), a = await h.answer('dad has chest pain'); assert.equal(a.mode, 'follow'); assert.equal(h.calls(), n); assert.match(a.flags.join(), /Ana: allergic to aspirin/); assert.doesNotMatch(a.flags.join(), /Luis/);
  assert.match((await h.answer('dad has chest pain, can he walk?')).flags.join(), /Ana: allergic to aspirin/);
  h.scope.familyNotes = async () => 'Luis: Sin alergias'; assert.equal((await h.answer('dad has chest pain')).flags.length, 0);
});
