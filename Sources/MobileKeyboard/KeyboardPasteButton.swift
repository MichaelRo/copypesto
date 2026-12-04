// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit

/// Apple's paste control (ADR 0104), its icon only: a tap hands the copy to the keyboard's controller without the paste
/// prompt. iOS fixes its word to "Paste", which reads backwards here, so the keyboard sets its own caption beside it.
struct KeyboardPasteButton: UIViewRepresentable {
    weak var target: UIResponder?

    func makeUIView(context _: Context) -> UIPasteControl {
        let configuration = UIPasteControl.Configuration()
        configuration.displayMode = .iconOnly
        configuration.cornerStyle = .capsule
        let control = UIPasteControl(configuration: configuration)
        control.target = target
        control.accessibilityLabel = String(localized: "Save to Pesto")
        control.accessibilityHint = String(localized: "Saves what you copied to Pesto")
        return control
    }

    func updateUIView(_ control: UIPasteControl, context _: Context) {
        if control.target !== target { control.target = target }
    }
}
