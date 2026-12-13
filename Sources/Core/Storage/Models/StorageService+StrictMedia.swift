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
              received.count <= Self.largestUpgradedGIFBytes else { throw MediaAdmissionError.unavailable }
        try await verifyPicture(received, source: address)
        let payload: Data
        let type: String
        if !received.isGIF,
           let gif = await MediaDecoding.current.animatedGIF(from: received, maxPixel: 600, maxFrames: 60)
        {
            payload = gif
            type = UTType.gif.identifier
        } else if received.isGIF {
            payload = received
            type = UTType.gif.identifier
        } else if let png = await MediaDecoding.current.boundedPNG(from: received, maxPixel: 0) {
            payload = png
            type = UTType.png.identifier
        } else {
            throw MediaAdmissionError.unavailable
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
        guard let frames = await MediaDecoding.current.screeningFrames(
            from: data, maxPixel: OnDeviceImageScreener.maxPixel, maxFrames: 60
        ), !frames.isEmpty else {
            throw MediaAdmissionError.unavailable
        }
        for frame in frames {
            try Task.checkCancellation()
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
}
