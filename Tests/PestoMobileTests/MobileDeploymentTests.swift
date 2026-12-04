// SPDX-License-Identifier: MIT
import Foundation
import Testing
import UIKit
@testable import PestoMobile

@Suite("The mobile bundle supports iOS 18")
struct MobileDeploymentTests {
    @Test("The app, its extensions, and the shared Core framework declare iOS 18.0")
    func whenInspectingTheBuiltBundle_thenEveryComponentSupportsIOS18() throws {
        let app = Bundle.main
        let plugins = try #require(app.builtInPlugInsURL)
        let frameworks = try #require(app.privateFrameworksURL)
        let components = [
            app.bundleURL,
            plugins.appendingPathComponent("PestoShare.appex"),
            plugins.appendingPathComponent("PestoAutoFill.appex"),
            plugins.appendingPathComponent("PestoKeyboard.appex"),
            plugins.appendingPathComponent("PestoWidget.appex"),
            frameworks.appendingPathComponent("PestoCore.framework")
        ]
        for url in components {
            let bundle = try #require(Bundle(url: url))
            let minimum = bundle.object(forInfoDictionaryKey: "MinimumOSVersion") as? String
            #expect(minimum == "18.0", "\(url.lastPathComponent)")
        }
    }

    @Test("The Control Center intent asks iOS to open Pesto directly")
    func whenOpenPestoControlRuns_thenItBringsTheAppToTheForeground() async throws {
        #expect(OpenPestoIntent.openAppWhenRun)
        _ = try await OpenPestoIntent().perform()
    }

    @Test("Copy As has a system glyph on the running OS")
    @MainActor
    func whenTheCopyAsMenuDraws_thenItsGlyphIsAvailable() {
        #expect(UIImage(systemName: CopyActionsMenu.copyAsSymbol) != nil)
    }
}
