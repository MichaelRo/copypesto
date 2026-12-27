// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

struct KeychainPageWords: Equatable {
    let title: String
    let lines: [String]
    /// Empty while macOS has the question.
    let button: String

    /// In the welcome the person may have no clips yet, so nothing is said about theirs.
    init(stage: KeyApproval.Stage, inWelcome: Bool = false) {
        switch stage {
        case .willAsk:
            title = String(localized: "macOS will ask for your password")
            lines = [Self.whyPassword, Self.whatToDo, Self.whatItSays]
            button = Self.goOn
        case .oneMoreStep:
            title = String(localized: "One more step")
            lines = [Self.unlocked, Self.whatToDo, Self.whatItSays]
            button = Self.goOn
        case .locked:
            title = String(localized: "Your keychain is locked")
            lines = [inWelcome ? Self.needsKey : Self.whyLocked, Self.unlockIt, Self.mayAskOnceMore]
            button = Self.goOn
        case .stillLocked:
            title = String(localized: "Your keychain is still locked")
            lines = [inWelcome ? Self.needsKey : Self.stillLocked, Self.unlockIt]
            button = Self.again
        case .unreachable:
            title = String(localized: "Pesto can\u{2019}t reach your keychain")
            lines = inWelcome ? [Self.needsKey] : [Self.whyLocked, Self.untouched]
            button = Self.again
        case .asking:
            title = String(localized: "Type your password, then click Always Allow")
            lines = [Self.allowAsksAgain]
            button = ""
        case .unlocking:
            title = String(localized: "Unlock your keychain in the macOS window")
            lines = [String(localized: "It is usually the password you use to log in to this Mac.")]
            button = ""
        case .refused:
            title = String(localized: "Your clips are still closed")
            lines = [Self.refused, Self.tryAgain]
            button = Self.again
        case .openForNow, .done:
            title = String(localized: "Your clips are open")
            lines = [Self.askedAgain]
            button = Self.goOn
        }
    }

    private static let goOn = String(localized: "Continue")
    private static let again = String(localized: "Try Again")
    private static let whyPassword = String(
        localized: """
        Pesto has changed since it first saved your clips, so macOS checks with you before opening them.
        """
    )
    private static let whatToDo = String(
        localized: """
        Type the password you use to log in to this Mac, then click Always Allow. Pesto never sees it.
        """
    )
    private static let whatItSays = String(
        localized: """
        macOS will mention \u{201C}confidential information\u{201D} and \u{201C}Pesto Encryption Key.\u{201D} That is \
        the key to your clips, nothing else.
        """
    )
    private static let allowAsksAgain = String(
        localized: "If you click Allow instead, macOS may ask for the same key again."
    )
    private static let unlocked = String(
        localized: """
        That worked. Your keychain is unlocked. Now macOS needs your OK for Pesto to use the key to your clips.
        """
    )
    private static let whyLocked = String(
        localized: "The key to your clips is in your keychain, and Pesto can\u{2019}t use it right now."
    )
    private static let needsKey = String(
        localized: """
        Pesto encrypts your clips with a key it keeps in your keychain, and it can\u{2019}t use it right now.
        """
    )
    private static let stillLocked = String(
        localized: "Pesto needs it to open your clips. Nothing was deleted."
    )
    private static let unlockIt = String(
        localized: """
        macOS will ask for the keychain\u{2019}s password, usually the one you log in with. Pesto never sees it.
        """
    )
    private static let mayAskOnceMore = String(localized: "macOS may ask once more after this.")
    private static let untouched = String(localized: "Your clips are still here, and nothing was deleted.")
    private static let refused = String(
        localized: """
        Nothing was deleted. Pesto can\u{2019}t show your clips or save new ones until you allow it.
        """
    )
    private static let tryAgain = String(
        localized: """
        When you\u{2019}re ready, click Try Again. macOS will ask for your password again.
        """
    )
    private static let askedAgain = String(
        localized: """
        macOS will ask again the next time Pesto opens. Click Always Allow then to stop that.
        """
    )
}
