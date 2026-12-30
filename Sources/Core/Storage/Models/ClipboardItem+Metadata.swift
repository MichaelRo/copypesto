// SPDX-License-Identifier: MIT
import Foundation
import os

private let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "ItemMetadata")

public extension ClipboardItem {
    var metadataAssociatedData: Data {
        BlobEncryption.associatedData(itemID: id, field: .metadata)
    }

    /// The title, note, tags and page title, opened once per ciphertext. A clip whose metadata does not open (moved
    /// from another row, or the key is gone) reads as having none.
    var metadata: ItemMetadata {
        guard metadataCiphertext != nil else { return legacyMetadata }
        return openedMetadata ?? ItemMetadata()
    }

    /// Reads `ItemMetadata` without populating `PreviewTextCache.metadataEntries` on cache misses, so bulk index
    /// scans over 5,000+ clips do not evict hot viewport entries or bloat resident RAM.
    var uncachedMetadata: ItemMetadata {
        uncachedMetadataIfReadable ?? ItemMetadata()
    }

    /// Returns decoded `ItemMetadata` without populating `PreviewTextCache`, or `nil` when sealed metadata exists
    /// but cannot be opened (wrong/missing key or tampered AAD).
    var uncachedMetadataIfReadable: ItemMetadata? {
        guard let ciphertext = metadataCiphertext, let nonce = metadataNonce else { return legacyMetadata }
        if let hit = PreviewTextCache.shared.cachedMetadata(id: id, nonce: nonce) { return hit }
        let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: ciphertext, nonce: nonce)
        return (try? BlobEncryption().decrypt(envelope, associatedData: metadataAssociatedData))
            .flatMap { try? JSONDecoder().decode(ItemMetadata.self, from: $0) }
    }

    /// True when sealed metadata exists but cannot be opened. Such a clip reads as having none, and must not be
    /// edited: the edit would be built from nothing and replace what is still there under a key that may come back.
    var metadataIsUnreadable: Bool {
        metadataCiphertext != nil && openedMetadata == nil
    }

    private var openedMetadata: ItemMetadata? {
        guard let ciphertext = metadataCiphertext, let nonce = metadataNonce else { return nil }
        return PreviewTextCache.shared.metadata(id: id, nonce: nonce) {
            let envelope = BlobEncryption.EncryptedEnvelope(ciphertext: ciphertext, nonce: nonce)
            return (try? BlobEncryption().decrypt(envelope, associatedData: metadataAssociatedData))
                .flatMap { try? JSONDecoder().decode(ItemMetadata.self, from: $0) }
        }
    }

    /// The plaintext columns as they were stored before sealing.
    var legacyMetadata: ItemMetadata {
        ItemMetadata(
            customTitle: legacyCustomTitle, userNote: legacyUserNote, tags: ItemMetadata.parseTags(legacyTagsRaw),
            ogTitle: legacyOgTitle, ogSiteName: legacyOgSiteName
        )
    }

    /// Changes the metadata and seals the result. It fails closed: metadata that exists but cannot be opened is left
    /// as it is, and if sealing fails the edit is dropped. Neither wipes what is stored or writes it in the clear.
    func updateMetadata(
        sealing seal: (Data, Data) throws -> BlobEncryption.EncryptedEnvelope = { plaintext, associatedData in
            try BlobEncryption().encrypt(plaintext, associatedData: associatedData)
        },
        _ change: (inout ItemMetadata) -> Void
    ) {
        guard !metadataIsUnreadable else {
            logger.error("Item metadata does not open; the edit was not applied")
            return
        }
        var value = metadata
        change(&value)
        value.tags = value.tags.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        store(value, sealing: seal)
    }

    private func store(_ value: ItemMetadata, sealing seal: (Data, Data) throws -> BlobEncryption.EncryptedEnvelope) {
        if value.isEmpty {
            metadataCiphertext = nil
            metadataNonce = nil
            clearLegacyMetadata()
            return
        }
        do {
            let sealed = try seal(JSONEncoder().encode(value), metadataAssociatedData)
            metadataCiphertext = sealed.ciphertext
            metadataNonce = sealed.nonce
            clearLegacyMetadata()
        } catch {
            let reason = error.localizedDescription
            logger.error("Metadata not sealed, edit dropped: \(reason, privacy: .public)")
        }
    }

    private func clearLegacyMetadata() {
        if legacyCustomTitle != nil { legacyCustomTitle = nil }
        if legacyUserNote != nil { legacyUserNote = nil }
        if !legacyTagsRaw.isEmpty { legacyTagsRaw = "" }
        if legacyOgTitle != nil { legacyOgTitle = nil }
        if legacyOgSiteName != nil { legacyOgSiteName = nil }
    }

    var customTitle: String? {
        get { metadata.customTitle }
        set { if metadata.customTitle != newValue { updateMetadata { $0.customTitle = newValue } } }
    }

    var customSymbolName: String? {
        get { metadata.customSymbolName }
        set { if metadata.customSymbolName != newValue { updateMetadata { $0.customSymbolName = newValue } } }
    }

    /// Marked Sensitive by the person (or by an Always Cover rule): covered whatever the content filter's mode is.
    var isAlwaysCovered: Bool {
        isNSFW && metadata.alwaysCovered == true
    }

    /// Admitted as a concealed copy from an allowed built-in password manager (ADR 0004), even when its text matched a
    /// more specific secret category. Never synced, backed up, or unmasked via Not a Secret.
    var isKeptConcealedCopy: Bool {
        sensitivity == .credential || metadata.isConcealedCopy == true
    }

    /// Whether the content filter's cover is drawn over this clip in `mode` (Show draws it only for a clip the person
    /// covered themselves, ADR 0003). The metadata is opened only when the clip is flagged and the mode would not
    /// cover it anyway.
    func isCoveredByContentFilter(in mode: NSFWMode) -> Bool {
        isNSFW && (mode.blursCards || isAlwaysCovered)
    }

    var mark: ClipMark? {
        get { metadata.mark }
        set { if metadata.mark != newValue { updateMetadata { $0.mark = newValue } } }
    }

    var offersCustomIcon: Bool {
        collectionID != nil || customSymbolName != nil
    }

    var userNote: String? {
        get { metadata.userNote }
        set {
            guard metadata.userNote != newValue else { return }
            let syncClock: SyncClock? = if !SyncJournal.isApplyingRemote, let context = modelContext {
                SyncJournal.clock(for: context.container)
            } else {
                nil
            }
            updateMetadata {
                $0.userNote = newValue
                if let syncClock {
                    $0.noteEditedClock = syncClock.next().encoded
                    $0.noteVersions = SyncVersionVector.incremented($0.noteVersions ?? [:], for: syncClock.deviceID)
                }
            }
        }
    }

    var ogTitle: String? {
        get { metadata.ogTitle }
        set { if metadata.ogTitle != newValue { updateMetadata { $0.ogTitle = newValue } } }
    }

    var ogSiteName: String? {
        get { metadata.ogSiteName }
        set { if metadata.ogSiteName != newValue { updateMetadata { $0.ogSiteName = newValue } } }
    }

    var tags: [String] {
        get { metadata.tags }
        set { if metadata.tags != newValue { updateMetadata { $0.tags = newValue } } }
    }

    static let currentLinkPreviewVersion = 3

    var linkPreviewFetched: Bool {
        get { metadata.linkPreviewFetched ?? false }
        set { if metadata.linkPreviewFetched != newValue { updateMetadata { $0.linkPreviewFetched = newValue } } }
    }

    var linkPreviewVersion: Int {
        get { metadata.linkPreviewVersion ?? 0 }
        set {
            let stored: Int? = newValue > 0 ? newValue : nil
            if metadata.linkPreviewVersion != stored { updateMetadata { $0.linkPreviewVersion = stored } }
        }
    }

    /// True when a stored link preview holds only Spotify's generic SPA shell title with no cover art (produced by
    /// desktop-browser UA fetches before v3). Used to self-heal once on both `ClipboardItem` and `LinkPreviewCache`.
    static func isPoisonedSpotifyShell(title: String?, hasImage: Bool) -> Bool {
        guard !hasImage, let raw = title else { return false }
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return normalized == "spotify – web player"
            || normalized == "spotify - web player"
            || normalized == "spotify"
    }

    /// Whether this link clip still needs a preview fetch: never fetched, stamped by a pre-v2 pipeline with no title,
    /// site name, or stored picture, or stamped by a pre-v3 pipeline with Spotify's generic Web Player SPA shell.
    func needsLinkPreviewFetch(hasStoredImage: Bool) -> Bool {
        if !linkPreviewFetched { return true }
        guard linkPreviewVersion < Self.currentLinkPreviewVersion else { return false }
        if ogTitle == nil, ogSiteName == nil, !hasStoredImage { return true }
        return Self.isPoisonedSpotifyShell(title: ogTitle, hasImage: hasStoredImage)
    }

    /// How the clip was made on this iPhone or iPad; nil for a Mac copy, a synced clip and one made before it was kept.
    var captureMethod: CaptureMethod? {
        metadata.captureMethod
    }

    /// Where a new clip came from: another device over Universal Clipboard, and how it was handed over on iOS (sealed,
    /// this device only, ADR 0002).
    internal func takeOrigin(of capture: PasteboardCapture) {
        isRemote = capture.isRemote
        if let method = capture.captureMethod { updateMetadata { $0.captureMethod = method } }
    }

    /// When the clip was first copied. `timestamp` is when it was last used, which is what puts it in front in the
    /// history; a collection orders by this one so a paste does not move a clip inside it (ADR 0007).
    var copiedAt: Date {
        metadata.copiedAt ?? timestamp
    }

    /// Records a use of the clip (a paste, a copy, a re-copy): it moves to the front of the history, and the time it
    /// was first copied is kept the first time that happens. The first copy is never after the use, so a use dated
    /// before the clip's own time (an import of older clips) lowers it rather than leaving it later.
    func bringToFront(at date: Date) {
        let stored = metadata.copiedAt
        let earliest = min(stored ?? timestamp, date)
        if earliest != stored, stored != nil || earliest < date, !metadataIsUnreadable {
            updateMetadata { $0.copiedAt = earliest }
        }
        timestamp = date
    }

    /// Records a paste or mobile copy: increments `pasteCount`, brings the clip to the front, and remembers the day so
    /// a habit can be told from a burst (ADR 0016).
    func notePasted(at date: Date) {
        pasteCount += 1
        bringToFront(at: date)
        let today = ItemMetadata.dayNumber(of: date)
        let days = metadata.pasteDays ?? []
        guard !days.contains(today), !metadataIsUnreadable else { return }
        let kept = (days + [today]).filter { $0 > today - ItemMetadata.pasteDayWindow }
        updateMetadata { $0.pasteDays = kept }
    }

    /// Takes an earlier first-copy time that arrives from another Mac or a backup. The earliest across Macs is the
    /// first copy, so merging is the same in any order. Nothing is sealed when it is not earlier than what the clip
    /// already reads as its first copy, which is its own `timestamp` until a use has moved that on.
    func adoptFirstCopy(_ date: Date?) {
        guard let date, !metadataIsUnreadable else { return }
        let earliest = min(copiedAt, date)
        guard earliest < timestamp, earliest != metadata.copiedAt else { return }
        updateMetadata { $0.copiedAt = earliest }
    }

    /// The person copied this clip again on this device: it moves to the front, here and on the devices in sync.
    func noteCopiedAgain(at date: Date) {
        bringToFront(at: date)
        guard !metadataIsUnreadable else { return }
        updateMetadata { $0.copiedAgainAt = date }
    }

    /// A duplicate arrived: `copiedHere` is a copy the person made on this device, which the synced devices follow.
    func moveForward(to date: Date, copiedHere: Bool) {
        if copiedHere { noteCopiedAgain(at: date) } else { bringToFront(at: date) }
    }

    /// Takes a later re-copy from another device, whatever order records arrive in.
    func adoptCopiedAgain(_ date: Date?) {
        guard let date, !metadataIsUnreadable, date > metadata.copiedAgainAt ?? .distantPast else { return }
        if date > timestamp { bringToFront(at: date) }
        updateMetadata { $0.copiedAgainAt = date }
    }

    var collectionOrder: Int? {
        get { metadata.collectionOrder }
        set { if metadata.collectionOrder != newValue { updateMetadata { $0.collectionOrder = newValue } } }
    }
}
