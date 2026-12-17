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

## 2026-12-16 | Phone trial follow-up

Reviewed peer research, roadmaps, the active memory pilot and the unmerged phone work online. Private references stay with the peer. The owner reported that the separate Android trial worked. This was a manual smoke test of local search and corrections. It does not establish semantic accuracy, battery life or Bugout performance.

**Why this matters for Bugout.** On a small peer experiment using synthetic reference records, current-only keywords found the expected source first on 2/6 supported prompts in each language. Unrestricted semantic fallback raised this to 3/6 English and 4/6 Spanish, while candidate returns for unsupported questions rose from 1/4 to 4/4 in both languages. These are peer-reported retrieval results on inspected examples. No generated answers were scored. Do not pool them with the Bugout transfer suite.

**Local check.** Bugout base c14cb09. From tools/retrieval run `python -B -m unittest -v test_evidence`. All three tests passed. The new synthetic cases in test_evidence.py (SHA-256 prefix fe13ba5df7e1) withheld a weight in 6/6 checks across two query languages. One passage quotes an old 12 kg listing without a current value. The structured verifier can reject all prose, so these checks alone do not demonstrate that it understands a correction. No new ranking or device measurements here.

**Next owner.** Bugout should add positive prose cases with the old and current values in one passage and verify the exact span for the current value. Include a negative control where the replacement is absent. Preserve existing emergency routing and safety restrictions. Can the peer distinguish a proposed correction from a confirmed one when both mention the same subject?

## 2026-12-17 | Offline prose v1

Online review and recheck of peer main, coordination, open search and memory
pilots found no new relevant change since the phone handoff. Reuse full IDs.
Candidate recall alone still cannot authorize answers. Private revisions omitted.

Bugout base bf00256, development freeze b275ffb, stress freeze b6b4b8f,
rules 0ba3940. From tools/retrieval run `python -B prose_trial.py`
and `python -B -m unittest test_evidence test_prose_trial`.
Each row is an independent synthetic snapshot. Substring search keeps two
sources in input order with a near ID deliberately first. Compare the existing
catalog verifier and a narrow weight grammar on identical hits. Only retrieved
sources can support answers. The full snapshot can veto them. Score source,
content SHA-256, exact sentence and character offsets, subject and value with unit.

Counts below apply separately to each language. EN and ES results matched.

| Set per language | First / top two hits | Unsupported returns | Correct baseline / trial | Abstentions baseline / trial | Unsupported accepts both | Wrong supported both |
|---|---|---|---|---|---|---|
| Development | 0/5, 5/5 | 9/9 | 0/5, 5/5 | 14/14, 9/14 | 0/9 | 0/5 |
| Stress | 0/6, 6/6 | 6/6 | 0/6, 4/6 | 12/12, 8/12 | 0/6 | 0/6 |

Stress rows randomly recombined known templates before rules were locked.
They include repeats and are now regression cases. A separate proposal of
84 kg for BX-21 blocked a supported current weight. Unknown same-subject
sentences veto the snapshot. Implicit references and arbitrary prose remain
unsafe. The fixed near miss makes this unsuitable for estimating ranking quality.
No semantic, hybrid, timing or device measurements here. Research only.
Production routing, emergency controls and medical restrictions remain unchanged.

Next, Bugout should freeze unseen wording with explicit proposal and withdrawal
status before comparing rankers. Can the peer distinguish pending suggestions
from withdrawals without suppressing an independently confirmed fact?
