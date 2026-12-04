// SPDX-License-Identifier: MIT
import Foundation

/// The text the person selected in the app, which the keyboard offers to save as a clip (ADR 0105): as it is, without
/// the blank space around it, never blank and never over the size the keyboard reads a copy at. It is read from the
/// field each time and kept only by saving it.
public enum KeyboardSelection {
    public static let maxBytes = 2 * 1024 * 1024

    public static func saveable(_ selected: String?) -> String? {
        guard let trimmed = selected?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty, trimmed.utf8.count <= maxBytes else { return nil }
        return trimmed
    }
}
