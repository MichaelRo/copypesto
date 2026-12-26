// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

extension AutoBackupServiceTests {
    @Test("a file with the device ID this Mac had before is carried on, not left beside a new one")
    func whenTheDeviceIDChanged_thenItsFileIsAdopted() async throws {
        let secrets = MemorySecrets()
        let (service, defaults) = try service(secrets: secrets)
        defer { clean(defaults) }
        try await ingest("first clip")
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        let key = try #require(try BackupKeyStore(secrets: secrets).existingKey())
        let earlier = folder.appendingPathComponent(
            AutoBackupSettings.fileName(forMac: "Test Mac", deviceID: "0ld1dent")
        )
        try FileManager.default.moveItem(at: backupFile, to: earlier)
        let namesake = folder.appendingPathComponent(
            AutoBackupSettings.fileName(forMac: "Test Mac", deviceID: "other")
        )
        try Data("another Mac's".utf8).write(to: namesake)

        try await ingest("second clip")
        _ = await service.backUpNow()

        #expect(!FileManager.default.fileExists(atPath: earlier.path))
        #expect(try clipCount(in: backupFile, key: key) == 2)
        #expect(try Data(contentsOf: namesake) == Data("another Mac's".utf8))
        service.stop()
    }

    @Test("a key that macOS wants the person for pauses the backup, asks nothing, and the next run goes on")
    func whenTheKeyIsClosed_thenTheBackupWaits() async throws {
        let answers = KeychainAnswers()
        let stored = MemorySecrets()
        let (first, defaults) = try service(secrets: stored)
        defer { clean(defaults) }
        try await ingest("first clip")
        _ = try await first.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        first.stop()
        let before = try Data(contentsOf: backupFile)

        let secrets = ClosedSecrets(["backupKey"], answers: answers, stored: stored)
        let settings = AutoBackupSettings(defaults: defaults)
        let service = AutoBackupService(
            container: container, settings: settings, keyStore: BackupKeyStore(secrets: secrets), defaults: defaults,
            deviceID: { "mac-a" }, macName: { "Test Mac" }
        )
        #expect(await service.backUpNow() == .keyClosed)
        #expect(settings.problem == .keyClosed)
        #expect(secrets.asked.isEmpty)
        #expect(try Data(contentsOf: backupFile) == before)

        let keys = FeatureKeys(
            secrets: secrets, answers: answers, keychain: .init(isUnlocked: { true }, unlock: {})
        ) { ["\(AppIdentity.bundleID).backupKey"] }
        #expect(await keys.open { _ in true })
        guard case .written = await service.backUpNow() else {
            Issue.record("the backup did not go on")
            return
        }
        #expect(settings.problem == nil)
        #expect(secrets.asked.count == 1)
    }

    private struct Made {
        let service: AutoBackupService
        let defaults: UserDefaults
        let key: BackupKey
    }

    @Test("the older copy goes along when a backup is carried on under a new name")
    func whenAdopted_thenThePreviousCopyStays() async throws {
        let made = try await backedUpTwice()
        defer { clean(made.defaults) }
        let earlier = named("Test Mac", id: "0ld1dent")
        try FileManager.default.moveItem(at: backupFile, to: earlier)
        try FileManager.default.moveItem(at: previous(of: backupFile), to: previous(of: earlier))

        OwnBackupFiles.adoptEarlierName(in: folder, forMac: "Test Mac", as: backupFile, key: made.key)

        #expect(OwnBackupFiles.isWritten(backupFile, with: made.key))
        #expect(OwnBackupFiles.isWritten(previous(of: backupFile), with: made.key))
        #expect(!FileManager.default.fileExists(atPath: earlier.path))
        #expect(!FileManager.default.fileExists(atPath: previous(of: earlier).path))
        made.service.stop()
    }

    @Test("deleting the backup takes this Mac's file under an earlier ID, and says so when one has another Mac's name")
    func whenDeleted_thenNoCopyIsLeftUnsaid() async throws {
        let made = try await backedUpTwice()
        defer { clean(made.defaults) }
        let earlier = named("Test Mac", id: "0ld1dent")
        let renamed = named("Older Name", id: "0ld1dent")
        try FileManager.default.copyItem(at: backupFile, to: earlier)
        try FileManager.default.copyItem(at: backupFile, to: renamed)

        #expect(await !made.service.afterClearEverything(deleteBackup: true))
        #expect(!FileManager.default.fileExists(atPath: backupFile.path))
        #expect(!FileManager.default.fileExists(atPath: earlier.path))
        #expect(FileManager.default.fileExists(atPath: renamed.path))
        made.service.stop()
    }

    private func backedUpTwice() async throws -> Made {
        let secrets = MemorySecrets()
        let (service, defaults) = try service(secrets: secrets)
        try await ingest("first clip")
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        try await ingest("second clip")
        _ = await service.backUpNow()
        let key = try #require(try BackupKeyStore(secrets: secrets).existingKey())
        return Made(service: service, defaults: defaults, key: key)
    }

    private func named(_ mac: String, id: String) -> URL {
        folder.appendingPathComponent(AutoBackupSettings.fileName(forMac: mac, deviceID: id))
    }

    private func previous(of file: URL) -> URL {
        folder.appendingPathComponent(AutoBackupSettings.previousName(of: file.lastPathComponent))
    }
}
