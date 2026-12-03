// SPDX-License-Identifier: MIT
import Foundation

/// What the app keeps ready for AutoFill's text insertion and the keyboard (ADRs 0051, 0061, 0062), sealed in the app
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
    /// Each listed app's icon once, by bundle ID (ADR 0074): a PNG of at most `SourceAppIcons.maxIconBytes`.
    public let appIcons: [String: Data]
    /// What the keyboard does with a copy made while it is open (ADR 0104); off in a set written before it.
    public let capture: KeyboardCaptureSettings

    public init(
        createdAt: Date, entries: [QuickInsertEntry], collections: [QuickInsertCollection] = [],
        returnsAfterInsert: Bool = true, accent: WidgetSnapshot.Theme = .brand,
        keyboardSize: KeyboardSize = .medium,
        keyboardEnabled: Bool = true, autoFillEnabled: Bool = true,
        isLocked: Bool = false, expiresAt: Date? = nil, appIcons: [String: Data] = [:],
        capture: KeyboardCaptureSettings = .off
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
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        entries = try container.decode([QuickInsertEntry].self, forKey: .entries)
        collections = try container.decodeIfPresent([QuickInsertCollection].self, forKey: .collections) ?? []
        returnsAfterInsert = try container.decodeIfPresent(Bool.self, forKey: .returnsAfterInsert) ?? true
        accent = try container.decodeIfPresent(WidgetSnapshot.Theme.self, forKey: .accent) ?? .brand
        keyboardSize = try container.decodeIfPresent(KeyboardSize.self, forKey: .keyboardSize) ?? .medium
        keyboardEnabled = try container.decodeIfPresent(Bool.self, forKey: .keyboardEnabled) ?? true
        autoFillEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoFillEnabled) ?? true
        isLocked = try container.decodeIfPresent(Bool.self, forKey: .isLocked) ?? false
        expiresAt = try container.decodeIfPresent(Date.self, forKey: .expiresAt)
        appIcons = try container.decodeIfPresent([String: Data].self, forKey: .appIcons) ?? [:]
        capture = try container.decodeIfPresent(KeyboardCaptureSettings.self, forKey: .capture) ?? .off
    }

    public func withExpiresAt(_ expiresAt: Date?) -> QuickInsertSet {
        QuickInsertSet(
            createdAt: createdAt, entries: entries, collections: collections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt, appIcons: appIcons, capture: capture
        )
    }

    public func withCapture(_ capture: KeyboardCaptureSettings) -> QuickInsertSet {
        QuickInsertSet(
            createdAt: createdAt, entries: entries, collections: collections,
            returnsAfterInsert: returnsAfterInsert, accent: accent, keyboardSize: keyboardSize,
            keyboardEnabled: keyboardEnabled, autoFillEnabled: autoFillEnabled,
            isLocked: isLocked, expiresAt: expiresAt, appIcons: appIcons, capture: capture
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
            capture: capture
        )
    }

    public static let empty = empty()

    public static func empty(
        accent: WidgetSnapshot.Theme = .brand,
        keyboardSize: KeyboardSize = .medium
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
        keyboardSize: KeyboardSize = .medium,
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
