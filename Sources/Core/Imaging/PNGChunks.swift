// SPDX-License-Identifier: MIT
import Foundation

/// A PNG's chunks, copied byte for byte. ImageIO writes a PNG "without metadata" and keeps its text chunks, where the
/// camera, the place or an image generator's prompt can be.
enum PNGChunks {
    private static let signature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    private static let drawing: Set<String> = [
        "IHDR", "PLTE", "IDAT", "IEND", "tRNS", "cHRM", "gAMA", "iCCP", "sRGB", "sBIT", "cICP", "pHYs"
    ]

    /// Only the chunks that draw the picture. nil for a file that is not a whole PNG.
    static func drawingOnly(_ png: Data) -> Data? {
        guard png.starts(with: signature) else { return nil }
        let bytes = Data(png)
        var clean = signature
        clean.reserveCapacity(bytes.count)
        var start = signature.count
        while start + 12 <= bytes.count {
            let length = bytes[start..<(start + 4)].reduce(0) { $0 << 8 | Int($1) }
            let end = start + 12 + length
            guard end <= bytes.count,
                  let name = String(bytes: bytes[(start + 4)..<(start + 8)], encoding: .ascii) else
            {
                return nil
            }
            if drawing.contains(name) { clean.append(bytes[start..<end]) }
            if name == "IEND" { return clean }
            start = end
        }
        return nil
    }
}
