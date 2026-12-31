# Bugout Mesh | One installation, two entry points

Bugout Kit owns the emergency toolkit. A pinned Bugout Mesh shortcut opens
the chat in the same application. Keep the username and network service
shared. A guest can always scan the host's QR and use a browser. Do not
require onboarding, AI, accounts, internet or library downloads to send text.

## Field trial 1 — one Android host

- [ ] Start Bugout Mesh on a phone with cellular data disabled. Keep it awake.
- [ ] Create a local hotspot. Scan the Wi-Fi QR on a second phone, stay on the
      network even if it warns of no internet, then scan the room QR.
- [ ] Set names. Confirm both names appear. Send an accented message, an
      emoji and a reply. Confirm each appears exactly once on both phones.
- [ ] Add a home screen shortcut. Check cold start and resume. Check
      the host screen stays reachable and normal Kit navigation still works.
- [ ] Turn guest Wi-Fi off for 30 seconds. Check loss of presence, send a
      local message from the host, reconnect and check missed messages.
- [ ] Repeat with another guest at increasing distances. Record device and
      OS, obstacles, successful replies, delays and battery loss. No real
      identities, coordinates, network passwords or chat logs in reports.
- [ ] Stop sharing. Check that guests can no longer read or write.

This trial has one public, local room. Names are unverified. Only use test
messages on a trusted network. Do not rely on the prototype for emergency
delivery. One phone alone can test hosting and a browser tab, not range.

## Backlog in order

1. Stabilize joining, reconnection and presence. Prevent stale history and
   duplicated sends. Offer browser bookmarks and a user-approved Android
   shortcut. Test small and crowded rooms before claiming capacity.
2. Finish Essential distribution. Preserve the same production app identity.
   Verify publisher and updates before offline installation. Allow optional
   packs and an iPhone browser path. A bookmark requires a live host.
3. Separate messaging from transport. Use durable IDs, bounded duplicate
   history, expiration, acknowledgments and a portable message envelope.
   Show pending, submitted and recipient-confirmed states distinctly.
4. Add verified identities and private messages using reviewed encryption
   libraries. Test impersonation, relayed content confidentiality, blocking,
   membership changes and lost devices. Display names are never keys.
5. Test opt-in phone relaying over available local transports. Start with
   three devices A–B–C with no A–C reachability. Prove delivery, bounded
   hops, loop prevention and fallback, then test store-and-forward.
   Browser participants are endpoints. Measure Android background limits,
   battery saver, automatic and powered-station modes on real hardware.
6. Route automatically over authorized transports. Prefer direct local
   delivery, then viable relays. Enforce audience, size and privacy limits
   before route selection. Never silently publish a local room to radio.
   Limit radio traffic to short approved text. No files over LoRa.
7. Deferred until Cardputer Zero and radios arrive: test a Meshtastic USB
   adapter, then MeshCore separately. Test two disconnected Wi-Fi sites,
   explicit gateway consent, congestion, power loss and acknowledgments.
   Keep the simulator separate. No hardware dependency for the phone app.

Future candidates include family check-ins, moderated announcements,
expiring resource requests, opt-in location and offline file sharing.

## Field 2 | 2026-12-30

Use Bugout Field 2 on the Android host. Stop sharing in the first build
before starting this one. Both use TCP 8085. The separate app ID lets
temporary test signatures coexist. The two installations keep separate
data and shortcuts. No file access is required to use chat.

1. Disable mobile data, create a hotspot and open Invite people. Join
   from a browser. Use the room QR even if the guest has installed the APK.
   Launching that app creates an independent host, never a relay.
2. Tap I'm OK, check the draft and send. Compare the host acceptance
   number to the message on the guest. Have the guest tap Confirm and
   Send. This is a public reply anyone can imitate, not verified delivery.
3. Enable screen-off hosting and lock the host for 5 minutes. Have a guest
   send at 1 and 4 minutes. Record whether the host acknowledged each
   while locked. Repeat without boost. Ending boost does not stop sharing.
   The service holds a partial wake lock for up to two hours, consumes
   battery and cannot guarantee connectivity under power management.
   Do not close the app. Keep the screen on if this test fails.
4. Disconnect a guest and try to send. Rejoin and retry unchanged on the
   same open page. Verify one copy. Retries reuse the request ID only
   while the draft and room remain unchanged on that page. The host
   remembers up to 300 accepted IDs. There is no automatic offline queue.
5. Stop and start sharing. Verify an empty room and no old messages.
   Field 2 keeps the last 300 messages in memory. A guest may keep a
   copy. The HTTP room is for non-sensitive messages only.

Run node tools/mesh/test.cjs for simulated disconnects, retries, room
changes and bilingual help. Run node tools/mesh/browser.cjs with Chrome
for the full web page using synthetic server responses. The Android
workflow runs FieldRoomTest against the field variant via Robolectric.
None of these checks measures physical range or sleep behavior.

Build 84a00d9 passed the [Android build and room test](https://github.com/Muxumuscode/Bugout-Kit/actions/runs/52821841437).
The [Chrome and Node tests](https://github.com/Muxumuscode/Bugout-Kit/actions/runs/52822048619)
passed for the same UI. APK SHA-256
`891704576cb0fc04f5b91c9a327a8ed04255a724a35572d1aeca11a59aecd66a`.
Physical hotspot, lock-screen delivery and battery use remain unverified.

## Field 3 | Offline phrasebook

Only one build should share on port 8085. Stop earlier builds before
opening Bugout Field 3. Re-scan the chat code to load the new client.
The guest needs only a browser. Try this with mobile data off.

- Host selects Español under the message log and sends Estoy bien.
- Guest selects Kreyòl ayisyen and sees Mwen anfòm below the Spanish.
  Switch to Français and look for Je vais bien without resending.
- On the guest, tap Confirmer and send. The host should see Recibido
  followed by the same number. It is an unverified public reply.
- Open More phrases. Test water, transport and a meeting point.
  Try a longer message such as No estoy bien. Verify the original
  appears alone. Custom text added to a template is not translated.
- Test a language change while typing. The draft should stay untouched.

All clients use the same 29 static rows with four columns plus a
numbered confirmation format. The host stores only the original text.
Each client matches the whole string in memory after NFC normalization,
case folding, whitespace folding and apostrophe normalization. No fuzzy
matching, substring matching, machine translation or network lookup.
This is a chat phrasebook. Other Kit screens retain their own languages.

The Node matrix tests all 464 combinations including same-language
lookups. It tests consistency, not linguistic quality. Have fluent
speakers review local wording and register before wider use. Keep
originals visible and confirm important details directly. Do not
depend on this public room for emergency communications.

### Next translation experiments

- Review French and Haitian Creole with native speakers. Track ambiguous
  or dialect-specific phrases separately from software defects.
- Evaluate optional on-device translation packs separately from the
  small APK. Measure cold startup, disk size, memory and battery use on
  Android with the network disabled. Never forward chat to a cloud API.
- Hold out negations, numbers, locations, code switching and short
  questions. Require review of meaning and harmful errors before enabling
  arbitrary text. Label machine output and preserve the source message.

### One-phone phrase card

Run `node tools/mesh/phrase-card.cjs > Bugout-Phrases.html` to build
a self-contained, offline file from the same rows. Open the file in a
browser, choose two languages and tap a phrase. The top panel shows the
translation. Swap directions to let someone answer. The card has no
chat connection or external dependencies. A browser with scripting
disabled displays the full four-language list.

Field 3 [Chrome and Node checks](https://github.com/Muxumuscode/Bugout-Kit/actions/runs/52823968987)
passed for the host and guest using a simulated network. Verify actual
QR joining, local language selection and acknowledgments on two phones.

## Field 4 | Live Wi-Fi relays

Field 4 is an experimental public group chat. Stop earlier builds first
(they all listen on port 8085). Install Field 4 on A and B. C only needs
a browser. Turn off mobile data. Use non-sensitive test text.

1. **A hosts.** Start a hotspot from the app. Open Invite people. Show
   the Wi-Fi QR to B and keep the displayed IP and relay code handy.
2. **B links.** Connect B to A's Wi-Fi and stay connected without internet.
   Open Field 4 on B, leaving sharing off. Choose Join & relay. Verify
   the suggested IP against A. Enter A's six digits and tap Link & share.
   B should show one Wi-Fi relay. Exchange a message before proceeding.
3. **B extends coverage.** Under Invite people start B's hotspot. Check
   that B still shows one connected relay. If Android drops the first
   Wi-Fi, try the phone's Wi-Fi sharing option in system settings before
   linking. Some hardware cannot maintain both links. Skip the second
   hotspot and use shared Wi-Fi to test forwarding only in that case.
4. **C joins B.** Make sure C joins B's SSID, then scan B's chat QR.
   If the advertised address is for the wrong interface, use B's gateway
   address shown under C's Wi-Fi details at http://GATEWAY:8085/#chat.
   Confirm C sees a relay count of one. Check A and C can exchange
   numbered confirmations. Keep the phones awake for the first test.
5. **Prove the hop.** Move C out of A's range while remaining connected
   to B. Send fresh messages both ways. Disable B's upstream Wi-Fi.
   Expect disconnected status, no host receipt and no automatic send.
   Reconnect B to the same A while keeping the hotspot alive. Recheck
   history and retry unchanged drafts only if needed. If A restarts,
   stop the old links and pair again from the root with new codes.

Each relay forwards only room reads, message submissions and presence
to one private IPv4 address on a directly attached Android Wi-Fi network.
Each link checks the parent's room ID and depth. The parent depth must
decrease by one at every step. Maximum three relays. The root assigns
all message numbers and holds the last 300 messages. The code helps avoid
pairing the wrong room. It does not encrypt the connection, restrict
browser access or verify identity. A relay shares the room on its local
interfaces. Stop sharing to close that path. No automatic discovery of
alternate parents, private messaging, unattended forwarding after a
disconnect, offline queue or radio integration in this build.

Test logs should record phone models, Android versions, whether dual
Wi-Fi worked, received message numbers, timeouts and battery changes.
Keep room codes, names, credentials, addresses and message text private.

[Android build and Robolectric test](https://github.com/Muxumuscode/Bugout-Kit/actions/runs/52825424039)
passed for 5f5ccb3. FieldRoomTest used two loopback TCP listeners, not
physical radios. It checked the return message, IDs, roster, wrong code,
hop limit, changed session and link failure. The [browser smoke test](https://github.com/Muxumuscode/Bugout-Kit/actions/runs/52825424130)
used synthetic responses. APK SHA-256
`ffe4f1d24d1ca02dcb12b9ff9ede1689a60119a417bc93316a9ef2509c6e551f`.
Real network selection, hotspot concurrency and range need device tests.

## Owner's next field-test priorities (2026-12-30)

The owner reports Field 4 is installed on an Android phone. Physical tests are still pending.
The owner wants the phone app to spread to other nearby phones without internet, individual
chats, message forwarding and a complete resilient mesh, not just the current public live room.
This extends the existing backlog above; it does not replace it.

1. **Offline installation first.** Field 4 already exposes its own single APK to Android browser
   guests under "Keep a shortcut to this room" -> "Get Bugout Field". Make that path obvious,
   alongside the normal browser-only option. Show when the installer is unavailable (including
   split APKs); never silently install anything. The guest must use Android's own installer and
   explicitly confirm. Test installation from one owner's phone to a second phone with both
   mobile data and internet off, and then use that second phone as a relay. Preserve current
   production and test app identities and all existing data. A local network/hash alone is not
   proof of publisher identity: for broader distribution, pin the known signing identity, verify
   the original artifact, and document safe updates before calling it trusted.
2. **Individual messages.** Design stable per-device identities and explicit contact verification
   before claiming a chat is private. Separate public rooms from 1-to-1 end-to-end encrypted
   messages; use reviewed cryptography and persistent keys, not names, IPs or shared relay codes.
   Test unauthorized readers, impersonation, blocked contacts, offline recipients, reinstallation
   and key changes. Retain browser-only public chat as the fallback. Do not ship plaintext
   messages with a "private" label.
3. **Forwarding.** Field 4 already forwards live traffic along a manually linked Wi-Fi chain.
   Next add a durable, bounded store-and-forward queue with stable IDs, expiration, duplicate
   suppression, and separate queued/relayed/delivered/confirmed states. Test A-B-C with no A-C
   contact, interrupted links, retry, restart, duplicate paths and reconnect. Messages must not
   escape their intended audience; private content stays encrypted at the relay. Manual
   forward-to-contact and automated relaying are distinct features; confirm the desired manual
   forward behavior before exposing it. Never imply receipt by the recipient from host acceptance.
4. **Complete mesh, in stages.** After the above works: automatic peer discovery and route
   recovery, reliable screen-off behavior, battery/range tests, and optional gateway adapters
   when the Cardputer and radios arrive. Separate the experimental Android package from stable
   Bugout Kit. No claim of emergency reliability until real-device field tests pass.

Tonight's first small change: make the existing Android download link readily visible in guest
chat and explain it on the host's invite screen; cover it with the browser test and manual.
The larger private-message, queue and routing work follows in a dedicated development session.
Real installation/hopping cannot be certified by simulated tests or by a successful build alone.

### First individual-chat milestone: identity and contact pinning

Approved next step on 2026-12-30. Keep this an internal, Android-only foundation on
the field branch; there is no new chat mode yet.

- A device gets a persistent P-256 signing key through Android Keystore. Generate
  it lazily, keep the private key non-exportable through the platform, and fail
  instead of silently replacing an existing inaccessible key. No network use.
- Export only a versioned public identity card (canonical DER public key, URL-safe
  encoding), validate the key/curve, and show the full SHA-256 fingerprint. A
  domain-separated, 32-byte fresh challenge can test possession of the key; this
  is only a primitive, not a finished authentication protocol or encryption.
- Once a contact's full fingerprint is verified out of band, pin that public
  identity in app-private no-backup storage. Reject unexpected replacement keys
  and malformed/corrupt records; never trust a display name or IP. A changed key
  will need a later, explicit re-verification flow.
- Unit tests cover malformed/non-canonical/wrong-curve cards, proof tampering,
  mismatched fingerprints, persisted pins and refusing a changed key. Real
  Android Keystore persistence across restarts remains a physical-device test
  before the identity is exposed. No private messages, forwarding queue,
  transport protocol, contact UI or encryption are claimed by this milestone.
- Use the platform primitives documented by Android's Keystore guide
  (https://developer.android.com/privacy-and-security/keystore). The next
  session must choose and review an established end-to-end encryption protocol
  and library before hooking identity into the existing chat/relay code.

### First durable-forwarding milestone: bounded envelope spool

Approved next step on 2026-12-30. Internal storage only, stacked after device
identity; not yet a network protocol or user-visible forwarding feature.

- Store opaque, already-validated envelopes in app-private no-backup SQLite
  storage. IDs are stable 128-bit hex strings, recipients use full identity
  fingerprints, maximum payload is 4 KiB, maximum lifetime 24 hours, and at
  most three remaining relay hops. Default cap 256 records. Do not silently
  evict unexpired records to make space.
- Duplicate ID + identical contents is a no-op, including after restart. The
  same ID with different recipient, expiry or payload is a conflict. Duplicate
  arrivals never increase the retained hop budget. Reject oversize or malformed
  envelopes; expire old entries transactionally.
- In a future authenticated transport, prepare eligible envelopes for an
  explicitly selected peer, omit the immediate source, decrement remaining
  hops in the outgoing copy without changing the stored envelope, and retain
  a copy after a next-hop acceptance. A short same-peer retry backoff avoids
  busy loops. No acceptance by a relay implies the recipient read or even
  received it; no delivered state exists until authenticated recipient receipts
  are implemented. Recipient-only local reads are separate from relay batches.
- Test reopen after restart, exact duplicate/conflict, capacity and expiry,
  source exclusion, bounded hops, retries after a dropped link, and recipient
  isolation. The caller must authenticate/validate immutable message metadata
  and use reviewed end-to-end encryption before adding network routes; this
  storage layer does not establish authentication or confidentiality. Keep the
  current public Field 4 room untouched and do not add a private-chat label.


### Field contact-pairing test (next Android side-by-side build)

Approved 2026-12-30: continue in this session. Build an explicitly experimental,
native-only contact screen. It will let the owner display/copy their public
identity card and full fingerprint, and save a contact under a unique local
nickname only after comparing the full fingerprint directly with the other
person. Store nicknames and verified pins in app-private no-backup storage;
never overwrite an existing different key or silently merge names. This does
not prove a live peer has the key yet. No identity or contact endpoints are
served to browsers, and no private-chat or delivery claim is made.

Keep the public room and existing Field 4 package unchanged. Provide an
opt-in Field 5 test application ID so a differently signed CI build can
coexist without uninstalling Field 4. Test contact persistence, wrong
fingerprints, changed keys and browser-guest isolation; test real Android
Keystore and two-device exchange on physical phones before using these
identities for a chat protocol. A public card can be copied or scanned
from a QR code; copying or scanning alone does not verify the fingerprint.
Next: review established end-to-end encryption and authenticated transport
before connecting individual conversations to the durable spool.

### Forwarding reliability: independent relay retries

Before wiring up network traffic, retain retry timing separately for each
envelope and peer across restarts. Prefer messages the selected peer has
not accepted, then its oldest eligible retries. Keep at most 16 recent
peer records per message. A seventeenth peer can evict the oldest timing
record, never a message. Preserve the last acceptance from existing stores.
Check alternating peers, restarts, batch progress, expiry and record bounds.
This does not enable network forwarding or establish recipient delivery.

### Recover the existing live room after a Wi-Fi interruption

Keep the current parent and existing room polls. After a failed exchange,
allow only one read probe at a time, spacing failures by 1, 2, 4, then 8
seconds. Resume sends and presence only after a matching room and depth
come back. Ignore stale completions from earlier attempts. Never replay
a send or select another network on behalf of the user. Check multiple
guests, recovery, changed rooms, and late responses in the Android build.
This is public room continuity, not peer authentication or Wi-Fi roaming.

### Individual conversations: signed and encrypted offline messages

Build an isolated Field 5 experiment with synthetic keys before connecting
the contact directory, real identities or public network. Evaluate compact
nested JOSE (RFC 7515, 7516 and 7518) with Nimbus. Sign with ES256 before
encrypting with ECDH-ES and A256GCM. A separate P-256 encryption key must
be bound to the verified signing identity. Never repurpose a signing key.
Compare the expected sender and recipient, message ID and expiration with
the signed content. Persist only opaque payloads in the existing test queue.
Check wrong recipients, unverified keys, duplicate IDs, expiry, tampering,
restart and bidirectional Unicode messages. No plaintext fallback.

Design references: https://connect2id.com/products/nimbus-jose-jwt/examples/signed-and-encrypted-jwt
and https://developers.google.com/tink/hybrid (hybrid encryption alone does
not authenticate a sender). Static recipient keys lack forward secrecy.
The relay sees timing, sizes and routing metadata. No network path yet.
Before exposure: verify contact exchange on real devices, review key
rotation, protected storage and replay handling, evaluate a ratcheting
protocol and authenticated transport, then test with the public room off.

### Field 5 local conversation screen and protected key storage

From a saved contact, open a local draft thread. Explicitly label every
entry unsent. Save up to 32 drafts per contact, at most 1400 UTF-8 bytes
each. No autosend, browser exposure, network, or public room changes.
Use Android Keystore AES-GCM to protect app-private no-backup files, with
different authenticated context for each local identity, peer and purpose.
Protect a separate P-256 encryption key for later use by the sealed-message
prototype. Never replace unreadable keys or silently reset damaged threads.
Check restart, isolation, tamper detection, missing keys, size limits and
the native interface with synthetic data. Device checks remain deferred.

### Direct one-to-one experiment (separate opt-in Field 5 build)

Use a single direct Wi-Fi connection between two open conversation screens.
No discovery, router fallback, relay, public-room endpoint or background
listener. Both sides check the other TLS certificate's P-256 public key
against the independently verified contact. Use platform TLS 1.3 mutual
authentication, a fixed port, a short one-shot receive window, bounded
UTF-8 frames and explicit sends. Report receipt only after the receiver
stores an encrypted local entry. Keep fresh IDs for duplicate suppression.
Do not auto-retry an uncertain send. Static signed Nimbus envelopes remain
a separate experiment for future asynchronous relays. A direct TLS session
must never be terminated at a relay. Do not expose this path in ordinary
builds before hardware pairing and Android Keystore checks. Exercise the
same screen and transport with synthetic identities and loopback sockets.

Direct preview uses its own .field5direct application ID and separate contact pins to preserve existing Field 5 data when CI signing keys differ. Verify pairing from scratch and test both directions.

Physical test: the original direct build paired successfully but both TLS
roles failed with Android Keystore incompatible digest. Direct 2 uses a
fresh isolated application ID and permits the platform TLS stack to sign
its already hashed transcript. Existing app keys remain unchanged.
See https://developer.android.com/reference/android/security/keystore/KeyGenParameterSpec.Builder#setDigests(java.lang.String...)
