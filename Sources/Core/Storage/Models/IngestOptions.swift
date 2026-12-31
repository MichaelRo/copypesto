// SPDX-License-Identifier: MIT
import Foundation

public extension StorageService {
    /// Named policy flags for inserting a clip via `StorageService.insert`.
    struct IngestOptions: Sendable, Equatable {
        public var rewritesText: Bool
        public var popsLookalikePicture: Bool
        public var checksLookalikePicture: Bool
        public var bumpsExistingDuplicate: Bool
        public var keepsSameText: Bool
        public var assignCollectionOnlyIfUnfiled: Bool
        public var knownNSFW: Bool?
        public var screensExplicitLinks: Bool
        /// True only for local captures that update the 2-second echo guard and double-⌘C target.
        public var recordsLocalCapture: Bool
        public var commit: Bool

        public init(
            rewritesText: Bool = true,
            popsLookalikePicture: Bool = true,
            checksLookalikePicture: Bool = true,
            bumpsExistingDuplicate: Bool = true,
            keepsSameText: Bool = false,
            assignCollectionOnlyIfUnfiled: Bool = false,
            knownNSFW: Bool? = nil,
            screensExplicitLinks: Bool = true,
            recordsLocalCapture: Bool = true,
            commit: Bool = true
        ) {
            self.rewritesText = rewritesText
            self.popsLookalikePicture = popsLookalikePicture
            self.checksLookalikePicture = checksLookalikePicture
            self.bumpsExistingDuplicate = bumpsExistingDuplicate
            self.keepsSameText = keepsSameText
            self.assignCollectionOnlyIfUnfiled = assignCollectionOnlyIfUnfiled
            self.knownNSFW = knownNSFW
            self.screensExplicitLinks = screensExplicitLinks
            self.recordsLocalCapture = recordsLocalCapture
            self.commit = commit
        }

        public static let capture = Self()

        public static func remote(
            knownNSFW: Bool?,
            keepsSameText: Bool = false,
            checksLookalikePicture: Bool = true
        )
        -> Self {
            Self(
                rewritesText: false,
                popsLookalikePicture: false,
                checksLookalikePicture: checksLookalikePicture,
                bumpsExistingDuplicate: false,
                keepsSameText: keepsSameText,
                knownNSFW: knownNSFW,
                screensExplicitLinks: true,
                recordsLocalCapture: false,
                commit: false
            )
        }
    }

    func ingest(
        _ incoming: PasteboardCapture,
        preferredItemID: UUID? = nil,
        rewritesText: Bool = true,
        popsLookalikePicture: Bool = true,
        checksLookalikePicture: Bool = true,
        bumpsExistingDuplicate: Bool = true,
        keepsSameText: Bool = false,
        collectionID: UUID? = nil,
        assignCollectionOnlyIfUnfiled: Bool = false,
        knownNSFW: Bool? = nil,
        screensExplicitLinks: Bool = true
    ) async throws {
        let options = IngestOptions(
            rewritesText: rewritesText,
            popsLookalikePicture: popsLookalikePicture,
            checksLookalikePicture: checksLookalikePicture,
            bumpsExistingDuplicate: bumpsExistingDuplicate,
            keepsSameText: keepsSameText,
            assignCollectionOnlyIfUnfiled: assignCollectionOnlyIfUnfiled,
            knownNSFW: knownNSFW,
            screensExplicitLinks: screensExplicitLinks,
            recordsLocalCapture: true,
            commit: true
        )
        _ = try await insert(incoming, preferredItemID: preferredItemID, collectionID: collectionID, options: options)
    }
}

extension StorageService {
    struct InsertedClip {
        let item: ClipboardItem
        let finish: () -> Void
    }

    func applyMetadata(
        _ item: ClipboardItem,
        _ readings: PictureFingerprint.Readings,
        _ judgedLater: Bool,
        _ hasSensitivity: Bool,
        _ text: String,
        _ localURLTitle: String? = nil
    ) {
        if readings.describesPicture { item.updateMetadata(readings.store) }
        if item.type == .url, !judgedLater, !hasSensitivity, !item.isAlwaysCovered, !item.isNSFW,
           let localURLTitle,
           SensitiveContentDetector.detectAnywhere(in: localURLTitle) == nil
        {
            item.updateMetadata { metadata in
                if metadata.ogTitle == nil { metadata.ogTitle = localURLTitle }
            }
        }
        guard item.type == .text, !judgedLater, !hasSensitivity, !item.isAlwaysCovered,
              let hint = CardEntityHintExtractor.extract(from: text) else { return }
        item.updateMetadata { $0.entityHint = hint }
    }
}
