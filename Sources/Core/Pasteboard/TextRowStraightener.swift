// SPDX-License-Identifier: MIT
import CoreGraphics

/// A piece of recognized text with the corners of its line, in the unit square with the origin at the lower left, as
/// Vision reports them.
struct RecognizedPiece {
    var text: String
    var topLeft: CGPoint
    var topRight: CGPoint
    var bottomRight: CGPoint
    var bottomLeft: CGPoint
}

/// Turns the rows of a tilted photo level before they are joined. An upright box around a tilted line is much taller
/// than the line, so the rows of a card held at an angle overlapped: the expiry date landed between the digit groups
/// and the number was no longer recognized as a card.
enum TextRowStraightener {
    private static let tilts = 2.0...45.0

    static func boxes(for pieces: [RecognizedPiece], imageSize: CGSize) -> [(text: String, boundingBox: CGRect)] {
        boxes(for: pieces, imageSize: imageSize, tilt: tilt(of: pieces, imageSize: imageSize))
    }

    static func boxes(
        for pieces: [RecognizedPiece], imageSize: CGSize, tilt: Double
    )
    -> [(text: String, boundingBox: CGRect)] {
        guard imageSize.width > 0, imageSize.height > 0 else { return [] }
        let turn = CGAffineTransform(rotationAngle: -tilt)
        // The unit square is stretched in a picture that is not square, which would bend the angles.
        let toPixels = CGAffineTransform(scaleX: imageSize.width, y: imageSize.height).concatenating(turn)
        let side = max(imageSize.width, imageSize.height)
        return pieces.map { piece in
            let corners = [piece.topLeft, piece.topRight, piece.bottomRight, piece.bottomLeft]
                .map { $0.applying(toPixels) }
            let xs = corners.map { $0.x / side }
            let ys = corners.map { $0.y / side }
            let minX = xs.min() ?? 0
            let minY = ys.min() ?? 0
            return (piece.text, CGRect(
                x: minX, y: minY, width: (xs.max() ?? 0) - minX, height: (ys.max() ?? 0) - minY
            ))
        }
    }

    /// The picture turned level about its center on a canvas that holds all of it, within the most pixels anything
    /// decodes at.
    static func leveled(_ image: CGImage, tilt: Double) -> CGImage? {
        guard tilt != 0 else { return nil }
        let size = CGSize(width: image.width, height: image.height)
        let turned = CGRect(origin: .zero, size: size).applying(CGAffineTransform(rotationAngle: -tilt)).size
        let scale = min(1, (Double(ImageDownsampler.maxDecodedPixels) / (turned.width * turned.height)).squareRoot())
        guard let context = CGContext(
            data: nil, width: max(1, Int(turned.width * scale)), height: max(1, Int(turned.height * scale)),
            bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
        ) else { return nil }
        context.setFillColor(gray: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: context.width, height: context.height))
        context.translateBy(x: Double(context.width) / 2, y: Double(context.height) / 2)
        context.rotate(by: -tilt)
        context.scaleBy(x: scale, y: scale)
        context.interpolationQuality = .high
        context.draw(image, in: CGRect(
            x: -size.width / 2, y: -size.height / 2, width: size.width, height: size.height
        ))
        return context.makeImage()
    }

    /// The angle, in radians, that half of the text's length lies on either side of, so a stray word at another angle
    /// does not count. Zero for a picture that is level, or turned so far that it is not a tilt.
    static func tilt(of pieces: [RecognizedPiece], imageSize: CGSize) -> Double {
        let angle = medianAngle(of: pieces, imageSize: imageSize)
        return tilts.contains(abs(angle) * 180 / .pi) ? angle : 0
    }

    private static func medianAngle(of pieces: [RecognizedPiece], imageSize: CGSize) -> Double {
        let baselines = pieces.compactMap { piece -> (angle: Double, length: Double)? in
            let dx = (piece.topRight.x - piece.topLeft.x) * imageSize.width
            let dy = (piece.topRight.y - piece.topLeft.y) * imageSize.height
            let length = hypot(dx, dy)
            guard length > 0 else { return nil }
            var angle = atan2(dy, dx)
            // A line has no direction: right-to-left text may start at its right end.
            if angle > .pi / 2 { angle -= .pi } else if angle <= -.pi / 2 { angle += .pi }
            return (angle, length)
        }.sorted { $0.angle < $1.angle }
        let half = baselines.reduce(0) { $0 + $1.length } / 2
        var passed = 0.0
        for baseline in baselines {
            passed += baseline.length
            if passed >= half { return baseline.angle }
        }
        return 0
    }
}
