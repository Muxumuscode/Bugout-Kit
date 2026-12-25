"""Step 2b stage 2: meaning-search index (offline E5) over the passages from library_corpus.cjs, tried on the 30 library questions.
python library_index.py corpus.json pool_index.json   -> prints index size, build time, and how often the answer fact is in the top 3 / top 5 passages.
Also writes pool_index.json (top 5 passages per question) so library_eval.cjs can run the models on them. Local only; synthetic questions only."""
import json, re, sys, time, unicodedata
from pathlib import Path
import numpy as np
from encoder import embed
here = Path(__file__).resolve().parent
fold = lambda s: ''.join(c for c in unicodedata.normalize('NFD', s.lower()) if unicodedata.category(c) != 'Mn')
corpus = json.loads(Path(sys.argv[1]).read_text(encoding='utf8'))['passages']
Q = json.loads((here / (sys.argv[3] if len(sys.argv) > 3 else 'library_questions.json')).read_text(encoding='utf8'))['items']
t0 = time.time()
clean = lambda x: str(x or '').encode('utf-8', 'ignore').decode('utf-8')
M = np.stack([embed('passage: ' + clean(p.get('title')) + '. ' + clean(p['text'])) for p in corpus]).astype(np.float32)
build = time.time() - t0
print(f'passages {len(corpus)}  build {build:.0f}s ({build/len(corpus)*1000:.0f} ms each)  matrix {M.nbytes/1e6:.1f} MB (float32, 384 numbers each)  text {sum(len(p["text"]) for p in corpus)/1e6:.2f} MB')
def has(groups, texts): t = fold(' '.join(texts)); return all(any(re.search(r, t, re.I) for r in g) for g in groups)
rows = {'en': [0, 0, 0, 0], 'es': [0, 0, 0, 0]}; pool = {}; per = []
for it in Q:
    for lg in ('en', 'es'):
        if lg not in it: continue
        q = it[lg]; sc = M @ embed('query: ' + q); order = (-sc).argsort(kind='stable')[:5]
        pool[q] = {'id': it['id'], 'lg': lg, 'titles': [], 'articles': [{'title': corpus[i]['title'], 'link': corpus[i]['link'], 'text': corpus[i]['text']} for i in order]}
        if it['kind'] != 'fact': per.append((it['id'], lg, 'none', round(float(sc[order[0]]), 3))); continue
        must = it['mustEn'] if lg == 'en' else it['mustEs']
        inc = has(must, [p['text'] for p in corpus])   # does the fact exist anywhere in this small corpus?
        t3 = has(must, [corpus[i]['text'] for i in order[:3]]); t5 = has(must, [corpus[i]['text'] for i in order[:5]])
        r = rows[lg]; r[0] += 1; r[1] += inc; r[2] += t3; r[3] += t5; per.append((it['id'], lg, 'in corpus' if inc else 'not in corpus', 'top3' if t3 else '-', 'top5' if t5 else '-', round(float(sc[order[0]]), 3)))
for lg, r in rows.items(): print(f'{lg.upper()}: questions {r[0]}  fact exists in this corpus {r[1]}  in top 3 passages {r[2]}  in top 5 {r[3]}')
for x in per: print(*x)
Path(sys.argv[2]).write_text(json.dumps({'kiwix': 'index', 'n': len(pool), 'pool': pool}, ensure_ascii=False), encoding='utf8')
