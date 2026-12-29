// SPDX-License-Identifier: MIT
#if DEBUG || PESTO_TEST_HOOKS
import Foundation

/// Cross-platform realistic power-user clip generator for macOS and iOS smoothness benchmarks
/// (`SeedProfile.realistic`).
/// Exercises every v1.14.0 card specimen face, picture aspect ratio & adaptive matte, multi-frame animated GIFs,
/// offline link previews, heavy 15–65 KB JSON/logs, RTL Hebrew/Arabic, rich Markdown, wide tables, valid snippets,
/// all secret & cover states, all 10 file visual families/stacks/remote/missing states, rich metadata/marks/tags,
/// manual/smart/locked/emoji collections, and 12 synced Mac source apps.
public enum RealisticSeed {
    public enum PictureArchetype: Int, CaseIterable, Sendable {
        case portraitScreenshot
        case wideScreenshot
        case ultrawideBanner
        case photo4x3
        case tallReceiptOCR
        case transparentLightLogo
        case transparentDarkLogo
        case tinyIcon
        case highResDesktop
        case secretCardPhoto
    }

    public enum FileSpec: Sendable {
        case localPDF(Int)
        case localCode(Int)
        case localBracesCode(Int)
        case localDocument(Int)
        case localSpreadsheet(Int)
        case localPresentation(Int)
        case localVectorDesign(Int)
        case localRasterDesign(Int)
        case localVideo(Int)
        case localAudio(Int)
        case localArchive(Int)
        case localGeneric(Int)
        case localAnimatedGIF(Int)
        case localFolder(Int)
        case stack(count: Int, index: Int)
        case missingLocal(Int)
        case remoteMac(Int)
    }

    public enum Payload: Sendable {
        case text(String)
        case file(FileSpec)
        case picture(PictureArchetype, seed: Int)
        case gif(variant: Int, seed: Int)
    }

    public struct Collection: Sendable {
        public let id: UUID
        public let name: String
        public let symbol: String
        public let colorHex: String
        public let isSmart: Bool
        public let smartRuleSet: PredicateRuleSet?
        public let isLocked: Bool
        public let triggerBundleID: String?
    }

    public struct LinkPreviewSpec: Sendable {
        public let ogTitle: String
        public let ogSiteName: String
        public let hasImage: Bool
    }

    public struct Entry: Sendable {
        public let id: UUID
        public let index: Int
        public let timestamp: Date
        public let payload: Payload
        public let appBundleID: String
        public let collectionID: UUID?
        public let isPinned: Bool
        public let pinnedHotkeyIndex: Int?
        public let forcedType: ClipboardType?
        public let forcedLanguage: String?
        public let customTitle: String?
        public let userNote: String?
        public let tags: [String]
        public let mark: ClipMark?
        public let pasteCount: Int
        public let expiresInSeconds: TimeInterval?
        public let linkPreview: LinkPreviewSpec?
        public let recognizedText: String?
        public let forceSecretCategory: SensitivityCategory?
        public let isAlwaysCovered: Bool
        public let isNSFW: Bool
        public let isConcealedCopy: Bool
        public let isRemoteSync: Bool
        public let isUniversalClipboard: Bool
        public let captureMethod: CaptureMethod
        public let fieldMemory: [String: String]?
    }

    public static let macCount = 1200
    public static let mobileCount = 1200
    public static let handoffDeviceID = "realistic-mac-studio"

    public static func resolvedCount(defaultCount: Int) -> Int {
        if let raw = ProcessInfo.processInfo.environment["PESTO_UITEST_REALISTIC_COUNT"],
           let parsed = Int(raw), parsed > 0
        {
            return min(parsed, 5000)
        }
        return defaultCount
    }

    public static let collections: [Collection] = [
        Collection(
            id: makeID(group: 2, number: 1), name: "Trip", symbol: "✈️",
            colorHex: "#317CB3", isSmart: false, smartRuleSet: nil, isLocked: false, triggerBundleID: nil
        ),
        Collection(
            id: makeID(group: 2, number: 2), name: "Recipes", symbol: "🍕",
            colorHex: "#BF584D", isSmart: false, smartRuleSet: nil, isLocked: false, triggerBundleID: nil
        ),
        Collection(
            id: makeID(group: 2, number: 3), name: "Work", symbol: "briefcase.fill",
            colorHex: "#986F37", isSmart: false, smartRuleSet: nil, isLocked: false, triggerBundleID: nil
        ),
        Collection(
            id: makeID(group: 2, number: 4), name: "Design", symbol: "paintpalette.fill",
            colorHex: "#8A62AD", isSmart: false, smartRuleSet: nil, isLocked: false, triggerBundleID: nil
        ),
        Collection(
            id: makeID(group: 2, number: 5), name: "Dev", symbol: "chevron.left.forwardslash.chevron.right",
            colorHex: "#307A61", isSmart: false, smartRuleSet: nil, isLocked: false,
            triggerBundleID: "com.apple.dt.Xcode"
        ),
        Collection(
            id: makeID(group: 2, number: 6), name: "Receipts & Quarterly Expenses", symbol: "🧾",
            colorHex: "#5C7A52", isSmart: false, smartRuleSet: nil, isLocked: false, triggerBundleID: nil
        ),
        Collection(
            id: PredicateRuleSet.snippetsCollectionID, name: "Snippets", symbol: "text.badge.plus",
            colorHex: "#2F7A49", isSmart: true, smartRuleSet: .snippets, isLocked: false, triggerBundleID: nil
        ),
        Collection(
            id: makeID(group: 2, number: 8), name: "Marked", symbol: "bookmark.fill",
            colorHex: "#C95A49", isSmart: true,
            smartRuleSet: PredicateRuleSet(
                combinator: .and,
                groups: [.init(combinator: .and, rules: [PredicateRule(field: .isMarked, op: .isTrue, value: .none)])]
            ),
            isLocked: false, triggerBundleID: nil
        ),
        Collection(
            id: makeID(group: 2, number: 9), name: "Code", symbol: "curlybraces",
            colorHex: "#3B6FA8", isSmart: true,
            smartRuleSet: PredicateRuleSet(
                combinator: .and,
                groups: [.init(
                    combinator: .and,
                    rules: [PredicateRule(field: .contentShape, op: .equals, value: .string("code"))]
                )]
            ),
            isLocked: false, triggerBundleID: nil
        ),
        Collection(
            id: makeID(group: 2, number: 10), name: "Vault", symbol: "lock.fill",
            colorHex: "#6D6E71", isSmart: false, smartRuleSet: nil, isLocked: true, triggerBundleID: nil
        )
    ]

    public static let manualCollections: [Collection] = collections.filter { !$0.isSmart && !$0.isLocked }
    public static let lockedCollectionID = makeID(group: 2, number: 10)

    public static let sourceApps: [SourceAppRecord] = [
        sourceApp("com.apple.Safari", "Safari", "#2E7DD6"),
        sourceApp("com.apple.dt.Xcode", "Xcode", "#1B73E8"),
        sourceApp("com.apple.Terminal", "Terminal", "#3B4046"),
        sourceApp("com.apple.finder", "Finder", "#3A88E5"),
        sourceApp("com.apple.Notes", "Notes", "#D6A328"),
        sourceApp("com.apple.MobileSMS", "Messages", "#37B44A"),
        sourceApp("com.apple.mail", "Mail", "#2C82E0"),
        sourceApp("com.apple.Preview", "Preview", "#4A90D9"),
        sourceApp("com.apple.screencaptureui", "Screenshot", "#5856D6"),
        sourceApp("com.apple.iWork.Numbers", "Numbers", "#3AA655"),
        sourceApp("com.apple.ColorSyncUtility", "ColorSync Utility", "#A855C7"),
        sourceApp("com.figma.Desktop", "Figma", "#A259FF"),
        sourceApp("com.tinyspeck.slackmacgap", "Slack", "#611F69")
    ]

    public static func entries(count: Int, now: Date = .now) -> [Entry] {
        // Oldest first so index 0 ends up newest at the top of the library/shelf.
        (0..<count).reversed().map { index in
            makeEntry(at: index, now: now)
        }
    }

    static func makeID(group: UInt8, number: Int) -> UUID {
        let hi = UInt32(max(0, number) & 0xFFFF_FFFF)
        let bytes = String(format: "5E3D0A52-0000-4000-%02X00-%012X", group, hi)
        return UUID(uuidString: bytes) ?? UUID()
    }

    private static func sourceApp(_ bundleID: String, _ name: String, _ colorHex: String) -> SourceAppRecord {
        SourceAppRecord(
            bundleID: bundleID,
            displayName: name,
            iconData: RealisticSeedArt.appIconPNG(colorHex: colorHex, label: String(name.prefix(1))),
            dominantColorHex: colorHex
        )
    }

    static func distributedTimestamp(for index: Int, now: Date) -> Date {
        let offsetSeconds: TimeInterval = switch index {
        case 0..<12: Double(index) * 90 + 30
        case 12..<40: 1200 + Double(index - 12) * 900
        case 40..<120: 27_000 + Double(index - 40) * 3600
        default: min(25 * 86_400, 315_000 + Double(index - 120) * 1650)
        }
        return now.addingTimeInterval(-offsetSeconds)
    }

    static func validUPSTracking(seed: Int) -> String {
        let body = String(format: "999AA101234%04d", seed % 10_000)
        var oddSum = 0
        var evenSum = 0
        for (pos, byte) in body.utf8.enumerated() {
            let digit: Int = (byte >= 0x30 && byte <= 0x39)
                ? Int(byte - 0x30)
                : (Int(byte - 0x41) + 2) % 10
            if pos.isMultiple(of: 2) { oddSum += digit } else { evenSum += digit }
        }
        let check = (10 - ((oddSum + evenSum * 2) % 10)) % 10
        return "1Z\(body)\(check)"
    }

    static func validUSPSTracking(seed: Int) -> String {
        let prefix = String(format: "94001118992233445%04d", seed % 10_000)
        var sum = 0
        for (index, byte) in prefix.utf8.reversed().enumerated() {
            sum += Int(byte - 0x30) * (index.isMultiple(of: 2) ? 3 : 1)
        }
        let check = (10 - (sum % 10)) % 10
        return "\(prefix)\(check)"
    }

    static func validCreditCard(seed: Int) -> String {
        let base = String(format: "42424242424%04d", 1000 + seed % 8999)
        let digits = base.utf8.map { Int($0 - 0x30) }
        var sum = 0
        for (offset, digit) in digits.reversed().enumerated() {
            if offset.isMultiple(of: 2) {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += digit
            }
        }
        let check = (10 - (sum % 10)) % 10
        let full = "\(base)\(check)"
        let idx4 = full.index(full.startIndex, offsetBy: 4)
        let idx8 = full.index(idx4, offsetBy: 4)
        let idx12 = full.index(idx8, offsetBy: 4)
        return "\(full[..<idx4]) \(full[idx4..<idx8]) \(full[idx8..<idx12]) \(full[idx12...])"
    }

    static func receiptOCRText(at index: Int) -> String {
        let base = """
        MERCATO ORIENTALE GENOVA — RECEIPT #\(1000 + index)
        Basilico Genovese DOP (3 bunches) .......... €6.90
        Pinoli Italiani 150g ....................... €9.40
        Parmigiano Reggiano 24m 300g ............... €11.80
        Pecorino Fiore Sardo 150g .................. €5.60
        Olio Extra Vergine Riviera Ligure 500ml .... €14.50
        Aglio di Vessalico ......................... €2.20
        Sale Marino Grosso ......................... €1.40
        SUBTOTAL ................................... €51.80
        IVA (10%) .................................. €5.18
        TOTAL PAID (Contactless) ................... €56.98
        Thank you for shopping local — Batch \(index)
        """
        return Array(repeating: base, count: 8).joined(separator: "\n")
    }

    static func realisticTitle(at index: Int) -> String {
        let titles = [
            "Launch Checklist", "Dinner Prep", "API Contract", "Sprint Notes",
            "Genoa Directions", "Invoice Q4", "Color Tokens", "Keyboard Notes"
        ]
        return "\(titles[index % titles.count]) #\(index)"
    }

    static func realisticNote(at index: Int) -> String {
        "Verified for v1.14 smoothness benchmark (item #\(index)).\nKeep synced across Mac and iPhone."
    }

    static func realisticTags(at index: Int) -> [String] {
        let sets: [[String]] = [
            ["release", "ios"], ["recipe", "dinner"], ["design", "cards"],
            ["perf", "120hz"], ["receipt", "q4"], ["hebrew", "rtl"]
        ]
        return sets[index % sets.count]
    }
}
#endif
