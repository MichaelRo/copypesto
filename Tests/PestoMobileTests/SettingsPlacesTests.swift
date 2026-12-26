// SPDX-License-Identifier: MIT
import PestoCore
import Testing
@testable import PestoMobile

@MainActor
@Suite("Where a link into Settings lands on iPad")
struct SettingsPlacesTests {
    @Test("a page with its own row opens there, and a deeper page opens on top of the row it belongs to")
    func whenALinkIsFollowed_thenItsRowIsChosen() {
        for destination in LibraryModel.SettingsDestination.allCases {
            let place = SettingsPage.place(of: destination)
            switch destination {
            case .keyboard, .snippets: #expect(place.path.isEmpty)
            case .sync, .insights, .backup, .learnedRules, .setupReview: #expect(place.path == [destination])
            }
        }
        #expect(SettingsPage.place(of: .backup).page == .data)
        #expect(SettingsPage.place(of: .sync).page == .devices)
        #expect(SettingsPage.place(of: .learnedRules).page == .privacy)
    }
}

@Suite("Titles of the sync steps")
struct SyncFlowTitleTests {
    private static let longName = "Someone\u{2019}s Very Long MacBook Pro Name"

    @Test("a step that names a device asks in the page, and its bar keeps a title that fits between two buttons")
    func whenADeviceIsNamed_thenTheQuestionIsInThePage() {
        let title = SyncFlowTitle(
            flow: .allowScanned(name: Self.longName, nameInUse: false), pending: nil, device: .iPhone
        )

        #expect(title.question?.contains("Very Long MacBook Pro") == true)
        #expect(title.bar == "New Device")
    }

    @Test("no step has a bar title longer than the bar holds")
    func whenAnyStepIsShown_thenItsTitleFits() {
        let steps: [SyncFlow] = [
            .idle, .setUp, .joinOffer(thisMac: 1, group: 2), .iCloudKeychainOff, .needsKey,
            .pairing(words: [], approver: Self.longName), .enterRecoveryKey, .recoveryKey("key"), .failed("message"),
            .showingCode(payload: "", expiresAt: .now), .codeExpired, .codeScannedTwice, .waitingForPeer(role: .join),
            .waitingForPeer(role: .approve), .waitingForApproval(name: Self.longName),
            .allowScanned(name: Self.longName, nameInUse: true)
        ]
        for step in steps {
            let title = SyncFlowTitle(flow: step, pending: nil, device: .iPhone)
            #expect(title.bar.count <= 25, "\(title.bar)")
        }
    }
}
