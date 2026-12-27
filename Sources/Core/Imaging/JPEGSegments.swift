// SPDX-License-Identifier: MIT
import Foundation

/// A JPEG's own picture, copied byte for byte. ImageIO's lossless copy keeps whatever follows the end of the picture:
/// a second photo, or the video of a motion photo, each with its own place and time.
enum JPEGSegments {
    private enum Marker {
        static let start: UInt8 = 0xD8
        static let end: UInt8 = 0xD9
        static let scan: UInt8 = 0xDA
        static let restarts: ClosedRange<UInt8> = 0xD0...0xD7
        static let jfif: UInt8 = 0xE0
        static let profile: UInt8 = 0xE2
        static let adobe: UInt8 = 0xEE
        /// Frames (0xC0 to 0xCF hold the Huffman and arithmetic tables too), quantization, line count, restarts.
        static let drawing = Set<UInt8>(0xC0...0xCF).union([0xDB, 0xDC, 0xDD])
    }

    /// The first picture without its metadata, saying at most which way is up. nil for a file that is not a whole JPEG.
    static func drawingOnly(_ jpeg: Data, orientation: Int) -> Data? {
        let bytes = [UInt8](jpeg)
        guard bytes.count > 4, bytes[0] == 0xFF, bytes[1] == Marker.start else { return nil }
        var clean = Data([0xFF, Marker.start])
        clean.reserveCapacity(bytes.count)
        var isOriented = orientation == 1
        var position = 2
        while position + 1 < bytes.count {
            guard bytes[position] == 0xFF else { return nil }
            let marker = bytes[position + 1]
            if marker == 0xFF {
                position += 1
                continue
            }
            if marker == Marker.end {
                clean.append(contentsOf: [0xFF, Marker.end])
                return clean
            }
            guard position + 4 <= bytes.count else { return nil }
            let length = Int(bytes[position + 2]) << 8 | Int(bytes[position + 3])
            var end = position + 2 + length
            guard length >= 2, end <= bytes.count else { return nil }
            let payload = bytes[(position + 4)..<end]
            if marker == Marker.scan { end = endOfScan(in: bytes, from: end) }
            if let kept = kept(marker, payload, segment: bytes[position..<end]) {
                if !isOriented, marker != Marker.jfif {
                    clean.append(contentsOf: orientationSegment(orientation))
                    isOriented = true
                }
                clean.append(contentsOf: kept)
            }
            position = end
        }
        return nil
    }

    private static func kept(_ marker: UInt8, _ payload: ArraySlice<UInt8>, segment: ArraySlice<UInt8>) -> [UInt8]? {
        switch marker {
        case Marker.jfif where payload.starts(with: Array("JFIF\0".utf8)) && payload.count >= 14:
            // The last two bytes are the size of a thumbnail that would follow.
            [0xFF, marker, 0, 16] + payload.prefix(12) + [0, 0]
        case Marker.profile where payload.starts(with: Array("ICC_PROFILE\0".utf8)):
            Array(segment)
        case Marker.adobe where payload.starts(with: Array("Adobe".utf8)) && payload.count >= 12:
            [0xFF, marker, 0, 14] + payload.prefix(12)
        case Marker.scan:
            Array(segment)
        case _ where Marker.drawing.contains(marker):
            Array(segment)
        default:
            nil
        }
    }

    /// Compressed data runs until a marker that is neither a stuffed zero nor a restart.
    private static func endOfScan(in bytes: [UInt8], from start: Int) -> Int {
        var position = start
        while position + 1 < bytes.count {
            let next = bytes[position + 1]
            if bytes[position] == 0xFF, next != 0, next != 0xFF, !Marker.restarts.contains(next) { return position }
            position += 1
        }
        return bytes.count
    }

    /// An Exif block whose only tag is the orientation.
    private static func orientationSegment(_ orientation: Int) -> [UInt8] {
        [0xFF, 0xE1, 0, 34] + Array("Exif\0\0".utf8) + [0x4D, 0x4D, 0, 42, 0, 0, 0, 8]
            + [0, 1, 0x01, 0x12, 0, 3, 0, 0, 0, 1, 0, UInt8(clamping: orientation), 0, 0] + [0, 0, 0, 0]
    }
}
