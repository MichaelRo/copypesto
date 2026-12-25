// SPDX-License-Identifier: MIT
#if DEBUG
import Foundation
import UniformTypeIdentifiers

/// The photos, the GIF and the video in `design/sample-clips`, read from the checkout this debug build was made in.
enum SampleClipFile {
    static func data(_ name: String) -> Data? {
        let checkout = URL(fileURLWithPath: #filePath).pathComponents.dropLast(4)
        let file = URL(fileURLWithPath: NSString.path(withComponents: Array(checkout)))
            .appendingPathComponent("design/sample-clips").appendingPathComponent(name)
        return BoundedRegularFile.data(at: file, maxBytes: 4 * 1024 * 1024)
    }

    static func typeIdentifier(of picture: Data) -> String {
        switch picture.first {
        case 0xFF: UTType.jpeg.identifier
        case 0x47: UTType.gif.identifier
        default: UTType.png.identifier
        }
    }
}
#endif
