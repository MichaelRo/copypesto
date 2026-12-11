# 0122. Settings list the devices in this sync, read-only, from what this device verified

Status: Accepted

It supersedes the line of ADR 0018 that no screen lists the Macs in a sync. Reset Sync is still the only way to change who is in it; removing one device is a later decision of its own.

## Context
Pairing by code (ADR 0121) makes adding a device a scan and a tap, so "which devices are in my sync?" becomes a question people ask. ADR 0018 chose no list because the folder is untrusted: a list read from it could show a planted device or hide a real one, and a list that looks authoritative but is not is worse than none.

## Decision
- **Only what this device verified is listed.** A device appears only if its device record opens under the current epoch's sync key and its signature checks. Nothing comes from `identity.pestokey`, a join request or an older epoch, which anyone with the folder can write. Without the key the provider cannot add a row; it can only hide files.
- **Hiding is made visible.** Each device this one has verified is pinned in its own sealed high-water record (name, kind, when first seen, who added it). When such a device's files vanish without the marker Leave Sync writes, it stays listed as "No changes received since <date>". Leave Sync signs its marker with the device's own key, and only a signed marker removes a row; the departure is remembered, so old files put back do not bring it back. An empty or unsigned marker (an older Pesto, or one planted) leaves the row as vanished. An epoch change (Reset Sync) starts the list again.
- **What a device says about itself is a file of its own.** `devices/<id>/about.pestoinfo`, sealed under the epoch's sync key with the group, epoch and device id as associated data, and signed by the device over its exact bytes (so a later version can add a field), holds its kind and the devices it allowed (by code or by words, and when). `SyncDeviceRecord` gets no field, because an older reader would refuse the whole record. An older reader never opens the new file. "Added by" is shown only when the allowing device's file opens and its signature matches its verified record. A file that is missing or does not open leaves the row as "details unavailable"; the pinned details stay.
- **The row says what is known, nothing more.** The device's name, its kind, "Last change received <date>" (from the newest verified manifest, never later than now), and "Added by <name>" when verified. This device is first. When two devices share a name, each of those rows also says when it was first seen. Never shown: device ids, fingerprints, "Online", "Connected", "Last seen", a count, a device asking to join, a member of an older epoch, a color that suggests health, or a Remove button.

## Reviewed, not changed
- **A provider that hides a departure marker and restores the old files** on a device that never saw the signed marker makes that device list the departed one. It cannot invent a device that never joined.
- **A member holding the key can forge its own file**, including whom it says it allowed (ADR 0039's open item). The list stops outsiders, not members.
- **A remove button** needs a rekey with re-grants and an authority rule; it is its own decision.

## Consequences
- Settings → Data → Sync on the Mac and Sync on the iPhone and iPad show Devices in This Sync, with Show Pairing Code beside it.
- Tests: `SyncDeviceListTests` (this device first; a planted identity, request or older-epoch record never listed; a vanished device stays with its last change; a device that left goes; kind and "added by" from verified files only; a forged or foreign file is ignored; a missing file keeps the pins; shared names; the group opens with the new file present).

## Docs affected
- `AGENTS.md` (the no-list line), `Sources/Core/Sync/CLAUDE.md`, `docs/sync-design.md`, `decisions/README.md`, `docs/guide/settings.md`, the iPhone guide, `docs/feature-reference.md`, `README.md`
