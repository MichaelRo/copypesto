// SPDX-License-Identifier: MIT
import Foundation

/// What the app keeps ready for AutoFill's text insertion and the keyboard (ADR 0022), sealed in the app
/// group. A set written before collections opens with none and the keyboard returning after an insert.
public struct QuickInsertSet: Codable, Equatable, Sendable {
    public let createdAt: Date
    public let entries: [QuickInsertEntry]
    public let collections: [QuickInsertCollection]
    /// The person's choice for the keyboard: after a tap inserts a clip, move to their own keyboard (a long press does
    /// the other).
    public let returnsAfterInsert: Bool
    public let accent: WidgetSnapshot.Theme
    public let keyboardSize: KeyboardSize
    public let keyboardEnabled: Bool
    public let autoFillEnabled: Bool
    public let isLocked: Bool
    public let expiresAt: Date?
    /// Each listed app's icon once, by bundle ID (ADR 0022): a PNG of at most `SourceAppIcons.maxIconBytes`.
    public let appIcons: [String: Data]
    /// What the keyboard does with a copy made while it is open (ADR 0022); off in a set written before it.
    public let capture: KeyboardCaptureSettings
    /// Pesto's Apple Intelligence switch, which the keyboard cannot read itself: Ask may use the on-device model only
    /// while it is on (ADR 0022). A set written before it decodes as off, so Ask uses the rules.
    public let asksWithModel: Bool
    /// Mirrors `Setting.screenSharingPrivacy` (default `false`): the keyboard blurs and hides its shelf while the
    /// scene is being captured/recorded only when the person turned screen-sharing privacy on.
    public let hidesWhileCaptured: Bool

    public init(
        createdAt: Date, entries: [QuickInsertEntry], collections: [QuickInsertCollection] = [],
        returnsAfterInsert: Bool = true, accent: WidgetSnapshot.Theme = .brand,
        keyboardSize: KeyboardSize = .system,
        keyboardEnabled: Bool = true, autoFillEnabled: Bool = true,
        isLocked: Bool = false, expiresAt: Date? = nil, appIcons: [String: Data] = [:],
        capture: KeyboardCaptureSettings = .off, asksWithModel: Bool = false,
        hidesWhileCaptured: Bool = false
    ) {
        self.createdAt = createdAt
        self.entries = entries
        self.collections = collections
        self.returnsAfterInsert = returnsAfterInsert
        self.accent = accent
        self.keyboardSize = keyboardSize
        self.keyboardEnabled = keyboardEnabled
        self.autoFillEnabled = autoFillEnabled
        self.isLocked = isLocked
        self.expiresAt = expiresAt
        self.appIcons = appIcons
        self.capture = capture
        self.asksWithModel = asksWithModel
        self.hidesWhileCaptured = hidesWhileCaptured
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        entries = try container.decode([QuickInsertEntry].self, forKey: .entries)
        collections = try container.decodeIfPresent([QuickInsertCollection].self, forKey: .collections) ?? []
        returnsAfterInsert = try container.decodeIfPresent(Bool.self, forKey: .returnsAfterInsert) ?? true
        accent = try container.decodeIfPresent(WidgetSnapshot.Theme.self, forKey: .accent) ?? .brand
        keyboardSize = try container.decodeIfPresent(KeyboardSize.self, forKey: .keyboardSize) ?? .system
        keyboardEnabled = try container.decodeIfPresent(Bool.self, forKey: .keyboardEnabled) ?? true
        autoFillEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoFillEnabled) ?? true
        isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        expiresAt = try container.decodeIfPresent(Date.self, forKey: .expiresAt)
        appIcons = try container.decodeIfPresent([String: Data].self, forKey: .appIcons) ?? [:]
        capture = try container.decodeIfPresent(KeyboardCaptureSettings.self, forKey: .capture) ?? .off
        asksWithModel = try container.decodeIfPresent(Bool.self, forKey: .asksWithModel) ?? false
        hidesWhileCaptured = try container.decodeIfPresent(Bool.self, forKey: .hidesWhileCaptured) ?? false
    }

    public func isLockedAt(_ now: Date) -> Bool {
        if isLocked { return true }
        guard let expiresAt else { return false }
        return now < createdAt || now >= expiresAt
    }

    public func withExpiresAt(_ expiresAt: Date?) -> QuickInsertSet {
        QuickInsertSet(
            createdAt: createdAt, entries: entries, collections: collections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt, appIcons: appIcons, capture: capture,
            asksWithModel: asksWithModel, hidesWhileCaptured: hidesWhileCaptured
        )
    }

    public func withCapture(_ capture: KeyboardCaptureSettings) -> QuickInsertSet {
        QuickInsertSet(
            createdAt: createdAt, entries: entries, collections: collections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt, appIcons: appIcons, capture: capture,
            asksWithModel: asksWithModel, hidesWhileCaptured: hidesWhileCaptured
        )
    }

    /// Removes the given clip IDs immediately without rescanning the store, pruning any collection entries referencing
    /// them so deleted or expired clips vanish on disk before the background rebuild finishes.
    public func removing(entryIDs: Set<UUID>) -> QuickInsertSet {
        guard !entryIDs.isEmpty else { return self }
        let keptEntries = entries.filter { !entryIDs.contains($0.id) }
        let keptCollections = collections.compactMap { collection -> QuickInsertCollection? in
            let remaining = collection.entryIDs.filter { !entryIDs.contains($0) }
            guard !remaining.isEmpty else { return nil }
            return QuickInsertCollection(
                id: collection.id, name: collection.name, symbolName: collection.symbolName,
                color: collection.color, entryIDs: remaining
            )
        }
        return QuickInsertSet(
            createdAt: createdAt, entries: keptEntries, collections: keptCollections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt, appIcons: appIcons, capture: capture,
            asksWithModel: asksWithModel, hidesWhileCaptured: hidesWhileCaptured
        )
    }

    /// Removes a newly locked collection and every clip carried for it immediately, before the full rebuild runs.
    public func removing(collectionID: UUID) -> QuickInsertSet {
        let droppedIDs = Set(collections.first { $0.id == collectionID }?.entryIDs ?? [])
        let keptCollections = collections.filter { $0.id != collectionID }
        let keptEntries = entries.filter { !droppedIDs.contains($0.id) }
        return QuickInsertSet(
            createdAt: createdAt, entries: keptEntries, collections: keptCollections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt, appIcons: appIcons, capture: capture,
            asksWithModel: asksWithModel, hidesWhileCaptured: hidesWhileCaptured
        )
    }

    /// The same set with the icons of the apps it lists, as `icon` gives them (read where the app's icons live: the
    /// iPhone's catalog of apps the Macs named).
    public func attachingAppIcons(_ icon: (String) -> Data?) -> QuickInsertSet {
        QuickInsertSet(
            createdAt: createdAt, entries: entries, collections: collections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt,
            // Text first: AutoFill shows no pictures, so their apps must not take an icon a card it shows needs.
            appIcons: SourceAppIcons.collect(
                for: (entries.filter { $0.kind != .image } + entries.filter { $0.kind == .image })
                    .map(\.sourceBundleID),
                maxApps: QuickInsertPolicy.maxAppIcons,
                maxBytes: QuickInsertPolicy.maxAppIconBytes, icon: icon
            ),
            capture: capture, asksWithModel: asksWithModel, hidesWhileCaptured: hidesWhileCaptured
        )
    }

    public static let empty = empty()

    public static func empty(
        accent: WidgetSnapshot.Theme = .brand,
        keyboardSize: KeyboardSize = .system
    )
    -> QuickInsertSet {
        QuickInsertSet(
            createdAt: Date(timeIntervalSince1970: 0),
            entries: [],
            accent: accent,
            keyboardSize: keyboardSize
        )
    }

    public static func locked(
        accent: WidgetSnapshot.Theme = .brand,
        keyboardSize: KeyboardSize = .system,
        keyboardEnabled: Bool = true,
        autoFillEnabled: Bool = true
    )
    -> QuickInsertSet {
        QuickInsertSet(
            createdAt: Date(timeIntervalSince1970: 0),
            entries: [],
            accent: accent,
            keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled,
            autoFillEnabled: autoFillEnabled,
            isLocked: true
        )
    }
}
