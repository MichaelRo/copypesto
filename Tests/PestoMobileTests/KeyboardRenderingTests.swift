// SPDX-License-Identifier: MIT
import Foundation
import SwiftData
import SwiftUI
import Testing
import UIKit
@testable import PestoCore

/// Draws the keyboard in each state, iPhone and iPad width, light and dark, and writes the pictures to
/// `.build/keyboard-renders` beside the repository so a person (or an agent) can look at them.
@Suite("The keyboard draws each state")
@MainActor
struct KeyboardRenderingTests {
    @Test("the keyboard input view opts into UIKit self-sizing")
    func whenTheControllerLoads_thenItsInputViewAllowsCustomHeight() {
        let controller = KeyboardViewController()
        controller.loadViewIfNeeded()
        #expect(controller.inputView?.allowsSelfSizing == true)
    }

    @Test("System size matches Apple's native keyboard height with two rows on upright iPhone")
    func whenSizeIsSystem_thenTotalHeightEqualsNativeHeight() {
        #expect(KeyboardLayout.rows(size: .system, isRegular: false, isLandscape: false) == 2)
        #expect(KeyboardLayout.rows(size: .system, isRegular: false, isLandscape: true) == 1)
        #expect(KeyboardLayout.rows(size: .system, isRegular: true, isLandscape: false) == 1)
        #expect(
            KeyboardLayout.totalHeight(size: .system, isRegular: false, isLandscape: false, isFillingSnippet: false)
                == KeyboardLayout.nativeHeight(isRegular: false, isLandscape: false)
        )
        #expect(
            KeyboardLayout.totalHeight(size: .system, isRegular: false, isLandscape: true, isFillingSnippet: false)
                == KeyboardLayout.nativeHeight(isRegular: false, isLandscape: true)
        )
        #expect(
            KeyboardLayout.totalHeight(size: .system, isRegular: true, isLandscape: false, isFillingSnippet: false)
                == KeyboardLayout.nativeHeight(isRegular: true, isLandscape: false)
        )
        #expect(
            KeyboardLayout
                .totalHeight(size: .system, isRegular: false, isLandscape: false, isFillingSnippet: false) == 260
        )
    }

    @Test("Every size and geometry gives its shelf enough height without clipping cards")
    func whenAnySizeIsMeasured_thenTotalHeightFitsChromeAndShelf() {
        for size in KeyboardSize.allCases {
            for (isRegular, isLandscape) in [(false, false), (false, true), (true, false), (true, true)] {
                let total = KeyboardLayout.totalHeight(
                    size: size, isRegular: isRegular, isLandscape: isLandscape, isFillingSnippet: false
                )
                let needed = 96 + KeyboardLayout.shelfHeight(size: size, isRegular: isRegular, isLandscape: isLandscape)
                #expect(total >= needed)
            }
        }
    }

    @Test("KeyboardChrome returns opaque fills when Reduce Transparency is enabled")
    func whenReduceTransparencyIsOn_thenKeyboardChromeIsOpaque() {
        let ground = Color(red: 0.12, green: 0.14, blue: 0.13)
        #expect(KeyboardChrome.backdrop(surface: ground, dark: true, reduceTransparency: true) == ground)
        #expect(KeyboardChrome.backdrop(surface: ground, dark: true, reduceTransparency: false) != ground)
        #expect(
            KeyboardChrome.fieldFill(dark: true, reduceTransparency: true)
                != KeyboardChrome.fieldFill(dark: true, reduceTransparency: false)
        )
        #expect(
            KeyboardChrome.fieldFill(dark: false, reduceTransparency: true)
                != KeyboardChrome.fieldFill(dark: false, reduceTransparency: false)
        )
    }

    private static let output = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().appendingPathComponent(".build/keyboard-renders", isDirectory: true)

    private static let standup = QuickInsertEntry(
        id: UUID(), section: .collection, kind: .text, title: "Standup notes: blockers first, then demos",
        text: "Standup notes: blockers first, then demos", expandsOnInsert: false, fromAnotherDevice: true
    )

    private static let set = QuickInsertSet(createdAt: .now, entries: [
        standup,
        QuickInsertEntry(
            id: UUID(), section: .pinned, kind: .text, title: "Home", text: "12 Basil Lane", expandsOnInsert: false
        ),
        QuickInsertEntry(
            id: UUID(), section: .snippets, kind: .text, title: "Thanks, {{date}}", text: "Thanks, {{date}}",
            expandsOnInsert: true
        ),
        QuickInsertEntry(
            id: UUID(), section: .recent, kind: .url, title: "https://copypesto.net/guide/sync",
            text: "https://copypesto.net/guide/sync", expandsOnInsert: false
        ),
        QuickInsertEntry(
            id: UUID(), section: .recent, kind: .text, title: "Pick up basil, pine nuts and parmesan on the way home",
            text: "Pick up basil, pine nuts and parmesan on the way home", expandsOnInsert: false
        )
    ], collections: [
        QuickInsertCollection(id: UUID(), name: "Work", symbolName: "briefcase", entryIDs: [standup.id])
    ])

    private static let menus: [(String, KeyboardMenu)] = [
        ("restricted", KeyboardMenu(hasFullAccess: false) { set }),
        ("unavailable", KeyboardMenu(hasFullAccess: true) { nil }),
        ("empty", KeyboardMenu(hasFullAccess: true) { .empty }),
        ("ready", KeyboardMenu(hasFullAccess: true) { set })
    ]

    /// Hosted in a real window of the app's scene: `ImageRenderer` draws the scroll views, the segmented filter and
    /// the Globe key as placeholders, because they are UIKit underneath.
    private func render(
        _ menu: KeyboardMenu, width: CGFloat, regular: Bool, dark: Bool, search: String? = nil,
        configure: (KeyboardModel) -> Void = { _ in }, inspect: (UIView) -> Void = { _ in }
    ) async throws
        -> UIImage
    {
        let scene = try #require(
            UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first,
            "the hosted test runs inside the app, which has a window scene"
        )
        let model = KeyboardModel()
        model.menu = menu
        if let search {
            model.openSearch()
            model.typeInSearch(search)
        }
        configure(model)
        let keys = KeyboardKeys(
            insert: { _ in }, deleteBackward: {}, switchKeyboard: {},
            relayout: {}
        )
        let size = CGSize(
            width: width,
            height: search == nil
                ? (regular ? 300 : 280)
                : KeyboardLayout.totalHeight(
                    size: model.keyboardSize, isRegular: regular, isLandscape: false, isFillingSnippet: false
                )
        )
        let host = UIHostingController(rootView: KeyboardRootView(model: model, keys: keys, controller: nil))
        host.view.backgroundColor = .systemGroupedBackground
        // An input view sits below the text field, outside the status bar and home indicator insets of a window.
        host.safeAreaRegions = []
        host.traitOverrides.horizontalSizeClass = regular ? .regular : .compact
        // An upright keyboard is wider than tall, which would otherwise read as sideways.
        host.traitOverrides.verticalSizeClass = .regular
        host.overrideUserInterfaceStyle = dark ? .dark : .light
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(origin: .zero, size: size)
        window.rootViewController = host
        window.isHidden = false
        defer { window.isHidden = true }
        for _ in 0..<5 {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
        inspect(window)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            window.drawHierarchy(in: window.bounds, afterScreenUpdates: true)
        }
    }

    @Test("every state draws at iPhone and iPad width, light and dark, and the pictures are written out")
    func whenDrawn_thenEveryStateRenders() async throws {
        try FileManager.default.createDirectory(at: Self.output, withIntermediateDirectories: true)
        for (name, menu) in Self.menus {
            for (device, width, regular) in [("iphone", CGFloat(402), false), ("ipad", CGFloat(820), true)] {
                for dark in [false, true] {
                    let image = try await render(menu, width: width, regular: regular, dark: dark)
                    #expect(image.size == CGSize(width: width, height: regular ? 300 : 280), "\(name) \(device)")
                    let data = try RenderedImage.pixels(image)
                    let file = "\(name)-\(device)-\(dark ? "dark" : "light").png"
                    RenderedImage.saveForReview(image, to: Self.output.appendingPathComponent(file))
                }
            }
        }
    }

    @Test("selected text adds a Save Selection chip and leaves the row as it was, never narrowing it")
    func whenTextIsSelected_thenASaveChipLeadsTheChips() async throws {
        let menu = Self.menus[3].1
        for dark in [false, true] {
            let plain = try await render(menu, width: 402, regular: false, dark: dark)
            let selected = try await render(
                menu, width: 402, regular: false, dark: dark, configure: { $0.selection = "basil" }
            )
            #expect(try RenderedImage.pixels(plain) != RenderedImage.pixels(selected))
            RenderedImage.saveForReview(
                selected,
                to: Self.output.appendingPathComponent("selection-iphone-\(dark ? "dark" : "light").png")
            )
        }
    }

    @Test("the search page draws its field, the matching row and the letters, empty and with a query")
    func whenSearching_thenThePageDraws() async throws {
        let menu = Self.menus[3].1
        for (name, search) in [("search-empty", ""), ("search-basil", "basil")] {
            for dark in [false, true] {
                let image = try await render(menu, width: 402, regular: false, dark: dark, search: search)
                _ = try RenderedImage.pixels(image)
                RenderedImage.saveForReview(
                    image,
                    to: Self.output.appendingPathComponent("\(name)-iphone-\(dark ? "dark" : "light").png")
                )
            }
        }
    }

    @Test("at every keyboard size the search page draws at that size's height, with cards, a strip or one row")
    func whenSearchingAtEachSize_thenThePageDrawsAtTheShelfHeight() async throws {
        let menu = Self.menus[3].1
        for size in KeyboardSize.allCases {
            for (device, width, regular) in [("iphone", CGFloat(402), false), ("ipad", CGFloat(820), true)] {
                for dark in [false, true] {
                    let image = try await render(
                        menu, width: width, regular: regular, dark: dark, search: "a",
                        configure: { $0.keyboardSize = size }
                    )
                    _ = try RenderedImage.pixels(image)
                    RenderedImage.saveForReview(
                        image,
                        to: Self.output.appendingPathComponent(
                            "search-\(size.rawValue)-\(device)-\(dark ? "dark" : "light").png"
                        )
                    )
                }
            }
        }
    }

    @Test("Done with a query keeps its matches on the shelf under a term chip, at the shelf's own height")
    func whenSearchFinishedWithAQuery_thenTheShelfDrawsFiltered() async throws {
        let menu = Self.menus[3].1
        for dark in [false, true] {
            let image = try await render(menu, width: 402, regular: false, dark: dark, configure: { model in
                model.openSearch()
                model.typeInSearch("basil")
                model.finishSearch()
            })
            _ = try RenderedImage.pixels(image)
            RenderedImage.saveForReview(
                image, to: Self.output.appendingPathComponent("shelf-filtered-iphone-\(dark ? "dark" : "light").png")
            )
        }
    }

    private func pasteControls(in view: UIView) -> Int {
        (view is UIPasteControl ? 1 : 0) + view.subviews.reduce(0) { $0 + pasteControls(in: $1) }
    }

    @Test("Apple's Paste button shows in the chip row only while a copy waits, and a notice takes its place")
    func whenACopyWaits_thenThePasteButtonShows() async throws {
        let menu = Self.menus[3].1
        var counts: [String: Int] = [:]
        var pictures: [String: Data] = [:]
        let states: [(String, (KeyboardModel) -> Void)] = [
            ("idle", { _ in }),
            ("waiting", { $0.copyWaiting = true }),
            ("saved", { $0.copyWaiting = true
                $0.captureNotice = .saved
            })
        ]
        for (name, configure) in states {
            let image = try await render(
                menu, width: 402, regular: false, dark: true, configure: configure,
                inspect: { counts[name] = pasteControls(in: $0) }
            )
            pictures[name] = try RenderedImage.pixels(image)
            RenderedImage.saveForReview(image, to: Self.output.appendingPathComponent("capture-\(name).png"))
        }
        #expect(counts == ["idle": 0, "waiting": 1, "saved": 0])
        #expect(pictures["saved"] != pictures["idle"])
    }

    @Test("the clips replace the note once the set is ready")
    func whenReady_thenThePictureDiffersFromRestricted() async throws {
        let restricted = try await RenderedImage.pixels(render(
            Self.menus[0].1,
            width: 402,
            regular: false,
            dark: false
        ))
        let ready = try await RenderedImage.pixels(render(Self.menus[3].1, width: 402, regular: false, dark: false))
        #expect(restricted != ready)
    }

    @Test("KeyboardLayout matches iPhone and iPad card sizes and row counts")
    func whenKeyboardLayoutQueried_thenSizesMatchSpec() {
        #expect(KeyboardLayout.rows(size: .small, isRegular: false, isLandscape: false) == 1)
        #expect(KeyboardLayout.rows(size: .medium, isRegular: false, isLandscape: false) == 2)
        #expect(KeyboardLayout.rows(size: .large, isRegular: false, isLandscape: false) == 2)
        #expect(KeyboardLayout.rows(size: .medium, isRegular: false, isLandscape: true) == 1)
        #expect(KeyboardLayout.rows(size: .large, isRegular: false, isLandscape: true) == 1)
        #expect(KeyboardLayout.rows(size: .large, isRegular: true, isLandscape: false) == 1)

        #expect(KeyboardLayout.cardSize(size: .small, isRegular: false) == CGSize(width: 140, height: 78))
        #expect(KeyboardLayout.cardSize(size: .medium, isRegular: false) == CGSize(width: 150, height: 88))
        #expect(KeyboardLayout.cardSize(size: .large, isRegular: false) == CGSize(width: 180, height: 110))
        #expect(KeyboardLayout.cardSize(size: .small, isRegular: true).width == 180)
        #expect(KeyboardLayout.cardSize(size: .medium, isRegular: true).width == 228)
        #expect(KeyboardLayout.cardSize(size: .large, isRegular: true).width == 260)

        let model = KeyboardModel()
        #expect(model.keyboardSize == .medium)
        let smallHeight = KeyboardLayout.totalHeight(
            size: .small, isRegular: false, isLandscape: false, isFillingSnippet: false
        )
        let mediumHeight = KeyboardLayout.totalHeight(
            size: model.keyboardSize, isRegular: false, isLandscape: false, isFillingSnippet: false
        )
        let largeHeight = KeyboardLayout.totalHeight(
            size: model.keyboardSize.next, isRegular: false, isLandscape: false, isFillingSnippet: false
        )
        #expect(smallHeight < mediumHeight)
        #expect(mediumHeight < largeHeight)
    }

    private func sampleThumbnail() throws -> Data {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 240, height: 180)).image { context in
            UIColor(red: 0.25, green: 0.55, blue: 0.35, alpha: 1).setFill()
            context.fill(CGRect(x: 0, y: 0, width: 240, height: 180))
            UIColor(red: 0.95, green: 0.78, blue: 0.25, alpha: 1).setFill()
            context.cgContext.fillEllipse(in: CGRect(x: 75, y: 45, width: 90, height: 90))
        }
        return try #require(image.jpegData(compressionQuality: 0.7))
    }

    private func sampleEntries(now: Date, thumbnail: Data) -> [(String, QuickInsertEntry)] {
        [
            ("text", QuickInsertEntry(
                id: UUID(), section: .recent, kind: .text,
                title: "Pick up basil, pine nuts and parmesan on the way home",
                text: "Pick up basil, pine nuts and parmesan on the way home",
                expandsOnInsert: false, date: now, source: "Notes"
            )),
            ("titled", QuickInsertEntry(
                id: UUID(), section: .collection, kind: .text,
                title: "12 Basil Lane", text: "12 Basil Lane", expandsOnInsert: false,
                customTitle: "Home Address", date: now, source: "Notes"
            )),
            ("link", QuickInsertEntry(
                id: UUID(), section: .recent, kind: .url,
                title: "https://copypesto.net/guide/sync", text: "https://copypesto.net/guide/sync",
                expandsOnInsert: false, date: now, source: "Safari"
            )),
            ("code", QuickInsertEntry(
                id: UUID(), section: .recent, kind: .code,
                title: "let pesto = basil + garlic", text: "let pesto = basil + garlic + oil",
                expandsOnInsert: false, date: now, source: "Xcode"
            )),
            ("color", QuickInsertEntry(
                id: UUID(), section: .recent, kind: .color,
                title: "#2F7A49", text: "#2F7A49", expandsOnInsert: false, date: now, source: "Pasted"
            )),
            ("snippet", QuickInsertEntry(
                id: UUID(), section: .snippets, kind: .text,
                title: "Thanks, {{date}}", text: "Thanks, {{date}}",
                expandsOnInsert: true, date: now, source: "Notes"
            )),
            ("picture", QuickInsertEntry(
                id: UUID(), section: .recent, kind: .image,
                title: "Basil", text: "", expandsOnInsert: false,
                date: now, source: "Photos", thumbnail: thumbnail
            )),
            ("gif", QuickInsertEntry(
                id: UUID(), section: .recent, kind: .image,
                title: "Gif", text: "", expandsOnInsert: false,
                date: now, source: "Safari", thumbnail: thumbnail, isAnimated: true
            ))
        ]
    }

    @Test("every supported keyboard card kind renders in light and dark")
    func whenAllSupportedKindsRendered_thenLightAndDarkRender() throws {
        try FileManager.default.createDirectory(at: Self.output, withIntermediateDirectories: true)
        let entries = try sampleEntries(now: Date(timeIntervalSince1970: 1_800_000_000), thumbnail: sampleThumbnail())
        let cardSize = KeyboardLayout.cardSize(size: .medium, isRegular: false)

        for (name, entry) in entries {
            var renders: [Bool: Data] = [:]
            for dark in [false, true] {
                let view = KeyboardClipKey(entry: entry, cardSize: cardSize, feedback: nil)
                    .padding(8)
                    .background(dark ? Color.black : Color(white: 0.9))
                    .environment(\.colorScheme, dark ? .dark : .light)
                let renderer = ImageRenderer(content: view)
                renderer.scale = 2
                let image = try #require(renderer.uiImage)
                #expect(image.size == CGSize(width: cardSize.width + 16, height: cardSize.height + 16), "\(name)")
                renders[dark] = try RenderedImage.pixels(image)
                RenderedImage.saveForReview(
                    image, to: Self.output.appendingPathComponent("card-\(name)-\(dark ? "dark" : "light").png")
                )
            }
            if name != "color" {
                #expect(renders[false] != renders[true], "\(name) should differ between light and dark")
            }
        }
    }

    @Test("QuickInsertSelection excludes file clips and secrets")
    func whenQuickInsertSelectionBuilt_thenFileAndSecretsAreExcluded() throws {
        let context = try ModelContext(ModelContainerSetup.makeInMemory())
        let text = ClipboardItem(
            type: .text, previewText: "Plain text", contentHash: UUID().uuidString,
            byteSize: 10, deviceID: "dev", sequenceNumber: 1
        )
        let file = ClipboardItem(
            type: .file, previewText: "file:///Users/me/recipe.pdf", contentHash: UUID().uuidString,
            byteSize: 24, deviceID: "dev", sequenceNumber: 2
        )
        let secret = ClipboardItem(
            type: .text, previewText: "sk-proj-••••••••", sensitivity: .apiKey,
            sensitivityMaskedPreview: "sk-proj-••••••••", contentHash: UUID().uuidString,
            byteSize: 16, deviceID: "dev", sequenceNumber: 3
        )
        context.insert(text)
        context.insert(file)
        context.insert(secret)

        let set = try QuickInsertSelection.set(in: context, now: .now, text: { item in
            switch item.id {
            case text.id: "Plain text"
            case file.id: "file:///Users/me/recipe.pdf"
            case secret.id: "sk-proj-secret"
            default: nil
            }
        })
        #expect(set.entries.map(\.id) == [text.id])
    }
}
