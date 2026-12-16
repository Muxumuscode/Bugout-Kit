"""Run with Python 3.11 and Node. No network access during benchmarking."""
import json, re, sqlite3, subprocess, sys
from time import perf_counter
from pathlib import Path

root = Path(__file__).resolve().parent
cache = root / '.cache'
cache.mkdir(exist_ok=True)
sys.path.insert(0, str(cache / 'libs'))
manual = (root / '../../mux/web/manual.md').read_text(encoding='utf8')
sections = [x.strip() for x in re.split(r'\n(?=## )', manual) if x.startswith('## ')]
titles = [x.splitlines()[0] for x in sections]
cases = []
for row in (root/'cases.tsv').read_text(encoding='utf8').splitlines():
    label, en, es = row.split('\t')
    if label != '-':
        target, = [i for i,t in enumerate(titles) if t.startswith('## '+label)]
    for lang, q in [('en',en), ('es',es)]:
        cases.append((lang, q, None if label == '-' else target))
queries = [q for _,q,_ in cases]
texts = [re.sub(r'(?m)^Words:.*', '', s).strip() for s in sections]
docs = [dict(doc=t,text=x) for t,x in zip(titles,texts)]
payload = dict(sections=sections, docs=docs, queries=queries)
base = json.loads(subprocess.check_output(['node','baseline.cjs'],cwd=root,
                  input=json.dumps(payload).encode()))
db = sqlite3.connect(':memory:')
db.execute('CREATE VIRTUAL TABLE corpus USING fts5(body)')
def lexical(data):
    db.execute('DELETE FROM corpus')
    db.executemany('INSERT INTO corpus(rowid,body) VALUES(?,?)',enumerate(data,1))
    ranks = []
    for words,_,_ in base:
        expr = ' OR '.join('"'+w+'"' for w in dict.fromkeys(words))
        ranks.append([i-1 for i, in db.execute(
            'SELECT rowid FROM corpus WHERE corpus MATCH ? ORDER BY rank,rowid LIMIT 10',
            (expr,))] if expr else [])
    return ranks

def report(name, ranks):
    positives = [(lang,target,r) for (lang,_,target),r in zip(cases,ranks) if target is not None]
    hits = [sum(t in r[:k] for _,t,r in positives) for k in (1,2)]
    split = [sum(t in r[:2] for l,t,r in positives if l==lang) for lang in ('en','es')]
    noise = sum(bool(r) for (_,_,t),r in zip(cases,ranks) if t is None)
    print(f'{name:20} {hits[0]:3} {hits[1]:3} {split[0]:3} {split[1]:3} {noise:3}')
    for row,r in zip(details,ranks):
        row[name] = [titles[i] for i in r[:2]]

details = [dict(query=q,target=titles[t] if t is not None else None) for _,q,t in cases]
print(len(titles),'sections,',len(cases),'queries')
print('method                @1  @2  EN  ES off-topic returns')
for name,col in [('manual',1),('docs',2)]:
    report(name,[[titles.index(t) for t in b[col]] for b in base])
bm = lexical(texts)
report('BM25 docs',bm)
report('BM25 manual',lexical(sections))
if '--lexical' in sys.argv:
    sys.exit(0)

from encoder import embed
import numpy as np

start = perf_counter()
matrix = np.stack([embed('passage: '+x) for x in texts])
print('Index seconds',round(perf_counter()-start,2),'vector bytes',matrix.nbytes)
times, semantic, hybrid = [], [], []
for row, q, lex in zip(details,queries,bm):
    start = perf_counter()
    scores = matrix @ embed('query: '+q)
    top = scores.argsort()[::-1][:10].tolist()
    times.append((perf_counter()-start)*1000)
    semantic.append(top)
    row['best_score'] = float(scores[top[0]])
    fused = {}
    for ranking in (top,lex):
        for rank,i in enumerate(ranking,1):
            fused[i] = fused.get(i,0) + 1/(60+rank)
    hybrid.append(sorted(fused,key=fused.get,reverse=True))
report('E5 docs',semantic)
report('RRF docs',hybrid)
def backfill(col, threshold):
    for b, row, ranked in zip(base, details, semantic):
        current = [titles.index(t) for t in b[col]]
        extras = ranked if row['best_score'] >= threshold else []
        yield list(dict.fromkeys(current + extras))[:2]

report('Docs + fill',list(backfill(2,0)))
report('Manual + fill',list(backfill(1,0)))
# Exploratory only. Chosen after seeing this small set, not a release threshold.
report('Docs + fill .83',list(backfill(2,.83)))
print('Query ms median/p95',np.round(np.percentile(times,[50,95]),1))
for positive in (True,False):
    scores = [r['best_score'] for r in details if bool(r['target'])==positive]
    print('In scope' if positive else 'Out of scope',np.round([min(scores),max(scores)],3))
(cache/'results.json').write_text(json.dumps(details,indent=2),encoding='utf8')
