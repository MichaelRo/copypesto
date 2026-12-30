// SPDX-License-Identifier: MIT
import Foundation
import SwiftData

/// What ⌘Z or ⇧⌘Z just did, for the banner and for VoiceOver.
public struct UndoOutcome: Equatable, Sendable {
    public enum Direction: Sendable { case undone, redone }

    public let label: UndoLabel
    public let direction: Direction

    public init(label: UndoLabel, direction: Direction) {
        self.label = label
        self.direction = direction
    }
}

/// Undo and redo (ADR 0008). Recording happens where the action does (`deleteItems`, `deleteCollection`,
/// `ClipEditor.edit`, the pin and shortcut functions); applying happens here, on the one writer.
extension StorageService {
    func undoSnapshots(of doomed: [ClipboardItem], survivors: [String: Set<UUID>]) -> [ClipSnapshot]? {
        let holdable = UndoPolicy.holdable(doomed)
        guard !holdable.isEmpty else { return nil }
        return holdable.map {
            var snapshot = ClipSnapshot(
                item: $0, linkPreviewFile: linkPreviews.sealedFile(for: $0.id),
                recognizedTextFile: recognizedTexts.sealedFile(for: $0.id)
            )
            snapshot.textAlsoHeldBy = survivors[$0.contentHash] ?? []
            return snapshot
        }
    }

    /// Undoes the newest action; nil when there is nothing to undo or the thing it acted on is gone.
    @discardableResult
    public func undo() throws -> UndoOutcome? {
        try step(take: undoHistory.takeUndo, undoing: true)
    }

    @discardableResult
    public func redo() throws -> UndoOutcome? {
        try step(take: undoHistory.takeRedo, undoing: false)
    }

    private func step(take: () -> UndoEntry?, undoing: Bool) throws -> UndoOutcome? {
        guard let entry = take() else { return nil }
        let applied: UndoEntry?
        do {
            applied = try apply(entry, undoing: undoing)
        } catch {
            if undoing { undoHistory.pushUndo(entry) } else { undoHistory.pushRedo(entry) }
            throw error
        }
        guard let applied else { return nil }
        if undoing { undoHistory.pushRedo(applied) } else { undoHistory.pushUndo(applied) }
        return UndoOutcome(label: applied.label, direction: undoing ? .undone : .redone)
    }

    /// Applies one entry in the direction asked and returns the entry to keep for the other direction (the same one,
    /// or for an addition the version that now holds what was removed). Nil when the thing it acted on is gone.
    private func apply(_ entry: UndoEntry, undoing: Bool) throws -> UndoEntry? {
        switch entry.kind {
        case let .clipsDeleted(snapshots):
            if undoing {
                try restore(snapshots)
            } else {
                try deleteItems(ids: snapshots.map(\.id), reason: .user, recordsUndo: false)
            }
            return entry
        case let .collectionDeleted(snapshot):
            return try (
                undoing ? restoreCollection(snapshot) : removeCollection(id: snapshot.id, recordsTombstone: true)
            ) ? entry : nil
        case let .clipsEdited(edits):
            return try applyEdits(edits, undoing: undoing) ? entry : nil
        case let .collectionsChanged(_, changes):
            return try applyCollectionChanges(changes, undoing: undoing) ? entry : nil
        case let .clipsAdded(added):
            return try applyAddition(added, undoing: undoing).map { UndoEntry(.clipsAdded($0)) }
        case let .snippetsMade(replacements):
            return try applyReplacements(replacements, undoing: undoing, kind: .made) ? entry : nil
        case let .textReplaced(replacements):
            return try applyReplacements(replacements, undoing: undoing, kind: .text) ? entry : nil
        case .sensitivityMarked, .secretChosen:
            return try applyChoice(entry, undoing: undoing) ? entry : nil
        case let .group(entries):
            return try applyGroup(entries, undoing: undoing)
        }
    }

    /// The members of one action, taken back in reverse order and done again in order.
    private func applyGroup(_ entries: [UndoEntry], undoing: Bool) throws -> UndoEntry? {
        var applied = false
        var kept: [UndoEntry] = []
        for member in undoing ? entries.reversed() : entries {
            if let result = try apply(member, undoing: undoing) {
                applied = true
                kept.append(result)
            } else {
                kept.append(member)
            }
        }
        return applied ? UndoEntry(.group(undoing ? kept.reversed() : kept)) : nil
    }

    /// A sensitivity choice goes back with what it taught (ADR 0003): undo forgets the rule, redo teaches it again.
    private func applyChoice(_ entry: UndoEntry, undoing: Bool) throws -> Bool {
        let change: LearnedRuleChange
        switch entry.kind {
        case let .sensitivityMarked(edits, taught):
            // A rule taught on a clip that was already covered has no edit: undoing still forgets the rule (ADR 0003).
            guard try applyEdits(edits, undoing: undoing) || (edits.isEmpty && !taught.isEmpty) else { return false }
            change = taught
        case let .secretChosen(replacements, taught, _):
            guard try applyReplacements(replacements, undoing: undoing, kind: .text, advancesTextVersion: false) else {
                return false
            }
            change = taught
        default:
            return false
        }
        // Undo always forgets what the choice taught; redo teaches it again only while learning is on.
        if undoing { learnedRules.apply(change.inverted) } else if learnedRules.learns { learnedRules.apply(change) }
        return true
    }

    // MARK: Clips

    private func restore(_ snapshots: [ClipSnapshot]) throws {
        let ids = snapshots.map(\.id)
        let hashes = snapshots.map(\.contentHash)
        let present = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
            predicate: #Predicate { ids.contains($0.id) || hashes.contains($0.contentHash) }
        ))
        let presentIDs = Set(present.map(\.id))
        let holders = Dictionary(grouping: present, by: \.contentHash).mapValues { Set($0.map(\.id)) }
        var restored: [ClipSnapshot] = []
        // A clip that holds the text and was not there beside this one is a copy made since: it stands for it.
        let restoredNow = clock()
        for snapshot in snapshots where !presentIDs.contains(snapshot.id)
            && (holders[snapshot.contentHash] ?? []).isSubset(of: snapshot.textAlsoHeldBy)
        {
            let item = snapshot.makeItem()
            item.updateMetadata { $0.restoredAt = restoredNow }
            if let slot = item.pinnedHotkeyIndex, try !clips(holding: slot).isEmpty { item.setShortcut(nil) }
            modelContext.insert(item)
            restored.append(snapshot)
        }
        let restoredIDs = restored.map(\.id)
        try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
            predicate: #Predicate { restoredIDs.contains($0.id) }
        )).forEach(modelContext.delete)
        StorageCachePurge.evictPlaintextMemos(for: restoredIDs)
        try ensureSnippetsCollection()
        try StoreMutationGate.withWriteLock(for: modelContainer) {
            try saveOrRollback()
        }
        for snapshot in restored {
            if let file = snapshot.linkPreviewFile { try? linkPreviews.restoreSealedFile(file, for: snapshot.id) }
            if let file = snapshot.recognizedTextFile { try? recognizedTexts.restoreSealedFile(file, for: snapshot.id) }
        }
        var newest = FetchDescriptor<ClipboardItem>(sortBy: [SortDescriptor(\.timestamp, order: .reverse)])
        newest.fetchLimit = 1
        if let top = try modelContext.fetch(newest).first, restoredIDs.contains(top.id) {
            mirrorToLastItemFile(top)
        }
    }

    private func clips(holding slot: Int, in context: ModelContext? = nil) throws -> [ClipboardItem] {
        try (context ?? modelContext)
            .fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.pinnedHotkeyIndex == slot }))
    }

    // MARK: Collections

    /// Deletes a collection and remembers it. Its clips keep their `collectionID`; undo puts the collection back.
    /// Returns false when there is no such collection.
    @discardableResult
    public func deleteCollection(id: UUID) throws -> Bool {
        guard let board = try pinboard(id: id) else { return false }
        let snapshot = PinboardSnapshot(board)
        modelContext.insert(syncCollectionTombstone(id: id))
        modelContext.delete(board)
        try StoreMutationGate.withWriteLock(for: modelContainer) {
            try saveOrRollback()
        }
        undoHistory.record(UndoEntry(.collectionDeleted(snapshot)))
        return true
    }

    private func removeCollection(id: UUID, recordsTombstone: Bool = false) throws -> Bool {
        guard let board = try pinboard(id: id) else { return false }
        if recordsTombstone { modelContext.insert(syncCollectionTombstone(id: id)) }
        modelContext.delete(board)
        try StoreMutationGate.withWriteLock(for: modelContainer) {
            try saveOrRollback()
        }
        return true
    }

    private func restoreCollection(_ snapshot: PinboardSnapshot) throws -> Bool {
        guard try pinboard(id: snapshot.id) == nil else { return false }
        let targetID = snapshot.id
        try modelContext.fetch(FetchDescriptor<DeletedItemTombstone>(
            predicate: #Predicate { $0.id == targetID }
        )).forEach(modelContext.delete)
        let names = try modelContext.fetch(FetchDescriptor<Pinboard>()).map(\.name)
        modelContext.insert(snapshot.makeBoard(named: CollectionNaming.uniqueName(snapshot.name, existing: names)))
        try StoreMutationGate.withWriteLock(for: modelContainer) {
            try saveOrRollback()
        }
        return true
    }

    func pinboard(id: UUID, in context: ModelContext? = nil) throws -> Pinboard? {
        var descriptor = FetchDescriptor<Pinboard>(predicate: #Predicate { $0.id == id })
        descriptor.fetchLimit = 1
        return try (context ?? modelContext).fetch(descriptor).first
    }

    // MARK: Collections changed (recorded by `CollectionStore`)

    private func applyCollectionChanges(_ changes: [CollectionChange], undoing: Bool) throws -> Bool {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        var applied = false
        for change in changes {
            let target = undoing ? change.before : change.after
            let existing = try pinboard(id: change.id, in: context)
            switch (existing, target) {
            case (nil, nil):
                continue
            case let (board?, nil):
                context.delete(board)
            case let (nil, snapshot?):
                let names = try context.fetch(FetchDescriptor<Pinboard>()).map(\.name)
                let name = CollectionNaming.uniqueName(snapshot.name, existing: names)
                context.insert(snapshot.makeBoard(named: name))
            case let (board?, snapshot?):
                snapshot.write(to: board)
            }
            applied = true
        }
        if applied {
            try context.saveOrRollback()
            modelContext.rollback()
        }
        return applied
    }

    // MARK: Additions

    /// Takes an addition back (its clips are removed, with no tombstone) or puts it back, and returns the entry in its
    /// new state. A clip that cannot be held (large, expiring) is never taken back: it could not be redone.
    private func applyAddition(_ added: AddedClips, undoing: Bool) throws -> AddedClips? {
        switch (added.state, undoing) {
        case let (.present(ids), true):
            let doomed = try modelContext.fetch(FetchDescriptor<ClipboardItem>(
                predicate: #Predicate { ids.contains($0.id) }
            ))
            guard !doomed.isEmpty || !added.boards.isEmpty else { return nil }
            let snapshots: [ClipSnapshot]
            if doomed.isEmpty {
                snapshots = []
            } else if let held = try undoSnapshots(of: doomed, survivors: survivingHolders(of: doomed)),
                      held.count == doomed.count
            {
                snapshots = held
            } else {
                return nil
            }
            if !doomed.isEmpty { try deleteItems(ids: doomed.map(\.id), reason: .undone, recordsUndo: false) }
            for board in added.boards {
                _ = try removeCollection(id: board.id)
            }
            return AddedClips(kind: added.kind, snapshots: snapshots, boards: added.boards)
        case let (.absent(snapshots), false):
            for board in added.boards {
                guard try pinboard(id: board.id) == nil else { continue }
                let names = try modelContext.fetch(FetchDescriptor<Pinboard>()).map(\.name)
                modelContext.insert(board.makeBoard(named: CollectionNaming.uniqueName(board.name, existing: names)))
            }
            try restore(snapshots)
            return AddedClips(kind: added.kind, ids: snapshots.map(\.id), boards: added.boards)
        default:
            return nil
        }
    }

    // MARK: Snippets

    enum ReplacementKind { case made, text }

    /// Remembers a clip whose text was replaced (made a snippet, or edited), from the snapshot taken before.
    func recordReplacement(of item: ClipboardItem, before: ClipSnapshot, kind: ReplacementKind) {
        let after = ClipSnapshot(item: item, linkPreviewFile: nil)
        guard before.isHoldable, after.isHoldable else { return }
        let replacement = [ClipReplacement(before: before, after: after)]
        let entry: UndoEntry.Kind = switch kind {
        case .made: .snippetsMade(replacement)
        case .text: .textReplaced(replacement)
        }
        undoHistory.record(UndoEntry(entry))
    }

    /// A text edit may go back to a text another clip holds (ADR 0016); a `.text` replacement also refreshes the
    /// clip's link preview and similarity entry.
    private func applyReplacements(
        _ replacements: [ClipReplacement], undoing: Bool, kind: ReplacementKind, advancesTextVersion: Bool = true
    ) throws
    -> Bool {
        var applied: [(ClipboardItem, ClipSnapshot)] = []
        for replacement in replacements {
            let id = replacement.id
            let target = undoing ? replacement.before : replacement.after
            var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let item = try modelContext.fetch(descriptor).first else { continue }
            let priorMetadata = item.metadata
            target.writeContent(to: item, in: modelContext)
            if kind == .made {
                item.isPinned = target.isPinned
                if !item.isPinned { item.setShortcut(nil) }
            }
            if !SyncJournal.isApplyingRemote, let syncClock = SyncJournal.clock(for: modelContainer) {
                let editStamp = syncClock.next()
                item.updateMetadata { metadata in
                    // Keep any note & causal note version that arrived or was edited after this snapshot was taken.
                    if priorMetadata.noteVersions != nil || priorMetadata.noteEditedClock != nil {
                        metadata.userNote = priorMetadata.userNote
                        metadata.noteEditedClock = priorMetadata.noteEditedClock
                        metadata.noteVersions = priorMetadata.noteVersions
                    }
                    if advancesTextVersion {
                        metadata.textEditedClock = editStamp.encoded
                        metadata.textVersions = SyncVersionVector.incremented(
                            priorMetadata.textVersions ?? [:], for: syncClock.deviceID
                        )
                    } else {
                        metadata.textEditedClock = priorMetadata.textEditedClock
                        metadata.textVersions = priorMetadata.textVersions
                    }
                }
                item.stampEdit(editStamp)
            }
            lastItemStore.clear(ifItemID: id)
            applied.append((item, target))
        }
        guard !applied.isEmpty else { return false }
        StorageCachePurge.clearPlaintextMemos()
        if kind == .made || applied.contains(where: \.0.isPinned) {
            try ensureSnippetsCollection()
            try pruneEmptySnippetsCollectionIfNeeded()
        }
        try StoreMutationGate.withWriteLock(for: modelContainer) {
            try saveOrRollback()
        }
        for (item, target) in applied {
            refreshReplacementSidecars(for: item, target: target, kind: kind)
        }
        return true
    }

    private func refreshReplacementSidecars(
        for item: ClipboardItem, target: ClipSnapshot, kind: ReplacementKind
    ) {
        if item.sensitivityRaw != nil {
            recognizedTexts.delete(ids: [item.id])
            ThumbnailService.invalidate(id: item.id)
            BarcodeDetector.invalidate(id: item.id)
        } else if item.type == .image {
            ThumbnailService.invalidate(id: item.id)
        }
        if let file = target.linkPreviewFile { try? linkPreviews.restoreSealedFile(file, for: item.id) }
        guard kind == .text else { return }
        if target.linkPreviewFile == nil { linkPreviews.delete(ids: [item.id]) }
        similarity.remove(item.id)
        if let text = item.blob?.decryptedText(), item.metadata.signature != nil,
           let signature = TextSignature.make(from: text)
        {
            similarity.insert(signature, for: item.id)
        }
    }

    // MARK: Edits

    /// Remembers edits a caller already made, from the state each clip was in before. Nothing is recorded for a clip
    /// that did not change.
    func recordEdits(_ before: [(item: ClipboardItem, state: ClipFieldState)]) {
        let edits = before.compactMap {
            ClipEdit(id: $0.item.id, before: $0.state, after: ClipFieldState($0.item))
        }
        if !edits.isEmpty { undoHistory.record(UndoEntry(.clipsEdited(edits))) }
    }

    private func applyEdits(_ edits: [ClipEdit], undoing: Bool) throws -> Bool {
        let context = ModelContext(modelContainer)
        context.autosaveEnabled = false
        var applied = false
        for edit in edits {
            let id = edit.id
            var descriptor = FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id })
            descriptor.fetchLimit = 1
            guard let item = try context.fetch(descriptor).first else { continue }
            try write(undoing ? edit.before : edit.after, fields: edit.fields, to: item, in: context)
            applied = true
        }
        if applied {
            try context.saveOrRollback()
            modelContext.rollback()
        }
        return applied
    }

    private func writeMetadata(_ state: ClipFieldState, fields: Set<ClipField>, to item: ClipboardItem) {
        guard !fields.isDisjoint(with: [.title, .note, .tags, .icon, .order, .mark, .sensitive]) else { return }
        let noteClock: SyncClock? = fields.contains(.note) && !SyncJournal.isApplyingRemote
            ? SyncJournal.clock(for: modelContainer) : nil
        item.updateMetadata { metadata in
            if fields.contains(.title) { metadata.customTitle = state.customTitle }
            if fields.contains(.note) {
                metadata.userNote = state.userNote
                if let noteClock {
                    metadata.noteEditedClock = noteClock.next().encoded
                    metadata.noteVersions = SyncVersionVector.incremented(
                        metadata.noteVersions ?? [:], for: noteClock.deviceID
                    )
                }
            }
            if fields.contains(.tags) { metadata.tags = state.tags }
            if fields.contains(.icon) { metadata.customSymbolName = state.customSymbolName }
            if fields.contains(.order) { metadata.collectionOrder = state.collectionOrder }
            if fields.contains(.mark) { metadata.mark = state.mark }
            if fields.contains(.sensitive) { metadata.alwaysCovered = state.alwaysCovered ? true : nil }
        }
    }

    private func write(
        _ state: ClipFieldState,
        fields: Set<ClipField>,
        to item: ClipboardItem,
        in context: ModelContext
    ) throws {
        writeMetadata(state, fields: fields, to: item)
        if fields.contains(.collection) { item.collectionID = state.collectionID }
        if fields.contains(.pinned) { item.isPinned = state.isPinned }
        if fields.contains(.shortcut) {
            if let slot = state.pinnedHotkeyIndex {
                for other in try clips(holding: slot, in: context) where other.id != item.id {
                    other.setShortcut(nil)
                }
            }
            item.setShortcut(state.pinnedHotkeyIndex)
        }
        if fields.contains(.sensitive) { item.isNSFW = state.isNSFW }
        if fields.contains(.expiry) { item.expiresAt = state.expiresAt }
    }
}
