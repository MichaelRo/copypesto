// SPDX-License-Identifier: MIT
import Foundation

/// Persists the chosen `KeyboardSize` in the shared app group so `PestoKeyboard` and `KeyboardSettingsView` stay in
/// sync without waiting for the host app to rewrite the quick-insert set.
public struct KeyboardSizeStore: Sendable {
    public struct Record: Codable, Equatable, Sendable {
        public let size: KeyboardSize
        public let updatedAt: Date
        /// Non-sensitive UI theme chrome so `PestoKeyboard` can paint Frame 0 on the right ground (ADR 0022).
        public let theme: WidgetSnapshot.Theme?

        public init(size: KeyboardSize, updatedAt: Date = .now, theme: WidgetSnapshot.Theme? = nil) {
            self.size = size
            self.updatedAt = updatedAt
            self.theme = theme
        }

        public init(from decoder: any Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            size = try container.decode(KeyboardSize.self, forKey: .size)
            updatedAt = try container.decode(Date.self, forKey: .updatedAt)
            theme = try container.decodeIfPresent(WidgetSnapshot.Theme.self, forKey: .theme)
        }
    }

    public static let fileName = "keyboard-size.json"

    public let root: URL

    public init(root: URL) {
        self.root = root
    }

    public static var current: KeyboardSizeStore? {
        guard LaunchMode.current != .hostedTests else { return nil }
        return AppPaths.sharedGroupDirectory.map(Self.init(root:))
    }

    public var url: URL {
        root.appendingPathComponent(Self.fileName)
    }

    public func load() -> Record? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Record.self, from: data)
    }

    public func save(_ size: KeyboardSize, theme: WidgetSnapshot.Theme? = nil, at date: Date = .now) throws {
        let resolvedTheme = theme ?? load()?.theme
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Record(size: size, updatedAt: date, theme: resolvedTheme))
        try PrivateFile.write(data, to: url)
    }

    /// Updates only the persisted theme chrome, preserving existing `size` and `updatedAt` so size reconciliation stays
    /// exact. No-ops when the stored theme already matches.
    public func saveTheme(
        _ theme: WidgetSnapshot.Theme,
        fallbackSize: KeyboardSize = .system,
        at date: Date = .now
    ) throws {
        let existing = load()
        if existing?.theme == theme { return }
        let size = existing?.size ?? fallbackSize
        let updatedAt = existing?.updatedAt ?? date
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Record(size: size, updatedAt: updatedAt, theme: theme))
        try PrivateFile.write(data, to: url)
    }
}
