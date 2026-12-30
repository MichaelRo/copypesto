// SPDX-License-Identifier: MIT
import PestoMobileUI
import SwiftUI

/// The search field's caret. It blinks like the system's (half a second on, half off) and stays solid while the person
/// types, restarting from each keystroke. The blink is a plain on and off, not an animation, so Reduce Motion is moot.
struct KeyboardSearchCaret: View {
    let color: Color
    /// The field's text: a change restarts the blink with the caret showing.
    let lastEdit: String

    @State private var editedAt = Date.now

    var body: some View {
        TimelineView(.periodic(from: .now, by: Self.halfPeriod)) { context in
            Capsule()
                .fill(color)
                .frame(width: 2, height: 17)
                .opacity(Self.isShown(at: context.date, editedAt: editedAt) ? 1 : 0)
        }
        .accessibilityHidden(true)
        .onChange(of: lastEdit) { editedAt = .now }
    }

    static let halfPeriod: TimeInterval = 0.5

    static func isShown(at date: Date, editedAt: Date) -> Bool {
        let elapsed = max(0, date.timeIntervalSince(editedAt))
        return Int(elapsed / halfPeriod).isMultiple(of: 2)
    }
}
