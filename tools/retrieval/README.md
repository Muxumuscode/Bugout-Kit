# Offline retrieval pilot

Run from this directory with Node 24 and Python 3.11 with SQLite FTS5.
The benchmark invokes the actual searchDocs and manualEvidence functions
from mux/web/index.html via Node. Only run against trusted local source.
For the lexical tests alone run python bench.py --lexical.

For the full test, run these setup commands once in PowerShell.

```powershell
python -m pip install --target .cache/libs numpy==2.4.6 onnxruntime==1.23.2 tokenizers==0.22.1
$url = 'https://huggingface.co/Xenova/multilingual-e5-small/resolve/761b726dd34fb83930e26aab4e9ac3899aa1fa78'
Invoke-WebRequest "$url/onnx/model_quantized.onnx" -OutFile .cache/model_quantized.onnx
Invoke-WebRequest "$url/tokenizer.json" -OutFile .cache/tokenizer.json
python bench.py
```

The model and tokenizer total 135.4 MB. Subsequent runs need no network.
See .cache/results.json for per-query labels, top two hits and cosine scores.

## Pilot on commit 1e450d8

24 hand-labeled English questions and their Spanish equivalents, plus
eight intentionally unrelated queries. One expected section per positive.
The manual track includes bilingual Words metadata. The document track
uses the same 27 sections without those keyword lines as simulated imported
documents, one passage each. Compare within tracks. This bypasses document
parsing, chunking, routing, generation, verification and emergency cards.

| Method | Top 1 /48 | Top 2 /48 | EN @2 /24 | ES @2 /24 | Off-topic returns /8 |
|---|---:|---:|---:|---:|---:|
| Current manual |35|39|20|19|3|
| BM25 manual |39|40|20|20|2|
| Current documents |17|17|17|0|0|
| BM25 documents |19|24|19|5|1|
| E5 documents |32|38|20|18|8|
| Reciprocal rank fusion |32|36|19|17|8|
| Fill vacant document slots with E5 |33|38|20|18|8|
| Fill vacant manual slots with E5 |35|39|20|19|8|
| Fill document slots only above or at 0.83 |24|24|19|5|0|

BM25 uses FTS5 OR across app terms. E5 uses query/passage prefixes,
512-token truncation, mean pooling, normalized float vectors and exact
cosine search. Fusion combines the first ten BM25 and E5 candidates with
k=60. CPU execution with four intra-op threads took 1.4 to 2.1 seconds
to embed sections and roughly 5 to 6 ms median per warm query including
search, excluding model load. Vectors occupied 41,472 bytes.

Unfiltered vector search always returns something. An off-topic return is
a retrieval failure, not proof of a wrong generated answer. The best scores
overlapped (in scope 0.777-0.900, unrelated 0.719-0.829). The 0.83 cutoff
was selected after inspection and is overfit. Do not deploy it. E5 missed
the driver backup question that lexical search got right.

Next, test against held-out manuals and real document chunks with hard
negatives, measure cold start and memory on Android, and test whether a
separate relevance check can reject weak evidence. Never let a vector hit
alone bypass a medical refusal. Run the existing safety suite before any
production integration. No personal data or conversation history required.

## Separate document test

Run `python evaluate.py --bugout` after setup. Six repository files outside
the pilot manual yield eight passages. We normalize whitespace per page and
slice 1,300 characters every 1,100, matching the plain-text path for these
files. Python counts Unicode code points, so offsets can differ from JS for
non-BMP characters. No PDF or EPUB extraction is tested. A hit requires the
labeled passage to contain a specific answer excerpt in the expected file.

| Method | First /24 | Top two /24 | EN /12 | ES /12 | Unsupported returns /12 |
|---|---:|---:|---:|---:|---:|
| Current document search |12|13|11|2|8|
| E5 |22|24|12|12|12|
| E5 cosine at least 0.83 |7|7|7|0|4|
| E5 lead over second place at least 0.03 |11|11|7|4|4|

Both gates accept or reject the entire pair. Even choosing a cutoff after
seeing these results, the highest unsupported cosine leaves only three
correct top-two hits above it. The largest unsupported lead leaves zero.
For example, the vault instructions discuss storing the master password.
They cannot answer how to reset a forgotten one, yet that question scored
about 0.87. Use E5 for finding candidate passages. Before generating answers,
test a separate evidence check that must identify a supporting quote and
abstain when the requested detail is missing. This small paired sample
measures retrieval only. The file set is small enough that two hits already
cover a quarter of the corpus.

## Reuse outside Bugout

Copy encoder.py and the two model assets in the adjacent .cache directory,
and install the Python dependencies above. No Node or Bugout code is needed
for this example. Build once per corpus and keep the index in memory.

```python
from encoder import PassageIndex

passages = {'schedule': 'The bus leaves at eight.', 'pets': 'Cats sleep in the sun.'}
index = PassageIndex(passages)
for key, score in index.search('¿A qué hora sale el autobús?', k=1):
    print(key, score, passages[key])
```

For another corpus, copy evaluate.py too. Run
`python evaluate.py questions.tsv --root path/to/project` without --bugout.
Use trusted UTF-8 TSV with no header. Each row has four tab-separated fields
in order, relative source path, exact whitespace-normalized excerpt, English
question and Spanish question. Use a dash in each of the first two fields
for unsupported pairs. Include at least one positive pair. Only files named
by positive rows are indexed. A new run replaces .cache/evaluation.json
with questions, passage IDs, scores and rankings. Keep this file private.
