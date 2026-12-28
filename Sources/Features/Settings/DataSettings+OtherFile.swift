// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The file the person chose in Other File…, read and waiting for its columns to be mapped.
struct OtherFileChoice: Identifiable {
    let id = UUID()
    let name: String
    let file: GenericFile
}

extension DataSettings {
    /// A file of clips from an app Pesto has no reader for: Touch ID, a file panel, a bounded read off the main thread,
    /// then the sheet that maps its columns (ADR 0011).
    func importOtherFile() {
        guard !appState.isHistoryLockedNow() else {
            return flash(.importPaste, "Unlock your history first.")
        }
        guard let epoch = beginChoosing() else { return }
        Task {
            defer { appState.libraryImport.endPreparation() }
            guard !appState.isHistoryLockedNow(),
                  await ProtectedAction.permitted(reason: "Import clips from a file") else
            {
                return flash(.importPaste, "Not imported.")
            }
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else { return }
            let name: String
            let file: GenericFile
            do {
                if ImportFixture.requested == "otherfile" {
                    name = ImportFixture.otherFileName
                    let fixtureData = ImportFixture.otherFileCSV
                    let fileExtension = (name as NSString).pathExtension
                    file = try await Task.detached {
                        try GenericFileReader.read(fixtureData, fileExtension: fileExtension)
                    }.value
                } else {
                    let panel = NSOpenPanel()
                    panel.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .json, .plainText]
                    panel.message = "Choose a CSV, JSON or text file of clips. Pesto reads a copy and never changes it."
                    panel.allowsMultipleSelection = false
                    guard panel.runModal() == .OK, let url = panel.url else { return }
                    guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else { return }
                    name = url.lastPathComponent
                    file = try await Task.detached(priority: .userInitiated) {
                        try GenericFileReader.read(contentsOf: url)
                    }.value
                }
            } catch GenericFileReader.ReadError.tooLarge {
                return flash(.importPaste, "That file is too large to import.", seconds: 5)
            } catch GenericFileReader.ReadError.notRecognized {
                return flash(.importPaste, "That does not look like a CSV, JSON or text file of clips.", seconds: 5)
            } catch {
                return flash(.importPaste, "Couldn’t read that file. Choose another one.", seconds: 5)
            }
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else { return }
            guard file.format == .text || !file.rows.isEmpty else {
                return flash(.importPaste, "No clips found in that file.", seconds: 5)
            }
            otherFile = OtherFileChoice(name: name, file: file)
        }
    }
}
