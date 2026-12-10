// SPDX-License-Identifier: MIT
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import SwiftData
import Testing
import UniformTypeIdentifiers
@testable import PestoCore

private struct HeldRecognizer: TextRecognizing {
    let started: AsyncStream<Void>.Continuation
    let resume: AsyncStream<Void>

    func recognize(imageData _: Data) async -> String? {
        started.yield(())
        var signal = resume.makeAsyncIterator()
        _ = await signal.next()
        return nil
    }
}

private struct Unflagged: ImageSensitivityScreening {
    func isSensitive(imageData _: Data) async -> Bool {
        false
    }
}

@Suite("A received clip's own judgment does not outrank the sender's later edit", .serialized)
@MainActor
struct SyncReceivedJudgmentTests {
    private let started = AsyncStream<Void>.makeStream()
    private let resume = AsyncStream<Void>.makeStream()

    private func world() throws -> SyncWorld {
        let held = HeldRecognizer(started: started.continuation, resume: resume.stream)
        return try SyncWorld(["mac", "iphone"]) { name, environment in
            environment.imageScreener = Unflagged()
            environment.textRecognizer = name == "iphone" ? held : FixedText(text: nil)
        }
    }

    private func png() throws -> Data {
        let context = try #require(CGContext(
            data: nil, width: 8, height: 8, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: Double.random(in: 0...1), green: 0.4, blue: 0.7, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 8, height: 8))
        let output = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            output, UTType.png.identifier as CFString, 1, nil
        ))
        try CGImageDestinationAddImage(destination, #require(context.makeImage()), nil)
        #expect(CGImageDestinationFinalize(destination))
        return output as Data
    }

    /// The Mac copies a picture and the iPhone receives it; the iPhone's reading of it is held until `release`.
    private func pictureArrivingOnIPhone(in world: SyncWorld) async throws -> UUID {
        let (mac, iphone) = (world.macs[0], world.macs[1])
        let data = try png()
        world.tick()
        try await mac.service.ingest(PasteboardCapture(
            typeIdentifier: "public.png", payload: data, frontmostBundleID: "com.apple.Preview",
            timestamp: world.time.now,
            contentHash: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        ))
        await mac.service.waitForBackgroundWork()
        let id = try #require(world.clips(on: mac).first).id
        try await world.publish(from: mac)
        try await world.apply(world.log, on: iphone)
        var reading = started.stream.makeAsyncIterator()
        _ = await reading.next()
        #expect(try world.clips(on: iphone).first?.analysisPending == true)
        return id
    }

    private func setTitle(_ title: String, of id: UUID, on mac: SyncWorld.Mac, in world: SyncWorld) throws {
        world.tick()
        let context = ModelContext(mac.container)
        let item = try #require(context.fetch(FetchDescriptor<ClipboardItem>(predicate: #Predicate { $0.id == id }))
            .first)
        item.customTitle = title
        try context.saveOrRollback()
    }

    @Test("an edit made on the sender while the receiver judges the picture wins once both are done")
    func whenReceiverJudgesAfterSenderEdits_thenSenderEditWins() async throws {
        let world = try world()
        let (mac, iphone) = (world.macs[0], world.macs[1])
        let id = try await pictureArrivingOnIPhone(in: world)

        try setTitle("Receipt", of: id, on: mac, in: world)
        let edit = try await world.publish(from: mac)
        world.tick()
        resume.continuation.yield(())
        await iphone.service.waitForBackgroundWork()
        try await world.apply(edit, on: iphone)

        let received = try #require(world.clips(on: iphone).first)
        #expect(!received.analysisPending)
        #expect(received.customTitle == "Receipt", "the iPhone's judgment outranked the Mac's later edit")
        let outbox = try await iphone.service.buildOutbox(includeSensitive: false, syncKey: world.key)
        #expect(outbox.records.isEmpty, "judging a received clip is not a change to send back")
    }

    @Test("an edit that arrives while the receiver judges the picture stays once the judgment ends")
    func whenEditArrivesDuringJudgment_thenItStays() async throws {
        let world = try world()
        let (mac, iphone) = (world.macs[0], world.macs[1])
        let id = try await pictureArrivingOnIPhone(in: world)

        try setTitle("Receipt", of: id, on: mac, in: world)
        try await world.apply(world.publish(from: mac), on: iphone)
        world.tick()
        resume.continuation.yield(())
        await iphone.service.waitForBackgroundWork()

        let received = try #require(world.clips(on: iphone).first)
        #expect(!received.analysisPending)
        #expect(received.customTitle == "Receipt")
        #expect(received.syncDirty != true)
        try setTitle("Later", of: id, on: mac, in: world)
        try await world.apply(world.publish(from: mac), on: iphone)
        #expect(try world.clips(on: iphone).first?.customTitle == "Later")
    }

    @Test("a secret found here in a received clip is still a change this device sends")
    func whenReceiverFindsMore_thenItStamps() async throws {
        // Kept by the stamp: the fix must only spare a judgment that adds nothing the record would carry.
        let world = try SyncWorld(["mac", "iphone"]) { name, environment in
            environment.imageScreener = Unflagged()
            environment.textRecognizer = name == "iphone"
                ? FixedText(text: "VISA\n4242\n4242\n4242\n4242") : FixedText(text: nil)
        }
        let (mac, iphone) = (world.macs[0], world.macs[1])
        let data = try png()
        world.tick()
        try await mac.service.ingest(PasteboardCapture(
            typeIdentifier: "public.png", payload: data, frontmostBundleID: "com.apple.Preview",
            timestamp: world.time.now,
            contentHash: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        ))
        await mac.service.waitForBackgroundWork()
        try await world.apply(world.publish(from: mac), on: iphone)
        world.tick()
        await iphone.service.waitForBackgroundWork()

        let received = try #require(world.clips(on: iphone).first)
        #expect(received.sensitivityRaw != nil)
        #expect(received.syncDirty == true)
    }
}

private struct FixedText: TextRecognizing {
    let text: String?

    func recognize(imageData _: Data) async -> String? {
        text
    }
}
