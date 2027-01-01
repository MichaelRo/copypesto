// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation
import UniformTypeIdentifiers

/// Web and Store stills share one library. The preview adds a full collection.
public enum MarketingSeed {
    public enum Opening: String, Sendable {
        case web
        case appStore
        case storePreview
        case storeSet

        /// What the picture being taken asks for with `PESTO_UITEST_MARKETING_OPENING`, or the website's library.
        public static var asked: Self {
            ProcessInfo.processInfo.environment["PESTO_UITEST_MARKETING_OPENING"].flatMap(Self.init(rawValue:)) ?? .web
        }
    }

    public struct Collection: Sendable {
        public let id: UUID
        public let name: String
        public let symbol: String
        public let colorHex: String
    }

    public struct Entry: Sendable {
        public let id: UUID
        public let collectionID: UUID
        public let capture: PasteboardCapture
    }

    private enum Board: UInt8, CaseIterable {
        case trip = 1, dinner, work, design, dev

        var style: Collection {
            let style = switch self {
            case .trip: ("Trip", "airplane", "#317CB3")
            case .dinner: ("Dinner", "fork.knife", "#BF584D")
            case .work: ("Work", "briefcase", "#986F37")
            case .design: ("Design", "paintpalette", "#8A62AD")
            case .dev: ("Dev", "chevron.left.forwardslash.chevron.right", "#307A61")
            }
            return Collection(id: makeID(group: 2, number: rawValue), name: style.0, symbol: style.1, colorHex: style.2)
        }
    }

    enum Clip: UInt8, CaseIterable {
        case gate = 1, guide, mortar, snippet, packing, pass, basil, secret, swift, recipeFile
        case clay, git, swiftDocs, standup, designFile, groceries, invitation, leaf, json, method
        case hotel, nuts, focaccia, releaseNotes, budgetSheet, pounding, cheese, sqlQuery
        case wifi, apiKey, token
        case pestoTable, launchChecklist, pestoDiff, prLink, translucentBasil, trackingPackage, standupZoom, stagingIP
        case jwtSample
        case genoaMaps, genoaWiki, dinnerPlaylist, slackChannel, emDashSymbol, curlHealth

        var id: UUID {
            makeID(group: 1, number: rawValue)
        }

        static func shown(_ clips: [Clip]) -> [Clip] {
            clips
        }
    }

    public static let collections = Board.allCases.map(\.style)
    static let snippetTitle = "Dinner invite"
    static let snippetText = "{{input:Guest}}, pesto night is on {{choice:Day options=\"Friday|Saturday\"}}. "
        + "Bring {{input:Ingredient default=\"fresh basil\"}}. Leave the blender at home."
    private static let webLead: [Clip] = [
        .invitation, .pass, .prLink, .translucentBasil, .secret, .pounding, .json, .recipeFile, .snippet,
        .pestoTable, .cheese, .launchChecklist, .trackingPackage, .standupZoom, .pestoDiff, .emDashSymbol,
        .leaf, .clay, .guide, .gate, .packing
    ]
    private static let storeLead: [Clip] = [
        .gate, .pass, .prLink, .translucentBasil, .secret, .pounding, .json, .recipeFile, .snippet,
        .pestoTable, .cheese, .launchChecklist, .trackingPackage, .standupZoom, .pestoDiff, .emDashSymbol,
        .leaf, .clay, .guide, .packing, .swift, .mortar
    ]

    /// What an iPhone picture for the App Store is about (`PESTO_UITEST_MARKETING_SCENE`).
    enum StoreScene: String {
        case everyday, secrets, synced, sorting, booking, artwork

        /// The newest clips and how many minutes ago each one was saved.
        var clips: ([Clip], [Double]) {
            switch self {
            case .everyday:
                (
                    [
                        .hotel, .pass, .prLink, .translucentBasil, .secret, .pounding, .json, .recipeFile,
                        .snippet, .pestoTable, .cheese, .trackingPackage
                    ],
                    [2, 190, 205, 215, 250, 310, 370, 430, 560, 620, 710, 800]
                )
            case .secrets:
                (
                    [.secret, .jwtSample, .apiKey, .wifi, .hotel, .leaf, .guide, .groceries, .pass],
                    [2, 12, 25, 95, 190, 215, 250, 310, 430]
                )
            // The booking an event is named after.
            case .booking:
                (
                    [.standup, .hotel, .pass, .pounding, .groceries, .clay, .guide, .json, .secret, .leaf, .packing],
                    [2, 6, 190, 205, 215, 250, 310, 370, 430, 560, 620]
                )
            // The recipe is still in Work, beside the sidebar it is dragged to.
            case .sorting:
                (
                    [.hotel, .pass, .pounding, .groceries, .clay, .recipeFile, .guide, .json, .secret, .leaf, .packing],
                    [2, 190, 205, 215, 250, 310, 370, 430, 560, 620, 800]
                )
            // The four clips in the bowl of the App Store artwork and its moving header.
            case .artwork:
                (
                    [.pass, .clay, .groceries, .secret, .leaf, .guide, .json, .hotel],
                    [180, 185, 190, 240, 310, 370, 430, 560]
                )
            // The same clips as on the Mac behind the iPhone. A hidden clip stays on the device that copied it, and a
            // clip that names a day would show the day it is now.
            case .synced:
                (
                    [
                        .leaf,
                        .json,
                        .pounding,
                        .guide,
                        .clay,
                        .pass,
                        .method,
                        .recipeFile,
                        .swift,
                        .packing
                    ],
                    [10_200, 10_500, 11_600, 11_900, 12_400, 13_100, 13_900, 14_600, 15_900, 17_400]
                )
            }
        }

        func entries(now: Date) -> [Entry] {
            let (lead, minutes) = clips
            let leftOut: Set<Clip> = self == .synced ? [
                .gate, .wifi, .apiKey, .token, .jwtSample, .secret, .invitation, .hotel, .standup
            ] : [
                .gate,
                .wifi,
                .apiKey,
                .token,
                .jwtSample
            ]
            let newestFirst = Clip.shown(lead + Clip.allCases.filter { !lead.contains($0) && !leftOut.contains($0) })
            return newestFirst.enumerated().reversed().map { index, clip in
                let age = index < minutes.count ? minutes[index] : (minutes.last ?? 0) + Double(index) * 60
                return clip.entry(at: now.addingTimeInterval(-age * 60))
            }
        }
    }

    static let storeScene = ProcessInfo.processInfo.environment["PESTO_UITEST_MARKETING_SCENE"]
        .flatMap(StoreScene.init(rawValue:)) ?? .everyday

    public static func captures(opening: Opening, now: Date = .now) -> [Entry] {
        if opening == .storePreview { return previewEntries(now: now) }
        if opening == .storeSet { return storeScene.entries(now: now) }
        let lead = opening == .web ? webLead : storeLead
        let onlyInStoreSet: Set<Clip> = [.wifi, .apiKey, .token, .jwtSample]
        let newestFirst = Clip.shown(
            lead + Clip.allCases.filter { !lead.contains($0) && !onlyInStoreSet.contains($0) }
        )
        return newestFirst.enumerated().reversed().map { index, clip in
            clip.entry(at: now.addingTimeInterval(-Double(index) * 300))
        }
    }

    private static func previewEntries(now: Date) -> [Entry] {
        let details: [(String, MarketingSourceApp)] = [
            ("Meet outside Gate B7 after security.", .messages),
            ("Hotel check-in from 3 PM. Ask for a room facing the harbor.", .notes),
            ("Gate closes 20 minutes before departure.", .browser),
            ("The train to Brignole leaves from platform 4.", .messages),
            ("Gate 2 for the ferry to Camogli", .notes),
            ("Via Garibaldi, Genoa", .browser),
            ("Table for four at 8 PM on the terrace", .messages),
            ("Saturday walk · Boccadasse to Nervi", .notes),
            ("Buongiorno, avete un tavolo per quattro?", .notes),
            ("Market opens at 7 AM. Bring a tote for the picnic.", .messages),
            ("Palazzo Rosso · Tickets at the entrance", .browser),
            ("Pick up the bikes by the lighthouse.", .messages),
            ("Return train · Sunday at 5:15 PM", .notes),
            ("Save room for focaccia at the bakery near the station.", .messages),
            ("Aquarium tickets · Sunday at 10 AM", .browser)
        ]
        let base = captures(opening: .appStore, now: now).map { entry in
            entry.id == Clip.guide.id
                ? Entry(id: entry.id, collectionID: Board.work.style.id, capture: entry.capture)
                : entry
        }
        let extra = details.enumerated().map { index, detail in
            let (text, source) = detail
            let data = Data(text.utf8)
            let capture = PasteboardCapture(
                typeIdentifier: UTType.utf8PlainText.identifier, payload: data, payloadString: text,
                frontmostBundleID: source.bundleID,
                timestamp: now.addingTimeInterval(-Double(index + Clip.allCases.count + 1) * 300),
                contentHash: data.sha256Hex
            ).with(captureMethod: .paste)
            return Entry(
                id: makeID(group: 3, number: UInt8(index)),
                collectionID: Board.trip.style.id,
                capture: capture
            )
        }
        return extra.reversed() + base
    }

    private static func makeID(group: UInt8, number: UInt8) -> UUID {
        UUID(uuid: (0x8E, 0x1A, 0x7F, 0x1C, 0x7B, 0x7A, 0x46, 0xA1, 0xA8, 0x25, 0, 0, 0, 0, group, number))
    }
}

private extension MarketingSeed.Clip {
    func entry(at date: Date) -> MarketingSeed.Entry {
        #if os(iOS)
        let isMacFile = type == UTType.fileURL.identifier
        #else
        let isMacFile = false
        #endif
        let capture = PasteboardCapture(
            typeIdentifier: type, payload: payload, payloadString: text,
            frontmostBundleID: Self.knowsSourceApp ? app.bundleID : nil, timestamp: date,
            contentHash: payload.sha256Hex, isRemote: isMacFile
        ).with(captureMethod: captureMethod)
        return MarketingSeed.Entry(id: id, collectionID: collectionID, capture: capture)
    }

    /// iOS never tells Pesto which app a clip came from, so a Store picture taken there must not name one.
    static var knowsSourceApp: Bool {
        #if os(iOS)
        MarketingSeed.storeScene == .synced || MarketingSeed.Opening.asked != .storeSet
        #else
        true
        #endif
    }

    var collectionID: UUID {
        let index = switch self {
        case .gate, .guide, .packing, .pass, .hotel, .wifi, .trackingPackage, .genoaMaps, .genoaWiki: 0
        case .mortar, .snippet, .groceries, .invitation, .leaf, .method, .focaccia, .pounding, .cheese, .pestoTable,
             .dinnerPlaylist: 1
        case .standup, .recipeFile, .releaseNotes, .budgetSheet, .launchChecklist, .standupZoom, .slackChannel: 2
        case .basil, .clay, .designFile, .nuts, .translucentBasil, .emDashSymbol: 3
        case .secret, .swift, .git, .swiftDocs, .json, .sqlQuery, .apiKey, .token, .jwtSample, .pestoDiff, .prLink,
             .stagingIP, .curlHealth: 4
        }
        return MarketingSeed.collections[index].id
    }

    var app: MarketingSourceApp {
        switch self {
        case .guide, .swiftDocs, .secret, .trackingPackage, .prLink, .standupZoom, .genoaMaps, .genoaWiki,
             .dinnerPlaylist, .slackChannel: .browser
        case .invitation, .focaccia, .groceries, .pounding, .cheese: .messages
        case .basil, .clay, .translucentBasil, .emDashSymbol: .design
        case .json, .git, .stagingIP, .curlHealth: .terminal
        case .swift, .sqlQuery, .apiKey, .token, .jwtSample, .pestoDiff: .editor
        case .recipeFile, .designFile, .budgetSheet: .files
        case .pass, .mortar, .leaf, .nuts: .preview
        case .gate, .packing, .snippet, .standup, .method, .hotel, .releaseNotes, .wifi, .pestoTable,
             .launchChecklist: .notes
        }
    }

    var captureMethod: CaptureMethod {
        switch self {
        case .packing, .snippet, .releaseNotes: .note
        case .hotel, .pass, .guide, .leaf: .share
        case .mortar, .recipeFile, .designFile, .budgetSheet: .drop
        default: .paste
        }
    }

    var type: String {
        switch self {
        case .pass, .mortar, .leaf, .nuts, .pounding: SampleClipFile.typeIdentifier(of: payload)
        case .recipeFile, .designFile, .budgetSheet: UTType.fileURL.identifier
        default: UTType.utf8PlainText.identifier
        }
    }

    var text: String? {
        switch self {
        case .gate: "Gate B7"
        case .guide: "https://copypesto.net/docs/"
        case .snippet: MarketingSeed.snippetText
        case .packing: "Packing list for Genoa: passport, charger, mortar "
            + "(carry-on only, security asked questions last time)."
        case .basil: "#2F7A49"
        case .secret: "4242 4242 4242 4242"
        case .swift: "func crush(_ basil: [Leaf]) -> Pesto {\n    Pesto(leaves: basil, oil: .olive)\n}"
        case .recipeFile: "file:///Users/demo/Documents/grandmas-recipe-FINAL-v3.pdf"
        case .clay: "#C85A32"
        case .git: "git log --oneline -n 10 --graph"
        case .swiftDocs: "https://copypesto.net/docs/shortcuts/"
        case .standup: "Train to Genoa 9:12 AM, platform 4. Window seats, coach 6."
        case .designFile: "file:///Users/demo/Design/Design-Tokens-v2.json"
        case .groceries: "No blender. She will know."
        case .invitation: "Pesto night at Dana's, Friday at 7:00 pm. Bring the basil and pecorino."
        case .json: "{ \"basil\": 60,\n  \"garlic\": 3,\n  \"regrets\": 0 }"
        case .method: "Toast the pine nuts. Crush the basil, sea salt, and garlic in a mortar. Fold in the cheese last."
        case .hotel: "Vico del Basilico 7, 16123 Genoa"
        case .focaccia: "Warm focaccia from the bakery near Piazza De Ferrari — grab extra olive oil."
        case .releaseNotes: "For Nonna: two jars, extra basil, and do not mention the blender."
        case .budgetSheet: "file:///Users/demo/Documents/Launch-Checklist.pdf"
        case .cheese: "\u{1F9C0}"
        case .sqlQuery: "SELECT title, copied_at FROM clips WHERE pinned = 1 ORDER BY copied_at DESC LIMIT 20;"
        case .wifi: "password: no-blender-allowed"
        case .apiKey: "api_key = \"pesto-sample-key-not-real-0000\""
        case .token: "access_token = \"pesto-sample-token-not-real-0000\""
        case .jwtSample: "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9."
            + "eyJzdWIiOiJwZXN0byIsIm5hbWUiOiJBZGEgTG92ZWxhY2UifQ.c2lnbmF0dXJlLWJ5dGVz"
        case .pestoTable: "Ingredient\tQty\tPrice\nFresh basil\t2\t$4.50\nPine nuts\t1\t$12.00\nPecorino\t1\t$9.50"
        case .launchChecklist: "## Dinner Prep\n- [x] Toast **pine nuts**\n- [ ] Wash `basil` leaves\n> No blender"
        case .pestoDiff: "@@ -12,2 +12,2 @@\n- let oil = .canola\n+ let oil = .extraVirginOlive"
        case .prLink: "https://github.com/copypesto/recipes/pull/42"
        case .translucentBasil: "rgba(82, 157, 110, 0.4)"
        case .trackingPackage: "1Z999AA10123456784"
        case .standupZoom: "https://us02web.zoom.us/j/84219304412"
        case .stagingIP: "10.0.0.42/24"
        case .genoaMaps: "https://www.google.com/maps/place/Via+Garibaldi,+Genoa"
        case .genoaWiki: "https://en.wikipedia.org/wiki/Pesto"
        case .dinnerPlaylist: "https://open.spotify.com/track/4cOdK2wGLETKBW3PvgPWqT"
        case .slackChannel: "https://pesto-team.slack.com/archives/C04N82K1L/p1735300000123456"
        case .emDashSymbol: "\u{2014}"
        case .curlHealth: "curl -sS -X POST https://api.copypesto.net/v1/health -H \"Accept: application/json\""
        case .pass, .mortar, .leaf, .nuts, .pounding: nil
        }
    }

    var payload: Data {
        switch self {
        case .pass: SampleClipFile.data("pass.jpg") ?? ShowcaseArt.boardingPass()
        case .mortar: SampleClipFile.data("mortar.jpg") ?? MarketingPicture.jar
        case .leaf: SampleClipFile.data("leaf.jpg") ?? ShowcaseArt.basilLeaves()
        case .nuts: SampleClipFile.data("table.jpg") ?? ShowcaseArt.pineNuts()
        case .pounding: SampleClipFile.data("pounding.gif") ?? ShowcaseArt.ingredientPalette()
        default: Data((text ?? "").utf8)
        }
    }
}
#endif
