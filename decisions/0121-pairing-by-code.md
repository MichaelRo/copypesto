# 0121. A device joins by scanning a one-time pairing code, which carries no key

Status: Accepted

It extends the pairing of ADR 0018 and ADR 0039 with a third way in, beside the recovery key and the eight words. The sync folder format does not change for anything written today: a request or grant made without a code is byte for byte what it was. Nothing touches the network.

## Context
Comparing eight words between a Mac and an iPhone is slow and easy to get wrong, and the words are all that stops a folder provider who swaps keys. A code shown on one device and scanned inside Pesto on an iPhone or iPad is an authenticated channel the provider never sees. The backlog asked for it with three limits: the scan happens in Pesto, the secret is used once, and no key is in the code.

## Decision
- **The code holds no key.** `SyncPairingOffer` is `PESTO-PAIR:1:` and base64url of: version, role (the shower holds the key, or needs it), the 16-byte group id, a 32-byte fingerprint of the shower's two public keys (`SHA256("pesto.sync.pair-code.keys.v1" ‖ signing ‖ agreement)`), a 32-byte random secret, an expiry and the shower's device id (at most 64 bytes), under 256 characters in all. The sync key still travels only as today's HPKE grant through the folder. Parsing is strict: wrong length, version, role or id length is refused, and a later version says "update Pesto".
- **A tag proves the code was seen.** The key is HKDF-SHA256 of the secret, bound to the role, group, shower's id and expiry; the tag is HMAC-SHA256 over a length-prefixed transcript of the group, the joiner's id, both devices' keys and, for a grant, the epoch and a hash of the sealed key. It is checked with `HMAC.isValidAuthenticationCode`. `pairingTag` is an optional field of `SyncJoinRequest` and `SyncGrant`, inside the signature; absent, the bytes are unchanged; empty, the file is malformed.
- **One tag per direction.**
  - **Flow A, the device in the group shows** (usually a Mac, scanned by an iPhone or iPad). The scanner finds the shower's identity in the folder by id and fingerprint, refuses another group, and writes a tagged request. The shower allows it with one tap and no words; the grant needs no tag, because the scanner opens it only from the identity the code pinned.
  - **Flow B, the device that needs the key shows** (usually a Mac, scanned by an iPhone in the group). It writes a request addressed to no one (`approverKeyID` empty) beside the code. The scanner pins that request by the fingerprint and freshness, asks one tap, and writes a tagged grant. The joiner opens only a grant whose tag verifies, so a group and grant planted by the provider, who never saw the secret, are ignored.
- **The secret lives in memory, once, for five minutes.** Pesto never writes it to the folder, the preferences or a log. The showing device judges expiry by its own clock, and a request must fall inside the window it showed. Cancel, Leave, Reset, Pause, the History Lock and the app going away end the code. Each also takes back a request this device wrote for one. If the app was killed instead, the next refresh takes the request back, because nothing can finish it.
- **Only a verified tag opens the one-tap path.** While a code shows, an untagged request takes the word flow as before, and a request addressed to no one is never offered to the word flow at all.
- **Two devices on one code cancel it.** If a second device's tagged request arrives, before or after Allow, neither is allowed, a grant not yet collected is taken back, and the sheet says two devices scanned the code. A name another device already uses is flagged so the sheet can warn.
- **A bad tag is ignored, never counted.** Every tagged file is checked (an HMAC costs microseconds), so planted files neither cancel the code nor crowd out the real request. The crypto review suggested checking at most eight per look. With that cap, eight planted files that sort first hid the real request, so the cap is gone. The secret is 256 bits, so no tag can be guessed.
- **Mac to Mac stays on the eight words**, or goes through an iPhone in the group as the scanner (Flow B). A Mac never scans. A clipboard handoff between Macs is left for a spike, because the pasteboard rules keep secrets on this host and it is not known whether marked items travel.

## Reviewed, not changed
- **Hiding the code from screen capture** with `NSWindow.sharingType` does not work against ScreenCaptureKit since macOS 15.4. The code is drawn only after Show, covered while a share is detected, and the one tap names the device that asked, as the last defense.
- **HPKE's PSK mode** would bind the secret into the grant itself, but changes the grant format. The HMAC tag inside the signed grant gives the same assurance without it.
- **A PAKE** would allow a short typed code; CryptoKit has none, and hand-written curve code is the larger risk.
- **A member that holds the key** can still do anything it could before; a code adds devices, it removes none.

## Consequences
- An iPhone or iPad joins a Mac with a scan and one tap, and a new Mac with an iPhone in the group joins the same way.
- Both devices need this version for a code; an older one meets an untagged flow and the words.
- Core only in this change; the Mac sheets (with the QR drawn in Pesto's own style) and the iPhone scanner follow.
- Tests: `SyncPairingOfferTests` (round trip, strict parse, random bytes, no key in the payload, fingerprint, every bound field of each tag, unchanged untagged bytes, signature over the tag, names) and `SyncPairingCodeControllerTests` (both flows end to end; swapped keys, a tag from an earlier code, an untagged request, two scanners before and after Allow, a replaced identity, twenty planted tags, a planted group and grant, expiry, the History Lock, cancel and relaunch, refusals, and no secret on disk). Each tag and pin check was removed in turn and its test failed.

## Docs affected
- `AGENTS.md` (how a this-device sync key is joined), `Sources/Core/Sync/CLAUDE.md`, `docs/sync-design.md`, `decisions/README.md`
- With the Mac and iPhone screens: `docs/guide/settings.md`, `docs/guide/privacy-and-security.md`, the iPhone guide, `docs/feature-reference.md`, `README.md`, and `make pictures`
