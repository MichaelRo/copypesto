// SPDX-License-Identifier: MIT
import Foundation
import LocalAuthentication
import PestoCoreNetworking
import SwiftData
import Testing
import UIKit
@testable import PestoCore
@testable import PestoMobile

@Suite("The iPhone and iPad welcome is shown once, and asks for nothing the person cannot see", .serialized)
@MainActor
struct MobileWelcomeTests {
    private func state(
        _ defaults: UserDefaults, grants: Bool = true, available: Bool = true
    )
    -> MobileAppState {
        let state = MobileAppState(
            historyLock: MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: available, grants: grants),
                grace: AuthenticationGrace(),
                isEnabled: { defaults.value(for: Setting.biometricLockEnabled) }
            )
        )
        state.quickInsert = nil
        state.widget = nil
        return state
    }

    @Test("a first launch shows the welcome once, and a second launch does not")
    func whenFirstLaunch_thenShownOnce() {
        let defaults = ThrowawayDefaults.make()
        let state = state(defaults)

        state.presentWelcomeOnFirstLaunch(defaults: defaults, isLive: true)
        #expect(state.showsWelcome)
        #expect(state.welcomeIsFirstRun)
        #expect(defaults.value(for: Setting.welcomeShown))

        state.closeWelcome(defaults: defaults)
        #expect(!state.welcomeIsFirstRun)
        state.presentWelcomeOnFirstLaunch(defaults: defaults, isLive: true)
        #expect(!state.showsWelcome)
    }

    @Test("a new install opens clips on a tap; a device updated from an older version keeps copying")
    func whenTheFirstWelcomeShows_thenOnlyANewInstallStartsOnOpen() {
        let fresh = ThrowawayDefaults.make()
        state(fresh).presentWelcomeOnFirstLaunch(defaults: fresh, isLive: true)
        #expect(fresh.value(for: Setting.cardTapAction) == CardTapAction.open.rawValue)

        let updated = ThrowawayDefaults.make()
        updated.set(true, for: Setting.welcomeShown)
        state(updated).presentWelcomeOnFirstLaunch(defaults: updated, isLive: true)
        #expect(updated.value(for: Setting.cardTapAction) == CardTapAction.copy.rawValue)

        let chosen = ThrowawayDefaults.make()
        chosen.set(CardTapAction.copy.rawValue, for: Setting.cardTapAction)
        state(chosen).presentWelcomeOnFirstLaunch(defaults: chosen, isLive: true)
        #expect(chosen.value(for: Setting.cardTapAction) == CardTapAction.copy.rawValue)
    }

    @Test("a test or UI-test launch shows nothing unless it asks for the welcome")
    func whenNotLive_thenNotShownUnlessAsked() {
        let defaults = ThrowawayDefaults.make()
        let state = state(defaults)

        state.presentWelcomeOnFirstLaunch(defaults: defaults, isLive: false)
        #expect(!state.showsWelcome)
        #expect(!defaults.value(for: Setting.welcomeShown))

        defaults.set(true, for: Setting.uitestShowsWelcome)
        state.presentWelcomeOnFirstLaunch(defaults: defaults, isLive: false)
        #expect(state.showsWelcome)
    }

    @Test("a locked history shows no welcome and keeps it for the first unlocked launch")
    func whenLocked_thenNotShownAndNotUsedUp() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.biometricLockEnabled)
        let state = state(defaults)

        state.presentWelcomeOnFirstLaunch(defaults: defaults, isLive: true)

        #expect(!state.showsWelcome)
        #expect(!defaults.value(for: Setting.welcomeShown))
    }

    @Test("Show Welcome Screen shows it with the stored values and never applies defaults")
    func whenShownAgain_thenValuesUntouched() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.welcomeShown)
        let state = state(defaults)

        state.requestWelcomeAgain()
        #expect(state.takeWelcomeAgainRequest())
        #expect(!state.takeWelcomeAgainRequest())
        state.showWelcomeAgain()
        #expect(!state.welcomeIsFirstRun)

        let model = WelcomeModel(defaults: defaults, isFirstRun: state.welcomeIsFirstRun, isLive: true)
        model.goToNextStep()

        #expect(state.showsWelcome)
        #expect(!defaults.value(for: Setting.linkPreviews))
        #expect(!defaults.hasValue(for: Setting.keepsRemoteCopies))
        #expect(defaults.value(for: Setting.retentionDays) == 30)
    }

    @Test("new-install defaults apply when step two appears on first run, and not before")
    func whenStepTwoAppearsOnFirstRun_thenOnboardingDefaultsApply() {
        let defaults = ThrowawayDefaults.make()
        let model = WelcomeModel(defaults: defaults, isFirstRun: true, isLive: true)
        #expect(model.step == .keep)
        #expect(!defaults.hasValue(for: Setting.linkPreviews))
        #expect(!defaults.hasValue(for: Setting.keepsRemoteCopies))
        #expect(!defaults.hasValue(for: Setting.retentionDays))

        model.goToNextStep()

        #expect(model.step == .setup)
        #expect(defaults.value(for: Setting.linkPreviews))
        #expect(defaults.value(for: Setting.keepsRemoteCopies))
        #expect(defaults.value(for: Setting.retentionDays) == 90)
        #expect(defaults.value(for: Setting.onboardingDefaultsOffered))
    }

    @Test("a welcome skipped on step one leaves defaults off and prevents Show Welcome Screen from flipping them on")
    func whenSkippedOnStepOne_thenDefaultsStayOffEvenWhenReopened() {
        let defaults = ThrowawayDefaults.make()
        let state = state(defaults)
        let model = WelcomeModel(defaults: defaults, isFirstRun: true, isLive: true)
        state.presentWelcomeOnFirstLaunch(defaults: defaults, isLive: true)

        state.closeWelcome(defaults: defaults)

        #expect(model.step == .keep)
        #expect(!defaults.hasValue(for: Setting.linkPreviews))
        #expect(!defaults.value(for: Setting.linkPreviews))
        #expect(defaults.value(for: Setting.onboardingDefaultsOffered))

        state.showWelcomeAgain()
        let reopened = WelcomeModel(defaults: defaults, isFirstRun: state.welcomeIsFirstRun, isLive: true)
        reopened.goToNextStep()
        #expect(!defaults.value(for: Setting.linkPreviews))
        #expect(!defaults.hasValue(for: Setting.keepsRemoteCopies))
        #expect(defaults.value(for: Setting.retentionDays) == 30)
    }

    @Test("a stored answer is never overwritten, however often step two appears")
    func whenAnAnswerIsStored_thenStepTwoKeepsIt() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(false, for: Setting.linkPreviews)
        let model = WelcomeModel(defaults: defaults, isFirstRun: true, isLive: true)
        model.goToNextStep()
        #expect(!defaults.value(for: Setting.linkPreviews))

        defaults.set(true, for: Setting.linkPreviews)
        model.goToPreviousStep()
        defaults.set(false, for: Setting.linkPreviews)
        model.goToNextStep()
        #expect(!defaults.value(for: Setting.linkPreviews))
    }

    @Test("the two steps run keep then setup, and stop at both ends")
    func whenSteppingThrough_thenTheOrderHolds() {
        let model = WelcomeModel(defaults: ThrowawayDefaults.make(), isFirstRun: true, isLive: true)
        #expect(WelcomeModel.stepCount == 2)
        #expect(!model.canGoBack)
        model.goToPreviousStep()
        #expect(model.step == .keep)
        model.goToNextStep()
        #expect(model.step == .setup)
        #expect(model.canGoBack)
        model.goToNextStep()
        #expect(model.step == .setup)
        model.goToPreviousStep()
        #expect(model.step == .keep)
        #expect(!model.canGoBack)
    }

    @Test("turning the lock on asks first, and a refusal leaves it off")
    func whenAuthenticationIsRefused_thenTheLockStaysOff() async {
        let defaults = ThrowawayDefaults.make()
        let state = state(defaults, grants: false)

        let turnedOn = await state.turnOnHistoryLock(defaults: defaults)

        #expect(!turnedOn)
        #expect(!defaults.value(for: Setting.biometricLockEnabled))
        #expect(!state.historyLock.isEnabled)
    }

    @Test("turning on lock inside Welcome keeps it open, and subsequent lock events engage")
    func whenAuthenticationIsGrantedInWelcome_thenWelcomeStaysOpenAndLockEngagesLater() async {
        let defaults = ThrowawayDefaults.make()
        let clockBox = ClockBox(Date(timeIntervalSince1970: 1_800_000_000))
        let granted = MobileAppState(
            historyLock: MobileHistoryLock(
                authenticator: StubUserAuthenticator(available: true, grants: true),
                grace: AuthenticationGrace(),
                isEnabled: { defaults.value(for: Setting.biometricLockEnabled) },
                timeoutMinutes: { 5 }
            ),
            defaults: defaults,
            clock: { clockBox.now }
        )
        granted.quickInsert = nil
        granted.widget = nil
        granted.isActivated = true
        granted.presentWelcomeOnFirstLaunch(defaults: defaults, isLive: true)
        #expect(granted.showsWelcome)

        #expect(await granted.turnOnHistoryLock(defaults: defaults))
        #expect(defaults.value(for: Setting.biometricLockEnabled))
        #expect(granted.historyLock.isEnabled)
        #expect(granted.showsWelcome, "turning on lock inside Welcome must not kick the user to LockScreenView")
        #expect(!granted.isHistoryLocked, "fresh authentication just succeeded")

        // Leaving foreground past the timeout locks history and dismisses Welcome.
        granted.didLeaveForeground()
        clockBox.now = clockBox.now.addingTimeInterval(6 * 60)
        granted.lockDidBecomeActive()
        #expect(granted.isHistoryLocked)
        #expect(!granted.showsWelcome)

        // Device lock also engages immediately when lock was turned on in Welcome.
        let deviceDefaults = ThrowawayDefaults.make()
        let deviceState = state(deviceDefaults)
        deviceState.isActivated = true
        deviceState.presentWelcomeOnFirstLaunch(defaults: deviceDefaults, isLive: true)
        #expect(await deviceState.turnOnHistoryLock(defaults: deviceDefaults))
        deviceState.deviceDidLock()
        #expect(deviceState.isHistoryLocked)
        #expect(!deviceState.showsWelcome)

        let other = ThrowawayDefaults.make()
        let unavailable = state(other, available: false)
        #expect(await !unavailable.turnOnHistoryLock(defaults: other))
        #expect(!other.value(for: Setting.biometricLockEnabled))
    }

    @Test("locking history clears a waiting Show Welcome Screen request and blocks showWelcomeAgain")
    func whenHistoryLocks_thenWelcomeAgainRequestIsDroppedAndShowIsBlocked() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.biometricLockEnabled)
        let state = state(defaults)
        state.requestWelcomeAgain()

        state.lockHistory()
        #expect(!state.takeWelcomeAgainRequest())

        state.showWelcomeAgain()
        #expect(!state.showsWelcome)
    }

    @Test("link previews never fire while the welcome is open, and resume once it closes")
    func whenWelcomeIsOpen_thenLinkPreviewDoesNotLoadUntilWelcomeCloses() async throws {
        let defaults = ThrowawayDefaults.make()
        let state = state(defaults)
        let counter = FetchCounter()
        state.linkPreviewLoader = LinkPreviewLoader(
            fetch: { _ in
                await counter.increment()
                return URLPreviewResult(title: "Pesto", ogImageData: nil, faviconData: nil, siteName: nil)
            },
            isEnabled: { true }
        )
        let container = try ModelContainerSetup.makeInMemory()
        state.boot(openers: .init(clips: { container }, inMemory: { container }))
        state.presentWelcomeOnFirstLaunch(defaults: defaults, isLive: true)

        let item = ClipboardItem(
            type: .url,
            previewText: "https://copypesto.net",
            contentHash: UUID().uuidString,
            byteSize: 21,
            deviceID: "test",
            sequenceNumber: 1
        )
        container.mainContext.insert(item)

        let duringWelcome = await state.loadLinkPreview(for: item)
        #expect(!duringWelcome)
        #expect(await counter.calls == 0)

        state.closeWelcome(defaults: defaults)
        _ = await state.loadLinkPreview(for: item)
        #expect(await counter.calls == 1)
        #expect(item.ogTitle == "Pesto")
    }

    @Test(
        "clipboard offers stay suspended on cold-launch activate while Welcome is open, and offer once Welcome closes"
    )
    func whenWelcomeIsOpen_thenClipboardOfferDoesNotTriggerUntilWelcomeCloses() async throws {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.uitestShowsWelcome)
        let state = state(defaults)
        let container = try ModelContainerSetup.makeInMemory()
        state.boot(openers: .init(clips: { container }, inMemory: { container }))

        let pasteboard = UIPasteboard.withUniqueName()
        defer { UIPasteboard.remove(withName: pasteboard.name) }
        pasteboard.string = "hello from another app"

        await state.activate(pasteboard: pasteboard, defaults: defaults)
        #expect(state.showsWelcome)
        #expect(state.clipboardOfferCount == nil)
        #expect(!state.hasSupportedPasteboardContent)

        state.closeWelcome(defaults: defaults)
        await state.clipboardDidBecomeActive(pasteboard: pasteboard, defaults: defaults)
        #expect(state.clipboardOfferCount == pasteboard.changeCount)
        #expect(state.hasSupportedPasteboardContent)
    }

    @Test("Turn On Sync asks the library to open the flow once, and Done or Skip asks for nothing")
    func whenTurnOnSyncIsChosen_thenOneRequestIsLeft() {
        let defaults = ThrowawayDefaults.make()
        let state = state(defaults)

        state.closeWelcome(defaults: defaults)
        #expect(!state.takeSyncSetUpRequest())

        state.closeWelcome(startingSync: true, defaults: defaults)
        #expect(!state.showsWelcome)
        #expect(state.takeSyncSetUpRequest())
        #expect(!state.takeSyncSetUpRequest())
    }

    private func caption(_ biometry: LABiometryType, outside: Bool) -> String {
        DeviceAuthenticationWords.lockCaption(for: biometry, canAuthenticate: true, showsClipsOutside: outside)
    }

    @Test("the lock caption follows the device's biometry and keeps its promise while widgets and AutoFill stay empty")
    func whenBiometryDiffers_thenTheCaptionFollows() {
        let face = caption(.faceID, outside: false)
        let touch = caption(.touchID, outside: false)
        let none = caption(.none, outside: false)

        #expect(face.hasPrefix("Face ID before your clips show."))
        #expect(touch.hasPrefix("Touch ID before your clips show."))
        #expect(none.hasPrefix("Your passcode before your clips show."))
        #expect([face, touch, none]
            .allSatisfy {
                $0.hasSuffix("Widgets, AutoFill, and the Pesto keyboard stay empty while it\u{2019}s on.")
            })
    }

    @Test("the lock caption makes no promise about widgets once Settings shows clips there")
    func whenClipsShowOutside_thenTheCaptionDropsThePromise() {
        let caption = caption(.faceID, outside: true)

        #expect(caption == "Face ID before your clips show.")
    }

    @Test("a device with no passcode says why the lock cannot be switched on")
    func whenNothingCanAuthenticate_thenTheCaptionSaysWhatToDo() {
        for outside in [true, false] {
            let caption = DeviceAuthenticationWords.lockCaption(
                for: .none, canAuthenticate: false, showsClipsOutside: outside
            )
            #expect(caption == "Set a passcode in Settings to use the lock.")
        }
    }

    @Test("the lock engaging closes the welcome and drops a waiting sync request")
    func whenTheLockEngages_thenTheWelcomeClosesAndSyncDoesNotStart() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.biometricLockEnabled)
        let state = state(defaults)
        state.showsWelcome = true
        state.closeWelcome(startingSync: true, defaults: defaults)
        state.showsWelcome = true

        state.lockHistory()

        #expect(state.isHistoryLocked)
        #expect(!state.showsWelcome)
        #expect(!state.takeSyncSetUpRequest())
    }

    @Test("a sync request left while the history is locked starts nothing")
    func whenLocked_thenTheSyncRequestIsNotTaken() {
        let defaults = ThrowawayDefaults.make()
        defaults.set(true, for: Setting.biometricLockEnabled)
        let state = state(defaults)
        state.closeWelcome(startingSync: true, defaults: defaults)

        #expect(state.isHistoryLocked)
        #expect(!state.takeSyncSetUpRequest())
    }

    @Test("a swipe left goes on, a swipe right goes back, and both stop at the ends")
    func whenSwiped_thenTheStepMovesAndClamps() {
        let model = WelcomeModel(defaults: ThrowawayDefaults.make(), isFirstRun: true, isLive: true)

        model.swipe(.previous)
        #expect(model.step == .keep)
        model.swipe(.next)
        model.swipe(.next)
        #expect(model.step == .setup)
        model.swipe(.previous)
        #expect(model.step == .keep)
    }

    @Test("a swipe on to step two still applies new-install defaults")
    func whenSwipedToStepTwo_thenOnboardingDefaultsApply() {
        let defaults = ThrowawayDefaults.make()
        let model = WelcomeModel(defaults: defaults, isFirstRun: true, isLive: true)

        model.swipe(.next)

        #expect(defaults.value(for: Setting.linkPreviews))
        #expect(defaults.value(for: Setting.keepsRemoteCopies))
        #expect(defaults.value(for: Setting.retentionDays) == 90)
    }

    @Test("the welcome's markers are registered per device and start off")
    func whenRegistered_thenMarkersStartOff() {
        for key in [Setting.welcomeShown, Setting.autoFillTipShown] {
            #expect(key.defaultValue == false)
            #expect(Setting.allNames.contains(key.name))
        }
    }
}

private actor FetchCounter {
    var calls = 0

    func increment() {
        calls += 1
    }
}

@MainActor
private final class ClockBox {
    var now: Date

    init(_ now: Date) {
        self.now = now
    }
}
