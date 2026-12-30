// SPDX-License-Identifier: MIT
import AppKit
import CoreGraphics
import Foundation
import ImageIO
import PestoCore
import SwiftData
import Synchronization
import Testing
import UniformTypeIdentifiers
@testable import Pesto

private final class FakeDecoderConnection: XPCConnectionHandle, @unchecked Sendable {
    let id: Int
    let invalidated = Mutex(0)
    private let onInterruptHandler = Mutex<(@Sendable () -> Void)?>(nil)
    private let onInvalidateHandler = Mutex<(@Sendable () -> Void)?>(nil)
    private let errorHandlers = Mutex<[@Sendable (any Error) -> Void]>([])
    private let makeProxy: @Sendable (Int) -> FakeDecoderProxy

    init(id: Int, makeProxy: @escaping @Sendable (Int) -> FakeDecoderProxy) {
        self.id = id
        self.makeProxy = makeProxy
    }

    func configureHandlers(
        onInterrupt: @escaping @Sendable () -> Void,
        onInvalidate: @escaping @Sendable () -> Void
    ) {
        onInterruptHandler.withLock { $0 = onInterrupt }
        onInvalidateHandler.withLock { $0 = onInvalidate }
    }

    func resume() {}

    func invalidate() {
        invalidated.withLock { $0 += 1 }
        let handlers = errorHandlers.withLock { current -> [@Sendable (any Error) -> Void] in
            let copy = current
            current.removeAll()
            return copy
        }
        let error = NSError(domain: NSCocoaErrorDomain, code: NSXPCConnectionInvalid)
        for handler in handlers {
            handler(error)
        }
        if let onInvalidate = onInvalidateHandler.withLock({ $0 }) {
            onInvalidate()
        }
    }

    func triggerInterrupt() {
        if let onInterrupt = onInterruptHandler.withLock({ $0 }) {
            onInterrupt()
        }
    }

    func proxy(errorHandler: @escaping @Sendable (any Error) -> Void) -> Any? {
        errorHandlers.withLock { $0.append(errorHandler) }
        return makeProxy(id)
    }
}

private struct FakeSignalsReply {
    let ok: Bool
    let kindRaw: String?
    let hasTransparency: Bool
    let lightTriState: Int
}

private final class FakeDecoderProxy: NSObject, ImageDecoderXPCProtocol, @unchecked Sendable {
    let connectionID: Int
    let handleThumbnail: @Sendable (Int, Data, @escaping @Sendable (Data?) -> Void) -> Void
    let handlePictureSignals: @Sendable (Data) -> FakeSignalsReply

    init(
        connectionID: Int,
        handleThumbnail: @escaping @Sendable (Int, Data, @escaping @Sendable (Data?) -> Void) -> Void,
        handlePictureSignals: @escaping @Sendable (Data) -> FakeSignalsReply = { _ in
            FakeSignalsReply(ok: false, kindRaw: nil, hasTransparency: false, lightTriState: -1)
        }
    ) {
        self.connectionID = connectionID
        self.handleThumbnail = handleThumbnail
        self.handlePictureSignals = handlePictureSignals
    }

    func thumbnailPNG(data: Data, maxPixel _: Int, reply: @escaping (Data?) -> Void) {
        let send = unsafeBitCast(reply, to: (@Sendable (Data?) -> Void).self)
        handleThumbnail(connectionID, data, send)
    }

    func thumbnailJPEG(data _: Data, maxPixel _: Int, maxBytes _: Int, reply: @escaping (Data?) -> Void) {
        reply(nil)
    }

    func snapshotThumbnail(
        data _: Data, maxPixel _: Int, maxBytes _: Int, keepsTransparency _: Bool, reply: @escaping (Data?) -> Void
    ) {
        reply(nil)
    }

    func animatedGIF(data _: Data, maxPixel _: Int, maxFrames _: Int, reply: @escaping (Data?) -> Void) {
        reply(nil)
    }

    func boundedAnimatedGIF(data _: Data, maxBytes _: Int, tiers _: [Int], reply: @escaping (Data?) -> Void) {
        reply(nil)
    }

    func svgThumbnailPNG(data _: Data, maxPixel _: Int, reply: @escaping (Data?) -> Void) {
        reply(nil)
    }

    func pixelDimensions(data _: Data, reply: @escaping (Int, Int, Bool) -> Void) {
        reply(0, 0, false)
    }

    func opensAsPDF(data _: Data, maxBytes _: Int, reply: @escaping (Bool) -> Void) {
        reply(false)
    }

    func boundedPNG(data _: Data, maxPixel _: Int, reply: @escaping (Data?) -> Void) {
        reply(nil)
    }

    func pictureSignals(data: Data, reply: @escaping (Bool, String?, Bool, Int) -> Void) {
        let result = handlePictureSignals(data)
        reply(result.ok, result.kindRaw, result.hasTransparency, result.lightTriState)
    }

    func screeningFrames(data _: Data, maxPixel _: Int, maxFrames _: Int, reply: @escaping (Data?) -> Void) {
        reply(nil)
    }

    func ingestProbe(data _: Data, readingSignals _: Bool, reply: @escaping (Data?) -> Void) {
        reply(nil)
    }

    func dragExportPicture(
        data _: Data, storedUTI _: String, stripMetadata _: Bool, reply: @escaping (Data?, String?) -> Void
    ) {
        reply(nil, nil)
    }

    #if DEBUG
    func sandboxSelfTest(probePath _: String, reply: @escaping (Bool, Bool, Bool) -> Void) {
        reply(false, true, false)
    }
    #endif
}

@Suite("XPC helper channel lifecycle and concurrency")
struct XPCHelperChannelTests {
    @Test("interrupted connection is invalidated before being dropped and next call spawns a new one")
    func whenConnectionInterrupted_thenInvalidatedOnceAndNextCallRespawns() async throws {
        let connections = Mutex<[FakeDecoderConnection]>([])
        let client = XPCImageDecoderClient(
            maxConcurrent: 2,
            requestTimeout: .seconds(2),
            connectionFactory: {
                let nextID = connections.withLock { $0.count + 1 }
                let conn = FakeDecoderConnection(id: nextID) { id in
                    FakeDecoderProxy(connectionID: id) { _, data, reply in reply(data) }
                }
                connections.withLock { $0.append(conn) }
                return conn
            }
        )

        let first = await client.thumbnailPNG(from: Data("one".utf8), maxPixel: 32)
        #expect(first == Data("one".utf8))
        let firstConn = try #require(connections.withLock { $0.first })
        #expect(firstConn.invalidated.withLock { $0 } == 0)

        firstConn.triggerInterrupt()
        for _ in 0..<100 where firstConn.invalidated.withLock({ $0 }) == 0 {
            try? await Task.sleep(for: .milliseconds(5))
        }
        #expect(firstConn.invalidated.withLock { $0 } == 1)

        let second = await client.thumbnailPNG(from: Data("two".utf8), maxPixel: 32)
        #expect(second == Data("two".utf8))
        #expect(connections.withLock { $0.count } == 2)
    }

    @Test("one hanging request does not fail sibling or queued good requests")
    func whenOneRequestHangs_thenOtherThreeSucceed() async {
        let nextID = Mutex(0)
        let client = XPCImageDecoderClient(
            maxConcurrent: 2,
            requestTimeout: .milliseconds(150),
            connectionFactory: {
                let id = nextID.withLock { count -> Int in
                    count += 1
                    return count
                }
                return FakeDecoderConnection(id: id) { connID in
                    FakeDecoderProxy(connectionID: connID) { cid, data, reply in
                        if data == Data("hang".utf8) {
                            // Never replies — forces requestTimeout on this request only.
                            return
                        }
                        if cid == 1, data == Data("slow-sibling".utf8) {
                            // Still in flight when connection 1 is invalidated by "hang"; succeeds on retry (cid == 2).
                            return
                        }
                        reply(data)
                    }
                }
            }
        )

        let hangingTask = Task { await client.thumbnailPNG(from: Data("hang".utf8), maxPixel: 32) }
        try? await Task.sleep(for: .milliseconds(40))
        async let sibling = client.thumbnailPNG(from: Data("slow-sibling".utf8), maxPixel: 32)
        async let queuedA = client.thumbnailPNG(from: Data("good-a".utf8), maxPixel: 32)
        async let queuedB = client.thumbnailPNG(from: Data("good-b".utf8), maxPixel: 32)

        let (rHang, rSibling, rA, rB) = await (hangingTask.value, sibling, queuedA, queuedB)
        #expect(rHang == nil)
        #expect(rSibling == Data("slow-sibling".utf8))
        #expect(rA == Data("good-a".utf8))
        #expect(rB == Data("good-b".utf8))
    }

    @Test("cancelling a queued request drops it before it reaches the helper")
    func whenQueuedRequestCancelled_thenNeverSentToHelper() async {
        let sentQueued = Mutex(false)
        let client = XPCImageDecoderClient(
            maxConcurrent: 1,
            requestTimeout: .milliseconds(300),
            connectionFactory: {
                FakeDecoderConnection(id: 1) { connID in
                    FakeDecoderProxy(connectionID: connID) { _, data, reply in
                        if data == Data("queued".utf8) {
                            sentQueued.withLock { $0 = true }
                            reply(data)
                            return
                        }
                        Task {
                            try? await Task.sleep(for: .milliseconds(100))
                            reply(data)
                        }
                    }
                }
            }
        )

        let holder = Task { await client.thumbnailPNG(from: Data("hold".utf8), maxPixel: 32) }
        try? await Task.sleep(for: .milliseconds(15))
        let queued = Task { await client.thumbnailPNG(from: Data("queued".utf8), maxPixel: 32) }
        try? await Task.sleep(for: .milliseconds(15))
        queued.cancel()

        #expect(await queued.value == nil)
        #expect(await holder.value == Data("hold".utf8))
        #expect(!sentQueued.withLock { $0 })
    }

    @Test("rapidly cancelling tasks never leaks continuations or concurrency slots")
    func whenTasksCancelImmediatelyAndConcurrently_thenNoSlotOrContinuationLeaks() async {
        let client = XPCImageDecoderClient(
            maxConcurrent: 2,
            requestTimeout: .seconds(1),
            connectionFactory: {
                FakeDecoderConnection(id: 1) { connID in
                    FakeDecoderProxy(connectionID: connID) { _, data, reply in
                        Task {
                            try? await Task.sleep(for: .milliseconds(5))
                            reply(data)
                        }
                    }
                }
            }
        )

        for index in 0..<24 {
            let task = Task { await client.thumbnailPNG(from: Data("req-\(index)".utf8), maxPixel: 32) }
            task.cancel()
            _ = await task.value
        }

        // All concurrency slots must still be available afterwards.
        async let first = client.thumbnailPNG(from: Data("after-1".utf8), maxPixel: 32)
        async let second = client.thumbnailPNG(from: Data("after-2".utf8), maxPixel: 32)
        #expect(await first == Data("after-1".utf8))
        #expect(await second == Data("after-2".utf8))
    }

    @Test("pictureSignals decodes the 4-argument lightTriState wire encoding cleanly (1, 0, -1)")
    func whenPictureSignalsReturnedOverXPC_thenLightTriStateDecodesAccurately() async throws {
        let client = XPCImageDecoderClient(
            maxConcurrent: 2,
            requestTimeout: .seconds(1),
            connectionFactory: {
                FakeDecoderConnection(id: 1) { connID in
                    FakeDecoderProxy(
                        connectionID: connID,
                        handleThumbnail: { _, data, reply in reply(data) },
                        handlePictureSignals: { data in
                            switch String(bytes: data, encoding: .utf8) {
                            case "light":
                                FakeSignalsReply(ok: true, kindRaw: nil, hasTransparency: true, lightTriState: 1)
                            case "dark":
                                FakeSignalsReply(ok: true, kindRaw: nil, hasTransparency: true, lightTriState: 0)
                            default:
                                FakeSignalsReply(
                                    ok: true, kindRaw: "screenshot", hasTransparency: false, lightTriState: -1
                                )
                            }
                        }
                    )
                }
            }
        )

        let light = try #require(await client.pictureSignals(from: Data("light".utf8)))
        #expect(light.hasTransparency)
        #expect(light.isPredominantlyLight == true)

        let dark = try #require(await client.pictureSignals(from: Data("dark".utf8)))
        #expect(dark.hasTransparency)
        #expect(dark.isPredominantlyLight == false)

        let opaque = try #require(await client.pictureSignals(from: Data("opaque".utf8)))
        #expect(!opaque.hasTransparency)
        #expect(opaque.isPredominantlyLight == nil)
    }
}
