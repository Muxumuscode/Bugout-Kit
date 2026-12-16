"""Evaluate bilingual retrieval on local UTF-8 documents with evidence labels."""
import argparse
import csv
import json
import re
import subprocess
from pathlib import Path
from time import perf_counter

HERE = Path(__file__).resolve().parent


def dataset(path, root):
    chunks, cases = {}, []
    with path.open(encoding='utf-8-sig', newline='') as f:
        for doc, quote, en, es in csv.reader(f, delimiter='\t', quoting=csv.QUOTE_NONE):
            targets = []
            if doc != '-':
                if doc not in chunks:
                    text = (root / doc).read_text(encoding='utf-8-sig')
                    chunks[doc] = {}
                    for page, raw in enumerate(text.split('\f'), 1):
                        body = re.sub(r'\s+', ' ', raw).strip()
                        for offset in range(0, len(body), 1100):
                            key = f'{doc}#{page}:{offset}'
                            chunks[doc][key] = body[offset:offset+1300]
                targets = [k for k, v in chunks[doc].items() if quote and quote in v]
                if not targets:
                    raise ValueError(f'No chunk contains {quote!r} in {doc}')
            for lang, query in [('en', en), ('es', es)]:
                cases.append(dict(lang=lang, query=query, targets=targets))
    return {k: v for group in chunks.values() for k, v in group.items()}, cases


def evaluate(rows, method):
    pos = [r for r in rows if r['targets']]
    neg = [r for r in rows if not r['targets']]
    def hit(row, k):
        return bool(set(row['targets']).intersection(row[method][:k]))
    counts = [sum(hit(r, k) for r in pos) for k in (1, 2)]
    counts.extend(sum(hit(r, 2) for r in pos if r['lang'] == lang) for lang in ('en', 'es'))
    print(f'{method:16}', *counts, sum(bool(r[method]) for r in neg))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('cases', type=Path, nargs='?', default=HERE/'holdout.tsv')
    parser.add_argument('--root', type=Path, default=HERE.parents[1])
    parser.add_argument('--bugout', action='store_true', help='Run the Bugout JS baseline too')
    args = parser.parse_args()
    corpus, rows = dataset(args.cases, args.root)
    names = list(corpus)
    print(len(names), 'chunks,', len(rows), 'queries,', sum(not r['targets'] for r in rows), 'unsupported')
    if args.bugout:
        payload = dict(sections=[], docs=[dict(doc=k, text=v) for k,v in corpus.items()],
                       queries=[r['query'] for r in rows])
        base = subprocess.check_output(['node', 'baseline.cjs'], cwd=HERE,
                                       input=json.dumps(payload).encode())
        for row, (_, _, docs) in zip(rows, json.loads(base), strict=True):
            row['current'] = docs

    start = perf_counter()
    from encoder import PassageIndex
    print('Encoder load including imports (s)', round(perf_counter()-start, 2))
    index = PassageIndex(corpus)
    for row in rows:
        hits = index.search(row['query'])
        best = hits[0][1]
        gap = best - hits[1][1] if len(hits) > 1 else 0
        top = [key for key, _ in hits]
        row.update(score=best, gap=gap, dense=top)
        row['cosine >= .83'] = top if best >= .83 else []
        row['gap >= .03'] = top if gap >= .03 else []
    print('method           @1 @2 EN@2 ES@2 unsupported returns')
    if args.bugout:
        evaluate(rows, 'current')
    for method in ('dense', 'cosine >= .83', 'gap >= .03'):
        evaluate(rows, method)
    for field in ('score', 'gap'):
        limit = max((r[field] for r in rows if not r['targets']), default=None)
        if limit is not None:
            hits = sum(bool(set(r['targets']).intersection(r['dense'])) and r[field] > limit
                       for r in rows)
            print(field, 'top-two hits above highest unsupported value:', hits)
    (HERE/'.cache/evaluation.json').write_text(json.dumps(rows, indent=2), encoding='utf8')


if __name__ == '__main__':
    main()
