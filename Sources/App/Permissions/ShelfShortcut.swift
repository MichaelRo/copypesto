// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// The shelf's shortcut as it is stored now, so the welcome's keys follow a change made in Settings. Both texts are
/// empty when the person turned the shortcut off.
struct ShelfShortcut: DynamicProperty {
    @AppStorage(Setting.overlayHotkeyKeyCode) private var keyCode: Int
    @AppStorage(Setting.overlayHotkeyModifiers) private var modifiers: Int

    var label: String {
        HotkeyDescription.overlay(storedKeyCode: keyCode, storedModifiers: modifiers)
    }

    var spoken: String {
        HotkeyDescription.spokenOverlay(storedKeyCode: keyCode, storedModifiers: modifiers)
    }
}
