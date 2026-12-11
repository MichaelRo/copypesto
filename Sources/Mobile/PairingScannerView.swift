// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit
import VisionKit

/// The camera, reading QR codes only, inside Pesto (ADR 0121). It hands each new code to `onScan`, which says whether
/// it
/// was used; one that was not is remembered, so holding the same code in view does not repeat the refusal.
struct PairingScannerView: UIViewControllerRepresentable {
    let onScan: @MainActor (String) -> Bool

    static var isSupported: Bool {
        DataScannerViewController.isSupported
    }

    static var isAvailable: Bool {
        DataScannerViewController.isAvailable
    }

    func makeUIViewController(context: Context) -> DataScannerViewController {
        let scanner = DataScannerViewController(
            recognizedDataTypes: [.barcode(symbologies: [.qr])], qualityLevel: .balanced,
            recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false, isPinchToZoomEnabled: true,
            isGuidanceEnabled: true, isHighlightingEnabled: true
        )
        scanner.delegate = context.coordinator
        try? scanner.startScanning()
        return scanner
    }

    func updateUIViewController(_: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator _: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        var onScan: @MainActor (String) -> Bool
        private var refused: Set<String> = []
        private var used = false

        init(onScan: @escaping @MainActor (String) -> Bool) {
            self.onScan = onScan
        }

        func dataScanner(
            _: DataScannerViewController, didAdd added: [RecognizedItem], allItems _: [RecognizedItem]
        ) {
            for item in added {
                guard !used, case let .barcode(code) = item, let text = code.payloadStringValue,
                      !refused.contains(text) else { continue }
                if onScan(text) {
                    used = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } else {
                    refused.insert(text)
                    UINotificationFeedbackGenerator().notificationOccurred(.error)
                }
            }
        }
    }
}
