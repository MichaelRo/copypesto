// SPDX-License-Identifier: MIT
import ImageIO
import SwiftData
import SwiftUI
import Testing
import UIKit
import UniformTypeIdentifiers
@testable import PestoCore
@testable import PestoMobile

@Suite("A recycled iPhone card keeps its picture", .serialized)
@MainActor
struct RecycledCardPictureTests {
    private func gridCells(in view: UIView) -> [LibraryGridCell] {
        ((view as? LibraryGridCell).map { [$0] } ?? []) + view.subviews.flatMap(gridCells(in:))
    }

    private func settle(_ window: UIWindow, steps: Int = 30) async throws {
        for _ in 0..<steps {
            window.layoutIfNeeded()
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    private func picture(_ number: Int) -> Data {
        UIGraphicsImageRenderer(size: CGSize(width: 120 + number, height: 120)).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 120 + number, height: 120))
        }
    }

    private func animation(_ number: Int) throws -> Data {
        let data = NSMutableData()
        let destination = try #require(CGImageDestinationCreateWithData(
            data, UTType.gif.identifier as CFString, 3, nil
        ))
        let delay = [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFDelayTime: 0.2]] as CFDictionary
        for frame in 0..<3 {
            let size = CGSize(width: 120 + number, height: 120)
            let image = UIGraphicsImageRenderer(size: size).image { context in
                UIColor(red: 1 - CGFloat(frame) * 0.05, green: 0, blue: 0, alpha: 1).setFill()
                context.fill(CGRect(origin: .zero, size: size))
            }
            try CGImageDestinationAddImage(destination, #require(image.cgImage), delay)
        }
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    private func showsPicture(_ cell: UIView) -> Bool {
        let shot = UIGraphicsImageRenderer(size: CGSize(width: 1, height: 1)).image { _ in
            cell.drawHierarchy(
                in: CGRect(
                    x: -cell.bounds.midX,
                    y: -cell.bounds.midY,
                    width: cell.bounds.width,
                    height: cell.bounds.height
                ),
                afterScreenUpdates: true
            )
        }
        guard let image = shot.cgImage else { return false }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = CGContext(
            data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        )
        context?.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return pixel[0] > 180 && pixel[1] < 90 && pixel[2] < 90
    }

    @Test("switching between All Clips and a collection never leaves a picture card on its placeholder")
    func whenScopeSwitchesBackAndForth_thenEveryPictureCardShowsItsPicture() async throws {
        let scene = try await HostedScene.scene()
        let clips = try await MobileTestLibrary()
        for number in 0..<12 {
            try await clips.service.ingest(#require(ClipCapture.text("Clip number \(number)")))
            guard number.isMultiple(of: 2) else { continue }
            let moves = number.isMultiple(of: 4)
            try await clips.service.ingest(#require(ClipCapture.picture(
                moves ? animation(number) : picture(number),
                typeIdentifier: moves ? UTType.gif.identifier : UTType.png.identifier
            )))
        }
        _ = try await clips.settle()
        let pictures = clips.store.items.filter { $0.type == .image }
        #expect(pictures.count == 6)
        let board = try #require(clips.state.addCollection(named: "Dinner", existing: []))
        clips.state.moveToCollection(pictures, collectionID: board.id)
        _ = try await clips.settle()

        let library = LibraryModel()
        let grid = LibraryGrid(store: clips.store, showsChipRow: false)
            .environment(clips.state)
            .environment(library)
            .modelContainer(clips.service.modelContainer)
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(rootView: grid)
        window.isHidden = false
        defer { window.isHidden = true }
        try await settle(window, steps: 60)

        for scope in [LibraryScope.collection(board.id), .all, .collection(board.id), .all] {
            withAnimation(.pestoQuick) { library.filter.scope = scope }
            try await settle(window)
            // The fault is a card that stays blank, so a card still loading gets time.
            var blank = blankPictures(in: window)
            for _ in 0..<100 where blank != 0 {
                try await settle(window, steps: 2)
                blank = blankPictures(in: window)
            }
            #expect(blank == 0, "\(scope)")
        }
    }

    /// The number of picture cards on screen with no picture, or nil when there is no picture card at all.
    private func blankPictures(in window: UIWindow) -> Int? {
        let cells = gridCells(in: window).filter {
            $0.cellState.isDisplayed && $0.cellState.item?.type == .image
                && window.bounds.contains($0.convert($0.bounds, to: window))
        }
        return cells.isEmpty ? nil : cells.count { !showsPicture($0) }
    }

    @Test("a picture card that scrolled away keeps no picture of its own")
    func whenCardsScrollAway_thenTheyHoldNoPictures() async throws {
        let scene = try await HostedScene.scene()
        let clips = try await MobileTestLibrary()
        for number in 0..<60 {
            try await clips.service.ingest(#require(ClipCapture.text("Clip number \(number)")))
        }
        try await clips.service.ingest(#require(
            ClipCapture.picture(picture(0), typeIdentifier: UTType.png.identifier)
        ))
        let item = try await clips.settle()
        let window = UIWindow(windowScene: scene)
        window.frame = CGRect(x: 0, y: 0, width: 402, height: 874)
        window.rootViewController = UIHostingController(
            rootView: LibraryGrid(store: clips.store, showsChipRow: false)
                .environment(clips.state)
                .environment(LibraryModel())
                .modelContainer(clips.service.modelContainer)
        )
        window.isHidden = false
        defer { window.isHidden = true }
        try await settle(window, steps: 60)
        #expect(blankPictures(in: window) == 0)
        let held = WeakPicture(ThumbnailCache.shared.entry(for: item.id, byteSize: item.byteSize)?.image)
        #expect(held.image != nil)

        let grid = try #require(gridViews(in: window).first)
        for step in 1...12 {
            grid.setContentOffset(CGPoint(x: 0, y: CGFloat(step) * 250), animated: false)
            try await settle(window, steps: 4)
        }
        ThumbnailCache.shared.remove(for: item.id)
        for _ in 0..<50 where held.image != nil {
            try await settle(window, steps: 2)
        }
        #expect(held.image == nil)
    }

    private func gridViews(in view: UIView) -> [LibraryClipCollectionView] {
        ((view as? LibraryClipCollectionView).map { [$0] } ?? []) + view.subviews.flatMap(gridViews(in:))
    }
}

@MainActor
private final class WeakPicture {
    weak var image: UIImage?

    init(_ image: UIImage?) {
        self.image = image
    }
}
