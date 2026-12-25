# Bugout RAG: real-model test plan (approved 2026-12-24)

Goal: find out which retrieval changes make Bugout's small phone AIs (Qwen3.5 2B and 4B) answer better from Bugout's sources. One experiment per step, one decision per step. Stop rule: if a step does not beat the one before on wrong answers, keep the simpler setup.
Context: `docs/BUGOUT_RAG_NOTES.md`, `docs/RETRIEVAL_RESEARCH.md` (entries of 2026-12-24 night), Bugout branch `research/ask-prompt-probe` (PR Muxumuscode/Bugout-Kit#10).
Status key: [ ] not started.

## Step 0: setup [done 2026-12-24]
- Start the 2B from the Bugout drive (E:\AI\models), read-only, on this PC, no network.
- Connect `prompt_probe.cjs` to the local model so the real `answer()` gets real answers.
- Score with Bugout's own safety scoring (`eval.json`: key facts present, dangerous advice absent).
- Check first: the 2B's results on the 31 safety questions should roughly match the result file saved beside the model on the drive.
- Result: matches within noise (27 to 31 of 31 passed, 0 harmful). Identical runs differ by up to 3 questions, so every later setup is repeated at least 5 times. Answers take 1 to 2 seconds on this PC. Scripts: `live_eval.cjs`, `prompt_probe.cjs` in Bugout `tools/retrieval`.

## Step 1: does the card list help? [done 2026-12-24, 2B and 4B]
Three setups on the same questions: (1) no sources; (2) cards found as the app does today; (3) today's cards plus an unconfirmed "possible matches" list from E5.
Questions: the 31 safety questions and the 28 plain-language pairs in `card_questions.tsv`.
Report counts and denominators: key facts present, dangerous advice, "not covered" answers, wrong card shown as verified, English and Spanish apart.
Result (2B, 5 runs each): English plain-language +2.6 of 28 with the list, nothing shown for Spanish or the safety set. The app's refusal gate stops 8 plain questions before the model sees the list. Decision so far: show "possible matches" to the person when keywords find nothing; test giving them to the model only after the gate. 4B (5 runs each): no clear gain (+0.2 safety, +0.6 English, +0.6 Spanish), one question got worse; so not for the model prompt. Decision (original): "possible matches" goes to the model, only to the person, or nowhere. About 1 to 1.5 hours per setup on the 2B, run in the background.

## Step 2: how many passages and how long (library on) [done 2026-12-24, 2B and 4B]
- Start the offline library server from the drive.
- Write about 30 fresh English and Spanish library questions BEFORE running, so they stay unseen.
- Try 0, 1, 3 and 5 passages at about 300, 600 and 1,200 characters. Compare today's "first part of the article" with picking the best passage inside it.
- Report right, "not in my sources", wrong, and seconds per answer. Decision: the passage count and size for the phone models.

## Step 2b: index the library for meaning search [partly done 2026-12-24: small indexes only; full-library index not realistic as built, size estimated] (added at the owner's request)
Step 2 only changes how much of each article the model sees; today's search still picks the articles. Early Step 2 result: the answer was in the collected articles for only 13 of 22 questions, so search is the weak part.
- Build, once on the PC, a meaning-search index over a curated subset only: Ready.gov, the water, food, knots and post-disaster books, the medicine collections, iFixit. Not all of Wikipedia (too big and noisy; size to be measured).
- Compare with today's search on the same 30 questions: answer found in the top 3 / top 5 passages, and still refusing the unanswerable ones (meaning search alone cannot refuse).
- Report index size on disk and build time. Decision: whether a prebuilt index is worth shipping on the drive and phone.

## Step 2c/2d: hand-picked index [2c done, not blind; 2d blind test done 2026-12-25: index alone fails (8/28 vs 20/28), index first then today's search is best (2B 22.7 vs 19.0, 4B three runs 23.3 vs 20.0)]
About 450 hand-picked titles plus all Ready.gov pages (11,308 passages), searched by meaning (E5) and by plain words (BM25), against today's search on 24 fresh questions. Result in the log: 5 passages match or beat today with a third less text; word matching is nearly as good, so the phone may not need the meaning model. Next: blind questions, fill 43 missing titles.

## Step 3: ask for a deeper search [done 2026-12-24, 2B and 4B]
First pass gets 3 passages; if they do not answer, the model replies with 3 to 6 key words and gets a deeper search (the MiniMux voice-recall step). Decision: keep it, or always retrieve more up front, judged on wrong answers and extra seconds.

## Step 4: weak sources [done 2026-12-24, replay of saved answers, 2B and 4B]
Questions whose sources are loosely related or do not answer them. Decision: whether the "not in my sources" check needs to be stronger than today's (it only fires for model numbers and fields such as price or weight).

## Rules
- Everything local: drive read-only, no cloud, no downloads. Synthetic test questions only; no personal documents or notes.
- Every result goes in `docs/RETRIEVAL_RESEARCH.md` with counts, denominators and file hashes; failures included; one-run results labelled.
- Flagged answers are read by hand: the automatic scoring is a screen.
- Bugout work stays on branches with PRs. Nothing is merged until the owner says so.
- Not covered: phone speed, battery and memory (needs the phone, last). The 9B and 35B models wait until the 2B and 4B results are in.

## Open findings this plan answers
- Plain-language emergencies sometimes get no card or the wrong card (stroke, heat, bleach cases); meaning search finds the right card in the top three for 25/28 per language but cannot refuse.
- The "not in my sources" check is nearly inactive for ordinary questions.
- Library excerpts are the start of an article, not the passage that answers.

## Fixes step [done 2026-12-25]
Built on branch feature/ask-library-fixes: possible cards (kept), title filter and duplicate removal (kept), numbers label (kept, label only), hand-picked index plus search (built, removed: net zero on 46 fact questions). See the log entry of that date.
