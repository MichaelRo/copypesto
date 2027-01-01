// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// On-demand QR and barcode actions for an unlocked, non-concealed image clip on iOS.
struct BarcodeActionsMenu: View {
    let item: ClipboardItem
    let isConcealed: Bool

    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library
    @State private var payloads: [BarcodePayload] = []

    private var isEligible: Bool {
        item.type == .image
            && !isConcealed
            && item.sensitivityRaw == nil
            && !item.analysisPending
            && !appState.isHistoryLocked
    }

    private var totalActionCount: Int {
        payloads.reduce(0) { count, payload in
            count + 1 + (payload.urlToOpen != nil ? 1 : 0) + (payload.secondaryCopyTitle != nil ? 1 : 0)
        }
    }

    private var menuTitle: LocalizedStringKey {
        payloads.allSatisfy { $0.kind == .qr } ? "QR Code" : "Barcode"
    }

    var body: some View {
        Group {
            if isEligible, !payloads.isEmpty {
                if totalActionCount > 1 {
                    Menu(menuTitle, systemImage: "qrcode") {
                        payloadRows
                    }
                } else {
                    payloadRows
                }
            }
        }
        .task(id: "\(item.id.uuidString)-\(isEligible)") {
            guard isEligible, !appState.isHistoryLockedNow() else {
                payloads = []
                return
            }
            let imageData: Data? = if let container = appState.historyContainer {
                await ClipContent.payload(itemID: item.id, container: container)
            } else {
                item.blob?.decryptedData()
            }
            guard let imageData, isEligible else {
                payloads = []
                return
            }
            let detected = await BarcodeDetector.detect(in: imageData)
            payloads = isEligible ? detected : []
        }
    }

    private var payloadRows: some View {
        ForEach(payloads, id: \.self) { payload in
            if let url = payload.urlToOpen {
                Button("Open Link from \(payload.kind.label)", systemImage: "safari") {
                    guard isEligible, appState.canUseBeforeExpiry(item) else { return }
                    appState.openExternally(url)
                }
            }
            Button(payload.copyActionTitle, systemImage: payload.kind.symbolName) {
                if copyValue(payload.copyableValue, isSecret: payload.copiesAsSecret) {
                    library.didCopy(item.id)
                }
            }
            if let secondaryTitle = payload.secondaryCopyTitle,
               let secondaryValue = payload.secondaryCopyValue
            {
                Button(secondaryTitle, systemImage: "wifi") {
                    if copyValue(secondaryValue, isSecret: false) {
                        library.didCopy(item.id)
                    }
                }
            }
        }
    }

    private func copyValue(_ text: String, isSecret: Bool) -> Bool {
        guard isEligible, appState.canUseBeforeExpiry(item) else { return false }
        let protected = isSecret || item.sensitivityRaw != nil
        MobileClipboard.write(.text(text), protected: protected)
        appState.tell(String(localized: "Copied"))
        return true
    }
}
