// SPDX-License-Identifier: MIT
import AppKit
import PestoCore
import SwiftUI

/// The words for `DetailFact`s: one line, joined with a middle dot.
enum DetailFactsText {
    static func line(
        _ facts: [DetailFact], now: Date = .now, calendar: Calendar = .current, locale: Locale = .current
    )
    -> String {
        facts.map { text(for: $0, now: now, calendar: calendar, locale: locale) }.joined(separator: " · ")
    }

    static func facts(
        for item: ClipboardItem, collectionName: String?, shownText: String, wasCut: Bool, isRevealed: Bool = false
    )
    -> [DetailFact] {
        DetailPopoverContent.facts(.init(
            type: item.type,
            secretKind: isRevealed ? nil : item.sensitivity?.badgeLabel,
            isRemote: item.isRemote,
            copiedAt: item.copiedAt,
            byteSize: item.byteSize,
            characterCount: item.textLength,
            shownText: shownText,
            wasCut: wasCut,
            language: item.detectedLanguage,
            fileCount: item.type == .file ? FileClip.urls(from: item.displayPreviewText).count : 0,
            rgb: item.type == .color ? colorComponents(of: item.gridPreview) : nil,
            collectionName: collectionName,
            pixelWidth: item.pixelWidth,
            pixelHeight: item.pixelHeight,
            pasteCount: item.pasteCount,
            mediaFormat: DetailPopoverContent.mediaFormat(
                type: item.type, mimeType: item.mimeType, isTemplate: item.isTemplate
            )
        ))
    }

    static func facts(
        for clip: HoverClip, collectionName: String?, shownText: String, wasCut: Bool, isRevealed: Bool
    )
    -> [DetailFact] {
        DetailPopoverContent.facts(.init(
            type: clip.type,
            secretKind: isRevealed ? nil : clip.sensitivity?.badgeLabel,
            isRemote: clip.isRemote,
            copiedAt: clip.copiedAt,
            byteSize: clip.byteSize,
            characterCount: clip.textLength,
            shownText: shownText,
            wasCut: wasCut,
            language: clip.detectedLanguage,
            fileCount: clip.type == .file ? FileClip.urls(from: clip.mediaPreview).count : 0,
            rgb: clip.type == .color ? colorComponents(of: clip.preview) : nil,
            collectionName: collectionName,
            pixelWidth: clip.pixelWidth,
            pixelHeight: clip.pixelHeight,
            pasteCount: clip.pasteCount,
            mediaFormat: DetailPopoverContent.mediaFormat(
                type: clip.type, mimeType: clip.mimeType, isAnimated: clip.mediaIsAnimated, isTemplate: clip.isTemplate
            )
        ))
    }

    private static func colorComponents(of preview: String) -> DetailPopoverContent.RGB? {
        guard let color = ColorStringDetector.detectWholeColor(in: preview),
              let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        func channel(_ value: CGFloat) -> Int {
            Int((value * 255).rounded())
        }
        return .init(
            red: channel(rgb.redComponent),
            green: channel(rgb.greenComponent),
            blue: channel(rgb.blueComponent)
        )
    }

    static func text(for fact: DetailFact, now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        switch fact {
        case .fromPhone: String(localized: "From iPhone")
        case let .copied(date): when(date, now: now, calendar: calendar, locale: locale)
        case let .language(name): name
        case let .format(label): label == "Snippet" ? String(localized: "Snippet") : label
        case let .secretKind(kind): kind
        case let .collection(name): String(localized: "In \(name)")
        case let .pasteCount(count): String(localized: "Pasted \(count) times")
        default: measureText(for: fact)
        }
    }

    private static func measureText(for fact: DetailFact) -> String {
        switch fact {
        case let .characters(count): String(localized: "\(count) characters")
        case let .charactersShown(shown, total):
            String(localized: "First \(shown.formatted()) of \(total.formatted()) characters")
        case let .lines(count): String(localized: "\(count) lines")
        case let .bytes(count): ByteCountFormatter.string(fromByteCount: Int64(count), countStyle: .file)
        case let .dimensions(width, height): "\(width) × \(height) px"
        case let .files(count): String(localized: "\(count) files")
        case let .rgb(red, green, blue): String(localized: "RGB \(red), \(green), \(blue)")
        default: ""
        }
    }

    static func when(_ date: Date, now: Date, calendar: Calendar, locale: Locale = .current) -> String {
        let style = Date.FormatStyle(locale: locale, calendar: calendar, timeZone: calendar.timeZone)
        let time = date.formatted(Date.FormatStyle(
            date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone
        ))
        if calendar.isDate(date, inSameDayAs: now) { return String(localized: "Today, \(time)") }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: now),
           calendar.isDate(date, inSameDayAs: yesterday) { return String(localized: "Yesterday, \(time)") }
        let sameYear = calendar.isDate(date, equalTo: now, toGranularity: .year)
        let day = sameYear
            ? date.formatted(style.month(.abbreviated).day())
            : date.formatted(style.year().month(.abbreviated).day())
        return "\(day), \(time)"
    }
}
