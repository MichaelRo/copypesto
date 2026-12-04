// SPDX-License-Identifier: MIT
import Foundation

/// Which title a card draws where (ADR 0094). The person's title is a label of their own and never replaces what the
/// clip says about itself: a link keeps its page title beside it. The one cover that hides it is the screen-share
/// cover (`CardConcealment.showsPersonTitle`).
public enum CardTitles {
    /// The title as drawn: trimmed, nil when blank.
    public static func clean(_ raw: String?) -> String? {
        guard let value = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty else { return nil }
        return value
    }

    /// The person's title when this card may show it, nil under the screen-share cover or Hide Clip Contents.
    public static func person(_ raw: String?, concealment: CardConcealment) -> String? {
        concealment.showsPersonTitle ? clean(raw) : nil
    }

    /// A link's two titles: the person's (a kicker above the content) and the page's own. A concealed card hides the
    /// page title, which is the page's content; the person's title is not secret and stays. `custom` is what
    /// `person(_:concealment:)` returned.
    public static func link(custom: String?, og: String?, concealed: Bool) -> (kicker: String?, pageTitle: String?) {
        (clean(custom), concealed ? nil : clean(og))
    }
}
