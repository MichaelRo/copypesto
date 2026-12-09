// SPDX-License-Identifier: MIT
import Foundation

/// A text write made only over the revision a draft started from (ADR 0118). `written` carries the clip's content hash
/// after the write, read in the same turn of the storage actor, so the next draft starts from it.
public enum RevisedTextEdit: Equatable, Sendable {
    case written(TextEditOutcome, revision: String?)
    case stale
    case gone
}
