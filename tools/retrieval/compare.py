"""Read-only test of an optional external ranker with local vectors. Never send private inputs."""
import argparse
import json
import re
import subprocess
from time import perf_counter
from evaluate import HERE, dataset, evaluate
from evidence import evidence, fold


def identifiers(text):
    return set(re.findall(r'\b[a-z]+-\d+\b', fold(text)))


def run(corpus, rows, pilot, synthetic):
    import numpy as np
    from encoder import PassageIndex
    index = PassageIndex(corpus)
    names = list(corpus)
    notes = [dict(id=k, vectorId=k, title=v.splitlines()[0], text=v)
             for k, v in corpus.items()]
    # Symmetric per-row int8 storage, reconstruct unit vectors for scoring.
    packed = np.rint(index.matrix * (127 / abs(index.matrix).max(axis=1, keepdims=True))).astype('int8')
    restored = packed.astype('float32')
    restored /= np.linalg.norm(restored, axis=1, keepdims=True)
    print('Vector bytes float / int8', index.matrix.nbytes, packed.nbytes)
    times = []
    for row in rows:
        query = row['query']
        start = perf_counter()
        hits = index.search(query, 12)
        times.append((perf_counter()-start)*1000)
        row['scores'] = hits
        row['dense'] = [k for k, _ in hits]
        ids = identifiers(query)
        row['id-first'] = sorted(row['dense'], key=lambda k: not ids.issubset(identifiers(corpus[k])))
    index.matrix = restored
    for row in rows:
        row['int8'] = [k for k, _ in index.search(row['query'])]
    print('Warm ms p50/p95 excluding first', np.round(np.percentile(times[1:], [50, 95]), 2))
    methods = ['dense', 'int8', 'id-first']
    if pilot:
        assert synthetic
        payload = json.dumps(dict(notes=notes, rows=[dict(query=r['query'], scores=r['scores']) for r in rows]))
        result = subprocess.check_output(['node', str(HERE/'compare.mjs'), pilot], input=payload.encode())
        for row, (lex, mix) in zip(rows, json.loads(result), strict=True):
            row['pilot-lex'], row['pilot-E5'] = lex, mix
            ids = identifiers(row['query'])
            row['pilot-ID'] = sorted(mix, key=lambda k: not ids.issubset(identifiers(corpus[k])))
        methods.extend(['pilot-lex', 'pilot-E5', 'pilot-ID'])
    print('method           @1 @2 EN@2 ES@2 unsupported returns')
    for method in methods:
        evaluate(rows, method)
    for row in rows:
        proof = evidence(row['query'], row['id-first'][:2], corpus)
        row['evidence'] = proof
        row['verified'] = [proof['source']] if proof else []
    evaluate(rows, 'verified')
    correct = sum(bool(r['evidence']) and r['evidence']['value'] == r.get('expected')
                  and r['evidence']['source'] in r['targets'] for r in rows)
    print('Verified correct / emitted', correct, sum(bool(r['verified']) for r in rows))
    return rows


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--pilot', help='trusted checkout path for an optional local compare.mjs adapter')
    parser.add_argument('--transfer', action='store_true')
    args = parser.parse_args()
    fixture = 'transfer' if args.transfer else 'synthetic'
    data = json.loads((HERE/(fixture+'.json')).read_text(encoding='utf-8-sig'))
    rows = [dict(query=q, lang=lang, targets=[] if key == '-' else [key], expected=value)
            for key, value, en, es in data['pairs'] for lang, q in [('en', en), ('es', es)]]
    start = perf_counter()
    import encoder
    print('Encoder load seconds', round(perf_counter()-start, 2))
    print('Synthetic catalog')
    results = dict(catalog=run(data['records'], rows, args.pilot, True))
    print('Bugout documents')
    results['documents'] = run(*dataset(HERE/'holdout.tsv', HERE.parents[1]), None, False)
    (HERE/'.cache'/('comparison-'+fixture+'.json')).write_text(json.dumps(results, indent=2), encoding='utf8')


if __name__ == '__main__':
    main()
