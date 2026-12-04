// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation

enum MarketingSourceApp: String, CaseIterable {
    case browser, notes, messages, design, editor, terminal, files, preview

    var bundleID: String {
        source.id
    }

    var record: SourceAppRecord {
        SourceAppRecord(
            bundleID: bundleID, displayName: source.name, iconData: Data(), dominantColorHex: source.color
        )
    }

    private var source: (id: String, name: String, color: String) {
        switch self {
        case .browser: ("com.apple.Safari", "Safari", "#367DB2")
        case .notes: ("com.apple.Notes", "Notes", "#A57832")
        case .messages: ("com.apple.MobileSMS", "Messages", "#348451")
        case .design: ("com.apple.ColorSyncUtility", "ColorSync Utility", "#985CB2")
        case .editor: ("com.apple.dt.Xcode", "Xcode", "#426BB3")
        case .terminal: ("com.apple.Terminal", "Terminal", "#377F79")
        case .files: ("com.apple.finder", "Finder", "#6577A2")
        case .preview: ("com.apple.Preview", "Preview", "#B46943")
        }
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
