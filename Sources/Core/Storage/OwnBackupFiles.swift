// SPDX-License-Identifier: MIT
import Foundation

/// The backup files in the folder that this device's own key wrote.
enum OwnBackupFiles {
    struct Outcome {
        var couldRead = true
        var foundBackup = false
        var leftForeign = false
        var failures: [String] = []
    }

    static func delete(
        in folder: URL, deviceID: String, legacyName: String, key: BackupKey
    )
    -> Outcome {
        var outcome = Outcome()
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else {
            outcome.couldRead = false
            return outcome
        }
        let legacyPrevious = AutoBackupSettings.previousName(of: legacyName)
        for name in names {
            let isNamedForDevice = AutoBackupSettings.isBackupFile(named: name, deviceID: deviceID)
            guard isNamedForDevice || name == legacyName || name == legacyPrevious else { continue }
            let file = folder.appendingPathComponent(name)
            guard isWritten(file, with: key) else {
                // A file under the old name alone may be a namesake Mac's.
                if isNamedForDevice { outcome.leftForeign = true }
                continue
            }
            if !name.hasSuffix(AutoBackupSettings.previousSuffix) { outcome.foundBackup = true }
            do {
                try FileManager.default.removeItem(at: file)
            } catch CocoaError.fileNoSuchFile {
                continue
            } catch {
                let reason = error as NSError
                outcome.failures.append("\(reason.domain) \(reason.code)")
            }
        }
        return outcome
    }

    /// This Mac's backup may stand under an earlier name: the one from before device IDs were in it, or one with the
    /// ID this Mac had then. It is this Mac's only when this Mac's key wrote it; a file of another Mac with the same
    /// name is left alone. When the new name is already there, only a leftover without an ID is removed.
    static func adoptEarlierName(in folder: URL, forMac name: String, as target: URL, key: BackupKey) {
        let files = FileManager.default
        let legacy = folder.appendingPathComponent(AutoBackupSettings.legacyFileName(forMac: name))
        if legacy != target, isWritten(legacy, with: key) {
            if files.fileExists(atPath: target.path) {
                try? files.removeItem(at: legacy)
            } else {
                try? files.moveItem(at: legacy, to: target)
            }
            try? files.removeItem(at: folder.appendingPathComponent(
                AutoBackupSettings.previousName(of: legacy.lastPathComponent)
            ))
        }
        guard !files.fileExists(atPath: target.path) else { return }
        let earlier = ((try? files.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { AutoBackupSettings.isBackupFile(named: $0, forMac: name) }
            .map(folder.appendingPathComponent)
            .filter { isWritten($0, with: key) }
        guard earlier.count == 1, let file = earlier.first else { return }
        try? files.moveItem(at: file, to: target)
        let previous = folder.appendingPathComponent(AutoBackupSettings.previousName(of: file.lastPathComponent))
        if isWritten(previous, with: key) { try? files.removeItem(at: previous) }
    }

    static func isWritten(_ file: URL, with key: BackupKey) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: 4096), let header = BackupFile.header(of: start) else {
            return false
        }
        return BackupFile.header(header, isWrittenWith: key)
    }
}
