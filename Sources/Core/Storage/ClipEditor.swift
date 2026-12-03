// SPDX-License-Identifier: MIT
import Foundation
import os
import SwiftData

/// An edit to a clip, done the one way the history is edited: change it, save with a rollback when the save fails (a
/// failed save left pending would ride along with the next unrelated one, ADR 0007), tell the person what failed, keep
/// the search row in step with the clip, and tell the shelf that what it filters on may have moved. The card and the
/// shelf used to spell that sequence out in a dozen places, three of them forgetting the rollback's message.
@MainActor
public struct ClipEditor: Equatable {
    public nonisolated static func == (lhs: ClipEditor, rhs: ClipEditor) -> Bool {
        lhs.identity == rhs.identity
    }

    private nonisolated let identity: ObjectIdentifier
    private let context: ModelContext
    private let historyStore: HistoryStore?
    private let report: (String.LocalizationValue, () throws -> Void) -> Void
    private let didEdit: () -> Void
    private let undoHistory: UndoHistory?
    private let learnedRules: LearnedRuleStore?
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "ClipEditor")

    /// - Parameters:
    ///   - report: runs a throwing step and shows the person the failure (`AppState.attempt`).
    ///   - didEdit: called after an edit that can change what a filter shows.
    public init(
        context: ModelContext,
        historyStore: HistoryStore?,
        report: @escaping (String.LocalizationValue, () throws -> Void) -> Void,
        didEdit: @escaping () -> Void,
        undoHistory: UndoHistory? = nil,
        learnedRules: LearnedRuleStore? = nil
    ) {
        identity = ObjectIdentifier(context)
        self.context = context
        self.historyStore = historyStore
        self.report = report
        self.didEdit = didEdit
        self.undoHistory = undoHistory
        self.learnedRules = learnedRules
    }

    /// Applies `change` to `item` and saves it. `refreshesRow` keeps the search text of the clip current;
    /// `changesFilter`
    /// tells the shelf to filter again.
    public func edit(
        _ item: ClipboardItem, refreshesRow: Bool = true, changesFilter: Bool = true, _ change: (ClipboardItem) -> Void
    ) {
        let before = undoHistory == nil ? nil : ClipFieldState(item)
        change(item)
        var saved = false
        report("Couldn\u{2019}t save the change") {
            try context.saveOrRollback()
            saved = true
        }
        if saved, let before, let edit = ClipEdit(id: item.id, before: before, after: ClipFieldState(item)) {
            undoHistory?.record(UndoEntry(.clipsEdited([edit])))
        }
        if saved { Self.forgetOutsideIfLocked([item]) }
        if refreshesRow { historyStore?.refreshRow(for: item) }
        if changesFilter { didEdit() }
    }

    /// A change the app derived rather than the person made (a fetched link preview, a content flag): saved the same
    /// way, with the rollback, but not remembered for Undo. A failed save is logged, and the person is told only when
    /// `reportsFailure` (the flag that blurs a card is a protection, a page title is not).
    public func applyDerived(
        to item: ClipboardItem, changesFilter: Bool = false, reportsFailure: Bool = false,
        _ change: (ClipboardItem) -> Void
    ) {
        change(item)
        do {
            try context.saveOrRollback()
        } catch {
            Self.logger.error("A derived change was not saved: \(error.localizedDescription, privacy: .public)")
            if reportsFailure { report("Couldn\u{2019}t save the change") { throw error } }
        }
        historyStore?.refreshRow(for: item)
        if changesFilter { didEdit() }
    }

    /// One edit to several clips (a card dragged to a new place), saved once and remembered as one action.
    public func edit(
        _ items: [ClipboardItem], refreshesRow: Bool = true, changesFilter: Bool = true,
        _ change: (ClipboardItem) -> Void
    ) {
        let before = undoHistory == nil ? [] : items.map { ClipFieldState($0) }
        items.forEach(change)
        var saved = false
        report("Couldn\u{2019}t save the change") {
            try context.saveOrRollback()
            saved = true
        }
        if saved, undoHistory != nil {
            let edits = zip(items, before).compactMap { ClipEdit(id: $0.id, before: $1, after: ClipFieldState($0)) }
            if !edits.isEmpty { undoHistory?.record(UndoEntry(.clipsEdited(edits))) }
        }
        if saved { Self.forgetOutsideIfLocked(items) }
        if refreshesRow { items.forEach { historyStore?.refreshRow(for: $0) } }
        if changesFilter { didEdit() }
    }

    /// Mark as Sensitive or Mark as Not Sensitive (ADR 0090). On a link it also teaches a site rule once the change is
    /// saved; the rule rides with the Undo step, so undoing the mark forgets it.
    public func toggleSensitive(_ item: ClipboardItem) {
        let before = ClipFieldState(item)
        let sensitive = !item.isNSFW
        item.isNSFW = sensitive
        var saved = false
        report("Couldn\u{2019}t save the change") {
            try context.saveOrRollback()
            saved = true
        }
        if saved {
            let change = lesson(markingSensitive: sensitive, item)
            let learned = learnedRules?.apply(change) == true ? change : .none
            if let edit = ClipEdit(id: item.id, before: before, after: ClipFieldState(item)) {
                undoHistory?.record(UndoEntry(.sensitivityMarked([edit], learned)))
            }
            Self.forgetOutsideIfLocked([item])
        }
        historyStore?.refreshRow(for: item)
        didEdit()
    }

    /// Mark as Sensitive or Not Sensitive on several clips: one save and one Undo step, with the site rules the links
    /// among them teach going back together (ADR 0090). A clip already in the wanted state is left alone.
    public func setSensitive(_ items: [ClipboardItem], to sensitive: Bool) {
        let changing = items.filter { $0.isNSFW != sensitive }
        guard !changing.isEmpty else { return }
        let before = changing.map { ClipFieldState($0) }
        changing.forEach { $0.isNSFW = sensitive }
        var saved = false
        report("Couldn\u{2019}t save the change") {
            try context.saveOrRollback()
            saved = true
        }
        if saved {
            var learned = LearnedRuleChange.none
            for item in changing {
                let change = lesson(markingSensitive: sensitive, item)
                guard learnedRules?.apply(change) == true else { continue }
                learned.added += change.added
                learned.removed += change.removed
            }
            let edits = zip(changing, before).compactMap { ClipEdit(id: $0.id, before: $1, after: ClipFieldState($0)) }
            if !edits.isEmpty { undoHistory?.record(UndoEntry(.sensitivityMarked(edits, learned))) }
            Self.forgetOutsideIfLocked(changing)
        }
        changing.forEach { historyStore?.refreshRow(for: $0) }
        didEdit()
    }

    private func lesson(markingSensitive sensitive: Bool, _ item: ClipboardItem) -> LearnedRuleChange {
        guard let learnedRules, learnedRules.learns, item.type == .url else { return .none }
        return LearnedSensitivityJudge.change(
            markingLink: item.displayPreviewText, sensitive: sensitive, rules: learnedRules.all(), at: .now,
            sourceAppName: item.sourceAppName
        )
    }

    /// A clip moved into a collection locked on this device leaves the last-item file, which `pesto` and AppleScript
    /// read without asking (ADR 0081).
    private static func forgetOutsideIfLocked(_ items: [ClipboardItem]) {
        let locked = LockedCollections.current()
        guard !locked.isEmpty else { return }
        for item in items where ShortcutClipSearch.isInLockedCollection(item, locked: locked) {
            LastItemStore.clear(ifItemID: item.id)
        }
    }

    /// For clips already changed and saved by the caller (a new collection's clips moved into it).
    public func refresh(_ items: [ClipboardItem]) {
        items.forEach { historyStore?.refreshRow(for: $0) }
        didEdit()
    }

    /// For an edit that was already saved by the caller (a tag added, a note typed in a popover that saves itself).
    public func refresh(_ item: ClipboardItem) {
        historyStore?.refreshRow(for: item)
        didEdit()
    }
}
