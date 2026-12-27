// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import Testing
@testable import Pesto

@Suite("WelcomePractice")
@MainActor
struct WelcomePracticeTests {
    @Test("a clip lands only while the practice page shows")
    func whenThePageIsGone_thenNothingLands() {
        let practice = WelcomePractice()

        practice.land(.text("early"))
        practice.pick()
        #expect(practice.text.isEmpty)
        #expect(!practice.hasLanded)
        #expect(!practice.hasPicked)

        practice.appear()
        practice.land(.text("Toast the pine nuts"))
        #expect(practice.text == "Toast the pine nuts")
        #expect(practice.hasLanded)
    }

    @Test("closing the page forgets the clip that landed, which may be a real one")
    func whenThePageCloses_thenNothingIsKept() {
        let practice = WelcomePractice()
        practice.appear()
        practice.noteCopied()
        practice.pick()
        practice.land(.text("a real password"))

        practice.disappear()

        #expect(practice.text.isEmpty)
        #expect(!practice.hasCopied)
        #expect(!practice.hasPicked)
        #expect(!practice.hasLanded)
        practice.land(.text("late"))
        #expect(practice.text.isEmpty)
    }

    @Test("a plain Command-V fills the field and claims nothing; after a pick in the shelf it finishes the page")
    func whenPastedByHand_thenOnlyAPickCounts() {
        let practice = WelcomePractice()
        practice.appear()

        practice.paste(.text("sample"))
        #expect(practice.text == "sample")
        #expect(!practice.hasLanded)

        practice.pick()
        practice.paste(.text("sample"))
        #expect(practice.hasLanded)
    }

    @Test("when the permission changes the page starts over, and the sample stays copied")
    func whenThePermissionChanges_thenItStartsOver() {
        let practice = WelcomePractice()
        practice.appear()
        practice.noteCopied()
        practice.pick()
        practice.paste(.text("sample"))

        practice.startOver()

        #expect(practice.isShowing)
        #expect(practice.hasCopied)
        #expect(practice.text.isEmpty)
        #expect(!practice.hasPicked)
        #expect(!practice.hasLanded)
    }

    @Test("a picture lands with nothing to show, also over older text, and the page says so")
    func whenAPictureLands_thenItIsSaid() {
        let practice = WelcomePractice()
        practice.appear()
        practice.land(.text("words"))

        practice.land(.withoutText)
        #expect(practice.hasLanded)
        #expect(practice.received == .withoutText)
        #expect(practice.text.isEmpty)

        practice.land(.text("words"))
        #expect(practice.received == .text("words"))
    }

    @Test("a secret arrives without being shown")
    func whenACoveredClipLands_thenItsTextIsNotKept() {
        let practice = WelcomePractice()
        practice.appear()
        practice.land(.text("words"))

        practice.land(.covered)

        #expect(practice.hasLanded)
        #expect(practice.received == .covered)
        #expect(practice.text.isEmpty)
    }

    @Test("a clip is the page's only with the page in front and no other app waiting for it")
    func whenAClipIsPicked_thenThePageTakesItOnlyInFront() {
        let practice = WelcomePractice()
        #expect(!practice.takesClip(hasTarget: false, isInFront: true))

        practice.appear()
        #expect(practice.takesClip(hasTarget: false, isInFront: true))
        #expect(!practice.takesClip(hasTarget: true, isInFront: true))
        #expect(!practice.takesClip(hasTarget: false, isInFront: false), "Settings or an editor is in front")
    }

    @Test("for VoiceOver and Switch Control the page opens at its heading, not in the field")
    func whenTheKeyboardIsNotTaken_thenNoFocusIsAsked() {
        let practice = WelcomePractice()
        practice.appear(takesKeyboard: false)

        #expect(practice.isShowing)
        #expect(practice.focusRequest == 0)
    }

    @Test("the field takes the keyboard when the page appears, after Copy and after a clip lands")
    func whenSomethingHappens_thenTheFieldIsFocused() {
        let practice = WelcomePractice()
        practice.appear()
        let first = practice.focusRequest
        practice.noteCopied()
        let second = practice.focusRequest
        practice.land(.text("x"))

        #expect(first < second)
        #expect(second < practice.focusRequest)
    }
}

@MainActor
private final class ReceivedClips {
    var clips: [WelcomePractice.Clip] = []
}

extension HostedGlobals {
    @Suite("Practice field")
    @MainActor
    struct PracticeFieldTests {
        private func field(_ received: ReceivedClips) -> PracticeTextView {
            let view = PracticeTextView(frame: CGRect(x: 0, y: 0, width: 200, height: 40))
            view.onPaste = { received.clips.append($0) }
            return view
        }

        private func put(_ text: String, protected: Bool) {
            AppState.beginWrite(on: AppPasteboard.general, protected: protected)
            AppPasteboard.general.setString(text, forType: .string)
        }

        @Test("it pastes from Pesto's own clipboard, over the selection")
        func whenPasted_thenTheTextIsInserted() {
            let received = ReceivedClips()
            let view = field(received)
            view.string = "old text"
            view.selectAll(nil)
            put("pine nuts", protected: false)

            view.paste(nil)

            #expect(view.string == "pine nuts")
            #expect(received.clips == [.text("pine nuts")])
        }

        @Test("a protected clip arrives and is never written into the field")
        func whenTheClipIsProtected_thenItStaysCovered() {
            let received = ReceivedClips()
            let view = field(received)
            put("hunter2-hunter2", protected: true)

            view.paste(nil)

            #expect(view.string.isEmpty)
            #expect(received.clips == [.covered])
        }

        @Test("copy and cut write to Pesto's own clipboard")
        func whenCopiedOrCut_thenAppPasteboardHasIt() {
            let view = field(ReceivedClips())
            view.string = "pine nuts"
            view.selectAll(nil)

            view.copy(nil)
            #expect(AppPasteboard.general.string(forType: .string) == "pine nuts")

            view.cut(nil)
            #expect(view.string.isEmpty)
        }
    }
}

@Suite("AppDragSource")
@MainActor
struct AppDragSourceTests {
    private let bundle = URL(fileURLWithPath: "/Applications/Pesto.app")

    @Test("what is dragged is the app's file URL, as Finder drags it")
    func whenDragged_thenAFileURLIsOffered() throws {
        let item = AppDragView(bundle: bundle).makeItem(at: .zero)

        let writer = try #require(item.item as? NSURL)
        #expect(writer.isFileURL)
        #expect(writer.path == bundle.path)
    }

    @Test("a drop can never move Pesto out of Applications")
    func whenDropped_thenMoveAndDeleteAreNotOffered() {
        let view = AppDragView(bundle: bundle)

        #expect(AppDragView.operations.isDisjoint(with: [.move, .delete]))
        #expect(view.acceptsFirstMouse(for: nil), "the panel is never key, so the first click must count")
    }
}

@Suite("PermissionCompanionPanel")
@MainActor
struct PermissionCompanionPanelTests {
    private func panel(fromTheKeyboard: Bool = false, onCancel: @escaping () -> Void = {}) -> PermissionCompanionPanel {
        PermissionCompanionPanel(
            content: PermissionCompanionView(model: PermissionCompanionModel(), close: {}, backToPesto: {}),
            takesKeyboard: { fromTheKeyboard }, onCancel: onCancel
        )
    }

    @Test("the panel leaves the keyboard to System Settings, except for someone who works from it")
    func whenMade_thenOnlyKeyboardUsersCanFocusIt() {
        #expect(!panel().canBecomeKey)
        #expect(panel(fromTheKeyboard: true).canBecomeKey)
        #expect(!panel(fromTheKeyboard: true).canBecomeMain)
    }

    @Test("it floats without activating Pesto and can be dragged out of the way")
    func whenMade_thenItFloats() {
        let panel = panel()

        #expect(!panel.isReleasedWhenClosed)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.hidesOnDeactivate)
        #expect(panel.isMovableByWindowBackground)
    }

    @Test("Escape closes it")
    func whenCancelled_thenItCloses() {
        var closed = false
        panel(onCancel: { closed = true }).cancelOperation(nil)

        #expect(closed)
    }

    @Test("its size is known after one layout, before it is ever shown", arguments: [
        AccessibilityPaneStyle.list, .override
    ])
    func whenLaidOut_thenItIsMeasured(style: AccessibilityPaneStyle) {
        let model = PermissionCompanionModel()
        let unmeasured = model.size
        let panel = PermissionCompanionPanel(
            content: PermissionCompanionView(model: model, style: style, close: {}, backToPesto: {}), onCancel: {}
        )

        panel.contentView?.layoutSubtreeIfNeeded()

        #expect(model.size != unmeasured)
        #expect(model.size.width == PermissionCompanionView.width)
    }
}

@Suite("OnboardingView window")
@MainActor
struct OnboardingWindowTests {
    @Test("on a small display the welcome is shorter, never cut off", arguments: [
        (CGFloat(944), CGFloat(690)), (706, 690), (665, 649)
    ])
    func whenTheDisplayIsSmall_thenTheWindowFits(visible: CGFloat, height: CGFloat) {
        let size = OnboardingView.size(in: CGRect(x: 0, y: 0, width: 1024, height: visible))

        #expect(size.height == height)
        #expect(size.width == OnboardingView.windowSize.width)
    }

    @Test("the practice field takes ⌘A from a Hebrew keyboard, and leaves ⌥⌘A alone")
    func whenKeyboardIsHebrew_thenEditingKeysWork() throws {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 60), styleMask: .titled, backing: .buffered, defer: true
        )
        window.isReleasedWhenClosed = false
        let field = PracticeTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 60))
        window.contentView?.addSubview(field)
        field.string = "Toast the pine nuts"
        field.setSelectedRange(NSRange(location: 0, length: 0))
        try #require(window.makeFirstResponder(field))

        #expect(try !field.performKeyEquivalent(with: commandShin(plus: .option)))
        #expect(field.selectedRange().length == 0)
        #expect(try field.performKeyEquivalent(with: commandShin()))
        #expect(field.selectedRange().length == 19)
    }

    private func commandShin(plus extra: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try #require(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: extra.union(.command), timestamp: 0, windowNumber: 0,
            context: nil, characters: "ש", charactersIgnoringModifiers: "ש", isARepeat: false, keyCode: 0
        ))
    }
}
