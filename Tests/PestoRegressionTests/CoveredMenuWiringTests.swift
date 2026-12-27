// SPDX-License-Identifier: MIT
import Foundation
import Testing
@testable import PestoCore

@Suite("The card's context menu reads the covered list")
struct CoveredMenuWiringTests {
    @Test("the menu draws only what CardMenuModel orders, and a covered card's list holds nothing that names content")
    func coveredMenuIsTheModelsCoveredList() throws {
        let source = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/ClipboardCard+ContextMenu.swift"),
            encoding: .utf8
        )
        #expect(source.contains("CardMenuModel.layout(for: facts)"), "the menu is not drawn from the model")
        #expect(source.contains("allowsContextMenuPlugIns = false"), "context menu plug-ins must be disabled")
        let allowed: Set<CardMenuEntry> = [.paste, .pastePlain, .copy, .show, .hideAgain, .privacy, .delete]
        for type in ClipboardType.allCases {
            var facts = CardMenuFacts(platform: .mac, type: type)
            facts.isCovered = true
            facts.isConcealed = true
            facts.reveal = .canShow
            let drawn = Set(CardMenuModel.layout(for: facts).groups.joined())
            #expect(drawn.isSubset(of: allowed), "a covered \(type) card offers \(drawn.subtracting(allowed))")
            for entry in CardMenuEntry.allCases {
                #expect(CardMenuModel.alternate(of: entry, in: facts) == nil, "covered \(type) must have no alternates")
            }

            var multi = CardMenuFacts(platform: .mac, type: type)
            multi.selectionCount = 2
            multi.canEditText = true
            for entry in CardMenuEntry.allCases {
                #expect(CardMenuModel.alternate(of: entry, in: multi) == nil, "multi-select must have no alternates")
            }

            var revealedSecret = CardMenuFacts(platform: .mac, type: type)
            revealedSecret.isHiddenSecret = true
            revealedSecret.isConcealed = false
            revealedSecret.reveal = .canHide
            #expect(!CardMenuModel.layout(for: revealedSecret).all.contains(.share))
            #expect(CardMenuModel.alternate(of: .saveImage, in: revealedSecret) == nil)

            var pending = CardMenuFacts(platform: .mac, type: type)
            pending.isPending = true
            #expect(!CardMenuModel.layout(for: pending).all.contains(.share))
            #expect(CardMenuModel.alternate(of: .saveImage, in: pending) == nil)
        }
        for item in [CardMenuItem.paste, .pastePlain, .copy, .delete] {
            #expect(CardMenuItem.coveredAllowed.contains(item))
        }
    }

    @Test("every VoiceOver action that names or changes a clip is gated by the covered list")
    func voiceOverActionsAreGated() throws {
        let gated: [(file: String, expected: [String])] = [
            ("Features/Grid/CardEditActions.swift", ["editText", "rename", "note", "tag"]),
            ("Features/Grid/CardMoreActions.swift", ["pin", "openLink", "tag", "copyRecognizedText"])
        ]
        for (file, expected) in gated {
            let source = try String(contentsOf: SourceTree.sources.appendingPathComponent(file), encoding: .utf8)
            #expect(!source.contains(".accessibilityAction(named"), "\(file) has an ungated named action")
            for name in expected {
                #expect(source.contains("offers(.\(name))"), "offers(.\(name)) is not in \(file)")
            }
        }
    }

    @Test("the card's own VoiceOver actions are only ones a covered card may offer")
    func cardOwnActionsAreCoveredSafe() throws {
        let source = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/ClipboardCard.swift"),
            encoding: .utf8
        )
        let allowed: Set = ["Show", "Copy", "Quick Look", "Delete"]
        let pattern = try NSRegularExpression(pattern: #"\.accessibilityAction\(named: "([^"]+)"\)"#)
        let range = NSRange(source.startIndex..., in: source)
        let names = pattern.matches(in: source, range: range).compactMap { match in
            Range(match.range(at: 1), in: source).map { String(source[$0]) }
        }
        #expect(!names.isEmpty)
        for name in names {
            #expect(allowed.contains(name), "\(name) is a VoiceOver action outside the covered list")
        }
    }

    @Test("the JSON and Markdown rows are drawn only inside Paste As and Copy As, and never on a concealed card")
    func structuredRowsAreGated() throws {
        let menu = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/ClipboardCard+ContextMenuRows.swift"),
            encoding: .utf8
        )
        let lines = menu.components(separatedBy: "\n")
        let uses = lines.indices.filter { lines[$0].contains("StructuredTransformRows(") }
        #expect(uses.count == 2, "one use in Copy As and one in Paste As")
        for use in uses {
            let before = lines[max(0, use - 2)..<use].joined(separator: "\n")
            #expect(before.contains("!concealment.isConcealed"), "line \(use + 1) is not behind the concealment check")
        }
        #expect(!CardMenuItem.coveredAllowed.contains(.copyTransformed))
        #expect(!CardMenuItem.coveredAllowed.contains(.pasteTransformed))
    }

    @Test("no VoiceOver action or other file reaches the structured transforms except the menu and the grid")
    func structuredTransformsHaveNoSideDoor() throws {
        let files = try SourceTree.files(in: "Features", minimum: 100)
        let allowed: Set = [
            "CardActions.swift", "GridView+Card.swift", "GridView+Actions.swift", "StructuredTransformRows.swift",
            "ClipboardCard+ContextMenu.swift", "ClipboardCard+ContextMenuRows.swift"
        ]
        for file in files where !allowed.contains(file.lastPathComponent) {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(
                !text.contains("structuredTransforms") && !text.contains("StructuredPaste"),
                "\(SourceTree.relativePath(file)) reaches the structured transforms"
            )
        }
    }

    @Test("Copy Recognized Text is no covered-card entry and has no side door beyond its own files")
    func recognizedTextHasNoSideDoor() throws {
        #expect(!CardMenuItem.coveredAllowed.contains(.copyRecognizedText))
        #expect(!CardMenuItem.copyRecognizedText.isOffered(covered: true))
        let files = try SourceTree.files(in: "Features", minimum: 100)
        let allowed: Set = [
            "CardActions.swift", "GridView+Card.swift", "GridView+Actions.swift", "ClipboardCard+ContextMenu.swift",
            "ClipboardCard+ContextMenuRows.swift", "ClipboardCard.swift", "ClipboardCard+HoverCard.swift",
            "CardMoreActions.swift",
            "CardDetailPopover.swift",
            "ClipInspectorPreview.swift",
            "HoverCardCopyButton.swift", "HoverCardDetail.swift"
        ]
        for file in files where !allowed.contains(file.lastPathComponent) {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(
                !text.contains("RecognizedText") && !text.contains("recognizedText"),
                "\(SourceTree.relativePath(file)) reaches the recognized text"
            )
        }
    }

    @Test(
        "the hover card's Copy Text is built only for a clip the shelf said offers it, and the grid asks the lock first"
    )
    func hoverButtonIsGated() throws {
        let hover = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/HoverCardDetail.swift"),
            encoding: .utf8
        )
        #expect(hover.contains("onCopyRecognizedText: clip.canCopyRecognizedText ? copy : nil"))
        #expect(hover.contains("allowsDisplay(loaded.collectionID)"))
        let storage = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Core/Paste/HoverClip.swift"), encoding: .utf8
        )
        #expect(storage.contains("guard concealment.allowsHoverDetail"))
        #expect(storage.contains("canCopyRecognizedText: RecognizedText.isOffered(for: item"))
        let grid = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/GridView+Card.swift"),
            encoding: .utf8
        )
        #expect(grid.contains("!appState.isHistoryLockedNow(), hoverAllowedUnderCover(id: id)"))
        #expect(grid.contains("HoverCardHost.shared.isPresenting(id)"))
        let actions = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/Grid/GridView+Actions.swift"),
            encoding: .utf8
        )
        #expect(
            actions.contains("appState.copyRecognizedText(of: item)"),
            "the grid copies through AppState, where the lock is asked and the write is an ordinary copy (ADR 0009)"
        )
        let paste = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("App/AppState+Paste.swift"), encoding: .utf8
        )
        let start = try #require(paste.range(of: "func copyRecognizedText(of item"))
        let rest = paste[start.lowerBound...]
        let copyBody = rest.prefix(upTo: rest.range(of: "\n    }\n")?.upperBound ?? rest.endIndex)
        #expect(copyBody.contains("!isHistoryLockedNow()"), "the lock is asked first")
        #expect(
            !copyBody.contains("writeToPasteboard"),
            "off the write gate, so the watcher records the text as a clip"
        )
        let inspector = try String(
            contentsOf: SourceTree.sources.appendingPathComponent("Features/TextEdit/ClipInspectorPreview.swift"),
            encoding: .utf8
        )
        #expect(
            inspector.contains("appState.copyRecognizedText(of: item)"),
            "Clip Details copies recognized text through AppState, matching the hover card and menu"
        )
        #expect(
            inspector.contains("item.sensitivityRaw == nil, let service = appState.unlockedStorage"),
            "Clip Details checks lock and sensitivity before loading recognized text"
        )
    }
}
