// SPDX-License-Identifier: MIT
import UIKit

/// Input view adopting `UIInputViewAudioFeedback` so custom keyboard key taps can play native system key clicks
/// via `UIDevice.current.playInputClick()`, automatically honoring the silent switch and Keyboard Feedback settings.
final class KeyboardInputView: UIInputView, UIInputViewAudioFeedback {
    var enableInputClicksWhenVisible: Bool {
        true
    }
}
