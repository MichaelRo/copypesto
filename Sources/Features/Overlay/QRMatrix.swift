// SPDX-License-Identifier: MIT
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins

/// The modules of a QR code, read from Core Image's generator without its quiet zone, so a drawing can give each module
/// its own shape. Row 0 is the top row.
struct QRMatrix {
    let count: Int
    private let modules: [Bool]

    init?(message: Data, correctionLevel: String = "H") {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = message
        filter.correctionLevel = correctionLevel
        guard let output = filter.outputImage else { return nil }
        let width = Int(output.extent.width)
        let height = Int(output.extent.height)
        guard width > 0, width == height,
              let image = CIContext().createCGImage(output, from: output.extent) else { return nil }
        var pixels = [UInt8](repeating: 255, count: width * height)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
                space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let dark = (0..<width * height).filter { pixels[$0] < 128 }
        guard let first = dark.first, let last = dark.last else { return nil }
        let columns = dark.map { $0 % width }
        guard let minColumn = columns.min(), let maxColumn = columns.max() else { return nil }
        let minRow = first / width
        let size = maxColumn - minColumn + 1
        guard size == last / width - minRow + 1 else { return nil }
        count = size
        modules = (0..<size * size).map { index in
            pixels[(minRow + index / size) * width + minColumn + index % size] < 128
        }
    }

    func isDark(row: Int, column: Int) -> Bool {
        modules[row * count + column]
    }

    /// True for the modules of the three position squares in the corners, which a drawing shapes as a whole.
    func isFinder(row: Int, column: Int) -> Bool {
        let far = count - 7
        return (row < 7 && column < 7) || (row < 7 && column >= far) || (row >= far && column < 7)
    }
}
