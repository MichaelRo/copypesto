// SPDX-License-Identifier: MIT
#if DEBUG
import CoreGraphics
import Foundation

enum MarketingSourceApp: String, CaseIterable {
    case browser, notes, messages, design, editor, terminal, files, preview

    var bundleID: String {
        "net.copypesto.fixture.\(rawValue)"
    }

    private var color: String {
        switch self {
        case .browser: "#367DB2"
        case .notes: "#A57832"
        case .messages: "#348451"
        case .design: "#985CB2"
        case .editor: "#426BB3"
        case .terminal: "#377F79"
        case .files: "#6577A2"
        case .preview: "#B46943"
        }
    }

    var record: SourceAppRecord {
        let icon = ShowcaseArt.render(width: 48, height: 48) { context in
            context.setFillColor(ShowcaseArt.color(hex: String(color.dropFirst())))
            context.addPath(CGPath(
                roundedRect: CGRect(x: 2, y: 2, width: 44, height: 44),
                cornerWidth: 11,
                cornerHeight: 11,
                transform: nil
            ))
            context.fillPath()
            context.setFillColor(ShowcaseArt.color(hex: "FFF9E9"))
            context.setStrokeColor(ShowcaseArt.color(hex: "FFF9E9"))
            context.setLineWidth(3)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            drawGlyph(in: context)
        }
        return SourceAppRecord(
            bundleID: bundleID,
            displayName: rawValue.capitalized,
            iconData: icon,
            dominantColorHex: color
        )
    }

    private func drawGlyph(in context: CGContext) {
        func line(_ points: [CGPoint]) {
            context.addLines(between: points)
            context.strokePath()
        }
        switch self {
        case .browser:
            context.strokeEllipse(in: CGRect(x: 13, y: 13, width: 22, height: 22))
            line([CGPoint(x: 21, y: 21), CGPoint(x: 28, y: 28)])
        case .notes:
            for row in [17, 24, 31] {
                line([CGPoint(x: 15, y: row), CGPoint(x: 33, y: row)])
            }
        case .messages:
            context.fillEllipse(in: CGRect(x: 12, y: 16, width: 24, height: 17))
            context.fill(CGRect(x: 17, y: 13, width: 5, height: 8))
        case .design:
            line([
                CGPoint(x: 24, y: 35),
                CGPoint(x: 35, y: 24),
                CGPoint(x: 24, y: 13),
                CGPoint(x: 13, y: 24),
                CGPoint(x: 24, y: 35)
            ])
        case .editor:
            line([CGPoint(x: 20, y: 30), CGPoint(x: 14, y: 24), CGPoint(x: 20, y: 18)])
            line([CGPoint(x: 28, y: 30), CGPoint(x: 34, y: 24), CGPoint(x: 28, y: 18)])
        case .terminal:
            line([CGPoint(x: 14, y: 30), CGPoint(x: 20, y: 24), CGPoint(x: 14, y: 18)])
            line([CGPoint(x: 24, y: 18), CGPoint(x: 34, y: 18)])
        case .files:
            context.stroke(CGRect(x: 13, y: 16, width: 22, height: 14))
            line([CGPoint(x: 14, y: 33), CGPoint(x: 22, y: 33), CGPoint(x: 25, y: 30)])
        case .preview:
            context.stroke(CGRect(x: 13, y: 14, width: 22, height: 20))
            line([CGPoint(x: 15, y: 17), CGPoint(x: 22, y: 26), CGPoint(x: 29, y: 17)])
        }
    }
}

public extension MarketingSeed {
    static let sourceApps = MarketingSourceApp.allCases.map(\.record)

    struct SourceResolver: SourceAppResolving {
        private let records = Dictionary(uniqueKeysWithValues: MarketingSeed.sourceApps.map { ($0.bundleID, $0) })
        public init() {}
        public func resolve(bundleID: String) async -> SourceAppRecord {
            if let record = records[bundleID] { return record }
            return await UnknownSourceApps().resolve(bundleID: bundleID)
        }
    }
}
#endif
