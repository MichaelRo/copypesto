// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import Testing
@testable import PestoCore

@Suite("Lunch Rush seed")
struct LunchRushSeedTests {
    private func pictureWidth(_ data: Data?) -> Int? {
        guard let data, let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
        return image.width
    }

    private var texts: [String] {
        LunchRushSeed.captures().compactMap(\.payloadString) + LunchRushSeed.snippets.map(\.text)
    }

    @Test("the six ingredients are not on the shelf at the start: the finale copies them live")
    func whenBuilt_thenIngredientsAreNotSeeded() {
        let texts = LunchRushSeed.captures().compactMap(\.payloadString)

        #expect(LunchRushSeed.ingredients.count == 6)
        #expect(LunchRushSeed.ingredients.allSatisfy { !texts.contains($0) })
    }

    @Test("every address is on example.com and every source is an Apple app")
    func whenBuilt_thenNoRealDomainOrSource() {
        for text in texts where text.contains("://") && !text.hasPrefix("file://") {
            #expect(text.hasPrefix("https://example.com/"), Comment(rawValue: text))
        }
        for capture in LunchRushSeed.captures() {
            #expect(capture.frontmostBundleID?.hasPrefix("com.apple.") == true)
        }
    }

    @Test("no health, allergen or vendor wording in any clip or title")
    func whenBuilt_thenNoHealthWords() {
        let banned = ["allerg", "vegan", "gluten", "nut-free", "safe to eat", "healthy", "cure", "diet", "sk-", "ghp_"]
        let all = texts + LunchRushSeed.snippets.map(\.title) + LunchRushSeed.supplierLinks.map(\.title)
        for text in all {
            for word in banned {
                #expect(!text.lowercased().contains(word), Comment(rawValue: "\(word) in \(text)"))
            }
        }
    }

    @Test("exactly one clip answers a search for audit")
    func whenSearchedForAudit_thenOneClip() {
        let matches = texts.filter { $0.lowercased().contains("audit") }

        #expect(matches == ["Yes. The pine nut supplier passed the September audit."])
    }

    @Test("snippets use the real fill-in syntax and a free ⌃ shortcut each")
    func whenSnippetsBuilt_thenRealSyntaxAndDistinctShortcuts() {
        let order = LunchRushSeed.snippets.first { $0.title == "Order reply" }

        #expect(order?.text.contains("{{input:Name}}") == true)
        #expect(order?.text.contains(#"{{choice:Day options="Thursday|Friday"}}"#) == true)
        let shortcuts = LunchRushSeed.snippets.map(\.shortcut)
        #expect(Set(shortcuts).count == shortcuts.count)
        #expect(shortcuts.allSatisfy { (1...9).contains($0) })
        #expect(LunchRushSeed.snippets.contains { $0.text.contains(#"{{input:Ticket default="PEST-142"}}"#) })
    }

    @Test("the card number is the published test number and the supplier links are four")
    func whenBuilt_thenCardAndLinks() {
        #expect(texts.contains("4242 4242 4242 4242"))
        #expect(LunchRushSeed.supplierLinks.count == 4)
    }

    @Test(
        "the shelf holds a clip of every kind: pictures, a GIF, a PDF, a video, a colour, an emoji and a quick snippet"
    )
    func whenBuilt_thenEveryKindIsThere() {
        let captures = LunchRushSeed.captures()
        let types = Set(captures.map(\.typeIdentifier))

        #expect(types.contains("com.compuserve.gif"))
        #expect(captures
            .contains { $0.payloadString?.contains(".pdf") == true })
        #expect(captures.contains { $0.payloadString?.contains(".mp4") == true })
        #expect(captures.contains { $0.payloadString?.hasPrefix("#2F7A49") == true })
        #expect(captures.contains { $0.payloadString?.unicodeScalars.contains { $0.value > 0x1F000 } == true })
        #expect(LunchRushSeed.snippets.contains { $0.title == "Quick thanks" && !$0.text.contains("{{") })
    }

    @Test("the shelf opens on the two clips the film copies, then the masked card and the finale clips")
    func whenProfileBuilt_thenFinaleClipsFollowTheMaskedCard() {
        let newestFirst = Array(SeedFixtures.captures(for: .lunchRush).reversed())

        #expect(newestFirst[0].payloadString == LunchRushSeed.trackingNumber)
        #expect(newestFirst[1].payloadString == LunchRushSeed.flightTime)
        #expect(newestFirst[2].payloadString == LunchRushSeed.cardNumber)
        #expect(pictureWidth(newestFirst[3].payload) == 1000)
        #expect(newestFirst[4].typeIdentifier == "com.compuserve.gif")
        #expect(newestFirst[5].payloadString == "#C9A227")
        #expect(newestFirst[6].payloadString == LunchRushSeed.debateLink)
        #expect(newestFirst[7].payloadString == LunchRushSeed.codeLine)
        #expect(newestFirst[8].payloadString?.contains(".pdf") == true)
    }

    @Test("no text clip says gate, so a search for it can only match the picture")
    func whenSearchedForGate_thenNoTextClipMatches() {
        #expect(!texts.contains { $0.lowercased().contains("gate") })
    }

    @Test("the order update snippet fills itself in from the date, the clipboard and the cursor, with no questions")
    func whenOrderUpdateBuilt_thenItAsksNothing() {
        let update = LunchRushSeed.snippets.first { $0.title == "Order update" }

        #expect(update?.text == "Your pesto ships {{date+3d}}. Tracking: {{clipboard}}{{cursor}}")
        #expect(update?.text.contains("{{input") == false)
        #expect(update?.text.contains("{{choice") == false)
    }

    @Test("the tracking number is a carrier example number, seeded once as the film's first copy and copied again live")
    func whenBuilt_thenTrackingNumberIsSeededOnce() {
        #expect(LunchRushSeed.trackingNumber == "1Z999AA10123456784")
        #expect(texts.count(where: { $0 == LunchRushSeed.trackingNumber }) == 1)
    }

    @Test("the GIF and the pictures are the photos of design/sample-clips, not the drawings that stand in for them")
    func whenBuilt_thenPicturesArePhotos() throws {
        let types = LunchRushSeed.captures().map(\.typeIdentifier)
        #expect(types.count { $0 == "public.jpeg" } == 4 && !types.contains("public.png"))
        let source = try #require(CGImageSourceCreateWithData(LunchRushMedia.pestoGIF as CFData, nil))
        let first = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))

        #expect(CGImageSourceGetCount(source) == 10)
        #expect(first.width == 400 && first.height == 360)
    }

    @Test("the video is the one of design/sample-clips, not the drawn jar")
    func whenBuilt_thenTheVideoIsTheSample() throws {
        let video = try #require(LunchRushMedia.jarVideo)

        #expect(try Data(contentsOf: video) == SampleClipFile.data("pounding.mp4"))
    }

    @Test("the PDF is Grandma's recipe, the fifth version of it")
    func whenBuilt_thenThePDFIsGrandmas() {
        #expect(LunchRushMedia.recipePDF?.lastPathComponent == "grandmas-recipe-final-FINAL-v3.pdf")
    }

    @Test("the finale kinds: a link and a line of code are seeded")
    func whenBuilt_thenFinaleKindsAreSeeded() {
        let texts = LunchRushSeed.captures().compactMap(\.payloadString)

        #expect(texts.contains(LunchRushSeed.debateLink))
        #expect(texts.contains(LunchRushSeed.codeLine))
        #expect(LunchRushSeed.debateLink.hasPrefix("https://example.com/"))
    }

    @Test("the shelf's chip row carries the supplier collection and two more with distinct names")
    func whenBuilt_thenTheExtraCollectionsAreDistinct() {
        let names = [LunchRushSeed.supplierCollection] + LunchRushSeed.extraCollections.map(\.name)

        #expect(names == ["Supplier links", "Travel", "Home"])
        #expect(Set(names).count == names.count)
    }

    @Test("the boarding pass picture is seeded and text recognition reads its gate back")
    func whenBoardingPassSeeded_thenItsGateIsReadable() async throws {
        let pictures = LunchRushSeed.captures().filter { $0.typeIdentifier == "public.jpeg" }
        let pass = try #require(pictures.first)
        guard !OCRService.isDisabled(environment: ProcessInfo.processInfo.environment) else { return }

        let text = await OCRService().recognize(imageData: pass.payload)

        #expect(text?.uppercased().contains("GATE") == true)
        #expect(!LunchRushSeed.flightTime.lowercased().contains("gate"))
    }
}

@Suite("Film seed copy source")
struct LunchRushCopySourceTests {
    private func configuration(mode: LaunchMode, seed: SeedProfile) -> RuntimeConfiguration {
        RuntimeConfiguration(mode: mode, session: "test", seed: seed, accessibility: .trusted)
    }

    private func emptyDirectory() throws -> URL {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        return directory
    }

    @Test("a UI-test copy under the film's seed is attributed to Safari when the runner named nothing")
    func whenFilmSeedNamesNothing_thenSourceIsSafari() throws {
        let source = try SystemFrontmostAppProvider.sourceBundleID(
            frontmost: "com.anthropic.claudefordesktop",
            configuration: configuration(mode: .uiTest, seed: .lunchRush),
            workDirectory: emptyDirectory()
        )

        #expect(source == "com.apple.Safari")
    }

    @Test("a UI-test copy under the film's seed is attributed to the app the runner wrote down")
    func whenRunnerNamesAnApp_thenThatIsTheSource() throws {
        let directory = try emptyDirectory()
        try "com.apple.mail\n".write(
            to: directory.appendingPathComponent("copy-source"),
            atomically: true,
            encoding: .utf8
        )

        let source = SystemFrontmostAppProvider.sourceBundleID(
            frontmost: "com.anthropic.claudefordesktop",
            configuration: configuration(mode: .uiTest, seed: .lunchRush),
            workDirectory: directory
        )

        #expect(source == "com.apple.mail")
    }

    @Test("every other launch keeps the frontmost app as the source")
    func whenOtherLaunch_thenSourceIsFrontmost() {
        #expect(SystemFrontmostAppProvider.sourceBundleID(
            frontmost: "com.apple.Notes", configuration: configuration(mode: .uiTest, seed: .basic)
        ) == "com.apple.Notes")
        #expect(SystemFrontmostAppProvider.sourceBundleID(
            frontmost: "com.apple.Notes", configuration: configuration(mode: .normal, seed: .lunchRush)
        ) == "com.apple.Notes")
    }
}
