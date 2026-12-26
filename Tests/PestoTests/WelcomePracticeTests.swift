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

        practice.land("early")
        #expect(practice.text.isEmpty)
        #expect(!practice.hasLanded)

        practice.appear()
        practice.land("Toast the pine nuts")
        #expect(practice.text == "Toast the pine nuts")
        #expect(practice.hasLanded)

        practice.disappear()
        practice.land("late")
        #expect(practice.text == "Toast the pine nuts")
    }

    @Test("a picture lands without changing the text, and the page says so; text after it clears that")
    func whenAPictureLands_thenItIsSaid() {
        let practice = WelcomePractice()
        practice.appear()

        practice.land(nil)
        #expect(practice.hasLanded)
        #expect(practice.landedWithoutText)
        #expect(practice.text.isEmpty)

        practice.land("words")
        #expect(!practice.landedWithoutText)
    }

    @Test("the field takes the keyboard when the page appears, after Copy and after a clip lands")
    func whenSomethingHappens_thenTheFieldIsFocused() {
        let practice = WelcomePractice()
        practice.appear()
        let first = practice.focusRequest
        practice.noteCopied()
        let second = practice.focusRequest
        practice.land("x")

        #expect(first < second)
        #expect(second < practice.focusRequest)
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
    @Test("the panel never takes the keyboard from System Settings")
    func whenMade_thenItCannotBecomeKey() {
        let panel = PermissionCompanionPanel(content: PermissionCompanionView(
            model: PermissionCompanionModel(), close: {}, backToPesto: {}
        ))

        #expect(!panel.canBecomeKey)
        #expect(!panel.canBecomeMain)
        #expect(!panel.isReleasedWhenClosed)
        #expect(panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.hidesOnDeactivate)
    }
}
