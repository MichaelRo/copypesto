// SPDX-License-Identifier: MIT
import Foundation
#if canImport(PestoExtensionCore)
import PestoExtensionCore
#else
import PestoCore
#endif

/// Lightweight value snapshot of a clip's collection glyph and name for O(1) grid footers and VoiceOver without
/// SwiftData identity traps.
public struct CardCollectionBadge: Equatable, Sendable {
    public let symbol: String
    public let name: String

    public init(symbol: String, name: String) {
        self.symbol = symbol
        self.name = name
    }
}

public struct CardFootLine: Equatable, Sendable {
    public struct Device: Equatable, Sendable {
        public let name: String
        public let symbol: String

        public init(name: String, symbol: String) {
            self.name = name
            self.symbol = symbol
        }
    }

    public let symbol: String?
    public let texts: [String]

    public init(symbol: String?, texts: [String]) {
        self.symbol = symbol
        self.texts = texts
    }

    public struct Origin: Equatable, Sendable {
        public var isRemote = false
        public var appName: String?
        public var arrivedBySync = false
        public var deviceName: String?
        public var captureMethod: CaptureMethod?

        public init(
            isRemote: Bool = false,
            appName: String? = nil,
            arrivedBySync: Bool = false,
            deviceName: String? = nil,
            captureMethod: CaptureMethod? = nil
        ) {
            self.isRemote = isRemote
            self.appName = appName
            self.arrivedBySync = arrivedBySync
            self.deviceName = deviceName
            self.captureMethod = captureMethod
        }
    }

    public static func make(
        _ origin: Origin, title: String?, age: String, device: Device, showsTitleOnFace: Bool = false
    )
    -> CardFootLine {
        let source = source(origin, device: device)
        let symbol = source.isThisDevice ? device.symbol : nil
        let cleanTitle = clean(title)
        let texts = CardMetaLine.candidates(
            .init(title: cleanTitle, source: source.name, age: age, showsTitleOnFace: showsTitleOnFace)
        )
        return CardFootLine(symbol: (cleanTitle == nil || showsTitleOnFace) ? symbol : nil, texts: texts)
    }

    /// Where the clip came from, as the foot line and the widget name it: the app, another device, its peer device name
    /// (or nothing if unknown) for a synced clip without a name, or for one made here how it came in (or the device).
    public static func source(_ origin: Origin, device: Device) -> (name: String?, isThisDevice: Bool) {
        if origin.isRemote { return (PasteboardCapture.remoteSourceName, false) }
        if let appName = origin.appName { return (appName, false) }
        if origin.arrivedBySync { return (clean(origin.deviceName), false) }
        return (origin.captureMethod.map(label) ?? device.name, true)
    }

    private static func clean(_ raw: String?) -> String? {
        raw.flatMap { value in
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : trimmed
        }
    }

    /// How a clip made on this device came in, in place of the device's name (ADR 0002).
    public static func label(_ method: CaptureMethod) -> String {
        switch method {
        case .paste: String(localized: "Pasted")
        case .note: String(localized: "Note")
        case .share: String(localized: "Shared")
        case .drop: String(localized: "Dropped")
        case .shortcut: String(localized: "Shortcut")
        }
    }
}
