// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation
import UniformTypeIdentifiers

/// Unified Genoa trip library shared across Mac, iPhone, and iPad for the website teaser's multi-device beat.
public enum TeaserDevicesSeed {
    public struct SourceResolver: SourceAppResolving {
        private let records = Dictionary(
            uniqueKeysWithValues: TeaserDevicesSeed.sourceApps.map { ($0.bundleID, $0) }
        )

        public init() {}

        public func resolve(bundleID: String) async -> SourceAppRecord {
            if let record = records[bundleID] { return record }
            return await UnknownSourceApps().resolve(bundleID: bundleID)
        }
    }

    public static let flightTime = "Lands 6:40 pm"
    public static let gateNote = "Gate B7"
    public static let trackingNumber = "1Z999AA10123456784"
    public static let cardNumber = "4242 4242 4242 4242"
    public static let snippetTitle = "Order update"
    public static let snippetText = "Your pesto ships {{date+3d}}. Tracking: {{clipboard}}{{cursor}}"
    public static let handoffDeviceID = "teaser-mac"
    public static let collections = MarketingSeed.collections

    public static let sourceApps: [SourceAppRecord] = MarketingSeed.sourceApps + [
        SourceAppRecord(
            bundleID: "com.apple.mail",
            displayName: "Mail",
            iconData: Data(),
            dominantColorHex: "#3A7BD5"
        )
    ]

    public static var flightTimeID: UUID {
        Clip.flightTime.id
    }

    public static var gateID: UUID {
        Clip.gate.id
    }

    public static var boardingPassID: UUID {
        Clip.boardingPass.id
    }

    public static var trackingID: UUID {
        Clip.tracking.id
    }

    public static var snippetID: UUID {
        Clip.snippet.id
    }

    enum Clip: UInt8, CaseIterable {
        case flightTime = 1, gate, boardingPass, tracking, secret, goldColor, basilLeaves, packing
        case snippet, jar, debateLink, codeLine, basilGreen, hotel, train, ferryGate
        case viaGaribaldi, dinnerTable, recipeFile, jsonClip, invitation, coastWalk
        case focaccia, gitLog, clayColor, returnTrain

        var id: UUID {
            UUID(uuid: (0x7E, 0xA5, 0xE2, 0xDE, 0x01, 0xCE, 0x46, 0xB7, 0xA9, 0x10, 0, 0, 0, 0, 1, rawValue))
        }
    }

    /// Oldest first, matching `StorageService.ingest` ordering so `flightTime`, `gate`, and `boardingPass` lead.
    public static func captures(now: Date = .now) -> [MarketingSeed.Entry] {
        Clip.allCases.enumerated().reversed().map { index, clip in
            clip.entry(at: now.addingTimeInterval(-Double(index) * 300))
        }
    }

    public static func macCaptures(now: Date = .now) -> [PasteboardCapture] {
        captures(now: now).map(\.capture)
    }
}

private extension TeaserDevicesSeed.Clip {
    func entry(at date: Date) -> MarketingSeed.Entry {
        #if os(macOS)
        let isRemoteFile = false
        #else
        let isRemoteFile = self == .recipeFile
        #endif
        let capture = PasteboardCapture(
            typeIdentifier: type,
            payload: payload,
            payloadString: text,
            frontmostBundleID: bundleID,
            timestamp: date,
            contentHash: payload.sha256Hex,
            isRemote: isRemoteFile
        ).with(captureMethod: captureMethod)
        return MarketingSeed.Entry(id: id, collectionID: collectionID, capture: capture)
    }

    var collectionID: UUID {
        let index = switch self {
        case .flightTime, .gate, .boardingPass, .packing, .hotel, .train, .ferryGate,
             .viaGaribaldi, .coastWalk, .focaccia, .returnTrain: 0
        case .basilLeaves, .jar, .debateLink, .dinnerTable, .recipeFile, .invitation: 1
        case .tracking, .secret, .snippet: 2
        case .goldColor, .basilGreen, .clayColor: 3
        case .codeLine, .jsonClip, .gitLog: 4
        }
        return TeaserDevicesSeed.collections[index].id
    }

    var bundleID: String {
        switch self {
        case .flightTime, .tracking: "com.apple.mail"
        case .secret, .debateLink, .viaGaribaldi: "com.apple.Safari"
        case .boardingPass, .basilLeaves, .jar: "com.apple.Preview"
        case .goldColor, .basilGreen, .clayColor: "com.apple.ColorSyncUtility"
        case .codeLine: "com.apple.dt.Xcode"
        case .jsonClip, .gitLog: "com.apple.Terminal"
        case .recipeFile: "com.apple.finder"
        case .train, .dinnerTable, .invitation, .focaccia: "com.apple.MobileSMS"
        case .gate, .packing, .snippet, .hotel, .ferryGate, .coastWalk, .returnTrain: "com.apple.Notes"
        }
    }

    var captureMethod: CaptureMethod {
        switch self {
        case .packing, .snippet, .hotel: .note
        case .jar: .share
        default: .paste
        }
    }

    var type: String {
        switch self {
        case .boardingPass, .basilLeaves, .jar: UTType.png.identifier
        case .recipeFile: UTType.fileURL.identifier
        default: UTType.utf8PlainText.identifier
        }
    }

    var text: String? {
        switch self {
        case .flightTime: TeaserDevicesSeed.flightTime
        case .gate: TeaserDevicesSeed.gateNote
        case .tracking: TeaserDevicesSeed.trackingNumber
        case .secret: TeaserDevicesSeed.cardNumber
        case .goldColor: "#C9A227"
        case .packing: "Packing list for Genoa: passport, charger, mortar "
            + "(carry-on only, security asked questions last time)."
        case .snippet: TeaserDevicesSeed.snippetText
        case .debateLink: "https://example.com/is-it-pesto-without-basil"
        case .codeLine: #"let pesto = blend(basil, nuts, oil) // never "pestos""#
        case .basilGreen: "#2F7A49"
        case .hotel: "Hotel check-in from 3 PM. Ask for a room facing the harbor."
        case .train: "The train to Brignole leaves from platform 4."
        case .ferryGate: "Gate 2 for the ferry to Camogli"
        case .viaGaribaldi: "Via Garibaldi, Genoa"
        case .dinnerTable: "Table for four at 8 PM on the terrace"
        case .recipeFile: "file:///Users/demo/Documents/genoa-pesto-recipe.pdf"
        case .jsonClip: "{ \"recipe\": \"pesto\",\n  \"servings\": 4 }"
        case .invitation: "Pesto night at Dana's, Friday at 7:00 pm. Bring the basil and pecorino."
        case .coastWalk: "Saturday walk · Boccadasse to Nervi"
        case .focaccia: "Save room for focaccia at the bakery near the station."
        case .gitLog: "git log --oneline -n 10 --graph"
        case .clayColor: "#C85A32"
        case .returnTrain: "Return train · Sunday at 5:15 PM"
        case .boardingPass, .basilLeaves, .jar: nil
        }
    }

    var payload: Data {
        switch self {
        case .boardingPass: ShowcaseArt.boardingPass()
        case .basilLeaves: ShowcaseArt.basilLeaves()
        case .jar: MarketingPicture.jar
        default: Data((text ?? "").utf8)
        }
    }
}
#endif
