const fs = require('node:fs');
const html = fs.readFileSync('../../mux/web/index.html','utf8').replaceAll('\r','');
const lines = html.split('\n');
function extract(start, end) {
  const i = lines.findIndex(x => x.startsWith(start));
  const j = lines.findIndex((x,k) => k >= i && x.startsWith(end));
  if (i < 0 || j < 0) throw Error('Missing search code: '+start);
  return lines.slice(i,j+1).join('\n');
}
const source = [
  extract('const fold =','const fold ='),
  extract('const STOP =','const terms ='),
  extract('function manualEvidence(', '}'),
  extract('function searchDocs(', '}'),
  'return q => [terms(q),manualEvidence(q).map(x=>x.text.split("\\n")[0]),searchDocs(q,2).map(x=>x.title)]'
].join('\n');
const {sections,docs,queries} = JSON.parse(fs.readFileSync(0,'utf8'));
const search = new Function('MANUAL','DOCIDX',source)(sections,docs);
process.stdout.write(JSON.stringify(queries.map(search)));
