// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("Automatic backup keys live in Setting")
struct AutoBackupSettingKeysTests {
    private static let automaticBackupKeys: [(SettingKeyName, String)] = [
        (.init(Setting.autoBackupEnabled), "autoBackupEnabled"),
        (.init(Setting.autoBackupFolder), "autoBackupFolder"),
        (.init(Setting.autoBackupHeader), "autoBackupHeader"),
        (.init(Setting.autoBackupLastDate), "autoBackupLastDate"),
        (.init(Setting.autoBackupLastBytes), "autoBackupLastBytes"),
        (.init(Setting.autoBackupIncludesSecrets), "autoBackupIncludesSecrets"),
        (.init(Setting.autoBackupSkippedLarge), "autoBackupSkippedLarge"),
        (.init(Setting.autoBackupLastClipCount), "autoBackupLastClipCount"),
        (.init(Setting.autoBackupPausedAfterClear), "autoBackupPausedAfterClear"),
        (.init(Setting.autoBackupDeleteFailed), "autoBackupDeleteFailed"),
        (.init(Setting.autoBackupRunsAutomatically), "autoBackupRunsAutomatically"),
        (.init(Setting.autoBackupProtection), "autoBackupProtection"),
        (.init(Setting.autoBackupProblem), "autoBackupProblem")
    ]

    @Test("the stored names are the ones earlier builds wrote, so no Mac loses its backup choices")
    func whenRead_thenNamesAreUnchanged() {
        for (key, stored) in Self.automaticBackupKeys {
            #expect(key.name == stored)
        }
    }

    @Test("every automatic backup key is in Setting.allNames, so the uniqueness check covers it")
    func whenListed_thenEveryKeyIsInAllNames() {
        let all = Set(Setting.allNames)
        for (key, _) in Self.automaticBackupKeys {
            #expect(all.contains(key.name), "\(key.name) is missing from Setting.allNames")
        }
    }

    @Test("no automatic backup key travels in the settings export: a work Mac never inherits a home Mac's folder")
    func whenExported_thenNoBackupKeyIsCarried() {
        let exported = Set(SettingsBackupManager.backupKeys)
        for (key, _) in Self.automaticBackupKeys {
            #expect(!exported.contains(key.name), "\(key.name) would be exported")
        }
    }

    @Test("what AutoBackupSettings writes is what the Setting keys read back")
    func whenWrittenThroughTheType_thenTheKeysReadIt() {
        let defaults = ThrowawayDefaults.make()
        let settings = AutoBackupSettings(defaults: defaults)
        let when = Date(timeIntervalSince1970: 1_800_000_000)

        settings.isEnabled = true
        settings.folder = URL(fileURLWithPath: "/tmp/pesto-backup-keys", isDirectory: true)
        settings.header = Data([1, 2, 3])
        settings.lastBackup = when
        settings.lastBytes = 4096
        settings.lastClipCount = 12
        settings.protection = .recoveryKey
        settings.problem = .folderMissing
        settings.runsAutomatically = false

        #expect(defaults.value(for: Setting.autoBackupEnabled))
        #expect(defaults.value(for: Setting.autoBackupFolder) == "/tmp/pesto-backup-keys")
        #expect(defaults.value(for: Setting.autoBackupHeader) == Data([1, 2, 3]))
        #expect(defaults.value(for: Setting.autoBackupLastDate) == when)
        #expect(defaults.value(for: Setting.autoBackupLastBytes) == 4096)
        #expect(defaults.value(for: Setting.autoBackupLastClipCount) == 12)
        #expect(defaults.value(for: Setting.autoBackupProtection) == "recoveryKey")
        #expect(defaults.value(for: Setting.autoBackupProblem) == BackupProblem.folderMissing.rawValue)
        #expect(!defaults.value(for: Setting.autoBackupRunsAutomatically))
    }

    @Test("a value that was never stored reads as absent, not as the key's placeholder default")
    func whenNothingStored_thenOptionalsAreNil() {
        let settings = AutoBackupSettings(defaults: ThrowawayDefaults.make())

        #expect(settings.folder == nil)
        #expect(settings.header == nil)
        #expect(settings.lastBackup == nil)
        #expect(settings.lastClipCount == nil)
        #expect(settings.protection == nil)
        #expect(settings.problem == nil)
        #expect(settings.runsAutomatically)
        #expect(!settings.isEnabled)
    }

    @Test("clearing an optional value removes it, so it reads as absent again")
    func whenClearedToNil_thenTheKeyIsRemoved() {
        let defaults = ThrowawayDefaults.make()
        let settings = AutoBackupSettings(defaults: defaults)
        settings.folder = URL(fileURLWithPath: "/tmp/x", isDirectory: true)
        settings.header = Data([9])
        settings.protection = .passphrase

        settings.folder = nil
        settings.header = nil
        settings.protection = nil

        #expect(!defaults.hasValue(for: Setting.autoBackupFolder))
        #expect(!defaults.hasValue(for: Setting.autoBackupHeader))
        #expect(!defaults.hasValue(for: Setting.autoBackupProtection))
    }
}

private struct SettingKeyName {
    let name: String
    init(_ key: SettingKey<some SettingValue>) {
        name = key.name
    }
}
