// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Where the sync folder is")
@MainActor
struct SyncFolderLocationTests {
    private let drive = URL(fileURLWithPath: "/Users/me/Library/Mobile Documents/com~apple~CloudDocs/Pesto")
    private let time = TimeBox()

    private func emptyFolder() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("pesto-sync-none-\(UUID().uuidString)")
    }

    @Test("a chosen folder wins, then iCloud Drive, and with neither there is no folder")
    func whenResolved_thenNoFolderOnThisMacAloneIsMadeUp() {
        #expect(
            SyncFolderLocation.resolve(savedPath: "/Volumes/NAS/Sync", iCloudDrive: drive)
                == .folder(URL(fileURLWithPath: "/Volumes/NAS/Sync", isDirectory: true))
        )
        guard case let .folder(suggested) = SyncFolderLocation.resolve(savedPath: "", iCloudDrive: drive) else {
            Issue.record("iCloud Drive is the suggestion")
            return
        }
        #expect(suggested.path == drive.path + "/Pesto Sync")
        #expect(SyncFolderLocation.resolve(savedPath: "", iCloudDrive: nil) == .notChosen)
    }

    @Test("only a folder iCloud carries is called iCloud Drive, in every pane")
    func whenTheFolderIsElsewhere_thenItIsNotICloud() {
        #expect(ICloudFolder.holds(drive))
        #expect(!ICloudFolder.holds(URL(fileURLWithPath: "/Volumes/NAS/Pesto Sync")))
        #expect(PrivacyNetworkFacts.sync(enabled: true, folder: drive).contains("iCloud Drive"))
        #expect(!PrivacyNetworkFacts.sync(enabled: true, folder: emptyFolder()).contains("iCloud Drive"))
    }

    @Test("with no folder, sync does not turn on and writes nothing, until one is chosen")
    func whenThereIsNoFolder_thenTurnOnWaitsForOne() async throws {
        let placeholder = emptyFolder()
        let mac = try SyncMac(name: "mac-a", folder: placeholder, time: time)
        var environment = mac.environment
        environment.lacksFolder = true
        let controller = SyncController(environment)

        await controller.turnOn()

        #expect(controller.needsFolder && !controller.isEnabled)
        #expect(!FileManager.default.fileExists(atPath: placeholder.path))

        let chosen = emptyFolder()
        defer { try? FileManager.default.removeItem(at: chosen) }
        controller.chooseFolder(chosen)
        await controller.turnOn()

        #expect(!controller.needsFolder && controller.isEnabled)
        controller.pause()
    }

    @Test("sync that was on and lost its folder says the folder is missing, never up to date")
    func whenSyncWasOnWithoutAFolder_thenItSaysFolderMissing() async throws {
        let placeholder = emptyFolder()
        let mac = try SyncMac(name: "mac-a", folder: placeholder, time: time)
        mac.defaults.set(true, for: Setting.syncEnabled)
        var environment = mac.environment
        environment.lacksFolder = true
        let controller = SyncController(environment)

        controller.resumeIfEnabled()
        await controller.syncNow()

        #expect(controller.isEnabled)
        #expect(controller.status == .folderMissing)
        #expect(!FileManager.default.fileExists(atPath: placeholder.path))
        controller.pause()
        #expect(controller.status == .off)
    }

    @Test("displayName hides internal File Provider and CloudDocs parent names")
    func whenFormattingDisplayName_thenInternalSystemParentsAreSanitized() {
        let fpURL = URL(fileURLWithPath: "/private/var/mobile/File Provider Storage/Pesto Sync")
        #expect(SyncFolderLocation.displayName(for: fpURL, parentDisplayName: "File Provider Storage") == "Pesto Sync")

        let cloudURL = URL(
            fileURLWithPath: "/Users/me/Library/Mobile Documents/com~apple~CloudDocs/Pesto Sync"
        )
        #expect(SyncFolderLocation.displayName(for: cloudURL) == "iCloud Drive \u{203A} Pesto Sync")

        let docsInCloudURL = URL(
            fileURLWithPath: "/Users/me/Library/Mobile Documents/com~apple~CloudDocs/Documents/Pesto Sync"
        )
        #expect(SyncFolderLocation.displayName(for: docsInCloudURL) == "Documents \u{203A} Pesto Sync")

        let uuidParentURL = URL(
            fileURLWithPath: "/private/var/mobile/File Provider Storage/11111111-2222-3333-4444-555555555555/Pesto Sync"
        )
        #expect(SyncFolderLocation.displayName(for: uuidParentURL) == "Pesto Sync")

        let rootURL = URL(fileURLWithPath: "/Pesto Sync")
        #expect(SyncFolderLocation.displayName(for: rootURL) == "Pesto Sync")

        let normalURL = URL(fileURLWithPath: "/Volumes/Work/Pesto Sync")
        #expect(SyncFolderLocation.displayName(for: normalURL) == "Work \u{203A} Pesto Sync")

        let cloudRootURL = URL(fileURLWithPath: "/Users/me/Library/Mobile Documents/com~apple~CloudDocs")
        #expect(SyncFolderLocation.displayName(for: cloudRootURL) == "iCloud Drive")
    }
}
