// SPDX-License-Identifier: MIT
import Foundation

/// A PNG's chunks, copied byte for byte. ImageIO writes a PNG "without metadata" and keeps its text chunks, where the
/// camera, the place or an image generator's prompt can be.
enum PNGChunks {
    private static let signature = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])
    private static let end = Data([0, 0, 0, 0, 0x49, 0x45, 0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82])
    /// The chunks that draw the picture and the most each may hold, so a longer one cannot carry something else along.
    private static let drawing: [String: Int] = [
        "IHDR": 13, "PLTE": 768, "IDAT": .max, "tRNS": 256, "cHRM": 32, "gAMA": 4, "iCCP": .max, "sRGB": 1, "sBIT": 4,
        "cICP": 4, "pHYs": 9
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
            if name == "IEND" { return clean + Self.end }
            if let most = drawing[name], length <= most { clean.append(bytes[start..<end]) }
            start = end
        }
        return nil
    }
}
