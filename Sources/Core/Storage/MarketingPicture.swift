// SPDX-License-Identifier: MIT
#if DEBUG
import CoreGraphics
import Foundation

enum MarketingPicture {
    static let jar = ShowcaseArt.render(width: 480, height: 432) { context in
        drawJar(in: context, width: 480, height: 432)
    }

    static let guidePreview = ShowcaseArt.render(width: 480, height: 240) { context in
        drawJar(in: context, width: 480, height: 240)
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
