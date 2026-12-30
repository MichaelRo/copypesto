// SPDX-License-Identifier: MIT
import Foundation
import PestoExtensionCore
import SwiftUI
import WidgetKit

struct LockScreenClipsEntry: TimelineEntry {
    let date: Date
    let snapshot: WidgetSnapshot?
    var source: WidgetClipSource = .recent
    var action: LockScreenWidgetContent.Action = .copy
}

struct LockScreenClipsProvider: AppIntentTimelineProvider {
    func placeholder(in _: Context) -> LockScreenClipsEntry {
        LockScreenClipsEntry(date: .now, snapshot: nil)
    }

    func snapshot(for configuration: LockScreenClipsConfiguration, in context: Context) async -> LockScreenClipsEntry {
        let snapshot = context.isPreview ? nil : WidgetSnapshotReader.read()
        return LockScreenClipsEntry(
            date: .now,
            snapshot: snapshot,
            source: configuration.clipSource,
            action: configuration.clipAction
        )
    }

    static let unreadableRetryInterval: TimeInterval = 15 * 60

    func timeline(
        for configuration: LockScreenClipsConfiguration,
        in _: Context
    ) async
        -> Timeline<LockScreenClipsEntry>
    {
        let outcome = WidgetSnapshotReader.readOutcome()
        let snapshot: WidgetSnapshot? = if case let .loaded(loaded) = outcome { loaded } else { nil }
        return Self.timeline(
            snapshot: snapshot,
            now: .now,
            source: configuration.clipSource,
            action: configuration.clipAction,
            wasUnreadable: outcome == .unreadable
        )
    }

    static func timeline(
        snapshot: WidgetSnapshot?,
        now: Date,
        source: WidgetClipSource = .recent,
        action: LockScreenWidgetContent.Action = .copy,
        wasUnreadable: Bool = false
    )
        -> Timeline<LockScreenClipsEntry>
    {
        let content = LockScreenWidgetContent(
            snapshot: snapshot,
            source: source,
            action: action,
            now: now
        )
        var moments: [Date] = if case let .clip(clip) = content.state {
            WidgetContent.refreshDates(for: [clip], after: now)
        } else {
            []
        }
        if let expiresAt = snapshot?.expiresAt, expiresAt > now {
            moments = Array(Set(moments.filter { $0 < expiresAt } + [expiresAt]).sorted())
        }
        func entry(_ date: Date) -> LockScreenClipsEntry {
            LockScreenClipsEntry(
                date: date,
                snapshot: snapshot,
                source: source,
                action: action
            )
        }
        let policy: TimelineReloadPolicy = if snapshot == nil, wasUnreadable {
            .after(now.addingTimeInterval(unreadableRetryInterval))
        } else {
            moments.isEmpty ? .never : .atEnd
        }
        return Timeline(entries: [entry(now)] + moments.map(entry), policy: policy)
    }
}

/// Lock Screen accessory widget (ADR 0023): circular, rectangular, and inline views respect iOS privacy redaction.
struct LockScreenClipsWidget: Widget {
    var body: some WidgetConfiguration {
        AppIntentConfiguration(
            kind: AppIdentity.lockScreenWidgetKind,
            intent: LockScreenClipsConfiguration.self,
            provider: LockScreenClipsProvider()
        ) { entry in
            LockScreenClipsView(entry: entry)
        }
        .configurationDisplayName("Lock Screen Clips")
        .description(
            "Show a recent or pinned clip on the Lock Screen. iOS controls visibility while locked."
        )
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryInline])
    }
}
