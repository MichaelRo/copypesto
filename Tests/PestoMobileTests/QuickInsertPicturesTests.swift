// SPDX-License-Identifier: MIT
import Foundation
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoMobile

@Suite("The keyboard's full-size pictures follow the history")
@MainActor
struct QuickInsertPicturesTests {
    /// Lets the target's closures ask the fixture that is still being made.
    @MainActor
    private final class Owner {
        weak var fixture: Fixture?
    }

    @MainActor
    private final class Owner {
        weak var fixture: Fixture?
    }

    @MainActor
    private final class Fixture {
        let library: MobileTestLibrary
        let target: QuickInsertTarget
        let item: ClipboardItem
        var isOn = true
        var isKeyboardAdded: Bool
        var options = QuickInsertSelection.Options()

        init(lock: MobileHistoryLock? = nil, isKeyboardAdded: Bool = true, autoFillOnly: Bool = false) async throws {
            self.isKeyboardAdded = isKeyboardAdded
            options.keyboardEnabled = !autoFillOnly
            let root = FileManager.default.temporaryDirectory
                .appendingPathComponent("pesto-pictures-\(UUID().uuidString)", isDirectory: true)
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            library = if let lock { try await MobileTestLibrary(lock: lock) } else { try await MobileTestLibrary() }
            if lock != nil { await library.state.unlockHistory() }
            let size = CGSize(width: 700, height: 500)
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let png = UIGraphicsImageRenderer(size: size, format: format).pngData { context in
                UIColor.systemTeal.setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            #expect(await library.state.add(ClipCapture.picture(png, typeIdentifier: UTType.png.identifier)))
            item = try await library.settle()
            let owner = Owner()
            target = QuickInsertTarget(
                file: QuickInsertFile(root: root), keys: QuickInsertKeyStore(secrets: InMemorySecretStore()),
                isEnabled: { owner.fixture?.isOn ?? true }, isKeyboardAdded: { owner.fixture?.isKeyboardAdded ?? true },
                options: { owner.fixture?.options ?? .init() }
            )
            owner.fixture = self
            library.state.quickInsert = target
            await library.state.writeQuickInsertAsync()
            await library.state.quickInsertPicturesSettled()
        }

        func picture() throws -> Data? {
            guard let key = try target.keys.key(),
                  let entry = try target.file.read(with: key).entries.first(where: { $0.id == item.id }) else
            {
                return nil
            }
            return target.pictures.picture(for: entry, key: key)
        }

        var files: [String] {
            (try? FileManager.default.contentsOfDirectory(atPath: target.pictures.directory.path)) ?? []
        }

        func remove() {
            try? FileManager.default.removeItem(at: target.file.root)
        }
    }

    @Test("the picture the keyboard copies is as large as the one in the history")
    func whenWritten_thenThePictureIsFullSize() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        let picture = try #require(try fixture.picture())

        #expect(try #require(ImageDownsampler.pixelDimensions(of: picture)) == (700, 500))
        #expect(KeyboardPicturePaste.item(for: picture)[UTType.png.identifier] == picture)
    }

    @Test("it leaves with its clip, on Clear History and when the keyboard is turned off", arguments: [0, 1, 2])
    func whenTheClipGoes_thenThePictureGoes(_ way: Int) async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        #expect(fixture.files.count == 1)

        switch way {
        case 0: await fixture.library.state.delete([fixture.item.id])
        case 1: await fixture.library.state.clearHistory()
        default:
            fixture.isOn = false
            fixture.library.state.quickInsertSettingChanged()
        }

        #expect(fixture.files.isEmpty)
        await fixture.library.state.quickInsertPicturesSettled()
        #expect(fixture.files.isEmpty)
    }

    @Test("the History Lock takes it away, and it is not written while locked")
    func whenLocked_thenThePictureGoes() async throws {
        let lock = MobileHistoryLock(
            authenticator: StubAuthenticator(succeeds: true), grace: AuthenticationGrace(), isEnabled: { true },
            timeoutMinutes: { 5 }, showsClipsOutside: { false }
        )
        let fixture = try await Fixture(lock: lock)
        defer { fixture.remove() }
        #expect(fixture.files.count == 1)

        fixture.library.state.lockHistory()
        #expect(fixture.files.isEmpty)
        await fixture.library.state.writeQuickInsertAsync()
        await fixture.library.state.quickInsertPicturesSettled()

        #expect(fixture.files.isEmpty)
    }

    @Test("without Pesto's keyboard in use no whole picture is kept", arguments: [true, false])
    func whenOnlyAutoFillReadsTheSet_thenThereAreNoPictures(autoFillOnly: Bool) async throws {
        let fixture = try await Fixture(isKeyboardAdded: autoFillOnly, autoFillOnly: autoFillOnly)
        defer { fixture.remove() }

        #expect(fixture.target.file.exists)
        #expect(fixture.files.isEmpty)
    }

    @Test("adding or removing the keyboard in iOS Settings is noticed when Pesto comes back")
    func whenTheKeyboardIsAddedOrRemoved_thenThePicturesFollow() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        fixture.isKeyboardAdded = false
        fixture.library.state.reconcileQuickInsertPictures()
        await fixture.library.state.quickInsertPicturesSettled()
        #expect(fixture.files.isEmpty)

        fixture.isKeyboardAdded = true
        fixture.library.state.reconcileQuickInsertPictures()
        await fixture.library.state.quickInsertPicturesSettled()
        #expect(fixture.files.count == 1)
    }

    @Test("a clip marked as sensitive loses its picture in the same turn")
    func whenMarkedAsSensitive_thenThePictureGoesAtOnce() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }

        fixture.library.state.setSensitive([fixture.item], to: true)

        #expect(fixture.files.isEmpty)
        await fixture.library.state.quickInsertPicturesSettled()
        #expect(fixture.files.isEmpty)
    }

    @Test("a picture still being made when its clip is deleted does not come back")
    func whenDeletedWhileMaking_thenThePictureStaysAway() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let state = fixture.library.state
        let gate = Gate()
        let file = try fixture.target.pictures.directory.appendingPathComponent(#require(fixture.files.first))
        state.quickInsertPictureSync = { _, _, _, _ in
            await gate.arrive()
            try? Data("late".utf8).write(to: file)
        }
        await state.writeQuickInsertAsync()
        await gate.arrived()
        state.quickInsertPictureSync = nil

        await state.delete([fixture.item.id])
        await gate.open()
        await state.quickInsertPicturesSettled()

        #expect(fixture.files.isEmpty)
    }

    @Test("leaving, the widget does not wait for the pictures, and iOS ending the time stops them")
    func whenLeaving_thenThePicturesAreLast() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let state = fixture.library.state
        let system = FakeSystem()
        state.backgroundWork = system.work
        let gate = Gate()
        state.quickInsertPictureSync = { _, _, _, _ in
            await gate.arrive()
        }

        state.didLeaveForeground()
        await gate.arrived()
        await state.quickInsertSettled()
        #expect(system.ended.isEmpty, "the time is held while pictures are made")
        #expect(state.quickInsertPictures?.isCancelled == false)

        system.expire?()
        #expect(state.quickInsertPictures?.isCancelled == true)
        #expect(system.ended.count == 1)
        await gate.open()
        await state.quickInsertPicturesSettled()
        #expect(state.quickInsertPicturesUse == nil, "they are made when Pesto comes back")
    }

    @Test("a background refresh makes no picture, and the next activation does")
    func whenRefreshedInTheBackground_thenPicturesWait() async throws {
        let fixture = try await Fixture()
        defer { fixture.remove() }
        let state = fixture.library.state
        fixture.target.pictures.removeAll()

        await state.refreshQuickInsertAfterBackgroundSync(exchanged: true)
        await state.quickInsertPicturesSettled()
        #expect(fixture.files.isEmpty)

        state.reconcileQuickInsertPictures()
        await state.quickInsertPicturesSettled()
        #expect(fixture.files.count == 1)
    }
}

/// Holds a picture write at a known point.
private actor Gate {
    private var hasArrived = false
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var watchers: [CheckedContinuation<Void, Never>] = []

    func arrive() async {
        hasArrived = true
        watchers.forEach { $0.resume() }
        watchers = []
        guard !isOpen else { return }
        await withCheckedContinuation { waiters.append($0) }
    }

    func arrived() async {
        guard !hasArrived else { return }
        await withCheckedContinuation { watchers.append($0) }
    }

    func open() {
        isOpen = true
        waiters.forEach { $0.resume() }
        waiters = []
    }
}

private struct StubAuthenticator: UserAuthenticating {
    let succeeds: Bool

    func canAuthenticate() -> Bool {
        true
    }

    func authenticate(reason _: String) async -> Bool {
        succeeds
    }
}
