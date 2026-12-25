// Step 2b upper-bound test: a corpus made of every article the app's search collected for any question (cut into passages like library_corpus.cjs).
// It shows whether meaning search over passages finds the fact when the article IS in the library index. node library_corpus_from_pool.cjs pool.json corpus2.json
const fs = require('node:fs'); const pool = JSON.parse(fs.readFileSync(process.argv[2], 'utf8')).pool, WIN = 600, STEP = 500, seen = new Set(), all = [];
for (const q of Object.values(pool)) for (const a of q.articles) { const key = a.text.slice(0, 300); if (!a.text || seen.has(key)) continue; seen.add(key);
  const text = a.text.slice(0, 30000);
  for (let s = 0, at; s < text.length; s += STEP) { at = s; if (s) { const m = text.slice(Math.max(0, s - 80), s).search(/[.!?]\s+[^.!?]*$/); if (m >= 0) at = Math.max(0, s - 80) + m + 2; }
    const t = text.slice(at, at + WIN).trim(); if (t.length > 120) all.push({ book: 'pool', title: a.title, link: a.link, at, text: t }); if (at + WIN >= text.length) break; } }
fs.writeFileSync(process.argv[3], JSON.stringify({ win: WIN, step: STEP, passages: all })); console.error('articles', seen.size, 'passages', all.length);
