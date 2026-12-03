// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation
import UniformTypeIdentifiers

/// One screenshot library. A capture opening changes where clips start in All.
public enum MarketingSeed {
    public enum Opening: String, Sendable {
        case web
        case appStore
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
        let lead = opening == .web ? webLead : storeLead
        let newestFirst = lead + Clip.allCases.filter { !lead.contains($0) }
        return newestFirst.enumerated().reversed().map { index, clip in
            clip.entry(at: now.addingTimeInterval(-Double(index) * 300))
        }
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
        case .gate, .guide, .packing, .pass: 0
        case .jar, .snippet, .recipeFile, .groceries, .invitation, .leaves, .method: 1
        case .standup: 2
        case .basil, .clay, .designFile: 3
        case .secret, .swift, .git, .swiftDocs, .json: 4
        }
        return MarketingSeed.collections[index].id
    }

    var app: MarketingSourceApp {
        switch self {
        case .guide, .swiftDocs, .secret: .browser
        case .invitation: .messages
        case .basil, .clay: .design
        case .json, .git: .terminal
        case .swift: .editor
        case .recipeFile, .designFile: .files
        case .pass, .jar, .leaves: .preview
        case .gate, .packing, .snippet, .standup, .groceries, .method: .notes
        }
    }

    var captureMethod: CaptureMethod {
        switch self {
        case .packing, .snippet: .note
        case .jar: .share
        default: .paste
        }
    }

    var type: String {
        switch self {
        case .pass, .jar, .leaves: UTType.png.identifier
        case .recipeFile, .designFile: UTType.fileURL.identifier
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
