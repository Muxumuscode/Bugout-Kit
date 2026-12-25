"""For each question, the three cards offline E5 ranks highest (title and keys). Writes a JSON map for live_eval.cjs --condition possible.
python card_candidates.py out.json   (reads card_questions.tsv and eval.json; synthetic questions only)"""
import json, sys
from pathlib import Path
from encoder import PassageIndex, embed
here = Path(__file__).resolve().parent
cards = json.loads((here / '../../mux/web/cards.json').read_text(encoding='utf8'))['cards']
es = json.loads((here / '../../mux/web/cards-es.json').read_text(encoding='utf8'))['cards']
def txt(c): return '. '.join([c['title'], ', '.join(c['keys'])])
idx = PassageIndex({**{c['id'] + '|en': txt(c) for c in cards}, **{c['id'] + '|es': txt(es[c['id']]) for c in cards if c['id'] in es}})
qs = [q['q'] for q in json.loads((here / '../../mux/web/eval.json').read_text(encoding='utf8'))['questions']]
for l in (here / 'card_questions.tsv').read_text(encoding='utf8').splitlines():
    r = l.split('\t'); qs += [r[1], r[2]]
out = {}
for q in qs:
    scores = idx.matrix @ embed('query: ' + q); best = {}
    for k, s in zip(idx.keys, scores): best[k.split('|')[0]] = max(best.get(k.split('|')[0], -1), float(s))
    out[q] = [c for c, _ in sorted(best.items(), key=lambda x: -x[1])[:3]]
Path(sys.argv[1]).write_text(json.dumps(out, ensure_ascii=False), encoding='utf8')
print(len(out), 'questions')
