// SPDX-License-Identifier: MIT
import Foundation

/// A Make Question that turns a clip into a snippet over the revision the window showed (ADR 0120). `converted` carries
/// the clip's content hash after the write, read in the same turn of the storage actor.
public enum RevisedSnippetConversion: Equatable, Sendable {
    case converted(revision: String?)
    case refused(SnippetConversion)
    case stale
    case gone
}
