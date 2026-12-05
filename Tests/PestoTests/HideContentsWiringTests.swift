// SPDX-License-Identifier: MIT
import Foundation
import PestoCore
import Testing
@testable import Pesto

extension HostedGlobals {
    @Suite("HideContentsWiring", .serialized)
    @MainActor
    final class HideContentsWiringTests {
        @Test("toggling Hide Clip Contents clears revealed secrets generation and activates CardConcealment")
        func whenHideContentsToggled_thenRevealedSecretClearsAndCardConcealmentActivates() {
            let delegate = AppDelegate()
            let state = delegate.appState

            #expect(!state.isContentHiddenManually)
            #expect(!state.isContentCovered(screenSharingPrivacy: false))

            delegate.statusToggleContentHidden()

            #expect(state.isContentHiddenManually)
            let covered = state.isContentCovered(screenSharingPrivacy: false)
            #expect(covered)

            let card = ClipboardCard(
                item: ClipboardItem(
                    type: .text,
                    previewText: "••••1234",
                    sensitivity: .apiKey,
                    contentHash: UUID().uuidString,
                    byteSize: 12,
                    deviceID: "test",
                    sequenceNumber: 1
                ),
                isPrivacyBlurred: covered,
                hideSecretsGeneration: 1
            )
            #expect(card.isCoveredForPrivacy)
            #expect(card.concealment.isConcealed)
            #expect(!card.concealment.allowsDecode)
            #expect(!card.concealment.allowsHoverDetail)
            #expect(!card.concealment.allowsQuickLook)
            #expect(!card.concealment.allowsAIActions)
            #expect(!card.concealment.allowsDrag)
            #expect(card.revealedSecret == nil)

            delegate.statusToggleContentHidden()
            #expect(!state.isContentHiddenManually)
        }

        @Test("Stack HUD hides preview when screen sharing or manual cover is active and updates live")
        func whenStackIsCovered_thenStackHUDReflectsCoverOnShowAndLive() {
            let previousPrivacy = AppDefaults.store.value(for: Setting.screenSharingPrivacy)
            defer { AppDefaults.store.set(previousPrivacy, for: Setting.screenSharingPrivacy) }

            let delegate = AppDelegate()
            let state = delegate.appState
            let stack = PasteStack(items: [
                PasteStack.Item(previewText: "secret clip", payloadKind: .text("secret clip")),
                PasteStack.Item(previewText: "second clip", payloadKind: .text("second clip"))
            ])

            AppDefaults.store.set(true, for: Setting.screenSharingPrivacy)
            state.isScreenBeingShared = true
            delegate.stackHUDController.show(
                stack: stack, pastesWithCommandV: true, isCovered: delegate.isContentCoveredNow
            )
            defer { delegate.stackHUDController.hide() }

            #expect(delegate.stackHUDController.viewModel.isCovered)

            state.isScreenBeingShared = false
            #expect(!delegate.stackHUDController.viewModel.isCovered)

            delegate.statusToggleContentHidden()
            #expect(delegate.stackHUDController.viewModel.isCovered)

            delegate.statusToggleContentHidden()
            #expect(!delegate.stackHUDController.viewModel.isCovered)

            state.isScreenBeingShared = true
            #expect(delegate.stackHUDController.viewModel.isCovered)
            AppDefaults.store.set(false, for: Setting.screenSharingPrivacy)
            delegate.applyScreenShareSetting()
            #expect(!delegate.stackHUDController.viewModel.isCovered)
        }
    }
}
