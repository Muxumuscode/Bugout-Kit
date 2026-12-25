// Step 2, stage A: collect the candidate articles the app's own library search finds for each question.
// Runs the REAL planTitles + searchLibrary code from mux/web/index.html against a LOCAL kiwix-serve and a LOCAL model server.
// node library_pool.cjs --kiwix http://127.0.0.1:8092 --url http://127.0.0.1:8091 --out pool.json
// Localhost only. Read-only. Only the synthetic questions in library_questions.json are used.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const kiwix = arg('kiwix', 'http://127.0.0.1:8092'), url = arg('url', 'http://127.0.0.1:8091'), out = arg('out', 'pool.json');
for (const u of [kiwix, url]) if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(u)) throw Error('local servers only');
const root = path.join(__dirname, '..', '..');
const rd = p => fs.readFileSync(path.join(root, p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (s, e) => { const i = js.indexOf(s), j = js.indexOf(e, i + 1); if (i < 0 || j <= i) throw Error('missing ' + s); return js.slice(i, j); };
const line = s => block(s, '\n');
const kbRaw = rd('drive/AI/webui/kb.md').replace(/\{\{EMERGENCY\}\}/g, '911').replace(/\{\{TITLE\}\}/g, 'Bugout Disk').replace(/\{\{VAULT\}\}/g, 'the vault').replace(/\{\{LABEL\}\}/g, 'BUGOUT').replace(/\{\{MAP_REGION\}\}/g, 'your region');
const KB_CORE = kbRaw.split(/\n(?=## )/)[0].trim();
// A small stand-in for the browser's HTML/XML reader (this machine has no browser inside node): enough for the two things the app reads.
const tag = (x, t) => (x.match(new RegExp('<' + t + '[^>]*>([\\s\\S]*?)</' + t + '>')) || [])[1];
const unent = s => s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'");
const DOMParser = function () { this.parseFromString = x => ({ querySelectorAll: sel => sel === 'item' ? [...x.matchAll(/<item>([\s\S]*?)<\/item>/g)].map(m => ({ querySelector: t => { const v = tag(m[1], t); return v == null ? null : { textContent: unent(v) }; } })) : [] }); };
const strip = h => unent(h.replace(/<(script|style|nav|table|sup)\b[\s\S]*?<\/\1>/gi, ' ').replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
const realFetch = fetch, shimFetch = (u, o) => u === 'curated_pages.json' ? Promise.resolve({ json: async () => JSON.parse(fs.readFileSync(path.join(root, 'mux/web/curated_pages.json'), 'utf8')) }) : realFetch(u, o);
const scope = { CFG: { platform: 'pc', kiwix, excerpts: 5, ctx: 6144, llama: url, lowpower: false }, KB_CORE, BOOKS: [], DOMParser, fetch: shimFetch, console, strip, searchPdfBooks: () => [] };
const ctx = vm.createContext(scope);
const code = [line('const fold ='), block('const MED =', '\nconst STOP'), block('const STOP =', 'const clean ='), line('const clean ='),
  block('function pickBookObjs(', '// Settings per kind'), block('// The library index:', 'async function searchLibrary('), block('async function llm(', '// The library index:'), block('async function searchLibrary(', 'async function stream('),
  '({ searchLibrary, planTitles, pickBookObjs, isES, buildLibIndex })'].join('\n');
const api = vm.runInContext(code, ctx);
(async () => {
  const cat = await (await fetch(kiwix + '/catalog/v2/entries?count=200')).text();
  scope.BOOKS.push(...[...cat.matchAll(/<entry>([\s\S]*?)<\/entry>/g)].map(m => ({ name: unent(tag(m[1], 'name') || ''), title: unent(tag(m[1], 'title') || ''), lang: tag(m[1], 'language') || '',
    content: ((m[1].match(/href="(\/content\/[^"]+)"/) || [])[1] || '').replace('/content/', '').replace(/\/$/, '') })));
  console.error('books:', scope.BOOKS.length);
  if (!process.argv.includes('--no-index')) { const t0 = Date.now(); await api.buildLibIndex(); console.error('library index built in', Math.round((Date.now() - t0) / 1000), 's,', vm.runInContext('LIBIX.state + " " + LIBIX.ps.length', ctx), 'passages'); }
  const Q = JSON.parse(fs.readFileSync(path.join(__dirname, arg('questions', 'library_questions.json')), 'utf8')).items, pool = {};
  for (const it of Q) for (const lg of ['en', 'es']) {
    if (!it[lg]) continue; const q = it[lg], t0 = Date.now(), titles = await api.planTitles(q, url);
    const arts = await api.searchLibrary(q, { url, prof: { excerptChars: 150000 } });
    pool[q] = { id: it.id, lg, titles, ms: Date.now() - t0, articles: arts.map(a => ({ title: a.title, link: a.link.replace(kiwix, ''), text: a.text })) };
    console.error(it.id, lg, titles.join('; '), '->', arts.map(a => a.title.slice(0, 28)).join(' | '));
  }
  fs.writeFileSync(out, JSON.stringify({ kiwix: 'local', n: Object.keys(pool).length, pool }));
})();
