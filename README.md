# Bugout Disk

![Bugout Disk](docs/card.jpg)

**One USB drive to boot, repair, rescue, wipe, learn, navigate and unlock, with no internet and no one to ask.**

Bugout Disk turns any USB stick or SSD into an emergency kit for when things go wrong: a dead PC, a lost phone, no internet, a power cut, a disaster. One script fills the drive, and you get a printed guide so you can use every tool in a crisis.

Its standout feature is **Ask Bugout**, a ChatGPT-style assistant that runs **entirely from the drive, offline**. It answers from the guide and an offline library (Wikipedia, a medical encyclopedia, iFixit), fact-checks its own answer, and shows you its sources.

## What's on it

| | |
|---|---|
| **Boot any PC** ([Ventoy](https://www.ventoy.net) menu) | Fedora KDE live with a save file (a pocket PC that keeps your files), Hiren's BootCD PE (Windows rescue desktop), Rescuezilla (back up / clone drives), SystemRescue (recover deleted files and partitions), Memtest86+ (test RAM), ShredOS (securely wipe a drive), your Windows 11 installer, and optionally Bazzite |
| **Offline library** ([Kiwix](https://kiwix.org)) | WikiMed medical encyclopedia, iFixit repair guides, post-disaster and water-treatment guides, medical field guides, and Wikipedia (top articles, or all of it) |
| **Portable apps** (no install) | KeePassXC, Kiwix, Sysinternals, Everything, Notepad++, VLC, 7-Zip, for Windows and Linux |
| **Android kit** | adb/fastboot for Windows and Linux, Google USB driver, and APKs for Kiwix, Organic Maps (offline maps + GPS), KeePassDX, Material Files and ChatterUI, plus **Prepare my phone**: one double-click gets your phone ready to use the drive (see below) |
| **Your vault** | An encrypted KeePassXC file for passwords, recovery codes and scans of your IDs, which opens on Windows, Linux and Android |
| **Your drivers** | Network, chipset and USB drivers for each of your PCs, so a fresh Windows install can get online. Graphics drivers are left out on purpose: [why](docs/drivers.md) |
| **Ask Bugout** | Offline AI, described below |
| **Field guide** | A ~17-page PDF guide and a 1-page cheat sheet, personalised with your details. Print the cheat sheet and keep it with the drive. |

## Ask Bugout: an offline AI that puts accuracy first

Plug the drive into any Windows or Linux PC and double-click `AI\Ask Bugout.cmd` (or run `sh AI/ask-bugout.sh`). A chat page opens in the browser. Nothing touches the internet.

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
- **Medical safety.** Medical questions show a red "call your emergency number" banner.
- **Works on phones too.** Load a model in ChatterUI with the drive's knowledge file.

It runs on [llamafile](https://github.com/mozilla-ai/llamafile) (llama.cpp in a single file) and [kiwix-serve](https://github.com/kiwix/kiwix-tools).

> Offline AI can still be wrong. Use it to work out *what to try and where to look*, then check the evidence and the guide, especially before anything that erases data, and for anything medical.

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

## Get your phone ready for the drive

In an emergency your phone is the device you'll have, so the drive is built to plug into it. With USB debugging on, plug the phone and the drive into a PC and double-click `Tools\Android\Prepare my phone.cmd`. It installs the offline apps (about 200 MB), lets them read the drive, and recommends the **most accurate AI model your phone's memory can run**. After that, plug the drive into the phone by USB-C: Kiwix opens the library, ChatterUI runs Ask Bugout with the model loaded straight from the drive, and KeePassDX opens your vault. **Nothing big lives on the phone.** Add `Tiny` to keep the medical and water field guides on the phone (~100 MB more), or `Full` to copy the AI and library over if you have the space.

**Updating:** run `build.ps1` again every few months. New releases are fetched and older library versions are replaced.

## Credits and licences

This repo contains only scripts, a web page and documentation (MIT). Every tool, library and model is downloaded from its own project at build time and keeps its own licence. Thanks to the people behind Ventoy, Fedora, Hiren's BootCD PE, Rescuezilla, SystemRescue, Memtest86+, ShredOS, Kiwix and the Wikimedia / WikiMed / iFixit / zimgit content, KeePassXC, KeePassDX, Organic Maps, Sysinternals, voidtools, Notepad++, VideoLAN, 7-Zip, Material Files, ChatterUI, llamafile / llama.cpp, Qwen and Unsloth.

**Not medical advice.** The offline medical content and the AI are for information when help isn't reachable. Always contact emergency services when you can.
