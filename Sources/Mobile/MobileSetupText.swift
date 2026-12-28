// SPDX-License-Identifier: MIT
import PestoCore
import UIKit

@MainActor
enum MobileSetupText {
    static var isPad: Bool {
        UIDevice.current.userInterfaceIdiom == .pad
    }

    static func title(_ choice: SetupChoice, lockTitle: String) -> String {
        switch choice {
        case .historyLock: lockTitle
        case .addCopiesOnOpen: String(localized: "Add copies when Pesto opens")
        case .keyboardAndAutoFill: String(localized: "Keyboard & AutoFill")
        case .keyboardSavesAutomatically: String(localized: "Save automatically")
        case .linkPreviews: String(localized: "Load link previews")
        case .remoteCopies: String(localized: "Keep copies from other devices")
        case .retention: String(localized: "Keep clips for")
        case .backup: String(localized: "Back Up Now\u{2026}")
        case .sync: String(localized: "Sync with my other devices")
        default: ""
        }
    }

    static func caption(_ choice: SetupChoice) -> String {
        switch choice {
        case .addCopiesOnOpen:
            String(localized: """
            Pesto adds what you copied as soon as you open it. \(MobileOSName.current) asks you to allow each paste \
            unless Pesto is set to Allow in \(MobileOSName.current) Settings.
            """)
        case .keyboardAndAutoFill:
            String(localized: "Insert clips in any text field without leaving the app. Clips only, never passwords.")
        case .keyboardSavesAutomatically:
            String(localized: """
            Saves what you copy while Pesto\u{2019}s keyboard is open. \
            Needs Full Access and Paste set to Allow.
            """)
        case .linkPreviews:
            String(localized: """
            Link cards show the page\u{2019}s title and picture. The site sees your IP address; \
            Pesto never sends the clip.
            """)
        default:
            if isPad { padCaption(choice) } else { phoneCaption(choice) }
        }
    }

    private static func phoneCaption(_ choice: SetupChoice) -> String {
        switch choice {
        case .historyLock:
            String(localized: "Covers your history until you unlock it. Useful when you hand your iPhone to someone.")
        case .remoteCopies:
            String(localized: """
            Copies from your Mac or iPad arrive through Universal Clipboard. \
            Off keeps only what you copy on this iPhone.
            """)
        case .retention:
            String(localized: "Longer remembers more; shorter keeps less on this iPhone. Pinned clips are always kept.")
        case .backup:
            String(localized: "iPhone backs up only when you ask. One encrypted file you save in Files.")
        case .sync:
            String(localized: """
            The same history on this iPhone and your other devices, through a folder you choose. No server.
            """)
        default: ""
        }
    }

    private static func padCaption(_ choice: SetupChoice) -> String {
        switch choice {
        case .historyLock:
            String(localized: "Covers your history until you unlock it. Useful when you hand your iPad to someone.")
        case .remoteCopies:
            String(localized: """
            Copies from your Mac or iPhone arrive through Universal Clipboard. \
            Off keeps only what you copy on this iPad.
            """)
        case .retention:
            String(localized: "Longer remembers more; shorter keeps less on this iPad. Pinned clips are always kept.")
        case .backup:
            String(localized: "iPad backs up only when you ask. One encrypted file you save in Files.")
        case .sync:
            String(localized: """
            The same history on this iPad and your other devices, through a folder you choose. No server.
            """)
        default: ""
        }
    }

    static func evidence(_ evidence: SetupEvidence) -> String {
        switch evidence {
        case let .linksCopied(count):
            String(localized: "You copied \(count) links in the past two weeks.")
        case let .remoteCopiesSkipped(count):
            String(localized: "Pesto skipped \(count) copies from your other devices in the past two weeks.")
        case let .unprotectedClips(count):
            if isPad {
                String(localized: "\(count) clips you pinned or saved as snippets are only on this iPad.")
            } else {
                String(localized: "\(count) clips you pinned or saved as snippets are only on this iPhone.")
            }
        case let .addedByHand(count):
            String(localized: "You added \(count) copies with Paste in the past two weeks.")
        case let .copiedThenLeft(count):
            String(localized: "You copied from Pesto and switched apps \(count) times in the past two weeks.")
        case let .shelfFromMenuBar(count):
            String(localized: "You opened the shelf from the menu bar \(count) times in the past two weeks.")
        }
    }

    static func attention(_ attention: SetupAttention) -> String {
        switch attention {
        case .addCopiesBlocked:
            String(localized: "\(MobileOSName.current) stopped the last copy. Set Paste from Other Apps to Allow.")
        case .backupProblem: String(localized: "The last backup didn\u{2019}t finish. Open it to see why.")
        case .accessibilityMissing, .pasteAccessNeedsAttention: ""
        }
    }

    static func sectionTitle(_ section: SetupSection) -> String {
        switch section {
        case .capture: String(localized: "Capture")
        case .privacy: String(localized: "Privacy")
        case .otherDevices: String(localized: "Other devices")
        case .history: String(localized: "History")
        case .start: String(localized: "Start")
        }
    }
}
