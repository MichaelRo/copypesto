// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

extension DataSettings {
    /// Touch ID, a file panel, then a read-only copy of the library that is planned from each clip's size and date
    /// alone, so a library of any size opens the sheet quickly and holds nothing (ADR 0011).
    func importFromPaste() {
        guard !appState.isHistoryLockedNow() else {
            return flash(.importPaste, "Unlock your history first.")
        }
        guard let epoch = beginChoosing() else { return }
        Task {
            defer { appState.libraryImport.endPreparation() }
            guard !appState.isHistoryLockedNow(),
                  await ProtectedAction.permitted(reason: "Import clips from Paste") else
            {
                return flash(.importPaste, "Not imported.")
            }
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else { return }
            if let preview = ImportFixture.preview(forApp: "Paste", in: ImportFixture.requested) {
                return importPreview = preview
            }
            let panel = NSOpenPanel()
            let detected = PasteLibraryReader.existingDatabaseURL()
            panel.directoryURL = detected?.deletingLastPathComponent() ?? PasteLibraryReader.defaultLocation
            panel.message = "Choose db.sqlite (Paste.db in older versions) in Paste\u{2019}s folder. "
                + "Pesto reads a copy and never changes it."
            panel.allowsMultipleSelection = false
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else { return }
            await readPasteSnapshot(at: url, epoch: epoch)
        }
    }

    private func readPasteSnapshot(at url: URL, epoch: UInt64) async {
        flash(.importPaste, "Reading\u{2026}", seconds: 3600)
        do {
            let snapshot = try await Task.detached { try PasteLibrarySnapshot.open(databaseAt: url) }.value
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else {
                await snapshot.discard()
                messages[.importPaste] = nil
                return
            }
            let existing = try await existingClips()
            let plan = try await snapshot.plan(
                retention: RetentionPolicy.fromDefaults(AppDefaults.store), existing: existing
            )
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else {
                await snapshot.discard()
                messages[.importPaste] = nil
                return
            }
            guard plan.libraryClips > 0 else {
                await snapshot.discard()
                return flash(.importPaste, "No clips found in that file.")
            }
            messages[.importPaste] = nil
            importPreview = ImportPreview(appName: "Paste", plan: plan, source: snapshot)
        } catch PasteLibraryReader.ReadError.notAPasteLibrary {
            flash(.importPaste, "That is not a Paste library.", seconds: 5)
        } catch PasteLibraryReader.ReadError.notEnoughSpace {
            flash(
                .importPaste,
                "There is not enough free space to read that library. Free some and try again.",
                seconds: 8
            )
        } catch {
            flash(.importPaste, "Couldn’t read that file. Choose another one.", seconds: 5)
        }
    }

    func importFromClipboardApp(_ app: ClipboardAppSource) {
        guard !appState.isHistoryLockedNow() else {
            return flash(.importPaste, "Unlock your history first.")
        }
        guard let epoch = beginChoosing() else { return }
        Task {
            defer { appState.libraryImport.endPreparation() }
            guard !appState.isHistoryLockedNow(),
                  await ProtectedAction.permitted(reason: "Import clips from \(app.name)") else
            {
                return flash(.importPaste, "Not imported.")
            }
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else { return }
            if let preview = ImportFixture.preview(forApp: app.name, in: ImportFixture.requested) {
                return importPreview = preview
            }
            let panel = NSOpenPanel()
            let library = app.defaultDatabaseURL
            panel.directoryURL = app.canChooseDirectories ? library : library.deletingLastPathComponent()
            panel.message = panelMessage(for: app)
            panel.allowsMultipleSelection = false
            panel.canChooseDirectories = app.canChooseDirectories
            panel.treatsFilePackagesAsDirectories = true
            guard panel.runModal() == .OK, let url = panel.url else { return }
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else { return }
            flash(.importPaste, "Reading\u{2026}", seconds: 3600)
            do {
                let found = try await Task.detached { try await app.read(databaseAt: url) }.value
                guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else {
                    messages[.importPaste] = nil
                    return
                }
                messages[.importPaste] = nil
                showPreview(of: found, from: app.name, expectedEpoch: epoch)
            } catch ClipboardAppLibraryReader.ReadError.needsUpdate {
                flash(
                    .importPaste,
                    "This is an older \(app.name)\u{2019}s library. Update \(app.name), open it once, and try again.",
                    seconds: 10
                )
            } catch ClipboardAppLibraryReader.ReadError.notRecognized {
                flash(.importPaste, "That is not a \(app.name) library.", seconds: 5)
            } catch ClipboardAppLibraryReader.ReadError.tooLarge {
                flash(.importPaste, "That file is too large to import.", seconds: 5)
            } catch {
                flash(.importPaste, "Couldn\u{2019}t read that file. Choose another one.", seconds: 5)
            }
        }
    }

    /// One import at a time, and the last one's result goes when a new one is chosen.
    func beginChoosing() -> UInt64? {
        guard importPreview == nil, otherFile == nil else { return nil }
        return appState.libraryImport.beginPreparation()
    }

    private func panelMessage(for app: ClipboardAppSource) -> String {
        let choose = app.canChooseDirectories
            ? "Choose \(app.name)\u{2019}s folder." : "Choose \(app.name)\u{2019}s library file."
        let quitFirst = app == .flycut ? " Quit Flycut first, so it saves its latest clips." : ""
        return choose + quitFirst + " Pesto reads a copy and never changes it."
    }

    /// The sheet for a library that was read whole. One with nothing to bring in still opens when the reader left
    /// clips out, so the person learns why.
    func showPreview(of library: ClipboardAppLibrary, from appName: String, expectedEpoch: UInt64? = nil) {
        guard !library.records.isEmpty || library.leftOut.total > 0 else {
            return flash(.importPaste, "No clips found in that file.", seconds: 5)
        }
        let capturedEpoch = expectedEpoch ?? appState.libraryImport.epoch
        Task {
            do {
                guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == capturedEpoch else { return }
                let preview = try await ImportPreview(
                    appName: appName, library: library,
                    retention: RetentionPolicy.fromDefaults(AppDefaults.store), existing: existingClips()
                )
                guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == capturedEpoch else {
                    await preview.source.discard()
                    return
                }
                importPreview = preview
            } catch {
                let cause = error as NSError
                dataSettingsLogger.error(
                    "Import plan failed: \(cause.domain, privacy: .public) \(cause.code, privacy: .public)"
                )
                flash(.importPaste, "Couldn\u{2019}t read your history. Try again.", seconds: 5)
            }
        }
    }

    /// The sheet is closed without importing: the copy of the library goes with it.
    func closePreview() {
        if let source = importPreview?.source { Task { await source.discard() } }
        importPreview = nil
    }

    func importPlanned(_ preview: ImportPreview, includingHistory: Bool) {
        importPreview = nil
        guard let epoch = appState.libraryImport.beginPreparation() else {
            Task { await preview.source.discard() }
            return
        }
        let container = modelContext.container
        Task {
            defer { appState.libraryImport.endPreparation() }
            guard await ProtectedAction.permitted(reason: "Import clips from \(preview.appName)") else {
                await preview.source.discard()
                return flash(.importPaste, "Not imported.")
            }
            guard appState.libraryImport.epoch == epoch else {
                await preview.source.discard()
                return
            }
            guard !appState.isHistoryLockedNow(), appState.libraryImport.epoch == epoch else {
                await preview.source.discard()
                return
            }
            messages[.importPaste] = nil
            appState.libraryImport.start(
                preview, includingHistory: includingHistory, into: container, undoHistory: appState.undoHistory,
                expectedEpoch: epoch
            )
        }
    }

    private func existingClips() async throws -> [ExistingClip] {
        guard let service = appState.unlockedStorage else { return [] }
        return try await StorageRetentionStore(service: service).retentionSnapshot(expiringBefore: .distantPast)
            .candidates
    }
}
