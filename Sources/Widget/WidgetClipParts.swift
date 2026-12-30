// SPDX-License-Identifier: MIT
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif
#if PESTO_MOBILE_TESTS
import PestoMobileUI
#endif
import SwiftUI
import WidgetKit

/// The quiet line at a card's foot: where it came from and its age as the card writes it, then the pin in the accent;
/// for a moment after an in-place copy, Copied in the accent instead.
struct WidgetFootLine: View {
    let clip: WidgetClip
    let now: Date
    let accent: Color
    var ink: Color?
    var copied = false
    var showsGIF = false
    var appIcon: Data?

    var body: some View {
        HStack(spacing: 4) {
            if !copied, let appIcon, let image = WidgetPicture.downsampledImage(from: appIcon, maxPixel: 40) {
                WidgetPicture.image(image)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: 13, height: 13)
                    .clipShape(.rect(cornerRadius: 3, style: .continuous))
                    .accessibilityHidden(true)
            }
            if copied {
                Label("Copied", systemImage: "checkmark.circle.fill")
                    .fontWeight(.semibold)
                    .foregroundStyle(ink ?? accent)
            } else {
                ViewThatFits(in: .horizontal) {
                    Text(WidgetClipSpeech.foot(clip, now: now))
                    Text(CardAge.text(interval: now.timeIntervalSince(clip.date)))
                }
                .foregroundStyle(ink.map { $0.opacity(0.8) } ?? Color.primary.opacity(0.7))
                if showsGIF {
                    Text(verbatim: "GIF")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(ink ?? Color.primary)
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .overlay(
                            Capsule().strokeBorder((ink ?? Color.primary).opacity(0.35), lineWidth: 0.75)
                        )
                }
                if clip.isPinned {
                    Image(systemName: "pin.fill")
                        .imageScale(.small)
                        .foregroundStyle(ink ?? accent)
                        .accessibilityHidden(true)
                }
            }
        }
        .font(.caption2)
        .lineLimit(1)
    }
}

/// A picture as its card draws it: filling the tile when its shape is near a card's (ADR 0015), otherwise whole over a
/// blurred, darkened copy of itself, or over the tile's own ground when it is transparent (ADR 0015); the picture
/// symbol when the snapshot has no thumbnail.
struct WidgetPicture: View {
    let data: Data?
    var sourceBundleID: String?
    var signals: PictureSignals?

    @Environment(\.widgetRenderingMode) private var renderingMode

    /// The foot line's height in a tile, which a wide picture shown whole clears (ADR 0015). Out of full color the
    /// picture has a place of its own above the line.
    private var footerBand: CGFloat {
        renderingMode == .fullColor ? 28 : 0
    }

    /// Decodes widget thumbnails lazily at exact tile pixel dimensions (`maxPixel`) so `PestoWidget` stays well
    /// below iOS WidgetKit's 30 MB Jetsam ceiling (E2).
    static func downsampledImage(from data: Data, maxPixel: Int) -> PlatformImage? {
        guard let cgImage = ImageDownsampler.thumbnailCGImage(from: data, maxPixel: maxPixel) else {
            return PlatformImage(data: data)
        }
        #if os(macOS)
        return PlatformImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        #else
        return PlatformImage(cgImage: cgImage, scale: 1, orientation: .up)
        #endif
    }

    var body: some View {
        if let data, let image = Self.downsampledImage(from: data, maxPixel: 360) {
            let aspect = image.size.height > 0 ? Double(image.size.width / image.size.height) : 1
            let isTransparent = signals?.hasTransparency == true
            let fit = PictureFit.decide(
                aspectRatio: aspect,
                isScreenCapture: ScreenCaptureApps.isCapture(sourceBundleID: sourceBundleID, signals: signals),
                isTransparent: isTransparent
            )
            if fit.fills {
                Color.clear
                    .overlay(alignment: fit == .fillFromTop ? .top : .center) {
                        Self.filling(image)
                    }
                    .clipped()
                    .contentShape(.rect)
            } else {
                let smallBackdrop = Self.downsampledImage(from: data, maxPixel: 12) ?? image
                backdrop(smallBackdrop, isTransparent: isTransparent)
                    .overlay {
                        let band = footerBand
                        let placement = PictureFrameLayout { size in
                            PictureFrame.fitted(aspectRatio: aspect, in: size, footerBand: band)
                        }
                        placement {
                            Self.filling(image)
                        }
                    }
                    .clipped()
                    .contentShape(.rect)
            }
        } else {
            Image(systemName: "photo")
                .font(.title2)
                .foregroundStyle(Color.primary.opacity(0.7))
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

extension WidgetPicture {
    @ViewBuilder
    private func backdrop(_ image: PlatformImage, isTransparent: Bool) -> some View {
        switch PictureBackdrop.decide(hasTransparency: isTransparent) {
        case .blurredCopy where renderingMode != .fullColor:
            Color.clear
        case .blurredCopy:
            Color.black
                .overlay {
                    Self.image(image).resizable().interpolation(.high).scaledToFill().opacity(0.65)
                }
        case .cardGround:
            Color.clear
        }
    }

    /// In its own colors on a Clear or Tinted Home Screen too, where it would otherwise be one block of the tint.
    private static func filling(_ image: PlatformImage) -> some View {
        Self.image(image).resizable().widgetAccentedRenderingMode(.fullColor).scaledToFill()
    }

    static func image(_ image: PlatformImage) -> Image {
        #if os(macOS)
        Image(nsImage: image)
        #else
        Image(uiImage: image)
        #endif
    }
}

/// What VoiceOver and the foot line say about a clip.
enum WidgetClipSpeech {
    static func foot(_ clip: WidgetClip, now: Date) -> String {
        let age = CardAge.text(interval: now.timeIntervalSince(clip.date))
        return [clip.source, age].compactMap(\.self).joined(separator: " \u{00B7} ")
    }

    static func label(_ clip: WidgetClip, now: Date) -> String {
        let shown: String = switch clip.kind {
        case .url: clip.linkHost ?? clip.text
        case .color: clip.colorHex.map { "#\($0)" } ?? clip.text
        default: CardPreviewText.spokenExcerpt(clip.shownText)
        }
        let age = CardAge.spoken(interval: now.timeIntervalSince(clip.date))
        let pinned = clip.isPinned ? String(localized: "Pinned") : nil
        return [clip.kind.presentation.label, shown, clip.source, age, pinned].compactMap(\.self)
            .filter { !$0.isEmpty }.joined(separator: ", ")
    }

    static func hint(_ tap: WidgetTap, kind: ClipboardType) -> String {
        switch tap {
        case .copyInPlace: String(localized: "Copies this clip")
        case let .link(url):
            switch WidgetLink.target(in: url)?.action {
            case .copy: String(localized: "Opens Pesto and copies this clip")
            case .open where kind == .url: String(localized: "Opens this link")
            default: String(localized: "Opens this clip in Pesto")
            }
        }
    }
}
