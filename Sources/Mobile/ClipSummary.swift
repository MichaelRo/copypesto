// SPDX-License-Identifier: MIT
import Foundation
import PestoCore

/// What a row says about a clip: its main line, a second line where the kind has one, and where it came from. A
/// covered clip says only its mask or its kind, never its content.
struct ClipSummary: Equatable {
    enum Visual: Equatable {
        case symbol(String)
        case picture
        case swatch(HexColorComponents)
    }

    let title: String
    let detail: String?
    let source: String?
    let visual: Visual
    let isPinned: Bool
    let isCovered: Bool

    @MainActor
    static func make(
        _ item: ClipboardItem,
        concealment: CardConcealment,
        coveredForPrivacy: Bool = false,
        peerDeviceNames: [String: String] = [:], sourceApp: SyncAppCatalog.Entry? = nil
    )
    -> ClipSummary {
        let covered = concealment.isConcealed
        let type = item.type
        let origin = CardFootLine.origin(of: item, peerDeviceNames: peerDeviceNames, sourceApp: sourceApp)
        let source = item.isRemote ? String(localized: "Another device") : (origin.appName ?? origin.deviceName)
        if covered {
            let masked = item.sensitivityRaw != nil && !coveredForPrivacy && !concealment.isNSFWBlurred
                && !item.analysisPending
            let kind = masked ? maskedTitle(item) : coveredTitle(for: type, item: item)
            // A name is not the secret (ADR 0015); the screen-share cover says none.
            let named = coveredForPrivacy ? nil : CardTitles.clean(item.customTitle)
            let title = named.map { "\($0), \(kind)" } ?? kind
            return ClipSummary(
                title: title, detail: masked ? item.sensitivity?.badgeLabel : nil,
                source: masked ? source : nil,
                visual: .symbol(masked ? "lock" : "eye.slash"), isPinned: item.isPinned,
                isCovered: true
            )
        }
        let preview = item.gridPreview
        let custom = item.customTitle.flatMap { $0.isEmpty ? nil : $0 }
        switch type {
        case .url:
            let host = LinkDisplay.parse(preview)?.host
            let title = custom ?? item.ogTitle ?? host ?? preview
            let address = preview.trimmingCharacters(in: .whitespacesAndNewlines)
            let alongside = custom != nil ? CardTitles.clean(item.ogTitle) : nil
            let detail = alongside
                ??
                (item.ogTitle != nil || custom != nil ? LinkDisplay
                    .siteName(item.ogSiteName, of: preview) ?? address : address)
            return ClipSummary(
                title: title, detail: detail == title ? nil : detail, source: source,
                visual: .symbol(type.presentation.symbolName), isPinned: item.isPinned, isCovered: false
            )
        case .image:
            let size = item.pixelWidth.flatMap { width in item.pixelHeight.map { "\(width) × \($0)" } }
            return ClipSummary(
                title: custom ?? String(localized: "Picture"), detail: size, source: source, visual: .picture,
                isPinned: item.isPinned, isCovered: false
            )
        case .color:
            let visual: Visual = ColorLiteralParser.color(fromWholeString: preview).map(Visual.swatch)
                ?? .symbol(type.presentation.symbolName)
            return ClipSummary(
                title: custom ?? preview, detail: nil, source: source, visual: visual, isPinned: item.isPinned,
                isCovered: false
            )
        case .file:
            let files = FileClip.summary(of: preview)
            return ClipSummary(
                title: custom ?? files.title, detail: files.subtitle.isEmpty ? nil : files.subtitle, source: source,
                visual: .symbol(type.presentation.symbolName), isPinned: item.isPinned, isCovered: false
            )
        case .text, .code:
            let excerpt = CardPreviewText.spokenExcerpt(item.cardText)
            return ClipSummary(
                title: custom ?? excerpt, detail: custom == nil ? nil : excerpt, source: source,
                visual: .symbol(type.presentation.symbolName), isPinned: item.isPinned, isCovered: false
            )
        }
    }

    /// A secret's mask, and for a picture its kind and what it holds, since a picture has no text to mask (ADR 0003).
    /// What VoiceOver reads as the title: a link with its own title says the page's title too (ADR 0015).
    static func spokenTitle(_ summary: ClipSummary, of item: ClipboardItem) -> String {
        guard !summary.isCovered, item.type == .url, CardTitles.clean(item.customTitle) != nil,
              let page = CardTitles.clean(item.ogTitle) else { return summary.title }
        return summary.title + ", " + page
    }

    private static func maskedTitle(_ item: ClipboardItem) -> String {
        guard item.type == .image else { return item.gridPreview }
        let kind = coveredTitle(for: .image, item: item)
        return item.sensitivity.map { "\(kind), \($0.badgeLabel)" } ?? kind
    }

    private static func coveredTitle(for type: ClipboardType, item: ClipboardItem) -> String {
        if item.analysisPending { return String(localized: "Checking this clip") }
        return type == .image ? String(localized: "Hidden picture") : String(localized: "Hidden clip")
    }
}
