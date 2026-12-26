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

    static func isWritten(_ file: URL, with key: BackupKey) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        guard let start = try? handle.read(upToCount: 4096), let header = BackupFile.header(of: start) else {
            return false
        }
        return BackupFile.header(header, isWrittenWith: key)
    }
}
