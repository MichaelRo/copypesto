// SPDX-License-Identifier: MIT
import Foundation
import os
import PestoCore

/// Snippets in the library (ADR 0016): a snippet that asks for values is copied from a small sheet, and a text clip
/// can be made one in place (ADR 0016).
extension MobileAppState {
    private static let snippetLogger = Logger(subsystem: AppIdentity.logSubsystem, category: "MobileSnippets")

    /// Copies a snippet the sheet filled in, remembers the values (unless the person turned that off) and moves the
    /// clip to the front.
    @discardableResult
    func copyFilled(
        _ request: SnippetFillRequest, fills: SnippetFills, pastedClipboard: String, selectedText: String = ""
    )
    -> Bool {
        pendingFill = nil
        guard let item = historyStore?.item(for: request.id) else { return false }
        let text = request.expanded(
            fills: fills, pastedClipboard: pastedClipboard, selectedText: selectedText, at: clock()
        )
        if AppDefaults.store.value(for: Setting.rememberFillIns) {
            let memory = FillInMemory.remembered(from: fills, fields: request.plan.fields)
            let id = request.id
            Task {
                do {
                    try await storageService?.rememberFillIns(id: id, memory: memory)
                } catch {
                    Self.snippetLogger
                        .error("Remembering fill-ins failed: \(error.localizedDescription, privacy: .public)")
                }
            }
        }
        guard finishCopy(item, content: .text(text)) else { return false }
        Announcer.announce(String(localized: "Copied"))
        return true
    }

    /// Whether a clip offers Make Snippet… (ADR 0016): visible text or code, not a secret, not still being judged and
    /// not a snippet already; the Mac's Clip window asks the same question.
    func canMakeSnippet(_ item: ClipboardItem) -> Bool {
        TextEditPolicy.offersMakeSnippet(
            type: item.type, analysisPending: item.analysisPending, isSecret: item.sensitivityRaw != nil,
            isSnippet: item.isTemplate, concealment: secretReveal.concealment(for: item)
        ) && item.blob != nil
    }

    /// The on-device model's name for a question made from `selection` (ADR 0016), nil when it is off, unavailable,
    /// fails or is slower than `QuestionNaming.limit`: Make Question then names it by its kind.
    func nameQuestion(in text: String, selection: NSRange) async -> String? {
        guard aiAvailability().isAvailable else { return nil }
        return await QuestionNaming.name(in: text, selection: selection, using: questionNamer)
    }

    /// Make Question in a clip's card (ADR 0016): the selection, or a question at the caret, becomes `{{input:…}}`,
    /// named by the model, else by its kind, else *question*. In a snippet it is an edit of the draft, returned for the
    /// card to show; a clip that is not one yet becomes a snippet in one write over `revision`, carrying what was
    /// typed before, so one Undo takes it all back. `isStillAsked` says whether the draft is still the one asked
    /// about once the model answered. Nil when nothing was made.
    func makeQuestion(
        in item: ClipboardItem, text: String, revision: String, selection: NSRange,
        isStillAsked: @MainActor () -> Bool, willWrite: @MainActor () -> Void = {}
    ) async
        -> QuestionInsertion?
    {
        guard !isHistoryLockedNow(), canEditText(item) else { return nil }
        let fallback = String(localized: "question", comment: "The name of a question made from selected text")
        guard SnippetEditPolicy.makingQuestion(in: text, selection: selection, fallbackName: fallback) != nil else {
            tell(String(localized: "Select text outside a question to make one."), isProblem: true)
            return nil
        }
        let name = await nameQuestion(in: text, selection: selection)
        guard isStillAsked(), !isHistoryLockedNow(), let made = SnippetEditPolicy.makingQuestion(
            in: text, selection: selection, name: name, fallbackName: fallback
        ) else { return nil }
        if item.isPinned { return made }
        guard canMakeSnippet(item) else { return nil }
        willWrite()
        return await makeSnippet(item, text: made.text, revision: revision) ? made : nil
    }

    /// Make Question on the clip's card, with the draft being typed into it (`library`).
    func makeQuestion(
        of item: ClipboardItem, stored: String, selection: NSRange, in library: LibraryModel
    ) async
    -> QuestionInsertion? {
        await pendingTextEditSave?.value
        let asked = library.shownText(of: item.id, stored: stored)
        let revision = library.textEdit?.clipID == item.id ? library.textEdit?.revision : item.contentHash
        guard let revision else { return nil }
        // Read before anything is written: the conversion pins the clip.
        let wasSnippet = item.isPinned
        // The conversion writes the draft, so it is taken out first: focus leaving meanwhile must not save it too.
        var held: LibraryModel.TextEditSession?
        let made = await makeQuestion(
            in: item, text: asked, revision: revision, selection: selection,
            isStillAsked: { library.shownText(of: item.id, stored: stored) == asked },
            willWrite: { held = library.takeTextEdit(of: item.id) }
        )
        guard let made else {
            library.putBack(held)
            return nil
        }
        if wasSnippet {
            library.type(made.text, in: item.id, original: stored, revision: item.contentHash)
        }
        return made
    }

    private func makeSnippet(_ item: ClipboardItem, text: String, revision: String) async -> Bool {
        guard let service = storageService else { return false }
        let mark = service.undoHistory.recordedCount
        let before = TextArrival.drawnKey(of: item)
        do {
            let conversion = try await service.convertToSnippet(
                id: item.id, title: item.customTitle, text: text, ifStillAt: revision
            )
            let commit = TextEditPolicy.commit(for: conversion)
            if let refusal = commit.result.refusal {
                tell(refusal, isProblem: true)
                return false
            }
            await drawAgain(item, after: before)
            offerUndo(since: mark)
            clipWasKept()
            return true
        } catch {
            if let refusal = TextEditPolicy.policyRefusal(for: error) {
                tell(refusal, isProblem: true)
            } else {
                Self.snippetLogger.error("Making a snippet failed: \(error.localizedDescription, privacy: .public)")
                tell(String(localized: "Couldn\u{2019}t save the snippet."), isProblem: true)
            }
        }
        return false
    }

    @discardableResult
    func createSnippet(title: String?, text: String) async -> Bool {
        guard let service = unlockedStorage else { return false }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            tell(String(localized: "A snippet can\u{2019}t be empty."), isProblem: true)
            return false
        }
        let prepared = FillInParser.convertingAllVariables(in: text)
        let cleanTitle = Self.cleanedTitle(title)
        let mark = service.undoHistory.recordedCount
        do {
            guard let id = try await service.addSnippet(prepared, title: cleanTitle) else {
                tell(String(localized: "Couldn\u{2019}t save the snippet."), isProblem: true)
                return false
            }
            await waitForCreatedSnippet(id: id)
            textEdits += 1
            offerUndo(since: mark)
            clipWasKept()
            return true
        } catch let refusal as ClipSizePolicy.TooLarge {
            tell(refusal.message, isProblem: true)
        } catch {
            Self.snippetLogger.error("Creating a snippet failed: \(error.localizedDescription, privacy: .public)")
            tell(String(localized: "Couldn\u{2019}t save the snippet."), isProblem: true)
        }
        return false
    }

    private static func cleanedTitle(_ title: String?) -> String? {
        let trimmed = title?.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed?.isEmpty == false ? trimmed : nil
    }

    private func waitForCreatedSnippet(id: UUID) async {
        historyStore?.refresh()
        let deadline = ContinuousClock.now + .seconds(1)
        while ContinuousClock.now < deadline, historyStore?.item(for: id)?.isPinned != true {
            try? await Task.sleep(for: .milliseconds(20))
            historyStore?.refresh()
        }
    }
}
