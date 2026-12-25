// SPDX-License-Identifier: MIT
#if DEBUG
import CoreGraphics
import Foundation
import UniformTypeIdentifiers

enum MarketingPicture {
    /// A photo from `design/sample-clips`, read from the checkout this debug build was made in. Without it, a drawing.
    static func photo(_ name: String, otherwise drawing: @autoclosure () -> Data) -> Data {
        let checkout = URL(fileURLWithPath: #filePath).pathComponents.dropLast(4)
        let file = URL(fileURLWithPath: NSString.path(withComponents: Array(checkout)))
            .appendingPathComponent("design/sample-clips").appendingPathComponent(name)
        return BoundedRegularFile.data(at: file, maxBytes: 4 * 1024 * 1024) ?? drawing()
    }

    static func typeIdentifier(of picture: Data) -> String {
        switch picture.first {
        case 0xFF: UTType.jpeg.identifier
        case 0x47: UTType.gif.identifier
        default: UTType.png.identifier
        }
    }

    static let jar = ShowcaseArt.render(width: 480, height: 432) { context in
        drawJar(in: context, width: 480, height: 432)
    }

    static let guidePreview = ShowcaseArt.render(width: 480, height: 240) { context in
        context.setFillColor(ShowcaseArt.color(hex: "EBDDAD"))
        context.fill(CGRect(x: 0, y: 0, width: 480, height: 240))
        context.setFillColor(ShowcaseArt.color(hex: "FBF7EC"))
        context.fill(CGRect(x: 64, y: 32, width: 352, height: 176))
        context.setFillColor(ShowcaseArt.color(hex: "2F7A49"))
        context.fill(CGRect(x: 64, y: 171, width: 352, height: 37))
        context.setFillColor(ShowcaseArt.color(hex: "D5E2D1"))
        for y in [137, 113, 89] {
            context.fill(CGRect(x: 94, y: y, width: 170, height: 8))
        }
        for (index, hex) in ["C98A43", "518D60", "738C9B"].enumerated() {
            context.setFillColor(ShowcaseArt.color(hex: hex))
            context.fill(CGRect(x: 294, y: 78 + index * 24, width: 78, height: 15))
        }
    }

    private static func drawJar(in context: CGContext, width: CGFloat, height: CGFloat) {
        let scale = height / 432
        context.setFillColor(ShowcaseArt.color(hex: "F6EFD9"))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.translateBy(x: (width - 480 * scale) / 2, y: 0)
        context.scaleBy(x: scale, y: scale)
        context.setFillColor(ShowcaseArt.color(hex: "DFD0A8"))
        context.fillEllipse(in: CGRect(x: 104, y: 45, width: 272, height: 56))
        context.setFillColor(ShowcaseArt.color(hex: "3F7D4E"))
        context.addPath(CGPath(
            roundedRect: CGRect(x: 129, y: 65, width: 222, height: 245),
            cornerWidth: 38,
            cornerHeight: 38,
            transform: nil
        ))
        context.fillPath()
        context.setFillColor(ShowcaseArt.color(hex: "273E31"))
        context.addPath(CGPath(
            roundedRect: CGRect(x: 138, y: 288, width: 204, height: 46),
            cornerWidth: 11,
            cornerHeight: 11,
            transform: nil
        ))
        context.fillPath()
        context.setFillColor(ShowcaseArt.color(hex: "F1D996"))
        context.fill(CGRect(x: 129, y: 126, width: 222, height: 107))
        context.setFillColor(ShowcaseArt.color(hex: "4D8958"))
        context.translateBy(x: 240, y: 180)
        context.rotate(by: .pi / 4)
        context.fillEllipse(in: CGRect(x: -50, y: -22, width: 100, height: 44))
    }
}
#endif
