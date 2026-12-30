// SPDX-License-Identifier: MIT
import Foundation
import UIKit

/// The apps' icons a sealed set carries, decoded and display-prepared once per app for every card that shows them.
/// Keyed by `(bundleID, byteCount, fingerprint)` for O(1) lookups without byte-for-byte buffer comparison on every
/// card render (K3).
@MainActor
public enum AppIconImages {
    private final class Decoded {
        let count: Int
        let fingerprint: UInt64
        let image: UIImage

        init(count: Int, fingerprint: UInt64, image: UIImage) {
            self.count = count
            self.fingerprint = fingerprint
            self.image = image
        }
    }

    private static let cache: NSCache<NSString, Decoded> = {
        let cache = NSCache<NSString, Decoded>()
        cache.countLimit = 64
        return cache
    }()

    public static func image(for bundleID: String?, data: Data) -> UIImage? {
        guard let bundleID else { return nil }
        let key = bundleID as NSString
        let count = data.count
        let fingerprint = Self.fastFingerprint(of: data)
        if let cached = cache.object(forKey: key),
           cached.count == count,
           cached.fingerprint == fingerprint
        {
            return cached.image
        }
        guard let raw = UIImage(data: data) else { return nil }
        let image = raw.preparingForDisplay() ?? raw
        cache.setObject(Decoded(count: count, fingerprint: fingerprint, image: image), forKey: key)
        return image
    }

    public static func removeAll() {
        cache.removeAllObjects()
    }

    /// Samples up to 32 evenly spaced bytes plus length into a 64-bit FNV-1a digest in O(1) time.
    public nonisolated static func fastFingerprint(of data: Data) -> UInt64 {
        var hash: UInt64 = 14_695_981_039_346_656_037
        let count = data.count
        hash ^= UInt64(bitPattern: Int64(count))
        hash &*= 1_099_511_628_211
        guard count > 0 else { return hash }
        let step = max(1, count / 32)
        data.withUnsafeBytes { raw in
            guard let bytes = raw.bindMemory(to: UInt8.self).baseAddress else { return }
            var index = 0
            while index < count {
                hash ^= UInt64(bytes[index])
                hash &*= 1_099_511_628_211
                index += step
            }
            hash ^= UInt64(bytes[count - 1])
            hash &*= 1_099_511_628_211
        }
        return hash
    }
}
