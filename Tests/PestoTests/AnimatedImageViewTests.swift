// SPDX-License-Identifier: MIT
import AppKit
import SwiftUI
import Testing
@testable import Pesto

@Suite("AnimatedImageView aspect-fill and sizing")
@MainActor
struct AnimatedImageViewTests {
    @Test("wide GIF in square bounds scales to fill height and centers horizontally")
    func whenWideImageInSquareBounds_thenAspectFillCoversBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 160, height: 140)
        let rect = AnimatedImageView.aspectFillRect(imageSize: CGSize(width: 400, height: 200), in: bounds)
        #expect(rect.height == 140)
        #expect(rect.width == 280)
        #expect(rect.minX == -60)
        #expect(rect.minY == 0)
    }

    @Test("tall GIF in square bounds scales to fill width and centers vertically")
    func whenTallImageInSquareBounds_thenAspectFillCoversBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 160, height: 140)
        let rect = AnimatedImageView.aspectFillRect(imageSize: CGSize(width: 100, height: 200), in: bounds)
        #expect(rect.width == 160)
        #expect(rect.height == 320)
        #expect(rect.minX == 0)
        #expect(rect.minY == -90)
    }

    @Test("zero-sized image or bounds returns bounds safely")
    func whenZeroSize_thenReturnsBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 160, height: 140)
        #expect(AnimatedImageView.aspectFillRect(imageSize: .zero, in: bounds) == bounds)
        #expect(AnimatedImageView.aspectFillRect(imageSize: CGSize(width: 100, height: 100), in: .zero) == .zero)
    }
}
