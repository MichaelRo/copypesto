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
}
