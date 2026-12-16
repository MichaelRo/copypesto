// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

enum SetupChoiceText {
    static func title(_ choice: SetupChoice, lockTitle: String) -> String {
        if choice == .historyLock { return lockTitle }
        return startTitle(choice) ?? laterTitle(choice)
    }

    private static func startTitle(_ choice: SetupChoice) -> String? {
        switch choice {
        case .openShelf: String(localized: "Open the shelf")
        case .launchAtLogin: String(localized: "Launch Pesto at login")
        case .accessibility: String(localized: "Let Pesto paste for you")
        case .pasteAccess: String(localized: "Paste from Other Apps")
        case .updateChecks: String(localized: "Check for updates automatically")
        case .linkPreviews: String(localized: "Load link previews")
        case .remoteCopies: String(localized: "Keep copies from other devices")
        default: nil
        }
    }

    private static func laterTitle(_ choice: SetupChoice) -> String {
        switch choice {
        case .screenSharing: String(localized: "Hide clips during screen sharing")
        case .retention: String(localized: "Keep clips for")
        case .backup: String(localized: "Back up this Mac")
        case .sync: String(localized: "Sync with my other devices")
        case .addCopiesOnOpen: String(localized: "Add copies when Pesto opens")
        case .keyboardAndAutoFill: String(localized: "Keyboard & AutoFill")
        case .keyboardSavesAutomatically: String(localized: "Save automatically")
        default: ""
        }
    }

    static func caption(_ choice: SetupChoice, shortcut: String) -> String {
        switch choice {
        case .openShelf:
            String(localized: "Press \(shortcut) in any app to open the shelf. Change it if another app uses it.")
        case .launchAtLogin: String(localized: "Pesto keeps only what you copy while it runs.")
        case .accessibility:
            String(localized: """
            Pesto presses \u{2318}V in the app you were using. Without it, you press \u{2318}V yourself.
            """)
        case .pasteAccess:
            String(localized: "With Ask, macOS asks before Pesto saves each copy. With Deny, Pesto saves nothing new.")
        case .updateChecks: String(localized: "Asks copypesto.net for new versions; sends no clips.")
        case .historyLock: String(
                localized: "Covers your history until you unlock it. Useful when others use this Mac."
            )
        default: laterCaption(choice)
        }
    }

    private static func laterCaption(_ choice: SetupChoice) -> String {
        switch choice {
        case .linkPreviews:
            String(localized: """
            Link cards show the page\u{2019}s title and picture. The site sees your IP address; \
            Pesto never sends the clip.
            """)
        case .remoteCopies:
            String(localized: """
            Copies from your iPhone, iPad or another Mac arrive through Universal Clipboard. \
            Off keeps only what you copy on this Mac.
            """)
        case .screenSharing:
            String(localized: """
            Covers cards when Pesto sees a screen share. It can\u{2019}t see every app; \
            Hide Clip Contents always works.
            """)
        case .retention:
            String(localized: "Longer remembers more; shorter keeps less on this Mac. Pinned clips are always kept.")
        case .backup: String(
                localized: "One encrypted file in a folder you choose, to restore this Mac\u{2019}s history."
            )
        case .sync:
            String(localized: """
            The same history on this Mac and your other devices, through a folder you choose. No server.
            """)
        default: ""
        }
    }

    /// The one-line caption a row gets in Worth a look, where the evidence is the reason it is there.
    static func shortCaption(_ choice: SetupChoice) -> String {
        switch choice {
        case .openShelf: String(localized: "A shortcut opens it from any app.")
        case .accessibility: String(localized: "Pesto presses \u{2318}V for you.")
        case .pasteAccess: String(localized: "macOS decides whether Pesto sees your copies.")
        case .linkPreviews: String(localized: "Pesto never sends the clip.")
        case .remoteCopies: String(localized: "Through Universal Clipboard.")
        case .backup: String(localized: "One encrypted file in a folder you choose.")
        default: ""
        }
    }

    static func evidence(_ evidence: SetupEvidence) -> String {
        switch evidence {
        case let .shelfFromMenuBar(count):
            String(localized: "You opened the shelf from the menu bar \(count) times in the past two weeks.")
        case let .linksCopied(count):
            String(localized: "You copied \(count) links in the past two weeks.")
        case let .remoteCopiesSkipped(count):
            String(localized: "Pesto skipped \(count) copies from your other devices in the past two weeks.")
        case let .unprotectedClips(count):
            String(localized: "\(count) clips you pinned or saved as snippets are only on this Mac.")
        case let .addedByHand(count):
            String(localized: "You added \(count) copies with Paste in the past two weeks.")
        case let .copiedThenLeft(count):
            String(localized: "You copied from Pesto and switched apps \(count) times in the past two weeks.")
        }
    }

    static func attention(_ attention: SetupAttention) -> String {
        switch attention {
        case .accessibilityMissing: String(localized: "Accessibility is off, so you press \u{2318}V yourself.")
        case .pasteAccessNeedsAttention: String(localized: "macOS is set to ask or deny. Set it to Allow.")
        case .backupProblem: String(localized: "The last backup didn\u{2019}t finish. Open it to see why.")
        case .addCopiesBlocked: String(localized: "iOS stopped the last copy. Set Paste from Other Apps to Allow.")
        }
    }

    static func sectionTitle(_ section: SetupSection) -> String {
        switch section {
        case .start: String(localized: "Start")
        case .privacy: String(localized: "Privacy")
        case .history: String(localized: "History")
        case .capture: String(localized: "Capture")
        case .otherDevices: String(localized: "Other devices")
        }
    }
}
