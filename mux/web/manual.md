# BUGOUT KIT MANUAL
How to use every part of the app. Ask Bugout looks up the sections that match a question about the app.
Each section ends with "Words:" lines (English and Spanish) that help find it.

## What Bugout Kit is
Bugout Kit is an emergency kit and an offline knowledge base in one app, for a PC (Windows) and an Android phone. Its main job is emergencies: verified first-aid cards, an offline AI that answers questions, family medical info, ways to talk with no phone signal, and offline maps. It also carries an offline library: Wikipedia, medical encyclopedias, repair guides, disaster guides and travel guides, so you have the essentials of the internet with no signal at all. Everything works with no internet once it is downloaded. The Bugout Disk is a USB drive that carries the app, the AI and the library to any computer, and can start (boot) a broken PC. Home shows the main parts: the red emergency bar, Ask Bugout, Cards, Family & go-bag, Talk & signal, Maps, Library, Vault and Tools.
Words: what is this app, overview, features, bugout kit, bugout disk, home / qué es esta app, para qué sirve, funciones, inicio

## First-time setup
The first time on a PC, the Welcome screen asks where the AI and library should live: on this PC (fastest, uses space here), on a Bugout drive (take it anywhere, works on any computer), or both (the essentials on this PC, everything on the drive). Then tick your library languages (English, Spanish or both) and pick how much: Essentials (the AI plus first aid, water, survival, field medicine and medicine books), Standard (adds medical encyclopedias, MedlinePlus, repair guides, Ready.gov, travel guides and the best of Wikipedia) or Everything (all of Wikipedia and the biggest AI; needs a large drive). Sizes shown match the languages ticked. It picks the best AI this PC's memory can run. Downloads keep going in the background and resume if the internet drops. "Skip for now" leaves it for later in Tools > Storage and downloads. Tools > Get ready checklist lists the steps to set everything up before an emergency (country, medical info, contacts and meeting point, mesh network, go-bag, vault, phone, maps).
Words: setup, welcome, first time, begin, get started, get ready, checklist, where to install / configuración, bienvenida, primera vez, preparar, lista de pasos

## The offline library: the internet in your pocket
The Library holds whole websites saved for offline use (Kiwix/ZIM files). Downloads come in your library languages (setup, or Settings > Library languages); collections that exist only in English come in English, marked "English only". Collections (Tools > Storage and downloads > Offline library):
- Both languages: small medicine encyclopedia (Wikipedia medicine, text only); MedlinePlus health encyclopedia; medicine with pictures; Ready.gov disaster guides; iFixit repair guides; the best of Wikipedia; all of Wikipedia (English 55 GB, Spanish 13 GB, text only); Wikivoyage travel guides.
- English only: first aid, water, knots and food; After a disaster; military field-medicine manuals; Where There Is No Doctor (PDF).
Use it: type a word and press Search (it searches one language at a time, the app's language first), or tap a book to browse it like a website. Ask Bugout searches it for every question (the "Search library" box) and cites articles as [1], [2]. The survival books (first aid, water, knots, food, after a disaster) are collections of PDF documents: open them from the Library. On an Android phone, tapping a PDF saves it for a moment and opens it in the phone's PDF reader (the app cannot show PDFs itself); if it says there is no PDF reader, install one (for example Xodo or Google Drive's PDF viewer) and tap again. The first time the app starts with them it reads their text in the background (about a minute on a PC, a few on a phone; the Library shows the progress), then Ask searches them too and links to the PDF page. A phone holds a small pocket library; plug in the Bugout drive for the full one.
Words: library, wikipedia, offline internet, encyclopedia, kiwix, zim, books, articles, ifixit, wikivoyage, medlineplus, search, language, english, spanish / biblioteca, wikipedia, internet sin conexión, enciclopedia, libros, artículos, buscar, idioma, inglés, español, pdf won't open, pdf blank, open pdf on phone, pdf reader / no abre el pdf, pdf en blanco, abrir pdf en el teléfono, lector de pdf

## Your documents
Add your own files (manuals, books, medical records, insurance papers) and Ask Bugout searches them too, citing them as [D1]. Where to put them: on a PC, Library > "Open the Documents folder" (the Bugout drive's Documents folder if it is plugged in, so they travel with it; otherwise this PC's). On a phone: the drive's Documents folder, or copy them from a PC by USB cable into the phone folder Android/data/io.github.muxumuscode.bugoutmux/files/Documents.
Best formats: EPUB books, text files (.txt, .md), web pages saved as .html, and PDFs made from text. New files are read in the background when the app starts, or press "Read documents now" (only new files are read).
Scanned PDFs (photos of pages) have no text, so the list marks them "scanned: Ask can't read it yet". On a Windows PC press "Make scanned PDFs readable": a window reads every page with Windows' own text recognition (about a second a page, no internet; only in the languages installed in Windows) and saves the text next to the PDF. Then press "Read documents now". Phones can't convert: do it on a PC with the drive plugged in.
Files are not encrypted: keep ID numbers and passwords in the Vault.
Words: documents, my files, add files, pdf, epub, ebook, scanned, scan, ocr, convert, text, manuals, insurance papers, documents folder / documentos, mis archivos, agregar archivos, pdf, epub, libro electrónico, escaneado, convertir, texto, manuales, carpeta documentos


## My facts / Mis datos
In Ask Bugout, expand My facts. Enter a short topic and its current value, then choose Confirm fact. Ask by topic or type "Saved: spare cable" to search only saved facts. Correct a value with Edit and confirm the replacement. Withdraw clears the value but keeps the topic marked as withdrawn. If several saved topics share the words you asked with, Ask lists their names and asks which one, without showing values. If two entries for one topic disagree, it shows both and asks which is current: fix it with Edit. This is local, unencrypted information on the phone or PC storage drive. Anyone using that device or drive may be able to read it. Do not store secrets. Cards and medical routing take priority.
En Ask Bugout abre Mis datos. Escribe un tema y un valor y pulsa Confirmar dato. Pregunta por el tema o escribe "Guardado: cable extra". Editar permite corregirlo. Retirar borra el valor y conserva el tema. Si varios temas guardados encajan con tu pregunta, Ask muestra sus nombres y pregunta cuál. Si dos datos del mismo tema no coinciden, muestra ambos y pregunta cuál es el vigente. Se guarda sin cifrar en el teléfono o la unidad del equipo. Evita guardar secretos.
Words: saved facts, withdraw, correct, edit, confirm, which one, conflict / mis datos, retirar, corregir, editar, confirmar, cuál, conflicto

## Ask Bugout (the offline AI)
Type a question on the Ask screen. It shows the matching verified card first, then an answer built from the cards, this manual, the drive guide, the library and your documents, with sources. A status line under the answer says what it is doing and for how long; the Ask button shows "Working…". "Double-check answers" (on by default) writes a draft, checks it against the sources and rewrites it: about twice as slow, and safer; the draft looks faded until the check is done. For medical questions with no card and no source, it refuses to guess. "How Ask Bugout answers" on the Ask screen explains all of this. The AI runs on this device, with no internet. Sizes: 2B (basic, 4-6 GB RAM), 4B (good, 8 GB RAM), 9B (strong, 16 GB RAM), 35B (best, 32 GB RAM or a big graphics card); bigger is more accurate and slower. Change it in Storage and downloads. "AI loading" after start or after plugging in the drive takes from seconds to a few minutes; on a phone the first words take about 30 s and a full answer 1-2 minutes; after an update its first start reads its knowledge once (a few minutes), later starts take seconds. With the Bugout drive plugged into a phone by USB-C, the phone uses the drive's library and AI.
Words: ask, ai, assistant, answer, slow, double-check, model, thinking, chat with ai / preguntar, ia, asistente, respuesta, lenta, verificar, modelo

## Last resort mode
NOT a battery setting. When no card or book covers an emergency question and no help can be reached, a red "Last resort" button lets the AI answer from its general memory: it asks itself 3 times, keeps only what agrees, and labels it NOT verified. It is only available with an AI of 4B or bigger that got a perfect score on the safety test. When the button is grey, the line under it says why on that device (for example: the AI is too small, or has not taken the safety test yet). "How Ask Bugout answers" on the Ask screen shows the current status.
Words: last resort, greyed out, disabled, not available, unverified answer / último recurso, gris, desactivado, no disponible

## AI safety test
Tools > AI safety test asks the AI a set of emergency questions and checks the answers against the verified cards. It shows how many it got right and whether any answer was harmful. It runs by itself in the background the first time (several minutes on a PC); the bar at the top shows its progress. "Test with phone settings" runs the same test on the PC with a phone's AI and settings (shorter answers, no second pass); the phone then shows the result. Answers show a warning until the AI has passed.
Words: safety test, test the ai, harmful, score, passed / prueba de seguridad, probar la ia, peligrosa, resultado

## Low power
Tools > Low power, or the chip at the top of the screen, turns the AI off to save battery or memory. Cards, the library, maps and everything else still work. It is the only battery-saving mode.
Words: low power, battery, save battery, turn off ai / bajo consumo, batería, ahorrar batería, apagar ia

## Emergency cards
Verified first-aid, survival and fix-it steps: bleeding, CPR, choking, burns, water, hurricane, earthquake, generator fumes, bites, mesh radio and more. They work with no AI, no signal and no drive. The red bar on Home opens the medical cards; each card shows the emergency number for your country (set in Settings).
Words: cards, first aid, cpr, bleeding, emergency steps / tarjetas, primeros auxilios, rcp, sangrado, pasos de emergencia

## Family emergency info
Family & go-bag > Family info is a short form in 5 steps, one section at a time, each with an example. Every part can be skipped and it saves by itself when you leave a box (the Save button also works). Step 1 People in your home: one line per person with name, age or birth year, blood type, allergies, health conditions and medicines; lists below the box add them quickly. Step 2 Who to call: family phones and one contact in another city everyone reports to. Step 3 Where to meet: a place close to home and (optional) one farther away. Step 4 Doctor and pets (optional). Step 5 Radios (optional): the walkie-talkie channel and when to check in. Mesh radios are hidden until you tick "I have a mesh radio"; then choose Meshtastic, MeshCore, both, or "Not sure yet", and optionally paste the family channel link (it shows a QR code) and a radio plan. "Next" or "Skip" opens the following step; "Help me choose" explains the two mesh networks. Print makes a paper copy with everything open. It is saved only on this device or drive and is NOT encrypted: put ID numbers, passwords and insurance numbers in the Vault. Ask Bugout uses the allergies and medicines listed in step 1 in medical answers.
Words: family, medical info, allergies, medicines, blood type, contacts, who to call, meeting point, where to meet, check in, walkie, pets, doctor, print, skip, form, setup / familia, información médica, alergias, medicinas, tipo de sangre, contactos, a quién llamar, punto de encuentro, dónde encontrarse, mascotas, médico, imprimir, saltar, formulario

## Go-bag checklist
Family & go-bag > Go-bag is a checklist of what to pack in an emergency bag. Tick items as you pack them; the Get ready checklist counts it done at half the list.
Words: go-bag, bug out bag, emergency bag, what to pack, checklist / mochila de emergencia, qué empacar, lista

## Talk without signal
Talk & signal groups every way to communicate with no phone network:
- Nearby chat: anyone close by, no app needed (about 30 m indoors, 50-100 m outside). See "Nearby chat".
- Briar (Android): phone-to-phone messages over Bluetooth and Wi-Fi, same building or street; install it with Set up a phone and add contacts in person beforehand.
- Mesh radio: Meshtastic or MeshCore LoRa radios, kilometres of range. See "Mesh radio".
- SOS light: flashes SOS with the screen.
- The No-signal card: step by step how to reach people with no signal.
None of these reach the emergency number: someone with a working phone must pass the message on.
Words: talk, no signal, communicate, briar, sos, sos light, no cell service / hablar, sin señal, comunicarse, sos, luz sos, sin cobertura

## Nearby chat
Talk & signal > Nearby chat. One device shares: on a phone, start a hotspot for the chat (its own Wi-Fi, no internet needed) or type the Wi-Fi it is on, then tap Share. A join code appears: others scan it with the phone camera and tap Join, then scan the second code (or type the address) to open the chat in the browser, type a name and say hello. No app and no internet needed; range about 30-100 m. Messages stay on the sharing device, and anyone on its Wi-Fi can read them, so use the hotspot password. Stop sharing when done.
Words: nearby chat, chat, wifi, hotspot, join code, qr, message neighbors / chat cercano, punto de acceso, código, mensajes a vecinos

## Mesh radio (Meshtastic or MeshCore)
Both send text over small LoRa radios with no cell service, often on the same radio models (T1000-E, Heltec V3, RAK4631); a radio runs one or the other and the two networks cannot talk to each other. Meshtastic: every radio repeats every message; works with just two radios and no setup, good for a family on its own. MeshCore: fixed repeaters (usually on roofs) relay, reaching across a city, but it needs a repeater nearby. Use the one people near you use: Talk & signal shows the radio settings and places with radios on the public maps for your country (set in Settings); with internet see map.meshcore.io and meshmap.net, or ask local radio and mesh groups. Record the family's choice in Family info (step 5, tick "I have a mesh radio"; it is optional). On a PC, the mesh radio app texts through a radio over USB or Bluetooth (download it in Storage); phones use the Meshtastic or MeshCore app.
Words: mesh, meshtastic, meshcore, lora, radio, repeater, which network, radio settings / malla, radio, repetidor, qué red, ajustes de radio

## Meshtastic radio setup
Pair the radio with the Meshtastic app by Bluetooth (PIN on the radio's screen, or 123456). Set the Region (US in the Americas); in the Dominican Republic also set LoRa > Frequency slot 60 (916.875 MHz). All radios in a group need the same settings. Every radio relays for the others (3 hops by default, at most 7): about 1-3 km handheld in a town, much more from high places; a solar radio on a roof links people far apart. Family channel: create a private channel in the Meshtastic app and paste its link in Family info (it shows a QR code to join); anyone with the link can read it. The default public channel (LongFast) is readable by anyone. Firmware for nRF52840 radios is on the drive (Tools\Mesh\Firmware, .uf2 files): press reset twice quickly and copy the .uf2 onto the drive that appears. ESP32 radios need the web flasher, with internet.
Words: meshtastic, pair radio, pin, region, frequency slot, family channel, longfast, firmware, flash radio / meshtastic, emparejar radio, región, canal familiar, firmware

## MeshCore radio setup
Only fixed repeaters relay; handheld (companion) radios do not. Messages learn a path and cross a city (up to 64 hops), but a repeater must be in reach. Setup: flash the Companion firmware at flasher.meshcore.io (needs internet), pair in the app (PIN on the screen, or 123456), enter the radio settings your area uses (Talk & signal shows them for your country), then send an advert so others see you. Apps: MeshCore Open (Talk & signal > MeshCore radio on a PC; installed on phones by Set up a phone) or the official MeshCore app. Family channel: a private channel shared as a meshcore:// QR code, saved in Family info. The public channel is readable by anyone.
Words: meshcore, companion, repeater, advert, flash, pair radio, family channel / meshcore, repetidor, emparejar, canal familiar

## Maps
On a PC, Maps shows an offline street map: move, zoom, and find a place (town, hospital, river). Download your country, or a state or province of a big country, in Maps or in Storage while you have internet. A map already on this PC or the drive can be copied to the other with no internet. On a phone, Organic Maps does offline maps and GPS: download your country inside Organic Maps while you have internet; GPS works with no signal. Maps on a PC can check, over USB, whether a phone has Organic Maps.
Words: maps, offline map, gps, download map, country, state, find a place, organic maps / mapas, mapa sin internet, gps, descargar mapa, buscar un lugar

## Vault
One encrypted file for passwords, ID and insurance numbers, recovery codes, and photos of documents. It opens only with your master password, which is never stored: write it on paper and keep it safe; if it is lost, nobody can open the vault. On a PC: Vault > Download KeePassXC (about 40 MB, once), then Create my vault; type the master password twice in the small window (it may be behind this one). Add entries with +, put photos or PDFs under Advanced > Attachments, save with Ctrl+S. On a phone: KeePassDX opens it. Best: create the vault on a PC, then set up the phone with "Copy my vault" ticked; or create one in KeePassDX in the Bugout > pocket folder. The file is safe to copy: keep it on the drive, the PC and the phone.
Words: vault, passwords, keepass, keepassxc, keepassdx, master password, recovery codes, id copies / bóveda, contraseñas, contraseña maestra, copias de documentos

## Storage and downloads
Tools > Storage and downloads (on a PC) chooses where each part lives: This PC (fastest, always here) or the Bugout drive (take it anywhere), or both. Sections: Offline AI, Offline library, Offline maps, Mesh radio, Tools for any computer, For phones, and Start a PC from the drive (needs a bootable drive). It marks the best AI for this PC and what is too big. The library shows your languages (each collection is tagged EN or ES, and English-only ones say so); "Show all languages" lists the rest. Tick boxes, then press Apply. Progress shows in the bar at the top on every screen; Stop pauses downloads and they resume later. Things already on the other place are copied instead of downloaded. Each download is checked against its publisher's checksum. On a phone, use Tools > This phone instead.
Words: storage, downloads, apply, space, download ai, download library, copy to drive / espacio, descargas, aplicar, descargar

## This phone: downloads and updates
On the phone, Tools > This phone manages what lives on it (works with no drive and no signal): the pocket AI, first-aid books and offline apps. "Get the recommended set" downloads it (the AI, the survival books and medicine in your library languages), or "Copy the recommended set from the drive" with the Bugout drive plugged in. One AI is enough. On mobile data it warns that the AI alone is over 1 GB. Downloads keep going with the screen off. Allow "All files access" (Tools) so the pocket pack is kept in Bugout/pocket and survives reinstalling the app. "Check for updates" finds newer editions.
Words: this phone, pocket pack, phone download, phone ai, phone books / este teléfono, paquete de bolsillo, descargar en el teléfono

## The activity bar
A strip under the top bar shows anything running: downloads and copies with progress and speed, phone setup, update checks, making a drive, the AI loading, the safety test, Ask answering. Tap it for the details. When everything finishes it turns green, or red with the problem, and stays until you close it.
Words: progress, is it working, frozen, stuck, nothing happens / progreso, está trabajando, congelado, no pasa nada

## Updates
Tools > Updates (on a PC) needs internet. Check for updates looks up the newest edition of every book, AI model and tool on this PC and the drive, and the newest Bugout Kit. "Get the newest" updates an item; "Get Bugout Kit" downloads a new app version; "Copy the newer app" copies the newer app between this PC and the drive with no internet. After the app updates, press Restart Bugout Kit. "Newer list of downloads" may add new books, models and tools. Phones update in Tools > This phone, or with Set up a phone from a PC.
Words: update, new version, upgrade app, restart / actualizar, versión nueva, reiniciar

## Set up a phone
Tools > Set up a phone (on a PC) installs Bugout Kit on an Android phone over USB (Android 11 or newer, 64-bit), plus KeePassDX, Organic Maps, Meshtastic, Briar and a file manager, and copies a pocket pack (a small offline AI, survival books and medicine books in your library languages) so it works with no drive and no signal. The pocket AI is the safety-tested 4B, or the 2B on phones under 7 GB of memory; phones under 4 GB get no AI. "Just the apps" skips the pocket pack. First time: on the phone, Settings > About phone > tap Build number 7 times; then Settings > System > Developer options > USB debugging on; plug it in and tap Allow. Turn USB debugging off afterwards. It also updates Bugout Kit on a phone that has it. Afterwards, open Bugout Kit once on the phone and download your country in Organic Maps.
Words: phone, android, install on phone, put the app on a phone, usb, usb debugging, pocket pack, adb / teléfono, celular, android, instalar en el teléfono, poner la app en el teléfono, depuración usb

## The Bugout drive
A USB drive with the app, the AI and the library, for any computer, even one without Bugout Kit: open "Bugout Kit.cmd" on it, or "Install on this PC". Tools > Make a Bugout drive: "Add Bugout to it" keeps the files already on the drive; "Make it bootable" ERASES it (type the drive letter to confirm; it downloads Ventoy, the boot menu, and Windows asks for permission). Tools > Eject the drive before unplugging: the AI and library switch to this PC's copy; if Windows says it is in use, close File Explorer windows opened on it. Tools > Check the drive verifies every file against its checksum (10-20 minutes). Tools > Open the drive browses its files. On a phone, Tools > Allow drive access is needed once to read the USB drive.
Words: drive, usb drive, bugout disk, bootable, eject, make a drive, check the drive, ventoy / disco, memoria usb, arrancable, expulsar, revisar el disco

## Fix a PC
Tools > Fix this PC opens a window with: 1 check drive health (is a disk failing?), 2 install drivers backed up on the Bugout drive (after reinstalling Windows), 3 back up this PC's drivers to the drive, 4 repair Windows system files (SFC and DISM, 15-30 minutes), 5 show what slows startup. Some steps ask for administrator rights. A bootable Bugout drive can start a PC that won't: turn it on with the drive plugged in and choose it in the boot menu (often F12, F11, F8 or Esc). On it: Fedora Linux (a full desktop that keeps your files), Hiren's BootCD PE (Windows rescue, reset passwords, copy files off), Rescuezilla (back up or clone a drive), SystemRescue (recover deleted files), Memtest86+ (test memory), ShredOS (wipes a drive). Tools > Boot tools, Repair guide and Cheat sheet (PDFs) explain each step.
Words: fix pc, repair windows, drivers, boot, boot menu, will not start, won't start, does not start, black screen, recover files, slow pc / arreglar pc, reparar windows, controladores, no arranca, recuperar archivos

## Settings and language
Settings sets your country (for the emergency number and the mesh radio settings), the app language (English or Spanish) and the library languages: the languages new library downloads come in (nothing you have is removed; change collections in Storage and downloads). The country is guessed from the device: check it. Changes save as soon as you pick them. The ES/EN chip at the top switches the language.
Words: settings, country, language, library languages, spanish, english, emergency number / ajustes, país, idioma, español, número de emergencia

## Sharing with family devices
Tools > Share with nearby devices lets phones and laptops on the same Wi-Fi (or this phone's hotspot) open the cards and library in their browser, without installing anything. It is read-only: they cannot see the vault, family info or files, and the AI stays on this device. On a PC, Windows may ask to allow Bugout on the network: choose Private networks. Turn it off when done.
Words: share, wifi, family phones, browser, share library / compartir, wifi, teléfonos de la familia, navegador
