# Bugout Kit backlog

Ideas and planned work that are not built yet. Each entry says its status and where its other half lives.

## Bugout Ink: the kit on e-paper readers (idea, 2026-12-23; not started)

The firmware half is in CrossMux, the e-reader firmware for the LilyGo T5-4.7 S3 (ESP32-S3, 8 MB PSRAM, touch, SD card):
[Muxumuscode/CrossMux `docs/backlog/bugout-ink.md`](https://github.com/Muxumuscode/CrossMux/blob/main/docs/backlog/bugout-ink.md).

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
