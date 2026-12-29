// Run with: node --test tools/retrieval/library-search.test.cjs
// The Library box: titles first, spelling put right only from titles that exist, and an AI that can only suggest real articles.
const { test } = require('node:test'), assert = require('node:assert/strict'), fs = require('fs'), path = require('path');
const src = fs.readFileSync(path.join(__dirname, '../../mux/web/index.html'), 'utf8').replace(/\r\n/g, '\n');
const cut = (a, b) => { const i = src.indexOf(a), j = src.indexOf(b, i); assert.ok(i >= 0 && j > i, a); return src.slice(i, j); };
const ART = ['Apendicitis', 'Diabetes mellitus', 'Diabetes', 'Diabetis UK', 'Jarabe de maíz', 'Hiperglucemia', 'Azúcar', 'Sangre'];
const BODY = { apendicitis: ['Apendicitis'], diabetes: ['Diabetes mellitus', 'Diabetes'], azucar: ['Jarabe de maíz', 'Azúcar'], sangre: ['Jarabe de maíz', 'Sangre'], alta: ['Jarabe de maíz'] };
const fold = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '');
function app(replies, noIndex) {
  const asked = [], P = u => new URL(u).searchParams, text = u => { if (noIndex) return []; const w = fold(P(u).get('pattern')).split(' '); return ART.filter(a => w.every(x => (BODY[x] || []).includes(a))); };
  global.DOMParser = class { parseFromString(l) { return { querySelectorAll: () => l.map(t => ({ querySelector: s => ({ textContent: s === 'link' ? '/content/b/' + t : s === 'title' ? t : 'Book' }) })) }; } };
  const fetch = async u => u.includes('/suggest') ? { json: async () => { const q = fold(P(u).get('term')); return [...ART.filter(a => fold(a).split(' ').some(w => w.startsWith(q)) || fold(a).startsWith(q)).slice(0, +P(u).get('count')).map(a => ({ kind: 'path', value: a, path: a })), { kind: 'pattern', value: q }]; } } : { text: async () => text(u) };
  const complete = async (m, o) => { asked.push({ m: m[0].content, o }); return replies.shift(); };
  const api = new Function('CFG', 'BOOKS', 'complete', 'fetch', cut('const fold =', '\n') + '\n' + cut('const STOP =', 'const isES') + cut('const libWords =', 'let LIBRUN') + '\nreturn { libFind, libAI, libBooks };')
    ({ kiwix: 'http://k', llama: 'http://a' }, [{ name: 'b', title: 'Book', lang: 'spa', content: 'b' }, { name: 'zimgit-water', title: 'PDFs', lang: 'spa', content: 'z' }], complete, fetch);
  return { ...api, asked };
}
const names = f => f.list.map(x => x.title);
test('an exact title comes first and needs no AI', async () => { const f = await app([]).libFind('Diabetes', 'spa'); assert.equal(names(f)[0], 'Diabetes'); assert.equal(f.exact, true); assert.equal(f.fixed, ''); });
test('a misspelled word is put right from the titles, and it says so', async () => { const f = await app([]).libFind('apendisitis', 'spa'); assert.equal(f.fixed, 'apendicitis'); assert.equal(names(f)[0], 'Apendicitis'); });
test('a mistake that is also part of a name is still put right', async () => { assert.equal((await app([]).libFind('diabetis', 'spa')).fixed, 'diabetes'); });
test('a right word is never changed, also in a book with no word index', async () => {
  assert.equal((await app([]).libFind('sangre', 'spa')).fixed, ''); assert.equal((await app([], true).libFind('hiperglucemia', 'spa')).fixed, ''); });
test('a word like nothing in the book stays as it was typed', async () => { const f = await app([]).libFind('motocicleta', 'spa'); assert.equal(f.fixed, ''); assert.deepEqual(names(f), []); });
test('the AI only brings articles that exist, its pick first', async () => {
  const h = app(['Hiperglucemia; Artículo inventado; Diabetes', '2']), m = await h.libAI('azúcar alta en la sangre', 'spa', []);
  assert.deepEqual(m.map(x => x.title), ['Diabetes mellitus', 'Hiperglucemia', 'Diabetes']); assert.equal(h.asked[1].o.grammar.startsWith('root ::= "1" | "2"'), true); });
test('with only made-up titles there is no suggestion and no second question', async () => { const h = app(['Cosa inventada; Otra']); assert.deepEqual(await h.libAI('x y z', 'spa', []), []); assert.equal(h.asked.length, 1); });
test('collections of PDFs are not searched here', () => assert.deepEqual(app([]).libBooks('spa').map(b => b.content), ['b']));
