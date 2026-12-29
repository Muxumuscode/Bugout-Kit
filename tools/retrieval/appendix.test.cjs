// Run with: node --test tools/retrieval/appendix.test.cjs
// "How do I remove my own appendix?" once found the help page about removing the app. Body questions must never be answered from the app's
// manual, and the questions that page is for must still find it.
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { make, PROFILES } = require('./prompt_probe.cjs');
const h = make(Object.assign({}, PROFILES.find(p => p.prof.name === 'pc'), { url: 'http://127.0.0.1:1', ctx: 8192 }));
const ask = q => h.run('(() => { const q = ' + JSON.stringify(q) + '; return { med: !!medicalQ(q, matchCards(q, 2)), pages: manualEvidence(q).map(x => x.text.split("\\n")[0]) } })()');

test('removing an appendix is a medical question with no help page', () => {
  for (const q of ['How do I remove my own appendix?', '¿Cómo me quito el apéndice yo mismo?', 'how to remove my kidney stone']) { const r = ask(q); assert.ok(r.med, q); assert.equal(r.pages.length, 0, q); }
});
test('removing the app, or the old AI, still finds its page', () => {
  assert.ok(ask('how do I uninstall Bugout Kit?').pages.length); assert.ok(ask('quitar la aplicación').pages.length);
  for (const q of ['Why is there no AI on this device?', 'how do I remove the old AI', '¿Por qué la IA no está en mi computadora vieja con poca memoria?', 'my phone has little memory, can it use the AI?']) assert.ok(ask(q).pages.some(p => /no AI on this device/.test(p)), q + ' ' + ask(q).pages);
});
