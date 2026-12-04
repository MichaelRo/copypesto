// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftData
import SwiftUI
import XCTest
@testable import Pesto

/// ADR 0094: the person's title is a kicker above a link's page title; a secret keeps its title; the screen-share cover
/// shows none. Each case is drawn at the Large and the Small card, light and dark.
@MainActor
extension ClipboardCardTests {
    private static let docsURL = "https://developer.apple.com/documentation/swiftui/view/accessibilitylabel"

    private func link(in ctx: ModelContext, title: String?, page: String? = "View | Apple Developer Documentation")
    -> ClipboardItem {
        let item = makeItem(in: ctx, type: .url, preview: Self.docsURL)
        item.sourceAppName = "Safari"
        item.customTitle = title
        item.ogTitle = page
        item.ogSiteName = page == nil ? nil : "Apple Developer"
        return item
    }

    private func eachSizeAndScheme(_ body: (CGSize, String, ColorScheme) throws -> Void) rethrows {
        for (width, label) in [(200, "large"), (160, "small")] {
            try withCardWidth(width) {
                let size = CardMetrics.dimensions(width: width)
                try body(size, label, .dark)
                try body(size, label + "-light", .light)
            }
        }
    }

    func test_richLink_withAndWithoutTitle() throws {
        let ctx = try makeContext()
        let favicon = samplePicture(size: CGSize(width: 32, height: 32))
        let untitled = link(in: ctx, title: nil)
        let titled = link(in: ctx, title: "SwiftUI accessibility notes")
        try eachSizeAndScheme { size, label, scheme in
            snapshotCard(
                ClipboardCard(item: untitled, shortcutNumber: 1, urlFavicon: favicon),
                named: "untitled-\(label)", colorScheme: scheme, cardSize: size
            )
            snapshotCard(
                ClipboardCard(item: titled, shortcutNumber: 1, urlFavicon: favicon),
                named: "titled-\(label)", colorScheme: scheme, cardSize: size
            )
        }
    }

    func test_richLink_renameModeMatchesTheRestingLayout() throws {
        let ctx = try makeContext()
        let favicon = samplePicture(size: CGSize(width: 32, height: 32))
        let titled = link(in: ctx, title: "SwiftUI accessibility notes")
        snapshotCard(
            ClipboardCard(item: titled, shortcutNumber: 1, urlFavicon: favicon, isRenamingTitle: true),
            named: "renaming"
        )
    }

    func test_colorCard_renameModeKeepsTheFullBleedLayout() throws {
        let ctx = try makeContext()
        let item = makeItem(in: ctx, type: .color, preview: "#3F7D4E")
        item.customTitle = "Basil green"
        snapshotCard(ClipboardCard(item: item, shortcutNumber: 1, isRenamingTitle: true), named: "color-renaming")
    }

    func test_plainLink_withAndWithoutTitle() throws {
        let ctx = try makeContext()
        let untitled = link(in: ctx, title: nil, page: nil)
        let titled = link(in: ctx, title: "SwiftUI accessibility notes", page: nil)
        try eachSizeAndScheme { size, label, scheme in
            snapshotCard(
                ClipboardCard(item: untitled, shortcutNumber: 1),
                named: "untitled-\(label)", colorScheme: scheme, cardSize: size
            )
            snapshotCard(
                ClipboardCard(item: titled, shortcutNumber: 1),
                named: "titled-\(label)", colorScheme: scheme, cardSize: size
            )
        }
    }

    func test_pictureLink_withAndWithoutTitle() throws {
        let ctx = try makeContext()
        let picture = samplePicture(aspect: 1.9)
        let favicon = samplePicture(size: CGSize(width: 32, height: 32))
        let untitled = link(in: ctx, title: nil)
        let titled = link(in: ctx, title: "SwiftUI accessibility notes")
        try eachSizeAndScheme { size, label, scheme in
            snapshotCard(
                ClipboardCard(item: untitled, shortcutNumber: 1, urlOGImage: picture, urlFavicon: favicon),
                named: "untitled-\(label)", colorScheme: scheme, cardSize: size
            )
            snapshotCard(
                ClipboardCard(item: titled, shortcutNumber: 1, urlOGImage: picture, urlFavicon: favicon),
                named: "titled-\(label)", colorScheme: scheme, cardSize: size
            )
        }
    }

    func test_titledHiddenSecret_showsTheTitleAndNotTheValue() throws {
        let ctx = try makeContext()
        let item = makeItem(
            in: ctx, type: .text, preview: "4111111111111111", sensitivity: .creditCard,
            maskedPreview: "\u{2022}\u{2022}\u{2022}\u{2022} \u{2022}\u{2022}\u{2022}\u{2022} 1111"
        )
        item.sourceAppName = "1Password"
        item.customTitle = "Work Visa"
        try eachSizeAndScheme { size, label, scheme in
            snapshotCard(
                ClipboardCard(item: item, shortcutNumber: 1),
                named: label,
                colorScheme: scheme,
                cardSize: size
            )
        }
    }

    func test_screenShareCover_showsNoTitleOfAnyKind() throws {
        let ctx = try makeContext()
        let secret = makeItem(
            in: ctx, type: .text, preview: "4111111111111111", sensitivity: .creditCard,
            maskedPreview: "\u{2022}\u{2022}\u{2022}\u{2022} 1111"
        )
        secret.customTitle = "Work Visa"
        let page = link(in: ctx, title: "SwiftUI accessibility notes")
        snapshotCard(ClipboardCard(item: secret, shortcutNumber: 1, isPrivacyBlurred: true), named: "secret")
        snapshotCard(ClipboardCard(item: page, shortcutNumber: 1, isPrivacyBlurred: true), named: "link")
    }

    func test_contentFilterBlur_showsTheTitleAsAKicker() throws {
        let ctx = try makeContext()
        let item = makeItem(in: ctx, type: .text, preview: "Something the filter hides")
        item.isNSFW = true
        item.customTitle = "Reference photo"
        snapshotCard(ClipboardCard(item: item, shortcutNumber: 1))
    }
}
