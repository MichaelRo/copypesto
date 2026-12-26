// SPDX-License-Identifier: MIT
import Foundation

/// The disk image holds the copy of Pesto that is running, so it can only be ejected once that copy has quit: a small
/// shell waits for the process to end, then tries until the volume lets go.
public enum DiskImageEjection {
    public static let shell = URL(fileURLWithPath: "/bin/sh")

    static let script = """
    for _ in $(seq 1 300); do kill -0 "$1" 2>/dev/null || break; sleep 0.2; done
    for _ in $(seq 1 10); do /usr/bin/hdiutil detach "$0" -quiet && exit 0; sleep 1; done
    exit 1
    """

    /// The volume a disk image was opened as: read-only, with the app at its top. An external drive that holds a copy
    /// of
    /// Pesto is neither, and must never be ejected.
    public static func volume(of bundle: URL, isReadOnly: (URL) -> Bool = isOnReadOnlyVolume) -> String? {
        let parts = bundle.pathComponents
        guard parts.count == 4, parts[1] == "Volumes", isReadOnly(bundle) else { return nil }
        return "/Volumes/\(parts[2])"
    }

    @Sendable
    public static func isOnReadOnlyVolume(_ bundle: URL) -> Bool {
        do {
            return try bundle.resourceValues(forKeys: [.volumeIsReadOnlyKey]).volumeIsReadOnly == true
        } catch {
            return false
        }
    }

    /// The volume's name is an argument, never part of the script: a disk image can be called anything.
    public static func arguments(volume: String, waitingFor process: pid_t) -> [String] {
        ["-c", script, volume, String(process)]
    }
}
