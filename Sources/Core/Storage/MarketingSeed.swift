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
        case gate = 1, guide, jar, snippet, packing, pass, basil, secret, swift, recipeFile
        case clay, git, swiftDocs, standup, designFile, groceries, invitation, leaves, json, method
        case hotel, ferry, focaccia, releaseNotes, budgetSheet, gold, cream, sqlQuery

        var id: UUID {
            makeID(group: 1, number: rawValue)
        }
    }

    public static let collections = Board.allCases.map(\.style)
    static let snippetTitle = "Dinner invite"
    static let snippetText = "Pesto night at {{input:Host}}'s on {{choice:Day options=\"Friday|Saturday\"}}. "
        + "Bring {{input:Ingredient default=\"fresh basil\"}}, leave the blender at home."
    private static let webLead: [Clip] = [
        .invitation, .leaves, .json, .basil, .guide, .gate, .pass, .method, .secret, .packing
    ]
    private static let storeLead: [Clip] = [.gate, .pass, .basil, .packing, .secret, .jar, .guide, .swift, .snippet]

    public static func captures(opening: Opening, now: Date = .now) -> [Entry] {
        if opening == .storePreview { return previewEntries(now: now) }
        let lead = opening == .web ? webLead : storeLead
        let newestFirst = lead + Clip.allCases.filter { !lead.contains($0) }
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
        let capture = PasteboardCapture(
            typeIdentifier: type, payload: payload, payloadString: text,
            frontmostBundleID: app.bundleID, timestamp: date, contentHash: payload.sha256Hex
        ).with(captureMethod: captureMethod)
        return MarketingSeed.Entry(id: id, collectionID: collectionID, capture: capture)
    }

    var collectionID: UUID {
        let index = switch self {
        case .gate, .guide, .packing, .pass, .hotel, .ferry: 0
        case .jar, .snippet, .groceries, .invitation, .leaves, .method, .focaccia: 1
        case .standup, .recipeFile, .releaseNotes, .budgetSheet: 2
        case .basil, .clay, .designFile, .gold, .cream: 3
        case .secret, .swift, .git, .swiftDocs, .json, .sqlQuery: 4
        }
        return MarketingSeed.collections[index].id
    }

    var app: MarketingSourceApp {
        switch self {
        case .guide, .swiftDocs, .secret, .ferry: .browser
        case .invitation, .focaccia: .messages
        case .basil, .clay, .gold, .cream: .design
        case .json, .git: .terminal
        case .swift, .sqlQuery: .editor
        case .recipeFile, .designFile, .budgetSheet: .files
        case .pass, .jar, .leaves: .preview
        case .gate, .packing, .snippet, .standup, .groceries, .method, .hotel, .releaseNotes: .notes
        }
    }

    var captureMethod: CaptureMethod {
        switch self {
        case .packing, .snippet, .releaseNotes: .note
        case .jar: .share
        default: .paste
        }
    }

    var type: String {
        switch self {
        case .pass, .jar, .leaves: UTType.png.identifier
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
        case .recipeFile: "file:///Users/demo/Documents/genoa-pesto-recipe.pdf"
        case .clay: "#C85A32"
        case .git: "git log --oneline -n 10 --graph"
        case .swiftDocs: "https://example.com/swift/documentation"
        case .standup: "Standup notes: iPad sidebar aligned, archive ready for review."
        case .designFile: "file:///Users/demo/Design/Design-Tokens-v2.json"
        case .groceries: "Grab toasted pine nuts, aged Parmigiano, and Ligurian olive oil on the way home."
        case .invitation: "Pesto night at Dana's, Friday at 7:00 pm. Bring the basil and pecorino."
        case .json: "{ \"recipe\": \"pesto\",\n  \"servings\": 4 }"
        case .method: "Toast the pine nuts. Crush the basil, sea salt, and garlic in a mortar. Fold in the cheese last."
        case .hotel: "Harbor hotel check-in from 3:00 pm · Confirmation GH-4821"
        case .ferry: "https://example.com/genoa/camogli-ferry"
        case .focaccia: "Warm focaccia from the bakery near Piazza De Ferrari — grab extra olive oil."
        case .releaseNotes: "Release checklist: verify notarized DMG, Sparkle appcast, and dark-mode stills."
        case .budgetSheet: "file:///Users/demo/Documents/Launch-Checklist.pdf"
        case .gold: "#C9A227"
        case .cream: "#FAF7EE"
        case .sqlQuery: "SELECT title, copied_at FROM clips WHERE pinned = 1 ORDER BY copied_at DESC LIMIT 20;"
        case .pass, .jar, .leaves: nil
        }
    }

    var payload: Data {
        switch self {
        case .pass: ShowcaseArt.boardingPass()
        case .jar: MarketingPicture.jar
        case .leaves: ShowcaseArt.basilLeaves()
        default: Data((text ?? "").utf8)
        }
    }
}
#endif
