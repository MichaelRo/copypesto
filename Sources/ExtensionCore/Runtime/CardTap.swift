// SPDX-License-Identifier: MIT
import Foundation

/// The person's choice for a tap on a card in the iPhone and iPad library (`Setting.cardTapAction`).
public enum CardTapAction: String, CaseIterable, Sendable {
    case copy
    case open

    /// A value written by a newer version falls back to a copy, which shows nothing.
    public init(stored: String) {
        self = Self(rawValue: stored) ?? .copy
    }

    /// With Open chosen a card carries its own Copy button. A file has no contents on this device to copy.
    public func showsCopyButton(isSelecting: Bool, type: ClipboardType) -> Bool {
        self == .open && !isSelecting && type != .file
    }
}

/// What a tap on a card does. Preview refuses a secret, even a shown one, and anything covered (ADR 0003), so those
/// open in Clip Details, which has the cover and its Show.
public enum CardTap: Equatable, Sendable {
    case toggleSelection
    case copy
    case preview
    case details

    public static func route(
        _ action: CardTapAction, isSelecting: Bool, type: ClipboardType, isSecret: Bool, isConcealed: Bool
    )
    -> CardTap {
        if isSelecting { return .toggleSelection }
        switch action {
        case .copy:
            return .copy
        case .open:
            return type == .image && !isSecret && !isConcealed ? .preview : .details
        }
    }
}
