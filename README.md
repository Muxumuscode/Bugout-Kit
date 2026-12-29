# Bugout Kit

![Bugout Kit](docs/card.jpg)

**Emergency help and the internet's essentials, with no internet: on your PC, your Android phone and a USB drive.**

Bugout Kit is one app, with the same screens on Windows and Android, in English and Spanish:

- **Emergency cards** for first aid: bleeding, CPR, choking, drowning, asthma, low and high blood sugar, opioid overdose, childbirth, bleeding after birth, newborn not breathing, electric shock, fever in a child, dengue, snake bite, burns, seizures, heart attack, stroke, eye injuries, stab wounds, stings, nails and glass in the skin, infected wounds, thinking about suicide, and for fire, gas leaks, tornadoes, landslides and more. They were written with AI help from public health and safety guidance, and no doctor has reviewed them. They open instantly and work with no AI.
- **Ask Bugout**, an AI that runs entirely on your device. It answers from the cards, the library and your own documents, shows the passages it used, and double-checks itself.
- **An offline library**: Wikipedia, medical encyclopedias, MedlinePlus, iFixit repair guides, Ready.gov, survival books and travel guides, from a few GB up to all of Wikipedia.
- **Your own documents**, an encrypted **vault**, offline **maps**, **family emergency info**, a **go-bag checklist**, **mesh radio** texting with no cell towers, and tools to **fix a PC**.

A Bugout **USB drive** is optional. It carries all of this to any computer, boots and rescues PCs that won't start, and sets up phones with no internet.

## Get it

Download from the **[latest release](https://github.com/Muxumuscode/Bugout-Kit/releases/latest)**.

**Windows 10 or 11:** [BugoutMux-Windows.zip](https://github.com/Muxumuscode/Bugout-Kit/releases/latest/download/BugoutMux-Windows.zip) (about 6 MB).
1. Unzip it, then double-click `Setup.cmd`. No admin rights are needed. If Windows warns that the file came from the internet, choose "More info", then "Run anyway".
2. The first screen asks three things:
   - **where** the AI and library should live: this PC, a Bugout drive, or both;
   - **which languages** you read: English, Spanish or both;
   - **how much**: Essentials, Standard or Everything.

   It shows the exact size for your choices before anything downloads.
3. Downloads keep going in the background and resume if the internet drops. The emergency cards work right away.

**Android 11 or newer, 64-bit:** [BugoutMux.apk](https://github.com/Muxumuscode/Bugout-Kit/releases/latest/download/BugoutMux.apk) (about 25 MB).
- Install it, open it, and **Tools → This phone** downloads the pocket pack: the AI your phone can run, survival books, and medicine in your languages (3-4 GB). **With enough space, "Get everything" downloads the full library too** (all of Wikipedia, medical encyclopedias, repair and travel guides; about 80 GB in English): no PC and no drive needed. It also offers the other offline apps (KeePassDX, Organic Maps, Material Files, Meshtastic, Briar).
- Or set the phone up from a PC with no internet: in the PC app, **Tools → Set up a phone**.

**Linux, 64-bit Intel or AMD (new):** [BugoutMux-Linux.tar.gz](https://github.com/Muxumuscode/Bugout-Kit/releases/latest/download/BugoutMux-Linux.tar.gz) (about 3 MB). Needs only Python 3.8 or newer, which most desktop systems already have.
- Unpack it, open a terminal in the `bugout-kit` folder and type `sh install.sh`. No administrator rights are needed. Then open Bugout Kit from the apps menu.
- It has the cards, family info, AI, library, maps, documents, updates, Bugout drives (use one, fill one, run from one), sharing and nearby chat, and the vault. **Not on Linux yet:** phone setup, reader updates, the mesh radio pages, and making a drive bootable.
- On a Bugout drive made with this version or newer: open a terminal in the drive's folder and type `sh "Bugout Kit (Linux).sh"`. Nothing is installed.
- It is tested automatically on Ubuntu, Debian and Fedora. Reports from real computers are welcome.

**Sizes.**
- **Essentials:** a few GB (the AI that fits your device plus the first-aid, survival and medicine books).
- **Standard:** about 20-40 GB, depending on your languages. It adds the medical encyclopedias, MedlinePlus, repair guides, Ready.gov, travel guides and the best of Wikipedia.
- **Everything:** adds all of Wikipedia and the biggest AI your PC can run: about 30 GB with Spanish only, over 100 GB with both languages. It needs a large drive.

You can change any of this later in **Tools → Storage and downloads**.

**Updates:** **Tools → Updates** (needs internet) finds newer books, AI models and app versions. Nothing changes until you press Update.

## What's in it

| | |
|---|---|
| **Emergency cards** | First-aid and disaster steps in English and Spanish, written with AI help from Red Cross, AHA, CDC, NHS, WHO and Ready.gov guidance; not reviewed by a doctor ([mux/web/cards.json](mux/web/cards.json)) |
| **Ask Bugout** | Offline AI that cites its sources, described below |
| **Offline library** ([Kiwix](https://kiwix.org)) | Wikipedia (the best articles, or all of it), Wikipedia medicine and MDWiki, MedlinePlus, iFixit, Ready.gov, Wikivoyage, survival and after-disaster books, military field-medicine manuals, Where There Is No Doctor. In English, Spanish or both (see [Library languages](#library-languages)) |
| **Your documents** | Your own manuals, books and records: EPUB, text, web pages and PDFs. Ask searches them too. Scanned PDFs can be made readable on a Windows PC |
| **Vault** | An encrypted KeePassXC file for passwords, recovery codes and scans of your IDs. It opens on Windows, Linux and Android |
| **Maps** | Offline street maps with place search on a PC; Organic Maps on a phone |
| **Family and go-bag** | Household info, contacts, meeting points, medicines and allergies (Ask uses these for medical questions), a printable go-bag checklist |
| **No signal** | Mesh radios (Meshtastic or MeshCore), Briar, Nearby chat over Wi-Fi, an SOS light, sharing the cards and library with nearby devices |
| **Fix a PC** | Drive health, driver backup and restore, Windows file repair, startup check |
| **Bugout drive** (optional) | Everything above on one USB drive for any computer, plus a boot menu ([Ventoy](https://www.ventoy.net)): Fedora KDE live with a save file, Hiren's BootCD PE, Rescuezilla, SystemRescue, Memtest86+, ShredOS, your Windows installer, and portable tools (KeePassXC, Kiwix, Sysinternals, Everything, Notepad++, VLC, 7-Zip) |
| **Field guide** | A printed guide and a one-page cheat sheet to keep with the drive |

## Ask Bugout: an offline AI that puts accuracy first

Tap **Ask** on a PC or phone. Nothing touches the internet.

- **Accuracy over speed.** It loads the **most accurate model that fits** the device's memory, not the fastest. It says how long answers may take, because in an emergency a slow right answer beats a fast wrong one.

  | Model ([Qwen3.5](https://huggingface.co/unsloth), Q4) | Needs (RAM + graphics memory) |
  |---|---|
  | 35B-A3B | ~24 GB |
  | 9B | ~8 GB |
  | 4B | ~5 GB (phones with 7 GB RAM or more) |

  Anything smaller gets the emergency cards and the library, with no AI. We dropped the 2B: it missed 18 of 150 safety answers and once made up a dose for a child. On NVIDIA cards with 8 GB or more the 9B writes about 50% faster, by guessing the next words and checking them.

- **Looks things up before answering.** It searches the emergency cards, the Bugout guide, the library (including the PDFs in the survival books) and your documents, and answers from what it found. Medical questions search the medical books first, repair questions iFixit, and survival questions the disaster and survival books.
- **Helps you use the app.** It has the app's manual ([mux/web/manual.md](mux/web/manual.md)), so you can ask "how do I set up a mesh radio?" or "where do my documents go?".
- **Fits the AI's memory.** Every question, with its sources, is sized to fit the model's memory, even the small AI on a phone.
- **Double-checks itself.** It writes a draft, then a second pass checks every claim against the sources and removes anything unsupported. Anything it couldn't confirm is labelled "Not confirmed".
- **Shows its evidence.** Every answer has a "Show the evidence" panel with the exact passages it used, and links to the articles and PDF pages.

It runs on [llamafile](https://github.com/mozilla-ai/llamafile) / [llama.cpp](https://github.com/ggml-org/llama.cpp) and [kiwix-serve](https://github.com/kiwix/kiwix-tools).

> Offline AI can still be wrong. Use it to work out *what to try and where to look*, then check the evidence. Be especially careful before anything that erases data, and with anything medical.

### Safety rails

- **Emergency cards first** for anything medical, in English and Spanish. The AI is told to repeat only the card's steps, and the app compares its doses and times with the card: if one does not match, you get the card's own steps instead. The check cannot catch everything, so use the doses on the card itself.
- **"Not covered" instead of a guess** when no card, book or document covers a medical question.
- **Citation check:** citations to sources the AI never read are removed, and weak ones are flagged.
- **Safety test:** 50 emergency and tech questions, scored for missing facts and dangerous advice.
  - On a PC it runs automatically the first time a new model starts; your questions go first.
  - Phone models are tested on a PC with the phone's settings, and the result travels with the model.
  - An untested model gets a warning on every answer.
- **Last resort** (opt-in, three confirmations): answers from the AI's general memory. It asks 3 times, keeps only what agrees, and labels the answer clearly as unverified. It is allowed only on models with a perfect safety-test score.

## How it's tested

Bugout Kit is built with AI help, and it is meant for the worst day of someone's life, so it is tested far beyond "it runs on my computer":

- **The AI takes a safety exam.** 50 emergency and tech questions, scored for missing facts and for dangerous advice, repeated several times when models are compared,
  because an AI can answer differently each time. A model with no result warns you on every answer.
- **New AI models have to earn their place.** On 29 December 2026, five models took the same exam. The two main ones already in the kit won: 149 and 150 right out of 150
  with the emergency cards. A newer phone model was turned down because it left out steps that matter, such as the wait after treating water with bleach.
- **The cards make the difference, and that was measured too.** Without the cards, the phone's AI got 33 of those 50 questions right, and it gave about four times the
  right dose of bleach for drinking water. With the cards it got all 50.
- **Our own models can fail too.** The smallest one, for phones and computers with little memory, got 132 out of 150 and once made up a medicine dose for a child.
  It was dropped: those devices show the cards with no AI answer.
- **More than 1,000 test questions** are kept in this repository, in everyday words, in English and Spanish, with questions that should
  *not* bring up a card among them. They check that "my arm is gushing" finds the bleeding card, and that an unrelated question does not.
- **79 automatic tests** cover the cards, the doses and times in answers, and how a medical question is routed. The card tests run on every change.
- **The cards were compared with official pages.** All 53 were read in both languages, and the claims that could hurt someone if wrong were compared with
  sources such as the NHS, CDC and MedlinePlus. What was changed, and where the sources disagree, is in [docs/CARD_SOURCE_CHECK.md](docs/CARD_SOURCE_CHECK.md).
- **The Linux app** is installed and used automatically on Ubuntu, Debian and Fedora: it makes a drive, fills it, ejects it and runs from it.
- **Failures are written down too.** [docs/RETRIEVAL_RESEARCH.md](docs/RETRIEVAL_RESEARCH.md) is the lab notebook: what was tried, what was measured, and what did not
  work and was left out.

**What this does not replace:** no doctor or first-aid trainer has reviewed the cards, the source check was done by an AI, and the score is an automatic
screen, not a guarantee. What is still untested is listed in [docs/BACKLOG.md](docs/BACKLOG.md).

## Library languages

Setup asks which languages you read: English, Spanish or both. You can change it later in Settings.
- Library downloads come in those languages.
- A collection that is not published in your language comes in English, marked "English only".
- Nothing you already have is removed.
- Maps have no language. The emergency cards and the app come in English and Spanish.

**What exists in each language** (Kiwix library catalog, checked 2026-12-15):

| Collection | English | Spanish |
|---|---|---|
| Small medicine encyclopedia (Wikipedia medicine, no pictures) | 1.05 GB | 0.17 GB |
| Medicine with pictures | Wikipedia medicine + MDWiki, 4.2 GB | 0.47 GB (with the short Spanish Wikipedia, 4.6 GB) |
| MedlinePlus (US National Library of Medicine health info) | 1.94 GB | 1.77 GB |
| Ready.gov disaster preparedness | 2.06 GB | 2.07 GB |
| iFixit repair guides | 3.6 GB | 3.68 GB |
| Wikipedia: the best articles, with pictures | 7 GB | 50,000 articles, 4.07 GB |
| Wikipedia: every article, text only | 55 GB | 13.3 GB |
| Wikivoyage travel guides | 1.08 GB | 0.04 GB |
| Survival basics: first aid, water, knots, food | 0.2 GB | **not published**: comes in English |
| After a disaster (shelter, sanitation, power) | 0.6 GB | **not published**: comes in English |
| Military field-medicine manuals | 0.06 GB | **not published**: comes in English |
| Where There Is No Doctor (PDF) | 2024 edition | **not confirmed**: Hesperian has Spanish chapters online as wiki pages and a new edition in progress, but no free full-book PDF was found. Comes in English |

## Your documents

Put your own files in the **Documents** folder.
- **On a PC:** Library → "Open the Documents folder". It opens the Bugout drive's folder if the drive is plugged in, so your files travel with it.
- **On a phone:** the drive's Documents folder, or copy files from a PC by USB cable to `Android/data/io.github.muxumuscode.bugoutmux/files/Documents`.

Ask searches these files and cites them as [D1].
- **Formats that work best:** EPUB books, text files (.txt, .md), web pages saved as .html, and PDFs made from text.
- **Scanned PDFs** (photos of pages) are marked in the list. On a Windows PC, **"Make scanned PDFs readable"** reads them with Windows' own text recognition: no internet, about a second a page.
- **Files are not encrypted:** keep ID numbers and passwords in the vault.

## On your phone

In an emergency, your phone is the device you'll have with you. Bugout Kit works **on its own**, with a small pocket pack or the full library, and also uses the Bugout drive when you plug it in by USB-C.

| | Phone alone | Drive plugged in by USB-C |
|---|---|---|
| Emergency cards | All of them | All of them |
| Ask Bugout | Pocket AI: Qwen3.5-4B (9B from 11 GB of RAM; none under 7 GB) | The most accurate model the phone can run, read straight from the drive |
| Library | The essentials, or as much of the full library as fits, up to all of Wikipedia | Everything on the drive |
| Space used | ~25 MB (just the app), 3-4 GB (essentials) or about 80 GB (everything, in English) | Nothing extra |

- **Downloads** are checked against the publisher's checksum, resume after a dropped connection, and keep going with the screen off. Android asks you to confirm each app install.
- **The emergency card** for an emergency shows at once, with no AI.
- **Answers** take longer on a phone than on a PC, and the second "double-check" pass is off by default. The app keeps writing an answer even if you switch apps.
- **The drive:** the app notices when the drive is plugged in or removed, and switches by itself.

## Mesh radios: texting with no cell towers

Small LoRa radios pair with a phone app by Bluetooth and pass text messages radio-to-radio, with no towers.
- **What the app supports:** both **Meshtastic** and **MeshCore**.
- **What the Bugout drive carries:**
  - the Meshtastic Android app;
  - the web apps, so Bugout Kit can talk to a radio over USB or Bluetooth from a PC, offline;
  - firmware for nRF52840 radios (SenseCAP T1000-E, Heltec T114, RAK4631, T-Echo…).
- **The guide** has a buying list, setup steps, a rooftop solar relay and a one-page handout for neighbors.
- **Family channel:** paste its link into Family info and it prints as a QR code your family scans to join.

## Make a Bugout drive

A small USB SSD is much faster and tougher than a USB stick, and the AI loads much quicker from it. An old SATA SSD in a $10 enclosure works well.

- **From the app (easiest):** **Tools → Make a Bugout drive**.
  - **Add Bugout to it** keeps everything already on the drive.
  - **Make it bootable** also lets the drive start a PC that won't boot. It **erases the drive**: you type the drive letter to confirm.
    - The app downloads Ventoy from its official release and checks its checksum.
    - It refuses Windows' own disk and any disk that is not USB.
  - Then fill the drive from **Storage** (Essentials, Standard or Everything), or tick collections one by one.
- **From a script:** `build.ps1` fills a Ventoy drive in one go.
  1. Copy `bugout.config.example.json` to `bugout.config.json` and fill in the owner's name, emergency number, country and profile (`lite` 64 GB, `standard` 64-128 GB, `full` 256 GB or more).
  2. Run `powershell -ExecutionPolicy Bypass -File .\build.ps1 -Drive E`. It checks that E: is a Ventoy drive and asks you to type YES. Then it downloads everything from official sources and checks each file's SHA-256 where the project publishes one. Add `-ListOnly` to see every download link without changing anything.
- **By hand:**
  - the Windows 11 installer (Media Creation Tool, saved as `ISO\Windows\Win11.iso`);
  - your drivers (`backup-drivers.ps1 -Drive E` on each PC);
  - your vault (see `Vault\READ ME.txt`).
- **Test-boot it** on your own PC before you need it. The guide covers boot keys and Secure Boot.
- **Install from a drive with no internet:** `Install on this PC.cmd` on the drive installs Bugout Kit on any PC. You can choose the app only (~10 MB), a pocket install that works with no drive (4-9 GB), or a full copy that can make new drives offline.

## Works with

- **[InkMux](https://github.com/Muxumuscode/InkMux)**, e-reader firmware for the LilyGo T5-4.7 S3 Pro Lite. It shows these same emergency cards and
  numbers on an e-paper screen, with no network. Tools > Update my reader puts this app's cards on it by USB cable or SD card, and
  the reader can get them itself over Wi-Fi. It needs a build newer than InkMux v2.1.0.1; InkMux's README has the steps.

  <img src="docs/inkmux-card.jpg" width="300" alt="A Bugout Kit emergency card on a LilyGo T5: Hypothermia, step 1 of 5, with the note that no doctor has reviewed the cards">

Everything else I'm building is on [projects.maxmetrics.org](https://projects.maxmetrics.org).

## For developers

- **Phone app:** `android/` (run `get-engines.ps1`, then `gradle assembleRelease`, with Gradle 8.10.2 and Java 17). If Java 17 on Windows says it cannot establish a loopback connection, set `JAVA_TOOL_OPTIONS=-Djdk.net.unixdomain.tmpdir=C:\some\short\folder` first.
- **Windows app zip:** `mux\pc\make-app-zip.ps1`.
- **Download list:** `mux/web/catalog.json` lists every collection and where it comes from. The app always downloads the newest edition.
- **Card changes:** after editing `cards.json`, `cards-es.json` or `emergency.json`, raise `version` in `cards.json` and run `node tools/make-card-pack.cjs`. It writes `mux/web/pack.json`, which e-paper readers check the files against. They read it from the newest release's tag, so nothing extra is attached to a release.
- **Start and restart:** after changing `mux/pc/app-start.ps1`, or how the PC app starts or restarts, run `tools\app-start.test.ps1` (about a minute).
- **Releases:** to publish an app update, raise `$appVersion` in `mux\pc\bugout-mux.ps1` and the version in `android/app/build.gradle.kts`, then make a GitHub release tagged `v<version>` with the zip and the APK attached. The zip is about 6 MB: at about 3 MB it is missing the mesh radio app.
- **The app's manual:** `mux/web/manual.md` is what Ask reads to help people use the app. Every change that users can see updates it in the same commit (see [CLAUDE.md](CLAUDE.md); the commit check in `.githooks` enforces it).

## Known limitations

- **Survival books:** they are collections of English PDF documents. The app reads their text on the device the first time, in the background (about a minute on a PC), then Ask searches them. About 8 of their 155 documents are scans with no text, which Ask cannot read.
- **Spanish iFixit** has no word index, so Ask finds its guides by title only.
- **Scanned PDFs** can be made readable only on a Windows PC, and only in the languages installed in Windows.
- **The small offline AI models** answer less well in Spanish than in English. Medical answers come from the emergency cards when one matches, otherwise from library articles, in both languages.
- **Phone answers** are slower than on a PC.

## Credits and licences

This repository holds scripts, a web page, the Android app source and documentation (MIT), plus two small bundled libraries:
- pdf.js (Apache-2.0, `mux/web/vendor/LICENSE-pdfjs.txt`);
- qrcode-generator by Kazuhiko Arase (MIT).

Every other tool, library, book and model is downloaded from its own project and keeps its own licence. Thanks to the people behind:
- **Boot and rescue:** Ventoy, Fedora, Hiren's BootCD PE, Rescuezilla, SystemRescue, Memtest86+, ShredOS.
- **Library content:** Kiwix and the Wikimedia / WikiMed / MDWiki / iFixit / zimgit content, MedlinePlus, Ready.gov, Wikivoyage, and Hesperian (Where There Is No Doctor, downloaded for personal use, not redistributed).
- **Apps:** KeePassXC, KeePassDX, Organic Maps, Sysinternals, voidtools, Notepad++, VideoLAN, 7-Zip, Material Files, Meshtastic, MeshCore, Briar.
- **AI:** llamafile / llama.cpp, Qwen and Unsloth.
- **First-aid card guidance:** American Red Cross, American Heart Association, CDC, WHO, Resuscitation Council UK, Epilepsy Foundation.

**Not medical advice.** The offline medical content and the AI are for information when help isn't reachable. Always contact emergency services when you can.
