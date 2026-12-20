// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
#endif

public enum DoubleCopyPolicy {
    public static let defaultsKey = Setting.doubleCopyAppend.name
    /// ANSI virtual key code for C on US QWERTY, used as a fallback when layout lookup is unavailable.
    public static let ansiKeyCodeForC: UInt16 = 8

    /// A global keyDown monitor sees every keystroke system-wide, so it exists only while the feature is on.
    public static func shouldObserveKeystrokes(enabled: Bool, systemIntegrations: Bool) -> Bool {
        enabled && systemIntegrations
    }

    /// A monitor made before Accessibility was granted may never see an event, so one made untrusted is replaced as
    /// soon as the grant arrives.
    public static func needsReinstall(installedWhileTrusted: Bool, trustedNow: Bool) -> Bool {
        trustedNow && !installedWhileTrusted
    }

    #if os(macOS)
    /// True when the event is a plain ⌘C under the active keyboard layout (`copyKeyCode`).
    public static func isCopyKeystroke(
        keyCode: UInt16,
        modifiers: NSEvent.ModifierFlags,
        copyKeyCode: UInt16
    )
    -> Bool {
        let relevant = modifiers.intersection([.command, .shift, .option, .control])
        return keyCode == copyKeyCode && relevant == .command
    }
    #endif
}
