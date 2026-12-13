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
        return await withCheckedContinuation { continuation in
            Self.queue.async {
                continuation.resume(returning: Self.performRecognition(imageData: boundedPNG))
            }
        }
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

        let text = (request.results ?? [])
            .compactMap { $0.topCandidates(1).first?.string }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}
