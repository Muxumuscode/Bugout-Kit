# Bugout Kit backlog

Ideas and planned work that are not built yet. Each entry says its status and where its other half lives.

## Finish line: what Bugout needs before it goes to InkMux (planned 2026-12-25, corrected the same day)

Decision (the owner, 2026-12-25): finish Bugout first so the e-paper version (Bugout Ink, below) copies a finished product.
Mesh work waits until the Cardputer ADV arrives. This version replaces the first draft after a second review that read the
card files and ran the app's own matching code. What the first draft had wrong: it listed stroke, flood, dehydration with
diarrhea and tsunami as missing (cards exist; everyday wording often misses them), and said the Android engines had no
documented source (`android/get-engines.ps1` downloads and checks them).

"InkMux needs it" marks what the reader copies: the cards, their words and the matching rules.

### A. Safety bugs (first)
1. **Mostly fixed 2026-12-25 on `fix/card-safety` (wrong cards halved, not zero; see the research log).** **A wrong card shown as verified. InkMux needs it.** Keyword matching (`matchCards`) can pick a card on one loose word, show
   it as verified and tell the AI to repeat only its steps. "My toddler drank some bleach from under the sink" gets *Make
   water safe to drink*, which explains dosing water with bleach. "Got bleach in my eye" gets the same card. "Worker
   collapsed in the sun, skin is hot" gets CPR, not heatstroke. Over the three question files (158 related questions): right
   card 87, only a wrong card 26, no card 45. Some of the 26 are near misses (phone instead of no-signal).
   A wrong match also switches off the "no source" stop. Reproduce: `node tools/retrieval/card_routing.cjs`.
   Done when: no poisoning, breathing, bleeding or collapse question in any file gets only a wrong card, single weak words
   ("fast", "cold", "cut", "lost", "water") cannot confirm a card alone, and a new file written first agrees.
2. **Mostly fixed 2026-12-25 on `fix/card-safety` (37 to 85 percent of unseen emergency wording).** **The "call now" line is often missing.** It depends on a word list (`MED`). 71 of 100 medical questions in the files do not
   trigger it, including the bleach question, a stroke description and a child who swallowed pills.
   Done when: any matched or possible medical card also triggers it, and the misses on a new file are listed.
3. **Fixed 2026-12-25 on `fix/card-safety`; the other cards were read against general knowledge plus a few lookups, not line by line against each guideline.** **Card text that is out of date or contradicts guidance. InkMux needs it.** English and Spanish:
   - *CPR* and *Choking*: two fingers for infants. The American Heart Association's 2025 guidelines dropped that: heel of one
     hand, or two thumbs with the hands around the chest.
   - *Keep phones charged*: allows running the car with the garage door fully open. CDC says never in an attached garage,
     even with the door open; the same card's "Don't" list already says not in a garage.
   Done when: fixed in both languages, then every other card is re-checked against current guidance, not only WikiMed.
4. **Fixed 2026-12-25 on `fix/card-safety`, with a test over every key.** **Two search words never match**: "can't breathe" and "won't turn on" (the apostrophe is removed from the question but not
   from the key). Done when a test covers every key of every card.

### B. The cards. InkMux needs all of this
5. **Written 2026-12-26 on `feat/stroke-and-missing-cards`; 53 cards.** Every emergency on the first list now has a card. The last fourteen: a nail, glass or splinter in the skin, stroke (split from heart attack),
   eye injury, stab or gunshot wound, house fire, wildfire, tornado, landslide, gas leak, chemical leak, scorpion/bee/wasp sting, jellyfish, infected wound, food after a power cut.
   Still open:
   - Long shared cards that could be split: heat and dehydration, hurricane and flood.
6. **Done 2026-12-26 on the same branch.** **Say who checked them.** Nobody with medical training is available to review the cards, so the app no longer calls them verified. Each card says it was
   written with AI help from the sources named on it and that no doctor has reviewed it. "VERIFIED CARDS" stays inside the AI's instructions (changing it changes how the AI behaves) and is
   removed from its answers. If a clinician ever reads them, start with childbirth, stab wounds and infant CPR.

### C. Getting it to people
7. **Published 2026-12-26 as 2026.12.26**, with a new safety-test version (50 questions) and its result in `catalog.json`.
8. **Build the phone app normally.** Done 2026-12-25: it builds with the Java 17 already on the PC once Java's local pipe files go to a
   short folder (see README, For developers). The Dec 24 PDF fix had never been on the owner's phone, only web pages were replaced there;
   it is now, and the whole box in the PDF books opens the document (before, only the small icon was a link).
8b. **The AI can stay off after an update.** Fixed 2026-12-25: the app has one AI, one library server and one page server, shared by every copy of
   the screen, and starts the AI again if it stops by itself (3 times, then when the app is opened again). Reproduced on the owner's phone
   with the old build (a second copy: no AI, page on port 8091, where saved family info looks empty) and gone with the new one.
9. **Signing key.** Releases are signed with this PC's Android debug key. If that file is lost, nobody can update without
   uninstalling, which erases family info. The owner says it is backed up (2026-12-26; the copy was not compared). Kept as it is.
10. **Run the tests on every pull request.** The only workflow is the monthly mesh table. Add the four node test files and
    the card checks from A.
11. **Family info does not move between devices.** The PC, drive and phone each keep their own copy, and phone setup does not
    copy it. Someone who fills it in on the PC has an empty form on the phone. Add an export and import, with a clear
    note that it is not encrypted, or say plainly in the form that each device needs its own.
12. **Someone else tries it.** Nobody but the owner is known to have tested setup. Watch one new person and fix the top three snags.
12b. **The phone downloads what the PC can (parity; asked for by the owner 2026-12-26).** Tools > This phone offers only the
    pocket AI, `lib-basics`, `lib-en-med`, `lib-es-med` and the helper apps, because `Pocket.items()` lists those packs by name.
    - **Library:** every `library` pack in `catalog.json`: Wikipedia (best articles, all of it, in English and Spanish), medical
      encyclopedias, MedlinePlus, Ready.gov, after a disaster, field manuals, repair, travel, Where There Is No Doctor.
      Show size and free space, tag EN or ES, and say when one is too big (all of English Wikipedia is 55 GB). Copy from
      the drive when it has it. Warn on mobile data. "Recommended set" stays the small one.
    - **Maps:** the PC has its own map screen and country downloads; the phone sends people to Organic Maps. Decide whether
      the phone gets the same map screen.
    - **AI:** already right: only the 4B and 2B fit phones. The 9B and 35B stay on the PC.
    - **Stays on the PC:** Windows tools, boot images, making a drive. Say so on the phone instead of leaving them out silently.
    - **Test first on a real phone, before building:** one big book (about 7 GB): does it open, is search quick, does Ask get slower
      (item 13), is a stopped download resumed, and are the books found with the drive plugged in and out.
    - Done when any library pack on the PC's list can be downloaded, updated and removed on the phone, and the manual says so.
12c. **Updating an older copy misses two text files** (seen 2026-12-26 on the owner's drive): `Mux/template/drive/Tools/Mesh/READ ME.txt`
    (`Copy-App` skips every folder named mesh, not only the mesh app) and `AI/phone/Ask-Bugout-knowledge.txt` (only "Add Bugout" writes it).

### D. Ask Bugout quality (can continue alongside InkMux)
13. **Phone speed. Urgent: on 2026-12-25 card questions took 252 to 387 s on a warm Pixel 6 and one ended with the AI stopping. The card's steps now show at once (done 2026-12-25, about 1 s on the phone), and the AI adds only a short answer from the card (41 to 77 s on the phone; before, 169 to 387 s).** One unrelated question took 104 s, about 75 s of it before writing began. Try word search first and the AI title step only
    if it finds nothing. Done when the blind set scores within noise and the median time drops.
14. **Read the wrong answers by hand.** All scores so far come from a keyword screen.
15. **Refusals.** Models answer 2 to 4 of 6 unanswerable questions. Test a rule based on what the search found.
16. **Fewer stacked warnings.** At most two under a typical answer.
17. **Bigger question set, in Spanish too.** About 100 facts and 20 unanswerable, written before running.
18. **Untested:** 9B and 35B on the PC; battery and heat on the phone.

### Still never run for real
Vault, maps, making a drive, checking it, installing and phone setup ("Just the apps") were run 2026-12-26 (see the research log). Left: making a USB
stick bootable (it erases the stick), starting a PC from it, and copying the pocket pack to a phone that never had Bugout.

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
