// SPDX-License-Identifier: MIT
import SwiftUI
import UIKit
import VisionKit

/// The camera, reading QR codes only, inside Pesto (ADR 0121). It hands each code it sees to `onScan`, which says
/// whether it was used. A refused code is offered again only after a pause, so holding it in view neither repeats the
/// refusal every frame nor gives up on it: the other device's files may still be arriving through iCloud.
struct PairingScannerView: UIViewControllerRepresentable {
    let onScan: @MainActor (String) -> Bool
    let onUnavailable: @MainActor () -> Void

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
        return scanner
    }

    func updateUIViewController(_ scanner: DataScannerViewController, context: Context) {
        context.coordinator.onScan = onScan
        context.coordinator.onUnavailable = onUnavailable
        guard !scanner.isScanning, !context.coordinator.failedToStart else { return }
        do {
            try scanner.startScanning()
        } catch {
            context.coordinator.failedToStart = true
            Task { @MainActor in onUnavailable() }
        }
    }

    static func dismantleUIViewController(_ scanner: DataScannerViewController, coordinator _: Coordinator) {
        scanner.stopScanning()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(onScan: onScan)
    }

    @MainActor
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        static let retryAfter: TimeInterval = 2
        var onScan: @MainActor (String) -> Bool
        var failedToStart = false
        private var refusedAt: [String: Date] = [:]
        private var used = false

        init(onScan: @escaping @MainActor (String) -> Bool) {
            self.onScan = onScan
        }

        var onUnavailable: @MainActor () -> Void = {}

        func dataScanner(
            _: DataScannerViewController,
            becameUnavailableWithError _: DataScannerViewController.ScanningUnavailable
        ) {
            onUnavailable()
        }

        func dataScanner(_: DataScannerViewController, didAdd added: [RecognizedItem], allItems _: [RecognizedItem]) {
            consider(added)
        }

        func dataScanner(
            _: DataScannerViewController, didUpdate updated: [RecognizedItem], allItems _: [RecognizedItem]
        ) {
            consider(updated)
        }

        private func consider(_ items: [RecognizedItem]) {
            for item in items {
                guard !used, case let .barcode(code) = item, let text = code.payloadStringValue else { continue }
                if let refused = refusedAt[text], Date.now.timeIntervalSince(refused) < Self.retryAfter { continue }
                if onScan(text) {
                    used = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                } else {
                    let again = refusedAt[text] != nil
                    refusedAt[text] = .now
                    if !again { UINotificationFeedbackGenerator().notificationOccurred(.error) }
                }
            }
        }
    }
}
