// SPDX-License-Identifier: MIT
import Foundation

/// A device whose history key is gone joins sync as a new one (ADR 0017). An iCloud backup, a transfer or Migration
/// Assistant carries the preferences and Pesto's files to a new device but not its keys: the old device ID would give
/// one log two writers, and the marks, sealed under the lost key, would keep sync refusing. The old device may still be
/// in use, so its files in the sync folder are left alone.
public enum SyncFreshStart {
    /// Sync's state came to this device without the key it was made under. `keyIsMissing` is true when there is no
    /// history key at all, which a device that synced always has.
    static func isNeeded(keyIsMissing: Bool, marks: URL, defaults: UserDefaults = AppDefaults.store) -> Bool {
        keyIsMissing && (defaults.value(for: Setting.syncEnabled) || FileManager.default.fileExists(atPath: marks.path))
    }

    /// A transfer of a device whose history was empty brings sync's state and nothing unreadable, so no alert or screen
    /// asks, and launch starts sync fresh by itself.
    public static func beginIfCarriedOver(
        after decision: KeyStartupDecision, marks: URL, defaults: UserDefaults = AppDefaults.store
    ) throws {
        guard isNeeded(keyIsMissing: decision == .freshInstall, marks: marks, defaults: defaults) else { return }
        try begin(marks: marks, defaults: defaults)
    }

    public static func begin(marks: URL, defaults: UserDefaults = AppDefaults.store) throws {
        do {
            try FileManager.default.removeItem(at: marks)
        } catch CocoaError.fileNoSuchFile {
            // Sync never ran here.
        }
        SyncClock.clearPersisted(in: defaults)
        defaults.set(UUID().uuidString, for: Setting.deviceID)
        defaults.set(0, for: Setting.syncDeviceSerial)
        defaults.set(false, for: Setting.syncEnabled)
    }
}
