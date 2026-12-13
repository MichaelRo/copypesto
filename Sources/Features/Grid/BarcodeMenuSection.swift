// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

struct BarcodeMenuSection: View {
    let item: ClipboardItem
    let isAllowed: Bool
    let loadImageData: () -> Data?
    let openURL: ((URL) -> Void)?
    let copyText: (ClipboardItem, String) -> Void
    var copySecretText: ((ClipboardItem, String) -> Void)?

    @State private var payloads: [BarcodePayload] = []

    var body: some View {
        if isAllowed {
            let active = BarcodeDetector.cached(id: item.id, contentHash: item.contentHash) ?? payloads
            Group {
                if !active.isEmpty {
                    Section(active.first?.kind.label ?? String(localized: "QR Code")) {
                        ForEach(active.prefix(3), id: \.self) { payload in
                            if let url = payload.urlToOpen, let openURL {
                                Button {
                                    openURL(url)
                                } label: {
                                    Label("Open Link from \(payload.kind.label)", systemImage: "safari")
                                }
                            }
                            Button {
                                if payload.copiesAsSecret, let copySecretText {
                                    copySecretText(item, payload.copyableValue)
                                } else {
                                    copyText(item, payload.copyableValue)
                                }
                            } label: {
                                Label(payload.copyActionTitle, systemImage: payload.kind.symbolName)
                            }
                            if let secondaryTitle = payload.secondaryCopyTitle,
                               let secondaryValue = payload.secondaryCopyValue
                            {
                                Button {
                                    copyText(item, secondaryValue)
                                } label: {
                                    Label(secondaryTitle, systemImage: "wifi")
                                }
                            }
                        }
                    }
                }
            }
            .task(id: "\(item.id.uuidString):\(item.contentHash)") {
                guard isAllowed,
                      BarcodeDetector.cached(id: item.id, contentHash: item.contentHash) == nil,
                      let data = loadImageData() else { return }
                payloads = await BarcodeDetector.detect(
                    id: item.id,
                    contentHash: item.contentHash,
                    imageData: { data }
                )
            }
        }
    }
}
