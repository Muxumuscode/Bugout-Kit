# Bugout Disk

![Bugout Disk](docs/card.jpg)

**One USB drive to boot, repair, rescue, wipe, learn, navigate and unlock, with no internet and no one to ask.**

Bugout Disk turns any USB stick or SSD into an emergency kit for when things go wrong: a dead PC, a lost phone, no internet, a power cut, a disaster. One script fills the drive, and you get a printed guide so you can use every tool in a crisis.

Everything comes together in **Bugout Kit**, one app with the same screen on a PC and an Android phone: **verified emergency cards**, **Ask Bugout** (a ChatGPT-style assistant that runs **entirely offline**, answers from the guide and an offline library, fact-checks itself and shows its sources), the library, and buttons for your vault, maps, guide and repair tools. On a phone it works **on its own** with a small pocket pack, and becomes the **full kit** the moment you plug the drive in.

## What's on it

| | |
|---|---|
| **Boot any PC** ([Ventoy](https://www.ventoy.net) menu) | Fedora KDE live with a save file (a pocket PC that keeps your files), Hiren's BootCD PE (Windows rescue desktop), Rescuezilla (back up / clone drives), SystemRescue (recover deleted files and partitions), Memtest86+ (test RAM), ShredOS (securely wipe a drive), your Windows 11 installer, and optionally Bazzite |
| **Offline library** ([Kiwix](https://kiwix.org)) | WikiMed medical encyclopedia, iFixit repair guides, post-disaster and water-treatment guides, medical field guides, and Wikipedia (top articles, or all of it) |
| **Portable apps** (no install) | KeePassXC, Kiwix, Sysinternals, Everything, Notepad++, VLC, 7-Zip, for Windows and Linux |
| **Bugout Kit** | One app for all of it, on Windows (`Bugout Kit.cmd`) and Android (see below) |
| **Your vault** | An encrypted KeePassXC file for passwords, recovery codes and scans of your IDs, which opens on Windows, Linux and Android |
| **Your drivers** | Network, chipset and USB drivers for each of your PCs, so a fresh Windows install can get online. Graphics drivers are left out on purpose: [why](docs/drivers.md) |
| **Ask Bugout** | Offline AI, described below |
| **Field guide** | A ~20-page PDF guide and a 1-page cheat sheet, personalised with your details. Print the cheat sheet and keep it with the drive. |

## Ask Bugout: an offline AI that puts accuracy first

On Windows, double-click `Bugout Kit.cmd` at the top of the drive and tap **Ask Bugout** (Linux: `sh AI/ask-bugout.sh`). On a phone, open the Bugout Kit app. Nothing touches the internet.

- **Accuracy over speed.** It checks the PC's RAM and graphics card and loads the **most accurate model that fits**, never just the fastest one. A strong gaming PC gets the big model; an old laptop still gets an answer. It tells you how long answers may take, because in an emergency a slow right answer beats a fast wrong one.

  | Model ([Qwen3.5](https://huggingface.co/unsloth), Q4) | Needs (RAM + graphics memory) | Profile |
  |---|---|---|
  | 35B-A3B | ~24 GB | full |
  | 9B | ~8 GB | standard |
  | 4B | ~5 GB | lite |
  | 2B | ~3 GB | lite |

- **Looks things up before answering.** It works out which encyclopedia articles would answer the question, fetches them from the offline library, and answers from those. Medical questions search the medical libraries first, repair questions search iFixit, and survival questions search the disaster guides.
- **Double-checks itself.** It writes a draft, then a second pass checks every claim against the guide and the articles and removes anything unsupported. Anything it couldn't confirm is labelled "Not confirmed".
- **Shows its evidence.** Every answer has a "Show the evidence" panel with the exact passages it used.
- **Medical safety.** For anything medical it shows the matching **verified emergency card** first (bleeding, CPR, choking, seizure, burns, shock, heart attack and stroke, allergy, fractures, heat, cold, carbon monoxide) and only repeats the card's steps: it never invents treatments or doses. The cards were checked against the offline WikiMed encyclopedia and Red Cross, AHA, CDC and WHO guidance ([mux/web/cards.json](mux/web/cards.json)).
- **Works on phones too**, inside Bugout Kit (below).

It runs on [llamafile](https://github.com/mozilla-ai/llamafile) / [llama.cpp](https://github.com/ggml-org/llama.cpp) and [kiwix-serve](https://github.com/kiwix/kiwix-tools).

> Offline AI can still be wrong. Use it to work out *what to try and where to look*, then check the evidence and the guide, especially before anything that erases data, and for anything medical.

## No signal? Mesh radios and more

- **Mesh radio (Meshtastic):** small LoRa radios pair with the Meshtastic app by Bluetooth and text radio-to-radio with no towers. The drive carries the Meshtastic Android app, the Meshtastic **web app** (Bugout Kit > Mesh radio talks to a radio over USB or Bluetooth from a PC, offline) and **firmware for nRF52840 radios** (SenseCAP T1000-E, Heltec T114, RAK4631, T-Echo...), which update by copying one file. The guide has a buying list, setup steps, a rooftop solar relay, and a one-page handout for neighbors.
- **Family channel QR:** paste the channel link into Family & go-bag and it prints as a QR code family members scan.
- **Briar** for phone-to-phone messages over Bluetooth/Wi-Fi, an **SOS light**, and **Share with nearby devices** (other phones on the same Wi-Fi or hotspot open the cards and library, read-only).

## Safety rails for the offline AI

- **Verified cards first** for anything medical, in English and Spanish.
- **"Not covered" instead of a guess** when no card, book or document covers a medical question.
- **Citation check:** citations to sources the AI never read are removed; weak ones are flagged.
- **Safety test**: 31 emergency and tech questions scored for missing facts and dangerous advice. On a PC it runs automatically the first time a new or updated model starts (the user's questions go first). Phone models are tested on the PC with phone settings (see below), and the result is stored next to the model file. Untested models get a warning on every answer.
- **Last resort** (opt-in, three confirmations): answers from the AI's general memory, asked 3 times, keeping only what agrees, clearly labeled unverified. Only on models with a perfect safety-test score (31/31, nothing unsafe).

## Install on a PC too (optional)

The drive is the easy way to carry 100+ GB, but you can also install Bugout Kit on a PC. Run `Install on this PC.cmd` from the drive (no admin rights, no internet):

- **Companion (~10 MB):** the Bugout Kit app, emergency cards in English and Spanish, family info, SOS light, Nearby chat and the mesh-radio app. It asks whether to add the **phone kit** (~220 MB: adb, the USB driver and the phone apps), so the PC can set up a phone with no drive. Plug the drive in and it becomes the full Bugout.
- **Pocket (~4-9 GB): the smallest install that does everything with no drive.** Companion plus the phone kit, the phone pocket pack (the safety-tested 4B with its phone result, and the phone's first-aid books), the most accurate AI the PC can run (up to the 9B), KeePassXC for the vault, the first-aid, water, knots, disaster and Spanish medicine books, and the PDF books. About 3.5 GB on a PC whose best AI is the 4B (one shared copy), about 9.3 GB on a PC that runs the 9B.
- **Full copy (the size of the drive):** everything on the drive except the owner's personal files (Vault, Documents, Games, Drivers, the Fedora save file). The PC can then make a new Bugout drive with no internet: **Tools > Make a Bugout drive > Add Bugout to a drive**, then tick the packs in Storage and they are copied from the PC. (A bootable drive still needs internet once, to download Ventoy.)

The menu shows each size measured on your drive, checks free space first and copies in numbered steps with a progress line. It is in Spanish when Windows is (`-Lang en` or `-Lang es` to choose, or press S/E in the menu). Running it again copies only what changed; picking a smaller choice offers to remove what that choice does not use. For tests: `install-bugout.ps1 -Mode Pocket -Yes -Path C:\Temp\bm -NoShortcuts` leaves the Start menu, desktop and Settings > Apps entry alone.

The launcher uses the installed copy and the drive together, picks the most accurate model and the newest copy of each book, and notices when the drive is plugged in or removed.

## Start from the app (no drive needed)

Bugout Kit can also start as a small download (~3.4 MB): build it with `mux\pc\make-app-zip.ps1` (add `-MeshFrom E:\Mux\mesh` to include the mesh-radio app). Unzip it and run `Setup.cmd`: it installs the app and opens it.

- **First run** explains that the app is for emergencies with no internet. It then asks where the AI and library should live: **this PC**, **a Bugout drive** (take it anywhere, use it on any computer), or **both** (essentials here, everything on the drive). It also asks how much: Essentials, Standard or Everything.
- **Tools, Storage and downloads** has a tick box for each pack, one for This PC and one for Drive.
  - The app downloads what is missing. If one place already has a pack, the app copies it from there, which is faster and needs no internet.
  - Unticking a box removes that pack, after the app asks you to confirm.
- **Downloads** are resumable. Each is checked against the SHA-256 its publisher posts, when the publisher posts one.
- **Tools > Make a Bugout drive** turns a USB drive into a Bugout drive, the same drive `build.ps1` makes, without the command line:
  - **Add Bugout to it** keeps everything already on the drive. The app adds itself, the two launchers, the folder notes, the phone setup, the Ask Bugout launchers and the printed guide and cheat sheet (made with Microsoft Edge).
  - **Make it bootable** also lets the drive start a PC that will not boot. It **erases the drive**: you type the drive letter to confirm. The app downloads Ventoy from its official GitHub release and checks it against GitHub's checksum. Windows then asks once for admin rights, for `mux\pc\make-bootable.ps1` only. That script checks everything again and refuses Windows' own disk, any disk that is not USB, and a drive letter that is not on that disk.
  - Then **Fill it** (Essentials, Standard, Everything) in Storage, or tick packs one by one. Drive-only packs are mesh firmware, portable tools for Windows and Linux, and phone apps and tools. Boot systems (Fedora with a save file, Hiren's, Rescuezilla, Memtest86+, SystemRescue, ShredOS, Bazzite) appear only for bootable drives, and the app names each one in the boot menu.
  - The app rewrites only files it wrote itself (recorded in `Mux\data\made-by-app.json`). Notes you or `build.ps1` wrote, your boot-menu settings and your guide PDFs are left alone.
- **`mux\web\catalog.json`** lists every pack and where it comes from. The app always looks up the newest edition when it downloads.
- **Tools > Updates** (needs internet) looks up the newest edition of every pack on this PC and on the drive. Nothing changes until you press **Update** or **Update all**.
  - Books and ISOs are newer when a newer dated file is published. AI models and other fixed-name files are compared by the publisher's SHA-256, or by size when there is none. Each local file is hashed once, and the hash is remembered in `Mux\data\hashes.json`.
  - Programs (the library engine, the tools) are compared with the archive the app installed, recorded in `Mux\data\sources.json` on each PC or drive. Files put there before that record existed, for example by `build.ps1`, show under **Edition not recorded**, where **Get the newest** downloads them again.
  - If a file being replaced is in use (the AI model, the library server, a tool), the app stops the program just before the swap and starts the AI and library again afterwards. A replaced AI model takes the safety test again.
  - Your vault, family info, documents and Fedora save file are never touched.
  - **The download list:** `catalog.json` on this repository's `main` branch. A newer one is saved in `Mux\data\catalog.json` (the shipped one stays) and is used only if this app is at least its `app` version.
  - **The app:** the newest GitHub release that has a `BugoutMux-Windows.zip` asset and a version tag such as `v2026.12.13`. The zip is checked against GitHub's SHA-256 and copied over the app, keeping your data and settings; then **Restart Bugout Kit**. When the PC and the drive have different app versions, Updates offers to copy the newer one across.
  - **To publish an app update:** raise `$appVersion` in `mux\pc\bugout-mux.ps1` (and `app` in `catalog.json` if the list needs it), run `mux\pc\make-app-zip.ps1`, then make a GitHub release tagged `v<version>` with `dist\BugoutMux-Windows.zip` attached.

## Pick a size

| Profile | Drive size | What you get |
|---|---|---|
| `lite` | 64 GB | All tools, medical + repair + survival libraries, 2B + 4B AI (~27 GB) |
| `standard` | 64-128 GB | + Wikipedia top articles with images, 9B AI (~39 GB) |
| `full` | 256 GB+ | + **all** of English Wikipedia (text only, ~49 GB), 35B AI (~110 GB) |

A small USB SSD (or an old SATA/mSATA SSD in a $10 enclosure) is far faster and tougher than a USB stick, and it makes the AI load much quicker.

## Build one (Windows)

1. **Install Ventoy** on the drive with `Ventoy2Disk.exe` from [ventoy.net](https://www.ventoy.net). **This erases the drive.** Turn on Secure Boot support in Ventoy's options.
2. **Download this repo** (Code → Download ZIP) and extract it.
3. Copy `bugout.config.example.json` to `bugout.config.json` and fill in your name, the drive's label, your **emergency number** and your **country** (for the map notes), and the profile.
4. In PowerShell, in the repo folder:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\build.ps1 -Drive E
   ```
   (E = the Ventoy drive's letter.) It checks that E: really is a Ventoy drive, shows what it will do, and asks you to type YES. Then it downloads everything from official sources, **checks each file's SHA-256** where the project publishes one, and sets up the boot menu, Fedora's save file, Ask Bugout and your personalised guide PDFs. Big downloads resume if interrupted; just run it again.
   Add `-ListOnly` to see every download link without changing anything.
5. **By hand:**
   - Windows 11 installer: run Microsoft's [Media Creation Tool](https://www.microsoft.com/software-download/windows11), choose **ISO file**, and save it as `ISO\Windows\Win11.iso`.
   - Drivers: in an admin PowerShell on each of your PCs, run `.\backup-drivers.ps1 -Drive E`.
   - Vault: create it in KeePassXC (see `Vault\READ ME.txt`).
   - Phone: install Organic Maps and download your country's map **while you're online**.
   - **Test-boot it** on your own PC before you need it. The guide covers boot keys and Secure Boot.

## Bugout Kit on your phone

In an emergency your phone is the device you'll have. Bugout Kit runs on Android 11+ (64-bit ARM; 23 MB, with the AI and library engines built in). There are two ways to set a phone up, and either one is a complete start:

- **From the phone itself, no PC.** Install the APK and open it. It offers to set up the phone: **Tools → This phone** downloads the pocket AI (the most accurate one the phone can run: 4B from 7 GB of RAM, 2B from 4 GB, never smaller), the first-aid books, and the other offline apps (KeePassDX, Organic Maps, Material Files, Meshtastic, Briar), each from its project's official release. Every download is checked against the publisher's checksum, resumes where it stopped after a dropped connection, and keeps going with the screen off. Android asks you to confirm each app install. With the Bugout drive plugged in by USB-C, the same screen copies everything from the drive instead (checked against the drive's own record), including the guide PDFs.
- **From a PC with the app.** Turn on USB debugging, plug the phone in and choose **Tools → Set up a phone**. The page finds the phone, shows its memory and free space, and lists what it will install and copy. All of it comes from that PC or the drive, so no internet is needed. On a PC without the app, `Tools\Android\Prepare my phone.cmd` on the drive does the same.

| | Phone alone | Drive plugged in by USB-C |
|---|---|---|
| Emergency cards | All of them | All of them |
| Ask Bugout | Pocket AI: Qwen3.5-4B (2B on phones under 7 GB RAM) | The most accurate model the phone can run, read straight from the drive |
| Library | First aid, water, knots, food; medicine in Spanish | Everything on the drive |
| Space used | ~3 GB (or ~25 MB with just the apps) | nothing extra |

**Speed on a phone.** A phone reads and writes several times slower than a PC, so the phone app is tuned for it. The verified card for an emergency still shows at once, with no AI needed. Ask Bugout reads its knowledge base once, saves that to a file, and reloads it in about a second each time the app opens. Each question then only reads the question, the card and short library excerpts. The AI runs on the phone's fast cores, and adding a book restarts only the library. The second "double-check" writing pass is off by default and can be ticked. While an answer is being written, the app keeps going even if you switch apps. Tested on a Pixel 6 (Android 17, 7.4 GB RAM).

**Safety test for phones.** A phone never runs the 31-question safety test itself, because on a phone it would take hours. **Tools → Safety test → Test for phones** on the PC runs the same questions with the phone's AI model and the phone's settings. The result is saved beside the model file as `<model>.safety-phone.json`. It goes to the phone with the model, through Set up a phone or a copy from the drive. For models downloaded from the internet, the result is in the download list, matched by the model's SHA-256. A model without a result gets a warning on every answer.

The app notices when the drive is plugged in or removed and switches modes by itself. **Tools → This phone → Check for updates** finds newer books, a newer pocket AI, newer app releases and a newer download list. With "All files access" allowed, the pocket pack lives in `Bugout/pocket` on the phone, where it survives reinstalling the app and where the PC's Set up a phone puts it too. Build the app yourself with [android/](android) (`get-engines.ps1`, then `gradle assembleRelease`).

**Updating:** run `build.ps1` again every few months. New releases are fetched and older library versions are replaced.

## Known limitations and the next update

**Library languages are not chosen by you yet.** The setup sizes bundle languages together: the smallest size always includes the Spanish medicine books, and the middle size adds Spanish Wikipedia next to the English collections. So you can end up with Wikipedia in one language and not the one you read. You can untick or add collections one by one in Tools > Storage and downloads, but nothing asks which languages you want.

**Planned for the next update:**
- The first-time setup asks which languages you want (more than one allowed), starting from the language the device uses.
- Each library collection is tagged with its language. Downloads come only in the languages you picked. A collection with no version in your languages comes in English, labelled "(English only)".
- Sizes are shown per language before anything downloads, with a warning when the drive or PC would run out of space (all of English Wikipedia is about 55 GB as text only).
- Maps are not affected: they have no language. The emergency cards and the app already come in English and Spanish.

**English and Spanish: what exists.** Checked against the Kiwix library catalog on 2026-12-15 (sizes from the catalog). "Have" means the app offers it today; "exists" means it is published and the update can add it.

| Collection | English | Spanish |
|---|---|---|
| Small medicine encyclopedia (Wikipedia medicine, no pictures) | exists, 1.05 GB | have, 0.17 GB |
| Medicine with pictures | have (Wikipedia medicine 1.86 GB + MDWiki 2.3 GB) | have (0.47 GB) |
| MedlinePlus (US National Library of Medicine health info) | exists, 1.94 GB | exists, 1.77 GB |
| Ready.gov disaster preparedness | have, 2.07 GB | exists, 2.07 GB |
| iFixit repair guides | have | exists, 3.68 GB |
| Wikipedia: top articles | have, with pictures 7 GB | exists: 50,000 best articles, 4.07 GB with pictures or 1.21 GB without |
| Wikipedia: every article | have, text only 55 GB | have the short versions (4.11 GB); full text-only 13.3 GB or with pictures 36.5 GB exist |
| Wikivoyage travel guides | have | have |
| Survival basics: first aid, water, knots, food | have | **none published** |
| After a disaster (shelter, sanitation, power) | have | **none published** |
| Military field-medicine manuals | have | **none published** |
| Where There Is No Doctor (PDF) | have (2024 edition) | **not confirmed**: Hesperian offers Spanish chapters online as wiki pages and a new edition in progress; no free full-book PDF found |

So full parity is possible for medicine, disaster preparedness, repair, Wikipedia and travel. The small survival, after-disaster and field-medicine libraries exist only in English: Spanish readers get them in English, labelled "(English only)", and Spanish MedlinePlus, Spanish Ready.gov and the Spanish medical encyclopedia cover much of the same ground. The verified emergency cards are in both languages.

Also worth knowing: the small offline AI models answer less well in Spanish than in English. Medical answers always come from the verified cards, in both languages.

## Credits and licences

This repo contains scripts, a web page, the Android app source and documentation (MIT), plus two small bundled libraries: pdf.js (Apache-2.0, `mux/web/vendor/LICENSE-pdfjs.txt`) and qrcode-generator by Kazuhiko Arase (MIT). Every other tool, library, book and model is downloaded from its own project at build time and keeps its own licence. Thanks to the people behind Ventoy, Fedora, Hiren's BootCD PE, Rescuezilla, SystemRescue, Memtest86+, ShredOS, Kiwix and the Wikimedia / WikiMed / iFixit / zimgit content, KeePassXC, KeePassDX, Organic Maps, Sysinternals, voidtools, Notepad++, VideoLAN, 7-Zip, Material Files, Meshtastic, Briar, Hesperian (Where There Is No Doctor, downloaded for personal use, not redistributed), Ready.gov, mdwiki, Wikivoyage, llamafile / llama.cpp, Qwen and Unsloth. First-aid card guidance: American Red Cross, American Heart Association, CDC, WHO, Resuscitation Council UK, Epilepsy Foundation.

**Not medical advice.** The offline medical content and the AI are for information when help isn't reachable. Always contact emergency services when you can.
