# Bugout Kit backlog

Ideas and planned work that are not built yet. Each entry says its status and where its other half lives.

## Finish line: what Bugout needs before it goes to InkMux (planned 2026-12-25)

Decision (the owner, 2026-12-25): finish Bugout first so the e-paper version (Bugout Ink, below) copies a finished product.
Mesh work waits until the Cardputer ADV arrives and is not part of this list. Items are in the order to do them. Each one
is done when its "done when" line is true and the result is in `docs/RETRIEVAL_RESEARCH.md` or the commit.

### A. The cards (the part that must be right)
1. **Missing emergencies.** 26 cards today, 3 or so for disasters. Add: stroke, drowning, low blood sugar, asthma,
   electric shock, childbirth, eye injury, dehydration with diarrhea, flood, fire and wildfire, tornado, chemical spill,
   food safety after a power cut. The library already holds the material (WikiMed, Ready.gov on the PC).
   Done when: each has an English and Spanish card with `keys`, `dont`, `help`, `sources` and a checked date, and the
   safety test (`eval.json`) has questions for them.
2. **Plain-language `keys`.** Cards are found by keywords and by the "Cards that may fit" word match. Add the words a
   frightened person would use ("face drooping", "my kid swallowed something"). Done when the card question files score
   at least as well as now and a fourth, unseen file (written first) confirms it.
3. **A named reviewer.** The cards were checked by Claude against WikiMed and CDC/WHO text, not by a clinician. Either get a
   qualified person to sign off (name and date on each card) or change the wording in the app and README from "verified"
   to what is true. Done when the app says exactly what was checked and by whom.

### B. Ask Bugout
4. **Phone speed.** On the Pixel 6 an unrelated question took 104 s, about 75 s of it the library search (the AI first
   names article titles). Test word search first and the title step only when it finds nothing, on phones only. Done when
   the same 28-question blind set scores within noise and the median phone time drops.
5. **Read the wrong answers by hand.** All scoring so far is a keyword screen. Read every WRONG and every answered
   unanswerable question from the 2B and 4B runs and write down what kind of mistake each is. Done when the list is in the log.
6. **Refusals that do not depend on the model.** Models still answer 2 to 4 of 6 unanswerable questions. Try a rule on the
   retrieval score (no relevant passage means "Not covered") and measure it. Done when it beats today's count on a fresh set.
7. **Warnings.** Several labels can stack under one answer (safety-test banner, numbers not in sources, cards that may
   fit). Review them together with a few real answers and cut or merge. Done when a typical answer carries at most two.
8. **Spanish.** The 2B is weaker in Spanish. Run the blind set in Spanish for both models and log it. Done when we know the
   numbers and the README limitation says them.
9. **Bigger blind set.** 28 facts and 6 unanswerable is small. Grow to about 100 and 20, written before running. Done when
   one run of 2B and 4B on it is logged with hashes.
10. **Untested models and phones.** 9B and 35B on the PC, battery and heat on the phone over a 20-question run. Done when logged.

### C. Release and testing hygiene
11. **Run the tests on every pull request.** `.github/workflows` only has the mesh-table check. Add the node tests
    (`tools/retrieval/*.test.cjs`). Done when a pull request shows them.
12. **Build the phone app the normal way.** Gradle fails on this PC (Java 17 cannot open a local pipe; Java 25 works but
    Gradle 8.10.2 rejects it). A Java 21 install fixes it and needs the owner's permission to download. Then
    `android/engines` needs a documented source (the `.so` files were taken from the installed app). Done when
    `gradle assembleRelease` works from a clean clone and the Dec 24 PDF-reader fix is tried on the phone.
13. **Signing key.** The installed app and the Gradle release config use Android's debug key. Check whether the real signing
    key in the private workbench is meant to be used, and settle it before anyone else installs the app, because changing
    the key later forces an uninstall (and loses app data).
14. **Someone else tries it.** The setup screens and first run have been used only by the owner. Watch one new person set it
    up from the USB drive and the phone and write down where they stop. Done when the top three snags are fixed.

### Not in this list
Mesh radio (waits for the Cardputer). Everything for InkMux is in the next section.

## Bugout Ink: the kit on e-paper readers (idea, 2026-12-23; not started)

The firmware half is in CrossMux, the e-reader firmware for the LilyGo T5-4.7 S3 (ESP32-S3, 8 MB PSRAM, touch, SD card):
[Muxumuscode/CrossMux `docs/BACKLOG.md`](https://github.com/Muxumuscode/CrossMux/blob/main/docs/BACKLOG.md), section "Bugout Ink".

**Why e-paper.** An ESP32 cannot run Ask Bugout or open the Kiwix library, but the parts that matter most in an emergency
are small text, and e-paper suits them better than a phone: the screen keeps its image with no power, so a dead battery
still leaves a CPR card or the family sheet readable. Weeks of standby, readable in full sun.

**What the reader shows.** A Bugout entry on its Home screen, with its own icon: the rucksack from the Android app icon
(`android/app/src/main/res/drawable/ic_fg.xml`), drawn in code on the device. It opens:
- the emergency cards, one step per screen, urgent ones first, each with its checked date;
- keyword search over the cards and books ("snake", "quemadura");
- the emergency numbers for a chosen country;
- the go-bag checklist, with tick boxes and a "last checked" reminder;
- the pack's survival and medical books, in the reader;
- an emergency sleep screen (the family sheet, the CPR card or a "found this device?" note).

**Bugout's half: "Make an Ink pack".** A new button in the PC app (Tools, next to "Set up a phone") writes a `/bugout/`
folder to the reader's SD card. The reader only shows what the pack holds; all the heavy work happens on the PC.

1. **The data as it is.** `cards.json`, `cards-es.json` and `emergency.json`, copied unchanged, plus a small
   `pack.json` (version, date, languages) so the reader can show the cards' checked date and warn when the pack is old.
2. **Books as EPUB.** A few survival and medical books (Where There Is No Doctor, the field manuals) converted to EPUB,
   because the reader cannot open ZIM files. Only books whose licences allow redistribution.
3. **A prebuilt search index.** A small keyword index (word -> card or book page) built from the cards' `keys`, their titles
   and steps, and the books' headings, in English and Spanish. The reader looks words up in it; it never searches the
   full text itself.
4. **The checklist and family sheet.** The go-bag checklist as plain items. The family sheet only if the user opts in,
   with a warning that it sits unencrypted on the card: no IDs, passwords or recovery codes (those stay in the vault).
5. **Size.** Report the pack's size before writing; aim for under 50 MB.

**Safety rules carried over.** The reader never generates medical text: it only shows checked cards and books. A search with
no match says "Not covered". Ask MiniMux (an online assistant some readers have) may appear only when online and labeled
"online, not verified"; it never replaces a card.

**Order.** The reader starts with `cards.json` and `emergency.json` copied by hand, so the export can come after the card
viewer works. Then the index and the books, then the checklist and family sheet.

Manual: when "Make an Ink pack" is built, it gets its own `manual.md` section with `Words:` lines in English and Spanish.
