// SPDX-License-Identifier: MIT
import PestoCore
import SwiftUI

/// Copy As, Copy Recognized Text and Save to Photos, in a card's menu and the detail's More menu, for the clips that
/// offer them (`CardCopyActions`). The transforms are the Mac's, grouped as its menu groups them.
struct CopyActionsMenu: View {
    static let copyAsSymbol = "doc.badge.gearshape"

    /// A card's menu draws the parts apart (Copy As in one group, Save to Photos in another, Decode JWT with the
    /// open actions); the detail's More menu draws them all.
    enum Part {
        case all, copyAs, saveToPhotos, decodeJWT
    }

    let item: ClipboardItem
    var part = Part.all
    /// A link's page title and whether it has a preview picture, for Copy As in a card's menu.
    var pageTitle: String?
    var hasLinkPicture = false
    @Environment(MobileAppState.self) private var appState
    @Environment(LibraryModel.self) private var library

    var body: some View {
        let offer = appState.copyOffer(for: item)
        if offer.offersDecodeJWT, part == .all || part == .decodeJWT {
            Button("Decode JWT", systemImage: "curlybraces") { Task { await appState.decodeJWT(item) } }
        }
        if part == .copyAs {
            copyAsMenu(offer)
        } else if part == .all {
            allCopyRows(offer)
        }
        if offer.offersSaveToPhotos, part == .all || part == .saveToPhotos {
            Button("Save to Photos", systemImage: "square.and.arrow.down") {
                Task { await appState.saveToPhotos(item) }
            }
        }
    }

    /// One Copy As: the formats, a color's formats, the text read in a picture, and a link's page title and picture.
    /// When Recognized Text is the only Copy As option (every image with OCR), unwrap the 1-item submenu into a direct
    /// top-level "Copy Recognized Text" button (D12).
    @ViewBuilder
    private func copyAsMenu(_ offer: CardCopyActions.Offer) -> some View {
        let hasLinkParts = item.type == .url && item.sensitivityRaw == nil && (pageTitle != nil || hasLinkPicture)
        let hasOtherCopyAs = !offer.structured.isEmpty || !offer.transforms.isEmpty
            || !offer.colorFormats.isEmpty || hasLinkParts
        if offer.offersRecognizedText, !hasOtherCopyAs {
            Button("Copy Recognized Text", systemImage: "text.viewfinder") {
                Task { await didCopy(appState.copyRecognizedText(of: item), flashes: false) }
            }
        } else if hasOtherCopyAs || offer.offersRecognizedText {
            Menu("Copy As", systemImage: Self.copyAsSymbol) {
                if !offer.structured.isEmpty {
                    rows(offer.structured)
                    Divider()
                }
                transformRows(offer.transforms)
                ForEach(offer.colorFormats, id: \.self) { format in
                    Button(format.title) { didCopy(appState.copyColor(item, as: format)) }
                }
                if offer.offersRecognizedText {
                    Button("Recognized Text", systemImage: "text.viewfinder") {
                        Task { await didCopy(appState.copyRecognizedText(of: item), flashes: false) }
                    }
                }
                if hasLinkParts {
                    if pageTitle != nil {
                        Button("Page Title", systemImage: "text.quote") {
                            if appState.copyPageTitle(item) { library.didCopy(item.id) }
                        }
                    }
                    if hasLinkPicture {
                        Button("Preview Image", systemImage: "photo") {
                            if appState.copyLinkPreviewImage(item) { library.didCopy(item.id) }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func allCopyRows(_ offer: CardCopyActions.Offer) -> some View {
        if !offer.structured.isEmpty || !offer.transforms.isEmpty {
            Menu("Copy As", systemImage: Self.copyAsSymbol) {
                if !offer.structured.isEmpty {
                    rows(offer.structured)
                    Divider()
                }
                transformRows(offer.transforms)
            }
        }
        if !offer.colorFormats.isEmpty {
            Menu("Copy As", systemImage: "eyedropper") {
                ForEach(offer.colorFormats, id: \.self) { format in
                    Button(format.title) { didCopy(appState.copyColor(item, as: format)) }
                }
            }
        }
        if offer.offersRecognizedText {
            Button("Copy Recognized Text", systemImage: "text.viewfinder") {
                Task { await didCopy(appState.copyRecognizedText(of: item), flashes: false) }
            }
        }
    }

    @ViewBuilder
    private func transformRows(_ transforms: [TextTransform]) -> some View {
        let sections = TextTransform.grouped(transforms)
        ForEach(sections.filter { !$0.group.isSubmenu }, id: \.group) { section in
            rows(section.transforms)
        }
        ForEach(sections.filter(\.group.isSubmenu), id: \.group) { section in
            Menu(section.group.title) { rows(section.transforms) }
        }
    }

    private func rows(_ transforms: [TextTransform]) -> some View {
        ForEach(transforms, id: \.self) { transform in
            Button(transform.rawValue, systemImage: transform.symbolName) {
                didCopy(appState.copyTransformed(item, by: transform))
            }
        }
    }

    private func didCopy(_ copied: Bool, flashes: Bool = true) {
        if copied, flashes { library.didCopy(item.id) }
    }
}
