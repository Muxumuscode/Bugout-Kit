"""Plain-language card matching: app keyword matching vs offline E5 meaning search over card text.
Run after the README setup: python cards_probe.py   (needs node on PATH; no network)
Questions are in card_questions.tsv: expected card ids (| separates accepted answers), English, Spanish. A dash marks an unsupported question.
Retrieval only: no generator. A returned card is a candidate, never proof that the card answers the question."""
import json, subprocess, hashlib
from pathlib import Path
from encoder import PassageIndex, embed
import numpy as np

here = Path(__file__).resolve().parent
cards = json.loads((here / '../../mux/web/cards.json').read_text(encoding='utf8'))['cards']
es = json.loads((here / '../../mux/web/cards-es.json').read_text(encoding='utf8'))['cards']
rows = [l.split('\t') for l in (here / 'card_questions.tsv').read_text(encoding='utf8').splitlines() if l]
sup = [(r[0].split('|'), r[1], r[2]) for r in rows if r[0] != '-']
uns = [(r[1], r[2]) for r in rows if r[0] == '-']

def text(c, mode):
    parts = [c['title']]
    if mode in ('keys', 'full'): parts.append(', '.join(c['keys']))
    if mode in ('steps', 'full'): parts += c['steps']
    return '. '.join(parts)

def build(mode):
    passages = {}
    for c in cards:
        passages[c['id'] + '|en'] = text(c, mode)
        passages[c['id'] + '|es'] = text(es.get(c['id'], c), mode) if c['id'] in es else text(c, mode)
    return PassageIndex(passages)

def rank(index, q):
    scores = index.matrix @ embed('query: ' + q)
    best = {}
    for key, s in zip(index.keys, scores):
        cid = key.split('|')[0]; best[cid] = max(best.get(cid, -1), float(s))
    return sorted(best.items(), key=lambda x: -x[1])

def kw(queries):
    out = subprocess.run(['node', str(here / 'card_keywords.cjs')], input=json.dumps({'queries': queries}), capture_output=True, text=True, check=True, encoding='utf8')
    return json.loads(out.stdout)

qs_en = [s[1] for s in sup]; qs_es = [s[2] for s in sup]
kw_en, kw_es = kw(qs_en), kw(qs_es)
kw_un = kw([u[0] for u in uns] + [u[1] for u in uns])
n = len(sup)
print('fixtures: card_questions.tsv sha256 %s, supported %d pairs, unsupported %d pairs' % (hashlib.sha256((here / 'card_questions.tsv').read_bytes()).hexdigest()[:12], n, len(uns)))

def hit(ids, exp, k): return any(i in exp for i in ids[:k])
def line(name, f_en, f_es, f_un_en, f_un_es):
    print('%-26s first EN %2d/%d ES %2d/%d | top2 EN %2d/%d ES %2d/%d | unsupported returns EN %d/%d ES %d/%d' % (name, f_en[0], n, f_es[0], n, f_en[1], n, f_es[1], n, f_un_en, len(uns), f_un_es, len(uns)))

def tally(ranked_en, ranked_es):
    return ((sum(hit(r, s[0], 1) for r, s in zip(ranked_en, sup)), sum(hit(r, s[0], 1) for r, s in zip(ranked_es, sup))),
            (sum(hit(r, s[0], 2) for r, s in zip(ranked_en, sup)), sum(hit(r, s[0], 2) for r, s in zip(ranked_es, sup))))

# keyword baseline = what the app does today
(f1, f2) = tally(kw_en, kw_es)
print('--- keyword matching (the app today)')
line('keywords', (f1[0], f2[0]), (f1[1], f2[1]), sum(1 for x in kw_un[:len(uns)] if x), sum(1 for x in kw_un[len(uns):] if x))
wrong_kw = sum(1 for r, s in zip(kw_en + kw_es, sup + sup) if r and r[0] not in s[0])
print('keyword: a card shown first that is NOT an accepted answer: %d of %d questions; no card at all: %d' % (wrong_kw, 2 * n, sum(1 for r in kw_en + kw_es if not r)))

for mode in ('keys', 'steps', 'full'):
    idx = build(mode)
    r_en = [[c for c, _ in rank(idx, q)] for q in qs_en]; r_es = [[c for c, _ in rank(idx, q)] for q in qs_es]
    s_en = [rank(idx, q) for q in qs_en]; s_es = [rank(idx, q) for q in qs_es]
    u_en = [rank(idx, u[0])[0][1] for u in uns]; u_es = [rank(idx, u[1])[0][1] for u in uns]
    (a, b) = tally(r_en, r_es)
    print('--- E5 over card %s' % mode)
    line('E5', (a[0], b[0]), (a[1], b[1]), len(uns), len(uns))
    top_ok = [s[0][1] for s, e in zip(s_en + s_es, sup + sup) if s[0][0] in e[0]]
    top_bad = [s[0][1] for s, e in zip(s_en + s_es, sup + sup) if s[0][0] not in e[0]]
    print('E5 top score: correct first %.3f-%.3f (n=%d); wrong first %s; unsupported top %.3f-%.3f' % (min(top_ok), max(top_ok), len(top_ok), ('%.3f-%.3f (n=%d)' % (min(top_bad), max(top_bad), len(top_bad))) if top_bad else 'none', min(u_en + u_es), max(u_en + u_es)))
    print('E5 top three: EN %d/%d ES %d/%d' % (sum(hit(r, e[0], 3) for r, e in zip(r_en, sup)), n, sum(hit(r, e[0], 3) for r, e in zip(r_es, sup)), n))
    # hybrid: keyword cards first (as today), then fill to two from E5
    def hyb(kwr, r): 
        out = list(kwr[:2])
        for c in r:
            if len(out) >= 2: break
            if c not in out: out.append(c)
        return out
    h_en = [hyb(k, r) for k, r in zip(kw_en, r_en)]; h_es = [hyb(k, r) for k, r in zip(kw_es, r_es)]
    (a, b) = tally(h_en, h_es)
    line('keywords then E5 fill', (a[0], b[0]), (a[1], b[1]), len(uns), len(uns))
    # misses
    miss = [(s[0][0], q[:48], r[:2]) for q, s, r in zip(qs_en, sup, r_en) if not hit(r, s[0], 2)] + [('ES ' + s[0][0], q[:48], r[:2]) for q, s, r in zip(qs_es, sup, r_es) if not hit(r, s[0], 2)]
    print('top-two misses:', miss if miss else 'none')
