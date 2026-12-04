// SPDX-License-Identifier: MIT
import Foundation

/// The pasteboard types that say a copy was made on another device: Universal Clipboard's marker, and the one Xcode's
/// device pasteboard sync adds to a copy it mirrors between a Mac and a connected iPhone or iPad (which carries no
/// Universal Clipboard marker). The Mac watcher, the iOS app and the keyboard all decide "remote" from these alone.
public enum RemoteCopyMarkers {
    public static let all: Set<String> = [
        "com.apple.is-remote-clipboard",
        "com.apple.coredevice.dtpasteboardd.sync"
    ]

    public static func isFromAnotherDevice(types: [String]) -> Bool {
        types.contains(where: all.contains)
    }
}
