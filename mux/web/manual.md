# BUGOUT KIT MANUAL
How to use every part of the app. Ask Bugout looks up the sections that match a question about the app.
Each section ends with "Words:" lines (English and Spanish) that help find it.

## What Bugout Kit is
Bugout Kit is an emergency kit and an offline knowledge base in one app, for a PC (Windows) and an Android phone. Its main job is emergencies: verified first-aid cards, an offline AI that answers questions, family medical info, ways to talk with no phone signal, and offline maps. It also carries an offline library: Wikipedia, medical encyclopedias, repair guides, disaster guides and travel guides, so you have the essentials of the internet with no signal at all. Everything works with no internet once it is downloaded. The Bugout Disk is a USB drive that carries the app, the AI and the library to any computer, and can start (boot) a broken PC.
Words: what is this app, overview, features, bugout kit, bugout disk / qué es esta app, para qué sirve, funciones

## The offline library: the internet in your pocket
The Library holds whole websites saved for offline use (Kiwix/ZIM files). Collections you can download (Tools > Storage and downloads > Library):
- First aid, water, knots and food (0.2 GB): small practical survival books.
- Field medicine manuals (0.1 GB): military first-aid manuals.
- Where There Is No Doctor (PDF): the classic village health handbook.
- After a disaster (0.6 GB): shelter, sanitation, power, rebuilding.
- Medical encyclopedia, English (4.2 GB): Wikipedia's medicine articles with pictures, plus mdwiki.
- Medicine in Spanish, text only (0.2 GB), or Spanish Wikipedia + medicine with pictures (4.6 GB): every Spanish Wikipedia article (short versions).
- Ready.gov disaster preparedness (2.1 GB).
- Repair guides, iFixit (3.6 GB): phones, computers, cars, appliances.
- Wikipedia top articles with pictures (7 GB): the most-read English articles.
- All of English Wikipedia, text only (55 GB): every article. Best kept on the Bugout drive.
- Travel guides, Wikivoyage (1.1 GB).
Use it: open Library, type a word and press Search, or tap a book to browse it like a website. Ask Bugout also searches the library for every question (the "Search library" box on the Ask screen) and cites the articles as [1], [2]. A phone holds a small pocket library; plug in the Bugout drive (USB-C) for the full one. Library > "Your documents and books" also lists your own PDF, text and HTML files from the Documents folder of the drive (manuals, insurance, medical records), and Ask Bugout searches them too.
Words: library, wikipedia, offline internet, encyclopedia, kiwix, zim, books, articles, ifixit, wikivoyage, search / biblioteca, wikipedia, internet sin conexión, enciclopedia, libros, artículos, buscar

## Ask Bugout (the offline AI)
Type a question on the Ask screen. It shows the matching verified card first, then an answer built from the cards, this manual, the drive guide, the library and your documents, with sources. A status line under the answer says what it is doing and for how long. "Double-check answers" (on by default) writes a draft, checks it against the sources and rewrites it: about twice as slow, and safer; the draft looks faded until the check is done. For medical questions with no card and no source, it refuses to guess. The AI runs on this device: no internet. Its size depends on the memory: 2B (basic), 4B (good), 9B (strong), 35B (best); bigger is more accurate and slower. Change it in Storage and downloads. "AI loading" after start or after plugging in the drive takes from seconds to a few minutes.
Words: ask, ai, assistant, answer, slow, double-check, model, thinking, chat with ai / preguntar, ia, asistente, respuesta, lenta, verificar, modelo

## Last resort mode
NOT a battery setting. When no card or book covers an emergency question and no help can be reached, a red "Last resort" button lets the AI answer from its general memory: it asks itself 3 times, keeps only what agrees, and labels it NOT verified. It is only available with an AI of 4B or bigger that got a perfect score on the safety test. When the button is grey, the line under it says why on that device (for example: the AI is too small, or has not taken the safety test yet). "How Ask Bugout answers" on the Ask screen shows the current status.
Words: last resort, greyed out, disabled, not available, unverified answer / último recurso, gris, desactivado, no disponible

## AI safety test
Tools > AI safety test asks the AI a set of emergency questions and checks the answers against the verified cards. It shows how many it got right and whether any answer was harmful. It runs by itself in the background the first time (several minutes on a PC); the bar at the top shows its progress. A phone's AI can be tested from a PC ("Test with phone settings"). Answers show a warning until the AI has passed.
Words: safety test, test the ai, harmful, score, passed / prueba de seguridad, probar la ia, peligrosa, resultado

## Low power
Tools > Low power (or the chip at the top) turns the AI off to save battery or memory. Cards, the library, maps and everything else still work. It is the only battery-saving mode.
Words: low power, battery, save battery, turn off ai / bajo consumo, batería, ahorrar batería, apagar ia

## Emergency cards
Verified first-aid, survival and fix-it steps: bleeding, CPR, choking, burns, water, hurricane, earthquake, generator fumes, bites, mesh radio and more. They work with no AI, no signal and no drive. The red bar on Home opens the medical cards; each card shows the emergency number for your country (set in Settings).
Words: cards, first aid, cpr, bleeding, emergency steps / tarjetas, primeros auxilios, rcp, sangrado, pasos de emergencia

## Family & go-bag
Each person's allergies, medicines, blood type and conditions, emergency contacts, meeting points, the family mesh channel, and the go-bag checklist. Fill it in before an emergency; Ask Bugout uses the household medical notes in medical answers. Saved only on this device or drive.
Words: family, medical info, allergies, contacts, meeting point, go-bag, checklist / familia, información médica, alergias, contactos, punto de encuentro, mochila

## Talk without signal
Talk & signal groups every way to communicate with no phone network:
- Nearby chat: one device turns on Tools > Share with nearby devices (a phone turns on its hotspot first); others join that Wi-Fi, scan the QR code and chat in the browser. About 30 m.
- Briar (Android): messages phone-to-phone over Bluetooth or Wi-Fi.
- Mesh radio: Meshtastic or MeshCore LoRa radios, kilometres of range; the two networks cannot talk to each other. The radio settings card lists the networks and places with radios in your country (from Settings).
- SOS light: flashes SOS with the screen and flashlight.
Words: talk, no signal, chat, wifi, hotspot, mesh, meshtastic, meshcore, radio, briar, sos / hablar, sin señal, chat, radio, malla, sos

## Maps
On a PC, Maps shows an offline street map with place search. Download your country (or a state or province for big countries) in Maps or in Storage while you have internet. On a phone, Organic Maps does offline maps and GPS. GPS works with no signal.
Words: maps, offline map, gps, download map, country, state / mapas, mapa sin internet, gps, descargar mapa

## Vault
An encrypted password vault (KeePassXC on a PC, KeePassDX on a phone) for passwords, recovery codes, ID and insurance scans. Create it from the Vault screen; KeePassXC opens in its own window (it may be behind this one). The master password is never stored anywhere: if it is lost, the vault cannot be opened.
Words: vault, passwords, keepass, master password, recovery codes / bóveda, contraseñas, contraseña maestra

## Storage and downloads
Tools > Storage and downloads chooses what lives on this PC and on the Bugout drive: the AI, library collections, maps, tools and rescue systems. Tick boxes, then press Apply. Progress shows in the bar at the top on every screen; Stop pauses downloads and they resume later. Things already on the other place are copied instead of downloaded (faster, no internet).
Words: storage, downloads, apply, space, download ai, download library, copy to drive / espacio, descargas, aplicar, descargar

## The activity bar
A strip under the top bar shows anything running: downloads and copies with progress and speed, phone setup, update checks, making a drive, the AI loading, the safety test, Ask answering. Tap it for the details. When everything finishes it turns green, or red with the problem, and stays until you close it.
Words: progress, is it working, frozen, stuck, nothing happens / progreso, está trabajando, congelado, no pasa nada

## Updates
Tools > Updates checks for newer books, AI models, tools and the app (needs internet), then updates what you choose. "Copy the newer app" puts the newest app from the drive on this PC or the other way. After the app updates, press Restart.
Words: update, new version, upgrade app / actualizar, versión nueva

## Set up a phone
Tools > Set up a phone (PC) installs Bugout Kit and its apps on an Android phone over USB (Android 11+, 64-bit): Bugout Kit, KeePassDX, Organic Maps, Meshtastic, Briar and a file manager, plus a pocket pack (small AI and first-aid books) so the phone works with no drive and no signal. Turn on USB debugging on the phone first. It also updates Bugout Kit on a phone that has it. On the phone itself, Tools > This phone downloads and updates its own AI and books from the internet or the drive.
Words: phone, android, install on phone, put the app on a phone, usb, pocket pack, adb / teléfono, celular, android, instalar en el teléfono, poner la app en el teléfono, usb

## The Bugout drive
A USB drive with the app, the AI and the library, for any computer. Tools > Make a Bugout drive puts Bugout on a USB drive, or makes it bootable (this erases it; Windows asks for permission). On a PC, double-click "Bugout Kit.cmd" at the top of the drive. Tools > Eject the drive before unplugging. Tools > Check the drive verifies every file (10-20 minutes).
Words: drive, usb drive, bugout disk, bootable, eject, make a drive / disco, memoria usb, arrancable, expulsar

## Fix a PC
Tools > Fix this PC checks the drive health and drivers and repairs Windows. A bootable Bugout drive can start a PC that won't: Fedora Linux (a full desktop), Hiren's BootCD PE (Windows rescue, reset passwords, copy files off), Rescuezilla (back up or clone a drive), SystemRescue (recover deleted files), Memtest86+ (test memory), ShredOS (wipe a drive). The Repair guide PDF and Cheat sheet explain each step.
Words: fix pc, repair windows, boot, won't start, black screen, recover files / arreglar pc, reparar windows, no arranca, recuperar archivos

## Settings and language
Settings sets your country (for the emergency number and the radio settings) and the language (English or Spanish; the ES/EN chip at the top switches it).
Words: settings, country, language, spanish, english, emergency number / ajustes, país, idioma, español, número de emergencia

## Sharing with family devices
Tools > Share with nearby devices lets family phones and laptops on the same Wi-Fi read the cards and library and use Nearby chat in their browser, without installing anything.
Words: share, wifi, family phones, browser / compartir, wifi, teléfonos de la familia
