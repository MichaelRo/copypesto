// SPDX-License-Identifier: MIT
import Foundation
import ImageIO
import UniformTypeIdentifiers

public enum MediaAdmissionError: LocalizedError, Equatable, Sendable {
    case sensitive
    case explicitLink
    case unavailable

    public var errorDescription: String? {
        switch self {
        case .sensitive: String(localized: "Pesto skipped a picture flagged by on-device screening.")
        case .explicitLink: String(localized: "Pesto skipped a link flagged as explicit.")
        case .unavailable: String(localized: "Pesto skipped a picture it could not verify on this device.")
        }
    }
}

extension StorageService {
    func verifyLink(_ text: String) throws {
        if NSFWURLDetector.isExplicit(urlString: text.trimmingCharacters(in: .whitespacesAndNewlines)) {
            throw MediaAdmissionError.explicitLink
        }
    }

    func verifiedLocalCapture(
        _ capture: PasteboardCapture, screensExplicitLinks: Bool
    ) async throws
    -> PasteboardCapture {
        guard !SyncJournal.isApplyingRemote else { return capture }
        let screensMedia = skipSensitiveMedia()
        let screensLinks = screensExplicitLinks && skipExplicitLinks()
        guard screensMedia || screensLinks else { return capture }
        let clipType = clipboardType(for: capture.typeIdentifier, payloadString: capture.payloadString).type
        if screensLinks, clipType == .url, let text = capture.payloadString { try verifyLink(text) }
        guard screensMedia, clipType == .image else { return capture }
        guard let address = capture.sourceImageURL, !capture.payload.isGIF else {
            try await verifyPicture(capture.payload, source: capture.sourceImageURL)
            return capture
        }
        if NSFWURLDetector.isExplicit(urlString: address.absoluteString) { throw MediaAdmissionError.sensitive }
        if !capture.payload.isEmpty { try await verifyPicture(capture.payload, source: address) }
        guard let remoteGIFFetcher, let received = await remoteGIFFetcher(address),
              received.count <= Self.largestUpgradedGIFBytes,
              let source = CGImageSourceCreateWithData(received as CFData, nil),
              let receivedType = CGImageSourceGetType(source) as String? else { throw MediaAdmissionError.unavailable }
        try await verifyPicture(received, source: address)
        let payload: Data
        let type: String
        if CGImageSourceGetCount(source) > 1, !received.isGIF {
            guard let gif = ImageDownsampler.animatedGIF(from: received, maxPixel: 600, maxFrames: 60) else {
                throw MediaAdmissionError.unavailable
            }
            payload = gif
            type = UTType.gif.identifier
        } else {
            payload = received
            type = receivedType
        }
        return PasteboardCapture(
            typeIdentifier: type, payload: payload, frontmostBundleID: capture.frontmostBundleID,
            timestamp: capture.timestamp, contentHash: payload.sha256Hex, isRemote: capture.isRemote,
            isConcealed: capture.isConcealed, concealedUntil: capture.concealedUntil
        ).with(captureMethod: capture.captureMethod)
    }

    func verifyPicture(_ data: Data, source: URL? = nil) async throws {
        if let source, NSFWURLDetector.isExplicit(urlString: source.absoluteString) {
            throw MediaAdmissionError.sensitive
        }
        guard let image = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(image) == .statusComplete else
        {
            throw MediaAdmissionError.unavailable
        }
        let count = CGImageSourceGetCount(image)
        guard (1...60).contains(count) else { throw MediaAdmissionError.unavailable }
        for index in 0..<count {
            try Task.checkCancellation()
            let frame: Data
            if count == 1 {
                frame = data
            } else {
                guard let thumbnail = Self.screeningFrame(in: image, at: index) else {
                    throw MediaAdmissionError.unavailable
                }
                frame = thumbnail
            }
            switch await imageScreener.verdict(imageData: frame) {
            case .permitted: break
            case .sensitive: throw MediaAdmissionError.sensitive
            case .unavailable: throw MediaAdmissionError.unavailable
            }
        }
        if let text = await textRecognizer.recognize(imageData: data),
           NSFWURLDetector.keywordScore(in: text) >= 0.85
        {
            throw MediaAdmissionError.sensitive
        }
        try Task.checkCancellation()
    }

    private static func screeningFrame(in image: CGImageSource, at index: Int) -> Data? {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceThumbnailMaxPixelSize: OnDeviceImageScreener.maxPixel
        ]
        guard let frame = CGImageSourceCreateThumbnailAtIndex(image, index, options as CFDictionary) else { return nil }
        let data = NSMutableData()
        guard let output = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(output, frame, nil)
        return CGImageDestinationFinalize(output) ? data as Data : nil
    }
}
