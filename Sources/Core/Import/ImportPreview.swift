// SPDX-License-Identifier: MIT
#if os(macOS)
import Foundation

/// What another app's library holds, in the one shape the import sheet shows for every source: which clips the import
/// takes, why the others stay, and where the clips are read from. Nothing is imported until the person confirms.
public struct ImportPreview: Sendable {
    public let appName: String
    public let plan: PasteImportPlan
    public let source: any ImportRecordSource

    public init(appName: String, plan: PasteImportPlan, source: any ImportRecordSource) {
        self.appName = appName
        self.plan = plan
        self.source = source
    }

    /// `existing` is every unpinned clip Pesto holds, so the limits count them with the ones that come in.
    public init(
        appName: String, library: ClipboardAppLibrary, retention: RetentionPolicy, existing: [ExistingClip],
        now: Date = .now
    ) {
        let list = ImportRecordList(records: library.records)
        self.init(
            appName: appName,
            plan: list.plan(retention: retention, existing: existing, leftOut: library.leftOut, now: now),
            source: list
        )
    }

    public var pinnedCount: Int {
        plan.pinboards.count
    }

    public var historyCount: Int {
        plan.history.count
    }

    public var hasPins: Bool {
        pinnedCount > 0
    }

    public func importCount(includingHistory: Bool) -> Int {
        plan.selectedCount(includingHistory: includingHistory)
    }

    /// Whether one Undo can take this import back.
    public func isUndoable(includingHistory: Bool) -> Bool {
        importCount(includingHistory: includingHistory) <= UndoPolicy.maxClipsPerEntry
    }
}
#endif
