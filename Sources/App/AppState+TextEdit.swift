// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore
import Synchronization

/// The one way the Mac saves a clip's new text (ADR 0048, ADR 0050): Core seals and judges it again and records one
/// Undo; this says what happened in words the Edit Text window shows, and offers Undo on the shelf.
extension AppState {
    private static let textEditLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "TextEdit")

    /// The Clip window's save (ADR 0118): written only over `revision` when one is given, and the clip's content hash
    /// after it comes back as the revision the next save starts from.
    func saveEditedText(id: UUID, text: String, revision: String?) async -> TextEditCommit {
        func refused(_ words: String) -> TextEditCommit {
            TextEditCommit(result: .refused(words), revision: nil)
        }
        guard let service = storageService else { return refused(TextEditPolicy.failedMessage) }
        guard await unlockForWindowSave() else { return refused(TextEditPolicy.lockedMessage) }
        let mark = service.undoHistory.recordedCount
        let before = shownContentHashes(of: [id])
        let result: TextEditSaveResult
        var next: String?
        do {
            if let revision {
                let write = try await service.updateText(id: id, text: text, ifStillAt: revision)
                if case let .written(_, revision) = write { next = revision }
                result = TextEditPolicy.result(for: write)
            } else {
                result = try await TextEditPolicy.result(for: service.updateText(id: id, text: text))
            }
        } catch let refusal as ClipSizePolicy.TooLarge {
            return refused(refusal.message)
        } catch {
            Self.textEditLogger.error("Editing a clip failed: \(error.localizedDescription, privacy: .public)")
            return refused(TextEditPolicy.failedMessage)
        }
        if result == .saved {
            offerUndo(since: mark)
            Task { await redrawWhenTextArrives(changedFrom: before) }
        }
        return TextEditCommit(result: result, revision: next)
    }

    /// Make Question on a clip that is not pinned (ADR 0120): the clip becomes a snippet in place over the revision the
    /// window showed, as one Undo that takes back the text, the title and the pin together.
    func makeClipASnippet(id: UUID, title: String, text: String, revision: String) async -> TextEditCommit {
        func refused(_ words: String) -> TextEditCommit {
            TextEditCommit(result: .refused(words), revision: nil)
        }
        guard let service = storageService else { return refused(TextEditPolicy.failedMessage) }
        guard await unlockForWindowSave() else { return refused(TextEditPolicy.lockedMessage) }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let mark = service.undoHistory.recordedCount
        let before = shownContentHashes(of: [id])
        let conversion: RevisedSnippetConversion
        do {
            conversion = try await service.convertToSnippet(
                id: id, title: trimmed.isEmpty ? nil : trimmed, text: text, ifStillAt: revision
            )
        } catch let refusal as ClipSizePolicy.TooLarge {
            return refused(refusal.message)
        } catch {
            Self.textEditLogger.error("Making a snippet failed: \(error.localizedDescription, privacy: .public)")
            return refused(TextEditPolicy.failedMessage)
        }
        let commit = TextEditPolicy.commit(for: conversion)
        if commit.result == .saved {
            offerUndo(since: mark)
            Task { await redrawWhenTextArrives(changedFrom: before) }
        }
        return commit
    }

    /// The on-device model's name for a question made from `selection` (ADR 0120), or nil when the model is
    /// unavailable, fails or takes longer than `questionNamingLimit`: Make Question then names it by its kind.
    nonisolated static func questionName(
        in text: String, selection: NSRange,
        using complete: @escaping SnippetNaming.Completion = AIActionCoordinator.onDevice,
        limit: Duration = questionNamingLimit
    ) async
    -> String? {
        let ask = QuestionNaming.request(in: text, selection: selection)
        // Not a task group: a group waits for every child before it returns, so a model call that ignores cancellation
        // would hold Make Question for as long as it ran. The first of the answer and the limit resumes; the other is
        // cancelled and ignored.
        let answer = Mutex<CheckedContinuation<String?, Never>?>(nil)
        let finish: @Sendable (String?) -> Void = { name in
            answer.withLock { waiting in
                waiting?.resume(returning: name)
                waiting = nil
            }
        }
        var racers: [Task<Void, Never>] = []
        let name = await withCheckedContinuation { continuation in
            answer.withLock { $0 = continuation }
            racers = [
                Task { await finish((try? complete(ask.system, ask.message)).flatMap(QuestionNaming.name(fromAnswer:)))
                },
                Task {
                    try? await Task.sleep(for: limit)
                    finish(nil)
                }
            ]
        }
        racers.forEach { $0.cancel() }
        return name
    }

    nonisolated static let questionNamingLimit = Duration.seconds(2)

    /// The window keeps the draft: a save asks for the unlock, and goes on once it is given.
    private func unlockForWindowSave() async -> Bool {
        checkAndApplyBiometricLock(closesTextEditor: false)
        if isHistoryLocked { await performBiometricUnlock() }
        return !isHistoryLocked
    }

    /// What the shelf shows of the given clips (`TextArrival.drawnKey`), before a change that must be drawn.
    func shownContentHashes(of ids: [UUID]) -> [UUID: String] {
        var hashes: [UUID: String] = [:]
        for id in ids {
            if let item = historyStore?.item(for: id), item.modelContext != nil, !item.isDeleted {
                hashes[id] = TextArrival.drawnKey(of: item)
            }
        }
        return hashes
    }

    /// The storage actor's save reaches the main context's copy of a clip a moment later, and neither that merge nor
    /// the history following the save redrew the card (seen on the shelf after ⌘Z). Once every changed clip's copy
    /// holds its new content, or is gone (two seconds at most), the history is read again, for the search text, and
    /// `textEditGeneration` makes the shelf give the card a new identity.
    func redrawWhenTextArrives(changedFrom hashes: [UUID: String]) async {
        guard let historyStore, !hashes.isEmpty else { return }
        let deadline = ContinuousClock.now + .seconds(2)
        while ContinuousClock.now < deadline, !TextArrival.hasArrived(hashes, current: { id in
            historyStore.item(for: id)
                .flatMap { $0.modelContext == nil || $0.isDeleted ? nil : TextArrival.drawnKey(of: $0) }
        }) {
            try? await Task.sleep(for: .milliseconds(20))
        }
        historyStore.refresh()
        textEditGeneration += 1
    }
}
