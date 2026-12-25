// Blind test sampler: draws random pages from the LOCAL library with a fixed seed, so topics are not chosen by the person writing questions.
// node blind_sample.cjs --seed 20261225 --n 60 --out sample.json     Read-only; localhost only.
const fs = require('node:fs');
const arg = (k, d) => { const i = process.argv.indexOf('--' + k); return i > 0 ? process.argv[i + 1] : d; };
const B = 'http://127.0.0.1:8092', seed = +arg('seed', 1), n = +arg('n', 60), out = arg('out', 'sample.json');
let a = seed >>> 0; const rnd = () => { a = (a + 0x6D2B79F5) >>> 0; let t = a; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; };
const BOOKS = [['mdwiki_en_all_maxi_2025-11', 'en', 16], ['ready.gov_en_all_2026-10', 'en', 4], ['wikipedia_es_medicine_maxi_2026-10', 'es', 14]];
const unent = s => s.replace(/&amp;/g, '&').replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&#39;/g, "'");
const strip = h => unent(h.replace(/<(script|style|nav|table|sup)\b[\s\S]*?<\/\1>/gi, ' ').replace(/<[^>]+>/g, ' ')).replace(/\s+/g, ' ').trim();
const L = 'abcdefghijklmnoprstuvwy'.split(''), pick = a => a[Math.floor(rnd() * a.length)], res = [], seen = new Set();
(async () => { let tries = 0; while (res.length < n && tries++ < 2000) {
  let r = rnd() * 34, bk = BOOKS.find(b => (r -= b[2]) < 0) || BOOKS[0];
  const term = pick(L) + pick('aeioulnrst'.split('')); let j; try { j = await (await fetch(`${B}/suggest?content=${bk[0]}&count=40&term=${term}`)).json(); } catch { continue; }
  j = j.filter(h => h.kind === 'path' && h.path && !/\/(es|hi|pt-br|de|nl|fr)\//.test(h.path) && !(bk[0].startsWith('ready') && /node|collection/.test(h.path))); if (!j.length) continue; const h = pick(j);
  if (seen.has(bk[0] + h.path)) continue; seen.add(bk[0] + h.path);
  const t = strip(await (await fetch(`${B}/content/${bk[0]}/${h.path}`)).text()); if (t.length < 2500) continue;
  res.push({ book: bk[0], lang: bk[1], title: h.value, path: h.path, lead: t.slice(0, 700) }); }
  fs.writeFileSync(out, JSON.stringify(res, null, 1)); res.forEach((r, i) => console.log(i, r.lang, '|', r.title, '|', r.lead.slice(r.title.length * 2 > 150 ? 0 : 0, 420))); })();
