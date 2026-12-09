# 0113. The keyboard carries far more clips, with thumbnails beside the set

Status: Accepted (owner request, 2026-12-09). Amends the bounds of ADR 0051, 0061, 0062 and 0074; their rules about what may leave Pesto are unchanged.

## Context

The keyboard and AutoFill showed far fewer clips than the app, and a search for text inside a picture sometimes found nothing. Two causes, both in the bounds:

- The set held at most 60 recent clips, 50 pinned, 50 snippets and 30 per collection, from the newest 200 of each kind.
- One 256 KB budget was shared by text, a picture's recognized text and its 24 KB thumbnail, filled pinned, then recent, then collections. A picture whose thumbnail did not fit left the set. A picture whose thumbnail and text together did not fit lost its recognized text, so it could not be found by search. Ten pictures took the room of about a hundred notes.

Separately, a background sync never rewrote the set, so clips pulled while Pesto was closed were missing from the keyboard until the app was opened.

## Decision

- **The set is text first.** Bounds (`QuickInsertPolicy`): 500 recent, 100 pinned, 100 snippets, 12 collections of 60, from the newest 800 clips of each kind (the collection and smart-collection scans stay at 300); 32 KB per clip. Text and fill-in values share a 1 MB budget.
- **A picture's recognized text is never dropped.** Up to 8 KB each and 512 KB in all; past the total each is cut to 1 KB, not left out. At most 120 pictures. A picture with no thumbnail but with text, or a thumbnail but no text, is still carried.
- **Titles and sources** share a 512 KB budget, so a set of the longest names still seals under the file bound, which is now 3 MB.
- **Thumbnails move beside the set.** Each is a sealed file, `quick-insert-thumbs/<clip id>.<revision>.pestothumb` in the app group (`QuickInsertThumbStore`, modeled on the GIF sidecars of ADR 0061): AES-GCM under the existing quick-insert key, with the clip id and revision as associated data, so a file moved to another name does not open. Each is at most 24 KB and 240 pixels, all together at most 4 MB. The entry carries `thumbnailRevision`; the keyboard opens the file when a card is drawn and shows a placeholder until it does. A set written before this change keeps its inline thumbnails, which are still read, and so does the keyboard's own additions file (ADR 0104).
- **A revision names the picture**, from a version number and a hash of what changes when the picture is replaced (the stored blob's nonce, type, content hash and size, and transparency), without opening it. A sync with an unchanged revision neither decrypts the picture nor writes the file; a changed one writes a new file; a clip that leaves the set loses its file.
- **The files go where the GIF sidecars go**: removed by Clear History, the History Lock, turning the keyboard and AutoFill off, and a failed write. No new key, entitlement or network use.
- **A background sync exchange rewrites the set** before iOS is told the task is done.
- **Search** normalizes the set's text once, when the first word is typed, not for every clip on every keystroke.

## Consequences

- The keyboard offers as many clips as the app's recent list for most people, and finds a picture by what it shows.
- More of the person's own non-secret text sits sealed in the app group: up to 1 MB of text, 0.6 MB of picture text and 4 MB of thumbnails, under the same key, with the same eligibility rule (`ShortcutClipSearch.isOfferedOutsidePesto`; a picture whose recognized text holds a secret is excluded).
- Reading the set costs the keyboard more memory and time than 256 KB did; the largest set is 3 MB, and thumbnails are decoded one card at a time.
- Measured: the bounds are tested at their maximum (`QuickInsertCapacityTests`, `QuickInsertEncodedSizeTests`). On an iPhone 16 Pro (December 9) a full set opened with no blank shelf, picture text was found, and 500 recent clips showed.
- Ask in the keyboard (deferred by ADR 0063 for memory): a throwaway probe measured the on-device model inside the keyboard on the same iPhone. One question took 1046 ms, the footprint went from 33.8 to 34.9 MB (peak 35.3 MB) and the headroom from 143.2 to 142.1 MB, so memory no longer rules Ask out. The probe was not kept; building Ask is a separate decision.

## Docs affected
- `Sources/Mobile/CLAUDE.md`, `docs/design/ios-keyboard.md`, `docs/architecture.md`, `docs/guide/privacy-and-security.md`, `AGENTS.md` (security invariant 2)
