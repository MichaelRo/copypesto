// SPDX-License-Identifier: MIT
import Foundation

/// Whether iCloud carries a folder, so Settings names iCloud only when it does: iCloud Drive, another app's place
/// there, or a Desktop or Documents folder that iCloud keeps in step.
public enum ICloudFolder {
    public static func holds(_ folder: URL) -> Bool {
        if folder.path.contains("/Library/Mobile Documents/") { return true }
        return (try? folder.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem == true
    }
}
