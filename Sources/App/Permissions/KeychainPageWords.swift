// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

struct KeychainPageWords: Equatable {
    let title: String
    let lines: [String]
    /// Empty while macOS has the question.
    let button: String

    init(stage: KeyApproval.Stage, questions: Int = 1) {
        switch stage {
        case .willAsk:
            title = String(localized: "macOS will ask for your password")
            lines = [Self.whyPassword, questions > 1 ? Self.whatToDoTwice : Self.whatToDo]
            button = Self.goOn
        case .locked:
            title = String(localized: "Your keychain is locked")
            lines = [Self.whyLocked, Self.unlockIt]
            button = Self.goOn
        case .stillLocked:
            title = String(localized: "Your keychain is still locked")
            lines = [Self.stillLocked, Self.unlockIt]
            button = Self.again
        case .unreachable:
            title = String(localized: "Pesto can\u{2019}t reach your Keychain")
            lines = [Self.whyLocked, Self.untouched]
            button = Self.again
        case .asking:
            title = String(localized: "Click Always Allow in the macOS window")
            lines = [String(localized: "Enter your Mac login password there first.")]
            button = ""
        case .unlocking:
            title = String(localized: "Unlock your keychain in the macOS window")
            lines = [String(localized: "It is usually the password you log in to this Mac with.")]
            button = ""
        case .refused:
            title = String(localized: "Pesto can\u{2019}t open your clips yet")
            lines = [Self.refused, Self.whatToDo]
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
        Your clips are locked with a key in your Keychain. This copy of Pesto needs your OK to use it.
        """
    )
    private static let whatToDo = String(
        localized: """
        Enter your Mac login password there, then click Always Allow. The password goes to macOS. Pesto never sees it.
        """
    )
    private static let whatToDoTwice = String(
        localized: """
        Enter your Mac login password there, then click Always Allow. macOS asks once for each of Pesto\u{2019}s keys. \
        The password goes to macOS. Pesto never sees it.
        """
    )
    private static let whyLocked = String(
        localized: "Pesto keeps the key to your clips there, and it isn\u{2019}t available right now."
    )
    private static let stillLocked = String(
        localized: "Pesto needs it to open your clips. Nothing was deleted."
    )
    private static let unlockIt = String(
        localized: """
        macOS will ask for the keychain\u{2019}s password, usually the one you log in with. Pesto never sees it.
        """
    )
    private static let untouched = String(localized: "Your clips are still here, and nothing was deleted.")
    private static let refused = String(
        localized: "macOS didn\u{2019}t give Pesto its key. Your clips are still here, and nothing was deleted."
    )
    private static let askedAgain = String(
        localized: """
        macOS will ask again the next time Pesto opens. Click Always Allow then to stop that.
        """
    )
}
