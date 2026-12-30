// SPDX-License-Identifier: MIT
import PestoExtensionCore
import SwiftUI
import WidgetKit

struct OpenPestoControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "\(AppIdentity.bundleID).open") {
            ControlWidgetButton(action: OpenPestoIntent()) {
                Label("Open Pesto", systemImage: "list.clipboard")
            }
        }
        .displayName("Open Pesto")
        .description("Opens your Pesto library.")
    }
}

struct AddClipboardControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "\(AppIdentity.bundleID).add-clipboard") {
            ControlWidgetButton(action: AddClipboardToPestoIntent()) {
                Label("Add Clipboard", systemImage: "doc.on.clipboard")
            }
        }
        .displayName("Add Clipboard to Pesto")
        .description("Opens Pesto and saves what you copied.")
    }
}
