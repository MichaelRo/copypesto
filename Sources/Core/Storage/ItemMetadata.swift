// SPDX-License-Identifier: MIT
import Foundation

/// What a person typed about a clip, and what a link's page called itself. Sealed into one ciphertext per clip
/// (`ClipboardItem.metadataCiphertext`) so a store file shows none of it.
public struct ItemMetadata: Codable, Equatable, Sendable {
    public var customTitle: String?
    public var userNote: String?
    public var tags: [String] = []
    public var customSymbolName: String?
    /// The color the person marked the clip with (ADR 0015). Synced and backed up.
    public var mark: ClipMark?
    public var collectionOrder: Int?
    public var ogTitle: String?
    public var ogSiteName: String?
    public var linkPreviewFetched: Bool?
    /// Version of the link preview pipeline that produced `linkPreviewFetched`. Clips stamped before v2 with no title,
    /// site name, or image (e.g. poisoned by the legacy 64 KB HTML cap) automatically recover once.
    public var linkPreviewVersion: Int?
    /// What the person last typed into each fill-in of a snippet, sealed with the rest (ADR 0016).
    public var fieldMemory: [String: String]?
    /// The clip's `TextSignature`, for noticing clips that look alike (ADR 0016). Derived data, sealed with the rest.
    public var signature: [UInt32]?
    /// The days (counted from the reference date) on which the clip was pasted, the last thirty at most.
    public var pasteDays: [Int]?
    /// When the clip was first copied, kept once a paste, a copy or a re-copy moves its `timestamp` to the front, so a
    /// collection can keep a clip where it was. Absent until the first of those.
    public var copiedAt: Date?
    /// When the person last copied this clip again on a device of theirs (ADR 0017). Synced, so the clip moves to the
    /// front on the others too; a paste never sets it. Not backed up.
    public var copiedAgainAt: Date?
    /// The stamp of the clip's last edit, once a re-copy has stamped the clip again (ADR 0017). Absent while the last
    /// change was an edit. Travels in the clip's record; not backed up.
    public var editedClock: String?
    /// The stamp of the clip's last text body edit, for concurrent-edit conflict detection (ADR 0017). Not backed up.
    public var textEditedClock: String?
    /// Bounded causal version vector of text edits on this clip (ADR 0017). Not backed up.
    public var textVersions: [String: UInt64]?
    /// The stamp of the clip's last `userNote` edit, for concurrent-note merging (ADR 0017). Not backed up.
    public var noteEditedClock: String?
    /// Bounded causal version vector of `userNote` edits on this clip (ADR 0017). Not backed up.
    public var noteVersions: [String: UInt64]?
    /// How the clip was made on this iPhone or iPad (ADR 0002). Never synced or backed up.
    public var captureMethod: CaptureMethod?
    /// What rules a lookalike picture out without decoding it (ADR 0002). Derived from this device's decoder: never
    /// synced or backed up.
    public var pictureFingerprint: PictureFingerprint?
    /// Whether the picture is a screen capture or a photo, and whether it has real transparency (ADR 0006). Read from
    /// the stored bytes on this device: never synced or backed up, since sync and a restore copy the picture again.
    public var pictureSignals: PictureSignals?
    /// Ingest-cached non-secret date/address card specimen (C10e–f), derived once off-main during ingest so 60 fps
    /// scroll never runs `NSDataDetector`. Sealed with the rest of `ItemMetadata`; local to this device (never synced
    /// or backed up).
    public var entityHint: EntityCardSpecimen?
    /// The person marked the clip Sensitive, or an Always Cover rule took it in: it is covered in every content-filter
    /// mode, Show included (ADR 0003). Local to this device, never synced or backed up, so a carried record can never
    /// clear it.
    public var alwaysCovered: Bool?
    /// The person chose Not a Secret for this clip on this device, so a record from another device that still says
    /// hidden does not hide it again, for the categories that choice may relax (ADR 0003). Local to this device, never
    /// synced or backed up; Treat as Secret clears it.
    public var shownByChoice: Bool?
    /// Other devices' clip IDs folded into this clip during sync (exact-hash twins or perceptual lookalikes). Never
    /// synced or backed up; used so deleting this clip tombstones its folded peer IDs too.
    public var foldedSyncIDs: [UUID]?
    /// True when this clip was admitted as a concealed copy under a timed password-manager allowance (ADR 0004).
    /// Local to this device, never synced or backed up, even when the text matched a more specific secret category.
    public var isConcealedCopy: Bool?
    /// The allowed built-in app bundle ID that admitted this concealed copy, preserved even when focus switched within
    /// `PasteboardWatcher.recentSourceWindow` (ADR 0004). Local to this device, never synced or backed up.
    public var concealedSourceBundleID: String?
    /// A remote GIF address deferred because the still picture was flagged by the content filter: fetched only when
    /// the person explicitly clicks Show (ADR 0006). Local to this device, never synced or backed up.
    public var pendingGIFSourceURL: String?
    /// When this clip was brought back by Undo after a deletion, so restoring an older backup that still carries the
    /// deletion tombstone does not remove it again. Local to this device, never synced or backed up.
    public var restoredAt: Date?
    /// True when an image clip holds an animated GIF/WebP/APNG so cards, smart collections, and quick-insert can check
    /// animation without faulting `ClipboardBlob` (P0-1 / P0-4).
    public var isAnimated: Bool?

    public init(
        customTitle: String? = nil, userNote: String? = nil, tags: [String] = [],
        customSymbolName: String? = nil, mark: ClipMark? = nil, collectionOrder: Int? = nil, ogTitle: String? = nil,
        ogSiteName: String? = nil, linkPreviewFetched: Bool? = nil, linkPreviewVersion: Int? = nil,
        fieldMemory: [String: String]? = nil,
        signature: [UInt32]? = nil,
        pasteDays: [Int]? = nil, copiedAt: Date? = nil, copiedAgainAt: Date? = nil,
        captureMethod: CaptureMethod? = nil,
        pictureFingerprint: PictureFingerprint? = nil, pictureSignals: PictureSignals? = nil,
        entityHint: EntityCardSpecimen? = nil,
        foldedSyncIDs: [UUID]? = nil, alwaysCovered: Bool? = nil, shownByChoice: Bool? = nil,
        isConcealedCopy: Bool? = nil, concealedSourceBundleID: String? = nil,
        pendingGIFSourceURL: String? = nil, restoredAt: Date? = nil, isAnimated: Bool? = nil
    ) {
        self.customTitle = customTitle
        self.userNote = userNote
        self.tags = tags
        self.customSymbolName = customSymbolName
        self.mark = mark
        self.collectionOrder = collectionOrder
        self.ogTitle = ogTitle
        self.ogSiteName = ogSiteName
        self.linkPreviewFetched = linkPreviewFetched
        self.linkPreviewVersion = linkPreviewVersion
        self.fieldMemory = fieldMemory
        self.signature = signature
        self.pasteDays = pasteDays
        self.copiedAt = copiedAt
        self.copiedAgainAt = copiedAgainAt
        self.captureMethod = captureMethod
        self.pictureFingerprint = pictureFingerprint
        self.pictureSignals = pictureSignals
        self.entityHint = entityHint
        self.foldedSyncIDs = foldedSyncIDs
        self.alwaysCovered = alwaysCovered
        self.shownByChoice = shownByChoice
        self.isConcealedCopy = isConcealedCopy
        self.concealedSourceBundleID = concealedSourceBundleID
        self.pendingGIFSourceURL = pendingGIFSourceURL
        self.restoredAt = restoredAt
        self.isAnimated = isAnimated
    }

    public var isEmpty: Bool {
        customTitle == nil && userNote == nil && tags.isEmpty && customSymbolName == nil && mark == nil
            && collectionOrder == nil && ogTitle == nil && ogSiteName == nil && linkPreviewFetched != true
            && linkPreviewVersion == nil
            && (fieldMemory ?? [:]).isEmpty && signature == nil && (pasteDays ?? []).isEmpty
            && copiedAt == nil && copiedAgainAt == nil && editedClock == nil && textEditedClock == nil
            && (textVersions ?? [:]).isEmpty && noteEditedClock == nil && (noteVersions ?? [:]).isEmpty
            && captureMethod == nil &&
            pictureFingerprint == nil
            && pictureSignals == nil
            && entityHint == nil
            && (foldedSyncIDs ?? []).isEmpty && alwaysCovered != true && shownByChoice != true
            && isConcealedCopy != true && concealedSourceBundleID == nil && pendingGIFSourceURL == nil
            && restoredAt == nil && isAnimated == nil
    }

    public static let pasteDayWindow = 30

    public static func dayNumber(of date: Date, calendar: Calendar = .current) -> Int {
        Int(calendar.startOfDay(for: date).timeIntervalSinceReferenceDate / 86_400)
    }

    public static func parseTags(_ raw: String) -> [String] {
        raw.isEmpty ? [] : raw.components(separatedBy: ",").map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
    }
}
