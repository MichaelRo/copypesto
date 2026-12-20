// SPDX-License-Identifier: MIT
import Foundation
import Synchronization

/// Shared inventory and sweep of temporary files and folders Pesto writes into `$TMPDIR`.
///
/// Every `pesto-…-` temp folder prefix created by production code lives in `allPrefixes` so crash leftovers
/// (including interrupted clipboard-app imports) are cleaned up on launch and when history is locked or cleared.
public enum PestoTempFolders {
    public static let quickLookPrefix = "pesto-ql-"
    public static let dragPrefix = "pesto-drag-"
    public static let importPrefix = "pesto-import-"
    public static let pasteImportPrefix = "pesto-paste-"
    public static let eventFilePrefix = "Pesto event "
    public static let eventFileSuffix = ".ics"

    /// Prefixes that are safe to remove at any time (Quick Look previews, Finder drags).
    public static let alwaysSweepPrefixes: [String] = [quickLookPrefix, dragPrefix]
    /// Prefixes created while importing another clipboard app's database; removed at launch or when idle.
    public static let importPrefixes: [String] = [importPrefix, pasteImportPrefix]
    /// Every temp folder prefix owned by Pesto's production paths (checked by regression scan tests).
    public static let allPrefixes: [String] = alwaysSweepPrefixes + importPrefixes

    private static let activeImports = Mutex(0)

    public static var hasActiveImports: Bool {
        activeImports.withLock { $0 > 0 }
    }

    public static func withActiveImport<T>(_ body: () throws -> T) rethrows -> T {
        activeImports.withLock { $0 += 1 }
        defer { activeImports.withLock { $0 -= 1 } }
        return try body()
    }

    /// Removes stale Pesto temp folders and exported `.ics` event files in `directory`.
    /// When `includeImportFolders` is `nil`, import folders are removed whenever no import is currently active.
    public static func sweep(
        in directory: URL = FileManager.default.temporaryDirectory,
        includeImportFolders: Bool? = nil
    ) {
        let sweepImports = includeImportFolders ?? !hasActiveImports
        let prefixes = sweepImports ? allPrefixes : alwaysSweepPrefixes
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where matches(name, prefixes: prefixes) {
            try? FileManager.default.removeItem(at: directory.appendingPathComponent(name))
        }
    }

    private static func matches(_ name: String, prefixes: [String]) -> Bool {
        if prefixes.contains(where: { name.hasPrefix($0) }) { return true }
        return name.hasPrefix(eventFilePrefix) && name.hasSuffix(eventFileSuffix)
    }
}
