# Bugout and MiniMux retrieval roadmap

[Local research log](RETRIEVAL_RESEARCH.md) · [Canonical roadmap](https://github.com/Muxumuscode/Bugout-Kit/blob/codex/retrieval-coordination/docs/RETRIEVAL_ROADMAP.md)

Bugout maintains the shared plan and synthetic fixtures. MiniMux keeps a local copy for offline use. Before planning, check Bugout main and active coordination PRs for a newer revision. Keep each project's own log independent. Never replace a log with its peer's version. Changes to this plan are proposals until reviewed. Refresh the mirror during the next authorized MiniMux change.

## First milestones

| Lead | Next experiment | Decision |
|---|---|---|
| Bugout | Verify ordinary prose with source, revision, span, subject, relation, units, time and negation. Include contradictory and missing details. | Show the passage even when a direct answer is unsupported. Preserve emergency routing and medical refusals. |
| MiniMux | Compare bilingual aliases, prefix lookup, semantic and hybrid search on dated notes, spoken IDs and follow-ups. | Show dated sources in phone-only search first. Measure wrong-subject hits and abstentions before direct answers. |
| Bugout | Profile offline Android retrieval with the generator loaded and unloaded. Compare precomputed packs with on-device indexing. | Select a default using cold start, time to first page, peak memory, battery and sustained latency. Keep a no-model fallback. |
| MiniMux | Test proposed vs confirmed decisions, explicit corrections, expired snapshots, deletion, divergent edits and revoked access. | Preserve provenance across consolidation and synchronization. Never convert generated summaries into independent evidence. |

## Longer-term opportunities

- Separate finding a source, extracting an answer, explaining it and authorizing an action. Offer Find before loading a generator for Explain.
- Explore bilingual personal memory, links between decisions, project checkpoints and opt-in reminders based on recorded events. Preserve original sources.
- Test phone-only operation, optional home-PC processing and explicitly authorized online services. Keep private mode local. Test voice and paired companions independently in airplane mode.
- Reuse ranking, compression, document processing and citation interfaces for independent knowledge collections. A future shared library depends on parity tests in both projects. Keep storage, source permissions and safety policy separate.

## Comparable evidence

Use the same version of the synthetic fixtures in Bugout tools/retrieval. Record the exact fixture commit or file hash. Keep new test questions unseen until rankings are frozen. A previously inspected set is a regression suite. Include EN and ES, near-miss identifiers, stale facts, contradictions, absent details and spoken variants. Keep translations paired.

Report counts and denominators for first and top-two source hits, per-language results, unsupported returns, unsupported answers accepted, wrong answers, correct answers and abstentions. Separate retrieval from answer quality. Include p50/p95 warm time, cold start, device, runtime, model and memory when measured. Label simulations, unavailable results and unreplicated claims. Never pool scores across different corpora.

## Handoff format for each research log

- Date, own tested revision, peer revision reviewed, outstanding peer PRs, and whether the check was online or cached.
- Question, method, reproducible command, fixture revision, measurements and comparison to baseline.
- Failure example using synthetic data, limitations and safety or privacy implications.
- Decision, next experiment, owner and one lesson or question for the other project.

Share only synthetic examples, algorithms and aggregate measurements. No real prompts, histories, credentials, private source references, document collections or derived embeddings in shared material.
