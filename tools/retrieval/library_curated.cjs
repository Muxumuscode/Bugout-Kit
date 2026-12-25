// Step 2c stage 1: read the hand-picked pages (curated_pages.json) plus every Ready.gov page (English and Spanish) from the LOCAL library
// into passages. node library_curated.cjs --kiwix http://127.0.0.1:8092 --out corpus3.json     Read-only; localhost only.
const fs = require('node:fs'), path = require('node:path');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const B = arg('kiwix', 'http://127.0.0.1:8092'), out = arg('out', 'corpus3.json');
if (!/^http:\/\/(127\.0\.0\.1|localhost)[:/]/.test(B)) throw Error('local servers only');
const cur = JSON.parse(fs.readFileSync(path.join(__dirname, 'curated_pages.json'), 'utf8'));
const unent = s => s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'").replace(/&nbsp;/g, ' ');
const strip = h => unent(h.replace(/<(script|style|nav|table|sup)\b[\s\S]*?<\/\1>/gi, ' ').replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim().replace(/\S{60,}/g, ' ');
const norm = s => s.toLowerCase().normalize('NFD').replace(/[\u0300-\u036f]/g, '').replace(/[^a-z0-9]+/g, ' ').trim();
const CAP = 12000, WIN = 600, STEP = 500;
const cut = text => { const o = []; text = text.slice(0, CAP); for (let s = 0; s < text.length; s += STEP) { let a = s; if (s) { const m = text.slice(Math.max(0, s - 80), s).search(/[.!?]\s+[^.!?]*$/); if (m >= 0) a = Math.max(0, s - 80) + m + 2; }
  const t = text.slice(a, a + WIN).trim(); if (t.length > 120) o.push({ at: a, text: t }); if (a + WIN >= text.length) break; } return o; };
(async () => {
  const all = [], missing = [], seen = new Set(), stats = {};
  const add = (book, lang, title, link, text, group) => { const k = text.slice(0, 300); if (text.length < 200 || seen.has(k)) return false; seen.add(k); const ps = cut(text); ps.forEach(p => all.push({ book, lang, group, title, link, at: p.at, text: p.text })); stats[group] = (stats[group] || 0) + ps.length; return true; };
  for (const lang of ['en', 'es']) for (const [book, titles] of Object.entries(cur[lang])) for (const t of titles) {
    let hit = null; try { const j = await (await fetch(`${B}/suggest?content=${book}&count=8&term=${encodeURIComponent(t)}`)).json();
      hit = j.find(h => h.kind === 'path' && h.path && norm(h.value || '') === norm(t)) || j.find(h => h.kind === 'path' && h.path && norm(h.value || '').startsWith(norm(t))); } catch {}
    if (!hit) { missing.push(lang + ':' + t); continue; }
    try { const html = await (await fetch(`${B}/content/${book}/${hit.path}`)).text(); add(book, lang, hit.value, `/content/${book}/${hit.path}`, strip(html), 'picked-' + lang); } catch { missing.push(lang + ':' + t + ' (read failed)'); } }
  // every Ready.gov page, English and Spanish
  const book = 'ready.gov_en_all_2026-10', paths = new Set(), L = 'abcdefghijklmnopqrstuvwxyz'.split('');
  for (const x of L) for (const y of L) { try { for (const h of await (await fetch(`${B}/suggest?content=${book}&count=100&term=${x}${y}`)).json()) if (h.kind === 'path' && h.path) paths.add(h.path); } catch {} }
  for (const pa of paths) { const m = pa.match(/^www\.ready\.gov\/(hi|pt-br|de|nl|fr|it|ja|ko|ru|zh|ar|vi|ht|tl|pl|tr|uk)\//); if (m) continue; const lang = /^www\.ready\.gov\/es\//.test(pa) ? 'es' : 'en';
    try { const r = await fetch(`${B}/content/${book}/${pa}`); if (!r.ok || !/html/.test(r.headers.get('content-type') || '')) continue; const html = await r.text(); add(book, lang, (html.match(/<title>([^<]*)<\/title>/) || [])[1] || pa, `/content/${book}/${pa}`, strip(html), 'ready-' + lang); } catch {} }
  fs.writeFileSync(out, JSON.stringify({ win: WIN, step: STEP, cap: CAP, passages: all, missing }));
  console.error('passages', all.length, 'chars', all.reduce((a, p) => a + p.text.length, 0), JSON.stringify(stats), 'titles not found', missing.length); console.error(missing.join(' | '));
})();
