// SPDX-License-Identifier: MIT
import Foundation

extension ClipboardItem {
    /// What a sync record would say about this clip. Anything not in here (embeddings, signatures, pop-to-top,
    /// paste days, hotkey slots, per-Mac flags) is this Mac's own business and stamps nothing. Whether the clip was
    /// judged and what it was judged to be are in, so finishing the judgment of this device's own copy is itself a
    /// change. `analysisPending` stands in for the clip's own flag, to ask whether anything else changed.
    func syncFingerprintValue(analysisPending pending: Bool? = nil) -> String {
        let metadata = metadata
        var parts: [String] = [
            id.uuidString, contentHash, typeRaw, String(pending ?? analysisPending), sensitivityRaw ?? "",
            String(isNSFW),
            String(isPinned), collectionID?.uuidString ?? "", expiresAt.map { String($0.timeIntervalSince1970) } ?? "",
            metadata.customTitle ?? "", metadata.userNote ?? "", metadata.tags.joined(separator: "\u{1F}"),
            metadata.customSymbolName ?? "", metadata.collectionOrder.map(String.init) ?? ""
        ]
        // Only a marked clip, or one copied again, has the part: any other keeps the fingerprint it had before, so an
        // update does not send every clip again.
        if let mark = metadata.mark { parts.append("mark:" + mark.rawValue) }
        let edits = Data(parts.joined(separator: "\u{1E}").utf8).sha256Hex
        guard let again = metadata.copiedAgainAt else { return edits }
        return edits + Self.recopyMark + String(Data("\(again.timeIntervalSince1970)".utf8).sha256Hex.prefix(16))
    }

    private static let recopyMark = "+"

    /// Whether `other` differs from this clip's last settled fingerprint only by a re-copy.
    private func differsOnlyByARecopy(_ other: String) -> Bool {
        syncFingerprint?.prefix(64) == other.prefix(64)
    }

    /// The stamp of the last edit, which decides whose title, pin, collection and text stay. `changeClock` also counts
    /// a re-copy, and decides only whether a deletion came later (ADR 0017).
    var editClock: String? {
        metadata.editedClock ?? changeClock
    }

    func setEditedClock(_ clock: String?) {
        guard metadata.editedClock != clock else { return }
        updateMetadata { $0.editedClock = clock }
    }

    /// Stamps a change made on this device, whole: every part of the clip is this device's latest word.
    func stampEdit(_ stamp: SyncStamp) {
        setEditedClock(nil)
        syncFingerprint = syncFingerprintValue()
        changeClock = stamp.encoded
        syncDirty = true
    }

    /// Stamps a clip this device keeps against a deletion made elsewhere, for the devices that dropped it. What it
    /// holds
    /// counts as said right after that deletion and no later, so an edit another device made since still wins.
    func stampKept(after deletion: SyncStamp, clock: SyncClock) {
        let edit = SyncStamp(
            wallMillis: deletion.wallMillis, counter: deletion.counter &+ 1, deviceID: clock.deviceID
        )
        let change = clock.next()
        setEditedClock(edit < change ? edit.encoded : nil)
        syncFingerprint = syncFingerprintValue()
        changeClock = change.encoded
        syncDirty = true
    }

    /// Stamps what a save changed. A re-copy alone leaves the last edit as old as it was, so it never undoes an edit
    /// another device made meanwhile.
    func stampIfChanged(_ next: () -> SyncStamp) {
        let fingerprint = syncFingerprintValue()
        guard syncFingerprint != fingerprint else { return }
        setEditedClock(changeClock != nil && differsOnlyByARecopy(fingerprint) ? editClock : nil)
        syncFingerprint = fingerprint
        changeClock = next().encoded
        syncDirty = true
    }
}

extension ClipboardItem {
    /// The category a sync record carries (ADR 0003). A credential is a password manager's copy kept under an
    /// allowance: it never syncs, so it never names itself either.
    var syncSensitivity: String? {
        guard let raw = sensitivityRaw, raw != SensitivityCategory.credential.rawValue else { return nil }
        return raw
    }
}

extension ClipboardItem {
    /// Whether a deletion may carry the hash of this clip's text. A secret's hash can be guessed from, so it goes only
    /// when the devices already have exactly this text; a clip not judged yet counts as one.
    var mayNameItsText: Bool {
        guard sensitivityRaw != nil || analysisPending else { return true }
        // A change made while sync was off has not been stamped, and shows only in the fingerprint.
        return syncEmittedClock != nil && syncEmittedClock == changeClock && syncFingerprint == syncFingerprintValue()
    }
}

extension Pinboard {
    func syncFingerprintValue() -> String {
        let parts: [String] = [
            id.uuidString, name, symbolName, colorHex, String(sortOrder), String(isSmart),
            smartPredicateData.map(\.sha256Hex) ?? "", String(schemaVersion),
            triggerBundleID ?? ""
        ]
        return Data(parts.joined(separator: "\u{1E}").utf8).sha256Hex
    }
}
