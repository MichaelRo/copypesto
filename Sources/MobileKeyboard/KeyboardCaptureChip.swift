// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit

/// The start of the chip row while a copy waits (ADR 0104): Apple's paste icon with Pesto's own caption, or for a
/// moment what became of the save.
struct KeyboardCaptureChip: View {
    let model: KeyboardModel
    weak var controller: UIInputViewController?

    var body: some View {
        if let notice = model.captureNotice {
            KeyboardChip(
                title: notice.title, symbolName: notice.symbolName, isSelected: notice == .saved, isDimmed: false
            ) { model.captureNotice = nil }
                .transition(.opacity)
        } else if model.copyWaiting {
            HStack(spacing: 6) {
                KeyboardPasteButton(target: controller)
                    .frame(width: 30, height: 30)
                Text("Save to Pesto")
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                    .accessibilityHidden(true)
            }
            .padding(.trailing, 10)
            .background(.tint.opacity(0.18), in: .capsule)
            .transition(.opacity)
        }
    }
}
