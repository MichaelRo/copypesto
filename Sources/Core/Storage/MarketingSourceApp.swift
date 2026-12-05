// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation

enum MarketingSourceApp: String, CaseIterable {
    case browser, notes, messages, design, editor, terminal, files, preview

    var bundleID: String {
        record.bundleID
    }

    var record: SourceAppRecord {
        switch self {
        case .browser: Self.record("com.apple.Safari", "Safari", "#367DB2")
        case .notes: Self.record("com.apple.Notes", "Notes", "#A57832")
        case .messages: Self.record("com.apple.MobileSMS", "Messages", "#348451")
        case .design: Self.record("com.apple.ColorSyncUtility", "ColorSync Utility", "#985CB2")
        case .editor: Self.record("com.apple.dt.Xcode", "Xcode", "#426BB3")
        case .terminal: Self.record("com.apple.Terminal", "Terminal", "#377F79")
        case .files: Self.record("com.apple.finder", "Finder", "#6577A2")
        case .preview: Self.record("com.apple.Preview", "Preview", "#B46943")
        }
    }

    private static func record(_ id: String, _ name: String, _ color: String) -> SourceAppRecord {
        SourceAppRecord(bundleID: id, displayName: name, iconData: Data(), dominantColorHex: color)
    }
}

public extension MarketingSeed {
    static let sourceApps = MarketingSourceApp.allCases.map(\.record)

    struct SourceResolver: SourceAppResolving {
        private let records = Dictionary(uniqueKeysWithValues: MarketingSeed.sourceApps.map { ($0.bundleID, $0) })
        public init() {}
        public func resolve(bundleID: String) async -> SourceAppRecord {
            if let record = records[bundleID] { return record }
            return await UnknownSourceApps().resolve(bundleID: bundleID)
        }
    }
}
#endif
