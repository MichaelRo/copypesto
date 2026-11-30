// SPDX-License-Identifier: MIT
import Foundation

/// The eligible clip and tap action for a Lock Screen accessory. System redaction also clears collection metadata.
public struct LockScreenWidgetContent: Equatable, Sendable {
    public enum State: Equatable, Sendable {
        case unavailable
        case locked
        case hidden
        case noCollection
        case empty
        case clip(WidgetClip)
    }

    public enum Action: String, CaseIterable, Codable, Equatable, Sendable {
        case copy
        case openPesto
        case openClip
    }

    public let state: State
    public let action: Action
    public let source: WidgetClipSource
    public let collection: WidgetCollection?
    public let tapURL: URL?

    public init(
        snapshot: WidgetSnapshot?, isRedacted: Bool = false, source: WidgetClipSource = .recent,
        action: Action = .copy, now: Date = .now
    ) {
        self.action = action
        self.source = source
        guard !isRedacted else {
            state = .hidden
            collection = nil
            tapURL = nil
            return
        }
        let widget = WidgetContent(snapshot: snapshot, size: .small, source: source, now: now)
        collection = widget.collection
        switch widget.state {
        case .unavailable:
            state = .unavailable
            tapURL = nil
        case .locked:
            state = .locked
            tapURL = AppLink.url(for: .unlock)
        case .hidden:
            state = .hidden
            tapURL = nil
        case .noCollection:
            state = .noCollection
            tapURL = nil
        case .empty:
            state = .empty
            tapURL = nil
        case .clips:
            if let first = widget.clips.first {
                state = .clip(first)
                tapURL = switch action {
                case .copy: WidgetLink.url(for: first.id)
                case .openPesto: nil
                case .openClip: WidgetLink.url(for: first.id, action: .show)
                }
            } else {
                state = .empty
                tapURL = nil
            }
        }
    }
}
