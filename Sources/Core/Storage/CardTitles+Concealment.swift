// SPDX-License-Identifier: MIT
import Foundation

public extension CardTitles {
    /// The person's title when this card may show it, nil under the screen-share cover or Hide Clip Contents.
    static func person(_ raw: String?, concealment: CardConcealment) -> String? {
        concealment.showsPersonTitle ? clean(raw) : nil
    }
}
