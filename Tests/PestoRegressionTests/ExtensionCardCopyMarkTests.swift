// SPDX-License-Identifier: MIT
import Foundation
import Testing

@Suite("The Copy button on a card belongs to the Pesto app")
struct ExtensionCardCopyMarkTests {
    /// The card faces the keyboard, AutoFill, the share sheet and the widgets draw. A menu may say Copy; a face may
    /// not.
    private static let folders = ["MobileShared", "MobileKeyboard", "MobileAutoFill", "MobileShare", "MobileWidget"]

    static func drawsCopyMark(_ source: String) -> Bool {
        source
            .contains(/CardCopyButton\(|Image\(\s*systemName:\s*"(doc\.on\.doc|doc\.on\.clipboard|square\.on\.square)/)
    }

    @Test("No card outside the iPhone and iPad app draws a copy mark")
    func whenAnExtensionDrawsACard_thenItHasNoCopyMark() throws {
        let files = try Self.folders.flatMap { try SourceTree.files(in: $0, minimum: 1) }
        let offenders = try files.filter { try Self.drawsCopyMark(String(contentsOf: $0, encoding: .utf8)) }
        #expect(offenders.map(SourceTree.relativePath) == [])
    }

    @Test("The scan sees a mark drawn as an image or as the app's button, and lets a menu's label be")
    func whenAMarkIsDrawn_thenTheScanSeesIt() {
        #expect(Self.drawsCopyMark(#"Image(systemName: "doc.on.clipboard")"#))
        #expect(Self.drawsCopyMark(#"Image(systemName: "doc.on.doc.fill")"#))
        #expect(Self.drawsCopyMark("CardCopyButton(onPicture: true, action: copy)"))
        #expect(!Self.drawsCopyMark(#"Button("Copy Picture", systemImage: "doc.on.doc") {}"#))
    }
}
