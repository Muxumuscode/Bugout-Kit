// The Library box on a real book: node library_search_eval.cjs <searches.tsv> <library url> [AI url]. Counts how often a title that fits the pattern is first,
// in the first five, and in the first five plus the AI's suggestions. Patterns judge titles only, not whether the article helps.
const fs = require('fs'), path = require('path');
const src = fs.readFileSync(path.join(__dirname, '../../mux/web/index.html'), 'utf8').replace(/\r\n/g, '\n');
const cut = (a, b) => { const i = src.indexOf(a), j = src.indexOf(b, i); if (i < 0 || j < 0) throw new Error('not found: ' + a); return src.slice(i, j); };
const line = a => cut(a, '\n');
const [, , file, kiwix, llama] = process.argv, un = s => s.replace(/<[^>]+>/g, '').replace(/&quot;/g, '"').replace(/&#39;|&apos;/g, "'").replace(/&amp;/g, '&');
// Just enough of the browser's XML reader for the library server's answer.
global.DOMParser = class { parseFromString(t) { return { querySelectorAll: () => [...t.matchAll(/<item>([\s\S]*?)<\/item>/g)].map(m => ({ querySelector: s => {
  const x = s === 'book > title' ? /<book>\s*<title>([\s\S]*?)<\/title>/.exec(m[1]) : new RegExp('<' + s + '>([\\s\\S]*?)</' + s + '>').exec(m[1]); return x && { textContent: un(x[1]) }; } })) }; } };
const complete = async (messages, o) => { const { url, ...rest } = o; const r = await fetch(url + '/v1/chat/completions', { method: 'POST', headers: { 'content-type': 'application/json' },
  body: JSON.stringify({ messages, ...rest, chat_template_kwargs: { enable_thinking: false } }) }); return (await r.json()).choices[0].message.content; };
const lg = /_en/.test(file) ? 'eng' : 'spa';
(async () => {
  // Every book of that language, as in the app.
  const books = (await (await fetch(kiwix + '/catalog/v2/entries?count=200')).text()).split('<entry>').slice(1).map(e => ({ lang: /<language>([^<]*)/.exec(e)?.[1], name: /<name>([^<]*)/.exec(e)?.[1] || '', title: /<title>([^<]*)/.exec(e)?.[1] || '', content: /href="\/content\/([^"]+)"/.exec(e)?.[1] })).filter(b => b.lang === lg && b.content && !/zimgit/.test(b.name));
  console.log('books: ' + books.map(b => b.content).join(', '));
  const api = new Function('CFG', 'BOOKS', 'complete', line('const fold =') + '\n' + cut('const STOP =', 'const terms =') + '\n' + line('const terms =') + '\n' + cut('const libWords =', 'let LIBRUN') + '\nreturn { libFind, libAI };')
    ({ kiwix, llama }, books, complete);
  let good = 0, bad = 0, a = 0, b = 0, c = 0, n = 0, slow = 0, slowAI = 0;
  for (const l of fs.readFileSync(file, 'utf8').trim().split('\n')) {
    const [q, want] = l.split('\t'), re = new RegExp(want, 'i'); n++;
    let t = Date.now(); const f = await api.libFind(q, lg); const ms = Date.now() - t; slow = Math.max(slow, ms);
    const top = f.list[0]?.title || 'nothing', ok = re.test(top), five = f.list.slice(0, 5).some(x => re.test(x.title)); a += ok; b += five;
    let s = '', any = five; if (llama && !f.exact) { t = Date.now(); const m = (await api.libAI(f.fixed || q, lg, f.list, llama)).filter(x => x.link !== f.list[0]?.link), sec = (Date.now() - t) / 1000; slowAI = Math.max(slowAI, sec);
      const g = m.some(x => re.test(x.title)); any = five || g; if (m.length) { if (g) good++; else bad++; } s = ` | AI ${!m.length ? '' : g ? 'ok' : 'BAD'} ${m.map(x => x.title).join('; ') || 'nothing'} (${sec.toFixed(1)}s)`; } c += any;
    console.log(`${ok ? 'ok' : five ? '~ ' : '--'} ${q}${f.fixed ? ' => ' + f.fixed : ''} | ${top} (${ms} ms)${s}`);
  }
  console.log(`=== ${path.basename(file)}: first right ${a}, in the first five ${b}${llama ? `, with the AI's suggestions ${c} (suggestions with a right one ${good}, with none ${bad})` : ''}, of ${n}. Slowest ${slow} ms${llama ? `, AI ${slowAI.toFixed(1)} s` : ''}`);
})().catch(e => { console.error(e); process.exit(1); });
