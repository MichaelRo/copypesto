// SPDX-License-Identifier: MIT
import AppKit

/// Asks for the folder the sync files go to.
@MainActor
enum SyncFolderPanel {
    static func choose(near folder: URL? = nil) -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.directoryURL = folder
        panel.prompt = String(localized: "Choose")
        panel.message = String(localized: "Choose the folder for the sync files")
        return panel.runModal() == .OK ? panel.url : nil
    }
}
