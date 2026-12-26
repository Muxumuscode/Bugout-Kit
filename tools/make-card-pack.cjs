// The card pack: mux/web/pack.json names the three files an e-paper reader shows (cards, Spanish cards, emergency numbers),
// with one version for all of them and each file's size and SHA-256. A reader takes a set only when every file matches it.
//   node tools/make-card-pack.cjs           write pack.json (after changing any of the three files)
//   node tools/make-card-pack.cjs --check   only check that pack.json matches the files (exit code 1 when it does not)
// The version is the one in cards.json. Changed files must come with a new version there: readers compare versions.
const fs = require('node:fs'), path = require('node:path'), crypto = require('node:crypto');
const NAMES = ['cards.json', 'cards-es.json', 'emergency.json'];
const VERSION = /^\d{4}-\d{2}-\d{2}[a-z]?$/;   // "2026-12-26g": in this form, later text is a later version

function describe(web) {
  const version = JSON.parse(fs.readFileSync(path.join(web, 'cards.json'), 'utf8')).version;
  if (!VERSION.test(version || '')) throw new Error(`cards.json: version "${version}" is not a date with an optional letter`);
  return { format: 1, version, files: NAMES.map(name => {
    const data = fs.readFileSync(path.join(web, name)); JSON.parse(data.toString('utf8'));
    return { name, bytes: data.length, sha256: crypto.createHash('sha256').update(data).digest('hex') };
  }) };
}
const readPack = web => { try { return JSON.parse(fs.readFileSync(path.join(web, 'pack.json'), 'utf8')); } catch (e) { return null; } };
function problem(web) {
  return JSON.stringify(readPack(web)) === JSON.stringify(describe(web)) ? '' : 'pack.json does not match the card files. Raise "version" in cards.json, then run: node tools/make-card-pack.cjs';
}
function write(web) {
  const now = describe(web), old = readPack(web);
  if (old && JSON.stringify(old.files) !== JSON.stringify(now.files) && !(now.version > old.version))
    throw new Error(`the files changed but the version did not go up (${old.version} -> ${now.version}). Raise "version" in cards.json first: readers compare it.`);
  fs.writeFileSync(path.join(web, 'pack.json'), JSON.stringify(now, null, 1) + '\n');
  return now;
}
module.exports = { describe, problem, write, NAMES, VERSION };
if (require.main === module) {
  const web = path.join(__dirname, '..', 'mux', 'web');
  try {
    if (process.argv.includes('--check')) { const p = problem(web); if (p) throw new Error(p); console.log('pack.json matches the card files'); }
    else { const p = write(web); console.log(`pack.json: ${p.version}, ${p.files.reduce((n, f) => n + f.bytes, 0)} bytes in ${p.files.length} files`); }
  } catch (e) { console.error(e.message); process.exitCode = 1; }
}
