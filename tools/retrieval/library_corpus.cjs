// Step 2b stage 1: read the small survival books from the LOCAL library server into one plain list of passages.
// node library_corpus.cjs --kiwix http://127.0.0.1:8092 --out corpus.json    (read-only; localhost only)
const fs = require('node:fs');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const B = arg('kiwix', 'http://127.0.0.1:8092'), out = arg('out', 'corpus.json');
if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(B)) throw Error('local servers only');
const unent = s => s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&nbsp;/g, ' ');
const strip = h => unent(h.replace(/<(script|style|nav|table|sup)\b[\s\S]*?<\/\1>/gi, ' ').replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
const BOOKS = ['ready.gov_en_all_2026-10', 'irp.fas.org_en_military-medicine_2026-10'];
const WIN = 600, STEP = 500;   // passage length and step, in characters; cut back to a sentence start
function passages(text) {
  const o = []; for (let s = 0; s < text.length; s += STEP) { let a = s; if (s) { const m = text.slice(Math.max(0, s - 80), s).search(/[.!?]\s+[^.!?]*$/); if (m >= 0) a = Math.max(0, s - 80) + m + 2; }
    const t = text.slice(a, a + WIN).trim(); if (t.length > 120) o.push({ at: a, text: t }); if (a + WIN >= text.length) break; } return o;
}
(async () => {
  const all = [];
  for (const book of BOOKS) {
    const pages = [], paths = new Set();
    // list the book's pages by asking the library's title lookup for every two-letter start (the ZIMgit books are PDF libraries with no readable pages: left out)
    const L = 'abcdefghijklmnopqrstuvwxyz'.split('');
    for (const x of L) for (const y of L) { try { const j = await (await fetch(`${B}/suggest?content=${book}&count=100&term=${x}${y}`)).json();
      for (const h of j) if (h.kind === 'path' && h.path) paths.add(h.path); } catch {} }
    for (const pa of paths) { if (/^www\.ready\.gov\/(hi|pt-br|de|nl|fr|it|ja|ko|ru|zh|ar|es|vi|ht|tl|pl|tr|uk)\//.test(pa)) continue;
      let html; try { const r = await fetch(`${B}/content/${book}/${pa}`); if (!r.ok || !/html/.test(r.headers.get('content-type') || '')) continue; html = await r.text(); } catch { continue; }
      pages.push({ link: `/content/${book}/${pa}`, title: (html.match(/<title>([^<]*)<\/title>/) || [])[1] || pa, text: strip(html).replace(/\S{60,}/g, ' ').slice(0, 60000) }); }
    const dup = new Set(); let n = 0;
    for (const pg of pages) { const key = pg.text.slice(0, 400); if (dup.has(key) || pg.text.length < 200) continue; dup.add(key);
      for (const ps of passages(pg.text)) { all.push({ book, title: unent(pg.title), link: pg.link, at: ps.at, text: ps.text }); n++; } }
    console.error(book, 'pages', pages.length, 'passages', n);
  }
  fs.writeFileSync(out, JSON.stringify({ win: WIN, step: STEP, passages: all }));
  console.error('total passages', all.length, 'chars', all.reduce((a, p) => a + p.text.length, 0));
})();
