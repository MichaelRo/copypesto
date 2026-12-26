// SPDX-License-Identifier: MIT
import CoreGraphics
import Foundation
import ImageIO
import os
import Vision

/// On-device text extraction from image clipboard items using Apple Vision.
///
/// Runs on a detached task so the model actor is never blocked during ingest.
/// No data leaves the device — VNRecognizeTextRequest is fully local.
public protocol TextRecognizing: Sendable {
    func recognize(imageData: Data) async -> String?
}

public struct OCRService: TextRecognizing {
    private static let logger = Logger(subsystem: AppIdentity.logSubsystem, category: "OCR")
    /// Vision's `VNImageRequestHandler.perform` blocks synchronously and can exhaust Swift Concurrency's
    /// cooperative thread pool when multiple image recognitions run concurrently; keep it on a dedicated queue.
    private static let queue = DispatchQueue(label: "\(AppIdentity.logSubsystem).ocr", qos: .utility)

    /// Hosted CI runners are virtual machines on which Vision's text recognition never returns; their job sets this.
    public static let disableVariable = "PESTO_DISABLE_TEXT_RECOGNITION"

    private let disabled: Bool

    public init(environment: [String: String] = ProcessInfo.processInfo.environment) {
        disabled = Self.isDisabled(environment: environment)
    }

    public static func isDisabled(environment: [String: String]) -> Bool {
        environment[disableVariable] != nil
    }

    /// Runs the recognizer once on a blank image so the model is loaded before the first real screenshot; that first
    /// run can take many seconds, and a clip does not appear until it has been read (secrets in it are masked).
    public func prewarm() async {
        guard !disabled else { return }
        let size = 16
        guard let context = CGContext(
            data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let image = context.makeImage() else { return }
        let output = NSMutableData()
        let png = "public.png" as CFString
        guard let destination = CGImageDestinationCreateWithData(output, png, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return }
        _ = await recognize(imageData: output as Data)
    }

    /// Extracts printed text from image data. Returns nil when the image contains
    /// no recognizable text or cannot be decoded.
    public func recognize(imageData: Data) async -> String? {
        guard !disabled else { return nil }
        guard let boundedPNG = await MediaDecoding.current.boundedPNG(from: imageData, maxPixel: 0) else {
            return nil
        }
        return await recognize(boundedPNG: boundedPNG)
    }

    /// Runs text recognition on an already-decoded bounded PNG without invoking `MediaDecoding` a second time.
    public func recognize(boundedPNG: Data) async -> String? {
        guard !disabled else { return nil }
        return await withCheckedContinuation { continuation in
            Self.queue.async {
                continuation.resume(returning: Self.performRecognition(imageData: boundedPNG))
            }
        }
    }

    /// Joins Vision text observations into reading order: observations sharing the same visual baseline (such as
    /// two-column receipts or four-group embossed credit card numbers) stay on one line separated by a space, ordered
    /// left-to-right, while separate rows are joined by newlines.
    public static func joinObservations(_ observations: [(text: String, boundingBox: CGRect)]) -> String {
        let valid = observations.compactMap { entry -> (text: String, box: CGRect)? in
            let trimmed = entry.text.trimmingCharacters(in: .whitespacesAndNewlines)
            return trimmed.isEmpty ? nil : (trimmed, entry.boundingBox)
        }
        guard !valid.isEmpty else { return "" }
        let sorted = valid.sorted { lhs, rhs in
            if abs(lhs.box.midY - rhs.box.midY) > 1e-6 {
                return lhs.box.midY > rhs.box.midY
            }
            return lhs.box.minX < rhs.box.minX
        }
        var lines: [[(text: String, box: CGRect)]] = []
        for entry in sorted {
            if let lastLine = lines.last {
                let lineMidY = lastLine.reduce(0.0) { $0 + $1.box.midY } / Double(lastLine.count)
                let lineMinY = lastLine.map(\.box.minY).min() ?? entry.box.minY
                let lineMaxY = lastLine.map(\.box.maxY).max() ?? entry.box.maxY
                let lineHeight = max(lineMaxY - lineMinY, entry.box.height)
                let overlap = min(lineMaxY, entry.box.maxY) - max(lineMinY, entry.box.minY)
                if overlap > 0, abs(lineMidY - entry.box.midY) <= lineHeight * 0.55 {
                    lines[lines.count - 1].append(entry)
                    continue
                }
            }
            lines.append([entry])
        }
        return lines
            .map { line in
                let isRTL = Self.isDominantlyRTL(line.map(\.text).joined())
                let ordered = isRTL
                    ? line.sorted { $0.box.maxX > $1.box.maxX }
                    : line.sorted { $0.box.minX < $1.box.minX }
                return ordered.map(\.text).joined(separator: " ")
            }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isDominantlyRTL(_ text: String) -> Bool {
        var rtl = 0
        var ltr = 0
        for scalar in text.unicodeScalars {
            let codePoint = scalar.value
            if (codePoint >= 0x0590 && codePoint <= 0x05FF) || (codePoint >= 0x0600 && codePoint <= 0x06FF) {
                rtl += 1
            } else if (codePoint >= 0x0041 && codePoint <= 0x005A) || (codePoint >= 0x0061 && codePoint <= 0x007A) {
                ltr += 1
            }
        }
        return rtl > ltr
    }

    private static func pieces(of observations: [VNRecognizedTextObservation]) -> [RecognizedPiece] {
        observations.compactMap { observation -> RecognizedPiece? in
            guard let text = observation.topCandidates(1).first?.string else { return nil }
            return RecognizedPiece(
                text: text, topLeft: observation.topLeft, topRight: observation.topRight,
                bottomRight: observation.bottomRight, bottomLeft: observation.bottomLeft
            )
        }
    }

    /// The rows joined level, unless only the picture as it is shows a secret: a level card can lie beside a longer
    /// text at an angle, and turning the page would then break up the card's rows.
    static func joinedText(of pieces: [RecognizedPiece], imageSize: CGSize) -> String {
        let tilt = TextRowStraightener.tilt(of: pieces, imageSize: imageSize)
        let level = joinObservations(TextRowStraightener.boxes(for: pieces, imageSize: imageSize, tilt: tilt))
        guard tilt != 0, SensitiveContentDetector.detectAnywhere(in: level) == nil else { return level }
        let upright = joinObservations(TextRowStraightener.boxes(for: pieces, imageSize: imageSize, tilt: 0))
        return SensitiveContentDetector.detectAnywhere(in: upright) == nil ? level : upright
    }

    private static func performRecognition(imageData: Data) -> String? {
        guard
            let source = CGImageSourceCreateWithData(
                imageData as CFData,
                [kCGImageSourceShouldCache: false] as CFDictionary
            ),
            let cgImage = ImageDownsampler.boundedImage(from: source) else { return nil }

        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true

        // A failed read is logged, not treated as "no text": a picture whose text could not be read is not a
        // picture
        // known to hold no secret.
        do {
            try VNImageRequestHandler(cgImage: cgImage, options: [:]).perform([request])
        } catch {
            logger.error("Text recognition failed: \(error.localizedDescription, privacy: .public)")
            return nil
        }

        let imageSize = CGSize(width: cgImage.width, height: cgImage.height)
        let pieces = pieces(of: request.results ?? [])
        let primary = joinedText(of: pieces, imageSize: imageSize)

        // Language correction can turn stylized or embossed card digits into letters (0->O, 5->S). When the primary
        // pass saw at least 6 digits without finding a secret, run a literal pass with language correction off so
        // credit cards and keys in photos are still caught without doubling Vision work on textless photos.
        let digitCount = primary.unicodeScalars.count(where: { CharacterSet.decimalDigits.contains($0) })
        if SensitiveContentDetector.detectAnywhere(in: primary) == nil, digitCount >= 6 {
            let literalRequest = VNRecognizeTextRequest()
            literalRequest.recognitionLevel = .accurate
            literalRequest.usesLanguageCorrection = false
            // Digits held at an angle are also misread one by one, so this pass reads a tilted picture turned level.
            let tilt = TextRowStraightener.tilt(of: pieces, imageSize: imageSize)
            let level = TextRowStraightener.leveled(cgImage, tilt: tilt) ?? cgImage
            if (try? VNImageRequestHandler(cgImage: level, options: [:]).perform([literalRequest])) != nil {
                let literal = joinedText(
                    of: self.pieces(of: literalRequest.results ?? []),
                    imageSize: CGSize(width: level.width, height: level.height)
                )
                if !literal.isEmpty, SensitiveContentDetector.detectAnywhere(in: literal) != nil {
                    return literal
                }
            }
        }

        return primary.isEmpty ? nil : primary
    }
}
