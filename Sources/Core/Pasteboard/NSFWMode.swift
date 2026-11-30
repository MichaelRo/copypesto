// SPDX-License-Identifier: MIT
import Foundation

public enum NSFWMode: String, CaseIterable, Sendable {
    case blur
    case hide
    case show

    public static let defaultsKey = Setting.nsfwMode.name
    private static let legacyKey = "nsfwFilterEnabled"

    public var detectsContent: Bool {
        self != .show
    }

    public var blursCards: Bool {
        self != .show
    }

    public var hidesFromGrid: Bool {
        self == .hide
    }

    public static func current(from store: UserDefaults = AppDefaults.store) -> NSFWMode {
        Selection.current(from: store).displayMode
    }

    public enum Selection: String, CaseIterable, Sendable {
        case show
        case blur
        case hide
        case strict

        public init(displayModeRaw: String, strict: Bool) {
            self = strict ? .strict : Self(rawValue: displayModeRaw).flatMap {
                $0 == .strict ? nil : $0
            } ?? .blur
        }

        public static func current(from store: UserDefaults = AppDefaults.store) -> Self {
            Self(
                displayModeRaw: store.value(for: Setting.nsfwMode),
                strict: store.value(for: Setting.skipSensitiveMedia)
            )
        }

        public var storedDisplayMode: NSFWMode? {
            NSFWMode(rawValue: rawValue)
        }

        public var displayMode: NSFWMode {
            storedDisplayMode ?? .hide
        }

        public func hidesSensitive(allowHidden: Bool) -> Bool {
            self == .strict || (displayMode.hidesFromGrid && !allowHidden)
        }

        public func allowsLinkPreview(url: String, isFlagged: Bool) -> Bool {
            self != .strict || (!isFlagged && !NSFWURLDetector.isExplicit(urlString: url))
        }
    }

    /// The old on/off switch meant "hide flagged items"; only an explicit off maps to show.
    public static func migrateLegacySetting(in store: UserDefaults = AppDefaults.store) {
        guard store.string(forKey: defaultsKey) == nil, let legacy = store.object(forKey: legacyKey) as? Bool else {
            return
        }
        store.set((legacy ? NSFWMode.blur : .show).rawValue, forKey: defaultsKey)
    }
}
