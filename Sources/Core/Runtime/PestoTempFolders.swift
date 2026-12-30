// SPDX-License-Identifier: MIT
import Foundation
import os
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

    private static let inUse = Mutex(Set<String>())
    private static let dragFoldersByItem = Mutex<[UUID: Set<URL>]>([:])
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "TempFolders")

    public static func trackDragFolder(_ folder: URL, forItemID itemID: UUID) {
        dragFoldersByItem.withLock { _ = $0[itemID, default: []].insert(folder) }
    }

    public static func untrackDragFolder(_ folder: URL, forItemID itemID: UUID) {
        dragFoldersByItem.withLock { map in
            map[itemID]?.remove(folder)
            if map[itemID]?.isEmpty == true { map.removeValue(forKey: itemID) }
        }
    }

    public static func sweepDragFolders(forItemIDs itemIDs: [UUID]) {
        guard !itemIDs.isEmpty else { return }
        let folders: [URL] = dragFoldersByItem.withLock { map in
            var found: [URL] = []
            for id in itemIDs {
                if let set = map.removeValue(forKey: id) { found.append(contentsOf: set) }
            }
            return found
        }
        for folder in folders {
            remove(folder)
        }
    }

    public static func sweepAllDragFolders(in directory: URL? = nil) {
        guard directory != nil || LaunchMode.current == .normal else { return }
        let target = directory ?? FileManager.default.temporaryDirectory
        dragFoldersByItem.withLock { $0.removeAll() }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: target.path)) ?? []
        for name in names where name.hasPrefix(dragPrefix) {
            remove(target.appendingPathComponent(name))
        }
    }

    /// An import's copy of a library is not swept while it is being read. `remove` lets go of it.
    public static func hold(_ folder: URL) {
        inUse.withLock { _ = $0.insert(folder.lastPathComponent) }
    }

    /// Removes a folder of Pesto's own. A copy takes the *Locked* mark and the access list of the file it was made
    /// from, and either would keep another app's whole history in the temp folder.
    public static func remove(_ folder: URL, fileManager: FileManager = .default) {
        _ = inUse.withLock { $0.remove(folder.lastPathComponent) }
        guard fileManager.fileExists(atPath: folder.path) else { return }
        #if os(macOS)
        let inside = fileManager.enumerator(at: folder, includingPropertiesForKeys: nil)?.allObjects as? [URL] ?? []
        for url in [folder] + inside {
            allowRemoval(of: url)
        }
        #endif
        do {
            try fileManager.removeItem(at: folder)
        } catch {
            let code = (error as NSError).code
            logger.error("A temporary folder could not be removed: \(code, privacy: .public)")
        }
    }

    #if os(macOS)
    private static func allowRemoval(of url: URL) {
        if let empty = acl_init(0) {
            acl_set_link_np(url.path, ACL_TYPE_EXTENDED, empty)
            acl_free(UnsafeMutableRawPointer(empty))
        }
        lchflags(url.path, 0)
    }
    #endif

    /// Removes stale Pesto temp folders and exported `.ics` event files in `directory`, and leaves the copies an import
    /// is reading unless `includeImportFolders` says otherwise.
    public static func sweep(
        in directory: URL = FileManager.default.temporaryDirectory,
        includeImportFolders: Bool? = nil
    ) {
        let prefixes = includeImportFolders == false ? alwaysSweepPrefixes : allPrefixes
        let held = includeImportFolders == true ? [] : inUse.withLock { $0 }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        for name in names where matches(name, prefixes: prefixes) && !held.contains(name) {
            remove(directory.appendingPathComponent(name))
        }
    }

    private static func matches(_ name: String, prefixes: [String]) -> Bool {
        if prefixes.contains(where: { name.hasPrefix($0) }) { return true }
        return name.hasPrefix(eventFilePrefix) && name.hasSuffix(eventFileSuffix)
    }
}
