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

    public static func isInICloudDrive(_ folder: URL) -> Bool {
        folder.path.contains("/Library/Mobile Documents/")
    }
}
