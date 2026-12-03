// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit

/// Apple's Paste button (ADR 0104): a tap hands the copy to the keyboard's controller without the paste prompt. Its
/// label is Apple's and cannot be changed.
struct KeyboardPasteButton: UIViewRepresentable {
    weak var target: UIResponder?

    func makeUIView(context _: Context) -> UIPasteControl {
        let configuration = UIPasteControl.Configuration()
        configuration.displayMode = .iconAndLabel
        configuration.cornerStyle = .capsule
        let control = UIPasteControl(configuration: configuration)
        control.target = target
        control.accessibilityHint = String(localized: "Saves what you copied to Pesto")
        return control
    }

    func updateUIView(_ control: UIPasteControl, context _: Context) {
        if control.target !== target { control.target = target }
    }
}
