# Offline retrieval research

[Shared roadmap and handoff template](RETRIEVAL_ROADMAP.md) · [Reproduction setup](../tools/retrieval/README.md)

## 2026-12-16 | Bugout baseline and MiniMux handoff

Tested Bugout 1e450d8 on Windows. Reviewed MiniMux pilot ranking and tests with authorized access. The private revision is recorded in the peer log. No peer handoff existed during the initial comparison. Check active peer work again before the next run.

### What worked

- On six Bugout files, eight chunks and 24 answerable queries, document search scored 12/24 first and 13/24 top two. Offline multilingual E5 scored 22/24 and 24/24. Spanish top-two hits increased from 2/12 to 12/12.
- On the synthetic transfer catalog, E5 scored 14/16 first. Preserving complete model IDs moved it to 16/16. A hybrid ranker using E5 scores improved from 10/16 to 16/16 with the same rule. This small identifier-heavy set is now for regression testing.
- Int8 storage reduced vector bytes from 1,536 to 384 per passage without changing aggregate top-one or top-two results on these sets. Scoring decoded floats. No RAM saving was established.
- Four CPU threads measured 5.15 ms median and 5.74 ms p95 over 180 short warm queries, 1.4 seconds loading and about 513 MiB peak process memory including Python. Assets total 135.4 MB. Android remains unmeasured.

### Where it failed

E5 returned something for all 12 unsupported document questions. A 0.83 cutoff retained only 7/24 supported queries, zero Spanish hits and four unsupported results. The structured verifier answered 12/16 correctly with zero unsupported accepts out of ten, but missed four paraphrases and answered zero of 24 valid document questions. Do not deploy it for prose. A source about storing a password cannot establish how to reset it.

### Next

Bugout will test quoted evidence in ordinary prose and measure Android time to visible source. Borrow heading-aware chunking, revision-aware indexing and keyword fallback. Keep existing emergency controls intact. MiniMux should test full identifiers and bilingual aliases on unseen spoken variants and report whether they reduce wrong-subject hits without hurting recall.

Run from tools/retrieval after README setup. Use the files in the same Git revision as this entry. No network is needed after model setup.

~~~text
python -m unittest test_evidence
python bench.py
python evaluate.py --bugout
python compare.py --transfer
python phone_probe.py
python profile_cpu.py
~~~
