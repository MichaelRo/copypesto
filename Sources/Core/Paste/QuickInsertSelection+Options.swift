// SPDX-License-Identifier: MIT
import Foundation

public extension QuickInsertSelection {
    /// Which collections the quick-insert set carries (ADR 0022).
    enum CollectionMode: Equatable, Sendable {
        case all
        case custom([UUID])
    }

    /// What the person chose in iOS Settings for the keyboard and AutoFill (ADR 0022).
    struct Options: Equatable, Sendable {
        public var collectionMode: CollectionMode
        public var hiddenCollectionIDs: Set<UUID>
        /// Collections locked on this device (ADR 0003): neither their chips nor their clips are carried.
        public var lockedCollectionIDs: Set<UUID>
        public var returnsAfterInsert: Bool
        public var keyboardSize: KeyboardSize
        public var accent: WidgetSnapshot.Theme
        public var keyboardEnabled: Bool
        public var autoFillEnabled: Bool
        public var rememberFillIns: Bool
        /// What the keyboard does with a copy made while it is open (ADR 0022); off unless the keyboard is on.
        public var capture: KeyboardCaptureSettings
        /// Pesto's Apple Intelligence switch, carried for the keyboard's Ask (ADR 0022).
        public var asksWithModel: Bool
        /// Mirrors `Setting.screenSharingPrivacy` so the keyboard hides during screen capture only when enabled.
        public var hidesWhileCaptured: Bool

        public var collectionIDs: [UUID] {
            if case let .custom(ids) = collectionMode { return ids }
            return []
        }

        public init(
            collectionIDs: [UUID] = [],
            collectionMode: CollectionMode? = nil,
            hiddenCollectionIDs: Set<UUID> = [],
            lockedCollectionIDs: Set<UUID> = [],
            returnsAfterInsert: Bool = true,
            keyboardSize: KeyboardSize = .system,
            accent: WidgetSnapshot.Theme = .brand,
            keyboardEnabled: Bool = true,
            autoFillEnabled: Bool = true,
            rememberFillIns: Bool = true,
            capture: KeyboardCaptureSettings = .off,
            asksWithModel: Bool = false,
            hidesWhileCaptured: Bool = false
        ) {
            self.collectionMode = collectionMode ?? .custom(collectionIDs)
            self.hiddenCollectionIDs = hiddenCollectionIDs
            self.lockedCollectionIDs = lockedCollectionIDs
            self.returnsAfterInsert = returnsAfterInsert
            self.keyboardSize = keyboardSize
            self.accent = accent
            self.keyboardEnabled = keyboardEnabled
            self.autoFillEnabled = autoFillEnabled
            self.rememberFillIns = rememberFillIns
            self.capture = capture
            self.asksWithModel = asksWithModel
            self.hidesWhileCaptured = hidesWhileCaptured
        }

        /// As the settings hold them: `Setting.keyboardCollections` is `*` for all eligible collections, or ids
        /// joined by commas; one that does not read as an id, or a repeat, is dropped.
        public init(
            storedCollections: String,
            hiddenCollectionIDs: Set<UUID> = [],
            lockedCollectionIDs: Set<UUID> = [],
            returnsAfterInsert: Bool,
            keyboardSize: KeyboardSize = .system,
            accent: WidgetSnapshot.Theme = .brand,
            keyboardEnabled: Bool = true,
            autoFillEnabled: Bool = true,
            rememberFillIns: Bool = true,
            capture: KeyboardCaptureSettings = .off,
            asksWithModel: Bool = false,
            hidesWhileCaptured: Bool = false
        ) {
            let trimmed = storedCollections.trimmingCharacters(in: .whitespacesAndNewlines)
            var seen: Set<UUID> = []
            let mode: CollectionMode = trimmed == QuickInsertPolicy.allCollectionsToken ? .all : .custom(
                trimmed.split(separator: ",").compactMap {
                    UUID(uuidString: String($0).trimmingCharacters(in: .whitespacesAndNewlines))
                }.filter { seen.insert($0).inserted }
            )
            self.init(
                collectionMode: mode, hiddenCollectionIDs: hiddenCollectionIDs,
                lockedCollectionIDs: lockedCollectionIDs, returnsAfterInsert: returnsAfterInsert,
                keyboardSize: keyboardSize, accent: accent, keyboardEnabled: keyboardEnabled,
                autoFillEnabled: autoFillEnabled, rememberFillIns: rememberFillIns, capture: capture,
                asksWithModel: asksWithModel, hidesWhileCaptured: hidesWhileCaptured
            )
        }

        /// The keyboard saves nothing while it is turned off.
        public var keyboardCapture: KeyboardCaptureSettings {
            keyboardEnabled ? capture : .off
        }

        public static func stored(_ ids: [UUID]) -> String {
            ids.map(\.uuidString).joined(separator: ",")
        }

        /// Resolves eligible collections in display order, filtering out the auto-created `Snippets` smart collection,
        /// mobile-hidden collections, and bounding to `QuickInsertPolicy.maxCollections`.
        public func resolvedCollections(from boards: [Pinboard]) -> [Pinboard] {
            let eligible: [Pinboard] = switch collectionMode {
            case .all:
                boards
                    .sorted { $0.sortOrder < $1.sortOrder }
                    .filter {
                        !$0.isSnippetsSmartCollection && !hiddenCollectionIDs.contains($0.id)
                            && !lockedCollectionIDs.contains($0.id)
                    }
            case let .custom(ids):
                ids.compactMap { id in
                    boards.first {
                        $0.id == id && !hiddenCollectionIDs.contains($0.id) && !lockedCollectionIDs.contains($0.id)
                    }
                }
            }
            return Array(eligible.prefix(QuickInsertPolicy.maxCollections))
        }
    }
}
