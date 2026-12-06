// SPDX-License-Identifier: MIT
import Foundation
import UniformTypeIdentifiers

public enum KeyboardPicturePaste {
    private static let gif87a = Data("GIF87a".utf8)
    private static let gif89a = Data("GIF89a".utf8)
    private static let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]

    public static func item(for payload: Data) -> [String: Data] {
        let type: UTType = if payload.starts(with: gif87a) || payload.starts(with: gif89a) {
            .gif
        } else if payload.starts(with: pngSignature) {
            .png
        } else {
            .jpeg
        }
        return [type.identifier: payload, ExclusionRules.transientType: Data([0])]
    }
}
