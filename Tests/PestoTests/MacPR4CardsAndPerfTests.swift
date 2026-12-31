// SPDX-License-Identifier: MIT
import AppKit
import Foundation
import ImageIO
import PestoCore
import SwiftUI
import Testing
import UniformTypeIdentifiers
@testable import Pesto

@Suite("PR 4 macOS card polish and Waves 1-2 shelf smoothness")
@MainActor
struct MacPR4CardsAndPerfTests {
    // MARK: - P0-6: Animated GIF byteCost & 16 MB cache cap

    @Test("ThumbnailCache byteCost accounts for multi-frame GIF bytes instead of a single frame (P0-6)")
    func whenAnimatedGIFStored_thenByteCostExceedsSingleFrame() throws {
        let data = NSMutableData()
        let dest = try #require(CGImageDestinationCreateWithData(data, UTType.gif.identifier as CFString, 4, nil))
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        for idx in 0..<4 {
            let ctx = try #require(CGContext(
                data: nil, width: 64, height: 64, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ))
            ctx.setFillColor(CGColor(red: CGFloat(idx) / 4.0, green: 0.5, blue: 0.2, alpha: 1))
            ctx.fill(CGRect(x: 0, y: 0, width: 64, height: 64))
            let cg = try #require(ctx.makeImage())
            CGImageDestinationAddImage(dest, cg, [
                kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.1]
            ] as CFDictionary)
        }
        #expect(CGImageDestinationFinalize(dest))
        let gifImage = try #require(NSImage(data: data as Data))

        let singleCost = ThumbnailCache.byteCost(of: gifImage, isAnimated: false, encodedBytes: 0)
        let animatedCost = ThumbnailCache.byteCost(of: gifImage, isAnimated: true, encodedBytes: 2_000_000)
        #expect(animatedCost >= 2_000_000)
        #expect(animatedCost > singleCost)
    }

    // MARK: - P1-2: MacScrollDecodeLimiter bounds concurrency while scrolling

    @Test("MacScrollDecodeLimiter bounds concurrent decodes while scrolling and honors cancellation")
    func whenScrolling_thenMacScrollDecodeLimiterCapsConcurrencyAndReleases() async {
        let limiter = MacScrollDecodeLimiter()
        await limiter.setScrolling(true)
        let first = await limiter.acquire()
        let second = await limiter.acquire()
        #expect(first && second)

        let waiting = Task { await limiter.acquire() }
        try? await Task.sleep(for: .milliseconds(25))
        waiting.cancel()
        let cancelledResult = await waiting.value
        #expect(!cancelledResult)

        let third = Task { await limiter.acquire() }
        try? await Task.sleep(for: .milliseconds(25))
        await limiter.release()
        let thirdAcquired = await third.value
        #expect(thirdAcquired)

        await limiter.release()
        await limiter.release()
        await limiter.setScrolling(false)
    }

    // MARK: - P1-1: Shelf-level O(1) drag provider registration without per-card NSViews

    @Test("CardDragCoordinator resolves shelf-level providers via ShelfMenuHostView in O(1)")
    func whenShelfLevelDragProvidersRegistered_thenHitCardIDResolvesWithoutPerCardViews() {
        let coordinator = CardDragCoordinator(host: .shelf)
        let hostView = ShelfMenuHostView(frame: NSRect(x: 0, y: 0, width: 600, height: 220))
        let id0 = UUID()
        let id1 = UUID()
        let token0 = UUID()
        let token1 = UUID()
        let ids = [id0, id1]

        hostView.cardSize = CGSize(width: 200, height: 180)
        hostView.isRTL = false
        hostView.itemCount = { ids.count }
        hostView.itemIDAt = { ids.indices.contains($0) ? ids[$0] : nil }
        hostView.indexOfItem = { ids.firstIndex(of: $0) }

        coordinator.attachHostView(hostView)
        coordinator.registerProvider(id: id0, token: token0, isAllowed: { true }, makeSession: { _, _ in nil })
        coordinator.registerProvider(id: id1, token: token1, isAllowed: { true }, makeSession: { _, _ in nil })

        #expect(coordinator.registeredProviderCount == 2)
        #expect(coordinator.registeredAnchorCount == 0)

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 600, height: 220),
            styleMask: [.borderless], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = hostView
        hostView.frame = window.contentView?.bounds ?? hostView.frame

        // Card 0 spans x: 16...216; card 1 spans x: 224...424.
        #expect(hostView.hitCardID(atWindowPoint: NSPoint(x: 100, y: 110)) == id0)
        #expect(hostView.hitCardID(atWindowPoint: NSPoint(x: 300, y: 110)) == id1)
        #expect(hostView.hitCardID(atWindowPoint: NSPoint(x: 220, y: 110)) == nil)

        coordinator.unregisterProvider(id: id0, token: token0)
        #expect(coordinator.registeredProviderCount == 1)
        coordinator.clearProviders()
        #expect(coordinator.registeredProviderCount == 0)
    }

    // MARK: - M8 & M9: Translucent color badge offset & single-line code soft-wrap

    @Test("ColorSwatchBackdrop offsets alpha pill when avoiding top-trailing selection badge (M8)")
    func whenTranslucentColorCardSelected_thenColorSwatchBackdropRendersWithOffsetFlag() throws {
        let fill = try #require(ColorStringDetector.wholeComponents(in: "rgba(47, 122, 73, 0.4)"))
        #expect(fill.hasTranslucentAlpha)
        #expect(fill.alphaPercent == 40)

        let normal = ColorSwatchBackdrop(fill: fill, swatchColor: .green.opacity(0.4), avoidsTopTrailingBadge: false)
        let offset = ColorSwatchBackdrop(fill: fill, swatchColor: .green.opacity(0.4), avoidsTopTrailingBadge: true)
        #expect(!normal.avoidsTopTrailingBadge)
        #expect(offset.avoidsTopTrailingBadge)

        let host = NSHostingController(rootView: offset.frame(width: 200, height: 180))
        #expect(host.view.fittingSize.width == 200)
        #expect(host.view.fittingSize.height == 180)
    }

    @Test("CodeSpecimenView renders single-line SQL and 2-line Swift clips cleanly with soft-wrap (M9)")
    func whenSingleOrTwoLineCodeClipRendered_thenHostLaysOutWithoutTruncationCrash() {
        #expect(CodeSpecimenView.perLineLimit(lineCount: 1, maxRows: 8) == 8)
        #expect(CodeSpecimenView.perLineLimit(lineCount: 2, maxRows: 8) == 4)
        #expect(CodeSpecimenView.perLineLimit(lineCount: 3, maxRows: 8) == 1)

        let sql = "SELECT id, email, created_at FROM users "
            + "WHERE active = true AND org_id = 42 ORDER BY created_at DESC LIMIT 50;"
        let specimen = CodeCardSpecimen.parse(sql, language: "sql")
        let view = CodeSpecimenView(
            specimen: specimen,
            cardDimensions: CGSize(width: 200, height: 180),
            hasTitle: false
        )
        .frame(width: 180)
        let host = NSHostingController(rootView: view)
        #expect(host.view.fittingSize.height > 32)
    }

    @Test(
        "ShelfScrollState delivers hover/scroll/menu events via O(1) active listener without broadcasting to all cards"
    )
    func whenHoverListenerRegistered_thenPointerScrollAndMenuDeliverDirectly() {
        let state = ShelfScrollState()
        let id = UUID()
        let token = UUID()
        var armedEvents: [Bool] = []
        var menuCount = 0
        var scrollCount = 0
        state.registerHoverListener(id: id, .init(
            token: token,
            onHoverArmedChanged: { armedEvents.append($0) },
            onMenuOpened: { menuCount += 1 },
            onScrollingChanged: { scrollCount += 1 }
        ))

        state.pointerHasMoved = true
        state.isScrolling = true
        state.menuOpened()
        #expect(armedEvents == [true])
        #expect(scrollCount == 1)
        #expect(menuCount == 1)

        state.unregisterHoverListener(id: id, token: UUID())
        state.menuOpened()
        #expect(menuCount == 2)

        state.unregisterHoverListener(id: id, token: token)
        state.pointerHasMoved = false
        state.isScrolling = false
        state.menuOpened()
        #expect(armedEvents == [true])
        #expect(scrollCount == 1)
        #expect(menuCount == 2)
    }

    @Test(
        "AnimatedGIFClock and MacScrollDecodeLimiter isolate scrolling per GridHost and reject stale sequences"
    )
    func whenDualHostsScroll_thenClearingOneHostLeavesOtherScrollingUntilCleared() async {
        AnimatedGIFClock.shared.setScrolling(true, for: .shelf)
        AnimatedGIFClock.shared.setScrolling(true, for: .pinnedWindow)
        #expect(AnimatedGIFClock.shared.isScrolling)

        AnimatedGIFClock.shared.setScrolling(false, for: .pinnedWindow)
        #expect(AnimatedGIFClock.shared.isScrolling)

        AnimatedGIFClock.shared.setScrolling(false, for: .shelf)
        #expect(!AnimatedGIFClock.shared.isScrolling)

        let limiter = MacScrollDecodeLimiter()
        await limiter.setScrolling(false, for: .shelf, seq: 2)
        await limiter.setScrolling(true, for: .shelf, seq: 1)
        let permits = await (limiter.acquire(), limiter.acquire(), limiter.acquire())
        #expect(permits.0 && permits.1 && permits.2)
        await limiter.release()
        await limiter.release()
        await limiter.release()

        let item = ClipboardItem(
            type: .text, previewText: "hello", contentHash: "h1", byteSize: 5, deviceID: "m", sequenceNumber: 1
        )
        let beforeHash = TextArrival.drawnHash(of: item)
        item.isPinned = true
        #expect(TextArrival.drawnHash(of: item) != beforeHash)
    }
}
