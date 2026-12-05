// SPDX-License-Identifier: MIT
import Foundation
import UniformTypeIdentifiers

public enum KeyboardPicturePaste {
    public static func item(for thumbnail: Data) -> [String: Data] {
        let pngSignature: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]
        let type = thumbnail.starts(with: pngSignature) ? UTType.png : UTType.jpeg
        return [type.identifier: thumbnail, ExclusionRules.transientType: Data([0])]
    }
}
