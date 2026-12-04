// SPDX-License-Identifier: MIT
import AppKit
import CoreImage
import PestoCore
import Testing
@testable import Pesto

@Suite("The QR code that opens the iPhone app's listing on a phone (ADR 0106)")
@MainActor
struct CompanionQRCodeTests {
    @Test("the code a phone's camera reads is the App Store link, drawn on the Mac with no network")
    func whenTheCodeIsRead_thenItIsTheAppStoreLink() throws {
        let image = try #require(CompanionQRCode.image(for: CompanionApps.iPhoneAppStore, side: 160))
        #expect(image.size == CGSize(width: 160, height: 160))
        let cgImage = try #require(image.cgImage(forProposedRect: nil, context: nil, hints: nil))
        let detector = try #require(CIDetector(ofType: CIDetectorTypeQRCode, context: nil, options: nil))
        let read = detector.features(in: CIImage(cgImage: cgImage))
            .compactMap { ($0 as? CIQRCodeFeature)?.messageString }
        #expect(read == [CompanionApps.iPhoneAppStore.absoluteString])
    }
}
