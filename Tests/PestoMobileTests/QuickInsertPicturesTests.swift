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
    @MainActor
    private final class Fixture {
        let library: MobileTestLibrary
        let target: QuickInsertTarget
        let item: ClipboardItem
        var isOn = true

        init(lock: MobileHistoryLock? = nil) async throws {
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
            var enabled: () -> Bool = { true }
            target = QuickInsertTarget(
                file: QuickInsertFile(root: root), keys: QuickInsertKeyStore(secrets: InMemorySecretStore()),
                isEnabled: { enabled() }, options: { .init() }
            )
            enabled = { [unowned self] in isOn }
            library.state.quickInsert = target
            await library.state.writeQuickInsertAsync()
            await library.state.quickInsertSettled()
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
        await fixture.library.state.quickInsertSettled()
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

        #expect(fixture.files.isEmpty)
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
