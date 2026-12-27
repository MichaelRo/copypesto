// SPDX-License-Identifier: MIT
import Foundation

/// When an automatic backup runs: a few minutes after the last change, so a burst of copying makes one file, and never
/// more than once an hour, so a busy day does not rewrite a large file all day.
public enum AutoBackupPolicy {
    public static let settleDelay: TimeInterval = 300
    public static let minimumInterval: TimeInterval = 3600

    /// Seconds to wait before the next backup, or nil when nothing has changed since the last one.
    public static func delay(lastChange: Date?, lastBackup: Date?, now: Date) -> TimeInterval? {
        guard let lastChange else { return nil }
        if let lastBackup, lastChange <= lastBackup { return nil }
        let settled = max(0, lastChange.addingTimeInterval(settleDelay).timeIntervalSince(now))
        let spaced = lastBackup.map { max(0, $0.addingTimeInterval(minimumInterval).timeIntervalSince(now)) } ?? 0
        return max(settled, spaced)
    }

    public static func nextBackup(lastChange: Date?, lastBackup: Date?, now: Date) -> Date? {
        delay(lastChange: lastChange, lastBackup: lastBackup, now: now).map { now.addingTimeInterval($0) }
    }
}

/// What the person chose for automatic backup, kept per Mac in the preferences. None of it is part of the settings file
/// Pesto exports, so a work Mac never inherits a home Mac's folder or switch.
public struct AutoBackupSettings {
    public static let largestClipBytes = 10 * 1024 * 1024

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = AppDefaults.store) {
        self.defaults = defaults
    }

    public var isEnabled: Bool {
        get { defaults.value(for: Setting.autoBackupEnabled) }
        nonmutating set { defaults.set(newValue, for: Setting.autoBackupEnabled) }
    }

    public var folder: URL? {
        get { defaults.storedValue(for: Setting.autoBackupFolder).map { URL(fileURLWithPath: $0, isDirectory: true) } }
        nonmutating set { defaults.setStored(newValue?.path, for: Setting.autoBackupFolder) }
    }

    /// The header of the last backup written, which later ones reuse so no passphrase is asked for again.
    public var header: Data? {
        get { defaults.storedValue(for: Setting.autoBackupHeader) }
        nonmutating set { defaults.setStored(newValue, for: Setting.autoBackupHeader) }
    }

    public var lastBackup: Date? {
        get { defaults.storedValue(for: Setting.autoBackupLastDate) }
        nonmutating set { defaults.setStored(newValue, for: Setting.autoBackupLastDate) }
    }

    public var lastBytes: Int {
        get { defaults.value(for: Setting.autoBackupLastBytes) }
        nonmutating set { defaults.set(newValue, for: Setting.autoBackupLastBytes) }
    }

    /// How many clips the last backup held, for refusing a backup that is suddenly far smaller. Nil after Clear
    /// Everything, because that is the person's own doing.
    public var lastClipCount: Int? {
        get { defaults.storedValue(for: Setting.autoBackupLastClipCount) }
        nonmutating set { defaults.setStored(newValue, for: Setting.autoBackupLastClipCount) }
    }

    /// Clips left on purpose (the retention policy expiring them, or the person clearing a range after confirming)
    /// are not a history that went missing, so the next backup is judged against what is left. A shrink nobody asked
    /// for is still caught: it is not reported here. The clips that went may be newer than the last backup, so the
    /// baseline never falls below the `remaining` ones.
    public func lowerBaseline(by removed: Int, remaining: Int) {
        guard removed > 0, let baseline = lastClipCount else { return }
        lastClipCount = max(0, baseline - removed, min(baseline, remaining))
    }

    /// The file is gone with the history, so nothing says "Up to date" about it any more.
    public func forgetLastBackup() {
        lastClipCount = nil
        lastBackup = nil
        lastBytes = 0
        lastSkippedLarge = 0
        problem = nil
    }

    /// What the last run could not do, kept so a pane can say "Needs you" without opening the Keychain or waiting for
    /// the next run. Nil after a backup is written.
    public var problem: BackupProblem? {
        get { defaults.storedValue(for: Setting.autoBackupProblem).flatMap(BackupProblem.init(rawValue:)) }
        nonmutating set {
            defaults.setStored(newValue?.rawValue, for: Setting.autoBackupProblem)
        }
    }

    /// Set when the person cleared everything and chose to keep the backup: automatic backup leaves the file alone
    /// until they confirm a new one with Back Up Now.
    public var pausedAfterClear: Bool {
        get { defaults.value(for: Setting.autoBackupPausedAfterClear) }
        nonmutating set { defaults.set(newValue, for: Setting.autoBackupPausedAfterClear) }
    }

    /// Set when Clear Everything could not find or delete the backup and the person was told to, so the next one does
    /// not report the same file again.
    public var deleteFailed: Bool {
        get { defaults.value(for: Setting.autoBackupDeleteFailed) }
        nonmutating set { defaults.set(newValue, for: Setting.autoBackupDeleteFailed) }
    }

    public var lastSkippedLarge: Int {
        get { defaults.value(for: Setting.autoBackupSkippedLarge) }
        nonmutating set { defaults.set(newValue, for: Setting.autoBackupSkippedLarge) }
    }

    /// Whether the backup keeps itself up to date. A backup that has been set up does, unless the person says not to;
    /// then it is written only when they ask (Back Up Now).
    public var runsAutomatically: Bool {
        get { defaults.value(for: Setting.autoBackupRunsAutomatically) }
        nonmutating set { defaults.set(newValue, for: Setting.autoBackupRunsAutomatically) }
    }

    public enum Protection: String, Sendable {
        case passphrase
        case recoveryKey
    }

    /// What the person chose to protect the file with, for showing in Settings.
    public var protection: Protection? {
        get { defaults.storedValue(for: Setting.autoBackupProtection).flatMap(Protection.init(rawValue:)) }
        nonmutating set { defaults.setStored(newValue?.rawValue, for: Setting.autoBackupProtection) }
    }

    public var includesSecrets: Bool {
        get { defaults.value(for: Setting.autoBackupIncludesSecrets) }
        nonmutating set { defaults.set(newValue, for: Setting.autoBackupIncludesSecrets) }
    }

    #if os(macOS)
    /// A folder named Pesto in iCloud Drive, when this Mac has iCloud Drive turned on; the suggested place for the
    /// file.
    public static func iCloudDriveFolder(
        home: URL = FileManager.default.homeDirectoryForCurrentUser
    )
    -> URL? {
        let drive = home.appendingPathComponent("Library/Mobile Documents/com~apple~CloudDocs", isDirectory: true)
        guard FileManager.default.fileExists(atPath: drive.path) else { return nil }
        return drive.appendingPathComponent("Pesto", isDirectory: true)
    }
    #endif

    /// One file per Mac, named for it and for its device id, so two Macs that share a folder never overwrite each
    /// other even when they have the same name.
    public static func fileName(forMac name: String, deviceID: String) -> String {
        let fragment = String(deviceID.filter { $0.isLetter || $0.isNumber }.prefix(8))
        guard !fragment.isEmpty else { return legacyFileName(forMac: name) }
        return "Pesto Backup \u{2013} \(safeMacName(name)) (\(fragment)).pestobackup"
    }

    /// A backup saved by hand from an iPhone or iPad (ADR 0010): named like the Mac's, with the minute it was made,
    /// so two saved on one day do not replace each other in the folder the person picks.
    public static func exportFileName(
        device name: String, deviceID: String, date: Date, timeZone: TimeZone = .current
    )
    -> String {
        let stem = fileName(forMac: name, deviceID: deviceID).replacingOccurrences(of: ".pestobackup", with: "")
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = timeZone
        formatter.dateFormat = "yyyy-MM-dd HH.mm"
        return "\(stem) \(formatter.string(from: date)).\(BackupFileType.fileExtension)"
    }

    /// The name used before the device id was added; a file under it is adopted when it carries this Mac's header.
    public static func legacyFileName(forMac name: String) -> String {
        "Pesto Backup \u{2013} \(safeMacName(name)).pestobackup"
    }

    /// This device's backup or its previous copy, whatever the Mac was called when it was written.
    public static func isBackupFile(named name: String, deviceID: String) -> Bool {
        let fragment = String(deviceID.filter { $0.isLetter || $0.isNumber }.prefix(8))
        guard !fragment.isEmpty, name.hasPrefix("Pesto Backup \u{2013} ") else { return false }
        return name.hasSuffix("(\(fragment)).pestobackup") || name.hasSuffix("(\(fragment))\(previousSuffix)")
    }

    /// The backup of a Mac of this name or its previous copy, whatever device ID it carries, or none.
    static func isBackupFile(named file: String, forMac name: String) -> Bool {
        let current = file.replacingOccurrences(of: previousSuffix, with: ".pestobackup")
        if current == legacyFileName(forMac: name) { return true }
        let start = "Pesto Backup \u{2013} \(safeMacName(name)) ("
        guard current.hasPrefix(start), current.hasSuffix(").pestobackup") else { return false }
        let fragment = current.dropFirst(start.count).dropLast(").pestobackup".count)
        return !fragment.isEmpty && fragment.count <= 8 && fragment.allSatisfy { $0.isLetter || $0.isNumber }
    }

    static func isBackupFile(named file: String) -> Bool {
        file.hasPrefix("Pesto Backup \u{2013} ") && file.hasSuffix(".pestobackup")
    }

    static let previousSuffix = ".previous.pestobackup"

    static func previousName(of name: String) -> String {
        name.replacingOccurrences(of: ".pestobackup", with: previousSuffix)
    }

    private static func safeMacName(_ name: String) -> String {
        let safe = name.map { "/:\\".contains($0) ? "-" : String($0) }.joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return safe.isEmpty ? "Mac" : safe
    }

    /// Switches it off and forgets the folder and header; the Keychain key stays so manual backups keep their recovery
    /// key.
    public func turnOff() {
        isEnabled = false
        header = nil
        defaults.removeValue(for: Setting.autoBackupRunsAutomatically)
        defaults.removeValue(for: Setting.autoBackupProtection)
        defaults.removeValue(for: Setting.autoBackupLastClipCount)
        defaults.removeValue(for: Setting.autoBackupPausedAfterClear)
        defaults.removeValue(for: Setting.autoBackupDeleteFailed)
        defaults.removeValue(for: Setting.autoBackupProblem)
    }
}
