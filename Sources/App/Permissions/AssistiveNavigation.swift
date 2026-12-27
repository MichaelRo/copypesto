// SPDX-License-Identifier: MIT
import AppKit

/// Someone using VoiceOver or Switch Control is not moved to another window, and keeps their place on a page.
@MainActor
enum AssistiveNavigation {
    static var isOn: Bool {
        NSWorkspace.shared.isVoiceOverEnabled || NSWorkspace.shared.isSwitchControlEnabled
    }
}
