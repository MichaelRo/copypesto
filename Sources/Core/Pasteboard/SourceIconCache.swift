// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit

/// Source-app icons resolved by bundle ID and shared by every card, instead of a PNG copied onto each history item.
@MainActor
public final class SourceIconCache {
    public static let shared = SourceIconCache()

    private var records: [String: SourceAppRecord] = [:]
    private var images: [String: NSImage] = [:]
    /// How many icons this cache has drawn, which a test reads to show that an app is drawn once.
    private(set) var drawCount = 0

    public init() {}

    #if DEBUG || PESTO_TEST_HOOKS
    private var nameOnlyFixtures: Set<String> = []

    /// With `drawingIcons`, an app that this Mac has shows its own icon, and keeps the fixture's name and color.
    public func installFixtureRecords(_ fixtureRecords: [SourceAppRecord], drawingIcons: Bool = false) {
        for fixture in fixtureRecords {
            let record = drawingIcons ? Self.withIcon(fixture) : fixture
            records[record.bundleID] = record
            images[record.bundleID] = nil
            if record.iconData.isEmpty {
                nameOnlyFixtures.insert(record.bundleID)
            } else {
                nameOnlyFixtures.remove(record.bundleID)
            }
        }
    }

    private static func withIcon(_ fixture: SourceAppRecord) -> SourceAppRecord {
        let found = SourceAppResolver.computeRecord(bundleID: fixture.bundleID)
        guard found.displayName != SourceAppRecord.unknownDisplayName else { return fixture }
        return SourceAppRecord(
            bundleID: fixture.bundleID, displayName: fixture.displayName, iconData: found.iconData,
            dominantColorHex: fixture.dominantColorHex
        )
    }

    public func isNameOnlyFixture(forBundleID bundleID: String?) -> Bool {
        bundleID.map(nameOnlyFixtures.contains) ?? false
    }
    #endif

    public func image(forBundleID bundleID: String?) -> NSImage? {
        guard let bundleID else { return nil }
        if let cached = images[bundleID] { return cached }
        let data = record(for: bundleID).iconData
        guard !data.isEmpty else { return nil }
        let decoded: NSImage? = if let cgImage = ImageDownsampler.decodeTrustedPNG(data) {
            NSImage(
                cgImage: cgImage,
                size: NSSize(
                    width: max(1, CGFloat(cgImage.width) / 2),
                    height: max(1, CGFloat(cgImage.height) / 2)
                )
            )
        } else {
            NSImage(data: data)
        }
        guard let image = decoded else { return nil }
        images[bundleID] = image
        return image
    }

    /// The app's icon to hand to another surface (the widget), or nil for an app this Mac cannot find, whose record
    /// holds the disk's icon in its place.
    public func pngData(forBundleID bundleID: String?) -> Data? {
        guard let bundleID else { return nil }
        let record = record(for: bundleID)
        guard record.displayName != SourceAppRecord.unknownDisplayName, !record.iconData.isEmpty else { return nil }
        return record.iconData
    }

    public func displayName(forBundleID bundleID: String?) -> String? {
        guard let bundleID else { return nil }
        return record(for: bundleID).displayName
    }

    /// The app's record, drawn on the first ask. The ingest path (`SourceAppResolver`) and the cards both come here.
    func record(for bundleID: String) -> SourceAppRecord {
        if let cached = records[bundleID] { return cached }
        drawCount += 1
        let record = SourceAppResolver.computeRecord(bundleID: bundleID)
        records[bundleID] = record
        return record
    }
}
#endif
