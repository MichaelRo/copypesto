// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import SwiftUI

/// The last observed outcome of iOS automatic capture when Pesto opens.
/// iOS has no public getter for the system "Paste from Other Apps" setting, so this tracks only whether the last
/// automatic read succeeded or was blocked (date and kind only, never clipboard content).
enum AutomaticCaptureStatus: Equatable {
    case notTried
    case working(Date)
    case blocked(Date)

    var isWorking: Bool {
        if case .working = self { return true }
        return false
    }

    var rawValue: String {
        switch self {
        case .notTried: ""
        case let .working(date): "working:\(date.timeIntervalSince1970)"
        case let .blocked(date): "blocked:\(date.timeIntervalSince1970)"
        }
    }

    init(rawValue: String) {
        let parts = rawValue.split(separator: ":", maxSplits: 1)
        guard parts.count == 2, let interval = Double(parts[1]), interval.isFinite else {
            self = .notTried
            return
        }
        let date = Date(timeIntervalSince1970: interval)
        switch parts[0] {
        case "working": self = .working(date)
        case "blocked": self = .blocked(date)
        default: self = .notTried
        }
    }

    static func load(from store: UserDefaults = AppDefaults.store) -> Self {
        Self(rawValue: store.value(for: Setting.automaticCaptureStatus))
    }

    func save(to store: UserDefaults = AppDefaults.store) {
        store.set(rawValue, for: Setting.automaticCaptureStatus)
    }

    /// True only when an error reflects iOS pasteboard permission denial rather than a format or coercion failure.
    static func isPermissionDenial(_ error: any Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == NSCocoaErrorDomain,
           nsError.code == NSFileReadNoPermissionError || nsError.code == NSUserCancelledError
        {
            return true
        }
        let message = nsError.localizedDescription.lowercased()
        return message.contains("not allowed") || message.contains("permission") || message.contains("denied")
    }
}

struct AutomaticCaptureStatusRow: View {
    let status: AutomaticCaptureStatus
    @Environment(\.pestoAccent) private var accent

    var body: some View {
        switch status {
        case let .working(capturedAt):
            row(
                symbol: "checkmark.circle.fill", color: accent,
                title: "Working",
                detail: "Last added \(capturedAt.formatted(date: .abbreviated, time: .shortened))"
            )
        case .blocked:
            row(
                symbol: "exclamationmark.triangle.fill", color: .statusWarning,
                title: "Last read was blocked",
                detail: "Set Paste from Other Apps to Allow in iOS Settings."
            )
        case .notTried:
            row(
                symbol: "info.circle", color: .secondary,
                title: "Not tested yet",
                detail: "Copy something in another app, then open Pesto."
            )
        }
    }

    private func row(symbol: String, color: Color, title: LocalizedStringKey, detail: LocalizedStringKey) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(color)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(detail)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
