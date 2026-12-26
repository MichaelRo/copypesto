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
    private let isLocked: () -> Bool
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "ClipEditor")

    /// - Parameters:
    ///   - report: runs a throwing step and shows the person the failure (`AppState.attempt`).
    ///   - didEdit: called after an edit that can change what a filter shows.
    ///   - isLocked: asked before every change a person makes, which is refused while the history is locked. A derived
    ///     change goes on: capture and its analysis write behind the lock.
    public init(
        context: ModelContext,
        historyStore: HistoryStore?,
        report: @escaping (String.LocalizationValue, () throws -> Void) -> Void,
        didEdit: @escaping () -> Void,
        undoHistory: UndoHistory? = nil,
        learnedRules: LearnedRuleStore? = nil,
        isLocked: @escaping () -> Bool
    ) {
        identity = ObjectIdentifier(context)
        self.context = context
        self.historyStore = historyStore
        self.report = report
        self.didEdit = didEdit
        self.undoHistory = undoHistory
        self.learnedRules = learnedRules
        self.isLocked = isLocked
    }

    private func isRefusedByLock() -> Bool {
        guard isLocked() else { return false }
        report("Couldn\u{2019}t save the change") { throw HistoryLockedError() }
        return true
    }

    /// Applies `change` to `item` and saves it. `refreshesRow` keeps the search text of the clip current;
    /// `changesFilter`
    /// tells the shelf to filter again. False when nothing was saved: the history is locked, or the save failed.
    @discardableResult
    public func edit(
        _ item: ClipboardItem, refreshesRow: Bool = true, changesFilter: Bool = true, _ change: (ClipboardItem) -> Void
    )
    -> Bool {
        guard !isRefusedByLock() else { return false }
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
        return saved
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
        guard !isRefusedByLock() else { return }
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

    /// Mark as Sensitive or Mark as Not Sensitive (ADR 0003). On a link it also teaches a site rule once the change is
    /// saved; the rule rides with the Undo step, so undoing the mark forgets it. A clip the person marks is covered in
    /// every content-filter mode (ADR 0003): `mode` is the one the person sees, so a clip the filter flagged but a
    /// Show mode left uncovered is offered, and takes, Mark as Sensitive.
    public func toggleSensitive(_ item: ClipboardItem, in mode: NSFWMode = NSFWMode.current()) {
        guard !isRefusedByLock() else { return }
        let before = ClipFieldState(item)
        let sensitive = !item.isCoveredByContentFilter(in: mode)
        write(sensitive: sensitive, to: item)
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
            Self.forgetOutsideIfCovered([item])
        }
        historyStore?.refreshRow(for: item)
        didEdit()
    }

    /// Mark as Sensitive or Not Sensitive on several clips: one save and one Undo step, with the site rules the links
    /// among them teach going back together (ADR 0003). A clip already in the wanted state is left alone.
    public func setSensitive(_ items: [ClipboardItem], to sensitive: Bool) {
        let changing = items.filter { sensitive ? !$0.isAlwaysCovered : $0.isNSFW }
        guard !changing.isEmpty, !isRefusedByLock() else { return }
        let before = changing.map { ClipFieldState($0) }
        changing.forEach { write(sensitive: sensitive, to: $0) }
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
            Self.forgetOutsideIfCovered(changing)
        }
        changing.forEach { historyStore?.refreshRow(for: $0) }
        didEdit()
    }

    /// Always Cover Clips from an App (ADR 0003): teaches the app rule, covers this clip with it, and keeps both in one
    /// Undo step. The one place a cover-app rule is taught from a clip, and only by that menu command. Nothing happens
    /// for a clip with no known app, or while learning is off.
    public func alwaysCoverClips(fromAppOf item: ClipboardItem) {
        guard let bundleID = item.sourceBundleID, !item.isRemote, let learnedRules, learnedRules.learns else { return }
        guard !isRefusedByLock() else { return }
        let before = ClipFieldState(item)
        write(sensitive: true, to: item)
        var saved = false
        report("Couldn\u{2019}t save the change") {
            try context.saveOrRollback()
            saved = true
        }
        if saved {
            let learned = learnedRules.coverApp(bundleID: bundleID, name: item.sourceAppName) ?? .none
            let edits = ClipEdit(id: item.id, before: before, after: ClipFieldState(item)).map { [$0] } ?? []
            if !edits.isEmpty || !learned.isEmpty {
                undoHistory?.record(UndoEntry(.sensitivityMarked(edits, learned)))
            }
            Self.forgetOutsideIfCovered([item])
        }
        historyStore?.refreshRow(for: item)
        didEdit()
    }

    /// The flag and the person's own mark go together: marking covers in every mode, unmarking lifts both.
    private func write(sensitive: Bool, to item: ClipboardItem) {
        item.isNSFW = sensitive
        item.updateMetadata { $0.alwaysCovered = sensitive ? true : nil }
    }

    private func lesson(markingSensitive sensitive: Bool, _ item: ClipboardItem) -> LearnedRuleChange {
        guard let learnedRules, learnedRules.learns, item.type == .url else { return .none }
        return LearnedSensitivityJudge.change(
            markingLink: item.displayPreviewText, sensitive: sensitive, rules: learnedRules.all(), at: .now,
            sourceAppName: item.sourceAppName
        )
    }

    /// A clip moved into a collection locked on this device leaves the last-item file, which `pesto` and AppleScript
    /// read without asking (ADR 0003).
    private static func forgetOutsideIfLocked(_ items: [ClipboardItem]) {
        let locked = LockedCollections.current()
        guard !locked.isEmpty else { return }
        for item in items where ShortcutClipSearch.isInLockedCollection(item, locked: locked) {
            LastItemStore.clear(ifItemID: item.id)
        }
    }

    /// A clip the person covered leaves the last-item file too, which `pesto` and AppleScript read without asking.
    private static func forgetOutsideIfCovered(_ items: [ClipboardItem]) {
        forgetOutsideIfLocked(items)
        for item in items where item.isAlwaysCovered {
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
