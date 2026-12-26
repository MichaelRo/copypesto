// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

extension AutoBackupServiceTests {
    @Test("deleting the backup with Clear Everything removes the file and its previous copy")
    func whenClearedAndBackupDeleted_thenTheFilesAreGone() async throws {
        let (service, defaults) = try service()
        defer { clean(defaults) }
        try await ingest("first")
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        try await ingest("second")
        _ = await service.backUpNow()
        #expect(FileManager.default.fileExists(atPath: previousFile.path))

        let deleted = await service.afterClearEverything(deleteBackup: true)

        #expect(deleted)
        #expect(!FileManager.default.fileExists(atPath: backupFile.path))
        #expect(!FileManager.default.fileExists(atPath: previousFile.path))
        let settings = AutoBackupSettings(defaults: defaults)
        #expect(settings.lastBackup == nil)
        #expect(settings.lastBytes == 0)
        #expect(settings.problem == nil)
        #expect(BackupChip(status: .on, lastBackup: settings.lastBackup, problem: settings.problem) == .waiting)
    }

    @Test("a backup that Clear Everything cannot delete is reported, not called deleted")
    func whenTheBackupCannotBeDeleted_thenReported() async throws {
        let (service, defaults) = try service()
        defer { clean(defaults) }
        try await ingest("first")
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder.path) }

        #expect(await !service.afterClearEverything(deleteBackup: true))
        #expect(FileManager.default.fileExists(atPath: backupFile.path))
        let settings = AutoBackupSettings(defaults: defaults)
        #expect(settings.pausedAfterClear, "a new backup would bury the old history in the previous copy")
        #expect(settings.lastBackup != nil)
    }

    @Test("a backup folder that is not there cannot be said to be cleared")
    func whenTheFolderIsMissing_thenReported() async throws {
        let (service, defaults) = try service()
        defer { clean(defaults) }
        try await ingest("first")
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        try FileManager.default.removeItem(at: folder)

        #expect(await !service.afterClearEverything(deleteBackup: true))
    }

    @Test("a backup written before the Mac was renamed is deleted too")
    func whenTheMacWasRenamed_thenTheOldFileIsGone() async throws {
        let secrets = MemorySecrets()
        let (before, defaults) = try service(secrets: secrets, macName: "Old Name")
        defer { clean(defaults) }
        try await ingest("first")
        _ = try await before.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).count == 1)
        let (after, _) = try service(secrets: secrets, macName: "New Name")

        #expect(await after.afterClearEverything(deleteBackup: true))

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).isEmpty)
    }

    @Test("another Mac's backup under the same device id is left alone and said not to be deleted")
    func whenAnotherKeyWroteTheFile_thenItStays() async throws {
        let (other, otherDefaults) = try service(macName: "Old Mac")
        defer { clean(otherDefaults) }
        try await ingest("first")
        _ = try await other.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        let (service, defaults) = try service(macName: "New Mac")
        defer { clean(defaults) }
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)

        #expect(await !service.afterClearEverything(deleteBackup: true))

        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == names)
        #expect(await service.afterClearEverything(deleteBackup: true), "the person was told once")
        #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == names)
    }

    @Test("a moved backup is not called deleted though its previous copy is")
    func whenOnlyThePreviousCopyIsThere_thenReported() async throws {
        let (service, defaults) = try service()
        defer { clean(defaults) }
        try await ingest("first")
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        try await ingest("second")
        _ = await service.backUpNow()
        try FileManager.default.moveItem(at: backupFile, to: folder.appendingPathComponent("Mine.pestobackup"))

        #expect(await !service.afterClearEverything(deleteBackup: true))
        #expect(!FileManager.default.fileExists(atPath: previousFile.path))
    }

    @Test("a backup the person moved is not called deleted")
    func whenTheFileIsNotWhereItWas_thenReported() async throws {
        let (service, defaults) = try service()
        defer { clean(defaults) }
        try await ingest("first")
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        try FileManager.default.moveItem(at: backupFile, to: folder.appendingPathComponent("Mine.pestobackup"))

        #expect(await !service.afterClearEverything(deleteBackup: true))
        #expect(await service.afterClearEverything(deleteBackup: true), "the person was told once and dealt with it")
        #expect(AutoBackupSettings(defaults: defaults).lastBackup == nil)
    }

    @Test(
        "an old file with only the Mac's name goes when this Mac wrote it, and stays when a namesake did",
        arguments: [
            true, false
        ]
    )
    func whenAFileHasTheOldName_thenOnlyThisMacsOwnIsDeleted(isOurs: Bool) async throws {
        let (service, defaults) = try service()
        defer { clean(defaults) }
        try await ingest("first")
        _ = try await service.enable(passphrase: nil, folder: folder, includeSensitive: false, iterations: 1000)
        let legacy = folder.appendingPathComponent(AutoBackupSettings.legacyFileName(forMac: "Test Mac"))
        if isOurs {
            try FileManager.default.copyItem(at: backupFile, to: legacy)
        } else {
            let key = BackupKey.generate()
            try BackupFile.write(
                records: [], origin: BackupOrigin(sequence: 1, deviceID: "mac-b", createdAt: .now), key: key,
                header: BackupFile.makeHeader(key: key, passphrase: "other", iterations: 1000)
            ).write(to: legacy)
        }

        #expect(await service.afterClearEverything(deleteBackup: true))

        #expect(FileManager.default.fileExists(atPath: legacy.path) == !isOurs)
        #expect(!FileManager.default.fileExists(atPath: backupFile.path))
    }

    @Test("only this device's own backup and its previous copy are matched by name", arguments: [
        ("Pesto Backup \u{2013} Any Name (maca).pestobackup", true),
        ("Pesto Backup \u{2013} Any Name (maca).previous.pestobackup", true),
        ("Pesto Backup \u{2013} Any Name (macb).pestobackup", false),
        ("Pesto Backup \u{2013} Any Name (maca) 2026-12-26 10.00.pestobackup", false),
        ("Pesto Backup \u{2013} Any Name.pestobackup", false),
        ("Mine (maca).pestobackup", false)
    ])
    func whenMatchingByName_thenOnlyThisDevices(name: String, expected: Bool) {
        #expect(AutoBackupSettings.isBackupFile(named: name, deviceID: "mac-a") == expected)
        #expect(!AutoBackupSettings.isBackupFile(named: name, deviceID: ""))
    }
}
