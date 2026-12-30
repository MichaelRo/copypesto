// SPDX-License-Identifier: MIT
import PestoMobileUI
import SwiftUI

/// The start of the chip row for a moment after the keyboard saved a copy or a selection: what became of the save.
struct KeyboardCaptureChip: View {
    let model: KeyboardModel

    var body: some View {
        if let notice = model.captureNotice {
            KeyboardChip(
                title: notice.title, symbolName: notice.symbolName, isSelected: notice == .saved, isDimmed: false
            ) { model.captureNotice = nil }
                .transition(.opacity)
        }
    }
}
