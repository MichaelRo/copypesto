// SPDX-License-Identifier: MIT
import Foundation

/// The one rule for a copy the keyboard sees while it is open (ADR 0104), decided from the change count and the
/// copy's types alone, before anything of its content is read: a change is handled once; a concealed or transient
/// marker, or nothing Pesto keeps, leaves it alone; a copy from another device is kept only when the person keeps
/// those.
public enum KeyboardCapture {
    public enum Action: Equatable, Sendable {
        case nothing
        case offer
        case save
    }

    /// Universal Clipboard's marker, and the one Xcode's device pasteboard sync adds to a copy it mirrors from a
    /// connected Mac (which carries no Universal Clipboard marker).
    public static let anotherDeviceMarkers: Set<String> = [
        "com.apple.is-remote-clipboard",
        "com.apple.coredevice.dtpasteboardd.sync"
    ]

    public static func isFromAnotherDevice(types: [String]) -> Bool {
        types.contains(where: anotherDeviceMarkers.contains)
    }

    public static func decide(
        settings: KeyboardCaptureSettings, types: [String], changeCount: Int, handledChangeCount: Int
    )
    -> Action {
        guard settings.mode != .off, changeCount != handledChangeCount,
              keeps(types: types, keepsRemoteCopies: settings.keepsRemoteCopies) else { return .nothing }
        return settings.mode == .automatic ? .save : .offer
    }

    /// Whether a copy of these types may be saved at all; also asked of what the Paste button hands over.
    public static func keeps(types: [String], keepsRemoteCopies: Bool) -> Bool {
        guard !types.contains(where: ExclusionRules.concealedTypeMarkers.contains),
              SharedContentChoice.choose(typeIdentifiers: types) != nil else { return false }
        return keepsRemoteCopies || !isFromAnotherDevice(types: types)
    }
}
