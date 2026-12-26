// SPDX-License-Identifier: MIT

enum RestoreStep: CaseIterable {
    case choose
    case working
    case preview
    case done
    case failed

    /// Whether a backup opened in Finder may replace the file this step is about. A restore under way is finished
    /// first,
    /// and its result is read before another begins: over Settings the file waits for this sheet to close, and once a
    /// lost history was replaced, that window has nothing left to replace.
    var takesOpenedFile: Bool {
        switch self {
        case .choose, .preview, .failed: true
        case .working, .done: false
        }
    }
}
