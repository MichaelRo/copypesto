// SPDX-License-Identifier: MIT
import Foundation
import Testing

/// ADR 0096: every build is English. iOS picks the app's language from the `.lproj` folders it carries, and then
/// draws its own buttons (Done, Edit, Share) in that language, so one stray `he.lproj` (left by an incremental build
/// after the languages were parked) put Hebrew system buttons beside English ones.
@Suite("The app and its extensions carry English alone")
struct BundleLanguageTests {
    @Test("the app offers iOS only English")
    func whenAppBundleRead_thenItsOnlyLanguageIsEnglish() {
        #expect(Self.languages(in: Bundle.main) == ["en"])
    }

    @Test("every extension offers iOS only English")
    func whenExtensionsRead_thenEachOneIsEnglishAlone() throws {
        let plugIns = try #require(Bundle.main.builtInPlugInsURL)
        let extensions = try FileManager.default.contentsOfDirectory(at: plugIns, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "appex" }
        #expect(extensions.count >= 4, "share, AutoFill, keyboard and widget")
        for url in extensions {
            let bundle = try #require(Bundle(url: url))
            #expect(Self.languages(in: bundle).isSubset(of: ["en"]), "\(url.lastPathComponent)")
        }
    }

    private static func languages(in bundle: Bundle) -> Set<String> {
        Set(bundle.localizations).subtracting(["Base"])
    }
}
