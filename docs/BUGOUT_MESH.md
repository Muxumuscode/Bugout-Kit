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
