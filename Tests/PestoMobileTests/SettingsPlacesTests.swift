// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing
@testable import PestoMobile

@MainActor
@Suite("Where Settings is, on iPhone and iPad")
struct SettingsPlacesTests {
    private typealias Destination = LibraryModel.SettingsDestination

    @Test("a link opens its own row on iPad, or its page on top of the row it belongs to", arguments: [
        (LibraryModel.SettingsDestination.keyboard, SettingsPage.keyboard, false), (.snippets, .snippets, false),
        (.keyboardCollections, .keyboard, true), (.sync, .devices, true), (.insights, .data, true),
        (.backup, .data, true), (.learnedRules, .privacy, true), (.setupReview, .support, true)
    ])
    func whenALinkIsFollowed_thenItsRowIsChosen(
        destination: LibraryModel.SettingsDestination, page: SettingsPage, isDeeper: Bool
    ) {
        let place = SettingsPlace(destination)

        #expect(place.page == page)
        #expect(place.path == (isDeeper ? [destination] : []))
        #expect(place.listPath.last == destination)
    }

    @Test("every page reads the same after a change to the iPhone's layout and back")
    func whenTheLayoutChanges_thenThePageStays() {
        for destination in Destination.allCases {
            let place = SettingsPlace(destination)
            var other = SettingsPlace()
            other.listPath = place.listPath
            #expect(other == place, "\(destination)")
        }
    }

    @Test("going back to the iPhone's list leaves no page to open on iPad")
    func whenTheListIsShown_thenNoPageStays() {
        var place = SettingsPlace(.keyboardCollections)
        #expect(place.listPath == [.keyboard, .keyboardCollections])

        place.listPath.removeLast()
        #expect(place == SettingsPlace(.keyboard))

        place.listPath = []
        #expect(place == SettingsPlace())
    }

    @Test("choosing a row starts at its first page")
    func whenARowIsChosen_thenItsPathIsEmpty() {
        var place = SettingsPlace(.backup)
        place.choose(.data)
        #expect(place.page == .data && place.path.isEmpty)
    }

    @Test("the same link followed twice opens its page twice, and opening Settings plainly starts at the top")
    func whenALinkRepeats_thenItWorksAgain() {
        let library = LibraryModel()
        library.openSettings(at: .keyboard)
        library.settingsPlace.choose(.data)

        library.openSettings(at: .keyboard)
        #expect(library.settingsPlace == SettingsPlace(.keyboard))

        library.openSettings()
        #expect(library.settingsPlace == SettingsPlace())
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

    @Test("a device that scanned this one's code is named in the page while its answer is awaited")
    func whenADeviceScannedThisCode_thenItIsNamed() {
        let request = SyncJoinRequest(
            deviceID: "ipad", name: Self.longName, keys: SyncDeviceKeys.generate().publicKeys,
            vaultID: Data(count: 16), approverKeyID: "", createdAt: .now
        )
        let showing = SyncFlow.showingCode(payload: "code", expiresAt: .now)

        let scanned = SyncFlowTitle(
            flow: showing, pending: SyncPendingJoin(request: request, words: [], byCode: true), device: .iPhone
        )
        #expect(scanned.question?.contains("Very Long MacBook Pro") == true)
        #expect(scanned.bar == "New Device")

        let byWords = SyncFlowTitle(
            flow: showing, pending: SyncPendingJoin(request: request, words: [], byCode: false), device: .iPhone
        )
        #expect(byWords.question == nil, "a request answered by comparing words does not take over the code page")
        #expect(byWords.bar == "Pairing Code")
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
