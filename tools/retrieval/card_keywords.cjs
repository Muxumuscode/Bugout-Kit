// Keyword card matching exactly as the app does it (matchCards over keys), for the card experiment. Reads {queries:[...]} JSON on stdin, prints top-two card ids per query.
const fs = require('node:fs'), path = require('node:path'), vm = require('node:vm');
const root = path.join(__dirname, '..', '..'), rd = p => fs.readFileSync(path.join(root, p), 'utf8').replaceAll('\r', '');
const js = rd('mux/web/index.html').split('<script>')[1].split('</script>')[0];
const block = (a, b) => { const i = js.indexOf(a), j = js.indexOf(b, i + 1); if (i < 0 || j <= i) throw Error('missing ' + a); return js.slice(i, j); };
const scope = { CARDS: JSON.parse(rd('mux/web/cards.json')).cards, ES: JSON.parse(rd('mux/web/cards-es.json')).cards };
const api = vm.runInNewContext([block('const fold =', '\n'), block('function matchCards(', '\n}\n') + '\n}', '(q => matchCards(q, 2).map(c => c.id))'].join('\n'), scope);
const { queries } = JSON.parse(fs.readFileSync(0, 'utf8'));
process.stdout.write(JSON.stringify(queries.map(api)));
