// SPDX-License-Identifier: MIT
import CryptoKit
import Foundation
import ImageIO
import PestoExtensionCore
import PestoMobileUI
import UIKit

/// The keyboard's pictures, decoded once and ready to draw, with the blurred ground a picture that does not fill its
/// card sits on rendered once beside it. Scrolling the row back used to decode each picture again and blur it live.
@MainActor
final class KeyboardThumbnails {
    /// Immutable decoded `UIImage` pair created once off-main and read only by UIKit/SwiftUI views on `@MainActor`.
    final class Picture: @unchecked Sendable {
        let image: UIImage
        let backdrop: UIImage?

        init(image: UIImage, backdrop: UIImage?) {
            self.image = image
            self.backdrop = backdrop
        }
    }

    static let shared = KeyboardThumbnails()

    /// The key the set was opened with (`KeyboardViewController`), so each card's sidecar opens without its own
    /// Keychain query.
    var setKey: SymmetricKey?
    #if DEBUG || PESTO_TEST_HOOKS
    /// Snapshot of the bench sandbox root resolved at open time so TTL expiry mid-session never mixes real & bench.
    var benchRoot: URL?
    #endif

    /// About 30 decoded 240-pixel thumbnails, keeping the keyboard extension well within its tight memory budget.
    private static let costLimit = 8 * 1024 * 1024
    private static let smallCostLimit = 2 * 1024 * 1024
    /// The backdrop's longer side: stretched over the card with smooth interpolation, a picture this small reads as
    /// its own blur, with no Core Image (and no GPU work) in the keyboard.
    nonisolated static let backdropPixels: CGFloat = 10

    /// A match pill's picture: small enough that decoding it costs a few kilobytes, with no backdrop.
    nonisolated static let pillPixels: CGFloat = 56

    private var generation = 0
    private var inFlight: [UUID: Task<Picture?, Never>] = [:]

    var currentGeneration: Int {
        generation
    }

    private let smallCache: NSCache<NSUUID, UIImage> = {
        let cache = NSCache<NSUUID, UIImage>()
        cache.countLimit = 60
        cache.totalCostLimit = smallCostLimit
        return cache
    }()

    private let cache: NSCache<NSUUID, Picture> = {
        let cache = NSCache<NSUUID, Picture>()
        cache.totalCostLimit = costLimit
        return cache
    }()

    private nonisolated static func thumbStore(benchRoot: URL?) -> QuickInsertThumbStore? {
        #if DEBUG || PESTO_TEST_HOOKS
        if let benchRoot { return QuickInsertThumbStore(root: benchRoot) }
        #endif
        return QuickInsertThumbStore.current
    }

    private nonisolated static func gifStore(benchRoot: URL?) -> QuickInsertGIFStore? {
        #if DEBUG || PESTO_TEST_HOOKS
        if let benchRoot { return QuickInsertGIFStore(root: benchRoot) }
        #endif
        return QuickInsertGIFStore.current
    }

    /// A clip's playing GIF, opened with the key the set was opened with, else with the Keychain's.
    nonisolated static func openGIF(
        id: UUID,
        revision: String?,
        setKey: SymmetricKey?,
        benchRoot: URL? = nil
    )
    -> Data? {
        let store = gifStore(benchRoot: benchRoot)
        if let setKey { return store?.open(id: id, revision: revision, key: setKey) }
        #if DEBUG || PESTO_TEST_HOOKS
        if benchRoot != nil {
            guard let benchKey = try? KeyboardBenchSandbox.keyStore().key() else { return nil }
            return store?.open(id: id, revision: revision, key: benchKey)
        }
        #endif
        return store?.open(id: id, revision: revision, keys: .shared())
    }

    func cachedPicture(for id: UUID) -> Picture? {
        cache.object(forKey: id as NSUUID)
    }

    func picture(for id: UUID, data: Data) -> Picture? {
        if let cached = cachedPicture(for: id) { return cached }
        guard let picture = Self.decodePicture(data: data) else { return nil }
        cache.setObject(picture, forKey: id as NSUUID, cost: Self.cost(of: picture.image))
        return picture
    }

    func loadPicture(for id: UUID, data: Data) async -> Picture? {
        if let cached = cachedPicture(for: id) { return cached }
        let generation = self.generation
        let decoded = await Task.detached(priority: .userInitiated) {
            Self.decodePicture(data: data)
        }.value
        guard let decoded, !Task.isCancelled, generation == self.generation else { return nil }
        if let existing = cachedPicture(for: id) { return existing }
        cache.setObject(decoded, forKey: id as NSUUID, cost: Self.cost(of: decoded.image))
        return decoded
    }

    /// Opens the sealed thumbnail sidecar and decodes it in one off-main hop for cards scrolled into view later,
    /// deduplicating concurrent requests for the same clip ID (K2).
    func loadSidecarPicture(for entry: QuickInsertEntry, key: SymmetricKey?) async -> Picture? {
        if let cached = cachedPicture(for: entry.id) { return cached }
        let generation = self.generation
        if let existingTask = inFlight[entry.id] {
            let result = await existingTask.value
            return (!Task.isCancelled && generation == self.generation) ? result : nil
        }
        #if DEBUG || PESTO_TEST_HOOKS
        let activeBenchRoot = benchRoot
        #else
        let activeBenchRoot: URL? = nil
        #endif
        let task = Task.detached(priority: .userInitiated) {
            guard let data = Self.thumbStore(benchRoot: activeBenchRoot)?.thumbnail(for: entry, key: key)
                ?? entry.thumbnail else { return nil as Picture? }
            return Self.decodePicture(data: data)
        }
        inFlight[entry.id] = task
        let decoded = await task.value
        if inFlight[entry.id] == task { inFlight.removeValue(forKey: entry.id) }
        guard let decoded, !Task.isCancelled, generation == self.generation else { return nil }
        if let existing = cachedPicture(for: entry.id) { return existing }
        cache.setObject(decoded, forKey: entry.id as NSUUID, cost: Self.cost(of: decoded.image))
        return decoded
    }

    /// Pre-decodes up to `maxCount` visible image thumbnails from the first screen of entries off the main actor.
    nonisolated static func predecodePictures(
        for entries: [QuickInsertEntry],
        key: SymmetricKey,
        benchRoot: URL? = nil,
        windowCount: Int = 8,
        maxCount: Int = 6
    )
    -> [(UUID, Picture)] {
        let candidates = entries.prefix(windowCount)
            .filter { $0.kind == .image && ($0.thumbnailRevision != nil || $0.thumbnail != nil) }
            .prefix(maxCount)
        guard !candidates.isEmpty else { return [] }
        let store = Self.thumbStore(benchRoot: benchRoot)
        var decoded: [(UUID, Picture)] = []
        decoded.reserveCapacity(candidates.count)
        for entry in candidates {
            if Task.isCancelled { break }
            guard let data = store?.thumbnail(for: entry, key: key) ?? entry.thumbnail,
                  let picture = Self.decodePicture(data: data) else { continue }
            decoded.append((entry.id, picture))
        }
        return decoded
    }

    /// Pre-decodes up to `maxCount` visible image thumbnails in parallel off `@MainActor`, registering each task in
    /// `inFlight` so visible `KeyboardClipKey` `.task` calls coalesce instead of decoding twice (K2).
    func predecodeInParallel(
        for entries: [QuickInsertEntry],
        key: SymmetricKey,
        benchRoot: URL? = nil,
        expectedGeneration: Int,
        windowCount: Int = 8,
        maxCount: Int = 6,
        onReady: @escaping @MainActor () -> Void
    ) async {
        let candidates = Array(
            entries.prefix(windowCount)
                .filter { $0.kind == .image && ($0.thumbnailRevision != nil || $0.thumbnail != nil) }
                .prefix(maxCount)
        )
        guard !candidates.isEmpty, expectedGeneration == generation else { return }
        let launched = launchPredecodeTasks(for: candidates, store: Self.thumbStore(benchRoot: benchRoot), key: key)
        guard !launched.isEmpty else { return }
        var installedAny = false
        for (id, task) in launched {
            guard !Task.isCancelled, expectedGeneration == generation else { break }
            let picture = await task.value
            if inFlight[id] == task { inFlight.removeValue(forKey: id) }
            guard !Task.isCancelled, expectedGeneration == generation else { break }
            if let picture, cache.object(forKey: id as NSUUID) == nil {
                cache.setObject(picture, forKey: id as NSUUID, cost: Self.cost(of: picture.image))
                installedAny = true
            }
        }
        if installedAny, !Task.isCancelled, expectedGeneration == generation {
            onReady()
        }
    }

    private func launchPredecodeTasks(
        for candidates: [QuickInsertEntry],
        store: QuickInsertThumbStore?,
        key: SymmetricKey
    )
    -> [(UUID, Task<Picture?, Never>)] {
        var launched: [(UUID, Task<Picture?, Never>)] = []
        launched.reserveCapacity(candidates.count)
        for entry in candidates where cache.object(forKey: entry.id as NSUUID) == nil {
            if let existing = inFlight[entry.id] {
                launched.append((entry.id, existing))
                continue
            }
            let task = Task.detached(priority: .userInitiated) {
                guard !Task.isCancelled else { return nil as Picture? }
                guard let data = store?.thumbnail(for: entry, key: key) ?? entry.thumbnail else { return nil }
                return Self.decodePicture(data: data)
            }
            inFlight[entry.id] = task
            launched.append((entry.id, task))
        }
        return launched
    }

    func installPredecoded(_ decoded: [(UUID, Picture)], expectedGeneration: Int) {
        guard expectedGeneration == generation else { return }
        for (id, picture) in decoded where cache.object(forKey: id as NSUUID) == nil {
            cache.setObject(picture, forKey: id as NSUUID, cost: Self.cost(of: picture.image))
        }
    }

    func cachedSmallImage(for id: UUID) -> UIImage? {
        cachedPicture(for: id)?.image ?? smallCache.object(forKey: id as NSUUID)
    }

    func loadSmallImage(for entry: QuickInsertEntry) async -> UIImage? {
        if let cached = cachedSmallImage(for: entry.id) { return cached }
        let generation = self.generation
        let key = setKey
        #if DEBUG || PESTO_TEST_HOOKS
        let activeBenchRoot = benchRoot
        #else
        let activeBenchRoot: URL? = nil
        #endif
        let store = Self.thumbStore(benchRoot: activeBenchRoot)
        let decoded = await Task.detached(priority: .userInitiated) {
            guard let data = store?.thumbnail(for: entry, key: key) ?? entry.thumbnail else { return nil as UIImage? }
            return Self.downsampled(data: data, longestSide: Self.pillPixels)
        }.value
        guard let decoded, !Task.isCancelled, generation == self.generation else { return nil }
        smallCache.setObject(decoded, forKey: entry.id as NSUUID, cost: Self.cost(of: decoded))
        return decoded
    }

    func loadSmallImage(for id: UUID, data: Data) async -> UIImage? {
        if let cached = cachedSmallImage(for: id) { return cached }
        let generation = self.generation
        let decoded = await Task.detached(priority: .userInitiated) {
            Self.downsampled(data: data, longestSide: Self.pillPixels)
        }.value
        guard let decoded, !Task.isCancelled, generation == self.generation else { return nil }
        smallCache.setObject(decoded, forKey: id as NSUUID, cost: Self.cost(of: decoded))
        return decoded
    }

    func removeAll() {
        generation += 1
        for task in inFlight.values {
            task.cancel()
        }
        inFlight.removeAll()
        cache.removeAllObjects()
        smallCache.removeAllObjects()
    }

    private nonisolated static func downsampled(data: Data, longestSide: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(
            data as CFData,
            [kCGImageSourceShouldCache: false] as CFDictionary
        ),
            let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: longestSide * 3
            ] as CFDictionary) else { return nil }
        return UIImage(cgImage: image, scale: 3, orientation: .up)
    }

    private nonisolated static func decodePicture(data: Data) -> Picture? {
        guard let decoded = downsampled(data: data, longestSide: 120) else {
            return nil
        }
        let image = decoded.preparingForDisplay() ?? decoded
        return Picture(image: image, backdrop: backdrop(of: image))
    }

    private static func cost(of image: UIImage) -> Int {
        Int(image.size.width * image.scale * image.size.height * image.scale * 4)
    }

    private nonisolated static func backdrop(of image: UIImage) -> UIImage? {
        let longest = max(image.size.width, image.size.height)
        guard longest > 0 else { return nil }
        let scale = min(1, Self.backdropPixels / longest)
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }
}
