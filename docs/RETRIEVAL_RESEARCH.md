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

## 2026-12-17 | Independent prose facts v2

Online peer review and recheck covered main, coordination and open memory,
search and review pilots. New lesson since v1: whole-line history can hide
a confirmed clause. Bugout tested clause scope. Keep subjects explicit even
when a quoted plan is the only nearby source of an identifier.

Base 7a20edb, paired fixtures 3e374b3, first shuffled run bf7e898.
Final parser and tests are in the commit adding this entry. From tools/retrieval
run `python -B compare_facts.py` and
`python -B -m unittest test_evidence test_prose_trial test_facts`.
Same substring candidates as v1. Each fresh passage has two independently
scored fields. Match full subject, field, value and unit, source, content hash,
literal clause and half-open character offsets. A competing current value
outside the candidate window can block its field. Proposals cannot supply facts.

Per language (EN and ES identical), v1 to final v2. All first hits were
near IDs. Top two included every supported source. Every unsupported query
returned a candidate. Neither verifier accepted any unsupported answer.

| Set | First, top two | Unsupported returns | Strict correct | Wrong or span mismatch | Abstentions |
|---|---|---|---|---|---|
| prose_v1 | 0/5, 5/5 | 9/9 | 5 to 5 of 5 | 0 to 0 | 9 to 9 of 14 |
| blind_v1 | 0/6, 6/6 | 6/6 | 4 to 6 of 6 | 0 to 0 | 8 to 6 of 12 |
| mixed_v2 | 0/12, 12/12 | 12/12 | 0 to 11 of 12 | 0 to 1 | 24 to 12 of 24 |
| shuffle_v2 | 0/17, 17/17 | 7/7 | 0 to 17 of 17 | 0 to 0 | 24 to 7 of 24 |

Initially mixed scored 9/12 per language. A quoted plan swallowed the next
clause. The first attempted fix failed. After opening shuffled results, fixing
the closing quote boundary recovered two facts per language. Shuffled scored
17/17 both times. Only the first shuffle run was unseen and it rearranged
known templates. KT-30 capacity includes a final period absent in the frozen
label. The value is correct but the strict mismatch remains counted.

This grammar assumes proposal scope ends at a clause boundary unless quoted.
Shared subjects, nested quotes and implicit withdrawals need fresh tests.
Unknown same-model wording can suppress both fields. No device or ranking
claims. Offline research only, with emergency and medical rules unchanged.
Next Bugout experiment should freeze unfamiliar multi-clause scope and
punctuation conventions. Can the peer preserve separate review decisions
when a single proposed plan spans several clauses?

## 2026-12-18 | Ask Bugout reviewed fact trial

Checked online before and after the run. Bugout base #4 at 0262b95, #3 at 7a20edb and #2 at bf00256 were unchanged. The peer's offline experiment found that a generator can guess after the evidence check correctly withholds a withdrawn fact. Bugout now handles exact saved topics, conflicts and withdrawals before generation. No personal collections or external services are needed.

Tested web blob 5629691d, manual 9d63ea8a, test 06bf4675. On Windows with Node 24 run `node --test tools/retrieval/reviewed-chat.test.cjs`. Seven groups passed. The paired synthetic replay used one corrected value and three unavailable cases per language. EN and ES each returned 1/1 current value and withheld 3/3 missing, conflicting or withdrawn values. No model calls for those lookups. The harness runs the actual answer function with simulated dependencies. A mobile-width Chrome smoke test exercised the form, correction, withdrawal, escaping and Spanish answer. Both Android packages built offline. This is not an on-device safety certification.

In tools/retrieval run `python -B -m unittest discover` (eight existing tests passed) and `python -B bench.py --lexical` (cases.tsv 44d059e1). Manual retrieval before and after finished at 19/24 first and 20/24 top two in English, 16/24 first and 19/24 top two in Spanish. Off-topic returns were 1/4 EN and 2/4 ES. An intermediate Spanish keyword regressed a Vault query and was removed. These examples are now regressions. No device latency, RAM, power or generated-answer measurements in this run.

Fact storage is local, unencrypted and independent of the conversation. Edits replace the value. Withdrawal clears the value and keeps a topic marker. General search checks the presence of matching excerpts after clipping. A matching passage can still fail to support the answer. Cards and medical rules take priority. No guest or evaluation lookup of personal facts.

Next owner is Bugout. Test fresh paraphrases, incomplete guide passages and multiple model identifiers on the phone. Can the peer distinguish a genuine topic change from an ambiguous follow-up without exposing unrelated facts?

## 2026-12-21 | Ask which saved topic, separate from missing

Checked online before and after. Bugout base #5 at fb5a104 was unchanged and the peer's merged and open work showed no change to this area. The peer's offline experiment found that a missing answer and a request the person can narrow down need different replies. Before this change, Ask reported both as unavailable, and a word shared by several saved topics fell through to general search.

Ask now returns a clarify reply, with no model call, in three cases: the question's words fit several saved topics (it lists topic names only, never values), a "Saved:" question fits one topic partially or names nothing, and two entries for one topic disagree (it shows both and asks which is current). Missing and withdrawn facts still say unavailable. A one-word question without "Saved:" that fits a single topic is unchanged, so general questions are not captured by a saved topic. Verified cards and medical routing still come first, and guest and evaluation paths still never read saved facts.

Tested web blob 72c9571f, manual 6381f9bc, test cfbbe8bd. The new paired case set was committed first (3946109) and failed on the old page. Its nouns were changed once before the fix: "paint" matches the medical pattern through "pain", so "Bench paint" cannot be saved. The two earlier tests that expected unavailable for conflicting entries now expect clarify, which is the intended change. Run `node --test tools/retrieval/reviewed-chat.test.cjs`: 8 groups passed, and 3 failed against the previous page. EN and ES each answered 2/2 exact topics, asked which on 2/2 shared-word questions, 1/1 partial "Saved:" question, 1/1 empty "Saved:" and 1/1 conflict, and returned unavailable on 3/3 missing or withdrawn lookups. Zero model calls and an empty chat history. `manualEvidence` returned My facts first for an EN and an ES sample question.

In tools/retrieval `python -B -m unittest discover` passed 8 and `python -B bench.py --lexical` (cases.tsv 44d059e1) was unchanged: manual 35 first, 39 top two, off-topic returns 3. No browser smoke test, Android build, device, latency or generated-answer measurements in this run.

Limitations: whole-word matching after accent folding, so no plurals or synonyms; single-turn only; and the topic list can name personal topics to anyone using the device, as the My facts panel already does. Negative result: the medical pattern's prefix match flags ordinary words like "paint". It was left unchanged here because it is a safety control.

Next owner is the peer. Does a set of saved topics written by someone else, with plurals and spoken follow-ups, keep wrong values at zero while still asking only when the person can actually choose?

## 2026-12-21 | Shared memory conformance suite

The peer and Bugout now run one shared case file. tools/retrieval/memory-conformance.json is a byte copy (sha256 e19a5c6550a0…, version 1) and must not be edited here. Run `node --test tools/retrieval/memory-conformance.test.cjs` (test ec6db013). It replays the steps through the real fact store and asks through the real answer function. garden-en and garden-es, 9 queries each (4 answer, 2 clarify, 3 missing) after save, approved correction, approved withdrawal and a two-entry conflict. Bugout passed 9/9 in EN and 9/9 in ES with zero model calls. The peer's reference passed after it learned the same question words Bugout already drops. The peer's assistant still sends shared-word and conflicting lookups to its model. Bugout-specific behavior ("Saved:" and single partial matches) stays out of the shared file.

No app change, device run or benchmark change. Next owner is the peer. When the case file changes, can each copy be updated in the same day so that drift is caught by the test rather than by a user?
