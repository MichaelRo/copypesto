// SPDX-License-Identifier: MIT
import Foundation

/// Where this Mac's sync folder is: the one the person chose, else one in iCloud Drive, else none. Without iCloud Drive
/// a folder on this Mac alone would reach no other device and still read as "Up to date", so none is made (ADR 0017).
public enum SyncFolderLocation: Equatable, Sendable {
    case folder(URL)
    case notChosen

    public static let folderName = "Pesto Sync"

    public static func resolve(savedPath: String, iCloudDrive: URL?) -> SyncFolderLocation {
        if !savedPath.isEmpty { return .folder(URL(fileURLWithPath: savedPath, isDirectory: true)) }
        guard let iCloudDrive else { return .notChosen }
        return .folder(iCloudDrive.appendingPathComponent(folderName, isDirectory: true))
    }

    /// Formats a sync folder as "Parent › Folder", replacing internal system container names (such as
    /// `"File Provider Storage"` or `"com~apple~CloudDocs"`) with plain user-facing labels.
    public static func displayName(for url: URL, parentDisplayName: String? = nil) -> String {
        let leaf = url.lastPathComponent
        let parentURL = url.deletingLastPathComponent()
        let rawParent = (parentDisplayName ?? parentURL.lastPathComponent)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let pathComponents = url.pathComponents
        if rawParent == "com~apple~CloudDocs" {
            return ["iCloud Drive", leaf].joined(separator: " \u{203A} ")
        }
        if rawParent.isEmpty
            || rawParent == "/"
            || rawParent == "File Provider Storage"
            || UUID(uuidString: rawParent) != nil
        {
            if pathComponents.contains("com~apple~CloudDocs") {
                return ["iCloud Drive", leaf].joined(separator: " \u{203A} ")
            }
            return leaf
        }
        return [rawParent, leaf].joined(separator: " \u{203A} ")
    }
}
