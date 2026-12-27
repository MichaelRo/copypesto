// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// Said before a button of backup or sync makes macOS ask for a password.
struct KeychainRequestWords: Equatable {
    enum Feature: CaseIterable {
        case backup
        case sync
    }

    let title: String
    let text: String

    init?(_ need: FeatureKeys.Need, for feature: Feature) {
        switch need {
        case .nothing: return nil
        case .unlock:
            title = String(localized: "Your keychain is locked")
            text = String(
                localized: """
                macOS will ask for its password, usually the one you log in with. Pesto never sees it. \
                macOS may ask once more after this.
                """
            )
        case let .approval(times):
            title = String(localized: "macOS will ask for your password")
            let why = switch feature {
            case .backup: String(localized: "Pesto needs the key to your backup.")
            case .sync: String(localized: "Pesto needs the keys it syncs with.")
            }
            let how = String(
                localized: """
                Type the password you use to log in to this Mac, then click Always Allow. Pesto never sees it. \
                If you click Allow instead, macOS will ask again.
                """
            )
            let count = times > 1 ? String(localized: "There are \(times) keys, and macOS asks for each.") : nil
            text = [why, count, how].compactMap(\.self).joined(separator: " ")
        }
    }
}
