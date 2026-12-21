// SPDX-License-Identifier: MIT
import Foundation

/// What leaving the Clip window's text asks for (ADR 0016): nothing, a save, or the stored text put back in place of a
/// blank draft (a clip is never empty, so a cleared text is not a refusal).
public enum TextEditLeave: Equatable, Sendable {
    case nothing
    case save
    case restore
}

/// What a save from the Mac's Edit Text window came to: closed (saved, or nothing to save) or refused with words
/// for the person, shown in the window, which stays open.
public enum TextEditSaveResult: Equatable, Sendable {
    case saved
    case unchanged
    case refused(String)

    public var closesEditor: Bool {
        refusal == nil
    }

    public var refusal: String? {
        if case let .refused(words) = self { return words }
        return nil
    }
}

/// The Mac's rules around `StorageService.updateText` (ADR 0016): which card offers Edit Text, when Save is
/// ready, and how each refusal is said.
public enum TextEditPolicy {
    /// The editor holds the whole text in a text view on the main thread; past this a clip is not offered.
    public static let maxEditableBytes = 512 * 1024

    /// A covered card offers nothing, and a masked secret is edited only while its Show is running.
    /// `hasBlob` is evaluated last so non-editable kinds (pictures, files, >512 KB) never fault a SwiftData blob.
    public static func isOffered(
        type: ClipboardType,
        analysisPending: Bool,
        hasBlob: @autoclosure () -> Bool,
        byteSize: Int,
        concealment: CardConcealment
    )
    -> Bool {
        TextEditOutcome.isEditable(type: type, analysisPending: analysisPending)
            && byteSize <= maxEditableBytes
            && !concealment.isConcealed
            && hasBlob()
    }

    public static func canSave(original: String, draft: String) -> Bool {
        draft != original && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// Leaving the text (focus moving on, ⌘S, closing the window) saves only a real change (ADR 0016).
    public static func onLeave(original: String, draft: String) -> TextEditLeave {
        guard draft != original else { return .nothing }
        return draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? .restore : .save
    }

    /// A draft is written only over the content it was started from, so an edit that arrived meanwhile (sync, another
    /// window) is never overwritten. A clip that is gone has no current content.
    public static func mayWrite(startedAt revision: String, current: String?) -> Bool {
        current == revision
    }

    public static var staleResult: TextEditSaveResult {
        .refused(String(localized: "The clip changed while you were editing, so your edit wasn\u{2019}t saved."))
    }

    public static var goneResult: TextEditSaveResult {
        .refused(String(localized: "The clip was deleted, so your edit wasn\u{2019}t saved."))
    }

    public static func result(for write: RevisedTextEdit) -> TextEditSaveResult {
        switch write {
        case let .written(outcome, _): result(for: outcome)
        case .stale: staleResult
        case .gone: goneResult
        }
    }

    public static func result(for outcome: TextEditOutcome) -> TextEditSaveResult {
        switch outcome {
        case .saved: .saved
        case .unchanged: .unchanged
        case .empty: .refused(String(localized: "A clip can\u{2019}t be empty."))
        case .missing, .notText: .refused(String(localized: "This clip can\u{2019}t be edited."))
        }
    }

    /// Whether a clip offers Make Snippet (ADR 0016): text or code the person can see, not a secret, not still being
    /// judged and not a snippet already. The Mac's Clip window and the iPhone's menus ask the same question.
    public static func offersMakeSnippet(
        type: ClipboardType, analysisPending: Bool, isSecret: Bool, isSnippet: Bool, concealment: CardConcealment
    )
    -> Bool {
        (type == .text || type == .code) && !analysisPending && !isSecret && !isSnippet && !concealment.isConcealed
    }

    public static func snippetResult(for conversion: SnippetConversion) -> TextEditSaveResult {
        switch conversion {
        case .converted: .saved
        case .needsPlaceholder: .refused(String(localized: "Add a placeholder, such as {{date}}, to make a snippet."))
        case .notConvertible, .missing: .refused(String(localized: "This clip can\u{2019}t be made a snippet."))
        }
    }

    public struct Commit: Equatable, Sendable {
        public let result: TextEditSaveResult
        public let revision: String?

        public init(result: TextEditSaveResult, revision: String?) {
            self.result = result
            self.revision = revision
        }
    }

    /// What a revised Make Question (ADR 0016) came to, in the words a text save uses, with the clip's next revision.
    public static func commit(for conversion: RevisedSnippetConversion) -> Commit {
        switch conversion {
        case let .converted(revision): Commit(result: .saved, revision: revision)
        case let .refused(reason): Commit(result: snippetResult(for: reason), revision: nil)
        case .stale: Commit(result: staleResult, revision: nil)
        case .gone: Commit(result: goneResult, revision: nil)
        }
    }

    public static var lockedMessage: String {
        String(localized: "Your history is locked. Unlock it, then save again.")
    }

    public static var failedMessage: String {
        String(localized: "Couldn\u{2019}t save the change.")
    }

    /// Returns the user-facing refusal for a known policy error, or `nil` for an unexpected error that callers should
    /// log before falling back to `failedMessage`.
    public static func policyRefusal(for error: any Error) -> String? {
        if let refusal = error as? ClipSizePolicy.TooLarge { return refusal.message }
        if let refusal = error as? MediaAdmissionError { return refusal.localizedDescription }
        return nil
    }

    /// Maps any save error to user-facing refusal text, falling back to `fallback` (default `failedMessage`).
    public static func refusal(for error: any Error, fallback: String = failedMessage) -> String {
        policyRefusal(for: error) ?? fallback
    }
}
