// SPDX-License-Identifier: MIT
import Foundation

/// What the chip row says for a moment after the keyboard tried to save a copy (ADR 0104).
enum KeyboardCaptureNotice: Equatable {
    case saved
    case needsPesto
    case full
    case notSaved

    var title: String {
        switch self {
        case .saved: String(localized: "Saved to Pesto")
        case .needsPesto: String(localized: "Open Pesto Once First")
        case .full: String(localized: "Open Pesto to Make Room")
        case .notSaved: String(localized: "Not Saved")
        }
    }

    var symbolName: String {
        switch self {
        case .saved: "checkmark"
        case .needsPesto, .full, .notSaved: "exclamationmark.circle"
        }
    }

    var announcement: String {
        switch self {
        case .saved: String(localized: "Saved to Pesto")
        case .needsPesto: String(localized: "Not saved. Open Pesto once first.")
        case .full: String(localized: "Not saved. Open Pesto to make room.")
        case .notSaved: String(localized: "Not saved")
        }
    }
}
